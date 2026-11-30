locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/emojis/1f9f1.png"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  # Both answer on WAN
  services = {
    "Web UI" = { proto = "https", port = 443 }
    "SSH"    = { proto = "ssh", port = 22 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = ["no-coder-agent"]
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
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "opnsense"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "26-7"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "OPNsense 26.7 (Base)"

  # The nano image is OPNsense already installed on a 3G UFS disk (BIOS boot), so there is no
  # installer to drive. It is only published bz2-compressed: Packer checks the checksum of the
  # .bz2 and decompresses it to iso_target_path.
  iso_path     = "network/opnsense/OPNsense-26.7-nano-amd64.img.bz2"
  iso_checksum = "sha256:28d5e2f37e40d87468a924e3006ef10e2ddc6de485b85333d9e3958c84d0cb9d"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://pkg.opnsense.org/releases/26.7/OPNsense-26.7-nano-amd64.img.bz2",
  ]

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  distro_dir = abspath("${path.root}/../../")
  serial_log = "${var.build_dir}/${local.template_name}_${local.hostname}.serial.log" # Boot console output; overwritten each build
}

source "qemu" "vm" {
  vm_name          = "${local.template_name}_${local.hostname}.qcow2"
  output_directory = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"

  disk_image       = true
  use_backing_file = false
  disk_interface   = "virtio"
  disk_size        = var.disk_size
  format           = "qcow2"
  memory           = var.memory
  cpus             = var.cpus

  headless     = true
  accelerator  = "kvm"
  machine_type = "q35"
  net_device   = "virtio-net"

  vnc_bind_address = "0.0.0.0"

  # The nano image's disk has a BSD label and no EFI system partition, so it boots by BIOS
  efi_boot = false

  qemuargs = [
    ["-serial", "file:${local.serial_log}"],
  ]

  ssh_username = var.privileged_username
  ssh_password = var.privileged_password
  ssh_timeout  = "30m"

  # First match wins: the shared ISO directory, then the download directory, then the internet. The
  # target is the decompressed image, so keep the .bz2 in one of the directories to skip the download
  iso_urls = concat([
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ], local.iso_sources)
  iso_target_path = "${pathexpand(var.iso_download_dir)}/${trimsuffix(local.iso_path, ".bz2")}"
  iso_checksum    = local.iso_checksum

  # OPNsense has no unattended setup, so log in on the console with the image's default
  # root / opnsense, pick "Shell" (8) from the console menu and run setup.sh from the SETUP CD.
  # First boot assigns the only NIC as LAN after a timeout and grows the disk, then waits at login.
  boot_wait = "90s"
  boot_command = [
    "root<enter><wait5s>",
    "opnsense<enter><wait15s>",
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

  # root's shell is opnsense-shell, which hands -c to csh, so run the scripts with sh
  provisioner "shell" {
    execute_command   = "sh '{{ .Path }}'"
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
      "PRIVILEGED_USER=${var.privileged_username}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
      "SERVICES=${jsonencode(local.services)}",
      "CAPABILITIES=${jsonencode(local.capabilities)}",
      "FIRMWARE=bios",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
