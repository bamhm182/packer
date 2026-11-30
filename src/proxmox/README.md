# Proxmox templates

Packer templates that install an OS from its ISO and leave it as a Proxmox VM
template, built with the
[`proxmox-iso`](https://developer.hashicorp.com/packer/integrations/hashicorp/proxmox/latest/components/builder/iso)
builder. They live under `linux/<distro>/<release>/base` and reuse the
installer configs, boot commands and scripts in `../common/linux/`, the same
ones the libvirt templates use.

Available: Ubuntu 20.04, 22.04, 24.04, 26.04 and 26.10; Debian 12 and 13;
Fedora 41, 42 and 44; Rocky 10; Alpine 3.24; Kali (rolling).

## Setup

1. Create an API token (Datacenter > Permissions > API Tokens) whose user may
   manage VMs and storage on the node and storages you build on.
2. Copy `.env.example` in the repository root to `.env`, fill in the
   `PROXMOX_*` values and export them:

   ```sh
   set -a && . ./.env && set +a
   ```

3. Build:

   ```sh
   cd src/proxmox/linux/ubuntu/24.04/base
   packer init .
   packer build -force .
   ```

`-force` deletes an existing template of the same name before building, so a
rebuild replaces it instead of adding a second one. Each build takes the next
free VM ID.

## Notes

- The build VM's address is found through the QEMU guest agent, so every
  installer config installs `qemu-guest-agent`.
- VM shape: q35, OVMF (UEFI), a virtio disk and NIC, and the `x86-64-v3` CPU
  type by default (Rocky 10 needs it). Change it with `PROXMOX_CPU_TYPE`.
- The ISO is looked for in `iso_dir`, then `iso_download_dir`, then downloaded
  (to `iso_download_dir`), and uploaded to `PROXMOX_ISO_STORAGE_POOL` on every
  build.
- The network bridge needs DHCP and internet access during the build.
- To watch an install, run `qm terminal <vmid>` on the node (the serial
  console).
- The finished template keeps a Proxmox cloud-init drive, so clones can be
  configured from the Proxmox UI or API.
- There is no `.metadata` file: the image metadata (services, capabilities,
  firmware, login) is written to the template's Notes as JSON in an HTML
  comment on the first line, followed by a human-readable summary.
- Images log in as `root` with the default password `Packer-Default-1`, which
  is recorded in the template's Notes. It is a well-known default: change it
  with `-var privileged_password=...` and rotate it on anything you keep.
