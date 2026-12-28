#!/bin/bash
# On the node, as root: Incus, a network without a way into ours, and the VM. Called by setup.sh.
set -euo pipefail
cd "$(dirname "$0")"
disk=${1:?size of the disk, such as 55GiB}

[ -e /dev/kvm ] || { echo "No /dev/kvm: turn on virtualization (VT-x or AMD-V) in the BIOS of this machine" >&2; exit 1; }
if ! { command -v incus && incus info ci; } >/dev/null 2>&1; then
  # Kubernetes evicts pods when less than 5% of the disk is free. A full VM has to leave twice that.
  read -r size free < <(df --block-size=1M --output=size,avail /var/lib | tail -1)
  most=$(((free - size / 10) / 1024))
  [ "${disk%GiB}" -le "$most" ] || { echo "A VM of $disk does not fit: at most ${most}GiB here" >&2; exit 1; }
fi

if ! command -v incus >/dev/null; then
  # Suspended, or apt restarts k3s when a library that it uses is new.
  export NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends incus incus-agent qemu-system-x86 qemu-system-modules-spice qemu-utils ovmf genisoimage dnsmasq-base >/dev/null
fi
incus storage show default >/dev/null 2>&1 || incus storage create default dir

# The internet and nothing else: not the LAN, the tailnet, the cluster or this node. DNS and DHCP of the bridge still work.
incus network acl show ci >/dev/null 2>&1 || incus network acl create ci
incus network acl edit ci <<'ACL'
description: The internet, but no private network
egress:
  - action: reject
    destination: 10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,100.64.0.0/10,169.254.0.0/16
    state: enabled
  - action: allow
    destination: 0.0.0.0/0
    state: enabled
ingress: []
config: {}
ACL
incus network show cibr0 >/dev/null 2>&1 || incus network create cibr0 \
  ipv4.address=10.77.0.1/24 ipv4.nat=true ipv6.address=none security.acls=ci

# ufw (squadron has it) drops what comes in, and the rules of Incus cannot overrule it: the VM would get no address.
if command -v ufw >/dev/null && ufw status | grep -q '^Status: active'; then
  ufw allow in on cibr0 to any port 67 proto udp >/dev/null
  ufw allow in on cibr0 to any port 53 >/dev/null
fi

if ! incus info ci >/dev/null 2>&1; then
  incus init images:ubuntu/24.04/cloud ci --vm --no-profiles --storage default \
    -c limits.cpu=8 -c limits.memory=8GiB -c boot.autostart=true
  incus config device add ci eth0 nic network=cibr0 name=eth0
  incus config device override ci root size="$disk" 2>/dev/null || incus config device set ci root size="$disk"
  # etcd is on the same disk and needs it to be quick.
  incus config device set ci root limits.read=300MB limits.write=150MB
  incus config set ci cloud-init.user-data - <cloud-init.yaml
fi
[ "$(incus list ^ci$ -f csv -c s)" = RUNNING ] || incus start ci
# The VM is in this service. The cluster comes first when both want the processor.
systemctl set-property incus.service CPUWeight=20

install -m 755 ci-restart.sh /usr/local/sbin/ci-restart
install -m 644 ci-restart.service ci-restart.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --quiet --now ci-restart.timer

for _ in $(seq 60); do incus exec ci -- true 2>/dev/null && break; sleep 3; done
incus exec ci -- cloud-init status --wait >/dev/null || incus exec ci -- cloud-init status --long
incus exec ci -- docker info --format 'Docker {{.ServerVersion}}, {{.NCPU}} processors'
