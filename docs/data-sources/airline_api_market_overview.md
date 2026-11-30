# Flight data APIs: what was considered

Evaluated in May and June 2026 for the Data Engineer bootcamp. Decisions:
[ADR 003](../adr/003-dual-stream.md), [ADR 004](../adr/004-mongo-as-multisource-hub.md),
[ADR 009](../adr/009-states-api-silver-model.md), [ADR 014](../adr/014-adsb-lol-silver-fallback.md).

## Live sources

| API | Status | Why |
|---|---|---|
| OpenSky `/states/all` | in use | live state vectors, free with OAuth2; blocked from AWS addresses |
| adsb.lol | in use | live positions, no authentication; 500 requests a day per IP |
| OpenSky `/flights/*` | not used | completed flights, not live positions |
| Lufthansa Public API | not available | no token was provided to the project |
| AviationStack | rejected | 100 requests a month, no HTTPS on the free plan |
| ADS-B Exchange (RapidAPI) | rejected | paid, terms forbid this use |
| Airlabs Schedules | rejected | free tier hides ICAO codes, times and status, 50 results per query, about 10 h ahead |
| AeroDataBox | not evaluated | 100 requests a month |
| FlightAware | rejected | from about 150 USD a month |

## Reference data for the star schema

The star schema of [ADR 008](../adr/008-airline-attribution-star-schema.md) is designed but not
built. These were the chosen sources:

| Source | Content | For |
|---|---|---|
| OurAirports.com | airports with IATA, ICAO and coordinates, public domain | `dim_airports` |
| OpenSky AircraftDB | `icao24` to registration, type, operator; non-commercial use | `dim_aircraft` |
| OpenFlights.org | airline ICAO, IATA, name, country, ODbL; last updated 2017 | `dim_airlines` |
