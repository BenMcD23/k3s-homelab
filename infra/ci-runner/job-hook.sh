#!/bin/bash
# Before and after each job: nothing that it started stays, and the caches stay small. The disk is shared by both runners.
ids=$(docker ps -aq); [ -z "$ids" ] || docker rm -f $ids >/dev/null
# The token of a job ends with it. Left behind, it makes the registry refuse even public images to the jobs after it.
docker logout ghcr.io >/dev/null
docker volume prune -af >/dev/null
docker network prune -f >/dev/null
docker image prune -af --filter until=168h >/dev/null
docker builder prune -af --max-used-space 5GB >/dev/null
# A week is too long to keep images when a day of jobs can fill the disk. Past 70%, the caches go.
[ "$(df --output=pcent /var/lib/docker | tail -1 | tr -dc 0-9)" -lt 70 ] || docker system prune -af >/dev/null
exit 0
