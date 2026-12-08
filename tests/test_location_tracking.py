"""Lineup's regular tracking: visits, the phone's battery and tracking state, the history kept
for short trips (moves, a phone standing still thinned), and the lost-phone watch."""

from datetime import UTC, datetime, timedelta
from pathlib import Path
from types import SimpleNamespace

import pytest

from lineup_agent import main
from lineup_agent.hub_location import HubLocation, LocationStore
from lineup_agent.hub_location_history import HistorySettings, LocationHistory
from lineup_agent.hub_lost_phone import LostPhoneWatch
from lineup_agent.tools.base import request_context
from tests.test_hub import (
    BASE,
    assert_error,
    bearer,
    env,  # noqa: F401
    pair,
)
from tests.test_hub_location import (
    HOME,
    HOME_ZONE,
    OFFICE,
    OFFICE_ZONE,
    fix,
    history_of,
    iso,
    located,  # noqa: F401
    settings_with,
)

DAY = datetime(2026, 12, 7, 6, 0, tzinfo=UTC)


def test_the_zones_say_which_sources_the_hub_takes(located):  # noqa: F811
    body = located.get(f"{BASE}/location/zones").json()
    assert body["sources"] == ["significant", "region", "manual", "continuous", "visit"]


def test_a_position_carries_the_tracking_and_the_battery_when_sent(located):  # noqa: F811
    now = datetime.now(UTC)
    sent = {
        **fix(now - timedelta(minutes=5), 0.0, -0.1),
        "source": "continuous",
        "tracking": "regular",
        "battery": 0.42,
    }
    last = located.put(f"{BASE}/location", json=sent).json()["location"]["last"]
    assert last["source"] == "continuous" and last["tracking"] == "regular"
    assert last["battery"] == 0.42
    store = located.app.state.hub_location.store
    device = last["device"]
    assert store.phone(device)["tracking"] == "regular"

    # The last known position, for « Dernière position connue ».
    shown = located.get(f"{BASE}/location").json()["location"]
    assert shown["last"]["battery"] == 0.42 and "phones" not in shown

    # A visit iOS hands late is not the last position, but its battery and the tracking
    # turned off count all the same.
    visit = {
        "latitude": OFFICE[0],
        "longitude": OFFICE[1],
        "accuracy_m": 40,
        "source": "visit",
        "arrived_at": iso(now - timedelta(hours=3)),
        "departed_at": iso(now - timedelta(hours=1)),
        "tracking": "light",
        "battery": 0.4,
    }
    put = located.put(f"{BASE}/location", json=visit).json()["location"]["last"]
    assert put["source"] == "continuous" and put["battery"] == 0.4
    assert store.phone(device)["tracking"] == "light"
    history = located.app.state.hub_location.history
    assert history.count() == 3  # the position, the arrival and the departure

    for bad, field in (
        ({"latitude": 0, "longitude": 0, "tracking": "always"}, "tracking"),
        ({"latitude": 0, "longitude": 0, "battery": 1.5}, "battery"),
        ({"latitude": 0, "longitude": 0, "source": "teleport"}, "source"),
        ({"latitude": 0, "longitude": 0, "source": "visit", "arrived_at": "noon"}, "arrived_at"),
    ):
        assert_error(located.put(f"{BASE}/location", json=bad), 422, "invalid", field)


def test_an_older_app_sends_what_it_always_sent(located):  # noqa: F811
    last = located.put(f"{BASE}/location", json={"latitude": 0.1, "longitude": 0.1}).json()
    assert set(last["location"]["last"]) == {
        "latitude",
        "longitude",
        "accuracy_m",
        "recorded_at",
        "received_at",
        "source",
        "device",
    }
    assert located.put(f"{BASE}/location/settings", json={"history_days": 7}).status_code == 200


def test_the_last_position_is_for_a_paired_app_only(located):  # noqa: F811
    _device, uploader = pair(located, kind="uploader", name="Mac", platform="macos")
    assert_error(located.get(f"{BASE}/location", headers=bearer(uploader)), 403, "forbidden")


