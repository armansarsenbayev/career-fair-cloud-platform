variable "prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "alert_email" {
  description = "Where alarm e-mails go (confirm the SNS subscription e-mail). Empty = no subscription"
  type        = string
  default     = ""
}

variable "alert_cpu_pct" {
  description = "Variant: CPU alarm threshold, %"
  type        = number
}

variable "alert_5xx_per_min" {
  description = "Variant: 5xx alarm threshold per minute"
  type        = number
}

variable "latency_p95_seconds" {
  type    = number
  default = 0.5
}

variable "replica_lag_seconds" {
  description = "Replication lag alarm (far inside RPO 1 h)"
  type        = number
  default     = 300
}

variable "log_retention_days" {
  type    = number
  default = 7
}

variable "asg_name" {
  type = string
}

variable "alb_arn_suffix" {
  type = string
}

variable "target_group_arn_suffix" {
  type = string
}
