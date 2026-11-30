# Kali preseed — minimal unattended install with SSH (Kali tools are added by scripts/00-configure.sh)

# Locale
d-i debian-installer/locale string en_US.UTF-8
d-i keyboard-configuration/xkb-keymap select us

# Network
d-i netcfg/choose_interface select auto
d-i netcfg/get_hostname string ${hostname}
d-i netcfg/get_domain string localdomain
d-i netcfg/wireless_wep string

# Mirror: Kali's CDN rather than the http.kali.org redirector, which sends each request to a random mirror and
# sometimes to one that does not answer; the installer's apt check then fails with "Bad archive mirror"
d-i mirror/country string manual
d-i mirror/http/hostname string kali.download
d-i mirror/http/directory string /kali
d-i mirror/http/proxy string
d-i mirror/suite string kali-rolling
d-i mirror/codename string kali-rolling
d-i apt-setup/non-free boolean true
d-i apt-setup/contrib boolean true
d-i apt-setup/disable-cdrom-entries boolean true
d-i apt-setup/enable-source-repositories boolean false

# Users
d-i passwd/root-login boolean true
d-i passwd/root-password password ${privileged_password}
d-i passwd/root-password-again password ${privileged_password}
d-i passwd/make-user boolean false

# Clock
d-i clock-setup/utc boolean true
d-i time/zone string UTC
d-i clock-setup/ntp boolean true

# Detach every CD drive except the install media (the preseed CD and any empty drive);
# otherwise apt-cdrom scans them too and package setup fails
d-i partman/early_command string \
  for d in /sys/block/sr*; do \
    grep -q "^/dev/$${d##*/} /cdrom " /proc/mounts || echo 1 > $d/device/delete; \
  done

# Disk
d-i partman-auto/method string regular
d-i partman-lvm/device_remove_lvm boolean true
d-i partman-md/device_remove_md boolean true
d-i partman-auto/choose_recipe select atomic
d-i partman-partitioning/confirm_write_new_label boolean true
d-i partman/choose_partition select finish
d-i partman/confirm boolean true
d-i partman/confirm_nooverwrite boolean true

# Packages
tasksel tasksel/first multiselect standard
# qemu-guest-agent: Packer's proxmox-iso builder finds the build VM's address only through the guest agent,
# so it must run on the installed system's first boot, before any provisioner script
d-i pkgsel/include string openssh-server qemu-guest-agent
d-i pkgsel/upgrade select full-upgrade
popularity-contest popularity-contest/participate boolean false

# Boot loader
d-i grub-installer/only_debian boolean true
d-i grub-installer/with_other_os boolean false
d-i grub-installer/bootdev string default
d-i grub-installer/force-efi-extra-removable boolean true

# Finish
d-i finish-install/reboot_in_progress note

# Post-install
# kali-defaults masks 99-default.link, so the installed system names the NIC eth0 rather than the installer's enp*;
# rename it in the installer's interfaces file so first boot gets DHCP and packer can reach SSH
d-i preseed/late_command string \
  sed -i 's/ enp[0-9a-z]*/ eth0/g' /target/etc/network/interfaces; \
  sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /target/etc/ssh/sshd_config; \
  in-target systemctl enable ssh.service
