# OpenSky Network API

Live aircraft state vectors from the OpenSky ADS-B network, <https://opensky-network.org>.
Stored in the collection `states_all`.

## Authentication

OAuth2 client credentials. `services/etl/bronze.py` requests a token and sends it as
`Authorization: Bearer <token>`:

```
POST https://auth.opensky-network.org/auth/realms/opensky-network/protocol/openid-connect/token
grant_type=client_credentials&client_id=…&client_secret=…
```

`OPENSKY_CLIENT_ID` and `OPENSKY_CLIENT_SECRET` come from the stack environment.

## Credits

| Account type | Credits per day |
|---|---|
| Anonymous | 400 |
| Registered | 4,000 |
| Data feeder | 8,000 |

A request costs credits by area: the project's box of about 50 square degrees costs 2, a global
request 4. The response header `X-Rate-Limit-Remaining` shows what is left.

## Endpoint used

```
GET https://opensky-network.org/api/states/all?lamin=47&lamax=52&lomin=5&lomax=15
```

The box spans 47° to 52° north and 5° to 15° east. The response holds a time stamp and a list of
state vectors; each is a positional array. `services/etl/silver.py` uses these fields:

| Field | Meaning |
|---|---|
| `icao24` | transponder address, 6 hex digits |
| `callsign` | call sign, may be empty |
| `time_position` | Unix time of the last position |
| `longitude`, `latitude` | position in degrees |
| `on_ground` | true when on the ground |
| `true_track` | track over ground, degrees clockwise from north |
| `vertical_rate` | m/s, positive when climbing |

## Restrictions

- OpenSky does not answer requests from AWS address ranges, so the production VM cannot reach
  it. `OPENSKY_ENABLED=false` in the stack environment skips the call; Silver then uses adsb.lol
  ([ADR 014](../adr/014-adsb-lol-silver-fallback.md)).
- The `/flights/*` endpoints (departures, arrivals per airport) are not used: they describe
  completed flights, not live positions ([ADR 009](../adr/009-states-api-silver-model.md)).
