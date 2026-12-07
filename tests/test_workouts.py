from datetime import datetime, timedelta
from urllib.parse import parse_qs
from zoneinfo import ZoneInfo

import httpx
import pytest
import respx
from test_guides import WORKOUT

from intelligent_home_agent.guides import GuideStore, validate_guide, validate_log
from intelligent_home_agent.tools import (
    GuideLogWorkouts,
    ToolError,
    ToolRegistry,
    Withings,
    WithingsAuth,
    WithingsWorkouts,
    Workout,
    build_workout_tools,
)
from intelligent_home_agent.tools.withings import MEASURE_V2_URL, TOKEN_URL
from intelligent_home_agent.tools.workouts import withings_workout

TZ = "Europe/Paris"


def at(days_ago: int, hour: int) -> datetime:
    now = datetime.now(ZoneInfo(TZ))
    return (now - timedelta(days=days_ago)).replace(hour=hour, minute=0, second=0, microsecond=0)


def watch(days_ago, hour, category=36, minutes=95, **data):
    """A Withings Getworkouts serie, as Health Mate holds a watch's workout."""
    start = at(days_ago, hour)
    return {
        "id": int(start.timestamp()) + category,
        "category": category,
        "timezone": TZ,
        "model": 1055,
        "attrib": 7,
        "startdate": int(start.timestamp()),
        "enddate": int((start + timedelta(minutes=minutes)).timestamp()),
        "date": start.date().isoformat(),
        "deviceid": None,
        "data": {"calories": 812, "hr_average": 128, "distance": 0, "pause_duration": 0, **data},
        "modified": int(start.timestamp()),
    }


def withings_token():
    body = {"access_token": "a1", "expires_in": 10800, "refresh_token": "wr1"}
    return httpx.Response(200, json={"status": 0, "body": body})


def series(*found, more=False, offset=0):
    body = {"series": list(found), "more": more, "offset": offset}
    return httpx.Response(200, json={"status": 0, "body": body})


def withings(http, tmp_path):
    auth = WithingsAuth(http, "c1", "s1", "wr1", tmp_path / "withings.json")
    return WithingsWorkouts(Withings(http, auth))


def form(request):
    return {k: v[0] for k, v in parse_qs(request.content.decode()).items()}


class Board:
    """A made-up water sports tracker: speed, jumps and spot."""

    name = "board"
    description = "a board tracker (speed, jumps, spot)"

    def __init__(self, *sessions: Workout, error: str = "") -> None:
        self._sessions = list(sessions)
        self._error = error

    async def sessions(self, since, until):
        if self._error:
            raise ToolError(self._error)
        return [s for s in self._sessions if since <= s.start <= until]


def ride(days_ago, hour, sport="kitesurfing", minutes=90, **extra):
    return Workout(
        source="board",
        sport=sport,
        start=at(days_ago, hour),
        duration_s=minutes * 60,
        distance_km=21.4,
        speed_max_kmh=42.6,
        spot="North Beach",
        **extra,
    )


def tool(*sources):
    return build_workout_tools(TZ, list(sources))[0]


def test_no_source_no_tool():
    assert build_workout_tools(TZ, []) == []


@respx.mock
async def test_the_week_merges_the_sources_without_duplicates(tmp_path, ctx):
    respx.post(TOKEN_URL).mock(return_value=withings_token())
    # The same kite session the watch recorded as surf, a run on its own, one too old.
    workouts = respx.post(MEASURE_V2_URL).mock(
        return_value=series(watch(1, 14, 8), watch(2, 7, 2, 40, distance=7800), watch(20, 7, 2))
    )
    board = Board(ride(1, 14, jumps=12, jump_height_max_m=2.3), ride(3, 10))
    async with httpx.AsyncClient() as http:
        source = withings(http, tmp_path)
        result = await tool(board, source).handler({}, ctx)

    assert result["sessions_count"] == 3
    kite = [s for s in result["sessions"] if s["sport"] == "kitesurfing"]
    assert len(kite) == 2
    merged = next(s for s in kite if s["source"] == "board+withings")
    assert merged["jumps"] == 12
    assert merged["jump_height_max_m"] == 2.3
    assert merged["speed_max_knots"] == 23.0
    assert merged["spot"] == "North Beach"
    # The first source's figures stay, the watch fills what it lacks.
    assert merged["minutes"] == 90
    assert merged["calories_kcal"] == 812
    assert merged["heart_rate_avg_bpm"] == 128
    assert "surf" not in result["by_sport"]
    assert result["by_sport"]["kitesurfing"] == {
        "sessions": 2,
        "minutes": 180,
        "distance_km": 42.8,
        "calories_kcal": 812,
        "jumps": 12,
        "speed_max_kmh": 42.6,
        "speed_max_knots": 23.0,
    }
    assert result["by_sport"]["run"]["distance_km"] == 7.8
    assert result["by_day"][at(1, 14).date().isoformat()]["sports"] == ["kitesurfing"]
    assert result["total_minutes"] == 220
    # The user's own data: no new site opens after it.
    assert ctx.account_read

    asked = form(workouts.calls[0].request)
    assert asked["action"] == "getworkouts"
    assert asked["startdateymd"] == at(6, 0).date().isoformat()
    assert asked["enddateymd"] == at(0, 0).date().isoformat()
    assert workouts.calls[0].request.headers["authorization"] == "Bearer a1"


