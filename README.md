# Airline Data Engineering Platform

Which aircraft are over southern Germany right now? This platform answers it live from public
ADS-B feeds: it collects positions every three minutes, keeps them raw, flattens them into
Postgres and serves them as a map. It was built across two DataScientest bootcamps.

**Live:** [airline.matthiaskoehler.com](https://airline.matthiaskoehler.com) (start page) ·
[airlive.matthiaskoehler.com](https://airlive.matthiaskoehler.com) (Dash map) ·
[airline-dashboard.matthiaskoehler.com](https://airline-dashboard.matthiaskoehler.com) (Streamlit map)

- **Medallion pipeline:** MongoDB Atlas keeps the raw responses, Supabase Postgres the flat table,
  FastAPI and two maps serve it.
- **No open inbound port:** all traffic arrives through a Cloudflare Tunnel
  ([ADR 019](docs/adr/019-cloudflare-tunnel-ingress.md)).
- **No stored cloud key:** GitHub Actions deploys to EKS with short-lived credentials via OIDC.
- **Kubernetes on demand:** the serving layer runs on Amazon EKS, built from code in about
  17 minutes and deleted when it is not needed ([ADR 021](docs/adr/021-container-platform-and-database.md)).
- **Decisions on record:** 19 Architecture Decision Records explain why the design is what it is
  ([docs/adr/](docs/adr/README.md)).

![Dash map with 218 aircraft around Frankfurt, 30 Nov 2026](docs/images/dash-map.jpg)

| Bootcamp | What it added |
|---|---|
| Data Engineer (2026, team) | The pipeline: Bronze, Silver, Gold as Docker containers on one AWS Lightsail VM, Portainer GitOps, image builds in GitHub Actions. [Defense slides](docs/report/README.md) |
| Cloud Engineering (2026, individual) | The serving layer on Amazon EKS: Kubernetes manifests, infrastructure as code, deployment via OIDC, External Secrets, Prometheus and Grafana. [Requirements and status](docs/requirements/cloud-engineering.md) |

**Contents:** [Overview](#overview) · [Tech stack](#tech-stack) · [Setup](#setup) ·
[Deploy: environments](#deploy-environments) · [CI/CD](#cicd) · [Monitoring](#monitoring) ·
[Security](#security) · [Disaster recovery](#disaster-recovery) · [Documentation](#documentation) ·
[Team](#team) · [License](#license)

---

## Overview

```mermaid
graph LR
    subgraph SRC["Public flight APIs"]
        ADSB["adsb.lol"]
        OS["OpenSky"]
    end
    subgraph VM["AWS Lightsail VM<br/>Docker + Portainer GitOps"]
        BR["ETL Bronze<br/>services/etl/bronze.py"]
        SI["ETL Silver<br/>services/etl/silver.py"]
        ST["Streamlit dashboard"]
    end
    subgraph DATA["Managed data stores"]
        MDB["MongoDB Atlas<br/>Bronze, raw snapshots"]
        PG["Supabase Postgres<br/>Silver, table map1"]
    end
    subgraph EKS["Amazon EKS<br/>cluster airline-hello"]
        API["FastAPI<br/>gold-api"]
        DASH["Dash map<br/>gold-dashboard"]
        LAND["Landing page"]
        CFD["cloudflared"]
    end
    CF["Cloudflare edge<br/>HTTPS"]
    USER["Browser"]

    ADSB --> BR
    OS --> BR
    BR --> MDB
    MDB --> SI
    SI --> PG
    PG --> ST
    PG --> API
    API --> DASH
    DASH --> CFD
    LAND --> CFD
    CFD -->|outbound tunnel| CF
    ST -->|outbound tunnel| CF
    CF --> USER
```

- **Bronze:** `services/etl/bronze.py` polls adsb.lol (and OpenSky, whose API blocks AWS address ranges)
  every 180 s and stores each response unchanged in MongoDB Atlas. A TTL index expires raw
  snapshots after 6 h.
- **Silver:** `services/etl/silver.py` takes the freshest snapshot about every 20 s and rewrites the flat
  `map1` table in Supabase Postgres (full refresh, no history).
- **Gold:** a read-only FastAPI service and a Dash map that polls it, plus a static landing page.
  These three run on EKS; the VM runs the same images and the older Streamlit dashboard.
- **Ingress:** every public hostname goes through a Cloudflare Tunnel. Nothing in the VM or the
  cluster has an open inbound web port and there is no AWS load balancer
  ([ADR 019](docs/adr/019-cloudflare-tunnel-ingress.md)).

What runs where, and why the ETL is still on the VM: [ADR 021](docs/adr/021-container-platform-and-database.md).
The detailed diagrams (application components, CI/CD pipeline, infrastructure, Kubernetes) are in
[docs/architecture/](docs/architecture/README.md).

---

## Tech stack

| Area | Technology |
|---|---|
| Language | Python 3.12 (ETL, API, dashboards), Bash (cluster scripts) |
| Data stores | MongoDB Atlas (Bronze), Supabase Postgres (Silver); raw SQL via psycopg2 / asyncpg, no ORM ([ADR 002](docs/adr/002-psycopg2.md)) |
| Applications | FastAPI, Dash, Streamlit, nginx (landing page) |
| Containers | Docker, images in GitHub Container Registry (`ghcr.io/matthiassails/airline-*`) |
| Orchestration | Amazon EKS 1.37 with a managed node group (2 × t3.medium); Docker Compose + Portainer on the VM |
| Infrastructure as code | eksctl (`k8s/hello/cluster.yaml`), Terraform (Cloudflare tunnel + DNS, GitHub OIDC deploy role, Lightsail VM) |
| CI/CD | GitHub Actions |
| Secrets | AWS SSM Parameter Store → External Secrets Operator → Kubernetes Secret, EKS Pod Identity |
| Monitoring | Prometheus + Grafana (kube-prometheus-stack via Helm), metrics-server |
| Ingress / TLS | Cloudflare Tunnel (`cloudflared`) |

---

## Setup

### Repository layout

```
airline-data-platform/
├── services/            one folder per container image: code, Dockerfile, tests, README
│   ├── etl/             Bronze + Silver (bronze.py, silver.py, sql/map1.sql, tests/)
│   ├── api/             FastAPI
│   ├── dash-map/        Dash map
│   ├── streamlit-map/   Streamlit map
│   ├── landing/         landing page (landing-q/: its Q variant)
│   └── ml/              flight-delay prediction service (VM only)
├── deployment/          Compose files for the Portainer stacks on the VM, Portainer scripts
├── k8s/                 EKS: cluster config, manifests (hello/), External Secrets, monitoring
├── infra/               Terraform: eks-hello-tunnel/, eks-deploy-role/, q-vm/
├── .github/workflows/   build, test and deploy pipelines
└── docs/                requirements, ADRs, architecture, data sources
```

### Run the tests

```bash
pip install -r services/etl/requirements.txt pytest==9.1.1
pytest services/etl/tests -v
```

### Run the API and the map locally

Needs Docker and a Supabase session-pooler connection string. Steps in
[services/README.md](services/README.md):

```bash
cd services && cp .env.example .env   # then fill in DATABASE_URL
docker compose -f docker-compose.local.yml up --build
```

The API answers on `http://localhost:8000/docs`, the map on `http://localhost:8050`.

### Build the EKS cluster

Needs `eksctl`, `kubectl`, `helm`, `terraform`, `gh`, an AWS profile allowed to create the
cluster, and the local Terraform state of `infra/eks-hello-tunnel/` (it holds the tunnel token).
Two things exist once per account and survive a cluster deletion: the SSM parameter
`/airline/gold-api/DATABASE_URL` and the resources in `infra/eks-hello-tunnel/` and
`infra/eks-deploy-role/` (their READMEs have the runbooks).

```bash
k8s/hello/up.sh      # ~17 min; asks once, to confirm the Terraform plan
k8s/hello/down.sh    # deletes the cluster, then checks that nothing billable is left
```

`up.sh` runs nine idempotent steps: cluster → console access entry → deploy-role access entry
→ External Secrets Operator → secret store → database secret → tunnel token → monitoring → first
deploy through GitHub Actions. The cluster costs about 0.21 USD per hour, so it runs on demand.

---

## Deploy: environments

| Environment | Runs | Deployed by | Configuration |
|---|---|---|---|
| **Production VM** | the full pipeline: bronze, silver, Streamlit, gold-api + Dash, landing, ML | Portainer polls `main` every 5 min and pulls `:latest` ([deployment/README.md](deployment/README.md)) | env vars per Portainer stack |
| **EKS** | gold-api, gold-dashboard, landing, cloudflared, monitoring | `.github/workflows/deploy-eks.yml` after each successful build of `main` | manifests in `k8s/hello/`, secret from SSM |
| **Local** | API + map via Docker Compose, tests via pytest | by hand | `.env` file (gitignored) |

Both cloud environments run the same images and read the same `map1` table; the Q table
`q_map1` and `MAP_TABLE` exist to separate a test pipeline from production
([deployment/README.md](deployment/README.md#q-environment)).

**Not in place: a separate dev and prod on EKS.** The cluster has one environment (namespace
`default`). The pre-merge test environment, a second Lightsail VM called Q that every pull request
deployed into, was deleted on 2026-11-20 to save cost; `infra/q-vm/` rebuilds it with
`terraform apply`. Until then, pull requests are checked by the image build and the unit tests only.

### Deploy a change

1. Branch off `main` (`feature/…`, `fix/…`, `chore/…`) and open a pull request.
2. CI runs the tests and builds every image (`:pr-<N>`, `:sha-<short>`) when the change touches
   them. The merge waits for the check `ci-ok` ([ADR 020](docs/adr/020-solo-maintainer-review-gate.md)).
3. Squash-merge to `main`. CI builds `:latest` + `:sha-<short>`.
4. **EKS:** `deploy-eks.yml` applies the manifests and restarts the Deployments; a rolling update
   keeps two pods ready throughout. If the cluster is deleted, the run ends with a notice.
5. **VM:** Portainer picks up the new commit on its next poll. Its poll can run before the image
   build has finished, so after a merge that must reach production, force a redeploy with
   `deployment/scripts/portainerctl.py redeploy <stack> --apply --watch <container>`
   ([deployment/scripts/README.md](deployment/scripts/README.md)).

---

## CI/CD

| Workflow | Trigger | Does |
|---|---|---|
| [`ci.yml`](.github/workflows/ci.yml) | every pull request; push to `main` touching `services/` | runs pytest, builds seven images and pushes them to GHCR with `:sha-<short>` plus `:pr-<N>` or `:latest`; on a PR also points the Q stacks at the PR images. Jobs whose files are unchanged are skipped. `ci-ok` sums up the result |
| [`deploy-eks.yml`](.github/workflows/deploy-eks.yml) | build of `main` succeeded, a manifest changed, or manual | assumes the AWS deploy role via OIDC, `kubectl apply`, `rollout restart`, `rollout status` |
| [`q-reset.yml`](.github/workflows/q-reset.yml) | main build finished, or a PR closed unmerged | points the Q stacks back at `:latest` |

- **Build once, promote by tag.** An image is built once per commit; environments differ only by
  which tag they pull.
- **The deploy waits for the build.** `deploy-eks.yml` starts from the finished build
  (`workflow_run`), so the pods never pull an image that is not pushed yet.
- **Branching:** GitHub Flow, feature branches into `main`, squash merge
  ([ADR 012](docs/adr/012-github-flow-branch-merge.md)). A ruleset on `main` blocks direct and
  force pushes and requires the check `ci-ok`. There is no long-lived `dev` branch.

The diagram is in [docs/architecture/README.md](docs/architecture/README.md#cicd-pipeline).

---

## Monitoring

- **EKS:** Prometheus and Grafana from the `kube-prometheus-stack` Helm chart, namespace
  `monitoring`. Prometheus scrapes the kubelet (container CPU and memory), node-exporter (the EC2
  nodes) and kube-state-metrics (pods, restarts, requests). One dashboard of our own shows every
  pod by node, availability zone and workload. Open it with
  `kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80`. Runbook and the reasoning
  behind the reduced scrape set: [k8s/monitoring/README.md](k8s/monitoring/README.md).
- **Health checks:** every Deployment has a readiness and a liveness probe. gold-api's readiness
  probe runs `SELECT 1` against the database; its liveness probe only checks the port, so a
  database outage does not restart healthy pods.
- **VM:** container health checks, logs through Portainer
  (`deployment/scripts/portainerctl.py logs <container>`).
- **Not in place:** alerting (no Alertmanager), application metrics from gold-api, persistent
  metric storage (Prometheus keeps 12 h).

---

## Security

| Measure | How |
|---|---|
| Secrets management | The database URL lives in SSM Parameter Store as a SecureString. External Secrets Operator syncs it into a Kubernetes Secret ([k8s/hello/gold-secret.yaml](k8s/hello/gold-secret.yaml)). The tunnel token goes from the Terraform state into a Secret without being printed. VM secrets live in Portainer's per-stack environment |
| No stored cloud keys | The CI deploy job gets short-lived AWS credentials through GitHub OIDC; the role trusts runs on `main` only ([infra/eks-deploy-role/README.md](infra/eks-deploy-role/README.md)). Images are pushed with the built-in `GITHUB_TOKEN` |
| Least-privilege IAM | External Secrets reads only `/airline/*` in SSM, through an EKS Pod Identity role. The deploy role may describe one cluster and edit workloads in namespace `default`: no RBAC, no namespaces, no CRDs |
| HTTPS, no open ports | Cloudflare terminates TLS. `cloudflared` dials out, so the VM and the cluster expose no web port; all Kubernetes Services are `ClusterIP` |
| Repository hygiene | `.env` and Terraform state/tfvars are gitignored; account ids and private hostnames are kept out of tracked files |
| Internal tools | Grafana has no public hostname; reaching it needs `kubectl port-forward`, i.e. an IAM principal with an EKS access entry |

**Not in place:** image scanning (e.g. Trivy) and dependency scanning (e.g. Dependabot).

---

## Disaster recovery

| Failure | Recovery |
|---|---|
| Container crashes or hangs | The liveness probe fails and the kubelet restarts the container; the Deployment replaces a deleted pod |
| Node lost or replaced | Two replicas per Deployment, spread over two availability zones by the scheduler; a PodDisruptionBudget (`minAvailable: 1`) lets a drain take one pod at a time |
| Cluster lost | `k8s/hello/up.sh` rebuilds it from code; SSM parameter, IAM role, tunnel and DNS live outside the cluster |
| Bad release | Revert the PR on `main`; the pipeline builds and deploys the previous code as `:latest`. Faster: `kubectl set image deployment/api api=ghcr.io/matthiassails/airline-gold-api:sha-<short>` (the next deploy resets it), on the VM `portainerctl.py redeploy <stack> --set IMAGE_TAG=sha-<short> --apply`. `kubectl rollout undo` does not help, because the previous pod spec also names `:latest` |
| VM lost | Build a VM, start Portainer, recreate the stacks from `deployment/*.yml` with their environment variables, which are not in git |
| Data lost | Recreate the schema from [services/etl/sql/map1.sql](services/etl/sql/map1.sql) and let the pipeline run |

**Backups:** none, by design. Bronze is a 6-hour buffer of public API responses and `map1` is
rebuilt from it about every 20 seconds, so the live state returns within minutes; no history is
kept. The free tiers of MongoDB Atlas and Supabase take no backups. The EKS cluster has no
persistent volumes. Test results per requirement:
[docs/requirements/cloud-engineering.md](docs/requirements/cloud-engineering.md).

---

## Documentation

| Need | Where |
|---|---|
| Diagrams: components, CI/CD, infrastructure, Kubernetes | [docs/architecture/](docs/architecture/README.md) |
| Why the design is what it is | [docs/adr/](docs/adr/README.md) |
| Scope and requirements of both bootcamps | [docs/requirements/](docs/requirements/README.md) |
| Final presentations of both bootcamps (PDF) | [docs/report/](docs/report/README.md) |
| VM stacks, Q environment, Portainer API | [deployment/README.md](deployment/README.md), [deployment/scripts/README.md](deployment/scripts/README.md) |
| EKS cluster: layout, build/teardown, what CI applies | [k8s/README.md](k8s/README.md) |
| Monitoring runbook | [k8s/monitoring/README.md](k8s/monitoring/README.md) |
| Terraform roots and their status | [infra/README.md](infra/README.md) |
| Tunnel and DNS (Terraform) | [infra/eks-hello-tunnel/README.md](infra/eks-hello-tunnel/README.md) |
| CI deploy role (Terraform) | [infra/eks-deploy-role/README.md](infra/eks-deploy-role/README.md) |

---

## Team

| Bootcamp | People |
|---|---|
| Data Engineer | **Matthias Köhler** (data engineering, infrastructure, deployment), **Pavel** (data engineering, API integration), **Chaithra** (data engineering); mentor Nicolas (DataScientest) |
| Cloud Engineering | **Matthias Köhler**, individual project |

---

## AI collaboration

This project is developed with [Claude](https://www.anthropic.com/claude) (Anthropic) as a coding
assistant, used for architecture discussions, code generation, refactoring and documentation.
All design decisions, reviews and final commits are made by the human authors. See the root
[CLAUDE.md](CLAUDE.md) for project-specific context and conventions.

---

## License

Code and documentation in this repository are released under the [MIT License](LICENSE). Names
and logos of third-party services belong to their owners.
