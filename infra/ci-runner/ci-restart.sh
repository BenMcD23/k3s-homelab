#!/bin/sh
# The VM keeps memory that a job once used until it starts again. Not while a job runs.
if incus exec ci -- pgrep -f Runner.Worker >/dev/null; then echo "A job is running: not tonight"; exit 0; fi
incus restart ci --timeout 120 || incus restart ci --force
