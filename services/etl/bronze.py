import os
import logging
import requests
from datetime import datetime, timedelta, timezone
from dotenv import load_dotenv
from pymongo import MongoClient, errors as mongo_errors

load_dotenv()

# --- Configuration -------------------------------------------------------------
BASE_URL      = "https://opensky-network.org/api"
BEGIN         = 1778536800
END           = 1778623200
AIRPORT       = "EDDF"
ICAO24        = "3c675a"

# OpenSky drops connections from AWS address ranges. Set OPENSKY_ENABLED=false where it is
# unreachable; silver then uses adsb.lol alone.
OPENSKY_ENABLED = os.getenv("OPENSKY_ENABLED", "true").strip().lower() not in (
    "false", "0", "no",
)

RUN_TIMESTAMP = datetime.now().strftime("%Y%m%d_%H%M%S")

# About 50 square degrees around Frankfurt: 2 OpenSky credits per call instead of 4.
BBOX = {
    "lamin": 47.0,   # south edge
    "lamax": 52.0,   # north edge
    "lomin": 5.0,    # west edge
    "lomax": 15.0,   # east edge
}

# adsb.lol takes a circle, not a box. 150 NM is the circle inside the box: it misses the
# east and west corners but keeps snapshots small enough for the Atlas free tier (#28).
ADSB_BASE_URL = "https://api.adsb.lol/v2"
ADSB_GEO = {
    "lat":  49.5,   # BBOX center latitude
    "lon":  10.0,   # BBOX center longitude
    "dist": 150,    # nautical miles
}
ADSB_URL = f"{ADSB_BASE_URL}/lat/{ADSB_GEO['lat']}/lon/{ADSB_GEO['lon']}/dist/{ADSB_GEO['dist']}"

# adsb.lol allows 500 requests a day per client IP; run_bronze.sh sets the cadence.

# Raw snapshots expire 6 h after fetched_at. The index name is older than the value;
# renaming it would mean a drop and recreate without TTL protection in between.
TTL_INDEX_NAME  = "ttl_fetched_at_12h"
TTL_SECONDS     = 21600  # 6 h, the value on the cluster
TTL_COLLECTIONS = ("states_all", "adsb_raw")

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[logging.StreamHandler()]
)
log = logging.getLogger(__name__)


# --- OpenSky OAuth2 token -------------------------------------------------------
TOKEN_URL            = "https://auth.opensky-network.org/auth/realms/opensky-network/protocol/openid-connect/token"
TOKEN_REFRESH_MARGIN = 30  # refresh this many seconds before expiry

class TokenManager:
    def __init__(self):
        self.token      = None
        self.expires_at = None

    def get_token(self):
        """Return valid token, refreshing if expired or missing."""
        if self.token and self.expires_at and datetime.now() < self.expires_at:
            return self.token
        return self._refresh()

    def _refresh(self):
        """Fetch a new access token from OpenSky auth server."""
        try:
            r = requests.post(TOKEN_URL, data={
                "grant_type":    "client_credentials",
                "client_id":     os.environ["OPENSKY_CLIENT_ID"],
                "client_secret": os.environ["OPENSKY_CLIENT_SECRET"],
            }, timeout=10)
            r.raise_for_status()
            data            = r.json()
            self.token      = data["access_token"]
            expires_in      = data.get("expires_in", 1800)
            self.expires_at = datetime.now() + timedelta(seconds=expires_in - TOKEN_REFRESH_MARGIN)
            log.info("Token refreshed successfully.")
            return self.token
        except requests.exceptions.HTTPError as e:
            log.error(f"Token refresh failed — HTTP error: {e}")
            raise
        except KeyError as e:
            log.error(f"Missing environment variable: {e}. Ensure OPENSKY_CLIENT_ID and OPENSKY_CLIENT_SECRET are set in .env")
            raise

    def headers(self):
        """Return Authorization header with current valid token."""
        return {"Authorization": f"Bearer {self.get_token()}"}


# --- MongoDB -------------------------------------------------------------------
def get_db():
    """Connect to MongoDB and return the airlines database."""
    try:
        client = MongoClient(os.environ["MONGO_URL"], serverSelectionTimeoutMS=5000)
        client.admin.command("ping")
        log.info("MongoDB connection established.")
        return client["airlines"]
    except KeyError:
        log.error("MONGO_URL not set. Ensure it is defined in .env")
        raise
    except mongo_errors.ServerSelectionTimeoutError as e:
        log.error(f"Could not connect to MongoDB: {e}")
        raise


