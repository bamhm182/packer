#!/bin/bash

# Update the box
export DEBIAN_FRONTEND=noninteractive

apt-get -y update
apt-get -y full-upgrade # Rolling release: packages are replaced, not just upgraded

# Base tools
apt-get -y install \
    cloud-init \
    curl \
    net-tools \
    qemu-guest-agent \
    traceroute \
    vim \
    wget

# Kali's default toolset, without a desktop
apt-get -y install kali-linux-headless

# Configure SSHD

sed -i -E 's/^#?PermitRootLogin.*$/PermitRootLogin yes/g' /etc/ssh/sshd_config
systemctl enable ssh.service

# Configure Cloud-Init on Each Boot

cat > /etc/systemd/system/cloud-init-prep.service << 'EOT'
[Unit]
Description=Prepare cloud-init for fresh run
DefaultDependencies=no
Before=cloud-init-local.service
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/bin/rm -rf /var/lib/cloud/instance /var/lib/cloud/instances

[Install]
WantedBy=cloud-init-local.service
EOT

systemctl daemon-reload
systemctl enable cloud-init-prep.service

# Configure Networking

# DHCP on whichever eth* interface the VM is given (kali-defaults turns off predictable interface names). The
# config cloud-init generates adds a DHCPv6 stanza Kali has no client for, which fails networking.service.
cat > /etc/network/interfaces << 'EOT'
source /etc/network/interfaces.d/*

auto lo
iface lo inet loopback

auto /eth*/=lan
iface lan inet dhcp
EOT

rm -f /etc/network/interfaces.d/50-cloud-init
echo 'network: {config: disabled}' > /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg

# Configure Console
systemctl enable serial-getty@ttyS0.service
