---
name: new-project
description: Take a new project from an idea to a live app on the k3s homelab, driven from a phone. Use when the user wants to start, build, or bootstrap a new app, site, bot, API, or project from scratch ("new project", "build me an app that...", "/new-project").
---

# New project: idea → spec → live URL

The user is usually on a phone. Keep messages short, ask few questions at a
time, and never ask them to do anything a script or API can do. The goal is a
working v1 they can tap open at `https://<name>.tail02e471.ts.net`.

## 1. Interview (one message, then stop and wait)
Ask at most 5 short questions, numbered so they can answer "1 yes 2 no...".
Skip any the idea already answers. Cover: what it does in one sentence; who
uses it and where (phone? just them?); the 3 things v1 must do; any outside
service (APIs, payments, email, AI, scraping); whether it stores data.
Offer a sensible default for each so "defaults" is a valid answer.

## 2. Spec and checklist (one message, wait for "go")
Pick a short DNS-safe name. Reply with:
- **Spec**, 10 lines max: what, v1 features, not-in-v1, stack (template
  default: FastAPI + server HTML + optional Postgres), placement
  (`interactive`=home for things people use, `edge`=oracle2 for small
  always-on, `batch`=squadron for scheduled/retryable).
- **Only you can do** — a numbered list of things needing a human: signing up
  for a service, payment, 2FA, OAuth consent screens. For each give the
  direct URL, exactly what to click, and the env var NAME to save the key as
  in `~/.config/new-app/secrets.env` (via SSH app: `nano` that file). Prefer
  providers with APIs and free tiers so this list stays short. If the list is
  empty, say so. Never ask for a key in chat; if one is pasted anyway, don't
  repeat it, tell them to rotate it, and continue.
- "Reply **go** to build it."

## 3. Bootstrap (after "go")
From `/home/ubuntu/k8s-cluster/k3s-homelab`:

    scripts/new-app.sh <name> --role <role> [--db]

It creates the private repo from app-template, CI, the pull secret, the
deploy key and a PR adding the Argo CD Application. The Application PR
changes prod: tell the user it's there and ask before merging it (one line:
"Merge Deploy <name> to put it live?"). It only adds a new namespace.

## 4. Build v1
In `../<name>` (its CLAUDE.md has the conventions), on a branch `v1`:
- Write SPEC.md from step 2.
- Build the v1 features with tests. Phone-first HTML.
- Keys: once the user says they've saved them, run
  `scripts/seal-secret.sh <name> app-secrets KEY1 KEY2 > ../<name>/k8s/secret.sealed.yaml`
  and uncomment it in `k8s/kustomization.yaml`. The script reads the values;
  you only ever handle names. Don't read secrets.env.
- Code that needs a key not yet saved must start and show a clear "waiting
  for KEY_NAME" message instead of crashing.
- Run the tests locally (they're small). Don't run anything heavy here: this
  node is part of prod.
- Push and open a PR with: what it does now, how to try it, what's still
  waiting on the user. Attach a Playwright screenshot of the main page at a
  phone viewport (render locally with uvicorn) to the chat.

## 5. Ship
After the user merges (or says merge): CI builds, Argo CD deploys. Check
`kubectl -n <name> get pods` and the app's Argo CD health, then send the URL.
If something fails, fix it rather than reporting it.

## Afterwards
Further features go the normal way: branch, PR, merge. Suggest a `/loop` or
scheduled task only if the app has something worth watching.
