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
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "2-7-2"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "pfSense CE 2.7.2 (Base)"

  # The last offline pfSense CE installer: from 2.8 on, CE only ships as the online Netgate
  # Installer, behind a Netgate Store account. Published gzip-compressed; Packer checks the
  # checksum of the .gz and decompresses it to iso_target_path.
  iso_path     = "network/pfsense/pfSense-CE-2.7.2-RELEASE-amd64.iso.gz"
  iso_checksum = "sha256:883fb7bc64fe548442ed007911341dd34e178449f8156ad65f7381a02b7cd9e4"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://atxfiles.netgate.com/mirror/downloads/pfSense-CE-2.7.2-RELEASE-amd64.iso.gz",
  ]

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
  ssh_timeout  = "30m"

  # First match wins: the shared ISO directory, then the download directory, then the internet. The
  # target is the decompressed ISO, so keep the .gz in one of the directories to skip the download
  iso_urls = concat([
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ], local.iso_sources)
  iso_target_path = "${pathexpand(var.iso_download_dir)}/${trimsuffix(local.iso_path, ".gz")}"
  iso_checksum    = local.iso_checksum

  # pfSense's installer has no unattended mode, so walk it: accept the notice, Install, Auto (UFS),
  # Entire Disk, GPT, Finish, Commit, then Reboot. First boot finds none of the default config's NICs
  # (em0, em1) and waits, with no timeout, for an interface assignment: no VLANs, WAN on vtnet0, no
  # LAN, proceed. The console then shows the menu without a login: 8 (Shell) runs setup.sh from the
  # SETUP CD. Every wait is far longer than its step takes, since early keys are lost.
  boot_wait = "75s"
  boot_command = [
    "<enter><wait3s>",
    "<enter><wait3s>",
    "<down><enter><wait3s>",
    "<enter><wait3s>",
    "<enter><wait3s>",
    "<enter><wait3s>",
    "<enter><wait120s>",
    "<enter><wait150s>",
    "n<enter><wait3s>",
    "vtnet0<enter><wait3s>",
    "<enter><wait3s>",
    "y<enter><wait150s>",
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
    environment_vars  = ["EXPECTED_VERSION=2.7.2-RELEASE"]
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
