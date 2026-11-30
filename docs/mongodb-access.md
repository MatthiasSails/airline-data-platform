# MongoDB Atlas access

The Bronze layer runs on MongoDB Atlas (M0 free tier, `eu-central-1`), database `airlines`,
collections `states_all` (OpenSky) and `adsb_raw` (adsb.lol). Access is through the browser
console or a database user. Account, passwords and the SRV URI are in Proton Pass (vault
"Airlines"); ask the project owner.

---

## Access

| What | Role / use | Secret |
|---|---|---|
| Atlas console (`cloud.mongodb.com`) | shared team account, `Project Data Access Admin`, MFA on | Proton Pass |
| DB user `airline-reader-ro` | `read`: notebooks, exploration | Proton Pass |
| DB user `airline-collector-rw` | write: ETL | Proton Pass |

From the console: manage DB users, the IP allowlist, browse collections, view metrics.

---

## Connecting from code

Put the SRV URI from Proton Pass into `.env` at the project root (gitignored):

```bash
MONGO_URI=mongodb+srv://airline-reader-ro:<PASSWORD>@<cluster>.mongodb.net/...      # read-only
MONGO_URI_RW=mongodb+srv://airline-collector-rw:<PASSWORD>@<cluster>.mongodb.net/... # write
```

The ETL (`services/etl/bronze.py`, `services/etl/silver.py`) reads `MONGO_URL`, not `MONGO_URI`.

---

## Retention

Both collections expire documents 6 hours after `fetched_at` (a BSON date) through the TTL
index `ttl_fetched_at_12h` (`expireAfterSeconds=21600`; the name is older than the value).
Without it the 512 MB of the M0 tier fill up and Atlas blocks all writes. `bronze.py`
(`ensure_ttl_indexes`) creates the index at every start and keeps a value changed on the
cluster by `collMod`.

---

## Troubleshooting

`ServerSelectionTimeoutError` or `SSL handshake failed` usually means the client's IP is not in the
Network Access list, or a VPN interrupts TLS.
