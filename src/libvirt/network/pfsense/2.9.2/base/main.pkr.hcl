locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/emojis/1f6e1-fe0f.png"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  # Both answer on WAN
  services = {
    "Web UI" = { proto = "https", port = 443 }
    "SSH"    = { proto = "ssh", port = 22 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = ["no-coder-agent"]

  # admin, not root: admin logs in to the web UI, and its SSH session is the console menu.
  # root shares its password (pfSense copies admin's to root) and its shell is /bin/sh.
  privileged_username = "admin"

  # What /etc/version must say once installed: the Netgate Installer offers the current release
  # first, so a newer one would otherwise end up in an image named after this one
  expected_version = "2.9.2-RELEASE"
}

packer {
  required_plugins {
    qemu = {
      version = ">= 1.1.4"
      source  = "github.com/hashicorp/qemu"
    }
  }
}

locals {
  # ~~~ Template ~~~

  platform = basename(dirname(dirname(dirname(abspath(path.root)))))  # e.g. "network"
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "pfsense"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "2-9-2"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "pfSense CE 2.9.2 (Base)"

  # The Netgate Installer: an online installer that downloads pfSense from Netgate during the
  # install, so the build needs internet access. It sits behind a (free) Netgate Store account
  # checkout, so it is looked for in the ISO directories only (no download URLs)
  iso_path     = "network/pfsense/netgate-installer-v1.2-RELEASE-amd64.iso"
  iso_checksum = "sha256:f55dc289eeda16c9698db092c93b3f26a36fdacaadc4fab67876530bd3aeae96"

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  distro_dir = abspath("${path.root}/../../")
}

source "qemu" "vm" {
  vm_name          = "${local.template_name}_${local.hostname}.qcow2"
  output_directory = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"

  disk_interface = "virtio"
  disk_size      = var.disk_size
  format         = "qcow2"
  memory         = var.memory
  cpus           = var.cpus

  headless     = true
  accelerator  = "kvm"
  machine_type = "q35"
  net_device   = "virtio-net"

  vnc_bind_address = "0.0.0.0"

  # UEFI firmware; the NVRAM is not kept, so images must boot from the removable-media path (EFI/BOOT/BOOTX64.EFI)
  efi_boot          = true
  efi_drop_efivars  = true
  efi_firmware_code = var.efi_firmware_code
  efi_firmware_vars = var.efi_firmware_vars

  # root has admin's password (pfSense copies it) and /bin/sh, which the provisioners need
  ssh_username = "root"
  ssh_password = var.privileged_password
  ssh_timeout  = "45m"

  iso_urls = [
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ]
  iso_checksum = local.iso_checksum

  # The Netgate Installer has no unattended mode, so walk it: accept the notice, Install, OK the
  # network notice, WAN on vtnet0 (the only NIC) by DHCP, Continue with no LAN, then (after it
  # reaches Netgate) Install CE rather than Plus. Installation Options: File System toggles ZFS to
  # UFS and returns to Continue; the only disk; Yes; the first version offered (the current one,
  # checked against local.expected_version in 00-configure.sh). The download and install took
  # about 4.5 minutes; its details screen and then Reboot each want Enter. The installer writes WAN
  # into the installed config, so first boot asks nothing and the console shows the menu without a
  # login: 8 (Shell) runs setup.sh from the SETUP CD. Every wait is far longer than its step,
  # since early keys are lost.
  boot_wait = "60s"
  boot_command = [
    "<enter><wait5s>",
    "<enter><wait5s>",
    "<enter><wait10s>",
    "<enter><wait5s>",
    "<enter><wait5s>",
    "<enter><wait90s>",
    "<enter><wait5s>",
    "<down><enter><wait3s>",
    "<enter><wait5s>",
    "<enter><wait5s>",
    "<enter><wait120s>",
    "<enter><wait900s>",
    "<enter><wait5s>",
    "<enter><wait150s>",
    "8<enter><wait5s>",
    "mount_cd9660 /dev/iso9660/SETUP /mnt && sh /mnt/setup.sh<enter>"
  ]
  shutdown_command = "shutdown -p now"

  cd_content = {
    "/setup.sh" = templatefile("${local.distro_dir}/setup/setup.sh.pkrtpl.hcl", {
      "hostname"                 = local.hostname,
      "privileged_password_hash" = bcrypt(var.privileged_password),
    })
  }
  cd_label = "SETUP"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell" {
    execute_command   = "env {{ .Vars }} sh '{{ .Path }}'"
    environment_vars  = ["EXPECTED_VERSION=${local.expected_version}"]
    expect_disconnect = true
    scripts = [
      "${local.distro_dir}/scripts/00-configure.sh",
    ]
  }

  provisioner "shell" {
    execute_command = "sh '{{ .Path }}'"
    pause_before    = "30s"
    scripts = [
      "${local.distro_dir}/scripts/99-cleanup.sh",
    ]
  }

  post-processor "shell-local" {
    script = "${local.src_dir}/libvirt/scripts/post-process.sh"
    environment_vars = [
      "TEMPLATE_NAME=${local.template_name}",
      "HOSTNAME=${local.hostname}",
      "PRETTY_NAME=${local.pretty_name}",
      "ICON=${local.icon}",
      "BUILD_TIME=${local.build_time}",
      "PRIVILEGED_USER=${local.privileged_username}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
      "SERVICES=${jsonencode(local.services)}",
      "CAPABILITIES=${jsonencode(local.capabilities)}",
      "FIRMWARE=efi",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
