#!/bin/sh
set -eu

# Alpine's installer (setup-alpine) has no answer file that skips its user prompt, so this runs the same
# steps one by one: just enough to install to the disk and reach it over SSH as root.
# It runs in the live environment, from the INSTALLER CD.

setup-keymap us us
setup-hostname ${hostname}
setup-interfaces -a -r
setup-timezone -z UTC
setup-ntp none
setup-apkrepos -c -1
setup-sshd openssh

# -q: no questions; the confirmation to erase the disk is answered anyway
echo y | setup-disk -m sys -q ${disk}

# The installed system's root filesystem is the only ext4 one
mkdir /target
mount "$(blkid | grep 'TYPE="ext4"' | cut -d: -f1 | head -n 1)" /target
mount -t proc proc /target/proc
mount --bind /dev /target/dev
cp /etc/resolv.conf /target/etc/resolv.conf

# Packer finds the VM's address through the guest agent, so it must run on the first boot; sshd takes the
# root password, which is set here since setup-alpine would ask for it
chroot /target apk add --quiet qemu-guest-agent
# setup-disk does not carry the live system's networking service over, so the installed system would have no network
chroot /target rc-update add networking boot
chroot /target rc-update add qemu-guest-agent default
echo 'root:${privileged_password_hash}' | chroot /target chpasswd -e
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' /target/etc/ssh/sshd_config
grep -q '^PermitRootLogin yes' /target/etc/ssh/sshd_config || echo 'PermitRootLogin yes' >> /target/etc/ssh/sshd_config

umount /target/dev /target/proc /target

# setup-disk only installs the removable-media path (EFI/BOOT/BOOTX64.EFI) and writes no boot entry, so the
# firmware would boot the install CD again. Put the disk's EFI partition first in the boot order for this boot;
# the image itself still boots from the removable path
apk add --quiet efibootmgr
mountpoint -q /sys/firmware/efi/efivars || mount -t efivarfs efivarfs /sys/firmware/efi/efivars
efibootmgr --create --disk ${disk} --part 1 --label alpine --loader '\EFI\BOOT\BOOTX64.EFI'
reboot
