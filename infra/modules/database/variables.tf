variable "prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "subnets" {
  description = "db subnets: { a = { id, cidr, az }, b = { id, cidr, az } }"
  type = map(object({
    id   = string
    cidr = string
    az   = string
  }))
}

variable "app_cidrs" {
  description = "App tier CIDRs allowed to log in as app_rw / app_ro"
  type        = list(string)
}

variable "security_group_id" {
  type = string
}

variable "instance_profile_name" {
  type = string
}

variable "bucket" {
  type = string
}

variable "password_min_length" {
  type = number
}

variable "password_require_symbol" {
  type = bool
}

variable "backup_retention_days" {
  type = number
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "data_volume_gb" {
  type    = number
  default = 10
}
