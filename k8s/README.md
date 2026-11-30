# k8s — the EKS cluster and what runs on it

Everything for the Kubernetes side of the platform: the cluster definition, the application
manifests, External Secrets and monitoring. The cluster (`airline-hello`, eu-central-1) is built
and deleted on demand, at about 0.21 USD per hour while it runs. Diagrams of the AWS
infrastructure and the Kubernetes objects: [`docs/architecture/`](../docs/architecture/README.md#kubernetes-eks).

## Runbook

| Question | Command (from the repo root) |
|---|---|
| Build the cluster and everything on it | `k8s/hello/up.sh` (~17 min, asks once to confirm a Terraform plan) |
| Delete it and check for billable leftovers | `k8s/hello/down.sh` |
| Is it running? | `AWS_PROFILE=eks aws eks describe-cluster --name airline-hello --query cluster.status` |
| Deploy the current `main` | `gh workflow run deploy-eks.yml --ref main` (runs on its own after every successful main build) |
| What runs? | `kubectl get deploy,svc,pdb` and `kubectl top pods -A` |
| Is the database secret synced? | `kubectl get externalsecret gold-api-db` → `SecretSynced` |
| Grafana | see [`monitoring/README.md`](monitoring/README.md) |

Prerequisites for `up.sh`: `eksctl`, `kubectl`, `helm`, `terraform`, `gh`, the AWS profile `eks`,
and the local Terraform state of [`infra/eks-hello-tunnel/`](../infra/eks-hello-tunnel/README.md).

## Layout

| Path | What | Applied by |
|---|---|---|
| [`hello/cluster.yaml`](hello/cluster.yaml) | eksctl config: VPC, managed node group (2 × t3.medium), Pod Identity add-on, IAM role for External Secrets | `up.sh` step 1 |
| [`hello/landing.yaml`](hello/landing.yaml) | landing page: Deployment, Service, PodDisruptionBudget | CI ([`deploy-eks.yml`](../.github/workflows/deploy-eks.yml)) |
| [`hello/gold.yaml`](hello/gold.yaml) | airlive: `api` (FastAPI) and `gold-dashboard` (Dash), each with Deployment, Service, PodDisruptionBudget | CI |
| [`hello/cloudflared.yaml`](hello/cloudflared.yaml) | Cloudflare Tunnel connector, 2 replicas | CI |
| [`hello/gold-secret.yaml`](hello/gold-secret.yaml) | ExternalSecret: SSM `/airline/gold-api/DATABASE_URL` → Secret `gold-api-db` | `up.sh` step 6 |
| [`external-secrets/values.yaml`](external-secrets/values.yaml) | Helm values for External Secrets Operator 2.15.0 | `up.sh` step 4 |
| [`external-secrets/store.yaml`](external-secrets/store.yaml) | ClusterSecretStore for SSM Parameter Store | `up.sh` step 5 |
| [`monitoring/`](monitoring/README.md) | Helm values for kube-prometheus-stack 94.2.2 and our Grafana dashboard | `up.sh` step 8 |
| [`hello/up.sh`](hello/up.sh) / [`hello/down.sh`](hello/down.sh) | build and teardown scripts | by hand |

## Why the split between CI and `up.sh`

CI deploys with the IAM role from [`infra/eks-deploy-role/`](../infra/eks-deploy-role/README.md),
which holds `AmazonEKSEditPolicy` in namespace `default` only. That policy covers the built-in
workload kinds (Deployment, Service, PodDisruptionBudget), not custom resources and not other
namespaces. So the files CI applies contain built-in kinds only, and everything else is applied
once per cluster build by `up.sh` with admin rights: the ExternalSecret (a CRD object), the two
Helm releases in their own namespaces, and the tunnel token Secret, which comes from the local
Terraform state and must never pass through CI.

## What survives a cluster deletion

The SSM parameter, the IAM deploy role with the GitHub OIDC provider, the Cloudflare tunnel and
DNS records, and the GitHub secret `AWS_DEPLOY_ROLE_ARN` (the header of `down.sh` lists them).
The External Secrets IAM role belongs to `cluster.yaml` and is created again with the cluster.
`deploy-eks.yml` ends with a notice instead of failing while the cluster is absent. Nothing in the cluster has a persistent volume, so nothing
else needs saving.
