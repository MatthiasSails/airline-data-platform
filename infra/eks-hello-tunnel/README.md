# eks-hello-tunnel — Cloudflare side of the EKS hello-world showcase

Tunnel `airline-eks-hello`, its ingress rule and the public DNS name for the landing page that
runs on the EKS cluster defined in [`k8s/hello/`](../../k8s/hello/). The connector (cloudflared)
runs as pods inside the cluster, so the cluster needs no load balancer and no open port.

## Runbook

| Question | Command (from the repo root) |
|---|---|
| Build / tear down the whole cluster | `k8s/hello/up.sh` / `k8s/hello/down.sh` — the rows below are the single steps they run |
| Plan / apply | `CLOUDFLARE_API_TOKEN=$(security find-generic-password -s cloudflare_airline_tunnel_token -w) terraform -chdir=infra/eks-hello-tunnel plan` (then `apply`) |
| Put the connector token into the cluster | `terraform -chdir=infra/eks-hello-tunnel output -raw tunnel_token \| kubectl create secret generic cloudflared-token --from-file=token=/dev/stdin --dry-run=client -o yaml \| kubectl apply -f -` |
| Deploy connector + page | `kubectl apply -f k8s/hello/landing.yaml -f k8s/hello/cloudflared.yaml` |
| Secrets for airlive (once per account) | SSM SecureString `/airline/gold-api/DATABASE_URL` (Supabase session pooler URL); ESO install + store: see `k8s/external-secrets/` |
| DB secret for airlive (once per cluster build) | `kubectl apply -f k8s/hello/gold-secret.yaml` — check `kubectl get externalsecret gold-api-db` shows `SecretSynced` |
| Deploy airlive (gold-api + gold-dashboard) | normally `deploy-eks.yml` on every merge to `main`; by hand `kubectl apply -f k8s/hello/gold.yaml` |
| Is the tunnel connected? | `kubectl logs -l app=cloudflared --tail=20 \| grep Registered` |
| Public URLs | `terraform -chdir=infra/eks-hello-tunnel output` (`url`, `airlive_url`) |
| Monitoring (Prometheus + Grafana) | see [`k8s/monitoring/README.md`](../../k8s/monitoring/README.md) |
| Tear down | `terraform -chdir=infra/eks-hello-tunnel destroy`, then delete the cluster (see `k8s/hello/cluster.yaml`) |

`terraform.tfvars` (gitignored) holds `account_id`, `zone_id`, `hostname` and `airlive_hostname` — none of them may
appear in tracked files. The state file contains the connector token and is gitignored as well.

## Notes

- **Idempotent:** a second `plan` after `apply` reports *No changes*. `kubectl apply` on the
  manifests reports *unchanged*. `eksctl create cluster` is not idempotent — it fails if the
  cluster exists.
- **Changing a Service away from `type: LoadBalancer` can orphan the AWS load balancer.** When
  the landing Service went from `LoadBalancer` (with the `aws-load-balancer-type: nlb`
  annotation) to `ClusterIP` in one apply, the cloud controller logged *DeletedLoadBalancer*
  but the NLB, its target group and two node security-group rules (NodePort open to
  `0.0.0.0/0`) stayed behind. Likely cause (not verified): the annotation was removed in the
  same change, so the controller cleaned up a Classic LB that never existed. Check afterwards
  with `aws elbv2 describe-load-balancers` and the node security group's rules whose
  description starts with `kubernetes.io/rule/nlb`.
