# Cloud Engineering bootcamp: requirements and status

The second DataScientest bootcamp (Cloud Engineering) is an individual project that takes this
platform from a single Docker host to Kubernetes. The programme sets ten requirements for every
project; the application has to run on a Kubernetes cluster. They are summarised here in our own
words, each with where the evidence is in this repository.

Platform: Amazon EKS in our own AWS account, not a local distribution
([ADR 021](../adr/021-container-platform-and-database.md)).

**Status as of 2026-11-30.** "Met" refers to the mandatory part of each requirement.

| # | Requirement (mandatory part) | Status | Evidence | Not done |
|---|---|---|---|---|
| 1 | **Docker:** reproducible Dockerfile, image in a registry | met | Seven Dockerfiles, one per service; images in GHCR (`ghcr.io/matthiassails/airline-*`), built by [`build-push.yml`](../../.github/workflows/build-push.yml) | Multi-stage builds (optional) |
| 2 | **Dev and prod:** at least two environments with separate configuration, differences documented | partly met | Production VM, EKS and local, each with its own configuration source; documented in the [README](../../README.md#deploy-environments) | No dev/prod separation on EKS (one namespace); the pre-merge Q VM was deleted on 2026-11-20 |
| 3 | **Tests:** unit tests | met | 5 pytest unit tests for the adsb.lol bounding-box guard ([`services/etl/tests/`](../../services/etl/tests/)), run by [`tests.yml`](../../.github/workflows/tests.yml) | Integration, API and end-to-end tests (optional) |
| 4 | **Kubernetes:** Deployment, Service, ConfigMap or Secret | met | [`k8s/hello/`](../../k8s/hello/): Deployments, ClusterIP Services, Secrets via External Secrets, PodDisruptionBudgets, probes; Helm for External Secrets and monitoring | Ingress (optional; the Cloudflare Tunnel takes its place, [ADR 019](../adr/019-cloudflare-tunnel-ingress.md)) |
| 5 | **CI/CD:** build, test, build and push image, deploy | met | [`build-push.yml`](../../.github/workflows/build-push.yml), [`tests.yml`](../../.github/workflows/tests.yml), [`deploy-eks.yml`](../../.github/workflows/deploy-eks.yml) (OIDC, no stored key) | A `dev` branch and a manual approval gate for prod (optional); feature branches go straight to `main` ([ADR 012](../adr/012-github-flow-branch-merge.md)) |
| 6 | **Infrastructure as code** | met | eksctl [`k8s/hello/cluster.yaml`](../../k8s/hello/cluster.yaml) (VPC, node group, IAM, add-ons); Terraform [`infra/eks-hello-tunnel/`](../../infra/eks-hello-tunnel/), [`infra/eks-deploy-role/`](../../infra/eks-deploy-role/), [`infra/q-vm/`](../../infra/q-vm/); [`k8s/hello/up.sh`](../../k8s/hello/up.sh) | — |
| 7 | **Monitoring:** Prometheus + Grafana or Datadog | met | kube-prometheus-stack with one dashboard of our own, [`k8s/monitoring/`](../../k8s/monitoring/README.md) | Alerting, application metrics |
| 8 | **Security:** at least three measures | met | Secrets management (SSM + External Secrets); a pipeline without stored secrets (GitHub OIDC); HTTPS (Cloudflare instead of ingress + cert-manager); bonus: least-privilege IAM roles (Pod Identity, deploy role limited to `main` and one namespace). See the [README](../../README.md#security) | Image scanning (Trivy), dependency scanning (Dependabot) |
| 9 | **Disaster recovery:** database backup strategy; recovery from container and node failure; redeploy from IaC; rollback | partly met | Container restart through liveness probes in `k8s/hello/*.yaml`. Two node-group replacements without a failed request (845 of 845 and 723 of 723 probes at 2 s intervals). Full cluster rebuild from code on 2026-11-29 in about 17 minutes, both public hostnames back. Backup strategy and rollback procedure in the [README](../../README.md#disaster-recovery) | Rollback not exercised; no database backups beyond the schema in git |
| 10 | **Documentation:** README with overview, tech stack, setup, deploy dev and prod, CI/CD, monitoring, security, DR; architecture diagram of application, CI/CD, infrastructure and Kubernetes | met | Root [README](../../README.md), [`docs/architecture/`](../architecture/README.md) | — |
