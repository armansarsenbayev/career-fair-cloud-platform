# Remote state in S3 (created once by infra/bootstrap).
# The state contains generated passwords, so the bucket is private, encrypted
# and versioned, and the lock file stops two applies from running at once.
# Backend blocks cannot use variables: the prefix is written out here.
terraform {
  backend "s3" {
    bucket       = "ci-arman-sarsenbayev-3708-tfstate"
    key          = "platform/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
