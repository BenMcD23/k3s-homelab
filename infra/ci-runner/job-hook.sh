#!/bin/bash
# Before and after each job: nothing that it started stays, and the caches stay small. The disk is shared by both runners.
ids=$(docker ps -aq); [ -z "$ids" ] || docker rm -f $ids >/dev/null
# The token of a job ends with it. Left behind, it makes the registry refuse even public images to the jobs after it.
docker logout ghcr.io >/dev/null
docker volume prune -af >/dev/null
docker network prune -f >/dev/null
# What a job built has a tag, and no later job uses it: the build cache is what makes the next build quick. What was
# downloaded is pinned by its digest, has no tag, and stays. So does the builder of buildx.
docker images --format '{{.Repository}}:{{.Tag}}' | grep -vE ':<none>$|^moby/buildkit:' | xargs -r docker rmi -f >/dev/null
docker image prune -f >/dev/null
docker builder prune -af --max-used-space 10GB >/dev/null
# Past 70% of the disk, the caches go as well.
[ "$(df --output=pcent /var/lib/docker | tail -1 | tr -dc 0-9)" -lt 70 ] || docker system prune -af >/dev/null
exit 0
