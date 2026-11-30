# Rocky Linux Kickstart — bare minimum unattended install that root can SSH into.
# Everything else is done by the provisioner scripts.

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

# Auth (--allow-ssh: root password login over SSH is off by default)
rootpw --plaintext --allow-ssh ${privileged_password}

# Disk
zerombr
clearpart --all --initlabel
autopart --type=plain --nohome

# Repositories
# The minimal ISO carries only the minimal environment, not qemu-guest-agent (AppStream), so add the
# online repositories for the packages below
repo --name=BaseOS --mirrorlist=https://mirrors.rockylinux.org/mirrorlist?arch=x86_64&repo=BaseOS-10
repo --name=AppStream --mirrorlist=https://mirrors.rockylinux.org/mirrorlist?arch=x86_64&repo=AppStream-10

# Packages
# qemu-guest-agent: Packer's proxmox-iso builder finds the build VM's address only through the guest agent,
# so it must run on the installed system's first boot, before any provisioner script
%packages
@^minimal-environment
openssh-server
qemu-guest-agent
%end
