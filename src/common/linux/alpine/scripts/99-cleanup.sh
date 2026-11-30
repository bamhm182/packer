#!/bin/sh
set -eu

#####################################################################
# Forget the build's cloud-init run, so each clone's first boot runs  #
# it again (hostname, password, SSH host keys)                        #
#####################################################################
cloud-init clean --logs

#####################################################################
# Remove SSH host keys: sshd makes new ones on each clone's first   #
# start, so every VM gets its own                                   #
#####################################################################
rm -f /etc/ssh/ssh_host_*

#################
# Clean up apk  #
#################
rm -rf /var/cache/apk/*

#############################
# Clean up temp directories #
#############################
rm -rf /tmp/* /var/tmp/*

#################
# Clean up logs #
#################
find /var/log -type f -exec truncate -s0 {} +

####################
# Clean up history #
####################
rm -f /root/.ash_history
