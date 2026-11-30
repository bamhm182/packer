locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/icon/k8s.svg"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "Talos API" = { proto = "tcp", port = 50000 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = ["no-coder-agent"]
}

packer {
  # No plugins: the null builder and shell-local are built in
  required_version = ">= 1.10.0"
}

locals {
  # ~~~ Template ~~~

  platform = basename(dirname(dirname(dirname(abspath(path.root)))))  # e.g. "linux"
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "talos"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "1-14"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "libvirt-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "Talos Linux 1.14 (Base)"

  # Talos ships ready-made disk images from its Image Factory, built from the
  # schematic in factory/schematic.yaml (ID: see the comment there). "metal",
  # not "nocloud": on nocloud, Talos would read the user-data of any attached
  # cidata CD (cloud-init) as its machine config
  talos_version = "v1.14.5"
  schematic_id  = "ce4c980550dd2ab1b17bbf2b08801c7eb59418eafe8f279833297925d67c7515"

  iso_path     = "linux/talos/talos-${local.talos_version}-${substr(local.schematic_id, 0, 12)}-metal-amd64.raw.xz"
  iso_checksum = "sha256:740ace24e0fedfe7dea0d3ce2e35766aa2f1780755a9a50ec4a323987a07176d"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://factory.talos.dev/image/${local.schematic_id}/${local.talos_version}/metal-amd64.raw.xz",
  ]

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  distro_dir = abspath("${path.root}/../../")
  output_dir = "${var.build_dir}/${local.template_name}_${local.hostname}_${local.build_time}"
  image      = "${local.output_dir}/${local.template_name}_${local.hostname}.qcow2"
  serial_log = "${var.build_dir}/${local.template_name}_${local.hostname}.serial.log" # Smoke-test console output; overwritten each build
}

# Talos has no installer to drive and no shell to provision: the factory disk
# image is already an installed system that boots into maintenance mode and
# waits for a machine config over its API (port 50000). Choosing a role,
# generating the cluster's secrets and applying the config is left to whoever
# uses the image (talosctl or Terraform), so the image is only the factory
# image, grown to var.disk_size, and booted once by 90-smoke-test.sh on a throwaway overlay.
source "null" "image" {
  communicator = "none"
}

build {
  sources = ["source.null.image"]

  provisioner "shell-local" {
    script = "${local.distro_dir}/scripts/00-configure.sh"
    environment_vars = [
      "IMAGE_URLS=${join(" ", concat([
        "${var.iso_dir}/${local.iso_path}",
        "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
      ], local.iso_sources))}",
      "IMAGE_TARGET=${pathexpand(var.iso_download_dir)}/${local.iso_path}",
      "IMAGE_CHECKSUM=${local.iso_checksum}",
      "IMAGE=${local.image}",
      "DISK_SIZE=${var.disk_size}",
    ]
  }

  provisioner "shell-local" {
    script = "${local.distro_dir}/scripts/90-smoke-test.sh"
    environment_vars = [
      "IMAGE=${local.image}",
      "CPUS=${var.cpus}",
      "MEMORY=${var.memory}",
      "EFI_FIRMWARE_CODE=${var.efi_firmware_code}",
      "EFI_FIRMWARE_VARS=${var.efi_firmware_vars}",
      "SERIAL_LOG=${local.serial_log}",
    ]
  }

  # A provisioner rather than a post-processor: the null builder produces no
  # artifact, and Packer skips post-processors when there is none. No
  # passwords: Talos has no user accounts, only the mTLS API
  provisioner "shell-local" {
    script = "${local.src_dir}/libvirt/scripts/post-process.sh"
    environment_vars = [
      "TEMPLATE_NAME=${local.template_name}",
      "HOSTNAME=${local.hostname}",
      "PRETTY_NAME=${local.pretty_name}",
      "ICON=${local.icon}",
      "BUILD_TIME=${local.build_time}",
      "PRIVILEGED_USER=${var.privileged_username}",
      "SERVICES=${jsonencode(local.services)}",
      "CAPABILITIES=${jsonencode(local.capabilities)}",
      "FIRMWARE=efi",
      "BASELINES_DIR=${var.baselines_dir}",
      "BUILD_DIR=${var.build_dir}",
    ]
  }
}
