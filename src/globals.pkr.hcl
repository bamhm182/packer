variable "privileged_password" {
  type    = string
  default = "Packer-Default-1"
}

variable "standard_password" {
  type    = string
  default = "Packer-Default-1"
}

variable "iso_dir" {
  type    = string
  default = "/var/lib/libvirt/images/isos"
}

variable "baselines_dir" {
  type    = string
  default = "/var/lib/libvirt/images/baselines"
}

variable "build_dir" {
  type    = string
  default = "/var/lib/libvirt/images/build"
}

variable "cpus" {
  type    = number
  default = 4
}

variable "memory" {
  type    = number
  default = 8192
}

variable "efi_firmware_code" {
  type    = string
  default = "/usr/share/OVMF/OVMF_CODE_4M.fd"
}

variable "efi_firmware_vars" {
  type    = string
  default = "/usr/share/OVMF/OVMF_VARS_4M.fd"
}

# ISOs missing from iso_dir are looked for here, and downloaded here if absent
variable "iso_download_dir" {
  type    = string
  default = "~/isos"
}
