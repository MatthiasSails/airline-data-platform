#!/usr/bin/env bash
# Build the EKS hello-world cluster from nothing, in the order the parts depend on
# each other, and hand the first deploy to the GitHub workflow.
#
#   k8s/hello/up.sh            (from anywhere; takes ~20 min, most of it eksctl)
#
# Safe to re-run: every step checks or is idempotent, so a run that stopped halfway
# continues where it left off. Tear down with k8s/hello/down.sh.
#
# Needs: eksctl, kubectl, helm, terraform, gh, the AWS profile `eks`, and the local
# Terraform state of infra/eks-hello-tunnel (it holds the tunnel token).
set -euo pipefail

cd "$(dirname "$0")/../.."          # repo root, so all paths below are repo-relative

export AWS_PROFILE="${AWS_PROFILE:-eks}"
CLUSTER=airline-hello
REGION=eu-central-1
ESO_VERSION=2.15.0                  # keep in step with k8s/external-secrets/values.yaml
KPS_VERSION=94.2.2                  # kube-prometheus-stack; keep in step with k8s/monitoring/values.yaml

step() { printf '\n==> %s\n' "$*"; }

# Retry a command a few times: right after Helm returns, the ESO admission webhook can
# still refuse connections for a few seconds.
retry() {
  local n
  for n in 1 2 3 4 5 6; do
    "$@" && return 0
    echo "   attempt $n failed, retrying in 10 s"
    sleep 10
  done
  return 1
}

step "1/9 Cluster $CLUSTER"
if aws eks describe-cluster --name "$CLUSTER" --region "$REGION" >/dev/null 2>&1; then
  echo "   exists, skipping eksctl create"
  eksctl utils write-kubeconfig --cluster "$CLUSTER" --region "$REGION" >/dev/null
else
  # Also creates the Pod Identity add-on and the ESO role (iam section of cluster.yaml)
  # and writes the kubeconfig context.
  eksctl create cluster -f k8s/hello/cluster.yaml
fi

step "2/9 Console access for admin-mk"
# Not in cluster.yaml because the ARN carries the account id; read it at run time.
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
ADMIN_ARN="arn:aws:iam::${ACCOUNT_ID}:user/admin-mk"
if aws eks describe-access-entry --cluster-name "$CLUSTER" --region "$REGION" \
     --principal-arn "$ADMIN_ARN" >/dev/null 2>&1; then
  echo "   access entry exists"
else
  aws eks create-access-entry --cluster-name "$CLUSTER" --region "$REGION" \
    --principal-arn "$ADMIN_ARN" --type STANDARD >/dev/null
fi
aws eks associate-access-policy --cluster-name "$CLUSTER" --region "$REGION" \
  --principal-arn "$ADMIN_ARN" \
  --policy-arn arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy \
  --access-scope type=cluster >/dev/null
unset ACCOUNT_ID ADMIN_ARN

step "3/9 Deploy role access entry (infra/eks-deploy-role)"
# The IAM role survives a cluster deletion, its access entry does not. Terraform notices
# the missing entry on refresh and plans to recreate it. Deliberately interactive (no
# -auto-approve): read the plan — it should only add the access entry and its policy
# association. Anything else means the code or the account changed; answer "no".
terraform -chdir=infra/eks-deploy-role init -input=false >/dev/null
terraform -chdir=infra/eks-deploy-role apply

step "4/9 External Secrets Operator $ESO_VERSION"
helm repo add external-secrets https://charts.external-secrets.io >/dev/null 2>&1 || true
helm repo update external-secrets >/dev/null
helm upgrade --install external-secrets external-secrets/external-secrets \
  --version "$ESO_VERSION" -n external-secrets --create-namespace \
  -f k8s/external-secrets/values.yaml --wait

step "5/9 ClusterSecretStore"
retry kubectl apply -f k8s/external-secrets/store.yaml
kubectl wait --for=condition=Ready clustersecretstore/aws-parameter-store --timeout=2m

step "6/9 ExternalSecret gold-api-db (bootstrap, not applied by CI)"
retry kubectl apply -f k8s/hello/gold-secret.yaml
kubectl wait --for=condition=Ready externalsecret/gold-api-db --timeout=2m

step "7/9 Tunnel connector token"
# Read from the local Terraform state; never printed, piped straight into the Secret.
terraform -chdir=infra/eks-hello-tunnel output -raw tunnel_token \
  | kubectl create secret generic cloudflared-token --from-file=token=/dev/stdin \
      --dry-run=client -o yaml \
  | kubectl apply -f -

step "8/9 Monitoring: kube-prometheus-stack $KPS_VERSION + architecture dashboard"
# Prometheus + Grafana in namespace monitoring; see k8s/monitoring/README.md.
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
helm repo update prometheus-community >/dev/null
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --version "$KPS_VERSION" -n monitoring --create-namespace \
  -f k8s/monitoring/values.yaml --wait
# Grafana's sidecar loads every ConfigMap labelled grafana_dashboard=1.
kubectl -n monitoring create configmap grafana-dashboard-architecture \
    --from-file=architecture.json=k8s/monitoring/dashboards/architecture.json \
    --dry-run=client -o yaml \
  | kubectl label --local -f - grafana_dashboard=1 -o yaml \
  | kubectl apply -f -

step "9/9 First deploy via GitHub Actions"
# Same path as every later deploy: the workflow applies landing, cloudflared and gold.
gh workflow run deploy-eks.yml --ref main
sleep 5
echo "   started. Follow it with:  gh run watch \$(gh run list --workflow deploy-eks.yml --limit 1 --json databaseId --jq '.[0].databaseId')"
echo "   then check:               kubectl get pods"
echo "   Grafana:                  kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80"
echo "                             -> http://localhost:3000/d/airline-architecture"
