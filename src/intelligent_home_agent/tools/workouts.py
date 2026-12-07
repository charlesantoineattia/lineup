"""The user's sport sessions, read-only, from every source set up, merged into one list
with totals by day and by sport.

A source is anything with a `name`, a `description` (what it adds, for the model) and
`async sessions(since, until) -> list[Workout]`: WithingsWorkouts (Health Mate, the
workouts it imports from another app such as Apple Health included) and GuideLogWorkouts
(the sessions logged in Lineup or told in the chat, docs/guides.md) are the built-in
ones. A session found in several sources is given once: the first source's sport and
figures stay, the others fill what it lacks.

What the user did is their own data, not public web: after it, the request opens no new
site of its own choosing (ToolContext.account_read).
"""

from __future__ import annotations

import asyncio
from dataclasses import dataclass, fields, replace
from datetime import UTC, datetime, timedelta
from typing import TYPE_CHECKING, Any, Protocol
from zoneinfo import ZoneInfo

from intelligent_home_agent.tools.base import Tool, ToolContext, ToolError

if TYPE_CHECKING:
    from intelligent_home_agent.guides import GuideStore
    from intelligent_home_agent.tools.withings import Withings

KMH_PER_KNOT = 1.852
# Two records are one session when they overlap over this share of the shorter one.
SAME_SESSION_OVERLAP = 0.5
MAX_DAYS = 90
MAX_LISTED = 60
# Withings' workout categories (Measure v2 - Getworkouts) worth a name; others are
# "other".
WITHINGS_SPORTS = {
    1: "walk",
    2: "run",
    3: "hiking",
    4: "skating",
    5: "bmx",
    6: "bicycling",
    7: "swimming",
    8: "surf",
    9: "kitesurfing",
    10: "windsurfing",
    11: "bodyboard",
    12: "tennis",
    13: "table tennis",
    14: "squash",
    15: "badminton",
    16: "lift weights",
    17: "fitness",
    18: "elliptical",
    19: "pilates",
    20: "basketball",
    21: "soccer",
    22: "football",
    23: "rugby",
    24: "volleyball",
    25: "water polo",
    26: "horse riding",
    27: "golf",
    28: "yoga",
    29: "dancing",
    30: "boxing",
    31: "fencing",
    32: "wrestling",
    33: "martial arts",
    34: "skiing",
    35: "snowboarding",
    36: "other",
    187: "rowing",
    188: "zumba",
    195: "climbing",
    196: "ice skating",
    272: "multi-sport",
    306: "indoor walk",
    307: "indoor running",
    308: "indoor cycling",
    455: "stand up paddle",
    456: "padel",
    490: "beach volleyball",
    491: "stair stepper",
    492: "skateboarding",
    494: "kayaking",
    495: "canoeing",
    496: "sailing",
    498: "trail running",
    502: "scuba diving",
    507: "paragliding",
    521: "triathlon",
    523: "mountain biking",
    524: "gravel biking",
    525: "e-biking",
    529: "backcountry skiing",
    530: "nordic skiing",
    546: "crossfit",
    550: "hiit",
    552: "stretching",
    566: "nordic walking",
    570: "jump rope",
    571: "calisthenics",
}


@dataclass(frozen=True)
class Workout:
    source: str
    sport: str
    start: datetime
    duration_s: float
    distance_km: float | None = None
    speed_max_kmh: float | None = None
    jumps: int | None = None
    jump_height_max_m: float | None = None
    spot: str | None = None
    name: str | None = None
    calories_kcal: float | None = None
    heart_rate_avg_bpm: float | None = None
    id: str = ""

    @property
    def end(self) -> datetime:
        return self.start + timedelta(seconds=self.duration_s)


# What a later source may fill in a session an earlier one already holds.
_FILLED = tuple(
    f.name
    for f in fields(Workout)
    if f.name not in ("source", "sport", "start", "duration_s", "id")
)


class WorkoutSource(Protocol):
    name: str
    # What it adds, for the tool's description: "Withings Health Mate (calories, ...)".
    description: str

    async def sessions(self, since: datetime, until: datetime) -> list[Workout]:
        """The sessions started in that time; ToolError when the source can't be read."""
        ...


