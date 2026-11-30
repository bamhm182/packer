# Proxmox connection and placement, shared by every proxmox template.
# Values come from the environment: copy .env.example in the repo root to .env, fill it in and
# export it before running Packer (set -a && . ./.env && set +a). Every value is a string because
# env() returns one; the templates convert them where needed.

# ~~~~~ API ~~~~~

variable "proxmox_url" {
  type    = string
  default = env("PROXMOX_URL") # e.g. https://pve.example.com:8006/api2/json
}

variable "proxmox_username" {
  type    = string
  default = env("PROXMOX_USERNAME") # API token ID, e.g. packer@pve!packer
}

variable "proxmox_token" {
  type      = string
  default   = env("PROXMOX_TOKEN") # API token secret
  sensitive = true
}

variable "proxmox_insecure_skip_tls_verify" {
  type    = string
  default = env("PROXMOX_INSECURE_SKIP_TLS_VERIFY") # "true" for the node's default self-signed certificate
}

# ~~~~~ Placement ~~~~~

variable "proxmox_node" {
  type    = string
  default = env("PROXMOX_NODE") # Node the build VM runs on and the template is kept on
}

variable "proxmox_pool" {
  type    = string
  default = env("PROXMOX_POOL") # Resource pool for the template; "" for none
}

# ~~~~~ Storage ~~~~~

variable "proxmox_disk_storage_pool" {
  type    = string
  default = env("PROXMOX_DISK_STORAGE_POOL") # Root disk, EFI vars disk and cloud-init drive, e.g. local-lvm
}

variable "proxmox_disk_format" {
  type    = string
  default = env("PROXMOX_DISK_FORMAT") # raw for LVM-thin, ZFS and Ceph; qcow2 for directory storage
}

variable "proxmox_iso_storage_pool" {
  type    = string
  default = env("PROXMOX_ISO_STORAGE_POOL") # Storage with the ISO content type, e.g. local
}

# ~~~~~ Network ~~~~~

variable "proxmox_bridge" {
  type    = string
  default = env("PROXMOX_BRIDGE") # Needs DHCP and a route to the internet during the build
}

variable "proxmox_vlan_tag" {
  type    = string
  default = env("PROXMOX_VLAN_TAG") # "" for untagged
}

# ~~~~~~ CPU ~~~~~~

variable "proxmox_cpu_type" {
  type    = string
  default = env("PROXMOX_CPU_TYPE") # x86-64-v3 or newer: Rocky 10 needs x86-64-v3
}
