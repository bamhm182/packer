locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/icon/fedora.svg"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "SSH" = { proto = "ssh", port = 22 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  # no-coder-agent: FCOS is configured by Ignition, not cloud-init, so nothing would read a cidata CD
  # to start an agent or set passwords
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

  platform = basename(dirname(dirname(dirname(abspath(path.root)))))  # e.g. "linux"
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "fedora-coreos"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "rolling"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "Fedora CoreOS Stable (Base)"

  # Stable stream; current build listed at https://builds.coreos.fedoraproject.org/streams/stable.json
  fcos_version = "44.20261023.3.1"
  iso_path     = "linux/fedora-coreos/fedora-coreos-${local.fcos_version}-live-iso.x86_64.iso"
  iso_checksum = "sha256:c08323ea851e56bb65f5700e51a07f78a049165cea32b26642a7cea5dc2a6ac8"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://builds.coreos.fedoraproject.org/prod/streams/stable/builds/${local.fcos_version}/x86_64/fedora-coreos-${local.fcos_version}-live-iso.x86_64.iso",
  ]

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  distro_dir = abspath("${path.root}/../../")
  serial_log = "${var.build_dir}/${local.template_name}_${local.hostname}.serial.log" # Installed system's console output; overwritten each build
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
  iso_target_path = "${pathexpand(var.iso_download_dir)}/${local.iso_path}"
  iso_checksum    = local.iso_checksum
  boot_wait       = "5s"
  # The live ISO's only unattended path (coreos.inst.* kernel args) fetches the Ignition config
  # over HTTP, so wait for its autologin shell instead and run coreos-installer with the config
  # from the IGNITION CD. coreos-installer writes no UEFI boot entry, and without one the firmware
  # boots the live CD again, so add one (EFI-SYSTEM is partition 2). The console= args only make
  # the installed system watchable in the serial log
  boot_command = [
    "<wait90s>",
    "sudo mount -o ro /dev/disk/by-label/IGNITION /mnt && ",
    "sudo coreos-installer install /dev/vda --ignition-file /mnt/config.ign ",
    "--append-karg console=tty0 --append-karg console=ttyS0,115200n8 && ",
    "sudo efibootmgr -c -d /dev/vda -p 2 -L 'Fedora CoreOS' -l '\\EFI\\BOOT\\BOOTX64.EFI' && sudo reboot<enter>"
  ]
  shutdown_command = "shutdown -P now"

  cd_content = {
    "/config.ign" = templatefile("${local.distro_dir}/ignition/config.ign.pkrtpl.hcl", {
      "privileged_password_hash" = bcrypt(var.privileged_password),
    })
  }
  cd_label = "IGNITION"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell" {
    execute_command = "chmod +x '{{ .Path }}'; '{{ .Path }}'"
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