def ensure_ttl_indexes(db):
    """Create the TTL index on each raw collection if it is missing.

    A value changed on the cluster with collMod is kept and only logged. The index only
    expires BSON dates, which is why save_to_db stores fetched_at as a date (#28).
    """
    for name in TTL_COLLECTIONS:
        coll = db[name]
        existing = coll.index_information().get(TTL_INDEX_NAME)
        if existing is None:
            coll.create_index("fetched_at", name=TTL_INDEX_NAME, expireAfterSeconds=TTL_SECONDS)
            log.info(f"{name}: created TTL index {TTL_INDEX_NAME} (expireAfterSeconds={TTL_SECONDS}).")
        elif existing.get("expireAfterSeconds") != TTL_SECONDS:
            log.warning(
                f"{name}: TTL index {TTL_INDEX_NAME} has expireAfterSeconds="
                f"{existing.get('expireAfterSeconds')}, code default is {TTL_SECONDS} — "
                "keeping the cluster value (collMod tuning is authoritative)."
            )


# --- Transforms applied before storing -----------------------------------------
def _in_bbox(lat, lon):
    """True if a position falls inside BBOX. Missing coordinates count as outside."""
    if lat is None or lon is None:
        return False
    return (BBOX["lamin"] <= lat <= BBOX["lamax"]
            and BBOX["lomin"] <= lon <= BBOX["lomax"])


def trim_adsb_to_bbox(data):
    """Drop aircraft outside BBOX, and aircraft without a position, from an adsb.lol response.

    With dist=150 the circle lies inside the box and nothing positioned is dropped. The
    guard keeps storage bounded if dist is ever raised (#28).
    """
    ac = data.get("ac")
    if not isinstance(ac, list):
        log.warning("adsb response has no 'ac' list — storing unfiltered.")
        return data

    kept = [a for a in ac if _in_bbox(a.get("lat"), a.get("lon"))]
    log.info(f"adsb_raw: kept {len(kept)}/{len(ac)} aircraft inside BBOX.")
    data["ac"] = kept
    return data


# --- Writer ----------------------------------------------------------------------
def save_to_db(db, collection_name, data, pipeline_run_id):
    """Insert data with audit fields.

    fetched_at (API call) and load_date (insert) are BSON dates, so the TTL index can
    expire them. source names the collection, pipeline_run_id groups one run. Bulk
    inserts use ordered=False, so a duplicate does not stop the rest.
    """
    if not data:
        log.warning(f"No data to insert into '{collection_name}' — skipping.")
        return

    collection = db[collection_name]
    fetched_at = datetime.now(timezone.utc)
    load_date  = datetime.now(timezone.utc)

    try:
        if isinstance(data, list):
            if len(data) == 0:
                log.warning(f"Empty list for '{collection_name}' — skipping.")
                return

            docs = [{
                **doc,
                "fetched_at":      fetched_at,
                "load_date":       load_date,
                "source":          collection_name,
                "pipeline_run_id": pipeline_run_id,
            } for doc in data]

            result = collection.insert_many(docs, ordered=False)
            log.info(f"Inserted {len(result.inserted_ids)} documents into '{collection_name}'.")

        elif isinstance(data, dict):
            data.update({
                "fetched_at":      fetched_at,
                "load_date":       load_date,
                "source":          collection_name,
                "pipeline_run_id": pipeline_run_id,
            })
            result = collection.insert_one(data)
            log.info(f"Inserted 1 document into '{collection_name}' (id: {result.inserted_id}).")

        else:
            log.warning(f"Unexpected data type for '{collection_name}': {type(data)} — skipping.")

    except mongo_errors.BulkWriteError as e:
        # Duplicates are counted, not fatal.
        write_errors = e.details.get("writeErrors", [])
        log.warning(f"{len(write_errors)} duplicate(s) skipped in '{collection_name}'.")
    except mongo_errors.PyMongoError as e:
        log.error(f"MongoDB insert failed for '{collection_name}': {e}")


