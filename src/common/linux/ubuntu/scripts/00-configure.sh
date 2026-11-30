#!/bin/bash

# Update the box
export DEBIAN_FRONTEND=noninteractive

apt-get -y update
apt-get -y upgrade

# Base tools
apt-get -y install \
    cloud-init \
    curl \
    git \
    net-tools \
    qemu-guest-agent \
    traceroute \
    vim \
    wget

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

# Configure Console
systemctl enable serial-getty@ttyS0.service 

#echo 'LABEL=home /home ext4 x-systemd.growfw 0 2' >> /etc/fstab
