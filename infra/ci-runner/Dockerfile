# Close enough to GitHub's ubuntu-24.04 for the workflows of DofE-app.
FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential ca-certificates curl git iptables jq libicu74 openjdk-21-jdk-headless openssl python3 shellcheck sudo unzip wget xz-utils zip zstd \
  && curl -fsSL https://get.docker.com | sh && rm -rf /var/lib/apt/lists/*
RUN useradd --create-home --uid 1001 --groups docker,sudo runner && echo 'runner ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/runner

# The build of the Android app fetches the rest of the SDK here by itself.
ENV ANDROID_HOME=/home/runner/android ANDROID_SDK_ROOT=/home/runner/android JAVA_HOME_21_X64=/usr/lib/jvm/java-21-openjdk-amd64 \
  RUNNER_TOOL_CACHE=/home/runner/tools ACTIONS_RUNNER_HOOK_JOB_STARTED=/opt/job-hook.sh ACTIONS_RUNNER_HOOK_JOB_COMPLETED=/opt/job-hook.sh
RUN curl -fsSLo /tmp/sdk.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip \
  && unzip -q /tmp/sdk.zip -d /opt/android-tools && rm /tmp/sdk.zip

# It updates itself afterwards, in the volume.
ARG RUNNER_VERSION=2.339.1
RUN mkdir /opt/runner && curl -fsSL "https://github.com/actions/runner/releases/download/v$RUNNER_VERSION/actions-runner-linux-x64-$RUNNER_VERSION.tar.gz" | tar xz -C /opt/runner
COPY --chmod=755 entrypoint.sh job-hook.sh /opt/
ENTRYPOINT ["/opt/entrypoint.sh"]
