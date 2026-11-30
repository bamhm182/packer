locals {
  # ~~~ Metadata ~~~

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

  platform = basename(dirname(dirname(dirname(abspath(path.root))))) # e.g. "windows"

  template_name = "libvirt-${local.platform}"
  hostname      = "w10-22h2-base" # Windows NETBIOS name must be <=15 characters
  pretty_name   = "Windows 10 22H2 (Base)"

  iso_path     = "windows/10/Win10_22H2_English_x64v1.iso"
  iso_checksum = "sha256:a6f470ca6d331eb353b815c043e327a347f594f37ff525f17764738fe812852e"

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

  # UEFI firmware
  efi_boot          = true
  efi_drop_efivars  = true
  efi_firmware_code = var.efi_firmware_code
  efi_firmware_vars = var.efi_firmware_vars

  qemuargs = [
    ["-cdrom", local.virtio_iso],
    ["-device", "qemu-xhci"]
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

  # Windows 10's inbox OpenSSH gives PowerShell a console it cannot read ("Access is denied"
  # reading the console output buffer), which breaks progress and CIM cmdlets. Running each
  # script as a scheduled task via elevated_user keeps PowerShell off the SSH console.
  provisioner "powershell" {
    elevated_user     = var.privileged_username
    elevated_password = var.privileged_password
    scripts = [
      "${local.release_dir}/scripts/00-configure.ps1",
      "${local.release_dir}/scripts/10-cloudbase.ps1"
    ]
  }

  # Pass 1
  provisioner "powershell" {
    elevated_user     = var.privileged_username
    elevated_password = var.privileged_password
    scripts           = ["${local.release_dir}/scripts/20-update.ps1"]
    valid_exit_codes  = [0, 2300218]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  # Pass 2 — picks up updates that depend on pass 1
  provisioner "powershell" {
    elevated_user     = var.privileged_username
    elevated_password = var.privileged_password
    scripts           = ["${local.release_dir}/scripts/20-update.ps1"]
    valid_exit_codes  = [0, 2300218]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  # Pass 3 — final sweep
  provisioner "powershell" {
    elevated_user     = var.privileged_username
    elevated_password = var.privileged_password
    scripts           = ["${local.release_dir}/scripts/20-update.ps1"]
    valid_exit_codes  = [0, 2300218]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  # Windows disables vioscsi at every boot without a virtio-scsi device
  # (StartOverride), so a virtio-scsi root disk fails with
  # INACCESSIBLE_BOOT_DEVICE. Clearing it must be the last step before
  # shutdown: with an empty controller attached for the build instead, the
  # VM hangs on the reboots that finish installing updates
  provisioner "powershell" {
    inline = ["Remove-Item -Path 'HKLM:\\SYSTEM\\CurrentControlSet\\Services\\vioscsi\\StartOverride' -Recurse -Force -ErrorAction SilentlyContinue"]
  }

  post-processor "shell-local" {
    script = "${local.src_dir}/libvirt/scripts/post-process.sh"
    environment_vars = [
      "TEMPLATE_NAME=${local.template_name}",
      "HOSTNAME=${local.hostname}",
      "PRETTY_NAME=${local.pretty_name}",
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
