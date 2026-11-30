#!/bin/vbash
# Runs as vyos. VyOS ships no QEMU guest agent, which the host needs
# to find the VM's address. Installs Debian's (VyOS is bookworm
# underneath) and liburing2, the one library it needs that VyOS lacks, which
# fetch-debs.sh uploaded to /tmp. Its udev rule starts it when the agent's
# virtio port is there; the build VM has none. The installed image keeps it
# across reboots; a new VyOS image (add system image) does not.
set -eu

sudo dpkg -i /tmp/liburing2_*.deb /tmp/qemu-guest-agent_*.deb
rm -f /tmp/*.deb
/usr/sbin/qemu-ga --version
