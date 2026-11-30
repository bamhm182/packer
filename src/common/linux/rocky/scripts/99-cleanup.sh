#!/usr/bin/env bash

#############################################################################
# Remove the serial console settings used to watch the install              #
# (console= kernel args from the boot_command are carried into GRUB config) #
#############################################################################
sed -i -e 's/ *console=ttyS0,115200n8//g' -e 's/ *console=tty0//g' -e 's/^GRUB_TERMINAL=.*/GRUB_TERMINAL_OUTPUT="console"/' -e '/^GRUB_SERIAL_COMMAND=/d' /etc/default/grub
grubby --update-kernel=ALL --remove-args="console=tty0 console=ttyS0,115200n8"
grub2-mkconfig -o /boot/grub2/grub.cfg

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
[ ! -f /etc/ssh/ssh_host_rsa_key ] && ssh-keygen -A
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

#################
# Clean up DNF #
#################
dnf -y autoremove
dnf clean all

#############################
# Clean up temp directories #
#############################
rm -rf /tmp/*
rm -rf /var/tmp/*

#################
# Clean up logs #
#################

logs=(
    "auth.log"
    "boot.log"
    "cloud-init.log"
    "cloud-init-output.log"
    "dnf.log"
    "kern.log"
    "lastlog"
    "messages"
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