# --- Quota logging -------------------------------------------------------------
def log_credits(response, name):
    """Log the quota headers of either source.

      OpenSky   X-Rate-Limit-Remaining, X-Rate-Limit-Retry-After-Seconds (credits)
      adsb.lol  X-RateLimit-Remaining, X-RateLimit-Reset (requests, 500 a day per IP)

    The lookup is case-insensitive but the hyphenation differs, so both are read.
    """
    # OpenSky
    credits_left = response.headers.get("X-Rate-Limit-Remaining")
    retry_after  = response.headers.get("X-Rate-Limit-Retry-After-Seconds")

    # adsb.lol; reset is the number of seconds until the window rolls over
    requests_left = response.headers.get("X-RateLimit-Remaining")
    limit         = response.headers.get("X-RateLimit-Limit")
    reset         = response.headers.get("X-RateLimit-Reset")

    if credits_left:
        log.info(f"[{name}] Credits remaining: {credits_left}")

    if retry_after:
        log.warning(f"[{name}] Rate limited — retry after: {retry_after}s")

    if requests_left is not None:
        # "500, 500;w=86400": the first number is the quota.
        quota = limit.split(",")[0].strip() if limit else "?"
        msg = f"[{name}] Quota: {requests_left} of {quota} requests left"
        if reset:
            msg += f", window resets in {reset}s"
        # 0 left stops ingestion until the window resets.
        (log.warning if requests_left.strip() == "0" else log.info)(msg)


# --- Fetch -------------------------------------------------------------------------
def fetch_and_store(name, url, db, pipeline_run_id, params=None, headers=None, transform=None):
    """Fetch one endpoint, validate the response and store it in MongoDB.

    Args:
        name            : collection name and output filename
        url             : full API endpoint URL
        db              : MongoDB database object
        pipeline_run_id : unique ID for this pipeline run
        params          : optional query parameters dict
        headers         : optional request headers; defaults to OpenSky bearer
                           token (pass {} for sources that need no auth, e.g. adsb.lol)
        transform       : optional callable applied to the validated response before
                           storing (e.g. trim_adsb_to_bbox)
    """
    log.info(f"Fetching '{name}' — params={params}")

    try:
        req_headers = headers if headers is not None else tokens.headers()
        r = requests.get(url, params=params, headers=req_headers, timeout=10)

        log_credits(r, name)

        if r.status_code == 404:
            log.warning(f"404 Not Found for '{name}' — no data for given params.")
            return

        if r.status_code == 429:
            # Each source names the retry hint differently.
            retry = (
                r.headers.get("X-Rate-Limit-Retry-After-Seconds")
                or r.headers.get("X-RateLimit-Reset")
                or r.headers.get("Retry-After")
            )
            when = f"retry in {retry}s" if retry else "no retry hint sent"
            log.warning(f"429 Rate Limited for '{name}' — {when}.")
            return

        r.raise_for_status()

        try:
            data = r.json()
        except ValueError:
            log.error(f"Response for '{name}' is not valid JSON — skipping.")
            return

        if data is None or data == [] or data == {}:
            log.warning(f"Empty response for '{name}' — nothing to store.")
            return

        if transform is not None:
            data = transform(data)

        save_to_db(db, name, data, pipeline_run_id)

    except requests.exceptions.ConnectionError:
        log.error(f"Connection error for '{name}' — check internet or API status.")
    except requests.exceptions.Timeout:
        log.error(f"Request timed out for '{name}' — API may be slow.")
    except requests.exceptions.HTTPError as e:
        log.error(f"HTTP error for '{name}': {e}")


# --- Main ----------------------------------------------------------------------
def main():
    pipeline_run_id = f"run_{RUN_TIMESTAMP}"

    log.info("=" * 60)
    log.info(f"PIPELINE START — {pipeline_run_id}")
    log.info("=" * 60)

    db = get_db()
    ensure_ttl_indexes(db)

    endpoints = [
        # No authentication; trimmed to the box before storing (#28).
        ("adsb_raw", ADSB_URL, None, {}, trim_adsb_to_bbox),
    ]

    if OPENSKY_ENABLED:
        # Filtered to the box by the API. Silver takes the newer snapshot; when both calls
        # succeed that is adsb.lol, which is fetched after this one.
        endpoints.insert(
            0, ("states_all", f"{BASE_URL}/states/all", BBOX, None, None)
        )
    else:
        # The token is requested lazily, so no OpenSky credentials are needed here.
        log.info("OpenSky disabled via OPENSKY_ENABLED — fetching adsb.lol only.")

    for name, url, params, headers, transform in endpoints:
        fetch_and_store(name, url, db, pipeline_run_id, params, headers, transform)

    log.info("=" * 60)
    log.info(f"PIPELINE COMPLETE — {pipeline_run_id}")
    log.info("=" * 60)


if __name__ == "__main__":
    tokens = TokenManager()
    main()