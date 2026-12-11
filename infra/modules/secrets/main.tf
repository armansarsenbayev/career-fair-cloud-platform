# Every credential is generated here and stored only in SSM Parameter Store as
# SecureString (encrypted with the AWS managed KMS key alias/aws/ssm).
# Servers read them at boot with their instance role; nothing is in git,
# user data or images. They do sit in the Terraform state, which is why the
# state lives in a private, encrypted, versioned S3 bucket (see backend.tf).

locals {
  db_users = ["admin", "app_rw", "app_ro", "repl"]
  length   = max(var.password_length, var.password_min_length)
}

check "password_policy" {
  assert {
    condition     = local.length >= var.password_min_length
    error_message = "Generated passwords are shorter than the variant minimum."
  }
}

# Satisfies the variant policy: >= 14 chars, upper + lower + digit;
# a symbol only when the variant requires one (it does not: symbol = no).
resource "random_password" "db" {
  for_each = toset(local.db_users)

  length           = local.length
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  special          = var.password_require_symbol
  min_special      = var.password_require_symbol ? 1 : 0
  override_special = "!#%+=_-"
}

resource "random_password" "secret_key" {
  length  = 48 # the app refuses to start below 32
  special = false
}

resource "random_password" "k3s_token" {
  length  = 48
  special = false
}

resource "aws_ssm_parameter" "db" {
  for_each = random_password.db

  name        = "/${var.prefix}/db/${each.key}_password"
  description = "MySQL password for ${each.key}"
  type        = "SecureString"
  value       = each.value.result
}

resource "aws_ssm_parameter" "secret_key" {
  name        = "/${var.prefix}/app/secret_key"
  description = "campus-app SECRET_KEY"
  type        = "SecureString"
  value       = random_password.secret_key.result
}

resource "aws_ssm_parameter" "k3s_token" {
  name        = "/${var.prefix}/k3s/token"
  description = "Join token for k3s agents"
  type        = "SecureString"
  value       = random_password.k3s_token.result
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
