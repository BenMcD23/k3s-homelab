#!/usr/bin/env bash
# Seal API keys for an app without them ever touching git, chat or argv.
#
#   OPENAI_API_KEY=... STRIPE_KEY=... \
#     scripts/seal-secret.sh <namespace> <secret-name> OPENAI_API_KEY STRIPE_KEY \
#     > ../<app>/k8s/secret.sealed.yaml
#
# Each named variable is read from the environment, or else from
# ~/.config/new-app/secrets.env (KEY=value lines, chmod 600). From a phone:
# SSH in with Termius and `nano ~/.config/new-app/secrets.env`, paste the key,
# save. Claude reads only the names, never that file (it's denied in
# .claude/settings.json). Each becomes a key of the same name in the Secret. Output is a SealedSecret on stdout, only
# decryptable by this cluster's controller, safe to commit.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"

[[ $# -ge 3 ]] || { sed -n '2,15p' "$0" >&2; exit 2; }
ns=$1 name=$2; shift 2
SECRETS_FILE=${SECRETS_FILE:-$HOME/.config/new-app/secrets.env}
if [[ -f $SECRETS_FILE ]]; then set -a; . "$SECRETS_FILE"; set +a; fi

python3 - "$ns" "$name" "$@" <<'PY' | kubeseal --controller-namespace kube-system \
    --controller-name sealed-secrets-controller -o yaml 2> >(grep -v level=warning >&2)
import json, os, sys
ns, name, *keys = sys.argv[1:]
missing = [k for k in keys if not os.environ.get(k)]
if missing:
    sys.exit(f"not set in the environment: {', '.join(missing)}")
json.dump({"apiVersion": "v1", "kind": "Secret",
           "metadata": {"name": name, "namespace": ns},
           "type": "Opaque",
           "stringData": {k: os.environ[k] for k in keys}}, sys.stdout)
PY
