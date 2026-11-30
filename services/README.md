# services

One folder per container image: code, Dockerfile, tests and README together
([ADR 022](../docs/adr/022-repository-layout-by-deployable-unit.md)).
[build-push.yml](../.github/workflows/build-push.yml) builds each folder into its image.

| Folder | Image | Runs |
|---|---|---|
| [etl/](etl/) | `airline-etl` | Bronze (`bronze.py`) and Silver (`silver.py`): two commands of one image; tests in `etl/tests/` |
| [api/](api/) | `airline-gold-api` | Read-only FastAPI over `map1`: `/health`, `/aircraft/current` |
| [dash-map/](dash-map/) | `airline-gold-dashboard` | Dash map that polls the API every 45 s |
| [streamlit-map/](streamlit-map/) | `airline-dashboard` | Streamlit map that reads `map1` directly; VM only |
| [landing/](landing/) | `airline-landing` | Static start page (nginx); `landing-q/` is its Q variant |
| [ml/](ml/README.md) | `airline-ml` | Flight-delay prediction API; VM only |

Where each image runs: [deployment/README.md](../deployment/README.md) (VM) and
[k8s/README.md](../k8s/README.md) (EKS).

## Run the API and the Dash map locally

1. Copy `.env.example` to `.env` and set `DATABASE_URL` to the Supabase **session pooler**
   string (Project Settings → Database → Connection string → Session), in SQLAlchemy async form:

   ```
   DATABASE_URL=postgresql+asyncpg://postgres.<project-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres
   ```

   The direct `db.<project-ref>.supabase.co` host is IPv6-only, and Docker networks have no IPv6
   route (`OSError: [Errno 101] Network is unreachable`). The session pooler works over IPv4 and,
   unlike the transaction pooler, keeps the long-lived connections the API uses.

2. Start both: `docker compose -f docker-compose.local.yml up --build`
3. Open the API docs at <http://localhost:8000/docs>, the health check at
   <http://localhost:8000/health> and the map at <http://localhost:8050>.
4. Stop with `docker compose -f docker-compose.local.yml down`.

Without Docker:

```bash
cd api && pip install -r requirements.txt
export DATABASE_URL=postgresql+asyncpg://...
uvicorn main:app --reload --port 8000          # in a second shell:
cd dash-map && pip install -r requirements.txt && python app.py
```

The map uses `API_BASE_URL`, default `http://127.0.0.1:8000`.

## Map conventions

- `map1` has no altitude or speed; the map shows neither.
- `vertical_rate` missing or within ±1.0 m/s counts as level flight (no arrow).
- `on_ground` missing counts as airborne; `true_track` missing counts as heading 0° (north).
