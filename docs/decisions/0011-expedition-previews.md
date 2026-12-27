# 11. Preview stacks for Expedition Ops, with its phone app

## Status
Accepted. Extends [ADR 0010](0010-preview-stacks.md) to a second app.

## Context
Expedition Ops (the DofE-app repository) should have what the SMS apps have:
label a pull request `preview`, open it on a phone. It differs in ways that
the existing stack can't absorb:

- **It has a phone app**, Android and iPhone. A branch of it can't be opened
  as a web page. It has to be built and installed.
- **The repository is private** ([ADR 0009](0009-private-app-repositories.md)),
  so the resolver can't read its labels anonymously.
- **It needs a real Postgres with PostGIS and a file store**, not SQLite.

## Decision
**The same label, resolver and lifecycle**, with a chart of its own
(`previews/expedition`), an ApplicationSet of its own and the prefix `xp-`
instead of `pv-`, so the same branch name in both apps is two stacks.

**Three names on the tailnet**, no Funnel: `xp-<branch>-app` (open this on the
phone), `xp-<branch>-web` (website and API) and `xp-<branch>-files` (browsers
download straight from the file store).

**The Android app is a file on the `-app` page.** The app's workflow builds an
APK with the stack's own address in it, and puts it in a small web image with
the logins and a gallery of the app's pages. The build takes far longer than
the rest, so the page is a Deployment of its own: it arrives late and never
restarts the server. There is no iPhone app: that takes a Mac to build and a
paid developer account to install.

**The server is one pod**, with Postgres, MinIO, API, worker, simulator, web
and Caddy in it. That is wrong for production and right here: the database is
an emptyDir, and one pod means that the data and everything using it start and
end together. A crashed container restarts and finds its data again. A new
build starts over with fresh data.

**The resolver keeps the two lists apart.** The ApplicationSet asks with
`app: expedition` and gets a list with its own cache and its own errors, so an
expired token here can't hold up the SMS stacks. There is no fallback to main,
because there is only one repository: a branch waits until its images exist.

**The token** is a fine-grained one that can read pull requests of that single
repository, sealed as `preview-resolver-expedition` in `argocd`. The resolver
reads it from a mounted file, so it is picked up without a restart. Without
the Secret, Expedition Ops has no previews, and nothing else changes.

**The images are private** (`expedition-api`, `expedition-web` and
`expedition-app`), because the code in them is. This was "public" at first, as
in ADR 0009. ghcr.io takes only a classic token with `read:packages`, which can
read every package on the account. It is sealed twice: beside the other token as
`registry`, for the resolver to look up digests, and as `ghcr-pull` in the
chart, for the kubelet. The second is sealed cluster-wide, because each stack
has a namespace of its own.

## Replacing the tokens
Create a [fine-grained token](https://github.com/settings/personal-access-tokens/new)
(only the DofE-app repository, **Pull requests: Read-only**) and a
[classic one](https://github.com/settings/tokens/new?scopes=read:packages) with
only `read:packages`. Then seal them, commit both files and merge. `read` keeps
the tokens out of the shell's history:

```bash
read -rs TOKEN; read -rs REGISTRY
kubectl create secret generic preview-resolver-expedition -n argocd \
    --from-literal=token="$TOKEN" --from-literal=registry="$REGISTRY" \
    --dry-run=client -o yaml \
  | kubeseal -o yaml > clusters/prod/preview-resolver-expedition.sealed.yaml
kubectl create secret docker-registry ghcr-pull --docker-server=ghcr.io \
    --docker-username=BenMcD23 --docker-password="$REGISTRY" \
    --dry-run=client -o yaml \
  | kubeseal --scope cluster-wide -o yaml     # its encryptedData goes into
                                              # previews/expedition/templates/ghcr-pull.sealed.yaml
unset TOKEN REGISTRY
```

## Consequences
- **Two stacks at most** (`MAX_EXPEDITION_STACKS`). One is limited to about
  2.4Gi and used 0.5Gi when it was tried. With three SMS stacks the limits add
  up to 9.3Gi of home's 16GB. All of it runs at the `preview` priority.
- **The registry token can read every package on the account**, and anyone who
  can read Secrets in this cluster can read it.
- **When a token expires**, running stacks stay and new labels do nothing.
  The resolver's log shows a 401.
- **Removing the Secret deletes the running stacks**, since that is how to
  switch these previews off.
- **The passwords are published ones**, as in the app's `compose.yaml`. The
  data is invented, and only devices on the tailnet get in.
- **The settings are a copy of the app's `compose.yaml`.** A new service or
  required setting there needs a change here too.