def test_the_lost_phone_delay_is_set_from_the_app(located):  # noqa: F811
    changed = located.put(f"{BASE}/location/settings", json={"lost_phone_hours": 12}).json()
    assert changed["lost_phone_hours"] == 12 and changed["history_days"] == 3
    days = located.put(f"{BASE}/location/settings", json={"history_days": 5}).json()
    assert days["lost_phone_hours"] == 12 and days["history_days"] == 5
    for bad in (-1, 73, "6", True):
        assert_error(
            located.put(f"{BASE}/location/settings", json={"lost_phone_hours": bad}),
            422,
            "invalid",
            "lost_phone_hours",
        )
    assert_error(located.put(f"{BASE}/location/settings", json={}), 422, "invalid", "history_days")


def test_both_settings_outlive_a_restart(tmp_path):
    file = tmp_path / "location-settings.json"
    settings = HistorySettings(file, 3, 6)
    settings.set_lost_phone_hours(0, "d_1")
    settings.set_days(30, "d_1")
    again = HistorySettings(file, 3, 6)
    assert (again.days, again.lost_phone_hours) == (30, 0)
    file.write_text('{"history_days": 2}')
    assert HistorySettings(file, 3, 6).lost_phone_hours == 6


def test_a_phone_standing_still_keeps_the_first_and_the_last_positions(tmp_path):
    now = [DAY + timedelta(hours=12)]
    history = history_of(tmp_path, now)
    for minutes in range(0, 120, 10):
        history.add(fix(DAY + timedelta(minutes=minutes), OFFICE[0], OFFICE[1] + minutes * 1e-6))
    assert history.count() == 2
    # The most precise one stays: it is where the stay is shown.
    history.add(fix(DAY + timedelta(minutes=130), *OFFICE, accuracy=5))
    history.add(fix(DAY + timedelta(minutes=140), *OFFICE))
    assert kept_minutes(history) == [0, 130, 140]
    # A visit's positions are never thinned.
    visit = {**fix(DAY, *OFFICE), "source": "visit", "arrived_at": iso(DAY + timedelta(hours=3))}
    history.add(visit)
    history.add(fix(DAY + timedelta(hours=4), *OFFICE))
    assert kept_minutes(history) == [0, 130, 180, 240]
    stays, _ = history.stays(DAY, now[0], [OFFICE_ZONE], 10)
    assert len(stays) == 1 and stays[0].start == int(DAY.timestamp())


