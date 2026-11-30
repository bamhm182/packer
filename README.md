# packer

[Packer](https://developer.hashicorp.com/packer) templates for building base
(and, where applicable, desktop) images of common operating systems for a
range of virtualization hosts, written in current HCL2 syntax.

The goal is a simple, readable record of how to get a clean install of each
OS onto each type of host, automatically. The images are intentionally
minimal: no site-specific configuration, just a sensible starting point to
build on.

## Layout

Templates are grouped by the kind of host they build for:

- `libvirt/`: QEMU/KVM images
- `docker/`: container images
- `proxmox/`: Proxmox VE templates
- `tart/`: macOS and Linux VMs on Apple silicon

Each OS has a base variant (a minimal install with remote access) and, where it
makes sense, a desktop variant.

## Requirements

- [Packer](https://developer.hashicorp.com/packer/install)
- The tooling for the host you are building for (for example QEMU, Docker, a
  Proxmox server, or Tart)

## Usage

```sh
packer init <template-directory>
packer validate <template-directory>
packer build <template-directory>
```

See the README in each directory for host-specific variables and notes.

## License

See `LICENSE` once one is added.
