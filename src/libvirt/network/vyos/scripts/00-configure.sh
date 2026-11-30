#!/bin/vbash
# Runs as vyos. The installer copied the live system's saved config: eth0 on
# DHCP (WAN) and SSH. No set -e: script-template returns non-zero while it
# sets up, so each step checks for itself, and fails with "builtin exit"
# (script-template makes exit the config-mode command). The hostname comes in as
# IMAGE_HOSTNAME, since bash sets HOSTNAME itself and script-template re-runs
# this script in a new shell (sg vyattacfg).
source /opt/vyatta/etc/functions/script-template

[ -n "${IMAGE_HOSTNAME}" ] || { echo "IMAGE_HOSTNAME is not set" >&2; builtin exit 1; }

#################
# Configuration #
#################
configure
set system host-name "${IMAGE_HOSTNAME}"
# SSH on every address, password logins (Packer logs in as vyos with one)
set service ssh port 22
commit || builtin exit 1
save || builtin exit 1
exit
