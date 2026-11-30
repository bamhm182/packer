#!/bin/sh
set -eu

################################################################
# Grow / into a resized disk on the next boot (/etc/rc)          #
################################################################
touch /.probe.for.growfs

####################################################################
# SSH host keys (regenerated on boot), the host ID and DHCP leases #
####################################################################
rm -f /conf/sshd/ssh_host_*
rm -f /etc/hostid
rm -f /var/db/dhclient.leases.*

############################################
# The config history the build left behind #
############################################
rm -f /conf/backup/*

################
# Clean up pkg #
################
pkg clean -ay

#############################
# Clean up temp directories #
#############################
rm -rf /tmp/*
rm -rf /var/tmp/*

#################
# Clean up logs #
#################
find /var/log -type f -exec truncate -s 0 {} +

####################
# Clean up history #
####################
rm -f /root/.sh_history /root/.history
