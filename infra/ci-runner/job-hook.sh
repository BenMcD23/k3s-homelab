#!/bin/bash
# Before and after each job: nothing that it started stays, and the caches stay small. The disk is shared by both runners.
ids=$(docker ps -aq); [ -z "$ids" ] || docker rm -f $ids >/dev/null
docker volume prune -af >/dev/null
docker network prune -f >/dev/null
docker image prune -af --filter until=168h >/dev/null
docker builder prune -af --max-used-space 5GB >/dev/null
exit 0
