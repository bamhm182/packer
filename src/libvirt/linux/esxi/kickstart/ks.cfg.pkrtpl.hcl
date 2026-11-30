# ESXi Kickstart — minimal unattended install with SSH

# System
vmaccepteula
reboot

# Auth
rootpw ${privileged_password}

# Disk
install --firstdisk --overwritevmfs

# Network
network --bootproto=dhcp --device=vmnic0

# SSH is off by default and ESXi has no other way in for Packer, so it has to be switched on here.
# QEMU's vmxnet3 does not fill in the checksums ESXi offloads to it, so TCP replies (SSH included)
# are dropped until the offloads are off; 00-configure.sh makes that last across reboots
%firstboot --interpreter=busybox
esxcli network nic cso set -e 0 -n vmnic0
esxcli network nic tso set -e 0 -n vmnic0
vim-cmd hostsvc/enable_ssh
vim-cmd hostsvc/start_ssh
