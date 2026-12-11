variable "prefix" {
  type = string
}

variable "backup_retention_days" {
  type = number
}

variable "region" {
  type = string
}

variable "noncurrent_version_days" {
  description = "How long an overwritten or deleted attachment version is kept"
  type        = number
  default     = 30
}
