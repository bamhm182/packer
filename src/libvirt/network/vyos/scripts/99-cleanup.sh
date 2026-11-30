#!/bin/vbash
# Runs as vyos. No set -e: script-template returns non-zero while it sets up,
# so each step checks for itself, and fails with "builtin exit" (script-template
# makes exit the config-mode command). The last command's status is the
# script's.
source /opt/vyatta/etc/functions/script-template

[ -n "${PRIVILEGED_PASSWORD}" ] || { echo "PRIVILEGED_PASSWORD is not set" >&2; builtin exit 1; }

#############################################################################
# The build NIC's MAC, and the vyos user's real password (the installer got #
# a placeholder; Packer's session survives the change)                      #
#############################################################################
configure
if cli-shell-api existsActive interfaces ethernet eth0 hw-id; then
  delete interfaces ethernet eth0 hw-id
fi
set system login user vyos authentication plaintext-password "${PRIVILEGED_PASSWORD}"
commit || builtin exit 1
save || builtin exit 1
exit

##############################################################################
# Interface names VyOS recorded for the build NIC: a new VM's NICs get      #
# names afresh on its first boot, in PCI order (WAN first)                   #
##############################################################################
sudo rm -f /config/interface-mapping.json

#########################################################
# SSH host keys (VyOS makes new ones when SSH starts),  #
# machine ID, DHCP leases                               #
#########################################################
sudo rm -f /etc/ssh/ssh_host_*
sudo truncate -s 0 /etc/machine-id
sudo rm -f /var/lib/dhcp/*.leases /config/dhcp/*.leases 2>/dev/null

#################
# Clean up logs #
#################
sudo journalctl --rotate >/dev/null 2>&1
sudo journalctl --vacuum-time=1s >/dev/null 2>&1
sudo find /var/log -type f -exec truncate -s 0 {} +

####################
# Clean up history #
####################
rm -f ~/.bash_history
# (No "exit 0" here: script-template makes exit the config-mode command)
