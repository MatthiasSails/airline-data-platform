# Deployment (VM)

Docker Compose files for the production VM. Each file is one Portainer stack that tracks `main`.
Portainer polls the repository every 5 minutes and pulls the images that CI built; nothing is
built on the VM. Commands for inspecting and redeploying stacks: [scripts/README.md](scripts/README.md).

## Stacks

| Stack | Compose file | Service | Network | Environment (set in Portainer) |
|---|---|---|---|---|
| `airline-etl-bronze` | [bronze.yml](bronze.yml) | Fetches adsb.lol (and OpenSky) into MongoDB every 180 s, [services/etl/bronze.py](../services/etl/bronze.py) | bridge, no port | `OPENSKY_CLIENT_ID`, `OPENSKY_CLIENT_SECRET`, `MONGO_URL` |
| `airline-etl-silver` | [silver.yml](silver.yml) | Rewrites `map1` in Postgres from the latest snapshot about every 20 s, [services/etl/silver.py](../services/etl/silver.py) | host | `MONGO_URL`, `SUPABASE_DB_URL`, `SUPABASE_DB_PASSWORD` |
| `airline-dashboard` | [dashboard.yml](dashboard.yml) | Streamlit map over `map1` | host, `:8501` | `SUPABASE_DB_HOST`, `SUPABASE_DB_PASSWORD` |
| `airline-gold-dash` | [gold-dash.yml](gold-dash.yml) | FastAPI and Dash map, [services/api/](../services/api/) and [services/dash-map/](../services/dash-map/) | bridge, `127.0.0.1:8000` and `:8050` | `DATABASE_URL` |
| `airline-ml` | [ml.yml](ml.yml) | Flight-delay prediction API, [services/ml/](../services/ml/) | bridge, `127.0.0.1:8001` | `ML_API_KEY` |
| `airline-landing` | [landing.yml](landing.yml) | Static landing page, [services/landing/](../services/landing/) | bridge, `:80` | none |
| `chaitra-cloudflared` | [chaitra-cloudflared.yml](chaitra-cloudflared.yml) | Tunnel connector for a team member's domain | host | `TUNNEL_TOKEN` |

## Rules

- **Images come from GHCR.** [build-push.yml](../.github/workflows/build-push.yml) builds them;
  the application stacks set `pull_policy: always` because `:latest` is a moving tag; the
  tunnel connectors run a pinned `cloudflared` version. `bronze.yml`
  and `silver.yml` run the same `airline-etl` image with different commands.
- **Environment variables live in Portainer**, per stack. The GitOps clone has no `.env` file.
- **Services that talk to the Supabase direct connection use host networking.** That endpoint is
  IPv6-only and Docker's bridge network has no IPv6. Publishing ports instead breaks the
  connection. `gold-dash.yml` uses the IPv4 session pooler and stays on the bridge.
- **Do not run `docker compose up` on the VM.** The fixed container names collide with the
  Portainer-managed containers. Deploy through Portainer.
- **One stack per release cycle.** `gold-dash.yml` holds the API and the map together because the
  map waits for a healthy API. Bronze and silver are separate stacks: bronze is limited by the
  adsb.lol quota of 500 requests a day ([run_bronze.sh](../services/etl/run_bronze.sh)), silver is not.
- **A tunnel routes only hostnames of its own Cloudflare account.** A domain in another account
  therefore needs its own tunnel; `chaitra-cloudflared` is the connector for one, pointing at the
  same landing page.

## Q environment

Q was a second VM that every pull request deployed into. It was deleted on 2026-11-20. Its files
are still in the repository: [landing-q.yml](landing-q.yml), [q-cloudflared.yml](q-cloudflared.yml),
[services/landing-q/](../services/landing-q/), [scripts/set-q-image-tag.sh](scripts/set-q-image-tag.sh), the
`deploy-q` job in `build-push.yml` and the workflow `q-reset.yml`. The other compose files serve both environments:
`IMAGE_TAG` selects the image tag and `MAP_TABLE` selects `map1` or `q_map1`; production leaves
both unset. [infra/q-vm/](../infra/q-vm/README.md) rebuilds the VM.
