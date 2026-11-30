# Router images

Router and firewall appliances for QEMU/KVM. Each image has its first NIC on
WAN (DHCP), SSH enabled and the QEMU guest agent running, so the host can find
its address. Built the usual way (`cd <router>/<release>/base && packer init . && packer build .`);
the finished image and its `.metadata` land in `baselines_dir`. Installer and
image files are looked for in `iso_dir` and `iso_download_dir` (under
`network/<router>/`), and downloaded when a public URL is known.

All images log in with the password `Packer-Default-1` (`privileged_password`),
a well-known default: change it with `-var privileged_password=...`.

| Image | Login | Web UI | Source |
|---|---|---|---|
| `opnsense/26.7` | `root` | HTTPS 443 | Official nano image (OPNsense already installed), downloaded and decompressed by Packer |
| `pfsense/2.7.2` | `root` or `admin` (same password) | HTTPS 443 | pfSense CE 2.7.2 installer ISO from Netgate's public mirror (the last offline CE installer) |
| `pfsense/2.9.2` | `root` or `admin` (same password) | HTTPS 443 | Netgate Installer ISO, **not downloadable without an account** (see below); the build needs internet access |
| `openwrt/25.12` | `root` | LuCI, HTTPS 443 | Official x86-64 `ext4-combined-efi` image, downloaded by Packer |
| `vyos/rolling` | `vyos` | none (SSH only) | Rolling release nightly ISO from `vyos/vyos-nightly-build` on GitHub (kept for a limited time: keep your copy) |
| `routeros/7.25` | `admin` | WebFig, HTTP 80 (also Winbox 8291) | MikroTik Cloud Hosted Router image, downloaded by Packer |

WAN has private-network blocking turned off on the firewalls, since a build or
lab network is usually private address space. The LAN is not configured by the
images; add interfaces and configure them yourself.

## Files that cannot be downloaded freely

- **Netgate Installer** (`pfsense/2.9.2`): pfSense CE 2.8 and later only ships
  as the online Netgate Installer. Create a free Netgate Store account, "buy" the
  free pfSense CE installer, download `netgate-installer-v1.2-RELEASE-amd64.iso`
  and place it at `<iso_dir>/network/pfsense/` (or `<iso_download_dir>/network/pfsense/`).
  The checksum is pinned in the template, so a different installer version needs
  `iso_checksum` updated.
- pfSense 2.7.2, OPNsense, OpenWrt, RouterOS and VyOS need nothing by hand.

## Notes

- `routeros` has no shell, so it is configured over its REST API from the build host.
- Free CHR is limited to 1 Mbit/s per interface; a 60-day trial from a MikroTik account lifts it.
- OpenWrt does not upgrade in place between point releases: a new `25.12.x` is a new pin.

## ISOs for the hypervisor and appliance images in `../linux/`

- **ESXi 8.0** (`linux/esxi`) and **vCenter Server 8.0** (`linux/vcenter`): the
  installer ISOs (`VMware-VMvisor-Installer-8.0U3e-24677879.x86_64.iso` and
  `VMware-VCSA-all-8.0.3-24322831.iso`) are only available after logging in to
  the Broadcom support portal. Download them (vSphere 8.0 U3 page) and place
  them at `<iso_dir>/linux/esxi/` and `<iso_dir>/linux/vcenter/` (or under
  `iso_download_dir`). The checksums are pinned in the templates. Without a
  license key both run in 60-day evaluation mode.
- Proxmox VE 9, Talos 1.14 and Fedora CoreOS are downloaded automatically.
