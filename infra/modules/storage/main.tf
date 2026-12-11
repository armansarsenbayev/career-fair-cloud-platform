# One private bucket for the app attachments (items/) and the database
# backups (backups/). Versioned, encrypted, never public.
#
# Learner Lab's SCP denies s3:GetBucketObjectLockConfiguration, and the
# aws_s3_bucket resource calls it on every read. So the bucket itself is
# created and deleted by the AWS CLI (scripts/create-bucket.sh and
# delete-bucket.sh), and every setting below is a normal Terraform resource.
# In a real account this block would simply be an aws_s3_bucket resource.

resource "terraform_data" "files" {
  input = {
    bucket = "${var.prefix}-files"
    region = var.region
    tag    = var.prefix
    # paths relative to infra/, where terraform runs
    create = "${path.module}/../../../scripts/create-bucket.sh"
    delete = "${path.module}/../../../scripts/delete-bucket.sh"
  }

  provisioner "local-exec" {
    command = "bash ${self.input.create} ${self.input.bucket} ${self.input.region} ${self.input.tag}"
  }

  # Empties every version and delete marker, then deletes the bucket.
  provisioner "local-exec" {
    when    = destroy
    command = "bash ${self.input.delete} ${self.input.bucket}"
  }
}

locals {
  bucket     = terraform_data.files.output.bucket
  bucket_arn = "arn:aws:s3:::${terraform_data.files.output.bucket}"
}

resource "aws_s3_bucket_ownership_controls" "files" {
  bucket = local.bucket
  rule {
    object_ownership = "BucketOwnerEnforced" # ACLs off
  }
}

resource "aws_s3_bucket_public_access_block" "files" {
  bucket                  = local.bucket
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "files" {
  bucket = local.bucket
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "files" {
  bucket = local.bucket
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "files" {
  bucket = local.bucket

  # Attachments: move to the cheaper Infrequent Access class after 30 days,
  # expire old (noncurrent) versions.
  rule {
    id     = "attachments"
    status = "Enabled"
    filter {
      prefix = "items/"
    }
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_days
    }
  }

  # Logical backups (mysqldump): keep backup_retention_days, then delete.
  rule {
    id     = "db-backups-retention"
    status = "Enabled"
    filter {
      prefix = "backups/"
    }
    expiration {
      days = var.backup_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
  }

  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.files]
}

# Refuse plain HTTP: every request must use TLS.
data "aws_iam_policy_document" "tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      local.bucket_arn,
      "${local.bucket_arn}/*",
    ]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "files" {
  bucket = local.bucket
  policy = data.aws_iam_policy_document.tls_only.json

  depends_on = [aws_s3_bucket_public_access_block.files]
}
