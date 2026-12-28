# 12. CI runners of our own

## Status
Accepted.

## Context
Expedition Ops (DofE-app) is private, and its full tests and preview builds
need more GitHub Actions minutes than a month includes. When those ran out,
nothing ran at all. The tests start whole Docker stacks, one of them on ports
80 and 443, so they need Docker with elevated rights, next to the live SMS API
and its database if they run on home.

## Decision
**A virtual machine on home** (Incus), not a pod: 8 processors, 8GiB, 55GiB. A
job can take all of it and no more. (It was 40GiB until the first Android build
filled it.) The rest of the node comes first for the
processor (`CPUWeight`), and the disk is limited, because etcd shares it.

**The VM reaches the internet and nothing else.** An Incus network ACL rejects
every private range: the LAN, the tailnet, the cluster and the node itself.

**Two runners in it**, each a container with a Docker of its own, so that two
stacks can use the same ports. `heavy` takes only the browser tests and the
Android build, so that these never run together. `light` takes the rest. A
third would not be faster: the browser tests alone take about as long as
everything else together.

**They stay, with their caches**, rather than being made anew for each job as
Firecracker-based runners are. home is on Wi-Fi, and empty caches would mean
fetching gigabytes each time. A hook removes containers and volumes around
each job.

**Only for private repositories.** In a public one, anybody's pull request
would run code here. `setup.sh` refuses.

## Working with it
```bash
# make it, or rebuild the runners after a change
infra/ci-runner/setup.sh ben@home-server BenMcD23/DofE-app home
ssh ben@home-server sudo incus list                     # is it on?
ssh ben@home-server sudo incus exec ci -- docker logs runners-heavy-1 --tail 50
```

## Consequences
- **No CI while home is off.** Jobs wait for up to a day, then fail.
- **Kubernetes does not know about the 8GiB.** Previews (ADR 0010 and 0011) and
  a build at their limits at the same time are more than home has. The largest
  process is ended first then, which is the VM.
- **The VM keeps memory it once used**, so a timer restarts it at 04:40, unless
  a job is running.
- **One job can leave files for the next**, and both have full rights inside the
  VM. That is accepted for one repository of one owner.
- **Moving it to squadron** is the same command with another node, below.

## Moving to squadron
squadron has 8 threads and 16GB and is almost idle, so home gets its 8GiB back.
Its link is worse: while it is offline there is no CI, but nothing live stops.
The VM gets 120GiB there: Ubuntu had left half of the SSD unallocated, and since
2026-12-28 the root volume takes all of it (`lvextend -r -l +100%FREE`).

```bash
# 1. Make the runners there. home's stay registered under their own names.
infra/ci-runner/setup.sh server317@317server BenMcD23/DofE-app squadron 120GiB
# 2. Stop home's, also after a reboot and at 04:40, so that jobs go to squadron.
ssh ben@home-server 'sudo systemctl disable --now ci-restart.timer && sudo incus config set ci boot.autostart=false && sudo incus stop ci'
# 3. Run all of the CI, with the Android build. To go back, stop squadron's the same way and:
ssh ben@home-server 'sudo incus config set ci boot.autostart=true && sudo incus start ci && sudo systemctl enable --now ci-restart.timer'
```

Delete home's VM only when squadron has done well for a week or so.
