#!/usr/bin/env bash
# Build -> push -> deploy, from the repo root, with AWS credentials loaded.
#   scripts/release.sh            deploy the current commit (short git SHA tag)
#   scripts/release.sh <tag>      redeploy an image that is already in ECR (rollback)
# 1. builds the image and pushes it to ECR with an immutable tag = git SHA
# 2. uploads the Kubernetes manifests to s3://<bucket>/deploy/k8s/
# 3. runs deploy-app.sh on the k3s server through SSM Run Command
#    (no SSH, no Kubernetes API exposed) and fails if the rollout fails.
set -euo pipefail
export AWS_PAGER="" # print AWS CLI output directly, no less pager
REGION="${AWS_DEFAULT_REGION:-us-east-1}"
PREFIX="${PREFIX:-ci-arman-sarsenbayev-3708}"
REPO_NAME="$PREFIX-campus-app"
TAG="${1:-$(git rev-parse --short=12 HEAD)}"

REPO=$(aws ecr describe-repositories --region "$REGION" --repository-names "$REPO_NAME" \
  --query 'repositories[0].repositoryUri' --output text)
REGISTRY="${REPO%%/*}"
SERVER=$(aws ec2 describe-instances --region "$REGION" \
  --filters "Name=tag:Name,Values=$PREFIX-k3s-server" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)

if aws ecr describe-images --region "$REGION" --repository-name "$REPO_NAME" --image-ids imageTag="$TAG" >/dev/null 2>&1; then
  echo "image $REPO:$TAG is already in ECR (tags are immutable), skipping build"
else
  if [ -n "${1:-}" ]; then echo "tag $TAG is not in ECR"; exit 1; fi
  if [ -n "$(git status --porcelain --untracked-files=no)" ]; then echo "commit your changes first: the tag must match a commit"; exit 1; fi
  aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"
  docker build --provenance=false -t "$REPO:$TAG" . # one plain image, no index
  docker push "$REPO:$TAG"
fi

aws s3 sync deploy/k8s "s3://$PREFIX-files/deploy/k8s/" --delete --region "$REGION"

CMD=$(aws ssm send-command --region "$REGION" --instance-ids "$SERVER" \
  --document-name AWS-RunShellScript --comment "deploy $TAG" --timeout-seconds 600 \
  --parameters commands="/usr/local/bin/deploy-app.sh $TAG" \
  --query Command.CommandId --output text)
echo "deploy $TAG on $SERVER, SSM command $CMD"

STATUS=Pending
while [ "$STATUS" = Pending ] || [ "$STATUS" = InProgress ] || [ "$STATUS" = Delayed ]; do
  sleep 5
  STATUS=$(aws ssm get-command-invocation --region "$REGION" --command-id "$CMD" --instance-id "$SERVER" \
    --query Status --output text 2>/dev/null || echo Pending)
done
aws ssm get-command-invocation --region "$REGION" --command-id "$CMD" --instance-id "$SERVER" \
  --query '[StandardOutputContent, StandardErrorContent]' --output text
echo "deploy status: $STATUS"
[ "$STATUS" = Success ]
