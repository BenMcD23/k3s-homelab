#!/usr/bin/env bash
# From nothing to a live app on the tailnet, in one command (ADR 0011).
#
#   scripts/new-app.sh <name> [--role interactive|edge|batch] [--db] [--dry-run]
#
#  1. Creates github.com/BenMcD23/<name>, private, from BenMcD23/app-template,
#     cloned next to this repo (../<name>).
#  2. Fills in the template: name, node role, the Postgres component (--db).
#  3. Seals an image pull secret for the app's namespace (the image is private).
#  4. Pushes main, so CI builds the first image and commits its tag.
#  5. Adds a read-only deploy key and seals it for Argo CD (ADR 0009).
#  6. Opens a PR here adding clusters/prod/<name>.yaml. Merge it and Argo CD
#     deploys to https://<name>.tail02e471.ts.net within a few minutes.
#
# Needs: gh (logged in, repo scope), kubectl (cluster admin), kubeseal, git,
# ssh-keygen. --dry-run does steps 1-6 against a temp directory without
# touching GitHub or pushing anything.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"

OWNER=${OWNER:-BenMcD23}
TEMPLATE=${TEMPLATE:-$OWNER/app-template}
# Namespace holding a working ghcr-pull Secret (a classic token with
# read:packages only) to copy for new apps.
GHCR_PULL_FROM=${GHCR_PULL_FROM:-amz-arb}
TAILNET=tail02e471.ts.net

usage() { sed -n '2,18p' "$0" >&2; exit 2; }

name=${1:-}; [[ -n $name && $name != -* ]] || usage; shift
role=interactive db=false dry=false
while [[ $# -gt 0 ]]; do
  case $1 in
    --role) role=$2; shift 2 ;;
    --db) db=true; shift ;;
    --dry-run) dry=true; shift ;;
    *) usage ;;
  esac
done

[[ $name =~ ^[a-z][a-z0-9-]{1,30}[a-z0-9]$ ]] \
  || { echo "name must be lowercase letters, digits and dashes (DNS-safe)" >&2; exit 2; }
[[ $role =~ ^(interactive|edge|batch)$ ]] || { echo "role: interactive, edge or batch" >&2; exit 2; }

homelab=$(cd "$(dirname "$0")/.." && pwd)
app_dir=$(dirname "$homelab")/$name
kseal() { kubeseal --controller-namespace kube-system --controller-name sealed-secrets-controller -o yaml; }
k() { kubectl "$@" 2> >(grep -v level=warning >&2); }
say() { printf '\n==> %s\n' "$*"; }

if [[ -f $homelab/clusters/prod/$name.yaml ]] || k get ns "$name" >/dev/null 2>&1; then
  echo "$name already exists in the cluster or clusters/prod" >&2; exit 1
fi
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

# 1. Repo from the template --------------------------------------------------
if $dry; then
  say "dry run: copying the template into $work/$name"
  if [[ -d $TEMPLATE ]]; then cp -r "$TEMPLATE" "$work/$name"  # TEMPLATE=../app-template
  else gh repo clone "$TEMPLATE" "$work/$name" -- -q; fi
  rm -rf "$work/$name/.git"; git -C "$work/$name" init -q -b main
  app_dir=$work/$name
else
  [[ ! -e $app_dir ]] || { echo "$app_dir already exists" >&2; exit 1; }
  say "creating $OWNER/$name from $TEMPLATE"
  gh repo create "$OWNER/$name" --private --template "$TEMPLATE"
  # Template copies are asynchronous: wait until main exists.
  for _ in $(seq 30); do
    gh api "repos/$OWNER/$name/branches/main" >/dev/null 2>&1 && break; sleep 2
  done
  gh repo clone "$OWNER/$name" "$app_dir" -- -q
fi

# 2. Fill in the template -----------------------------------------------------
say "filling in the template"
cd "$app_dir"
# Commit as the GitHub account's noreply address if git has no identity here.
if ! git config user.email >/dev/null; then
  read -r gh_id gh_login < <(gh api user -q '"\(.id) \(.login)"')
  git config user.name "$gh_login"
  git config user.email "$gh_id+$gh_login@users.noreply.github.com"
fi
grep -rlZ --exclude-dir=.git -e __APP__ -e __ROLE__ . \
  | xargs -0 sed -i "s/__APP__/$name/g; s/__ROLE__/$role/g"
if $db; then
  sed -i 's|^  # - components/postgres|  - components/postgres|' k8s/kustomization.yaml
fi

