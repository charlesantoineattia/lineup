"""Surf forecast and tide times from Open-Meteo's marine and weather models (no key);
RideXP's waves and harbour tide tables when it is turned on (tools/ridexp.py)."""

from __future__ import annotations

import asyncio
import logging
from datetime import date, datetime, timedelta
from typing import Any

from intelligent_home_agent.config import SurfSpot
from intelligent_home_agent.tools.base import Tool, ToolContext, ToolError
from intelligent_home_agent.tools.ridexp import RideXP, covers, gather_spots
from intelligent_home_agent.tools.weather import (
    COMPASS_POINTS,
    OpenMeteo,
    angle_between,
    compass_degrees,
    compass_point,
    is_daylight,
    spots_now,
    window_end,
)

log = logging.getLogger(__name__)

GLASSY_KNOTS = 6
MAX_CROSS_SHORE_KNOTS = 12
MIN_PERIOD_SECONDS = 8
_SHORE_TOLERANCE = 45


def wind_effect(facing: str, direction: float, knots: float) -> str:
    if knots < GLASSY_KNOTS:
        return "glassy"
    sea = compass_degrees(facing)
    if angle_between(direction, (sea + 180) % 360) <= _SHORE_TOLERANCE:
        return "offshore"
    if angle_between(direction, sea) <= _SHORE_TOLERANCE:
        return "onshore"
    return "cross-shore"


def rate_hour(spot: SurfSpot, height: float, period: float, wind: str, knots: float) -> str:
    if height < spot.min_wave_m:
        return "flat"
    if height > spot.max_wave_m:
        return "too big"
    if period < MIN_PERIOD_SECONDS or wind == "onshore":
        return "poor"
    if wind == "cross-shore":
        return "fair" if knots <= MAX_CROSS_SHORE_KNOTS else "poor"
    return "good"


def tide_turns(times: list[str], levels: list[float | None]) -> list[dict[str, str]]:
    """High and low tides from hourly sea levels, placed within the hour."""
    turns = []
    for i in range(1, len(levels) - 1):
        a, b, c = levels[i - 1], levels[i], levels[i + 1]
        if a is None or b is None or c is None:
            continue
        if b > a and b >= c:
            kind = "high"
        elif b < a and b <= c:
            kind = "low"
        else:
            continue
        # Vertex of the parabola through the three hourly points.
        curvature = a - 2 * b + c
        shift = 0.5 * (a - c) / curvature if curvature else 0.0
        when = datetime.fromisoformat(times[i]) + timedelta(hours=shift)
        turns.append({"time": when.strftime("%Y-%m-%dT%H:%M"), "tide": kind})
    return turns


def model_tides(marine: dict[str, list[Any]], day: str) -> list[dict[str, Any]]:
    return [
        {"time": turn["time"][11:], "tide": turn["tide"]}
        for turn in tide_turns(marine["time"], marine.get("sea_level_height_msl", []))
        if turn["time"].startswith(day)
    ]


