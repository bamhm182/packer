# packer

[Packer](https://developer.hashicorp.com/packer) templates for building base
(and, where applicable, desktop) images of common operating systems for a
range of virtualization hosts, written in current HCL2 syntax.

The goal is a simple, readable record of how to get a clean install of each
OS onto each type of host, automatically. The images are intentionally
minimal: no site-specific configuration, just a sensible starting point to
build on.

## Layout

Templates live under `src/`, grouped by the kind of host they build for:

- `src/libvirt/linux/`: Linux distributions (Ubuntu, Debian, Fedora, Rocky, Alpine, Kali, FreeBSD), plus hypervisors and appliances (Proxmox VE, ESXi, vCenter, Talos, Fedora CoreOS)
- `src/libvirt/windows/`: Windows 7, 8.1, 10, 11 and Server 2025 (see its README for the ISOs you need)
- `src/libvirt/network/`: router images (OPNsense, pfSense, OpenWrt, VyOS, RouterOS)
- `src/proxmox/`: the same Linux distributions as Proxmox VE templates (see its README and `.env.example`)
- `src/common/`: installer configs, boot commands and provisioner scripts shared by templates

Layout is `<host>/<family>/<distro>/<release>/<variant>`. Each OS has a `base` variant (a minimal install with SSH) and, where it makes
sense, a `desktop` variant. For Kali and Windows there is no server edition, so `base` is already a full desktop install. Every template directory symlinks the shared
variable files (`globals.pkr.hcl`, `linux.pkr.hcl`) that Packer loads
automatically.

## Requirements

- [Packer](https://developer.hashicorp.com/packer/install)

## Usage

```sh
cd src/libvirt/linux/ubuntu/24.04/base
packer init .
packer build .
```

The finished image and a `.metadata` JSON file (services, firmware, login
user and so on) are written to `baselines_dir`
(default `/var/lib/libvirt/images/baselines`), as `<name>.qcow2` and
`<name>.metadata`. Installer ISOs are looked for in `iso_dir` and
`iso_download_dir`, and downloaded if missing.

## Default credentials

Images log in as `root` with the password `Packer-Default-1`. It is a
well-known default for building and testing: change it with
`-var privileged_password=...` (and rotate it on any image you keep).

## License

[MIT](LICENSE)
