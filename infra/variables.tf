# ---- Personal variant (values live in terraform.tfvars) ----
variable "theme" {
  description = "Variant theme: APP_NAME and what the items are"
  type        = string
}

variable "resource_prefix" {
  description = "Variant prefix for every resource name and the Project tag"
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9-]{3,40}$", var.resource_prefix))
    error_message = "Use lowercase letters, digits and dashes (it is also part of S3 bucket names)."
  }
}

variable "vpc_cidr" {
  description = "Variant VPC CIDR (a /16)"
  type        = string
  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr must be a valid /16, e.g. 10.86.0.0/16."
  }
}

variable "traffic_pattern" {
  description = "steady | spiky | scheduled-peaks (drives the scaling policy)"
  type        = string
  validation {
    condition     = contains(["steady", "spiky", "scheduled-peaks"], var.traffic_pattern)
    error_message = "traffic_pattern must be steady, spiky or scheduled-peaks."
  }
}

variable "rpo_minutes" {
  description = "Variant RPO in minutes (max data loss)"
  type        = number
}

variable "rto_minutes" {
  description = "Variant RTO in minutes (max time to recover)"
  type        = number
}

variable "monthly_budget_usd" {
  description = "Variant monthly budget cap"
  type        = number
}

variable "db_engine" {
  description = "Self-hosted database engine"
  type        = string
  validation {
    condition     = contains(["mysql", "postgresql"], var.db_engine)
    error_message = "db_engine must be mysql or postgresql."
  }
}

variable "clickhouse_required" {
  description = "Variant: self-hosted ClickHouse node needed"
  type        = bool
}

variable "cluster_variant" {
  description = "Cluster type given by the variant"
  type        = string
}

variable "cluster" {
  description = "Cluster type actually built (see docs/adr/0002)"
  type        = string
  validation {
    condition     = contains(["k3s-on-autoscaled-vms", "k3s-fixed-3-nodes", "managed-k8s-if-credits"], var.cluster)
    error_message = "Unknown cluster type."
  }
}

variable "hpa_cpu_target" {
  description = "HorizontalPodAutoscaler CPU target, %"
  type        = number
}

variable "password_min_length" {
  description = "Password policy: minimum length"
  type        = number
}

variable "password_require_symbol" {
  description = "Password policy: symbol required"
  type        = bool
}

variable "alert_cpu_pct" {
  description = "CPU alarm threshold, %"
  type        = number
}

variable "alert_5xx_per_min" {
  description = "5xx alarm threshold per minute"
  type        = number
}

variable "backup_retention_days" {
  description = "Snapshot and logical backup retention, days"
  type        = number
}

# ---- Platform settings ----
variable "region" {
  description = "AWS region (Learner Lab allows us-east-1)"
  type        = string
  default     = "us-east-1"
}

variable "azs" {
  description = "Two availability zones"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
  validation {
    condition     = length(var.azs) == 2
    error_message = "Exactly two zones."
  }
}

variable "owner" {
  description = "Student name and ID (tag + APP_OWNER)"
  type        = string
}

variable "node_port" {
  description = "NodePort of the Traefik ingress that the ALB forwards to"
  type        = number
  default     = 30080
}

variable "db_instance_type" {
  description = "MySQL VM size (1 GiB RAM is enough for this app with a 256M buffer pool + swap)"
  type        = string
  default     = "t3.micro"
}

variable "alert_email" {
  description = "Alarm e-mail address. Not committed: export TF_VAR_alert_email=you@example.com"
  type        = string
  default     = ""
}