def summarize_surf_day(
    spot: SurfSpot,
    marine: dict[str, list[Any]],
    wind: dict[str, list[Any]],
    sunrise: str,
    sunset: str,
    not_before: str,
    tides: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    """``tides``: the day's turns from a harbour table; None, estimated from ``marine``."""
    day = sunrise[:10]
    if tides is None:
        tides = model_tides(marine, day)
    wind_at = {t: i for i, t in enumerate(wind["time"])}
    hours = []
    for i, t in enumerate(marine["time"]):
        j = wind_at.get(t)
        height, period = marine["wave_height"][i], marine["wave_period"][i]
        if j is None or height is None or period is None:
            continue
        if not is_daylight(t, sunrise, sunset, not_before):
            continue
        knots, direction = wind["wind_speed_10m"][j], wind["wind_direction_10m"][j]
        if knots is None or direction is None:
            continue
        effect = wind_effect(spot.facing, direction, knots)
        hours.append(
            {
                "time": t,
                "height": height,
                "period": period,
                "swell_from": marine["wave_direction"][i],
                "wind_knots": knots,
                "wind": effect,
                "rating": rate_hour(spot, height, period, effect, knots),
            }
        )

    if not hours:
        return {"date": day, "daylight_hours_left": False, "tides": tides}

    windows: list[list[dict[str, Any]]] = []
    for index, hour in enumerate(hours):
        if hour["rating"] not in ("good", "fair"):
            continue
        if windows and hours[index - 1] is windows[-1][-1]:
            windows[-1].append(hour)
        else:
            windows.append([hour])

    biggest = max(hours, key=lambda h: h["height"])
    return {
        "date": day,
        "waves_m": [round(min(h["height"] for h in hours), 1), round(biggest["height"], 1)],
        "period_s": round(biggest["period"]),
        "swell_from": compass_point(biggest["swell_from"] or 0),
        "tides": tides,
        "surfable_windows": [
            {
                "from": w[0]["time"][11:16],
                "to": window_end(w[-1]["time"]),
                "quality": "good" if all(h["rating"] == "good" for h in w) else "fair",
                "waves_m": round(max(h["height"] for h in w), 1),
                "period_s": round(max(h["period"] for h in w)),
                "wind": f"{round(max(h['wind_knots'] for h in w))} kn {w[0]['wind']}",
            }
            for w in windows
        ],
    }


async def harbour_tides(
    ridexp: RideXP | None, ride: dict[str, Any] | None
) -> dict[str, list[dict[str, Any]]] | None:
    port = (ride or {}).get("port") or {}
    if ridexp is None or not port.get("id"):
        return None
    try:
        return await ridexp.tides(port["id"])
    except (ToolError, KeyError, TypeError, ValueError, AttributeError):
        return None


# What odd data from a forecast service raises while a spot's report is built.
_BAD_DATA = (KeyError, IndexError, TypeError, ValueError, AttributeError, ZeroDivisionError)


async def surf_report(
    meteo: OpenMeteo,
    spots: list[SurfSpot],
    *,
    days: int,
    model: str,
    ridexp: RideXP | None = None,
) -> list[dict[str, Any]]:
    """Each spot's waves, tides and surfable windows, for get_surf_forecast and the
    activity alerts (activity_alerts.py). With RideXP, each spot says its source and where
    its tides come from: RideXP and its harbour's tide table where it serves the spot,
    Open-Meteo and its estimate where it doesn't."""
    coords = {
        "latitude": ",".join(str(s.latitude) for s in spots),
        "longitude": ",".join(str(s.longitude) for s in spots),
        "forecast_days": days,
    }
    # Open-Meteo always answers too: sunrise and sunset, and the sea where RideXP can't.
    marine, weather, rides = await asyncio.gather(
        meteo.marine(
            **coords,
            hourly="wave_height,wave_period,wave_direction,sea_level_height_msl",
        ),
        meteo.forecast(
            **coords,
            hourly="wind_speed_10m,wind_direction_10m",
            daily="sunrise,sunset",
            wind_speed_unit="kn",
            models=model,
        ),
        gather_spots(ridexp, spots),
    )
    harbours = await asyncio.gather(*(harbour_tides(ridexp, ride) for ride in rides))
    # Open-Meteo returns a list for several coordinates, a single object for one.
    marine = marine if isinstance(marine, list) else [marine]
    weather = weather if isinstance(weather, list) else [weather]
    now = meteo.now_hour()

    def report(spot: SurfSpot, sea: dict, air: dict, ride: dict | None, harbour) -> dict:
        waves, wind = sea["hourly"], air["hourly"]
        source: dict[str, Any] = {"name": "Open-Meteo", "models": [model, "marine"]}
        if ride is not None and ridexp is not None:
            hourly = ridexp.hourly(ride)
            if covers(hourly, now, "wave_height", "wave_period", "wind_speed_10m"):
                waves = wind = hourly
                source = ridexp.source(ride, "MODEL", "MODELWAVE")
        source["tides"] = "harbour tide table" if harbour else "model estimate, ±30 min"

        def tides(day: str) -> list[dict[str, Any]]:
            return harbour.get(day, []) if harbour else model_tides(sea["hourly"], day)

        found: dict[str, Any] = {
            "name": spot.name,
            "facing": spot.facing,
            "days": [
                summarize_surf_day(
                    spot,
                    waves,
                    wind,
                    sunrise,
                    air["daily"]["sunset"][i],
                    now,
                    tides(sunrise[:10]),
                )
                for i, sunrise in enumerate(air["daily"]["sunrise"])
            ],
        }
        if ridexp is not None:
            found["source"] = source
        return found

    def spot_report(spot: SurfSpot, sea: dict, air: dict, ride, harbour) -> dict:
        """A spot whose RideXP data doesn't hold together falls back to Open-Meteo, and
        one with no usable data at all says so: the other spots still answer."""
        if ride is not None or harbour is not None:
            try:
                return report(spot, sea, air, ride, harbour)
            except _BAD_DATA:
                log.warning("surf report for %s: RideXP data unusable", spot.name, exc_info=True)
        try:
            return report(spot, sea, air, None, None)
        except _BAD_DATA:
            log.warning("surf report for %s: no usable data", spot.name, exc_info=True)
            return {"name": spot.name, "error": "No usable forecast for this spot now.", "days": []}

    return [spot_report(*row) for row in zip(spots, marine, weather, rides, harbours, strict=True)]


def build_surf_tools(
    meteo: OpenMeteo, spots: list[SurfSpot], *, model: str, ridexp: RideXP | None = None
) -> list[Tool]:
    for spot in spots:
        if spot.facing.upper() not in COMPASS_POINTS:
            raise ValueError(f"Surf spot {spot.name}: unknown facing {spot.facing}")
    if not spots:
        return []

    async def get_surf_forecast(args: dict[str, Any], _: ToolContext) -> dict[str, Any]:
        days = min(max(int(args.get("days", 2)), 1), 3)
        today = date.fromisoformat(meteo.now_hour()[:10])
        # The spots in season (near where the user is now), unless they name another one.
        selected = spots_now(spots, today, args.get("spot"))
        reports = await surf_report(meteo, selected, days=days, model=model, ridexp=ridexp)
        units = {"waves": "m (significant height)", "wind": "knots"}
        if ridexp is not None:
            # Each spot says where its forecast and its tides came from.
            return {"units": units, "spots": reports}
        return {
            "units": units,
            "source": {"name": "Open-Meteo", "models": [model, "marine"]},
            "tides_note": "model estimate, about half an hour of uncertainty",
            "spots": reports,
        }

    return [
        Tool(
            name="get_surf_forecast",
            description=(
                "Surf report for the user's surf spots: wave height and period, wind effect "
                "(offshore, onshore...), the daylight windows worth surfing, and high and low "
                "tide times, which also help for tide-dependent wind spots"
                + (
                    " (with height and coefficient from the harbour tide table when RideXP "
                    "has one). Each spot gives its source (RideXP and its models, with the "
                    "spot's RideXP page, or Open-Meteo)"
                    if ridexp is not None
                    else ""
                )
                + ". Without a spot, those in season now. Known spots: "
                f"{', '.join(s.name for s in spots)}."
            ),
            input_schema={
                "type": "object",
                "properties": {
                    "spot": {"type": "string", "description": "One spot name; omit for all."},
                    "days": {"type": "integer", "minimum": 1, "maximum": 3},
                },
            },
            handler=get_surf_forecast,
        )
    ]
