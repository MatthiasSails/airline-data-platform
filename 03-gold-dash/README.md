# Frankfurt Airport Live Traffic Dashboard

Read-only FastAPI service and Dash map for live aircraft positions around Frankfurt. Both read the
`map1` table in Supabase Postgres, which the Silver ETL ([etl/silver.py](../etl/silver.py)) refreshes.

## Repository structure

```
api/                  FastAPI service (read-only, queries map1)
dashboard/            Dash app (polls API every 45s, renders dl.Map)
docker-compose.local.yml    Local development compose file
.env.example          Template for the Supabase connection string
```

Production runs from [`../deployment/gold-dash.yml`](../deployment/gold-dash.yml) on the VM and
from [`../k8s/hello/gold.yaml`](../k8s/hello/gold.yaml) on EKS; see [Deployment](#2-deployment).

## 1. Local setup

1. Copy `.env.example` to `.env` and fill in your real Supabase connection string:

   ```bash
   cp .env.example .env
   ```

   Use the **Supavisor session pooler** connection string from Supabase (Project Settings ->
   Database -> Connection string -> "Session" mode), in SQLAlchemy async form:

   ```
   DATABASE_URL=postgresql+asyncpg://postgres.<project-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres
   ```

   Do not use the direct `db.<project-ref>.supabase.co` host: it is IPv6-only, and Docker
   networks have no IPv6 route (`OSError: [Errno 101] Network is unreachable`). The session
   pooler is reachable over IPv4 and, unlike the transaction pooler, keeps the long-lived
   connections this app uses.

2. Build and run both services:

   ```bash
   docker compose -f docker-compose.local.yml up --build
   ```

3. Verify:
   - FastAPI Swagger UI: http://localhost:8000/docs
   - Health check: http://localhost:8000/health
   - Dashboard: http://localhost:8050

4. Stop with `docker compose -f docker-compose.local.yml down`.

### Running without Docker (optional, for fast iteration)

```bash
# Terminal 1: API
cd api
pip install -r requirements.txt
set DATABASE_URL=postgresql+asyncpg://...   # PowerShell: $env:DATABASE_URL = "..."
uvicorn main:app --reload --port 8000

# Terminal 2: Dashboard
cd dashboard
pip install -r requirements.txt
python app.py
```

The dashboard defaults `API_BASE_URL` to `http://127.0.0.1:8000` when not running in Docker.

## 2. Deployment

- **Images:** [`build-push.yml`](../.github/workflows/build-push.yml) builds `airline-gold-api`
  and `airline-gold-dashboard` on every change to `api/` or `dashboard/`.
- **VM:** Portainer stack `airline-gold-dash`; `DATABASE_URL` (the session pooler string) is set
  in the stack's environment. Both containers publish to `127.0.0.1` only; the Cloudflare Tunnel
  routes the public hostname to `localhost:8050`. Conventions: [deployment/README.md](../deployment/README.md).
- **EKS:** [`deploy-eks.yml`](../.github/workflows/deploy-eks.yml) applies `k8s/hello/gold.yaml`
  after each build of `main`; the database URL comes from SSM through External Secrets.

## 3. Notes

- The API is read-only; it never writes to `map1`.
- No altitude/velocity fields exist in `map1` and are not displayed anywhere.
- `vertical_rate` NULL or within ±1.0 m/s is treated as level flight (no arrow badge).
- `on_ground` NULL defaults to airborne (blue marker); `true_track` NULL defaults to heading 0°
  (north).
