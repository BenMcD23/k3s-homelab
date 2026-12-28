#!/bin/bash
# GitHub Actions runners for one private repository, in a VM of their own (ADR 0012).
#
#   infra/ci-runner/setup.sh server317@317server BenMcD23/DofE-app squadron 120GiB
#   infra/ci-runner/setup.sh ben@home-server     BenMcD23/DofE-app home
#
# The third is what the runners are called on GitHub: <node>-heavy and <node>-light. The fourth is the disk of a new VM.
#
# Run it from a computer where `gh` is signed in and may administer the repository.
# Safe to run again: it keeps the VM and rebuilds the runners in it.
set -euo pipefail
host=${1:?user@node} repo=${2:?owner/repository} node=${3:?name of the node, such as squadron} disk=${4:-55GiB}
[[ $node =~ ^[a-z0-9-]+$ && $disk =~ ^[0-9]+GiB$ ]] || { echo "Not a node name or a size in GiB: $node $disk" >&2; exit 1; }
[ "$(gh repo view "$repo" --json visibility --jq .visibility)" = PRIVATE ] ||
  { echo "Never for a public repository: anybody's pull request would run on this machine" >&2; exit 1; }
cd "$(dirname "$0")"

tar c host.sh ci-restart.* cloud-init.yaml | ssh "$host" 'd=$(mktemp -d) && tar x -C "$d" && sudo bash "$d/host.sh" '"$disk"'; s=$?; rm -r "$d"; exit $s'
tar c Dockerfile entrypoint.sh job-hook.sh compose.yaml | ssh "$host" 'sudo incus exec ci -- sh -c "mkdir -p /opt/runner && tar x --no-same-owner -C /opt/runner"'
# It lasts an hour, and is only used by a runner that has not registered yet.
gh api -X POST "repos/$repo/actions/runners/registration-token" --jq .token |
  ssh "$host" "sudo incus exec ci --cwd /opt/runner -- sh -c 'read -r RUNNER_TOKEN; export RUNNER_TOKEN REPO=$repo NODE=$node; docker compose up --build --detach --quiet-pull 2>&1 | tail -15'"
