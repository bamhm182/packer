#cloud-config

autoinstall:
  apt:
    preserve_sources_list: false
    primary:
      - arches: [amd64, i386]
        uri: https://archive.ubuntu.com/ubuntu
      - arches: [default]
        uri: https://ports.ubuntu.com
  chpasswd:
    expire: false
    hashed: true
    list:
      - ${privileged_username}:${privileged_password_hash}
  disable_root: false
  early-commands:
    - systemctl status 'sshd.service' && systemctl disable --now 'sshd.service' || true
    - systemctl status 'sshd.socket'  && systemctl disable --now 'sshd.socket'  || true
  # No standard user: the image ships root only; create your own user after cloning.
  # A "user-data" section instead of "identity" (without which the installer stops to ask for a user), and
  # "users: []" keeps cloud-init on the installed system from creating the distro's default user ("ubuntu").
  user-data:
    hostname: ${hostname}
    disable_root: false
    users: []
  keyboard:
    layout: us
    variant: ""
  locale: en_US
  network:
    network:
      version: 2
      ethernets:
        en-all:
          match:
            name: "en*"
          dhcp4: true
          dhcp-identifier: mac
          optional: true
        eth-all:
          match:
            name: "eth*"
          dhcp4: true
          dhcp-identifier: mac
          optional: true
  # qemu-guest-agent: Packer's proxmox-iso builder finds the build VM's address only through the guest agent,
  # so it must run on the installed system's first boot, before any provisioner script
%{ if try(install_guest_agent, true) ~}
  packages:
    - qemu-guest-agent
%{ endif ~}
  ssh:
    install-server: true
    authorized-keys: []
    allow-pw: true
  late-commands:
    - sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /target/etc/ssh/sshd_config
    - chroot /target usermod -p '${privileged_password_hash}' ${privileged_username}
    # Under UEFI, some releases leave the install media first in the boot order; make the next boot use the installed system
    - |
      if [ -d /sys/firmware/efi ]; then
        n=$(curtin in-target --target=/target -- efibootmgr | sed -n 's/^Boot\([0-9A-Fa-f]*\)\* ubuntu.*/\1/p' | head -n 1)
        [ -z "$n" ] || curtin in-target --target=/target -- efibootmgr -n "$n"
      fi
  storage:
    layout:
      name: direct
  version: 1
