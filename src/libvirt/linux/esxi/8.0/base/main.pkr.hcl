locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = ""

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "SSH"         = { proto = "ssh", port = 22 }
    "Host Client" = { proto = "https", port = 443 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = ["hypervisor", "no-coder-agent", "no-virtio"]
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
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "esxi"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "8-0"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "ESXi 8.0 (Base)"

  # Broadcom only offers the ISO behind a support portal login, so it has to be placed by hand
  iso_path     = "linux/esxi/VMware-VMvisor-Installer-8.0U3e-24677879.x86_64.iso"
  iso_checksum = "sha256:9782c96ffd01cc56da17ec31573da69f4cba2f9402e67c8b55d05d9472c7376a"

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  distro_dir = abspath("${path.root}/../../")
  serial_log = "${var.build_dir}/${local.template_name}_${local.hostname}.serial.log" # Installer/boot console output; overwritten each build
}

source "qemu" "vm" {
  vm_name          = "${local.template_name}_${local.hostname}.qcow2"
  output_directory = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"

  # ESXi has no virtio drivers: the disk goes on AHCI and the NIC is a vmxnet3. QEMU has no
  # if=sata; on q35, "ide" attaches to the chipset's ICH9 AHCI controller
  disk_interface = "ide"
  disk_size      = var.disk_size
  format         = "qcow2"
  memory         = var.memory
  cpus           = var.cpus
  cpu_model      = "host" # ESXi needs VT-x / AMD-V to run its own VMs

  headless     = true
  accelerator  = "kvm"
  machine_type = "q35,vmport=off" # ESXi hangs probing QEMU's emulated VMware backdoor port
  net_device   = "vmxnet3"

  # ESXi's vmw_ahci drops QEMU's SATA CD-ROMs (their commands time out and the path is destroyed),
  # so the installer cannot read the kickstart CD from AHCI; it does see USB CD-ROMs. With this
  # setting Packer adds the CDs as bare drives (cdrom0: the ESXi ISO, cdrom1: cd_content) and
  # attaches them with -device arguments, which the -device entries in qemuargs replace
  cdrom_interface = "virtio-scsi"

  vnc_bind_address = "0.0.0.0"

  # UEFI firmware; the NVRAM is not kept, so images must boot from the removable-media path (EFI/BOOT/BOOTX64.EFI)
  efi_boot          = true
  efi_drop_efivars  = true
  efi_firmware_code = var.efi_firmware_code
  efi_firmware_vars = var.efi_firmware_vars

  qemuargs = [
    ["-serial", "file:${local.serial_log}"],
    # Any -device here replaces all of Packer's, so the NIC is restated
    ["-device", "vmxnet3,netdev=user.0"],
    # The ESXi ISO on AHCI, where the firmware boots it; the installer runs from RAM after that
    ["-device", "ide-cd,bus=ide.2,drive=cdrom0"],
    # The kickstart CD on USB, where the installer can read it
    ["-device", "qemu-xhci,id=xhci"],
    ["-device", "usb-storage,bus=xhci.0,drive=cdrom1"],
  ]

  ssh_username = var.privileged_username
  ssh_password = var.privileged_password
  ssh_timeout  = "30m"

  # First match wins: the shared ISO directory, then the download directory (Broadcom has no public download link)
  iso_urls = [
    "${var.iso_dir}/${local.iso_path}",
    "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
  ]
  iso_checksum = local.iso_checksum
  # Keys are only read during the 5 second "Automatic boot" countdown, which starts somewhere around
  # 3s to 8s after power on; earlier ones are dropped
  boot_wait = "2s"
  boot_command = [
    # Shift+S sends the boot log to COM1 (the serial log) and restarts the countdown, so pressing it
    # every second catches the countdown whenever it starts and keeps it running. Send a plain "S"
    # (and "O"): QEMU releases Shift for a lowercase keysym, so <leftShiftOn>s<leftShiftOff> arrives
    # as an unshifted s
    "S<wait1s>S<wait1s>S<wait1s>S<wait1s>S<wait1s>S<wait1s>S<wait1s>S<wait1s>S<wait1s>",
    # Shift+O opens the boot options; append the kickstart. systemMediaSize=min keeps ESX-OSData at
    # its smallest so the rest of the disk becomes a local VMFS datastore; it is only a boot option,
    # the ESXi 8 kickstart's install command does not take it
    "O<wait>",
    " ks=cdrom:/KS.CFG systemMediaSize=min<enter>",
  ]
  shutdown_command = "poweroff"

  # The installer looks the kickstart up by its ISO 9660 (upper case 8.3) name
  cd_content = {
    "/KS.CFG" = templatefile("${local.distro_dir}/kickstart/ks.cfg.pkrtpl.hcl", {
      "privileged_password" = var.privileged_password,
    })
  }
  cd_label = "KS"
}

build {
  sources = ["source.qemu.vm"]

  provisioner "shell" {
    # execInstalledOnly stops ESXi from running files that did not come from a VIB, so hand the script to sh
    execute_command  = "{{ .Vars }} sh '{{ .Path }}'"
    environment_vars = ["HOSTNAME=${local.hostname}"]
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
