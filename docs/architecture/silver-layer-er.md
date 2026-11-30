# Silver layer: the `map1` table

The Silver layer in Supabase Postgres is one table, `map1`. Bronze keeps the raw responses of both
sources; `map1` takes the freshest of the two ([ADR 014](../adr/014-adsb-lol-silver-fallback.md)).
The star schema designed in [ADR 008](../adr/008-airline-attribution-star-schema.md) is not built.

---

## `map1`

One row per aircraft observation; no joins, no unit conversion. Surrogate key `id` plus
`unique (icao24, time_position)`. `services/etl/silver.py` refreshes the whole table: `DELETE FROM map1`,
then it inserts the freshest snapshot. The unique constraint therefore only guards against
duplicates within one snapshot; the loader does not use `ON CONFLICT`.

**Source of every field is shown inline** (OpenSky States field names; when adsb.lol is the active
source, `services/etl/silver.py`'s `map_adsb_doc()` maps its `ac[]` fields onto these same columns instead).

```mermaid
erDiagram
    map1 {
        bigint      id              PK  "Supabase auto-generated"
        timestamptz created_at          "ETL-written (silver.py, UTC now)"
        varchar     icao24              "OpenSky States · icao24 (ICAO24 transponder hex)"
        integer     time_position       "OpenSky States · time_position (unix seconds, raw)"
        varchar     callsign            "OpenSky States · callsign"
        real        longitude           "OpenSky States · longitude (degrees)"
        real        latitude            "OpenSky States · latitude (degrees)"
        boolean     on_ground           "OpenSky States · on_ground"
        double      true_track          "OpenSky States · true_track (degrees)"
        double      vertical_rate       "OpenSky States · vertical_rate (m/s raw — SI, not converted)"
        timestamptz updated_at          "ETL run timestamp"
    }
```

DDL: [`services/etl/sql/map1.sql`](../../services/etl/sql/map1.sql).

---

## Reading the diagram

Each row of the entity box is: data type, column name, key (`PK` only; `map1` has no foreign
keys), and a comment naming the source field.
