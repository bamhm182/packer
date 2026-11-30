variable "privileged_username" {
  type    = string
  default = "Administrator"
}

variable "standard_username" {
  type    = string
  default = "User"
}

variable "disk_size" {
  type    = number
  default = 65536
}
