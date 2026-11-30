#!/usr/bin/env bash

#####################################################################
# Regenerate SSH host keys on first boot (otherwise SSH does not    #
# work: "Connection closed by ... port 22")                         #
#####################################################################
tee /etc/rc.local >/dev/null <<EOL
#!/bin/sh -e
#
# rc.local
#
# This script is executed at the end of each multiuser runlevel.
# Make sure that the script will "" on success or any other
# value on error.
#
# In order to enable or disable this script just change the execution
# bits.
#

# By default this script does nothing.
[ ! -f /etc/ssh/ssh_host_rsa_key ] && DEBIAN_FRONTEND=noninteractive dpkg-reconfigure openssh-server
exit 0
EOL

##############################################
# Don't forget to make the script executable #
##############################################
chmod +x /etc/rc.local

#####################################################################
# Reset /etc/machine-id (as it is used to request IP using DHCP)    #
#####################################################################
truncate -s0 /etc/machine-id
cloud-init clean --machine-id

################
# Clean up APT #
################
export DEBIAN_FRONTEND=noninteractive

apt-get autoremove
apt-get clean

#############################
# Clean up temp directories #
#############################
rm -rf /tmp/*
rm -rf /var/tmp/*

#################
# Clean up logs #
#################

logs=(
    "alternatives.log"
    "auth.log"
    "bootstrap.log"
    "cloud-init.log"
    "cloud-init-output.log"
    "dpkg.log"
    "kern.log"
    "lastlog"
    "syslog"
    "wtmp"
)

for log in ${logs[@]}; do
    if [ -f /var/log/$log ]; then
        truncate -s0 /var/log/$log
    fi
done

rm -rf /var/log/journal/*

#####################
# Clean up SSH keys #
#####################
rm -f /etc/ssh/ssh_host_*

####################
# Clean up history #
####################
history -c && history -w
