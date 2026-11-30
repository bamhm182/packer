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
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "openwrt"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "25-12"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "OpenWrt 25.12 (Base)"

  # The x86-64 combined-efi image is OpenWrt already installed (GPT: ESP with GRUB and the kernel,
  # then an ext4 root), so there is no installer to drive. Packer checks the checksum of the .gz and
  # decompresses it to iso_target_path. OpenWrt does not upgrade in place between point releases, so
  # a new 25.12.x means a new image here.
  iso_path     = "network/openwrt/openwrt-25.12.6-x86-64-generic-ext4-combined-efi.img.gz"
  iso_checksum = "sha256:1ef06b324d04490a90de26d6f2a292111854f05e3c946648fad70c339b52f739"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://downloads.openwrt.org/releases/25.12.6/targets/x86/64/openwrt-25.12.6-x86-64-generic-ext4-combined-efi.img.gz",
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

  # UEFI firmware; the NVRAM is not kept, so images must boot from the removable-media path
  # (EFI/BOOT/BOOTX64.EFI, which the combined-efi image ships)
  efi_boot          = true
  efi_drop_efivars  = true
  efi_firmware_code = var.efi_firmware_code
  efi_firmware_vars = var.efi_firmware_vars

  # OpenWrt's GRUB already puts the console on ttyS0 as well as tty0
  qemuargs = [
    ["-serial", "file:${local.serial_log}"],
  ]

  ssh_username = var.privileged_username
  ssh_password = var.privileged_password
  ssh_timeout  = "15m"

  # First match wins: the shared ISO directory, then the download directory, then the internet. The
  # target is the decompressed image, so keep the .gz in one of the directories to skip the download
  iso_urls = concat([
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ], local.iso_sources)
  iso_target_path = "${pathexpand(var.iso_download_dir)}/${trimsuffix(local.iso_path, ".gz")}"
  iso_checksum    = local.iso_checksum

  # OpenWrt has no unattended setup, and its image cannot read a CD until kmod-fs-isofs is installed,
  # so the installer config layer is typed: activate the console (root, no password) and turn the
  # default LAN (br-lan on the only NIC, eth0, at 192.168.1.1) into a DHCP client so Packer's network
  # reaches it. The default LAN firewall zone accepts SSH, and dropbear lets root in without a
  # password until it has one. Nothing typed here needs Shift, so the password is not typed either:
  # QEMU's VNC typing drops Shift under load (@ arrives as 2). scripts/00-configure.sh sets it and
  # turns eth0 into WAN.
  boot_wait = "30s"
  boot_command = [
    "<enter><wait3s>",
    "uci set network.lan.proto=dhcp; uci -q delete network.lan.ipaddr; uci -q delete network.lan.netmask; uci commit network; /etc/init.d/network restart<enter>",
  ]
  shutdown_command = "poweroff"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell" {
    execute_command   = "{{ .Vars }} sh '{{ .Path }}'"
    expect_disconnect = true
    environment_vars = [
      "HOSTNAME=${local.hostname}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
    ]
    scripts = [
      "${local.distro_dir}/scripts/00-configure.sh",
    ]
  }

  provisioner "shell" {
    execute_command = "{{ .Vars }} sh '{{ .Path }}'"
    pause_before    = "20s"
    scripts = [
      "${local.distro_dir}/scripts/99-cleanup.sh",
    ]
  }

  # Grows the root partition and filesystem into the disk, offline (see the script); a failure stops
  # the chain before post-process.sh
  post-processors {
    post-processor "shell-local" {
      script = "${local.distro_dir}/scripts/grow-root.sh"
      environment_vars = [
        "IMAGE=${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}/${local.template_name}_${local.hostname}.qcow2",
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
}
