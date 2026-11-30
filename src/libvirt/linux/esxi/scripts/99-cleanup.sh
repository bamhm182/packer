#!/bin/sh
set -eu

# vmk0 keeps the MAC address of the NIC it was installed on, which a clone will not have;
# make it follow the hardware MAC so DHCP leases and the host's address match the new NIC
esxcli system settings advanced set -o /Net/FollowHardwareMac -i 1

# Drop the system UUID so every clone generates its own on first boot
sed -i '/\/system\/uuid/d' /etc/vmware/esx.conf

# ESXi runs from RAM; only what auto-backup.sh saves to the bootbank survives the power off
/sbin/auto-backup.sh
