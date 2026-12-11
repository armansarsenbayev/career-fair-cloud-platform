# Learner Lab does not allow creating IAM roles, so the instances use the
# provided LabInstanceProfile (LabRole). It is much broader than needed.
#
# The policy document below is the least-privilege policy the node role would
# get in a real account. Terraform renders it with the real ARNs (output
# least_privilege_policy_json, saved in docs/iam/node-policy.json) but does
# not attach it: a data source creates nothing in AWS.

data "aws_iam_instance_profile" "lab" {
  name = "LabInstanceProfile"
}

data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "node" {
  statement {
    sid       = "ReadOwnSecrets"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = [var.ssm_path_arn]
  }

  statement {
    sid       = "DecryptSecretsViaSsmOnly"
    actions   = ["kms:Decrypt"]
    resources = ["arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${var.region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "AttachmentsReadWrite"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.bucket_arn}/items/*"]
  }

  statement {
    sid       = "BackupsWriteOnlyFromDb"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["${var.bucket_arn}/backups/*"]
  }

  statement {
    sid       = "ReadDeployManifests"
    actions   = ["s3:GetObject"]
    resources = ["${var.bucket_arn}/deploy/*"]
  }

  statement {
    sid       = "BucketHealthCheck"
    actions   = ["s3:ListBucket"]
    resources = [var.bucket_arn]
  }

  statement {
    sid       = "PullOwnImage"
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
    resources = ["arn:aws:ecr:${var.region}:${data.aws_caller_identity.current.account_id}:repository/${var.prefix}-*"]
  }

  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"] # this action does not support resource-level permissions
  }

  statement {
    sid       = "MetricsAndLogs"
    actions   = ["cloudwatch:PutMetricData", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  statement {
    sid       = "ListSnapshotsForRetention"
    actions   = ["ec2:DescribeSnapshots"]
    resources = ["*"] # Describe* actions do not support resource-level permissions
  }

  statement {
    sid       = "OwnDbSnapshots"
    actions   = ["ec2:CreateSnapshot", "ec2:DeleteSnapshot", "ec2:CreateTags"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = [var.prefix]
    }
  }
}
