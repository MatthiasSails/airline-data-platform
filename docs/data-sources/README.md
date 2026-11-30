# Data sources

Both live sources are polled by [services/etl/bronze.py](../../services/etl/bronze.py) every 180 s and stored
unchanged in MongoDB Atlas, database `airlines` ([ADR 004](../adr/004-mongo-as-multisource-hub.md)).

| Page | Content |
|---|---|
| [opensky_api_doc.md](opensky_api_doc.md) | OpenSky `/states/all`: authentication, credits, fields |
| [adsb_lol_api_doc.md](adsb_lol_api_doc.md) | adsb.lol: quota, the area endpoint, fields |
| [airline_api_market_overview.md](airline_api_market_overview.md) | Every API and data set that was considered, and why it is used or not |
