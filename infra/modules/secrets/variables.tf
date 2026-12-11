variable "prefix" {
  type = string
}

variable "password_min_length" {
  type = number
}

variable "password_require_symbol" {
  type = bool
}

variable "password_length" {
  description = "Length of generated DB passwords (must be >= the variant minimum)"
  type        = number
  default     = 24
}
