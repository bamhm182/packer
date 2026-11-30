locals {
  # ~~~ Metadata ~~~

  # Icon for the image: a path under coder/coder's site/static (e.g. "/icon/ubuntu.svg",
  # "/emojis/1f427.png") or a full URL; "" for none
  icon = "/icon/ubuntu.svg"

  # Services the image listens on: "<Pretty Name>" = { proto, port }
  # proto is one of ssh, rdp, vnc, http, https, or tcp/udp for anything generic
  services = {
    "SSH" = { proto = "ssh", port = 22 }
  }

  # Notes about the image itself, e.g. "hypervisor", "needs-host-cpu", "no-coder-agent", "no-guest-utils"
  capabilities = []
}

packer {
  required_plugins {
    proxmox = {
      version = ">= 1.2.4"
      source  = "github.com/hashicorp/proxmox"
    }
  }
}

locals {
  # ~~~ Template ~~~

  platform = basename(dirname(dirname(dirname(abspath(path.root)))))  # e.g. "linux"
  distro   = basename(dirname(dirname(abspath(path.root))))           # e.g. "ubuntu"
  release  = replace(basename(dirname(abspath(path.root))), ".", "-") # e.g. "20-04"
  variant  = basename(abspath(path.root))                             # e.g. "base"

  template_name = "proxmox-${local.platform}"
  hostname      = "${local.distro}-${local.release}-${local.variant}"
  pretty_name   = "Ubuntu 20.04 (Base)"

  iso_path     = "linux/ubuntu/ubuntu-20.04.6-live-server-amd64.iso"
  iso_checksum = "sha256:b8f31413336b9393ad5d8ef0282717b2ab19f007df2e9ed5196c13d8f9153c8b"
  iso_sources = [ # Download locations, tried in order after the local directories
    "https://releases.ubuntu.com/20.04.6/ubuntu-20.04.6-live-server-amd64.iso",
    "https://old-releases.ubuntu.com/releases/20.04.6/ubuntu-20.04.6-live-server-amd64.iso",
  ]

  # ~~~~~ Host ~~~~~

  build_time = timestamp() # Gets the current timestamp at build time
  src_dir    = abspath("${path.root}/../../../../../")
  common_dir = "${local.src_dir}/common/${local.platform}/${local.distro}" # Installer config and scripts, shared with other providers

  # ~~~ Metadata ~~~
  # Written to the template's Proxmox notes as JSON in an HTML comment, with the same keys as the libvirt image metadata
  metadata = merge(
    {
      template_name   = local.template_name
      hostname        = local.hostname
      disk_size       = format("%d", ceil(var.disk_size / 1024))
      firmware        = "efi"
      pretty_name     = local.pretty_name
      icon            = local.icon
      build_time      = local.build_time
      privileged_user = var.privileged_username
      services        = local.services
      capabilities    = local.capabilities
    },
    # The default passwords, so consumers can log in before rotating them; empty ones are left out
    var.privileged_password == "" ? {} : { privileged_password = var.privileged_password },
  )

  # The Proxmox GUI renders notes as Markdown: scripts read the metadata as JSON from the HTML comment on the first
  # line, which is not rendered, and people read the summary below it. jsonencode escapes `<` and `>`, so the JSON
  # cannot close the comment
  summary = join("\n", [
    "# ${local.pretty_name}",
    "",
    "| | |",
    "|---|---|",
    "| Hostname | `${local.hostname}` |",
    "| Disk | ${local.metadata.disk_size} GiB, ${local.metadata.firmware} |",
    "| Login | `${var.privileged_username}`${var.privileged_password == "" ? "" : " / `${var.privileged_password}`"} |",
    "| Services | ${length(local.services) == 0 ? "none" : join(", ", [for n, s in local.services : "${n} (${s.proto}/${s.port})"])} |",
    "| Capabilities | ${length(local.capabilities) == 0 ? "none" : join(", ", local.capabilities)} |",
    "| Built | ${local.build_time} |",
  ])
  notes = "<!-- ${jsonencode(local.metadata)} -->\n\n${local.summary}"
}