def _number(value: Any) -> float | None:
    if isinstance(value, bool) or not isinstance(value, int | float):
        return None
    return float(value)


def withings_workout(serie: dict[str, Any]) -> Workout | None:
    """A Getworkouts serie; Withings sends 0 for what the device did not measure."""
    start, end = _number(serie.get("startdate")), _number(serie.get("enddate"))
    if start is None or end is None:
        return None
    data = serie.get("data") if isinstance(serie.get("data"), dict) else {}

    def measured(key: str) -> float | None:
        value = _number(data.get(key))
        return value if value else None

    duration = end - start - (measured("pause_duration") or 0)
    if duration <= 0:
        return None
    distance = measured("distance")
    category = serie.get("category")
    return Workout(
        source="withings",
        sport=WITHINGS_SPORTS.get(category, "other") if isinstance(category, int) else "other",
        start=datetime.fromtimestamp(start, tz=UTC),
        duration_s=duration,
        distance_km=round(distance / 1000, 3) if distance else None,
        calories_kcal=measured("calories"),
        heart_rate_avg_bpm=measured("hr_average"),
        id=str(serie.get("id") or ""),
    )


class WithingsWorkouts:
    """The workouts in Health Mate, through the Withings connection the scale already uses
    (the user.activity access)."""

    name = "withings"
    description = (
        "Withings Health Mate (its own workouts and those it imports from another app such "
        "as Apple Health: calories, heart rate, distance)"
    )

    def __init__(self, withings: Withings) -> None:
        self._withings = withings

    async def sessions(self, since: datetime, until: datetime) -> list[Workout]:
        series = await self._withings.workouts(since.date(), until.date())
        found = (withings_workout(serie) for serie in series)
        return [w for w in found if w is not None and since <= w.start <= until]


class GuideLogWorkouts:
    """The sessions of the workout programmes logged in Lineup or told in the chat."""

    name = "guides"
    description = "the workout programmes' sessions logged in Lineup or told in the chat"

    def __init__(self, store: GuideStore) -> None:
        self._store = store

    async def sessions(self, since: datetime, until: datetime) -> list[Workout]:
        logs = await asyncio.to_thread(
            self._store.logs_between, since.date().isoformat(), until.date().isoformat()
        )
        found = []
        for log in logs:
            start = self._store.started(log)
            if not since <= start <= until:
                continue
            # A session logged afterwards may have no duration: a moment, then.
            seconds = _number(log.get("duration_seconds")) or 0.0
            title = str(log.get("guide_title") or "")
            session = str(log.get("session") or "")
            found.append(
                Workout(
                    source=self.name,
                    sport="workout",
                    start=start,
                    duration_s=seconds,
                    name=" - ".join(p for p in (title, session) if p) or None,
                    id=str(log.get("id") or ""),
                )
            )
        return found


def _overlap(a: Workout, b: Workout) -> float:
    """The share of the shorter record that the other covers; a record with no duration is
    covered when it starts within the other."""
    shared = (min(a.end, b.end) - max(a.start, b.start)).total_seconds()
    shorter = min(a.duration_s, b.duration_s)
    if shorter <= 0:
        return 1.0 if shared >= 0 else 0.0
    return shared / shorter


def merge(*by_source: list[Workout]) -> list[Workout]:
    """One entry per session, oldest first. A record overlapping a session already listed
    is that same session (seen by two sources, or held twice by one): the first one's sport
    and figures stay, the other fills what it lacks."""
    merged: list[Workout] = []
    for found in by_source:
        for workout in sorted(found, key=lambda w: w.start):
            match = max(
                range(len(merged)), key=lambda i: _overlap(merged[i], workout), default=None
            )
            if match is None or _overlap(merged[match], workout) < SAME_SESSION_OVERLAP:
                merged.append(workout)
                continue
            session = merged[match]
            sources = session.source.split("+")
            merged[match] = replace(
                session,
                source="+".join(
                    sources if workout.source in sources else [*sources, workout.source]
                ),
                **{key: getattr(session, key) or getattr(workout, key) for key in _FILLED},
            )
    return sorted(merged, key=lambda w: w.start)


def _minutes(seconds: float) -> int:
    return round(seconds / 60)


