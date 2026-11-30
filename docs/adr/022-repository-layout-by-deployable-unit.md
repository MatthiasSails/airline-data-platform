# ADR 022: Repository layout by deployable unit

**Status:** Accepted
**Date:** 2026-11-30
**Supersedes:** the folder rules of [ADR 010](010-repo-layout-knowledge-vs-pipeline.md) and
[ADR 011](011-layer-named-folders-connector-abstraction-ml.md). The `docs/` knowledge layer of
ADR 010 stays.

## Context

ADR 010 numbered the pipeline folders by stage, ADR 011 renamed them after the medallion layers.
Neither fits the code that exists today:

- One image, `airline-etl`, runs both Bronze and Silver; PR #13 had already merged
  `01-bronze/` and `02-silver/` into `etl/`.
- The Gold layer is three separate applications with three images: FastAPI, a Dash map, a
  Streamlit map. They lived in `03-gold-dash/` and `03-gold/dashboard/`.
- Several units belong to no layer: the landing page, the ML service, and the ETL Dockerfile,
  which sat in `deployment/` next to compose files and Portainer scripts.
- The ETL tests lived in a top-level `tests/` so that a test change would not rebuild the image.

The result was three naming schemes side by side (layer numbers, technology, task) and a
`deployment/` folder that mixed build inputs with deployment configuration.

## Decision

Code is grouped by deployable unit. Every container image gets one folder under `services/`
holding its code, Dockerfile, tests and README:

```
services/etl/            airline-etl            Bronze and Silver, tests/
services/api/            airline-gold-api       FastAPI
services/dash-map/       airline-gold-dashboard Dash map
services/streamlit-map/  airline-dashboard      Streamlit map
services/landing/        airline-landing        start page (landing-q/: Q variant)
services/ml/             airline-ml             delay prediction
```

Everything else is grouped by what it describes: `deployment/` holds the VM's compose files and
Portainer scripts, `k8s/` the cluster and its manifests, `infra/` the Terraform roots, `docs/`
the documentation. Bronze, Silver and Gold remain the names of the data layers in the
documentation and the data model; they are not folder names.

## Rationale

- **A folder is the unit a reader, a Dockerfile and a CI job share.** Each build context in
  `build-push.yml` is now exactly one folder, and a change to that folder is a change to that
  image.
- **Layers are a data concept, deployables a code concept.** A layer can span several images
  (Gold) and an image several layers (ETL), so naming folders after layers forces exceptions.
- **Tests next to the code** are the common Python convention. The build stays unaffected: the
  `build-push.yml` path filter excludes `services/etl/tests/` and READMEs, and `.dockerignore`
  keeps the tests out of the image.

Rejected:

- **`gold/` for the three serving apps:** keeps the layer vocabulary but leaves the ETL, the
  landing page and the ML service outside the scheme.
- **Renaming `deployment/` to `deploy/vm/`:** the seven Portainer stacks store their compose path
  (`deployment/<file>.yml`); every stack would have to be repointed in production for a cosmetic
  gain.
- **Moving `infra/` roots:** their Terraform state is local and untracked, so `git mv` would
  leave it behind.

## Consequences

- Image names, Portainer stacks and Kubernetes manifests are unchanged; only build contexts, CI
  path filters and documentation paths change.
- `k8s/hello/` keeps its name for now. Restructuring it into Kustomize `base/` and `overlays/` for
  separate dev and prod environments is a separate change.
- ADRs written before this one name the old paths; they describe the state at their date.
