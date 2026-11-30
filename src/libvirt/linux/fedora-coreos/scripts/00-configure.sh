#!/bin/sh
set -eu

# Fedora CoreOS is image-based: the OS is updated as a whole by rpm-ostree and
# extra packages are layered on top. The live ISO installs the stream's current
# build, so there is nothing to update here.

# Guest agent (reports the address to libvirt); FCOS does not ship it, so it is
# layered on top of the OS and takes effect from the next boot
rpm-ostree install --idempotent qemu-guest-agent

# Zincati applies new releases and reboots on its own; a VM should not
# reboot under its user, so updates are left to `rpm-ostree upgrade`
mkdir -p /etc/zincati/config.d
cat > /etc/zincati/config.d/90-disable-auto-updates.toml << 'EOT'
[updates]
enabled = false
EOT

# Configure Console
systemctl enable serial-getty@ttyS0.service
