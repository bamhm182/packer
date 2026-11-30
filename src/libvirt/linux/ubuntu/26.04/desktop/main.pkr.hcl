locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/icon/ubuntu.svg"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "SSH" = { proto = "ssh", port = 22 }
    "RDP" = { proto = "rdp", port = 3389 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = []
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
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "ubuntu"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "26-04"
  variant  = basename(abspath(path.root))                             # e.g. "desktop"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "Ubuntu 26.04 (Desktop)"

  iso_path     = "linux/ubuntu/ubuntu-26.04.1-live-server-amd64.iso"
  iso_checksum = "sha256:cc8a95cde20f6ced61a322420de00f10cc3c90ced545daa46cb9c1a117f1d927"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://releases.ubuntu.com/26.04/ubuntu-26.04.1-live-server-amd64.iso",
    "https://old-releases.ubuntu.com/releases/26.04/ubuntu-26.04.1-live-server-amd64.iso",
  ]

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  common_dir = "${local.src_dir}/common/${local.platform}/${local.distro}"            # Installer config and scripts, shared with other providers
  serial_log = "${var.build_dir}/${local.template_name}_${local.hostname}.serial.log" # Installer/boot console output; overwritten each build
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

  qemuargs = [
    ["-serial", "file:${local.serial_log}"],
  ]

  ssh_username = var.privileged_username
  ssh_password = var.privileged_password
  ssh_timeout  = "30m"

  # First match wins: the shared ISO directory, then the download directory, then the internet (saved to the download directory)
  iso_urls = concat([
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ], local.iso_sources)
  iso_target_path  = "${pathexpand(var.iso_download_dir)}/${local.iso_path}"
  iso_checksum     = local.iso_checksum
  boot_wait        = "10s"
  boot_command     = jsondecode(templatefile("${local.src_dir}/common/linux/boot/subiquity.pkrtpl.hcl", {}))
  shutdown_command = "shutdown -P now"

  cd_content = {
    "/meta-data" = templatefile("${local.common_dir}/cloud-init/meta-data.pkrtpl.hcl", {}),
    "/user-data" = templatefile("${local.common_dir}/cloud-init/user-data.pkrtpl.hcl", {
      "hostname"                 = local.hostname,
      "privileged_username"      = var.privileged_username,
      "install_guest_agent"      = true,
      "privileged_password_hash" = bcrypt(var.privileged_password),
    })
  }
  cd_label = "cidata"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell" {
    execute_command = "'{{ .Path }}'"
    scripts = [
      "${local.common_dir}/scripts/00-configure.sh",
      "${local.common_dir}/scripts/20-desktop-xfce.sh",
      "${local.src_dir}/common/linux/scripts/50-osc-disable.sh",
      "${local.common_dir}/scripts/99-cleanup.sh",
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
