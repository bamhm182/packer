# FreeBSD bsdinstall script — minimal unattended install with SSH

# Disk: no swap partition after root, so growfs can grow / into a resized disk
PARTITIONS="vtbd0 GPT { 260M efi, auto freebsd-ufs / }"
# Packages: disc1 ships pkgbase packages instead of distribution sets; install them from its offline
# repo (the kernel is always included), since the installer environment has no network
export COMPONENTS="base"
export BSDINSTALL_PKG_REPOS_DIR="/usr/freebsd-packages/repos/"
# Boot: create the UEFI boot entry as the interactive installer does, otherwise the build VM reboots
# into the install CD instead of the installed system
export BSDINSTALL_CONFIGCURRENT="yes"
export nonInteractive="YES"

#!/bin/sh
# Runs chrooted into the installed system

# Network
sysrc hostname="${hostname}"
sysrc ifconfig_DEFAULT="DHCP"

# Auth
printf '%s\n' '${privileged_password}' | pw usermod -n root -h 0

# SSH
sed -i '' -E 's/^#?PermitRootLogin.*$/PermitRootLogin yes/' /etc/ssh/sshd_config
sysrc sshd_enable="YES"
