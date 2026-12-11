#!/usr/bin/env bash
# Create an S3 bucket if it does not exist yet (idempotent).
# Called by Terraform at create time (see modules/storage and bootstrap).
set -euo pipefail
B="$1"
REGION="${2:-us-east-1}"
PROJECT="${3:-}"

tag_bucket() {
  # default_tags of the provider do not reach a CLI-made bucket, so tag it here
  [ -n "$PROJECT" ] && aws s3api put-bucket-tagging --bucket "$B" \
    --tagging "TagSet=[{Key=Project,Value=$PROJECT},{Key=Name,Value=$B},{Key=ManagedBy,Value=terraform}]"
  return 0
}

if aws s3api head-bucket --bucket "$B" 2>/dev/null; then
  echo "bucket $B already exists and is ours"
  tag_bucket
  exit 0
fi

if [ "$REGION" = "us-east-1" ]; then
  aws s3api create-bucket --bucket "$B" --region "$REGION" >/dev/null
else
  aws s3api create-bucket --bucket "$B" --region "$REGION" \
    --create-bucket-configuration LocationConstraint="$REGION" >/dev/null
fi
aws s3api wait bucket-exists --bucket "$B"
tag_bucket
echo "bucket $B created in $REGION"
