# Architecture

The platform follows a medallion structure: Bronze (raw API responses in MongoDB Atlas), Silver
(the flat `map1` table in Supabase Postgres), Gold (API and dashboards). It runs on two platforms:
the full pipeline on an AWS Lightsail VM under Portainer GitOps, and the Gold serving layer (API,
Dash map, landing page) on Amazon EKS ([ADR 021](../adr/021-container-platform-and-database.md)).

| View | Section |
|---|---|
| Application components | [Bronze](#bronze-raw-landing-zone) · [Silver](#silver-the-map1-table) · [Gold](#gold-api-and-dashboards) |
| CI/CD pipeline | [CI/CD pipeline](#cicd-pipeline) |
| Infrastructure | [VM](#infrastructure-vm) · [AWS for EKS](#infrastructure-aws-for-eks) |
| Kubernetes architecture | [Kubernetes (EKS)](#kubernetes-eks) |

Related: [silver-layer-er.md](silver-layer-er.md) (the `map1` table) and the
[ADRs](../adr/README.md) (why the design is what it is).

---

## Bronze: raw landing zone

`services/etl/bronze.py` stores every API response unchanged in MongoDB Atlas, every 180 s
([ADR 004](../adr/004-mongo-as-multisource-hub.md)). Two feeds: OpenSky `/states/all` (OAuth2,
richer) and adsb.lol (no authentication, same area). A TTL index removes snapshots after 6 hours.

```mermaid
graph LR
    OS["OpenSky States API<br/>/states/all<br/>OAuth2"]
    ADSB["adsb.lol API<br/>public REST, no auth<br/>same geo coverage as OpenSky BBOX"]

    OS -->|state vectors| COL["Collectors<br/>(services/etl/bronze.py)"]
    ADSB -->|raw snapshots| COL

    COL -->|insert| CON["Mongo connector"]
    CON --> MDB["MongoDB Atlas<br/>airlines db<br/>states_all + adsb_raw"]

    style OS fill:#4CAF50,color:#fff
    style ADSB fill:#4CAF50,color:#fff
    style COL fill:#0066CC,color:#fff
    style CON fill:#0066CC,color:#fff
    style MDB fill:#FF6B35,color:#fff
```


---

## Silver: the `map1` table

`services/etl/silver.py` flattens the latest Bronze snapshot into the single table `map1` (raw values, no
dimensions) about every 20 s. It takes whichever snapshot is freshest by `fetched_at`
([ADR 014](../adr/014-adsb-lol-silver-fallback.md)). OpenSky blocks the production VM's AWS
address, so in production that is adsb.lol.

```mermaid
graph LR
    MDB1["MongoDB Atlas<br/>states_all (OpenSky)"]
    MDB2["MongoDB Atlas<br/>adsb_raw (adsb.lol)"]
    MDB1 -->|freshest wins| ETL["Python ETL<br/>(psycopg2 direct)"]
    MDB2 -->|freshest wins| ETL
    ETL -->|write| PG["Supabase Postgres (Silver)<br/>map1, flat live-map table"]

    style MDB1 fill:#FF6B35,color:#fff
    style MDB2 fill:#FF6B35,color:#fff
    style ETL fill:#FFA500,color:#fff
    style PG fill:#0066CC,color:#fff
```

---

## Gold: API and dashboards

Two independent implementations read the same `map1` table, each behind its own hostname:

```mermaid
graph LR
    PG["Supabase Postgres (Silver)<br/>map1"]
    PG -->|psycopg2| ST["Streamlit dashboard<br/>services/streamlit-map<br/>airline-dashboard.matthiaskoehler.com"]
    PG -->|asyncpg, read-only| API["FastAPI<br/>services/api<br/>/health · /aircraft/current"]
    API -->|polls every 45s| DASH["Dash map<br/>services/dash-map"]
    DASH -->|Cloudflare Tunnel| TUN["airlive.matthiaskoehler.com"]

    style PG fill:#0066CC,color:#fff
    style ST fill:#9933CC,color:#fff
    style API fill:#9933CC,color:#fff
    style DASH fill:#9933CC,color:#fff
    style TUN fill:#475569,color:#fff
```

- **`services/streamlit-map`:** Streamlit, reads `map1` with psycopg2; VM only (`deployment/dashboard.yml`).
- **`services/api` and `services/dash-map`:** read-only FastAPI (asyncpg over the session
  pooler) and a Dash map that polls it every 45 s; on the VM (`deployment/gold-dash.yml`) and on
  EKS ([Kubernetes](#kubernetes-eks)).
- Both show positions, aircraft and airline only. The live state feed has no origin, destination
  or schedule, so there are no route or delay views.

<p>
  <img src="../images/dash-map.jpg" width="49%" alt="Dash map">
  <img src="../images/streamlit-map.jpg" width="49%" alt="Streamlit map">
</p>

---

## Deployment on the VM

The data stores are managed services. Every application service runs as a Docker container on
the VM, one Portainer stack per compose file, pulled from `main`
([deployment/README.md](../../deployment/README.md)).

```mermaid
graph TB
    subgraph MANAGED["Managed cloud (data stores)"]
        M1["MongoDB Atlas<br/>Bronze"]
        M2["Supabase Postgres<br/>Silver"]
    end
    subgraph GITOPS["Portainer GitOps (deployment/*.yml, auto-pulls main)"]
        D1["adsb_dashboard (Streamlit)"]
        D2["landing_page"]
        D3["etl_bronze"]
        D6["etl_silver"]
        D4["gold_api (FastAPI)"]
        D5["gold_dashboard (Dash)"]
    end

    D3 -.-> M1
    D6 -.-> M1
    D6 -.-> M2

    style MANAGED fill:#FF6B35,color:#fff
    style GITOPS fill:#0066CC,color:#fff
```

- `gold_api` and `gold_dashboard` share one stack (`gold-dash.yml`); every other service has its
  own. The ML service (`ml_api`) is not shown.
- CI builds every image once and pushes it to GHCR; the VM only pulls. `etl_bronze` and
  `etl_silver` run the same image with different commands.

---

## Infrastructure: VM

Which container talks to which data store, and how the services are exposed.

### Data connectivity

```mermaid
graph LR
    BRONZE["etl_bronze<br/>bronze.py"]
    SILVER["etl_silver<br/>silver.py"]
    DASH1["Streamlit Dashboard<br/>adsb_dashboard"]
    API["FastAPI<br/>gold_api"]
    MONGO["MongoDB Atlas<br/>Bronze"]
    SUPA["Supabase Postgres<br/>Silver, map1"]

    BRONZE -->|write| MONGO
    MONGO -->|read| SILVER
    SILVER -->|write| SUPA
    DASH1 -->|read| SUPA
    API -->|read| SUPA

    style MONGO fill:#FF6B35,color:#fff
    style SUPA fill:#FF6B35,color:#fff
    style BRONZE fill:#0066CC,color:#fff
    style SILVER fill:#0066CC,color:#fff
    style DASH1 fill:#0066CC,color:#fff
    style API fill:#0066CC,color:#fff
```

- **MongoDB Atlas:** written by `etl_bronze`, read by `etl_silver`.
- **Supabase Postgres:** `etl_silver` and `adsb_dashboard` use the IPv6-only direct connection
  and therefore host networking; `gold_api` uses the IPv4 session pooler
  ([services/README.md](../../services/README.md)).

### Network exposure

```mermaid
graph LR
    subgraph PUBLISHED["Published ports"]
        DASH1["Streamlit Dashboard<br/>adsb_dashboard"]
        LAND["landing_page"]
    end
    subgraph LOCALONLY["127.0.0.1-only"]
        DASH2["Dash Dashboard<br/>gold_dashboard"]
    end
    CF["cloudflared<br/>network_mode: host"]
    EDGE["Cloudflare edge<br/>*.matthiaskoehler.com"]

    DASH2 --> CF
    DASH1 --> CF
    LAND --> CF
    CF -->|outbound-only tunnel,<br/>no inbound ports open| EDGE

    style PUBLISHED fill:#0066CC,color:#fff
    style LOCALONLY fill:#9933CC,color:#fff
    style CF fill:#475569,color:#fff
    style EDGE fill:#475569,color:#fff
```

- `cloudflared` connects outbound to Cloudflare and runs with host networking, so it reaches
  `gold_dashboard` on `127.0.0.1:8050`. No web port is open inbound and there is no reverse proxy.
- Cloudflare maps each hostname (`airline-dashboard.`, `airlive.`, `airline.`) to its local
  service ([ADR 019](../adr/019-cloudflare-tunnel-ingress.md)).

---

## Infrastructure: AWS for EKS

Cluster `airline-hello` in `eu-central-1`, built by eksctl from
[`k8s/hello/cluster.yaml`](../../k8s/hello/cluster.yaml); the Cloudflare side and the CI deploy
role are Terraform ([`infra/eks-hello-tunnel/`](../../infra/eks-hello-tunnel/README.md),
[`infra/eks-deploy-role/`](../../infra/eks-deploy-role/README.md)). The cluster is built and
deleted on demand with `k8s/hello/up.sh` / `down.sh`; the resources outside the VPC box below
survive a deletion.

```mermaid
graph TB
    subgraph AWS["AWS account, eu-central-1"]
        CP["EKS control plane<br/>Kubernetes 1.37, AWS-managed<br/>public API endpoint, IAM-gated"]
        subgraph VPC["VPC 192.168.0.0/16"]
            IGW["Internet gateway<br/>no NAT gateway"]
            subgraph AZA["AZ A, public subnet"]
                N1["EC2 t3.medium<br/>node 1"]
            end
            subgraph AZB["AZ B, public subnet"]
                N2["EC2 t3.medium<br/>node 2"]
            end
        end
        SSM["SSM Parameter Store<br/>/airline/gold-api/DATABASE_URL"]
        IAMESO["IAM role airline-hello-external-secrets<br/>(Pod Identity)"]
        IAMCI["IAM role github-actions-eks-deploy<br/>+ GitHub OIDC provider"]
    end
    GH["GitHub Actions"]
    CF["Cloudflare<br/>tunnel airline-eks-hello + DNS"]
    SUPA["Supabase Postgres<br/>session pooler, IPv4"]
    GHCR["GHCR<br/>public images"]

    N1 --- CP
    N2 --- CP
    N1 --> IGW
    N2 --> IGW
    IGW -->|outbound| CF
    IGW -->|outbound| SUPA
    IGW -->|image pull| GHCR
    IAMESO -.->|read| SSM
    GH -->|OIDC token| IAMCI
    IAMCI -.->|access entry| CP

    style CP fill:#FF9900,color:#000
    style N1 fill:#0066CC,color:#fff
    style N2 fill:#0066CC,color:#fff
    style SSM fill:#FF6B35,color:#fff
    style IAMESO fill:#475569,color:#fff
    style IAMCI fill:#475569,color:#fff
    style CF fill:#475569,color:#fff
```

- **Managed node group, 2 × t3.medium in two AZs.** The node size is set by the VPC CNI's pod
  limit (17 pods on a t3.medium, 11 on a t3.small), not by CPU or memory. The images are amd64
  only, hence x86 instances.
- **Public subnets, no NAT gateway, no load balancer.** Nodes reach the internet through the
  internet gateway; nothing listens for inbound traffic because `cloudflared` dials out.
- **IPv4 cluster.** Supabase's direct connection is IPv6-only, so gold-api uses the IPv4 session
  pooler. The ETL, which uses the direct connection, stays on the VM.
- **IAM access:** the CI role and the console admin reach the API server through EKS access
  entries, each bound to an AWS-managed access policy (edit in `default`, cluster admin).
- **Cost:** about 0.21 USD per hour while running (control plane 0.10, two nodes 0.096, public
  IPv4 and EBS the rest).

---

## Kubernetes (EKS)

What runs inside the cluster. All application objects are in namespace `default`, defined in
[`k8s/hello/`](../../k8s/hello/); the two Helm releases have their own namespaces.

```mermaid
graph TB
    EDGE["Cloudflare edge<br/>HTTPS, two public hostnames"]

    subgraph NSDEF["namespace default"]
        CFD["Deployment cloudflared<br/>2 replicas, PDB"]
        subgraph WEB["landing"]
            LANDD["Deployment landing<br/>2 replicas, PDB"]
            LANDS["Service landing<br/>ClusterIP :80"]
        end
        subgraph GOLD["airlive"]
            DASHD["Deployment gold-dashboard<br/>2 replicas, PDB"]
            DASHS["Service gold-dashboard<br/>ClusterIP :8050"]
            APID["Deployment api<br/>2 replicas, PDB"]
            APIS["Service api<br/>ClusterIP :8000"]
        end
        SEC1["Secret gold-api-db"]
        SEC2["Secret cloudflared-token"]
        ES["ExternalSecret gold-api-db"]
    end

    subgraph NSESO["namespace external-secrets (Helm)"]
        ESO["External Secrets Operator"]
        CSS["ClusterSecretStore<br/>aws-parameter-store"]
    end

    SSM["SSM Parameter Store"]
    SUPA["Supabase Postgres"]

    EDGE <-->|outbound tunnel| CFD
    CFD --> LANDS --> LANDD
    CFD --> DASHS --> DASHD
    DASHD -->|every 45 s| APIS --> APID
    APID -->|read map1| SUPA
    SEC1 -.->|env DATABASE_URL| APID
    SEC2 -.->|env TUNNEL_TOKEN| CFD
    ES --> ESO
    ESO --> CSS
    CSS -->|Pod Identity| SSM
    ESO -->|writes| SEC1

    style EDGE fill:#475569,color:#fff
    style SSM fill:#FF6B35,color:#fff
    style SUPA fill:#FF6B35,color:#fff
    style NSDEF fill:#E8F0FE,color:#000
    style NSESO fill:#F3E8FD,color:#000
```

The diagram shows the request path and the secret flow. Two more namespaces run beside it with no
connection to that path:

| Namespace | Runs | Installed by |
|---|---|---|
| `default` | the application (diagram above) | `deploy-eks.yml`; `gold-secret.yaml` and the tunnel token by `up.sh` |
| `external-secrets` | External Secrets Operator (controller, webhook, cert controller) | Helm, `up.sh` step 4 |
| `monitoring` | Prometheus, Grafana, kube-state-metrics, node-exporter (DaemonSet), Prometheus operator | Helm, `up.sh` step 8 |
| `kube-system` | system components: VPC CNI, kube-proxy, CoreDNS, metrics-server, Pod Identity agent | eksctl |

| Object | Purpose |
|---|---|
| Deployments `landing`, `api`, `gold-dashboard`, `cloudflared` | 2 replicas each, readiness and liveness probes, CPU/memory requests and memory limits |
| Services (`ClusterIP` only) | stable cluster-internal names; `gold-dashboard` calls `http://api:8000`, resolved by CoreDNS |
| PodDisruptionBudgets (`minAvailable: 1`) | a node drain or node-group replacement takes one pod per Deployment at a time |
| Secret `gold-api-db` | created and refreshed hourly by the ExternalSecret from SSM; never in git |
| Secret `cloudflared-token` | created by `up.sh` from the Terraform output |
| External Secrets Operator | Helm chart 2.15.0; its ServiceAccount assumes an IAM role through Pod Identity, so no AWS key is stored in the cluster |
| kube-prometheus-stack | Helm chart 94.2.2, three scrape jobs, 12 h retention in an `emptyDir`, no Alertmanager ([`k8s/monitoring/README.md`](../../k8s/monitoring/README.md)) |

- **Request path:** browser → Cloudflare → `cloudflared` pod → `gold-dashboard` Service → pod. The
  Dash server polls the API Service server-side; the API itself has no public hostname.
- **The CI role only touches built-in kinds in `default`.** The ExternalSecret is a custom
  resource and is applied by `up.sh` with admin rights ([`k8s/hello/gold-secret.yaml`](../../k8s/hello/gold-secret.yaml)).
- **Not used:** an Ingress controller (the tunnel replaces it), ConfigMaps for application
  configuration (the few settings are plain env vars in the manifests), persistent volumes.

---

## CI/CD pipeline

One build per commit, two ways into production: GitHub Actions pushes to EKS, the VM pulls on
Portainer's 5-minute poll.

```mermaid
graph TB
    DEV["Feature branch"] -->|pull request| PR["PR checks"]
    subgraph PRCHK["On the pull request"]
        B1["ci.yml: 7 images<br/>:pr-N, :sha-x"]
        T1["ci.yml: pytest"]
    end
    PR --> B1
    PR --> T1
    B1 --> GHCR
    T1 --> MERGE
    B1 --> MERGE["Squash merge<br/>to main"]

    MERGE --> B2["ci.yml<br/>images :latest, :sha-x"]
    B2 --> GHCR["GHCR"]
    B2 -->|workflow_run: success| DEP["deploy-eks.yml"]

    subgraph EKSDEP["Push to EKS"]
        DEP -->|OIDC token| STS["AWS STS<br/>role github-actions-eks-deploy"]
        STS --> KUBE["kubectl apply<br/>rollout restart<br/>rollout status"]
    end
    KUBE --> EKS["EKS cluster<br/>namespace default"]
    GHCR -->|pull :latest| EKS

    subgraph VMDEP["Pull to the VM"]
        POLL["Portainer GitOps<br/>polls main every 5 min"]
    end
    MERGE -.-> POLL
    POLL --> VM["Lightsail VM<br/>Docker stacks"]
    GHCR -->|pull :latest| VM

    style GHCR fill:#475569,color:#fff
    style EKS fill:#FF9900,color:#000
    style VM fill:#0066CC,color:#fff
```

- **Gate:** the merge waits for `ci-ok`, which is green when every test and build job passed or
  was skipped; there is no second reviewer ([ADR 020](../adr/020-solo-maintainer-review-gate.md)). The pipeline has no lint step and the
  unit tests cover the ETL only.
- **No build race on EKS:** `deploy-eks.yml` starts from the finished main build, so the
  restarted pods pull the image that was just pushed. A manifest-only change triggers it directly
  (`push` on `k8s/hello/*.yaml`).
- **Build race on the VM:** Portainer reacts to the commit, not to the build, and can pull the
  previous `:latest`. The force-redeploy step is in
  [`deployment/scripts/README.md`](../../deployment/scripts/README.md).
- **Trust boundary:** the deploy role trusts OIDC tokens from runs on `main` only, so a pull
  request cannot deploy. The rollout keeps two pods ready (`maxSurge 1`, `maxUnavailable 0`).
- **Q environment:** on a pull request, `ci.yml` also points the Q stacks at the PR's
  images and `q-reset.yml` resets them after the merge. The Q VM is deleted, so both skip with a
  notice ([`deployment/README.md`](../../deployment/README.md#q-environment)).

