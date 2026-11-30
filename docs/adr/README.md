# Architecture Decision Records (ADRs)

Each ADR records one decision: its context, the choice, the alternatives considered and the
consequences. A later decision gets a new ADR instead of a rewrite.

## Index

| # | Title | Status | Date |
|---|---|---|---|
| [001](001-postgres-first.md) | PostgreSQL First, MongoDB in Phase 2 | Accepted | 2026-05-12 |
| [002](002-psycopg2.md) | psycopg2 as PostgreSQL Driver | Accepted | 2026-05-12 |
| [003](003-dual-stream.md) | Dual-Stream ADS-B Strategy (OpenSky + adsb.lol) | Accepted | 2026-05-13 |
| [004](004-mongo-as-multisource-hub.md) | MongoDB as Multi-Source Landing Zone Hub | Accepted | 2026-05-18 |
| [005](005-opensky-mongo-migration.md) | OpenSky Pipeline Migration: PostgreSQL → MongoDB | Accepted | 2026-05-18 |
| [006](006-mongo-atlas-migration.md) | MongoDB Migration: Self-hosted on VM → MongoDB Atlas | Accepted | 2026-05-27 |
| [007](007-decouple-from-liora-vm.md) | Decouple from Liora VM; Dedicated Cloud Compute + Neon Postgres | Accepted | 2026-05-27 |
| [008](008-airline-attribution-star-schema.md) | Airline Attribution: Star (resolved `airline_icao`) over Snowflake | Accepted | 2026-06-02 |
| [009](009-states-api-silver-model.md) | Silver Model: OpenSky States as central fact; adsb.lol Bronze-only | Accepted | 2026-06-02 |
| [010](010-repo-layout-knowledge-vs-pipeline.md) | Repo Layout: `docs/` knowledge layer + numbered pipeline phases | Folder rules superseded by 022 | 2026-06-02 |
| [011](011-layer-named-folders-connector-abstraction-ml.md) | Layer-named folders, data-connector abstraction, ML placement | Folder rules superseded by 022 | 2026-06-10 |
| [012](012-github-flow-branch-merge.md) | GitHub Flow: feature branches and squash merge | Accepted | 2026-06-23 |
| [014](014-adsb-lol-silver-fallback.md) | adsb.lol Promoted to Silver as an Operational Fallback (OpenSky VM egress block) | Accepted | 2026-06-30 |
| [015](015-etl-scheduling-docker-loop.md) | ETL Scheduling Stays a Docker Loop, Not systemd | Accepted | 2026-07-01 |
| [018](018-mono-repo.md) | Mono-Repo: Application Code, Deployment Config, and Infrastructure in One Repository | Accepted | 2026-07-05 |
| [019](019-cloudflare-tunnel-ingress.md) | Cloudflare Tunnel as the Only Ingress; No Reverse Proxy, No Inbound Web Ports | Accepted | 2026-07-05 |
| [020](020-solo-maintainer-review-gate.md) | Solo maintainer: CI replaces the second reviewer | Accepted | 2026-11-19 |
| [021](021-container-platform-and-database.md) | Amazon EKS for the serving layer; the VM keeps the ETL, Supabase stays | Accepted | 2026-11-30 |
| [022](022-repository-layout-by-deployable-unit.md) | Repository layout by deployable unit | Accepted | 2026-11-30 |

Numbers 013, 016 and 017 are reserved for drafts that are not published yet.

## Format

Each ADR follows this structure:

- **Context:** the situation that required a decision
- **Decision:** what was chosen
- **Rationale:** why, including rejected alternatives
- **Consequences:** what changes because of it

## When to write a new ADR

When a choice is hard to reverse (technology, architecture pattern, vendor), several reasonable
alternatives existed, or a reader would ask why it was done that way. Not for reversible coding
decisions, routine upgrades or details that the code makes obvious.
