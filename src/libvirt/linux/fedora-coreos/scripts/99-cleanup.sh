#!/bin/sh
set -eu

#########################################################################
# Remove the serial console settings used to watch the install          #
# (coreos-installer --append-karg); takes effect from the next boot     #
#########################################################################
rpm-ostree kargs --delete-if-present=console=tty0 --delete-if-present=console=ttyS0,115200n8

#########################################################################
# Remove the "core" account FCOS creates on its own: the image ships    #
# root only (SSH keys for "core" come from Afterburn, which we do not   #
# use). The home directory is under /var/home                           #
#########################################################################
if getent passwd core >/dev/null; then
  userdel --remove core
fi
! getent passwd core >/dev/null

##############################################################################
# Reset /etc/machine-id (as it is used to request IP using DHCP); an empty   #
# file makes systemd generate a new one on the next boot                     #
##############################################################################
truncate -s0 /etc/machine-id

##################################################################
# Clean up SSH host keys; sshd-keygen regenerates them at boot   #
##################################################################
rm -f /etc/ssh/ssh_host_*

###############################
# Clean up rpm-ostree caches #
###############################
rpm-ostree cleanup --base --repomd

#############################
# Clean up temp directories #
#############################
rm -rf /tmp/* /var/tmp/*

#################
# Clean up logs #
#################
rm -rf /var/log/journal/*
truncate -s0 /var/log/lastlog /var/log/wtmp 2>/dev/null || true
