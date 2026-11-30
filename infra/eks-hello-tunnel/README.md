# eks-hello-tunnel: Cloudflare tunnel for the EKS cluster

Tunnel `airline-eks-hello`, its ingress rules and the public DNS records for the landing page and
the airlive map on the EKS cluster defined in [`k8s/hello/`](../../k8s/hello/). The connector (cloudflared)
runs as pods inside the cluster, so the cluster needs no load balancer and no open port.

## Runbook

| Question | Command (from the repo root) |
|---|---|
| Build / tear down the whole cluster | `k8s/hello/up.sh` / `k8s/hello/down.sh`; the rows below are the single steps they run |
| Plan / apply | `CLOUDFLARE_API_TOKEN=$(security find-generic-password -s cloudflare_airline_tunnel_token -w) terraform -chdir=infra/eks-hello-tunnel plan` (then `apply`) |
| Put the connector token into the cluster | `terraform -chdir=infra/eks-hello-tunnel output -raw tunnel_token \| kubectl create secret generic cloudflared-token --from-file=token=/dev/stdin --dry-run=client -o yaml \| kubectl apply -f -` |
| Deploy connector + page | `kubectl apply -f k8s/hello/landing.yaml -f k8s/hello/cloudflared.yaml` |
| Secrets for airlive (once per account) | SSM SecureString `/airline/gold-api/DATABASE_URL` (Supabase session pooler URL); ESO install + store: see `k8s/external-secrets/` |
| DB secret for airlive (once per cluster build) | `kubectl apply -f k8s/hello/gold-secret.yaml`, then `kubectl get externalsecret gold-api-db` shows `SecretSynced` |
| Deploy airlive (gold-api + gold-dashboard) | normally `deploy-eks.yml` on every merge to `main`; by hand `kubectl apply -f k8s/hello/gold.yaml` |
| Is the tunnel connected? | `kubectl logs -l app=cloudflared --tail=20 \| grep Registered` |
| Public URLs | `terraform -chdir=infra/eks-hello-tunnel output` (`url`, `airlive_url`) |
| Monitoring (Prometheus + Grafana) | see [`k8s/monitoring/README.md`](../../k8s/monitoring/README.md) |
| Remove the tunnel too | `k8s/hello/down.sh` first, then `terraform -chdir=infra/eks-hello-tunnel destroy` |

`terraform.tfvars` (gitignored) holds `account_id`, `zone_id`, `hostname` and `airlive_hostname`;
none of them may appear in tracked files. The state file contains the connector token and is gitignored as well.

## Rules

- **Idempotent:** a second `plan` after `apply` reports no changes, and `kubectl apply` on the
  manifests reports `unchanged`. `eksctl create cluster` fails if the cluster exists.
- **Switching a Service from `type: LoadBalancer` to `ClusterIP` can leave the load balancer
  behind**, with its target group and NodePort rules in the node security group. Check
  afterwards with `aws elbv2 describe-load-balancers` and the security-group rules whose
  description starts with `kubernetes.io/rule/nlb`.
