#!/usr/bin/env bash
# Deletes the EKS cluster after asking, then checks that nothing billable is left
# (10 to 15 minutes). Kept, free and reused by up.sh: the IAM deploy role and OIDC provider,
# the SSM parameter, the Cloudflare tunnel and DNS, the GitHub secret AWS_DEPLOY_ROLE_ARN.
set -euo pipefail

cd "$(dirname "$0")/../.."

export AWS_PROFILE="${AWS_PROFILE:-eks}"
CLUSTER=airline-hello
REGION=eu-central-1

if aws eks describe-cluster --name "$CLUSTER" --region "$REGION" >/dev/null 2>&1; then
  read -r -p "Delete cluster $CLUSTER with everything running in it? [y/N] " answer
  [ "$answer" = "y" ] || { echo "aborted"; exit 1; }
  eksctl delete cluster -f k8s/hello/cluster.yaml --wait
else
  echo "Cluster $CLUSTER does not exist; only checking for leftovers."
fi

echo
echo "==> Leftover check (everything below should be 0)"
leftovers=0
check() {   # label, then an aws command that prints one number
  local label=$1 count
  shift
  count=$("$@")
  printf '   %-48s %s\n' "$label" "$count"
  [ "$count" = "0" ] || leftovers=1
}
check "EC2 instances of the cluster (not terminated)" \
  aws ec2 describe-instances --region "$REGION" \
    --filters "Name=tag:eks:cluster-name,Values=$CLUSTER" \
              "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'length(Reservations[].Instances[])' --output text
check "Load balancers (ELBv2) in the region" \
  aws elbv2 describe-load-balancers --region "$REGION" \
    --query 'length(LoadBalancers)' --output text
check "Unattached EBS volumes (billed while they exist)" \
  aws ec2 describe-volumes --region "$REGION" --filters Name=status,Values=available \
    --query 'length(Volumes)' --output text
check "Elastic IPs in the region" \
  aws ec2 describe-addresses --region "$REGION" --query 'length(Addresses)' --output text

if [ "$leftovers" = 0 ]; then
  echo "   nothing billable left."
else
  echo "   ⚠ something is left — inspect it before assuming the bill is zero."
  exit 2
fi
