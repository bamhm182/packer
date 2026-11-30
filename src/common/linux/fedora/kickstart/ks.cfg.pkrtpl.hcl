# Fedora Kickstart — minimal unattended install with SSH

# System
text
eula --agreed
reboot

# Locale
lang en_US.UTF-8
keyboard us
timezone UTC

# Network
network --bootproto=dhcp --device=link --activate --onboot=on

# Auth
rootpw --plaintext ${privileged_password}

# Disk
zerombr
clearpart --all --initlabel
autopart --type=plain --nohome

# Packages
# qemu-guest-agent: Packer's proxmox-iso builder finds the build VM's address only through the guest agent,
# so it must run on the installed system's first boot, before any provisioner script
%packages --default
@^server-product-environment
openssh-server
qemu-guest-agent
%end

# Post
%post
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
systemctl enable sshd.service
%end
