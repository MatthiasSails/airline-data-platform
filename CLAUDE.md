# CLAUDE.md: Airline Data Engineering Platform

Instructions for Claude Code in this repository. Private infrastructure pointers (VM, hosts, keys)
live in `CLAUDE.local.md`, which is gitignored.

## Git workflow

Branching: [ADR 012](docs/adr/012-github-flow-branch-merge.md). Review gate:
[ADR 020](docs/adr/020-solo-maintainer-review-gate.md).

- **Every change goes through a pull request.** The ruleset "protect main" enforces it for
  everyone, admins and agents included: no direct push, no force push, squash merge only, and the
  check `ci-ok` must pass. Branches are `feature/`, `fix/` or `chore/`. `main` is always deployable.
- **CI is the gate.** Branch protection requires the check `ci-ok` from `ci.yml`, which is green
  only when every test and build job passed or was skipped. Never merge before it is green.
- **Read the full diff before merging.** CI builds images and runs the ETL unit tests; it does
  not judge what a change does to production.
- **Merge or close a PR in the session that opened it**, unless it is parked as a draft.
- **Claude asks once before merging** ("checks green, squash-merge?") and never merges on its own
  initiative. A merge reaches production through Portainer's 5-minute poll.
- **Squash merge is enforced.** The squash commit takes the PR title and body verbatim, so keep
  the description current. Remote branches are deleted on merge.
- **After a merge that must reach production, force the deploy**: Portainer's poll can run
  before the image build has finished ([deployment/scripts/README.md](deployment/scripts/README.md)).

## Secrets and private data

- Never commit secrets. `.env` at the project root is gitignored.
- No credentials, IP addresses, account ids, project refs or internal hostnames in tracked files,
  scripts included. Operational endpoints come from environment variables (`PORTAINER_URL`), their
  values from `CLAUDE.local.md`.
- The rule covers every publish action: commits, PR descriptions, comments, issues, project
  items. Before publishing, grep for bare IPv4 addresses, `ghp_`, `supabase.co`, `mongodb.net` and
  the private domain named in `CLAUDE.local.md`.
- Exception: the public hostnames of the two dashboards and the landing page may appear, for
  example in the presentation PDFs. Portainer, tunnels and every other host stay out.

## Coding standards

- Python 3.12+, type hints, `pathlib`, logging instead of `print()`.
- Raw SQL through psycopg2 or asyncpg, no ORM ([ADR 002](docs/adr/002-psycopg2.md)).
- Keep it simple: no microservices, no premature optimisation.
- Kubernetes is in scope: the serving layer runs on Amazon EKS, the ETL on the VM
  ([ADR 021](docs/adr/021-container-platform-and-database.md)).
- Diagrams in Markdown with Mermaid.

## Documentation style

For every Markdown file in this repository:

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
- Diagrams: split a Mermaid graph with many crossing edges into single-purpose diagrams. Lead node
  labels with the technology or role ("Streamlit Dashboard"), the container or folder name second.

The same applies to code comments and docstrings: say why the code is the way it is, in one or
two lines, and link the ADR or issue for the background. No history of how it was found, no
measurement logs, no restating what the code already says.

## Orientation

Live flight data from OpenSky and adsb.lol lands raw in MongoDB Atlas (Bronze), is flattened into
the `map1` table in Supabase Postgres (Silver) and served by a FastAPI service, a Dash map and a
Streamlit map (Gold). Overview: [README.md](README.md). Diagrams: [docs/architecture/](docs/architecture/README.md).

| Path | Content |
|---|---|
| `services/` | One folder per container image with code, Dockerfile, tests and README ([ADR 022](docs/adr/022-repository-layout-by-deployable-unit.md)) |
| `services/etl/` | Bronze and Silver: `bronze.py`, `silver.py`, the `run_*.sh` loops, unit tests |
| `services/api/`, `services/dash-map/`, `services/streamlit-map/` | FastAPI, Dash map, Streamlit map |
| `services/landing/`, `services/ml/` | Landing page, flight-delay prediction service |
| `deployment/` | Compose files for the Portainer stacks on the VM, Portainer tooling |
| `k8s/` | EKS cluster config, manifests, External Secrets, monitoring |
| `infra/` | Terraform roots |
| `docs/` | Requirements, ADRs, architecture, data sources, presentations |
