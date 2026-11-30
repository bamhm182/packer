locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/emojis/1f9f1.png"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  # All answer on WAN
  services = {
    "Web UI" = { proto = "http", port = 80 } # WebFig; also the REST API
    "SSH"    = { proto = "ssh", port = 22 }
    "Winbox" = { proto = "tcp", port = 8291 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  # static-password: RouterOS has no per-boot password hook, so admin keeps var.privileged_password
  capabilities = ["no-coder-agent", "static-password"]

  # RouterOS's built-in admin account
  privileged_username = "admin"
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
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "routeros"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "7-25"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "RouterOS CHR 7.25 (Base)"

  # Cloud Hosted Router: RouterOS already installed on a 128 MB disk (BIOS boot), published zipped.
  # Packer checks the checksum of the .zip and extracts its one file to iso_target_path. Without a
  # license CHR runs as "free", limited to 1 Mbit/s per interface; a 60-day trial (a MikroTik
  # account) lifts the limit. Versions are listed at https://mikrotik.com/download/chr.
  iso_path     = "network/routeros/chr-7.25.1.img.zip"
  iso_checksum = "sha256:c78e8e24ca78d7f13496140e600702df07fe5c57d1a5d6d025654c8476ed2ed2"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://download.mikrotik.com/routeros/7.25.1/chr-7.25.1.img.zip",
  ]

  # ~~~~~ Host ~~~~~

  build_time   = timestamp() # Gets the current timestamp at build time
  src_dir      = abspath("${path.root}/../../../../../")
  distro_dir   = abspath("${path.root}/../../")
  output_dir   = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"
  qemu_monitor = "${local.output_dir}/monitor.sock"                                     # Unix socket paths are limited to 108 characters
  serial_log   = "${var.build_dir}/${local.template_name}_${local.hostname}.serial.log" # Boot console output; overwritten each build
}

source "qemu" "vm" {
  vm_name          = "${local.template_name}_${local.hostname}.qcow2"
  output_directory = local.output_dir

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

  # The CHR disk image only boots by BIOS
  efi_boot = false

  # RouterOS has no shell for Packer to run scripts in, so every step is a shell-local provisioner
  # talking to its REST API on the forwarded HTTP port. The host side is 127.0.0.1:0, so QEMU binds a
  # free port itself; rest.sh finds it with "info usernet" on the monitor socket.
  qemuargs = [
    ["-serial", "file:${local.serial_log}"],
    ["-monitor", "unix:${local.qemu_monitor},server,nowait"],
    ["-netdev", "user,id=user.0,hostfwd=tcp:127.0.0.1:0-:80"],
  ]

  communicator     = "none"
  shutdown_timeout = "5m"

  # First match wins: the shared ISO directory, then the download directory, then the internet. The
  # target is the extracted image, so keep the .zip in one of the directories to skip the download
  iso_urls = concat([
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ], local.iso_sources)
  iso_target_path = "${pathexpand(var.iso_download_dir)}/${trimsuffix(local.iso_path, ".zip")}"
  iso_checksum    = local.iso_checksum

  # CHR boots straight to a DHCP client on ether1 and its REST API answers admin with no password,
  # so there is nothing to type and no installer config
  boot_wait = "5s"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell-local" {
    environment_vars = [
      "QEMU_MONITOR=${local.qemu_monitor}",
      "REST_SH=${local.distro_dir}/scripts/rest.sh",
      "HOSTNAME=${local.hostname}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
      "BOOT_SCRIPT_FILE=${local.distro_dir}/files/boot.rsc",
      "FIRSTBOOT_SCRIPT_FILE=${local.distro_dir}/files/firstboot.rsc",
    ]
    scripts = [
      "${local.distro_dir}/scripts/00-configure.sh",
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
      "FIRMWARE=bios",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