# 3. Image pull secret ----------------------------------------------------------
say "sealing ghcr-pull for namespace $name (copied from $GHCR_PULL_FROM)"
{
  echo "# Pulls the private ghcr.io/${OWNER,,}/$name image (classic token, read:packages)."
  echo "# Copied from $GHCR_PULL_FROM by new-app.sh; sealed for namespace $name only."
  echo "---"
  k -n "$GHCR_PULL_FROM" get secret ghcr-pull -o json \
    | python3 -c '
import json, sys
s = json.load(sys.stdin)
print(json.dumps({"apiVersion": "v1", "kind": "Secret", "type": s["type"],
                  "metadata": {"name": "ghcr-pull", "namespace": sys.argv[1]},
                  "data": s["data"]}))' "$name" \
    | kseal
} > k8s/ghcr-pull.sealed.yaml

k kustomize k8s >/dev/null  # fail now, not in Argo CD, if the manifests don't render

# 4. First push -> first image ------------------------------------------------------
git add -A
git commit -qm "Set up $name from app-template

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
if ! $dry; then
  say "pushing main: CI builds the first image"
  git push -q origin main
fi

# 5. Deploy key for Argo CD ----------------------------------------------------------
say "deploy key for Argo CD"
ssh-keygen -q -t ed25519 -N '' -C "argocd@k3s-homelab:$name" -f "$work/key"
if ! $dry; then
  gh repo deploy-key add "$work/key.pub" --repo "$OWNER/$name" --title "Argo CD (k3s-homelab)"
fi
repo_secret=$homelab/clusters/prod/$name-repo.sealed.yaml
$dry && repo_secret=$work/$name-repo.sealed.yaml
{
  echo "# Read-only deploy key for git@github.com:$OWNER/$name.git (ADR 0009)."
  echo "---"
  python3 - "$name" "git@github.com:$OWNER/$name.git" "$work/key" <<'PY' | kseal
import json, sys
name, url, keyfile = sys.argv[1:]
print(json.dumps({"apiVersion": "v1", "kind": "Secret",
  "metadata": {"name": f"{name}-repo", "namespace": "argocd",
               "labels": {"argocd.argoproj.io/secret-type": "repository"}},
  "stringData": {"type": "git", "url": url, "sshPrivateKey": open(keyfile).read()}}))
PY
} > "$repo_secret"

# 6. The Application, as a PR ---------------------------------------------------------
app_yaml=$homelab/clusters/prod/$name.yaml
$dry && app_yaml=$work/$name.yaml
cat > "$app_yaml" <<EOF
# $name: created by scripts/new-app.sh from app-template (ADR 0011).
# Manifests live in k8s/ of the app repo; every push to main builds the image
# and bumps its tag there. Private repo, read with the sealed deploy key in
# $name-repo.sealed.yaml (ADR 0009). Runs on role=$role (ADR 0004).
# Live at https://$name.$TAILNET (tailnet only).
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: $name
  namespace: argocd
spec:
  project: default
  source:
    repoURL: git@github.com:$OWNER/$name.git
    targetRevision: main
    path: k8s
  destination:
    server: https://kubernetes.default.svc
    namespace: $name
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      # The SealedSecret and CNPG CRDs come from other Applications.
      - SkipDryRunOnMissingResource=true
    # Covers the first sync racing the repository credential and the first
    # image build: both resolve within minutes.
    retry:
      limit: 10
      backoff:
        duration: 30s
        factor: 2
        maxDuration: 10m
EOF

if $dry; then
  say "dry run done. Would have opened a PR with:"
  ls -1 "$work"/*.yaml
  echo; echo "--- rendered app manifests ---"
  k kustomize "$app_dir/k8s" | grep -E '^kind:|^  name:|role:|image:' || true
  exit 0
fi

cd "$homelab"
git checkout -q -b "new-app/$name" origin/main 2>/dev/null || git checkout -q -b "new-app/$name"
git add "clusters/prod/$name.yaml" "clusters/prod/$name-repo.sealed.yaml"
git commit -qm "Deploy $name

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
git push -q -u origin "new-app/$name"
pr=$(gh pr create --title "Deploy $name" --body "New app from \`scripts/new-app.sh\` (ADR 0011).

- Repo: https://github.com/$OWNER/$name (private, from app-template)
- Runs on \`role=$role\`$($db && echo ', with a one-instance CloudNativePG database')
- Live after merge at **https://$name.$TAILNET** (tailnet only)

Adds the Argo CD Application and its sealed read-only deploy key. The first
image is building now; Argo CD retries until it lands.

🤖 Generated with [Claude Code](https://claude.com/claude-code)")

say "done"
echo "  repo:  https://github.com/$OWNER/$name  (cloned at $app_dir)"
echo "  PR:    $pr   <- merge to deploy"
echo "  URL:   https://$name.$TAILNET  (a few minutes after merge)"
