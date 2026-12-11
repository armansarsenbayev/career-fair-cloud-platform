#!/usr/bin/env bash
# Empty a versioned S3 bucket (all versions + delete markers) and delete it.
# Called by Terraform at destroy time (see modules/storage and bootstrap).
# Why a script: Learner Lab's SCP denies s3:GetBucketObjectLockConfiguration,
# which the aws_s3_bucket resource needs, so buckets are created and deleted
# with the AWS CLI and only their settings are Terraform resources.
set -euo pipefail
B="$1"

if ! aws s3api head-bucket --bucket "$B" 2>/dev/null; then
  echo "bucket $B does not exist, nothing to delete"
  exit 0
fi

while true; do
  BATCH=$(aws s3api list-object-versions --bucket "$B" --max-items 1000 --output json \
    --query '{Objects: [Versions[].{Key: Key, VersionId: VersionId}, DeleteMarkers[].{Key: Key, VersionId: VersionId}][]}')
  COUNT=$(echo "$BATCH" | jq '.Objects | length')
  [ "$COUNT" -eq 0 ] && break
  echo "deleting $COUNT object versions from $B"
  aws s3api delete-objects --bucket "$B" --delete "$BATCH" >/dev/null
done

aws s3api delete-bucket --bucket "$B"
echo "bucket $B deleted"
