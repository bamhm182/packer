variable "privileged_username" {
  type    = string
  default = "root"
}

variable "standard_username" {
  type    = string
  default = "user"
}

variable "disk_size" {
  type    = number
  default = 16384
}
