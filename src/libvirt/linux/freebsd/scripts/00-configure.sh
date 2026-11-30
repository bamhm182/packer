#!/bin/sh
set -eu

# Update the box (base system and packages; pkgbase installs are updated with pkg, not freebsd-update)
env ASSUME_ALWAYS_YES=yes pkg bootstrap
pkg update
pkg upgrade -y

# Base tools
pkg install -y \
  bash \
  curl \
  qemu-guest-agent \
  sudo \
  vim \
  wget

# Configure sudo

echo '%wheel ALL=(ALL:ALL) ALL' > /usr/local/etc/sudoers.d/wheel
chmod 0440 /usr/local/etc/sudoers.d/wheel

# Configure SSHD

sed -i '' -E 's/^#?PermitRootLogin.*$/PermitRootLogin yes/' /etc/ssh/sshd_config
sysrc sshd_enable="YES"

# Configure Guest Agent

sysrc qemu_guest_agent_enable="YES"

# Configure First Boot
# growfs grows / into a resized disk; nuageinit (base-system cloud-init) reads the cidata CD.
# Both are "firstboot" rc scripts, which run only while /firstboot exists (created by 99-cleanup.sh)

sysrc growfs_enable="YES"
sysrc nuageinit_enable="YES"

# Configure Console
sed -i '' -E 's/^(ttyu0[[:space:]].*[[:space:]])(off|onifconsole)([[:space:]].*)$/\1on\3/' /etc/ttys

# Load the 9p driver
# FreeBSD has no virtiofs driver, so the image has the "no-virtiofs" capability: hosts must export
# shared folders over 9p and mount them themselves

sysrc -f /boot/loader.conf virtio_p9fs_load="YES"
