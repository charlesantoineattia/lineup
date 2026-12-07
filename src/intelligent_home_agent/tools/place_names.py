"""A position in words: the street, the neighbourhood and the town (docs/location.md).

Reverse geocoding with a Nominatim server (NOMINATIM_URL: OpenStreetMap's public one by
default, or one of your own), within the public server's usage policy
(https://operations.osmfoundation.org/policies/nominatim/): an identifying User-Agent
(NOMINATIM_USER_AGENT), one request per second at most, and every answer cached so the same
spot is asked once. Only the location tools and the position history call it, for a
position outside the user's known zones, and only with LOCATION_PLACE_NAMES on: each such
lookup sends that position to the server.

How much it says follows the fix's accuracy: a street and its number for a GPS fix, the
neighbourhood for one from the cell towers (iOS's significant changes), the town alone past
a couple of kilometres. The nearest named place (a station, a museum, a café) comes with
it when the map has one at that spot.
"""

from __future__ import annotations

import asyncio
import logging
import time
from collections import OrderedDict
from collections.abc import Callable
from typing import Any

import httpx

from intelligent_home_agent.hub_location_history import distance_m
from intelligent_home_agent.tools.web_pages import INSTRUCTIONS

log = logging.getLogger(__name__)

NOMINATIM_SEARCH = "https://nominatim.openstreetmap.org/search"
# Nominatim's usage policy asks for an identifying User-Agent.
USER_AGENT = "intelligent-home-agent/0.1 (self-hosted assistant)"
MIN_INTERVAL_S = 1.0
CACHE_SIZE = 256
CACHE_TTL_S = 7 * 24 * 3600
# Accuracy (metres) up to which each detail is worth saying.
STREET_NUMBER_M = 150
STREET_M = 500
NEIGHBOURHOOD_M = 2500
# Nominatim's zoom for each precision: building, street, suburb, city.
ZOOMS = {"street_number": 18, "street": 17, "neighbourhood": 14, "town": 10}
# What OpenStreetMap names at a spot that is no landmark worth saying.
PLAIN_CATEGORIES = frozenset(
    {"highway", "building", "place", "boundary", "landuse", "office", "railway:platform"}
)
LANDMARK_MAX_M = 300
# A name longer than this is cut: a street or a town is never that long.
NAME_LIMIT = 80


def precision_for(accuracy_m: float | None) -> str:
    if accuracy_m is None or accuracy_m <= STREET_NUMBER_M:
        return "street_number"
    if accuracy_m <= STREET_M:
        return "street"
    if accuracy_m <= NEIGHBOURHOOD_M:
        return "neighbourhood"
    return "town"


def safe_name(value: Any) -> str | None:
    """A map name as the model may read it: anyone can edit OpenStreetMap, so a name is cut
    to NAME_LIMIT characters on one line, and one that speaks to an assistant is dropped."""
    if value is None:
        return None
    text = " ".join(str(value).split())
    if not text or INSTRUCTIONS.search(text):
        return None
    return text[:NAME_LIMIT].rstrip() if len(text) > NAME_LIMIT else text


def _first(address: dict[str, Any], *keys: str) -> str | None:
    return next((name for k in keys if (name := safe_name(address.get(k)))), None)


def words_of(
    row: dict[str, Any], here: tuple[float, float], precision: str
) -> dict[str, Any] | None:
    """What Nominatim answered, cut to what the fix's accuracy can tell."""
    address = row.get("address")
    if not isinstance(address, dict):
        return None
    words: dict[str, Any] = {"precision": precision}
    road = _first(address, "road", "pedestrian", "footway", "square", "place")
    if precision in ("street_number", "street") and road:
        number = safe_name(address.get("house_number")) if precision == "street_number" else None
        words["street"] = safe_name(f"{number} {road}") if number else road
    if precision != "town":
        words["neighbourhood"] = _first(address, "neighbourhood", "quarter", "suburb")
        words["district"] = _first(address, "city_district", "suburb", "borough")
        if words["district"] == words["neighbourhood"]:
            words["district"] = None
    words["town"] = _first(address, "city", "town", "village", "municipality", "county")
    words["postcode"] = _first(address, "postcode") if precision != "town" else None
    words["country"] = _first(address, "country")
    name = safe_name(row.get("name"))
    category = str(row.get("category") or row.get("class") or "")
    if name and category not in PLAIN_CATEGORIES and precision in ("street_number", "street"):
        try:
            spot = (float(row["lat"]), float(row["lon"]))
        except (KeyError, TypeError, ValueError):
            spot = None
        gap = distance_m(here, spot) if spot else None
        if gap is None or gap <= LANDMARK_MAX_M:
            words["landmark"] = {
                "name": name,
                "kind": safe_name(row.get("type") or category) or "place",
                "distance_m": round(gap) if gap is not None else None,
            }
    return {k: v for k, v in words.items() if v}


class PlaceNamer:
    def __init__(
        self,
        http: httpx.AsyncClient,
        *,
        nominatim_url: str = NOMINATIM_SEARCH,
        language: str = "en",
        user_agent: str = "",
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._http = http
        self._reverse = nominatim_url.rsplit("/", 1)[0] + "/reverse"
        self._language = language
        self._user_agent = user_agent.strip() or USER_AGENT
        self._clock = clock
        self._cache: OrderedDict[tuple[float, float, int], tuple[float, dict[str, Any]]] = (
            OrderedDict()
        )
        self._lock = asyncio.Lock()
        self._last_call: float | None = None

    async def name(
        self, latitude: float, longitude: float, accuracy_m: float | None
    ) -> dict[str, Any] | None:
        """The place in words, or None when OpenStreetMap can't say (unreachable, the sea)."""
        precision = precision_for(accuracy_m)
        zoom = ZOOMS[precision]
        # About 10 m: a phone standing still asks once.
        key = (round(latitude, 4), round(longitude, 4), zoom)
        row = self._cached(key)
        if row is None:
            row = await self._ask(latitude, longitude, zoom)
            if row is None:
                return None
            self._keep(key, row)
        return words_of(row, (latitude, longitude), precision)

    def _cached(self, key: tuple[float, float, int]) -> dict[str, Any] | None:
        hit = self._cache.get(key)
        if hit is None:
            return None
        at, row = hit
        if self._clock() - at > CACHE_TTL_S:
            del self._cache[key]
            return None
        self._cache.move_to_end(key)
        return row

    def _keep(self, key: tuple[float, float, int], row: dict[str, Any]) -> None:
        self._cache[key] = (self._clock(), row)
        self._cache.move_to_end(key)
        while len(self._cache) > CACHE_SIZE:
            self._cache.popitem(last=False)

    async def _ask(self, latitude: float, longitude: float, zoom: int) -> dict[str, Any] | None:
        async with self._lock:
            if self._last_call is not None:
                wait = MIN_INTERVAL_S - (self._clock() - self._last_call)
                if wait > 0:
                    await asyncio.sleep(wait)
            self._last_call = self._clock()
            try:
                resp = await self._http.get(
                    self._reverse,
                    params={
                        "lat": f"{latitude:.6f}",
                        "lon": f"{longitude:.6f}",
                        "format": "jsonv2",
                        "addressdetails": "1",
                        "zoom": str(zoom),
                        "accept-language": self._language,
                    },
                    headers={"User-Agent": self._user_agent, "Accept": "application/json"},
                    timeout=10,
                )
                resp.raise_for_status()
                row = resp.json()
            except (httpx.HTTPError, ValueError) as exc:
                log.warning("Reverse geocoding failed: %s", type(exc).__name__)
                return None
        if not isinstance(row, dict) or row.get("error"):
            return None
        return row
