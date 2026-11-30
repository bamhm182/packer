locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/icon/windows.svg"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "SSH" = { proto = "ssh", port = 22 }
    "RDP" = { proto = "rdp", port = 3389 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  # "virtio-scsi": the virtio-scsi controller attached for the build keeps vioscsi enabled at boot
  capabilities = ["needs-host-cpu", "virtio-scsi"]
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

  platform = basename(dirname(dirname(dirname(abspath(path.root))))) # e.g. "windows"

  template_name = "libvirt-${local.platform}"
  hostname      = "w11-base" # Windows NETBIOS name must be <=15 characters
  pretty_name   = "Windows 11 (Base)"

  iso_path     = "windows/11/Win11_25H2_English_x64.iso"
  iso_checksum = "sha256:d141f6030fed50f75e2b03e1eb2e53646c4b21e5386047cb860af5223f102a32"

  virtio_iso_path = "drivers/virtio-win.iso"
  # qemuargs cannot fall back or download, so pick whichever directory holds the drivers ISO
  virtio_iso = fileexists("${var.iso_dir}/${local.virtio_iso_path}") ? "${var.iso_dir}/${local.virtio_iso_path}" : "${pathexpand(var.iso_download_dir)}/${local.virtio_iso_path}"

  # ~~~~~ Host ~~~~~

  build_time  = timestamp()
  src_dir     = abspath("${path.root}/../../../../../")
  release_dir = abspath("${path.root}/../../")
}

source "qemu" "vm" {
  vm_name          = "${local.template_name}_${local.hostname}.qcow2"
  output_directory = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"

  # SATA: on q35, if=ide is the ICH9 AHCI controller (Packer passes "sata" to QEMU as
  # if=sata, which QEMU rejects)
  disk_interface     = "ide"
  disk_detect_zeroes = "unmap"
  disk_size          = var.disk_size
  format             = "qcow2"
  memory             = var.memory
  cpus               = var.cpus
  cpu_model          = "host"

  headless     = true
  accelerator  = "kvm"
  machine_type = "q35"
  net_device   = "virtio-net"

  vnc_bind_address = "0.0.0.0"

  # SSH communicator for Windows
  communicator = "ssh"
  ssh_username = var.privileged_username
  ssh_password = var.privileged_password
  ssh_timeout  = "60m"

  # First match wins: the shared ISO directory, then the download directory (Microsoft only offers session-limited download links)
  iso_urls = [
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ]
  iso_checksum = local.iso_checksum

  # UEFI firmware (required for Windows 11)
  efi_boot          = true
  efi_drop_efivars  = true
  efi_firmware_code = var.efi_firmware_code
  efi_firmware_vars = var.efi_firmware_vars

  qemuargs = [
    ["-cdrom", local.virtio_iso],
    ["-device", "qemu-xhci"],
    # Present during the build so vioscsi stays in use and Windows does not
    # disable it, for hosts that attach the disk via virtio-scsi
    ["-device", "virtio-scsi-pci"]
  ]

  boot_wait = "2s"
  boot_command = [
    "<enter>"
  ]

  shutdown_command = "shutdown /s /t 10 /f /d p:4:1 /c \"Packer build complete\""
  shutdown_timeout = "15m"

  floppy_content = {
    "/autounattend.xml" = templatefile("${path.root}/autounattend.xml.pkrtpl.hcl", {
      "hostname"            = local.hostname,
      "privileged_username" = var.privileged_username,
      "privileged_password" = var.privileged_password,
      "standard_username"   = var.standard_username,
      "standard_password"   = var.standard_password,
    })
  }
}

build {
  sources = ["source.qemu.vm"]

  provisioner "powershell" {
    scripts = [
      "${local.release_dir}/scripts/00-configure.ps1",
      "${local.release_dir}/scripts/10-cloudbase.ps1"
    ]
  }

  # Pass 1
  provisioner "powershell" {
    scripts          = ["${local.release_dir}/scripts/20-update.ps1"]
    valid_exit_codes = [0, 2300218]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  # Pass 2 — picks up updates that depend on pass 1
  provisioner "powershell" {
    scripts          = ["${local.release_dir}/scripts/20-update.ps1"]
    valid_exit_codes = [0, 2300218]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  # Pass 3 — final sweep
  provisioner "powershell" {
    scripts          = ["${local.release_dir}/scripts/20-update.ps1"]
    valid_exit_codes = [0, 2300218]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  post-processor "shell-local" {
    script = "${local.src_dir}/libvirt/scripts/post-process.sh"
    environment_vars = [
      "TEMPLATE_NAME=${local.template_name}",
      "HOSTNAME=${local.hostname}",
      "PRETTY_NAME=${local.pretty_name}",
      "ICON=${local.icon}",
      "BUILD_TIME=${local.build_time}",
      "STANDARD_USER=${var.standard_username}",
      "PRIVILEGED_USER=${var.privileged_username}",
      "STANDARD_PASSWORD=${var.standard_password}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
      "SERVICES=${jsonencode(local.services)}",
      "CAPABILITIES=${jsonencode(local.capabilities)}",
      "FIRMWARE=efi",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