def kept_minutes(history: LocationHistory) -> list[int]:
    rows = history.rows(DAY, DAY + timedelta(days=1))
    return sorted((row.at - int(DAY.timestamp())) // 60 for row in rows)


def test_a_short_trip_reads_as_a_move_between_two_stays(tmp_path):
    now = [DAY + timedelta(hours=12)]
    history = history_of(tmp_path, now)
    history.add(fix(DAY, *HOME))
    history.add(fix(DAY + timedelta(hours=1), *HOME))
    # Regular tracking: a position every 100 m or so, every half-minute, on the way.
    start = DAY + timedelta(hours=1, minutes=5)
    for i in range(1, 30):
        history.add(
            {
                **fix(start + timedelta(seconds=30 * i), HOME[0] + i * 0.001, HOME[1], 65),
                "source": "continuous",
            }
        )
    bakery = (HOME[0] + 0.03, HOME[1])
    history.add({**fix(start + timedelta(minutes=16), *bakery), "source": "visit"})
    history.add(fix(start + timedelta(minutes=40), *bakery))

    stays, more = history.stays(DAY, now[0], [HOME_ZONE], 50)
    assert more is None
    shown = [s.as_json() for s in stays]
    assert [bool(s.get("moving")) for s in shown] == [False, True, False]
    move = shown[1]
    assert 2500 < move["distance_m"] < 3000 and move["address"] is None
    assert move["path"][0][0] < move["path"][-1][0]  # oldest first, away from home
    assert stays[2].zone["name"] == "Home"
    # A move is never sent to the map server.
    assert history.unnamed(stays) == [stays[0]]


def test_a_lone_position_hours_apart_is_a_stay_not_a_passage(tmp_path):
    now = [DAY + timedelta(hours=12)]
    history = history_of(tmp_path, now)
    for hours, lat in ((1, 0.1), (3, 0.2), (5, 0.3)):
        history.add(fix(DAY + timedelta(hours=hours), lat, 0.0))
    stays, _ = history.stays(DAY, now[0], [], 10)
    assert [s.moving for s in stays] == [False, False, False]


def test_a_long_move_gives_a_path_of_a_hundred_points_at_most(tmp_path):
    now = [DAY + timedelta(hours=12)]
    history = history_of(tmp_path, now)
    for i in range(400):
        history.add(fix(DAY + timedelta(seconds=10 * i), i * 0.003, 0.0))
    history.add(fix(DAY + timedelta(hours=3), 5.0, 0.0))
    stays, _ = history.stays(DAY, now[0], [], 500)
    # The last point before hours of nothing is where the phone stopped: a stay of its own.
    assert [s.moving for s in stays] == [False, False, True] and stays[1].count == 1
    path = stays[2].as_json()["path"]
    assert len(path) == 100 and path[0] == [0.0, 0.0] and path[-1][0] == pytest.approx(1.194)


# --- The lost-phone watch ------------------------------------------------------------------


class FakeHub:
    def __init__(self, seen: datetime | None) -> None:
        self.seen = seen
        self.revoked: datetime | None = None

    def device(self, device_id: str):
        if device_id != "d_phone":
            return None
        return SimpleNamespace(name="Sam's iPhone", last_seen_at=self.seen, revoked_at=self.revoked)


def watched(tmp_path: Path, now: list[datetime], seen: datetime, **extra):
    settings = settings_with(timezone="UTC", **extra)
    zones = [{**HOME_ZONE, "name": "Home"}]
    location = HubLocation(
        LocationStore(tmp_path / "location.json"),
        lambda: zones,
        history=LocationHistory(
            tmp_path / "location-history.sqlite",
            HistorySettings(tmp_path / "location-settings.json", 3, 6),
            clock=lambda: now[0],
        ),
    )
    told: list[tuple[str, str]] = []
    pings: list[datetime] = []

    async def tell(text: str, short: str) -> None:
        told.append((text, short))

    hub = FakeHub(seen)
    watch = LostPhoneWatch(
        location, hub, settings, tell, lambda: pings.append(now[0]), clock=lambda: now[0]
    )
    return watch, location, hub, told, pings


def report(location: HubLocation, at: datetime, tracking: str = "regular", **extra) -> None:
    location.record(
        {
            "latitude": HOME[0] + 0.02,
            "longitude": HOME[1],
            "accuracy_m": 30,
            "recorded_at": iso(at),
            "received_at": iso(at),
            "source": "continuous",
            "device": "d_phone",
            "tracking": tracking,
            **extra,
        }
    )


async def test_a_silent_phone_is_pinged_then_told_once(tmp_path):
    now = [datetime(2026, 12, 7, 9, 0, tzinfo=UTC)]
    watch, location, hub, told, pings = watched(tmp_path, now, now[0])
    report(location, now[0], battery=0.18)

    now[0] += timedelta(hours=2)
    assert await watch.check() == [] and not pings
    now[0] += timedelta(hours=1, minutes=5)
    assert await watch.check() == ["pinged d_phone"]
    assert await watch.check() == []
    now[0] += timedelta(hours=3)
    assert await watch.check() == ["told d_phone"]
    text, short = told[0]
    assert text.startswith("Sam's iPhone has sent nothing for 6 h")
    assert "2.2 km from Home" in text and "battery 18%" in text
    assert "openstreetmap.org" in text and "Find My" in text
    assert "openstreetmap.org" not in short and "km" not in short and "Find My" in short
    now[0] += timedelta(hours=5)
    assert await watch.check() == [] and len(told) == 1 and len(pings) == 1

    # Heard again (its background refresh), then silent again: a new count, told again.
    now[0] = datetime(2026, 12, 8, 10, 0, tzinfo=UTC)
    hub.seen = now[0] - timedelta(hours=7)
    assert await watch.check() == ["pinged d_phone", "told d_phone"]
    assert len(told) == 2


async def test_a_phone_that_answers_the_ping_is_never_told(tmp_path):
    now = [datetime(2026, 12, 7, 9, 0, tzinfo=UTC)]
    watch, location, hub, told, pings = watched(tmp_path, now, now[0])
    report(location, now[0])
    now[0] += timedelta(hours=4)
    assert await watch.check() == ["pinged d_phone"]
    hub.seen = now[0]  # the silent push woke it: it asked the hub for its zones
    now[0] += timedelta(hours=2, minutes=30)
    assert await watch.check() == [] and not told


async def test_the_quiet_hours_hold_the_message_until_they_end(tmp_path):
    now = [datetime(2026, 12, 7, 16, 0, tzinfo=UTC)]
    watch, location, _hub, told, _pings = watched(tmp_path, now, now[0])
    report(location, now[0])
    now[0] = datetime(2026, 12, 7, 23, 0, tzinfo=UTC)
    assert await watch.check() == ["pinged d_phone"] and not told
    now[0] = datetime(2026, 12, 8, 7, 59, tzinfo=UTC)
    assert await watch.check() == [] and not told
    now[0] = datetime(2026, 12, 8, 8, 0, tzinfo=UTC)
    assert await watch.check() == ["told d_phone"]
    assert "16 h" in told[0][0]


async def test_nothing_is_watched_without_regular_tracking_or_with_zero_hours(tmp_path):
    now = [datetime(2026, 12, 7, 9, 0, tzinfo=UTC)]
    watch, location, hub, told, pings = watched(tmp_path, now, now[0])
    report(location, now[0], tracking="light")
    now[0] += timedelta(hours=10)
    assert await watch.check() == []

    report(location, now[0])
    location.history.settings.set_lost_phone_hours(0, "d_phone")
    now[0] += timedelta(hours=10)
    assert await watch.check() == []

    location.history.settings.set_lost_phone_hours(6, "d_phone")
    hub.revoked = now[0]  # removed from the app's devices: not watched
    assert await watch.check() == [] and not told and not pings


async def test_the_message_is_in_the_hubs_language_and_names_the_place(tmp_path):
    now = [datetime(2026, 12, 7, 9, 0, tzinfo=UTC)]
    watch, location, _hub, told, _pings = watched(tmp_path, now, now[0], language="fr")
    location.record(
        {
            "latitude": HOME[0],
            "longitude": HOME[1],
            "accuracy_m": 30,
            "recorded_at": iso(now[0]),
            "received_at": iso(now[0]),
            "source": "continuous",
            "device": "d_phone",
            "tracking": "regular",
        }
    )
    now[0] += timedelta(hours=6)
    await watch.check()
    text = told[0][0]
    assert text.startswith("Sam's iPhone n'a rien envoyé depuis 6 h")
    assert "Dernière position connue : Home, aujourd'hui à 9 h" in text
    assert "Localiser" in text and "batterie" not in text


async def test_the_message_is_hidden_from_a_browser_without_its_passkey(monkeypatch):
    seen: list[tuple[str, bool]] = []

    class Chats:
        async def send(self, text: str) -> bool:
            ctx = request_context.get()
            seen.append((text, bool(ctx and ctx.tells_positions)))
            return True

    monkeypatch.setattr(main, "main_chats", lambda app: Chats())
    app = SimpleNamespace(state=SimpleNamespace(ntfy=None))
    await main.tell_where(app, "Title", "where it is", "without it")  # type: ignore[arg-type]
    assert seen == [("where it is", True)] and request_context.get() is None

    pushed: list[tuple[str, str]] = []

    class NoChat:
        async def send(self, text: str) -> bool:
            return False

    class Ntfy:
        async def send(self, title: str, text: str) -> None:
            pushed.append((title, text))

    monkeypatch.setattr(main, "main_chats", lambda app: NoChat())
    app = SimpleNamespace(state=SimpleNamespace(ntfy=Ntfy()))
    await main.tell_where(app, "Title", "where it is", "without it")  # type: ignore[arg-type]
    assert pushed == [("Title", "without it")]
