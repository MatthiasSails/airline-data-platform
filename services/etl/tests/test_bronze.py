"""Unit tests for the adsb.lol bounding-box guard in services/etl/bronze.py.

Why this function: with the adsb.lol search circle set too wide (245 NM, the circle around
the BBOX), about 30 % of every snapshot lay outside the area the pipeline wants. adsb_raw
grew until the MongoDB Atlas free tier (512 MB) blocked all writes and the pipeline stopped
(issue #28). trim_adsb_to_bbox() keeps storage bounded to the BBOX whatever the circle is
set to; these tests make sure that guard does not break unnoticed.

Run: pytest services/etl/tests
"""
import sys
from pathlib import Path

# bronze.py is run as a script, not installed as a package: put its folder on the import path.
# Importing it is side-effect free apart from load_dotenv(); env vars and the database are
# only read inside the functions.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import bronze  # noqa: E402

BBOX = bronze.BBOX
CENTER = {
    "lat": (BBOX["lamin"] + BBOX["lamax"]) / 2,
    "lon": (BBOX["lomin"] + BBOX["lomax"]) / 2,
}


def snapshot(*aircraft):
    """An adsb.lol response as bronze receives it: aircraft in the 'ac' list."""
    return {"now": 1_780_000_000_000, "ac": list(aircraft)}


def test_aircraft_inside_the_bbox_is_kept():
    data = snapshot({"hex": "3c6758", **CENTER})

    result = bronze.trim_adsb_to_bbox(data)

    assert [a["hex"] for a in result["ac"]] == ["3c6758"]


def test_aircraft_outside_the_bbox_is_dropped():
    inside = {"hex": "inside", **CENTER}
    north = {"hex": "north", "lat": BBOX["lamax"] + 1, "lon": CENTER["lon"]}
    west = {"hex": "west", "lat": CENTER["lat"], "lon": BBOX["lomin"] - 1}

    result = bronze.trim_adsb_to_bbox(snapshot(inside, north, west))

    assert [a["hex"] for a in result["ac"]] == ["inside"]


def test_aircraft_without_position_is_dropped():
    no_lat = {"hex": "no-lat", "lon": CENTER["lon"]}
    no_lon = {"hex": "no-lon", "lat": CENTER["lat"]}
    nulls = {"hex": "nulls", "lat": None, "lon": None}

    result = bronze.trim_adsb_to_bbox(snapshot(no_lat, no_lon, nulls))

    assert result["ac"] == []


def test_bbox_edges_are_inclusive():
    corners = [
        {"hex": "sw", "lat": BBOX["lamin"], "lon": BBOX["lomin"]},
        {"hex": "ne", "lat": BBOX["lamax"], "lon": BBOX["lomax"]},
    ]

    result = bronze.trim_adsb_to_bbox(snapshot(*corners))

    assert [a["hex"] for a in result["ac"]] == ["sw", "ne"]


def test_response_without_aircraft_list_is_stored_unchanged():
    # An unexpected response shape must not crash the fetch loop; bronze stores it as is.
    data = {"now": 1_780_000_000_000, "msg": "No error"}

    result = bronze.trim_adsb_to_bbox(data)

    assert result == {"now": 1_780_000_000_000, "msg": "No error"}
