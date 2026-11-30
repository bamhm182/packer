locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = ""

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "SSH"                  = { proto = "ssh", port = 22 }
    "vSphere Client"       = { proto = "https", port = 443 }
    "Appliance Management" = { proto = "https", port = 5480 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = ["no-coder-agent", "no-virtio"]
}

packer {
  # No plugins: the null builder and shell-local are built in
  required_version = ">= 1.10.0"
}

locals {
  # ~~~ Template ~~~

  platform = basename(dirname(dirname(dirname(abspath(path.root)))))  # e.g. "linux"
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "vcenter"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "8-0"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "VMware vCenter Server 8.0 (Base)"

  # The PNID (vCenter's system name) must be an FQDN when the appliance uses DHCP;
  # first boot maps it to 127.0.0.1 in /etc/hosts, so it needs no DNS record
  pnid = "${local.hostname}.internal"

  # Broadcom only offers the ISO behind a support portal login, so it has to be placed by hand;
  # it comes from the same vSphere 8.0 U3 download page as the ESXi installer, so it sits next to it
  iso_path     = "linux/vcenter/VMware-VCSA-all-8.0.3-24322831.iso"
  iso_checksum = "sha256:62be53bba1a068698ebaed76a5276e5ac9ffc19a4d41d54800f4b4a4e4170aa6"

  # Blank disks for the OVF's "tiny" deployment size, in GiB and in the order first boot
  # assigns them (after the system and install media disks): swap, then cloudvm_disk.cfg's list
  data_disks = [
    25,  # swap_vg
    25,  # core_vg
    10,  # log_vg
    10,  # db_vg
    15,  # dblog_vg
    10,  # seat_vg
    1,   # netdump_vg
    10,  # autodeploy_vg
    10,  # imagebuilder_vg
    100, # updatemgr_vg
    50,  # archive_vg
    10,  # vtsdb_vg
    5,   # vtsdblog_vg
    100, # lifecycle_vg
    150, # vg_lvm_snapshot
  ]

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  distro_dir = abspath("${path.root}/../../")
  output_dir = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"
  image      = "${local.output_dir}/${local.template_name}_${local.hostname}.qcow2"
}

# vCenter ships as an OVA of 17 disks that configures itself on first boot from
# OVF properties, which only ESXi can deliver (guestinfo). The appliance also
# reads them from /var/install/settings.json, so install.sh writes that file into
# the system disk, boots the disk set once and waits for the deployment to finish.
# QEMU is run by the scripts, so there is nothing for a Packer builder to do.
source "null" "vm" {
  communicator = "none"
}

build {
  sources = ["source.null.vm"]

  provisioner "shell-local" {
    script = "${local.distro_dir}/install/install.sh"
    environment_vars = [
      "ISO_PATHS=${var.iso_dir}/${local.iso_path} ${pathexpand(var.iso_download_dir)}/${local.iso_path}",
      "ISO_CHECKSUM=${local.iso_checksum}",
      "OUTPUT_DIR=${local.output_dir}",
      "SETTINGS=${templatefile("${local.distro_dir}/install/settings.json.pkrtpl.hcl", {
        "pnid"                = local.pnid,
        "privileged_password" = var.privileged_password,
      })}",
      "DATA_DISKS=${join(" ", local.data_disks)}",
      "CPUS=${var.cpus}",
      "MEMORY=${var.memory}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
    ]
  }

  # The appliance's own scripts, run over SSH; 99-cleanup.sh powers it off
  provisioner "shell-local" {
    script = "${local.distro_dir}/scripts/guest.sh"
    environment_vars = [
      "OUTPUT_DIR=${local.output_dir}",
      "GUEST_SCRIPTS=${local.distro_dir}/scripts/00-configure.sh ${local.distro_dir}/scripts/99-cleanup.sh",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
    ]
  }

  provisioner "shell-local" {
    script = "${local.distro_dir}/scripts/merge-disks.sh"
    environment_vars = [
      "OUTPUT_DIR=${local.output_dir}",
      "IMAGE=${local.image}",
    ]
  }

  provisioner "shell-local" {
    script = "${local.distro_dir}/scripts/smoke-test.sh"
    environment_vars = [
      "IMAGE=${local.image}",
      "CPUS=${var.cpus}",
      "MEMORY=${var.memory}",
      "PRIVILEGED_PASSWORD=${var.privileged_password}",
    ]
  }

  # A provisioner rather than a post-processor: the null builder produces no
  # artifact, and Packer skips post-processors when there is none
  provisioner "shell-local" {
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
      # The OVF is BIOS (vmx-10), the firmware the appliance is supported on
      "FIRMWARE=bios",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
