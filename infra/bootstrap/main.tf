# One-time bootstrap: the S3 bucket that holds the main Terraform state.
# Run once per AWS account (terraform init && terraform apply here), then use
# infra/ with the S3 backend. This small state stays local and is git-ignored.

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "resource_prefix" {
  type    = string
  default = "ci-arman-sarsenbayev-3708"
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = {
      Project   = var.resource_prefix
      Course    = "CSS4005"
      ManagedBy = "terraform"
    }
  }
}

# Created with the AWS CLI because Learner Lab's SCP denies
# s3:GetBucketObjectLockConfiguration, which aws_s3_bucket needs
# (same approach as modules/storage). Deleted last, at teardown.
resource "terraform_data" "state" {
  input = {
    bucket = "${var.resource_prefix}-tfstate"
    region = "us-east-1"
    tag    = var.resource_prefix
    create = "${path.module}/../../scripts/create-bucket.sh"
    delete = "${path.module}/../../scripts/delete-bucket.sh"
  }

  provisioner "local-exec" {
    command = "bash ${self.input.create} ${self.input.bucket} ${self.input.region} ${self.input.tag}"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "bash ${self.input.delete} ${self.input.bucket}"
  }
}

locals {
  bucket = terraform_data.state.output.bucket
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = local.bucket
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = local.bucket
  versioning_configuration {
    status = "Enabled" # every state version can be recovered
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = local.bucket
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

output "state_bucket" {
  value = local.bucket
}
