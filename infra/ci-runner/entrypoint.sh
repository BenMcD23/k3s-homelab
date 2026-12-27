#!/bin/bash
set -euo pipefail
rm -f /var/run/docker.pid /var/run/docker/containerd/containerd.pid
dockerd >/var/log/dockerd.log 2>&1 &
for _ in $(seq 60); do docker info >/dev/null 2>&1 && break; sleep 1; done

cd /home/runner
if [ ! -e actions/.runner ]; then
  [ -d actions ] || cp -r /opt/runner actions
  mkdir -p android tools && chown runner:runner /home/runner && chown -R runner:runner actions android tools
  yes | sudo -u runner /opt/android-tools/cmdline-tools/bin/sdkmanager --sdk_root=/home/runner/android --licenses >/dev/null || true
  (cd actions && sudo -u runner ./config.sh --unattended --replace --url "https://github.com/$REPO" --token "$RUNNER_TOKEN" \
    --name "$(hostname)" --no-default-labels --labels "self-hosted,$LABELS")
fi
unset RUNNER_TOKEN
# The Android build otherwise compiles as much at once as there are processors, and runs out of memory beside the tests of "light".
# These win over the settings of the project.
sudo -u runner mkdir -p .gradle
printf '%s\n' org.gradle.parallel=false org.gradle.workers.max=2 kotlin.daemon.jvmargs=-Xmx1g | sudo -u runner tee .gradle/gradle.properties >/dev/null
cd actions
exec sudo -u runner --preserve-env=ANDROID_HOME,ANDROID_SDK_ROOT,JAVA_HOME_21_X64,RUNNER_TOOL_CACHE,ACTIONS_RUNNER_HOOK_JOB_STARTED,ACTIONS_RUNNER_HOOK_JOB_COMPLETED ./run.sh
