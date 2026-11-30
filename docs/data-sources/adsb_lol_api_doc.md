# adsb.lol API

Live aircraft positions from a community network of ADS-B receivers, <https://adsb.lol>. No
authentication. Data under the Open Database License (ODbL). Stored in the collection `adsb_raw`.

- Base URL: `https://api.adsb.lol/v2`. The interactive docs at <https://api.adsb.lol/docs> show
  `/api/v2/`, which returns 404.
- Source code: <https://github.com/adsblol/api>

## Quota

500 requests per day per client IP, stated on every response:

```
x-ratelimit-limit:     500, 500;w=86400
x-ratelimit-remaining: 497
x-ratelimit-reset:     13023        # seconds until the window rolls over
```

Over quota the API answers HTTP 429 with `x-ratelimit-remaining: 0` and
`x-envoy-ratelimited: true`.

- 86,400 s / 500 = one request every 173 s is the fastest rate that lasts a day. Bronze polls
  every 180 s, 480 requests a day ([services/etl/run_bronze.sh](../../services/etl/run_bronze.sh)).
- The quota counts per IP. Containers on a Docker bridge share the host's IPv4 quota.

## Endpoint used

```
GET /lat/{lat}/lon/{lon}/dist/{dist}
```

All aircraft within `dist` nautical miles of a point. Bronze asks for 150 NM around 49.5° N,
10.0° E, the circle inside the OpenSky box, and drops aircraft outside the box before storing.

Response: `{"now": <Unix time in ms>, "ac": [...], …}`, as read by `services/etl/silver.py`. Fields of an
entry in `ac`:

| Field | Meaning |
|---|---|
| `hex` | ICAO24 transponder address |
| `flight` | call sign |
| `r` | registration |
| `t` | aircraft type (ICAO designator) |
| `alt_baro` | barometric altitude in feet, or `"ground"` |
| `alt_geom` | geometric altitude in feet |
| `gs` | ground speed in knots |
| `track` | track over ground, degrees |
| `baro_rate` | vertical rate in feet per minute |
| `squawk` | transponder code |
| `category` | emitter category (A0 to C3) |
| `lat`, `lon` | position in degrees |
| `seen_pos` | seconds since the last position |
| `seen` | seconds since the last message |
| `rssi` | signal strength in dBFS |

Other endpoints, not used: `/hex/{icao24}`, `/callsign/{callsign}`, `/reg/{registration}`,
`/squawk/{squawk}`; all return the same object list.

## Not provided

No departure or arrival airport, no schedule, no history, no IATA codes. Each snapshot is a list
of current positions only.
