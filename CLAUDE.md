# CLAUDE.md — Airline Data Engineering Project

Project-level instructions for Claude Code in this repository. Cross-cutting policy (worktrees,
commit trailers, secrets handling) lives in the **global** `~/.claude/CLAUDE.md`; this file is only
what's specific to airline-data-platform. Private infra pointers (VM, hosts, keys) live in
`CLAUDE.local.md` (gitignored), never here.

---

## Git workflow

See [ADR 012](docs/adr/012-github-flow-branch-merge.md) for branching and merge strategy, and
[ADR 020](docs/adr/020-solo-maintainer-review-gate.md) for why the second reviewer is gone.

- **Feature branch + Pull Request required — never push directly to `main`.** Every change goes
  through a PR. Use `feature/` · `fix/` · `chore/` branches; `main` is always deployable.
- **The gate is CI, not a second person** (ADR 020, 2026-11-19). This repository has one
  maintainer; the peer review ADR 012 asked for had not happened since PR #9 in June. A red check
  still blocks: investigate it, or state explicitly in the PR why it is unrelated (`deploy-q`
  fails whenever the Q environment is off) before merging.
- **Read the full diff before merging.** Self-review is a deliberate step, not a side effect of
  having written the change. CI builds images; it runs no lint and no tests, so it cannot judge
  consequences — PR #42 was five green lines that would have taken the Atlas cluster down in
  about 1.6 hours.
- **A PR does not outlive the session that opened it.** Merge it or close it in the same session
  unless it is deliberately parked as a draft. The previous "ask every time, no exceptions" rule
  produced the opposite: five PRs open for up to four months, two of them dangerous.
- **Claude: one short ask before merging** ("checks green, squash-merge?") — not a review round. A
  merge to `main` reaches production through Portainer's 5-minute poll, so it stays a conscious
  act. Never merge on your own initiative.
- **Merge mechanics are enforced in the repository settings**, so there is nothing to choose:
  squash is the only merge method (merge commits and rebase are disabled), the remote branch is
  deleted automatically, and the squash commit takes the **PR title and PR body** verbatim —
  so a stale PR description becomes a stale commit message on `main`. Auto-merge is available for
  "merge when checks pass".
- **After merging something that must reach production, force the deploy** — Portainer's poll
  races the image build and silently keeps the old image when it wins. See
  `deployment/scripts/README.md`.

---

## What Claude may and may not do

**Secrets:**
- Never commit secrets. `.env` lives at the project root and is gitignored.
- No real credentials, IPs, hostnames, or other private infra in tracked files — pointers go in
  `CLAUDE.local.md`. **This has already leaked three times** (ADR 007 and ADR 014 both had the real
  VM IPv4/IPv6 and Supabase project ref in prose, fixed 2026-07-02; the Q-VM static IP also made it
  into a public GitHub Project draft issue body, fixed same-session 2026-07-13) — the check applies
  to **any publish action, not just commits**: grep ADRs for real IPs/hostnames/project-refs before
  committing, and re-read draft issues/PR descriptions/comments for the same before posting, don't
  rely on remembering the rule.
- **Scripts and tooling are tracked files too** — near-miss 2026-11-19: `deployment/scripts/
  portainerctl.py` was written with the Portainer hostname as a module constant, which would have
  published an internal hostname to a public repository. Operational endpoints belong in an
  environment variable (`PORTAINER_URL`), with the value in `CLAUDE.local.md`. Grep every new or
  changed file before committing, not just prose — for bare IPv4 addresses, `ghp_`, `supabase.co`,
  `mongodb.net`, and the private domain named in `CLAUDE.local.md`. (Spelling that domain out
  here would be the same mistake this bullet is about.)
- **One exception, decided 2026-11-30:** the public hostnames of the two dashboards and the
  landing page may appear in published material (the presentation PDFs in `docs/report/` show
  them); they exist to be visited. Every other hostname under that domain — Portainer, tunnels,
  anything internal — stays out. A grep hit for the domain therefore needs a look, not a reflex.

