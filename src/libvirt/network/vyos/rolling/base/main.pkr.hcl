locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/emojis/1f9f1.png"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  # VyOS has no web UI (only an HTTPS API, which is off); SSH answers on WAN
  services = {
    "SSH" = { proto = "ssh", port = 22 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = ["no-coder-agent"]

  # VyOS's only login, an admin (vbash, sudo); its config session is where everything is configured
  privileged_username = "vyos"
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
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "vyos"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "rolling"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "VyOS Rolling (Base)"

  # The rolling release is the free VyOS: a nightly build, kept on GitHub for a limited time, so keep
  # the ISO in one of the ISO directories. The LTS ISOs need a subscription.
  iso_path     = "network/vyos/vyos-2026.11.21-0016-rolling-generic-amd64.iso"
  iso_checksum = "sha256:c16cbc800ce4a4784b1555250920a8a93dc8686bbc559ce1482259cf16a0f592"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://github.com/vyos/vyos-nightly-build/releases/download/2026.11.21-0016-rolling/vyos-2026.11.21-0016-rolling-generic-amd64.iso",
  ]

  # VyOS ships no QEMU guest agent, which the host needs to find the VM's
  # address; 10-guest-agent.sh installs Debian's build for VyOS's base (bookworm) and the one library
  # it needs that VyOS lacks. Each is "<file> <sha256> <url>", fetched by fetch-debs.sh on the build
  # host into the ISO directories' network/vyos/ (first match wins) and uploaded.
  debs = [
    "qemu-guest-agent_7.2+dfsg-7+deb12u18+b3_amd64.deb ffdc7852decec129a903acf1b9ac083859cabee60e7b24477b652f36e228e808 https://deb.debian.org/debian/pool/main/q/qemu/qemu-guest-agent_7.2+dfsg-7+deb12u18+b3_amd64.deb",
    "liburing2_2.3-3_amd64.deb c23077e3640e6cb4b819c134b3f41d5cf21b3edac099654b1b4142c3069a39a3 https://deb.debian.org/debian/pool/main/libu/liburing/liburing2_2.3-3_amd64.deb",
  ]

  # The installer asks for the vyos user's password, but QEMU's VNC typing drops Shift on symbols
  # like @ and $, so it gets this one, which Packer logs in with; 99-cleanup.sh sets
  # var.privileged_password last
  install_password = "vyos"

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  distro_dir = abspath("${path.root}/../../")
  output_dir = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"
  serial_log = "${var.build_dir}/${local.template_name}_${local.hostname}.serial.log" # Boot console output; overwritten each build
}

source "qemu" "vm" {
  vm_name          = "${local.template_name}_${local.hostname}.qcow2"
  output_directory = local.output_dir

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

  # UEFI firmware; the NVRAM is not kept, so images must boot from the removable-media path
  # (EFI/BOOT/BOOTX64.EFI, which install image writes)
  efi_boot          = true
  efi_drop_efivars  = true
  efi_firmware_code = var.efi_firmware_code
  efi_firmware_vars = var.efi_firmware_vars

  # The live system and the installed one both put a console on ttyS0
  qemuargs = [
    ["-serial", "file:${local.serial_log}"],
  ]

  ssh_username = local.privileged_username
  ssh_password = local.install_password
  ssh_timeout  = "15m"

  # First match wins: the shared ISO directory, then the download directory, then the internet
  iso_urls = concat([
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ], local.iso_sources)
  iso_target_path = "${pathexpand(var.iso_download_dir)}/${local.iso_path}"
  iso_checksum    = local.iso_checksum

  # VyOS has no unattended install, so log in to the live system (vyos / vyos), give eth0 DHCP and
  # turn on SSH, save that, and run install image, which copies the saved config to the disk (boot
  # config 1). Its prompts, in order: continue (y), image name, the vyos user's password (twice),
  # default console (KVM), disk (vda), wipe it (y), use all of it, boot config. Then two fixes on the
  # ESP (partition 2) before rebooting into the installed system:
  #  - VyOS boots through Debian's signed shim and GRUB, whose built-in config looks for its root by
  #    searching for /.disk/info when its prefix, /EFI/debian, does not exist. The live ISO has that
  #    file, so with it attached the installed system boots the CD's menu. A copy of VyOS's own
  #    EFI/VyOS/grub.cfg (search for the root filesystem's UUID) in EFI/debian stops the search
  #  - install image adds no UEFI boot entry, and the firmware would boot the CD again, so add one
  #    for EFI/VyOS/shimx64.efi (not the removable-media path, whose shim fallback resets the VM)
  # Nothing typed here needs Shift, since QEMU's VNC typing drops it under load: FAT ignores case
  # and efibootmgr turns slashes into backslashes.
  boot_wait = "45s"
  boot_command = [
    "vyos<enter><wait3s>",
    "vyos<enter><wait10s>",
    "configure<enter><wait3s>",
    "set interfaces ethernet eth0 address dhcp<enter><wait2s>",
    "set service ssh<enter><wait2s>",
    "commit<enter><wait20s>",
    "save<enter><wait5s>",
    "exit<enter><wait3s>",
    "install image<enter><wait5s>",
    "y<enter><wait3s>",
    "<enter><wait3s>",
    "${local.install_password}<enter><wait3s>",
    "${local.install_password}<enter><wait3s>",
    "<enter><wait5s>",
    "<enter><wait3s>",
    "y<enter><wait8s>",
    "<enter><wait8s>",
    "<enter><wait90s>",
    "sudo mount /dev/vda2 /mnt<enter><wait2s>",
    "sudo mkdir -p /mnt/efi/debian<enter><wait2s>",
    "sudo cp /mnt/efi/vyos/grub.cfg /mnt/efi/debian/grub.cfg<enter><wait2s>",
    "sudo umount /mnt<enter><wait2s>",
    "sudo efibootmgr --quiet --create --disk /dev/vda --part 2 --label vyos --loader /efi/vyos/shimx64.efi<enter><wait3s>",
    "reboot<enter><wait3s>",
    "y<enter>",
  ]
  shutdown_command = "sudo poweroff"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell-local" {
    script = "${local.distro_dir}/scripts/fetch-debs.sh"
    environment_vars = [
      "DEBS=${join("\n", local.debs)}",
      "SEARCH_DIRS=${var.iso_dir}/network/vyos ${pathexpand(var.iso_download_dir)}/network/vyos",
      "DOWNLOAD_DIR=${pathexpand(var.iso_download_dir)}/network/vyos",
      "STAGE_DIR=${local.output_dir}/debs",
    ]
  }

  provisioner "file" {
    sources     = ["${local.output_dir}/debs/"]
    destination = "/tmp/"
    generated   = true
  }

  # Scripts run as vyos in vbash; the ones that configure VyOS open a config session themselves
  provisioner "shell" {
    execute_command = "{{ .Vars }} vbash '{{ .Path }}'"
    environment_vars = [
      "IMAGE_HOSTNAME=${local.hostname}",
    ]
    scripts = [
      "${local.distro_dir}/scripts/00-configure.sh",
      "${local.distro_dir}/scripts/10-guest-agent.sh",
    ]
  }

  provisioner "shell" {
    execute_command = "{{ .Vars }} vbash '{{ .Path }}'"
    environment_vars = [
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
    ]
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
