# 11. New apps from a phone, in one command

## Status
Accepted.

## Context
Every app so far (amz-arb, the Trading-Research jobs, clipper) was set up by
hand the same way: a repo, a multi-arch CI workflow that bumps its own tag,
kustomize manifests, an image pull secret, a deploy key sealed for Argo CD
(ADR 0009), an Application in `clusters/prod`. Each step is a few commands on
a laptop and a dashboard or two, and from a phone it's the part that stalls a
new project, not writing the code.

## Decision
- **`app-template`** (private template repo): FastAPI with server-rendered,
  phone-first HTML; tests; the amz-arb CI pattern (test, amd64+arm64 image,
  commit `sha-*` into `k8s/kustomization.yaml`); manifests with a tailnet
  HTTPS Ingress; an optional CloudNativePG component that creates the
  database and its `DATABASE_URL`; a CLAUDE.md and SPEC.md.
- **`scripts/new-app.sh <name> [--role] [--db]`** does everything else:
  creates the repo from the template, fills it in, seals a pull secret and a
  read-only deploy key, pushes so CI builds the first image, and opens a PR
  here adding the Application. Merging the PR is the only manual step and
  the one place a human approves a prod change.
- **`scripts/seal-secret.sh`** turns API keys into a SealedSecret. Values come
  from the environment or `~/.config/new-app/secrets.env` on the node, which
  the owner edits over Tailscale SSH; Claude is denied reading that file, so
  keys never pass through chat, argv or git.
- **The `/new-project` skill** (`.claude/skills/new-project`) wraps it: a short
  interview, a spec and a list of what only a human can do (sign-ups, 2FA,
  payment) with direct links, then the script, then v1 on a branch.

Defaults: private repo, `role=interactive` (home, ADR 0004), tailnet only.

## Consequences
- **The image pull secret is copied** from `amz-arb`'s `ghcr-pull`, a classic
  token with `read:packages`. When it expires every app's pulls fail at the
  next restart; replace it there and re-run the copy per namespace. A
  cluster-wide alternative (a k3s `registries.yaml` credential on each node)
  would remove the copies.
- **Nothing is public.** A public app needs a DNS record and a Traefik
  Ingress with the `letsencrypt` issuer, by hand, until a DNS provider token
  is added.
- **CloudNativePG clusters are one instance** on local-path storage: no HA,
  and no backup until one is configured per app.
- A template change reaches only apps created after it.
