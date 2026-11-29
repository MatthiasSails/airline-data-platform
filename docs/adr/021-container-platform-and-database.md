# ADR 021 — Amazon EKS for the serving layer; the VM keeps the ETL, Supabase stays

**Status:** Accepted — 2026-11-30 (options laid out 2026-11-20, cluster built 2026-11-29)
**Deciders:** Matthias

---

## Context

Until November 2026 the platform was a single AWS Lightsail VM (eu-central-1) running Docker
Compose stacks under Portainer GitOps, with Postgres on Supabase and raw data on MongoDB Atlas.
The second DataScientest bootcamp (Cloud Engineering) requires the application to run on a
Kubernetes cluster, which ended the project's earlier "no Kubernetes" rule.

Constraints any target platform has to live with:

| Constraint | Why it matters |
|---|---|
| **Supabase's direct connection is IPv6-only** | Silver and the Streamlit dashboard use it and need `network_mode: host` on the VM, because Docker bridges have no IPv6. An EKS cluster's IP family is fixed at creation and pods are single-stack (Amazon EKS User Guide, "How to use IPv6 with EKS", pp. 1333–1337) |
| **adsb.lol allows 500 requests per UTC day per egress IP** | Bronze must run as exactly one instance; behind a NAT gateway the whole cluster shares one IP |
| **MongoDB Atlas has an IP allowlist** | A new egress address has to be allowlisted |
| **OpenSky blocks AWS address ranges** | Unchanged on any AWS platform |
| **Secrets lived in Portainer's per-stack environment** | A new platform needs its own secrets path |

The CI/CD problems found on 2026-11-19 (Portainer's poll racing the image build, a mutable
`:latest`) are not platform problems: any polling deployer has them, and a deploy triggered by the
finished build fixes them on any platform.

## Decision

1. **Amazon EKS** runs the Gold serving layer: `gold-api`, `gold-dashboard`, the landing page and a
   `cloudflared` connector. Cluster `airline-hello`, Kubernetes 1.37, one managed node group of
   2 × t3.medium in public subnets, no NAT gateway, no load balancer, built by eksctl from
   `k8s/hello/cluster.yaml` and started on demand.
2. **The Lightsail VM keeps the ETL** (bronze, silver), the Streamlit dashboard and the ML service,
   still under Portainer GitOps. It also keeps running the Gold images, so the public service does
   not depend on the cluster being up.
3. **Supabase stays.** On EKS, `gold-api` reaches it through the IPv4 session pooler.
4. **Secrets on EKS** come from SSM Parameter Store through External Secrets Operator, which
   assumes its IAM role through EKS Pod Identity.
5. **Deploys to EKS** are pushed by GitHub Actions after the image build, authenticated by GitHub
   OIDC (no stored AWS key).

## Rationale

### Container platform

| Option | Cost | For | Against |
|---|---|---|---|
| **EKS** (chosen) | control plane 0.10 USD/h + nodes; ≈ 0.21 USD/h as built | Kubernetes as the bootcamp requires; EKS-specific learning (access entries, Pod Identity, VPC CNI, add-ons); CV value | Hourly fee whether used or not, hence on-demand; heavy for one maintainer |
| k3s on the existing VM + Argo CD | ~0 extra | Real Kubernetes and GitOps on hardware already paid for | One more layer on the VM that already runs everything; no managed control plane, no AWS IAM integration to learn |
| ECS on Fargate | no control-plane fee, per vCPU/GB-second | AWS-native, high SAA exam relevance | Not Kubernetes, so it does not satisfy the bootcamp |

**EKS on EC2 nodes rather than Fargate:** EKS-on-Fargate pods need private subnets, which need a
NAT gateway (~32 USD/month plus data). Public subnets with an internet gateway cost nothing extra.

**t3.medium rather than t3.small:** the VPC CNI caps pods per node by its network interfaces (11 on
a t3.small, 17 on a t3.medium). With the Pod Identity agent, External Secrets and the Gold services
a t3.small was at its limit before monitoring was added.

### What stays on the VM

The ETL uses Supabase's IPv6 direct connection and adsb.lol's per-IP quota. Moving it would mean an
IPv6 cluster or a database migration, plus an exact single-instance guarantee for bronze. The
serving layer has none of these constraints, so it moved first and alone.

### Database

Moving Postgres off Supabase would remove the IPv6 constraint. The migration would be cheap: `map1`
is a full-refresh snapshot table, so only the schema (`etl/sql/map1.sql`) and the connection values
change. Options considered (⚠️ prices from memory, not checked against the pricing pages):

| Option | Cost | For | Against |
|---|---|---|---|
| RDS PostgreSQL, `db.t4g.micro`, Single-AZ | ~15–20 USD/month | Same VPC as EKS; SAA core topic | Lightsail reaches it only via peering or a public endpoint |
| Aurora PostgreSQL | clearly higher | Learning value | Silver's TRUNCATE + INSERT every 10 s is constant I/O; serverless would never pause |
| Lightsail managed database | 15 USD/month flat | Private IPv4 from the VM | Separate network from EKS |
| **Supabase (kept)** | free tier | Already works; the session pooler gives IPv4 access | No automated backups on the free plan |

Once the session pooler was confirmed to work from an IPv4 cluster, the database was no longer a
prerequisite for Kubernetes.

## Consequences

- **Two platforms to operate.** Every Gold change deploys to both: EKS through `deploy-eks.yml`,
  the VM through Portainer's poll. The architecture docs describe both.
- **The cluster is not always running.** `k8s/hello/up.sh` rebuilds it in about 17 minutes,
  `k8s/hello/down.sh` deletes it and checks for billable leftovers. SSM, the IAM deploy role and the
  Cloudflare tunnel survive a deletion; `deploy-eks.yml` ends with a notice while the cluster is
  absent.
- **No load balancer, no Ingress controller.** `cloudflared` runs as a Deployment and dials out, as
  on the VM ([ADR 019](019-cloudflare-tunnel-ingress.md)).
- **One environment on EKS.** Dev and prod namespaces do not exist yet; the Q VM that served as
  pre-merge environment was deleted on 2026-11-20.
- **Open, not decided here:** whether the VM is retired, whether the ETL moves to the cluster, and
  whether Supabase is replaced.

## References

- [ADR 019](019-cloudflare-tunnel-ingress.md) — Cloudflare Tunnel as the only ingress
- [ADR 020](020-solo-maintainer-review-gate.md) — CI as the merge gate
- [`docs/architecture/README.md`](../architecture/README.md) — EKS infrastructure and Kubernetes diagrams
- Amazon EKS User Guide (snapshot 2026-10-04)
- Kumar Singh, *System Design on AWS*, ch. 11 "Amazon Elastic Container Service" (PDF pp. 536–544)