@respx.mock
async def test_withings_pages_are_followed_and_a_workout_held_twice_counts_once(tmp_path, ctx):
    respx.post(TOKEN_URL).mock(return_value=withings_token())
    # Health Mate's own record of a run and the one it imported from another app.
    pages = respx.post(MEASURE_V2_URL).mock(
        side_effect=[
            series(watch(1, 8, 2, 30, hr_average=0), more=True, offset=1),
            series(watch(1, 8, 2, 31, distance=5200), watch(3, 18, 28, 60)),
        ]
    )
    async with httpx.AsyncClient() as http:
        result = await tool(withings(http, tmp_path)).handler({}, ctx)

    assert form(pages.calls[1].request)["offset"] == "1"
    assert [(s["sport"], s["source"]) for s in result["sessions"]] == [
        ("yoga", "withings"),
        ("run", "withings"),
    ]
    run = result["sessions"][1]
    assert run["distance_km"] == 5.2
    assert run["heart_rate_avg_bpm"] == 128


@respx.mock
async def test_the_others_still_answer_when_a_source_is_down(tmp_path, ctx):
    respx.post(TOKEN_URL).mock(return_value=withings_token())
    respx.post(MEASURE_V2_URL).mock(return_value=series(watch(1, 7, 16, 45)))
    async with httpx.AsyncClient() as http:
        down = Board(error="Board tracker error (HTTP 500).")
        result = await tool(down, withings(http, tmp_path)).handler({}, ctx)
    assert [s["sport"] for s in result["sessions"]] == ["lift weights"]
    assert "HTTP 500" in result["unavailable"]["board"]

    ctx.account_read = False
    with pytest.raises(ToolError, match="HTTP 500"):
        await tool(down).handler({}, ctx)
    assert not ctx.account_read


@respx.mock
async def test_a_withings_login_without_the_activity_access_says_to_redo_it(tmp_path, ctx):
    respx.post(TOKEN_URL).mock(return_value=withings_token())
    respx.post(MEASURE_V2_URL).mock(
        return_value=httpx.Response(200, json={"status": 401, "body": {}})
    )
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="user.activity.*withings_login"):
            await tool(withings(http, tmp_path)).handler({}, ctx)


def test_a_withings_workout_leaves_out_what_was_not_measured_and_the_pauses():
    workout = withings_workout(watch(0, 7, 999, 60, calories=0, pause_duration=600))
    assert workout.sport == "other"
    assert workout.duration_s == 3000
    assert workout.calories_kcal is None
    assert workout.distance_km is None
    assert withings_workout(watch(0, 7, 8)).sport == "surf"
    assert withings_workout({"category": 2, "data": {}}) is None


def test_the_description_names_each_source():
    description = tool(Board(), Board()).description
    assert description.startswith(
        "The user's sport sessions from a board tracker (speed, jumps, spot) and a board"
    )


def log_at(guide, start: datetime, **extra):
    return validate_log({"started_at": start.isoformat(), "source": "later", **extra}, guide)


@respx.mock
async def test_the_sessions_logged_in_lineup_are_a_source_too(tmp_path, ctx):
    store = GuideStore(tmp_path / "guides", timezone=TZ)
    guide = validate_guide(WORKOUT)
    store.save(guide)
    # Timed in the app while the watch recorded it, one with no duration during another
    # watch workout, one on its own, one too old.
    store.add_log(log_at(guide, at(1, 18), session="Session A", duration_seconds=1800))
    store.add_log(log_at(guide, at(2, 7) + timedelta(minutes=10)))
    store.add_log(log_at(guide, at(4, 12), duration_seconds=2400))
    store.add_log(log_at(guide, at(30, 12), duration_seconds=2400))
    respx.post(TOKEN_URL).mock(return_value=withings_token())
    respx.post(MEASURE_V2_URL).mock(return_value=series(watch(1, 18, 16, 32), watch(2, 7, 17, 40)))
    async with httpx.AsyncClient() as http:
        registry = ToolRegistry(
            build_workout_tools(TZ, [withings(http, tmp_path), GuideLogWorkouts(store)])
        )
        result = await registry.run("get_workouts", {}, ctx)

    assert [(s["sport"], s["source"], s["minutes"]) for s in result["sessions"]] == [
        ("workout", "guides", 40),
        ("fitness", "withings+guides", 40),
        ("lift weights", "withings+guides", 32),
    ]
    lifted = result["sessions"][-1]
    assert lifted["name"] == "Upper body and abs programme - Session A"
    assert lifted["calories_kcal"] == 812
    assert result["by_sport"]["workout"] == {"sessions": 1, "minutes": 40}
    assert ctx.account_read


async def test_the_guides_alone_give_the_week(tmp_path, ctx):
    store = GuideStore(tmp_path, timezone=TZ)
    guide = validate_guide(WORKOUT)
    store.add_log(log_at(guide, at(1, 7), duration_seconds=1500))
    store.add_log(log_at(guide, at(2, 7), duration_seconds=1500))
    result = await tool(GuideLogWorkouts(store)).handler({"days": 2}, ctx)
    assert result["sessions_count"] == 1
    assert result["sessions"][0]["name"] == "Upper body and abs programme"
    assert result["total_minutes"] == 25
