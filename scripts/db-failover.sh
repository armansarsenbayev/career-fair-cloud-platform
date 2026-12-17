#!/usr/bin/env bash
# DB failover drill (RTO 1 h, RPO 1 h): primary 10.86.20.10 (us-east-1a)
# -> replica 10.86.21.10 (us-east-1b). Run from the repo root in WSL.
#   1. writes a marker booth through the ALB (the last write before the failure)
#   2. STOPS the primary VM (simulated server/zone failure)          t0
#   3. promotes the replica: STOP REPLICA, RESET REPLICA ALL, read_only OFF
#   4. points the app to the replica (ConfigMap DB_URL) and restarts the pods
#   5. waits until the ALB serves /readyz = 200 and the marker is there  t1
# RTO = t1 - t0. RPO = did the marker survive (data loss = 0 if yes).
# Everything goes through SSM Run Command: no SSH, no open Kubernetes API.
set -euo pipefail
export AWS_PAGER=""
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
P="${PREFIX:-ci-arman-sarsenbayev-3708}"
NEW_DB=10.86.21.10

id_of() {
  aws ec2 describe-instances --filters "Name=tag:Name,Values=$P-$1" "Name=instance-state-name,Values=running" \
    --query 'Reservations[0].Instances[0].InstanceId' --output text
}
run() { # run <instance-id> <command>...  (prints status + output)
  local inst=$1; shift
  local params cid status
  params=$(jq -nc '{commands: $ARGS.positional}' --args "$@")
  cid=$(aws ssm send-command --instance-ids "$inst" --document-name AWS-RunShellScript \
    --parameters "$params" --query Command.CommandId --output text)
  status=Pending
  while [ "$status" = Pending ] || [ "$status" = InProgress ] || [ "$status" = Delayed ]; do
    sleep 2
    status=$(aws ssm get-command-invocation --command-id "$cid" --instance-id "$inst" --query Status --output text 2>/dev/null || echo Pending)
  done
  aws ssm get-command-invocation --command-id "$cid" --instance-id "$inst" \
    --query '[StandardOutputContent, StandardErrorContent]' --output text
  [ "$status" = Success ]
}
ts() { date -u +%H:%M:%S; }

echo "[$(ts)] looking up the ALB and the instances"
DNS=$(aws elbv2 describe-load-balancers --names "$P-alb" --query 'LoadBalancers[0].DNSName' --output text)
URL="https://$DNS"
PRIMARY=$(id_of mysql-primary)
REPLICA=$(id_of mysql-replica)
SERVER=$(id_of k3s-server)
echo "url=$URL"
echo "primary=$PRIMARY replica=$REPLICA k3s-server=$SERVER"
for v in "$PRIMARY" "$REPLICA" "$SERVER"; do
  case "$v" in i-*) ;; *) echo "an instance is not running (got '$v'), stop"; exit 1 ;; esac
done

MARK="Failover marker $(date -u +%H%M%S)"
echo "[$(ts)] writing the marker booth: $MARK"
curl -skf --max-time 10 -X POST "$URL/api/items" -H 'content-type: application/json' \
  -d "{\"title\":\"$MARK\",\"description\":\"last write before the primary dies\"}"; echo
sleep 2 # normal replication lag is well under a second

T0=$(date +%s); echo "[$(ts)] t0: stopping the primary VM"
aws ec2 stop-instances --instance-ids "$PRIMARY" --query 'StoppingInstances[0].CurrentState.Name' --output text

echo "[$(ts)] promoting the replica"
run "$REPLICA" \
  "mysql -e \"STOP REPLICA; RESET REPLICA ALL; SET PERSIST super_read_only = OFF; SET PERSIST read_only = OFF;\"" \
  "mysql -N -e \"SELECT CONCAT('read_only=', @@read_only, ' booths=', COUNT(*)) FROM campus.items\"" \
  "mysql -N -e \"SELECT CONCAT('marker on the replica: ', title) FROM campus.items WHERE title = '$MARK'\""

echo "[$(ts)] pointing the app to $NEW_DB and restarting the pods"
run "$SERVER" \
  "/usr/local/bin/kubectl -n career-fair patch configmap campus-config --type merge -p '{\"data\":{\"DB_URL\":\"mysql+pymysql://app_rw:\${DB_PASSWORD}@$NEW_DB:3306/campus\"}}'" \
  "/usr/local/bin/kubectl -n career-fair rollout restart deployment/campus-app" \
  "/usr/local/bin/kubectl -n career-fair rollout status deployment/campus-app --timeout=300s"

echo "[$(ts)] waiting for the ALB"
until curl -skf --max-time 3 "$URL/readyz" >/dev/null && grep -q "$MARK" <<< "$(curl -sk --max-time 5 "$URL/api/items")"; do sleep 2; done
T1=$(date +%s)
echo "[$(ts)] t1: the site is healthy again and the marker is there"
echo "RTO = $((T1 - T0)) s (target 3600 s); data loss: none (marker \"$MARK\" survived)"
curl -sk "$URL/info"; echo