source "proxmox-iso" "vm" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_username
  token                    = var.proxmox_token
  insecure_skip_tls_verify = var.proxmox_insecure_skip_tls_verify == "true"
  node                     = var.proxmox_node
  pool                     = var.proxmox_pool
  task_timeout             = "10m"

  vm_name              = local.hostname
  template_name        = local.hostname
  template_description = local.notes
  tags                 = "${local.template_name};${local.distro}"

  os         = "l26"
  machine    = "q35"
  cpu_type   = var.proxmox_cpu_type
  cores      = var.cpus
  memory     = var.memory
  qemu_agent = true                  # Packer finds the build VM's address through the guest agent
  serials    = ["socket"]            # ttyS0 for the console= kernel args; watch with `qm terminal <vmid>`
  boot       = "order=virtio0;sata0" # The empty disk falls through to the installer; after install it boots itself

  # UEFI firmware; the EFI vars disk stays with the template, and images still boot from the removable-media path
  bios = "ovmf"
  efi_config {
    efi_storage_pool  = var.proxmox_disk_storage_pool
    efi_type          = "4m"
    pre_enrolled_keys = false
  }

  disks {
    type         = "virtio"
    disk_size    = "${ceil(var.disk_size / 1024)}G"
    storage_pool = var.proxmox_disk_storage_pool
    format       = var.proxmox_disk_format
    discard      = true
  }

  network_adapters {
    model    = "virtio"
    bridge   = var.proxmox_bridge
    vlan_tag = var.proxmox_vlan_tag
  }

  # Proxmox cloud-init drive, for clones of the template
  cloud_init              = true
  cloud_init_storage_pool = var.proxmox_disk_storage_pool

  ssh_username = var.privileged_username
  ssh_password = var.privileged_password
  ssh_timeout  = "30m"

  # First match wins: the shared ISO directory, then the download directory, then the internet (saved to the download directory).
  # Packer uploads the ISO to the node under its own name; not iso_download_pve, since Proxmox's download-url refuses to replace
  # an existing file and the second build would fail, while an upload overwrites it
  boot_iso {
    type  = "sata"
    index = "0"
    iso_urls = concat([
      "${var.iso_dir}/${local.iso_path}",
      "${pathexpand(var.iso_download_dir)}/${local.iso_path}",
    ], local.iso_sources)
    iso_target_path  = "${pathexpand(var.iso_download_dir)}/${local.iso_path}"
    iso_checksum     = local.iso_checksum
    iso_storage_pool = var.proxmox_iso_storage_pool
    unmount          = true
  }

  boot_wait    = "2s" # This ISO's GRUB menu appears almost immediately and only waits 5s
  boot_command = jsondecode(templatefile("${local.src_dir}/common/linux/boot/subiquity.pkrtpl.hcl", {}))

  additional_iso_files {
    type             = "sata"
    index            = "1"
    iso_storage_pool = var.proxmox_iso_storage_pool
    unmount          = true # Also deletes the generated ISO from the node
    cd_content = {
      "/meta-data" = templatefile("${local.common_dir}/cloud-init/meta-data.pkrtpl.hcl", {}),
      "/user-data" = templatefile("${local.common_dir}/cloud-init/user-data.pkrtpl.hcl", {
        "hostname"                 = local.hostname,
        "privileged_username"      = var.privileged_username,
        "install_guest_agent"      = true,
        "privileged_password_hash" = bcrypt(var.privileged_password),
      })
    }
    cd_label = "cidata"
  }
}

build {
  sources = ["source.proxmox-iso.vm"]

  provisioner "shell" {
    execute_command = "'{{ .Path }}'"
    scripts = [
      "${local.common_dir}/scripts/00-configure.sh",
      "${local.common_dir}/scripts/10-cloud-init-datasource.sh",
      "${local.common_dir}/scripts/99-cleanup.sh"
    ]
  }
}