def summarize(sessions: list[Workout], tz: ZoneInfo) -> dict[str, Any]:
    by_day: dict[str, dict[str, Any]] = {}
    by_sport: dict[str, dict[str, Any]] = {}
    for s in sessions:
        day = by_day.setdefault(
            s.start.astimezone(tz).date().isoformat(), {"sessions": 0, "minutes": 0, "sports": []}
        )
        day["sessions"] += 1
        day["minutes"] += _minutes(s.duration_s)
        if s.sport not in day["sports"]:
            day["sports"].append(s.sport)
        sport = by_sport.setdefault(s.sport, {"sessions": 0, "minutes": 0})
        sport["sessions"] += 1
        sport["minutes"] += _minutes(s.duration_s)
        for key, value in (
            ("distance_km", s.distance_km),
            ("calories_kcal", s.calories_kcal),
            ("jumps", s.jumps),
        ):
            if value is not None:
                sport[key] = round(sport.get(key, 0) + value, 1)
        if s.speed_max_kmh is not None:
            best = max(sport.get("speed_max_kmh", 0), s.speed_max_kmh)
            sport["speed_max_kmh"] = round(best, 1)
            sport["speed_max_knots"] = round(best / KMH_PER_KNOT, 1)
    return {"by_day": by_day, "by_sport": by_sport}


def shown(s: Workout, tz: ZoneInfo) -> dict[str, Any]:
    start = s.start.astimezone(tz)
    out: dict[str, Any] = {
        "day": start.date().isoformat(),
        "start": start.strftime("%H:%M"),
        "sport": s.sport,
        "minutes": _minutes(s.duration_s),
        "source": s.source,
    }
    for key, value in (
        ("distance_km", s.distance_km),
        ("speed_max_kmh", s.speed_max_kmh),
        ("jumps", s.jumps),
        ("jump_height_max_m", s.jump_height_max_m),
        ("spot", s.spot),
        ("name", s.name),
        ("calories_kcal", s.calories_kcal),
        ("heart_rate_avg_bpm", s.heart_rate_avg_bpm),
    ):
        if value is not None:
            out[key] = round(value, 1) if isinstance(value, float) else value
    if s.speed_max_kmh is not None:
        out["speed_max_knots"] = round(s.speed_max_kmh / KMH_PER_KNOT, 1)
    return out


def build_workout_tools(timezone: str, sources: list[WorkoutSource]) -> list[Tool]:
    if not sources:
        return []
    tz = ZoneInfo(timezone)

    async def get_workouts(args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        days = min(max(int(args.get("days", 7)), 1), MAX_DAYS)
        now = datetime.now(tz)
        since = (now - timedelta(days=days - 1)).replace(hour=0, minute=0, second=0, microsecond=0)
        unavailable: dict[str, str] = {}

        async def read(source: WorkoutSource) -> list[Workout]:
            try:
                return await source.sessions(since, now)
            except ToolError as exc:
                unavailable[source.name] = str(exc)
                return []

        found = await asyncio.gather(*(read(source) for source in sources))
        if len(unavailable) == len(sources):
            raise ToolError(" ".join(unavailable.values()))
        ctx.account_read = True
        sessions = merge(*found)
        result: dict[str, Any] = {
            "period": {"from": since.date().isoformat(), "to": now.date().isoformat()},
            "sessions_count": len(sessions),
            "total_minutes": sum(_minutes(s.duration_s) for s in sessions),
            **summarize(sessions, tz),
            "sessions": [shown(s, tz) for s in sessions[-MAX_LISTED:]],
        }
        if unavailable:
            result["unavailable"] = unavailable
        return result

    return [
        Tool(
            name="get_workouts",
            description=(
                "The user's sport sessions from "
                + " and ".join(source.description for source in sources)
                + ", read-only, a session found in several sources given once: totals by day "
                "and by sport, then each session (day, start, sport, minutes, and when known "
                "distance, top speed in km/h and knots, jumps, spot, name, calories, average "
                "heart rate). days: the period ending today, 7 by default. After it, no new "
                "site opens in this request."
            ),
            input_schema={
                "type": "object",
                "properties": {"days": {"type": "integer", "minimum": 1, "maximum": MAX_DAYS}},
            },
            handler=get_workouts,
        )
    ]
