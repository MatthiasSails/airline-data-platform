# eks-deploy-role — GitHub Actions → EKS without an access key

IAM side of [`.github/workflows/deploy-eks.yml`](../../.github/workflows/deploy-eks.yml): the
GitHub OIDC provider, the role `github-actions-eks-deploy` and its EKS access entry on the
cluster defined in [`k8s/hello/`](../../k8s/hello/).

## Runbook

| Question | Command (from the repo root) |
|---|---|
| Plan / apply | `AWS_PROFILE=eks terraform -chdir=infra/eks-deploy-role plan` (then `apply`) |
| Set the GitHub secret | `AWS_PROFILE=eks terraform -chdir=infra/eks-deploy-role output -raw role_arn \| gh secret set AWS_DEPLOY_ROLE_ARN` |
| Cluster was rebuilt | nothing extra: `k8s/hello/up.sh` re-applies this directory (step 3) |
| What may the role do in the cluster? | `aws eks list-associated-access-policies --cluster-name airline-hello --principal-arn "$(terraform -chdir=infra/eks-deploy-role output -raw role_arn)"` |
| Who may assume it? | `aws iam get-role --role-name github-actions-eks-deploy --query Role.AssumeRolePolicyDocument` |
| Run a deploy by hand | `gh workflow run deploy-eks.yml --ref main` |

## How the pieces fit

| Layer | Resource | Grants |
|---|---|---|
| Who may assume the role | trust policy | OIDC tokens with `aud = sts.amazonaws.com` and `sub = repo:MatthiasSails/airline-data-platform:ref:refs/heads/main` — runs from `main` only, not from PRs, other branches or forks |
| What the role may do in AWS | inline policy | `eks:DescribeCluster` on `airline-hello`, enough for `aws eks update-kubeconfig` |
| What the role may do in Kubernetes | access entry + `AmazonEKSEditPolicy` | workloads in namespace `default` only; no RBAC, no namespaces, no CRDs |

## Notes

- **The account id is in no tracked file.** Terraform reads it from `aws_caller_identity`; the role
  ARN, which contains it, lives in the GitHub secret `AWS_DEPLOY_ROLE_ARN` and in the local state.
- **A cluster deletion removes the access entry, not the role.** The IAM role and the OIDC
  provider are account-level and survive; the next `apply` here plans exactly the access entry
  and its policy association.
- **No `environment:` in the workflow job.** It would change the token's `sub` claim to
  `repo:…:environment:<name>`, which the trust policy refuses.
- **CRDs are out of reach by design.** `AmazonEKSEditPolicy` lists the built-in API groups only, so
  the ExternalSecret lives in `k8s/hello/gold-secret.yaml` and is applied at build time with admin
  rights.
- **Not covered:** the trust policy can only be exercised from a GitHub run on `main`; a local
  profile cannot assume the role, so the first real test is the first workflow run after merge.
