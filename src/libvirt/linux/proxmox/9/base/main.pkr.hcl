locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = ""

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "SSH"    = { proto = "ssh", port = 22 }
    "Web UI" = { proto = "https", port = 8006 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = ["hypervisor"]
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

  platform = basename(dirname(dirname(dirname(abspath(path.root)))))  # e.g. "linux"
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "proxmox"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "9"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "Proxmox VE 9 (Base)"

  iso_path     = "linux/proxmox/proxmox-ve_9.2-1.iso"
  iso_checksum = "sha256:4e88fe416df9b527624a175f24c9aa07c714d3332afb1ee3dbf3879573ef2c6c"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://enterprise.proxmox.com/iso/proxmox-ve_9.2-1.iso",
  ]

  proxmox_keyboard = "en-us"
  proxmox_country  = "us"
  proxmox_fqdn     = "${local.hostname}.localdomain"
  proxmox_mailto   = "root@localhost"
  proxmox_timezone = "America/New_York"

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

  ssh_username = var.privileged_username
  ssh_password = var.privileged_password
  ssh_timeout  = "30m"

  # First match wins: the shared ISO directory, then the download directory, then the internet (saved to the download directory)
  iso_urls = concat([
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ], local.iso_sources)
  iso_target_path = "${pathexpand(var.iso_download_dir)}/${local.iso_path}"
  iso_checksum    = local.iso_checksum
  boot_wait       = "10s"
  boot_command = [
    # select Advanced Options
    "<end><enter>",
    # select Install Proxmox VE (Automated)
    "<down><down><down><down><down><enter>",
    # wait for the installer to drop to a shell prompt
    "<wait1m>",
    # fetch the answer file from the proxmox-ais labeled CD and resume the automated install
    "proxmox-fetch-answer partition proxmox-ais >/run/automatic-installer-answers<enter><wait>exit<enter>",
  ]
  shutdown_command = "shutdown -P now"

  cd_content = {
    "/answer.toml" = templatefile("${local.distro_dir}/answer/answer.toml.pkrtpl.hcl", {
      "keyboard"      = local.proxmox_keyboard,
      "country"       = local.proxmox_country,
      "fqdn"          = local.proxmox_fqdn,
      "mailto"        = local.proxmox_mailto,
      "timezone"      = local.proxmox_timezone,
      "root_password" = var.privileged_password,
    })
  }
  cd_label = "proxmox-ais"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell" {
    execute_command = "'{{ .Path }}'"
    scripts = [
      "${local.distro_dir}/scripts/00-configure.sh",
      "${local.distro_dir}/scripts/99-cleanup.sh"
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
      "PRIVILEGED_USER=${var.privileged_username}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
      "SERVICES=${jsonencode(local.services)}",
      "CAPABILITIES=${jsonencode(local.capabilities)}",
      "FIRMWARE=efi",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
