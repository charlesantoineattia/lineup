"""Spot forecasts and harbour tides from RideXP (ridexp.net), an optional source for the
wind and surf spots (RIDEXP_ENABLED, docs/outdoor.md); Open-Meteo stays the default.

Its public API serves, per spot, the hourly forecasts of several models (AROME at 1 km,
ARPEGE, ICON, GFS for wind, S-WW3, MF-WAM... for waves) and an AUTO series that keeps the
best model for each hour, in knots and metres. Each of the user's spots reads the RideXP
spot in its ``ridexp_id``, else the nearest one. A spot RideXP can't serve (no answer, odd
or stale data) falls back to Open-Meteo.
"""

from __future__ import annotations

import asyncio
import re
from datetime import datetime
from typing import Any
from zoneinfo import ZoneInfo

import httpx

from intelligent_home_agent.tools.base import ToolError

API_URL = "https://ridexp.net/api"
SITE_URL = "https://ridexp.net"
# Spot and harbour ids go into API paths and links: nothing that could change the path.
ID_PATTERN = r"^[0-9A-Za-z_-]{1,64}$"
_ID = re.compile(ID_PATTERN)
_TIME = re.compile(r"^\d{2}:\d{2}$")
_TIDE_KINDS = {"tide.high": "high", "tide.low": "low"}
_SPOT_NAME_CHARS = 60
_MODEL_NAME_CHARS = 20


def checked_id(value: Any) -> str:
    if not isinstance(value, str) or not _ID.match(value):
        raise ToolError(f"RideXP returned an invalid id: {str(value)[:20]!r}")
    return value


def plain_text(value: Any, limit: int) -> str | None:
    """RideXP text as short plain data: no control characters, no line breaks."""
    if not isinstance(value, str):
        return None
    text = " ".join("".join(c if c.isprintable() else " " for c in value).split())
    return text[:limit] or None


def _number(value: Any) -> float | None:
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def _tide_turn(row: Any) -> dict[str, Any] | None:
    """One row of the harbour table; a missing height or coefficient comes as '---'."""
    if not isinstance(row, list) or len(row) != 4:
        return None
    kind, time, height, coefficient = row
    if kind not in _TIDE_KINDS or not isinstance(time, str) or not _TIME.match(time):
        return None
    turn: dict[str, Any] = {"time": time, "tide": _TIDE_KINDS[kind]}
    if (metres := _number(height)) is not None:
        turn["height_m"] = metres
    if (coeff := _number(coefficient)) is not None:
        turn["coefficient"] = round(coeff)
    return turn


class RideXP:
    def __init__(self, http: httpx.AsyncClient, timezone: str, language: str) -> None:
        self._http = http
        self._tz = ZoneInfo(timezone)
        self._language = "fr" if language.startswith("fr") else "en"
        self._nearest: dict[tuple[float, float], str] = {}

    async def _get(self, path: str, params: dict[str, Any] | None = None) -> Any:
        try:
            resp = await self._http.get(f"{API_URL}{path}", params=params)
            resp.raise_for_status()
            return resp.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ToolError(f"RideXP unavailable: {exc}") from exc

    async def spot_id(self, latitude: float, longitude: float) -> str:
        key = (latitude, longitude)
        if key not in self._nearest:
            found = await self._get("/spots/nearest", {"lat": latitude, "lng": longitude})
            self._nearest[key] = checked_id(found["spotId"])
        return self._nearest[key]

    async def spot(self, spot_id: str | None, latitude: float, longitude: float) -> dict:
        spot_id = checked_id(spot_id or await self.spot_id(latitude, longitude))
        return await self._get(f"/spot/{spot_id}")

    async def tides(self, port_id: str) -> dict[str, list[dict[str, Any]]]:
        data = await self._get(f"/tides/{checked_id(port_id)}/")
        return {
            day: [turn for row in rows if (turn := _tide_turn(row))]
            for day, rows in data.get("tides", {}).items()
            if re.match(r"^\d{4}-\d{2}-\d{2}$", day) and isinstance(rows, list)
        }

    def page(self, spot_id: str) -> str:
        return f"{SITE_URL}/{self._language}/spot/{checked_id(spot_id)}"

    def source(self, spot: dict[str, Any], *series: str) -> dict[str, Any]:
        """Where a spot's forecast came from, as plain data for the model to read."""
        return {
            "name": "RideXP",
            "spot": plain_text(spot.get("name"), _SPOT_NAME_CHARS),
            "models": model_names(spot, *series),
            "page": self.page(spot["spotId"]),
        }

    def hourly(self, spot: dict[str, Any]) -> dict[str, list[Any]]:
        """The AUTO series under Open-Meteo's hourly names, on local hours."""
        auto = spot["forecast"]["AUTO"]
        size = len(auto["DATE"])

        def series(key: str) -> list[Any]:
            return auto.get(key) or [None] * size

        return {
            "time": [
                datetime.fromtimestamp(ms / 1000, self._tz).strftime("%Y-%m-%dT%H:00")
                for ms in auto["DATE"]
            ],
            "wind_speed_10m": series("WIND"),
            "wind_gusts_10m": series("GUST"),
            "wind_direction_10m": series("WDIR"),
            "wave_height": series("HTSGW"),
            "wave_period": series("PERPW"),
            "wave_direction": series("DIRPW"),
        }


def model_names(spot: dict[str, Any], *series: str) -> list[str]:
    forecast = spot["forecast"]
    keys = [k for name in series for k in forecast["AUTO"].get(name, []) if isinstance(k, str)]
    names = (
        plain_text(forecast[k].get("model", {}).get("name"), _MODEL_NAME_CHARS)
        for k in dict.fromkeys(keys)
        if isinstance(forecast.get(k), dict)
    )
    return [name for name in dict.fromkeys(names) if name]


def covers(hourly: dict[str, list[Any]], hour: str, *keys: str) -> bool:
    """Whether the series is current (holds this hour) and has these values at all."""
    return hour in hourly["time"] and all(any(v is not None for v in hourly[k]) for k in keys)


async def gather_spots(ridexp: RideXP | None, spots: list[Any]) -> list[dict[str, Any] | None]:
    """Each spot's RideXP forecast, None where RideXP is off or failed."""
    if ridexp is None:
        return [None] * len(spots)

    async def one(spot: Any) -> dict[str, Any] | None:
        try:
            found = await ridexp.spot(spot.ridexp_id, spot.latitude, spot.longitude)
            checked_id(found.get("spotId"))
            ridexp.hourly(found)  # raises on a malformed series
            return found
        except (ToolError, KeyError, TypeError, ValueError, OverflowError, AttributeError):
            return None

    return list(await asyncio.gather(*(one(s) for s in spots)))
