# Data Engineer bootcamp: scope and result

The assignment set four steps and a final defense. Each row states what was planned and what the
repository delivers. Milestone dates: [timeline.md](timeline.md).

| Step | Planned | Delivered |
|---|---|---|
| 1. Data discovery (20 May 2026) | Live flight data into a raw landing zone; warehouse schema; ERD and source documentation | OpenSky `/states/all` and adsb.lol into MongoDB Atlas ([ADR 003](../adr/003-dual-stream.md), [ADR 004](../adr/004-mongo-as-multisource-hub.md)); star schema designed ([ADR 008](../adr/008-airline-attribution-star-schema.md)); [data-sources/](../data-sources/README.md) |
| 2. API and consumption (10 Jun 2026) | ETL from MongoDB to Postgres; FastAPI; a dashboard that reads from the API | `services/etl/silver.py` into `map1`; FastAPI with `/health` and `/aircraft/current`; Dash map on the API, plus a Streamlit map ([services/](../../services/README.md)) |
| 3. Automation (16 Jun 2026) | Scheduled collection and ETL | Docker loops with restart policies and health checks, no cron or Airflow ([ADR 015](../adr/015-etl-scheduling-docker-loop.md)) |
| 4. Deployment (2 Jul 2026) | Containers, CI/CD, frontend | One Portainer GitOps stack per service on a Lightsail VM; GitHub Actions build all images into GHCR; Cloudflare Tunnel ingress ([ADR 019](../adr/019-cloudflare-tunnel-ingress.md)) |
| Final defense (22 Jul 2026) | Architecture presentation, live demo | [Slides](../report/README.md) |

Not delivered in this bootcamp: the dimension tables of the star schema, the IATA to ICAO mapping,
API endpoints beyond aircraft positions, and unit tests for the pipeline (added in the Cloud
Engineering bootcamp; the ML service had its own tests).

## Non-goals

| Non-goal | Reason |
|---|---|
| Machine learning as a core feature | The mentor did not grade ML performance ([ADR 004](../adr/004-mongo-as-multisource-hub.md)); a delay model on a Kaggle data set exists anyway in [services/ml/](../../services/ml/README.md) |
| Lufthansa API | No API key was available ([ADR 004](../adr/004-mongo-as-multisource-hub.md)) |
| Kafka streaming, Neo4j route graph | Beyond the scope of the MVP |
