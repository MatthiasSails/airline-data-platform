# infra — Terraform

Three independent Terraform roots, one per piece of infrastructure. Each has its own state and
its own README with the runbook. The EKS cluster itself is not here: eksctl builds it from
[`k8s/hello/cluster.yaml`](../k8s/hello/cluster.yaml), see [`k8s/`](../k8s/README.md).

| Root | Manages | Provider | Status |
|---|---|---|---|
| [`eks-hello-tunnel/`](eks-hello-tunnel/README.md) | Cloudflare Tunnel `airline-eks-hello`, its ingress rules, the two public DNS records for the EKS landing page and airlive | Cloudflare | applied; survives a cluster deletion (the hostnames then show a Cloudflare error page) |
| [`eks-deploy-role/`](eks-deploy-role/README.md) | GitHub OIDC provider, IAM role `github-actions-eks-deploy`, its EKS access entry + `AmazonEKSEditPolicy` on namespace `default` | AWS | applied; the IAM part survives a cluster deletion, the access entry is recreated by `k8s/hello/up.sh` |
| [`q-vm/`](q-vm/README.md) | Lightsail VM for the Q (pre-merge) environment: instance, static IP, firewall | AWS | **destroyed 2026-11-20**; `terraform apply` rebuilds the VM |

The production VM is older than this directory and is not managed by Terraform.

## Conventions

- **State and variable values stay local.** `*.tfstate*`, `*.tfvars`, `.terraform/` and saved
  plans are gitignored in every root: the state holds the account id, resource ARNs and the tunnel
  token, the tfvars hold zone ids, hostnames and IPs. `.terraform.lock.hcl` is committed, it pins
  the provider hashes.
- **No account id in tracked files.** AWS roots read it at run time (`aws_caller_identity`);
  anything that contains it, such as the deploy role's ARN, lives in the state and in a GitHub
  secret.
- **Credentials come from the environment**, never from a file in the root: `AWS_PROFILE` for the
  AWS roots, `CLOUDFLARE_API_TOKEN` for the tunnel. The exact commands are in each README.
- **Run from the repo root** with `terraform -chdir=infra/<root> plan` / `apply`.
