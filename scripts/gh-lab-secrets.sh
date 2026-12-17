#!/usr/bin/env bash
# Copy the current Learner Lab session credentials into GitHub Actions and
# switch deploys on. Run after every "Start Lab" (the keys live ~4 hours).
#   scripts/gh-lab-secrets.sh        -> secrets updated, DEPLOY_ENABLED=true
#   scripts/gh-lab-secrets.sh off    -> DEPLOY_ENABLED=false (lab stopped)
# Learner Lab cannot create the IAM role that GitHub OIDC would assume, so
# short-lived lab keys in encrypted repo secrets are the documented fallback.
set -euo pipefail
if [ "${1:-}" = "off" ]; then
  gh variable set DEPLOY_ENABLED --body false
  echo "deploys switched off"
  exit 0
fi
for k in aws_access_key_id aws_secret_access_key aws_session_token; do
  aws configure get "$k" --profile default | gh secret set "$(echo "$k" | tr '[:lower:]' '[:upper:]')"
done
gh variable set DEPLOY_ENABLED --body true
echo "lab credentials copied to GitHub secrets; deploys switched on"
