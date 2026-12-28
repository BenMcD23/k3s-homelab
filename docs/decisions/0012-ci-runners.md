# 12. CI runners of our own

## Status
Accepted, 2026-12-27. Amended 2026-12-28: moved from home to squadron (see "The
move from home").

## Context
Expedition Ops (DofE-app) is private, and its full tests and preview builds
need more GitHub Actions minutes than a month includes. When those ran out,
nothing ran at all. The tests start whole Docker stacks, one of them on ports
80 and 443, so they need Docker with elevated rights, on a machine that is also
a node of the cluster.

## Decision
**A virtual machine on squadron** (Incus), not a pod: 8 processors, 8GiB of
memory, 120GiB of disk. A job can take all of it and no more. The rest of the
node comes first for the processor (`CPUWeight`), and how fast the VM may read
and write is limited, because Kubernetes shares the disk.

squadron because it is almost idle and nothing live depends on it. Its link is
the worst of the nodes, but a job that waits harms nobody.

**The VM reaches the internet and nothing else.** An Incus network ACL rejects
every private range: the LAN, the tailnet, the cluster and the node itself.

**Two runners in it**, each a container with a Docker of its own, so that two
stacks can use the same ports. `heavy` takes only the browser tests and the
Android build, so that these never run together. `light` takes the rest. A
third would not be faster: the browser tests alone take about as long as
everything else together.

**They stay, with their caches**, rather than being made anew for each job as
Firecracker-based runners are. squadron is on Wi-Fi, and empty caches would mean
fetching gigabytes each time.

**A hook cleans up around each job** (`job-hook.sh`). Containers, volumes and the
images that the job built go. Downloaded images, which the workflows pin by
digest, and up to 10GB of build cache for each runner stay. Past 70% of the disk,
all of Docker's caches go too.

**Only for private repositories.** In a public one, anybody's pull request
would run code here. `setup.sh` refuses.

## Working with it
```bash
# make it, or rebuild the runners after a change
infra/ci-runner/setup.sh server317@317server BenMcD23/DofE-app squadron 120GiB
ssh server317@317server sudo incus list                       # is it on?
ssh server317@317server sudo incus exec ci -- df -h /         # is it full?
ssh server317@317server sudo incus exec ci -- docker logs runners-heavy-1 --tail 50
```

Rebuild only while no job runs. The runners can show as offline for a few minutes
afterwards, until GitHub drops their old sessions. A job that was queued in that
time can stay queued for good: cancel the run and start it again.

The size counts only when the VM is made. To grow it later, on the node:
`sudo incus stop ci && sudo incus config device set ci root size=150GiB && sudo incus start ci`.

## Consequences
- **No CI while squadron is off or offline.** Jobs wait for up to a day, then fail.
  Nothing live stops.
- **Kubernetes does not know about the 8GiB.** squadron has 16GB and no swap, and
  the SMS API can move there when home is down (ADR 0007), with a limit of 6GiB.
  With a large build at the same time that is tight. The largest process is ended
  first then, which is the VM.
- **The VM keeps memory it once used**, so a timer restarts it at 04:40, unless
  a job is running.
- **One job can leave files for the next**, and both have full rights inside the
  VM. That is accepted for one repository of one owner.

## The move from home
The runners started on home on 2026-12-27, in a VM of 40GiB, soon 55GiB. A day
later that was full: the hook removed only images older than a week, by the date
they were made, so it kept what jobs had built. Docker no longer started, both
runners went offline, and jobs stayed queued.

On 2026-12-28 they moved to squadron. Ubuntu had left more than half of its SSD
unallocated, and the root volume now takes all of it (`lvextend -r -l +100%FREE`).
After all of the CI and an Android build had run there, home's VM, Incus and its
runners on GitHub were removed.

To move again, run `setup.sh` for the other node. Its runners get names of their
own, so both sets can exist at once. When the new ones have run all of the CI,
remove the old:

```bash
# On the old node, as root:
systemctl disable --now ci-restart.timer
rm /etc/systemd/system/ci-restart.{service,timer} /usr/local/sbin/ci-restart
incus delete --force ci && incus network delete cibr0 && incus network acl delete ci
# Then its two runners on GitHub: Settings, Actions, Runners.
```
