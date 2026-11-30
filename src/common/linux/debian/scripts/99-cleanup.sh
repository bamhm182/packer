#!/usr/bin/env bash

#############################################################################
# Remove the serial console settings used to watch the install              #
# (console= kernel args from the boot_command are carried into GRUB config) #
#############################################################################
sed -i -e 's/ *console=ttyS0,115200n8//g' -e 's/ *console=tty0//g' -e 's/^GRUB_TERMINAL=/#GRUB_TERMINAL=/' -e 's/^GRUB_SERIAL_COMMAND=/#GRUB_SERIAL_COMMAND=/' /etc/default/grub
update-grub

#################################################################
# Regenerate SSH keys (otherwhise, impossible to log using SSH) #
# Error message: "Connection closed by <address> port 22"       #
#################################################################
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

#####################################################################
# Reset the iSCSI initiator name                                    #
# open-iscsi's postinst writes a random InitiatorName at install    #
# time, so every VM cloned from the image would share it (and iSCSI #
# targets, e.g. Longhorn, reject duplicates). GenerateName=yes has  #
# iscsid's startup-checks.sh make a fresh one on each VM's first    #
# iscsid start.                                                     #
#####################################################################
if [ -f /etc/iscsi/initiatorname.iscsi ] && ! grep -q '^GenerateName=yes' /etc/iscsi/initiatorname.iscsi; then
    printf 'GenerateName=yes\n' > /etc/iscsi/initiatorname.iscsi
    chmod 0600 /etc/iscsi/initiatorname.iscsi
fi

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
history -c
[ -n "$HISTFILE" ] && history -w
true
