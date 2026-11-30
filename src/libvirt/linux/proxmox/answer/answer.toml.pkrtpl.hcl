# Proxmox VE automated-install answer file — minimal unattended install with SSH
# https://pve.proxmox.com/wiki/Automated_Installation

[global]
keyboard = "${keyboard}"
country = "${country}"
fqdn = "${fqdn}"
mailto = "${mailto}"
timezone = "${timezone}"
root-password = "${root_password}"
reboot-on-error = false

[network]
source = "from-dhcp"

[disk-setup]
filesystem = "ext4"
disk_list = ["vda"]
