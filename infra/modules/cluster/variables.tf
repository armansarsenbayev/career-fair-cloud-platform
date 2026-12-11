variable "prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "subnets" {
  description = "app subnets: { a = { id, cidr, az }, b = { ... } }"
  type = map(object({
    id   = string
    cidr = string
    az   = string
  }))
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

variable "ecr_repository_url" {
  type = string
}

variable "ecr_registry" {
  type = string
}

variable "target_group_arn" {
  type = string
}

variable "node_cpu_target" {
  description = "ASG target tracking: average node CPU %"
  type        = number
}

variable "agents_min" {
  type    = number
  default = 2
}

variable "agents_max" {
  type    = number
  default = 4
}

variable "server_instance_type" {
  type    = string
  default = "t3.small"
}

variable "agent_instance_type" {
  type    = string
  default = "t3.small"
}

variable "k3s_channel" {
  description = "k3s release channel = pinned Kubernetes minor version"
  type        = string
  default     = "v1.33"
}

variable "app_namespace" {
  type    = string
  default = "career-fair"
}
