#!/bin/sh
# ESXi's shell is BusyBox ash, and its configuration is changed through esxcli / vim-cmd
set -eu

# Hostname
esxcli system hostname set --host="${HOSTNAME}"

# QEMU's vmxnet3 does not fill in offloaded checksums, so TCP to the host only works with checksum
# and segmentation offload off. esxcli does not keep these across reboots, so local.sh (run on every
# boot) turns them off for each NIC
sed -i '/^exit 0/i\
for nic in $(esxcli network nic list | awk '"'"'NR > 2 { print $1 }'"'"'); do\
  esxcli network nic cso set -e 0 -n "$nic"\
  esxcli network nic tso set -e 0 -n "$nic"\
done' /etc/rc.local.d/local.sh

# Keep SSH and the ESXi Shell enabled, without the "shell is enabled" warning in the UI
vim-cmd hostsvc/enable_ssh
vim-cmd hostsvc/enable_esx_shell
esxcli system settings advanced set -o /UserVars/SuppressShellWarning -i 1