**Coding standards:**
- Python 3.12+, type hints, `pathlib`, logging instead of `print()`.
- **Raw SQL via psycopg2, not an ORM** ([ADR 002](docs/adr/002-psycopg2.md)) — transparency over abstraction.
- Keep it simple: no microservices, no premature optimization (it's a learning project).
- **Goal of the second Liora bootcamp (Cloud Engineering), since 2026-11-20: a container
  orchestrator.** The serving layer runs on **Amazon EKS**, the ETL stays on the VM
  ([ADR 021](docs/adr/021-container-platform-and-database.md), accepted 2026-11-30). Kubernetes is
  therefore in scope; the earlier "no Kubernetes" rule belonged to the first bootcamp's MVP scope
  and no longer applies. Requirement status: [docs/requirements/cloud-engineering.md](docs/requirements/cloud-engineering.md).
- New diagrams in Markdown + Mermaid.

**Documentation style, for every Markdown file in this repository:**
- Describe what exists today and how to use it: facts, commands, rules. Future work goes into
  draft issues in the [GitHub Project](https://github.com/users/MatthiasSails/projects/1).
- No incident or discovery narratives ("on 2026-11-19 X failed", "earlier versions said"). They
  belong in the PR description; private detail goes into `CLAUDE.local.md`.
- Reasoning and rejected alternatives belong in an ADR. Other documents state the rule and link
  the ADR.
- No emoji, warning signs or status symbols. Write a status as a word: met, partly met, rejected.
- Short sentences. Bold at most once per paragraph or list item; use dashes and italics rarely.
- A runbook opens with a question → command table, followed only by the rules the commands do
  not make obvious.

**Diagrams in `docs/architecture/`:**
- A Mermaid diagram with many crossing edges (mixing e.g. data-store connections *and* network
  exposure in one graph) is a sign to split it into two single-purpose diagrams, not to keep
  untangling the layout.
- Lead diagram node labels with the technology/role name ("Streamlit Dashboard"), container/folder
  name as the secondary line — easier to scan than container names alone.

---

## The project (orientation)

**Airline Data Engineering Platform** — a cloud-style data pipeline that ingests live flight data,
transforms it, and serves it via a dashboard and (planned) REST API. Capstone of the DataScientest
Data Engineer bootcamp; evaluation is on **Data Engineering mastery, not ML** (mentor de-prioritized
ML — see [docs/requirements/](docs/requirements/README.md)).

**Pipeline (medallion):**

```
OpenSky /states/all (+ adsb.lol)  →  MongoDB Atlas (Bronze, raw)  →  ETL
   →  Supabase Postgres (Silver: map1 live-map table)  →  Streamlit dashboard + (planned) FastAPI
```

Full design and the *why* live in [docs/architecture/](docs/architecture/README.md) and the ADRs.

**Repository layout:**

```
airline-data-platform/
├── docs/             # knowledge layer — requirements, ADRs, architecture, data-sources, report
├── etl/              # the pipeline: bronze.py (ingest) + silver.py (transform) + run_*.sh loops
├── 03-gold/          # consumption: api/ (FastAPI, planned) + dashboard/ (Streamlit)
└── deployment/       # Docker Compose stacks (Portainer GitOps)
```

> Bronze + Silver used to be numbered folders (`01-bronze/`, `02-silver/`); they were merged into
> `etl/` (PR #13). The numbered-folder convention of [ADR 010](docs/adr/010-repo-layout-knowledge-vs-pipeline.md) /
> [011](docs/adr/011-layer-named-folders-connector-abstraction-ml.md) is therefore partly superseded —
> those ADRs still hold the original rationale.

**Where to look:**

| Need | File |
|---|---|
| Docs index | [docs/README.md](docs/README.md) |
| Why the design is what it is | [docs/adr/](docs/adr/README.md) |
| Scope, deadlines, mentor context | [docs/requirements/](docs/requirements/README.md) |
| DB access (MongoDB / Postgres) | [docs/mongodb-access.md](docs/mongodb-access.md) |
| VM / SSH / running services | [docs/vm-access.md](docs/vm-access.md) |
| Private infra pointers (local, gitignored) | `CLAUDE.local.md` |
