locals {
  # ~~~ Metadata ~~~

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "RDP"   = { proto = "rdp", port = 3389 }
    "WinRM" = { proto = "tcp", port = 5985 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  # Coder publishes no agent build for Windows 7 (its Go runtime no longer runs there)
  capabilities = ["no-coder-agent"]
}

packer {
  required_plugins {
    qemu = {
      # Pinned: 1.1.5+ bundles a masterzen/winrm that reads the shell ID from an
      # rsp:ShellId element, which WinRM 2.0 (Windows 7) never sends
      version = "= 1.1.4"
      source  = "github.com/hashicorp/qemu"
    }
  }
}


locals {
  # ~~~ Template ~~~

  platform = basename(dirname(dirname(dirname(abspath(path.root))))) # e.g. "windows"

  template_name = "libvirt-${local.platform}"
  hostname      = "w7-sp1-base" # Windows NETBIOS name must be <=15 characters
  pretty_name   = "Windows 7 SP1 Ultimate (Base)"

  # Retail SP1 multi-edition media; sources/ei.cfg pins Ultimate
  iso_path     = "windows/7/Win7_x64.iso"
  iso_checksum = "sha256:36f4fa2416d0982697ab106e3a72d2e120dbcdb6cc54fd3906d06120d0653808"

  # 0.1.173 is the last virtio-win release that ships Windows 7 drivers
  virtio_iso_path = "drivers/virtio-win-0.1.173-4.iso"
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
  # e1000 has an inbox Windows 7 driver, so WinRM is reachable before any VirtIO drivers are installed
  net_device = "e1000"

  vnc_bind_address = "0.0.0.0"

  # WinRM communicator: Windows 7 has no inbox OpenSSH, and an unpatched SP1
  # cannot download one (no TLS 1.2)
  communicator   = "winrm"
  winrm_username = var.privileged_username
  winrm_password = var.privileged_password
  winrm_timeout  = "60m"

  # First match wins: the shared ISO directory, then the download directory (Microsoft only offers session-limited download links)
  iso_urls = [
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ]
  iso_checksum = local.iso_checksum

  # BIOS firmware: Windows 7 hangs at boot under OVMF, which has no CSM to
  # provide the legacy video BIOS it expects

  qemuargs = [
    ["-cdrom", local.virtio_iso],
    # Present during the build so 00-configure.ps1 binds vioscsi to a real
    # device, making it boot-start for hosts that attach the disk via virtio-scsi
    ["-device", "virtio-scsi-pci"]
  ]

  # The installer DVD boots without a keypress while the disk is blank
  boot_wait = "2s"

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

  # No Windows Update passes: the image is deliberately left at SP1 RTM
  provisioner "powershell" {
    scripts = [
      "${local.release_dir}/scripts/00-configure.ps1"
    ]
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
      "BUILD_TIME=${local.build_time}",
      "STANDARD_USER=${var.standard_username}",
      "PRIVILEGED_USER=${var.privileged_username}",
      "STANDARD_PASSWORD=${var.standard_password}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
      "SERVICES=${jsonencode(local.services)}",
      "CAPABILITIES=${jsonencode(local.capabilities)}",
      "FIRMWARE=bios",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
