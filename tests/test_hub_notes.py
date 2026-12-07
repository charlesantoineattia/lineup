import json
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from intelligent_home_agent import hub_notes, main
from intelligent_home_agent.config import get_settings
from intelligent_home_agent.config_crypt import ConfigCrypt
from intelligent_home_agent.hub import install
from intelligent_home_agent.hub_cache import CachedFile, HubCache
from intelligent_home_agent.hub_notes import next_time, router, schedule_state
from intelligent_home_agent.hub_space import SpaceSettings
from intelligent_home_agent.hub_store import HubStore
from intelligent_home_agent.tools.assistant_notes import (
    HoldsSecret,
    NoFreeName,
    NoFrontMatter,
    NotesRepo,
    RepoFile,
    StaleFile,
    with_field,
    with_reply,
    without_field,
)
from intelligent_home_agent.tools.assistant_reminders import parse
from intelligent_home_agent.tools.base import ToolError
from tests.test_hub_cache import CRYPT, REPO, Clock, FakeGitHub

BASE = "/hub/v1"
PARIS = ZoneInfo("Europe/Paris")
# A Thursday, mid-morning.
NOW = datetime(2026, 11, 26, 10, 0, tzinfo=PARIS)


def note(fields: dict[str, str], body: str = "Details.") -> str:
    head = "\n".join(f"{key}: {value}" for key, value in fields.items())
    return f"---\n{head}\n---\n\n{body}\n"


R = "reminders/"
H = "handoffs/"
T = "nova/tasks/"

FILES = {
    f"{R}2026-11-20-call.md": note(
        {"title": "Call the accountant", "on": "2026-11-25", "group": "Acme"}, "The balance."
    ),
    f"{R}2026-11-21-later.md": note({"title": "Return the keys", "on": "2026-12-05 09:00"}),
    f"{R}2026-11-01-expired.md": note(
        {"title": "Trade fair", "on": "2026-11-01", "until": "2026-11-10"}
    ),
    f"{R}2026-11-02-weekly.md": note(
        {"title": "Weekly sync", "on": "2026-11-05 09:00", "every": "thursday", "where": "dev/shop"}
    ),
    f"{R}2026-11-03-client.md": note(
        {"title": "Client review", "on": "2026-11-27 14:00", "group": "WORK "}
    ),
    f"{R}raw.md": "Just a text without a header.\n",
    f"{R}past/2026-11-10-closed.md": note(
        {"title": "Send the quote", "on": "2026-11-10", "closed": "2026-11-20 10:00"}
    ),
    f"{R}past/2026-08-01-ancient.md": note(
        {"title": "Old", "on": "2026-08-01", "closed": "2026-08-02 10:00"}
    ),
    f"{H}2026-11-26-plain.md": note(
        {
            "title": "Continue the importer",
            "from": "mac",
            "date": "2026-11-26 09:00",
            "repo": "acme/widgets",
            "branch": "feat/import/csv",
        },
        "## Goal\n\nFinish it.\n\n## Next steps\n\nTests.",
    ),
    f"{H}2026-11-25-run.md": note(
        {
            "title": "Fix the build",
            "from": "mac",
            "date": "2026-11-25 18:00",
            "repo": "none",
            "branch": "none",
            "for": "windows",
            "run": "now",
            "scope": "edit",
            "status": "needs-you",
            "run_by": "windows",
            "signed_by": "mac",
            "signature": "abc",
        },
        "## Goal\n\nFix.\n\n## Run on windows, 2026-11-25 18:05 · needs-you\n\nWhich branch?",
    ),
    f"{H}2026-11-24-phone.md": note(
        {"title": "Idea", "from": "iphone", "date": "2026-11-24 08:00"}, "## Goal\n\nIdea."
    ),
    f"{H}done/2026-11-20-old.md": note(
        {
            "title": "Old one",
            "from": "windows",
            "date": "2026-11-20 08:00",
            "closed": "2026-11-21 10:00",
            "canceled": "yes",
        }
    ),
    f"{H}agents.json": json.dumps([{"name": "max", "dir": "max/tasks"}]),
    f"{T}2026-11-20-briefing.md": note(
        {"title": "Morning briefing", "on": "2026-11-20 08:00", "every": "day", "digest": "yes"}
    ),
    f"{T}2026-11-20-parcels.md": note(
        {"title": "Parcels", "on": "2026-11-20", "every": "day", "times": "08:00, 18:00"}
    ),
    f"{T}2026-11-20-sheet.md": note(
        {"title": "Sheet", "on": "2026-11-20 08:00", "every": "day", "digest": "no"}
    ),
    f"{T}2026-11-27-once.md": note({"title": "Call Jo back", "on": "2026-11-27 09:00"}),
    f"{T}past/2026-11-01-done.md": note(
        {"title": "Done", "on": "2026-11-01 08:00", "closed": "2026-11-01 08:01"}
    ),
    "max/tasks/2026-11-20-max.md": note(
        {"title": "Max check", "on": "2026-11-20 08:00", "every": "day"}
    ),
}


class Repo(FakeGitHub):
    """GitHub, with writes that can lose a race."""

    def __init__(self, files: dict[str, str]) -> None:
        super().__init__(files)
        # The next writes find the file changed just before them.
        self.races = 0

    def text(self, path: str) -> str:
        data = self.files[path]
        return (CRYPT.decrypt(data) if ConfigCrypt.is_encrypted(data) else data).decode()

    def writes(self) -> list[str]:
        return [c for c in self.calls if c.startswith(("PUT ", "DELETE "))]

    async def handle(self, request: httpx.Request) -> httpx.Response:
        rest = request.url.path.removeprefix(REPO)
        path = rest.removeprefix("contents/")
        if request.method in ("PUT", "DELETE") and rest.startswith("contents/"):
            if self.races and path in self.files:
                self.races -= 1
                self.set(path, self.text(path) + "\nchanged elsewhere\n")
        return await super().handle(request)


@dataclass
class Hub:
    client: httpx.AsyncClient
    cache: HubCache
    github: Repo
    app: FastAPI
    phone: str
    mac: str
    uploader: str

    def headers(self, token: str | None, extra: dict | None = None) -> dict[str, str]:
        return {**({"Authorization": f"Bearer {token}"} if token else {}), **(extra or {})}

    async def get(self, path: str, device: str | None = "phone", **extra) -> httpx.Response:
        headers = self.headers(self._token(device), extra)
        return await self.client.get(f"{BASE}{path}", headers=headers)

    async def call(
        self, method: str, path: str, body=None, device: str | None = "phone", **extra
    ) -> httpx.Response:
        headers = self.headers(self._token(device), extra)
        return await self.client.request(method, f"{BASE}{path}", json=body, headers=headers)

    def _token(self, device: str | None) -> str | None:
        tokens = {"phone": self.phone, "mac": self.mac, "uploader": self.uploader}
        return tokens.get(device) if device else None

    def rev(self, path: str) -> str:
        return self.github.sha(path)


@pytest.fixture
def github():
    repo = Repo({k: v for k, v in FILES.items() if not k.startswith(T)})
    for path, text in FILES.items():
        if path.startswith(T):
            repo.set(path, text, encrypted=True)
    return repo


def _pair(store: HubStore, kind: str, platform: str, machine: str | None) -> str:
    minted = store.mint_code(kind, None, "agent")
    return store.pair(minted.code, None, platform, machine, None, "device")[1]


@pytest.fixture
async def hub(github, tmp_path: Path, monkeypatch):
    monkeypatch.setattr(hub_notes, "current_time", lambda zone: NOW.astimezone(zone))
    async with httpx.AsyncClient(transport=httpx.MockTransport(github.handle)) as http:
        writer = NotesRepo(http, "ghp_test", "me/config", crypt=CRYPT, author="nova")
        cache = HubCache(
            writer, tmp_path / "hub" / "cache.json", "reminders", "handoffs", "nova/tasks", Clock()
        )
        await cache.refresh("startup")
        app = FastAPI()
        install(app)
        app.include_router(router)
        store = HubStore(tmp_path / "hub" / "hub.sqlite")
        app.state.hub = store
        app.state.hub_cache = cache
        app.state.hub_space = SpaceSettings(
            tmp_path / "settings.json", "Europe/Paris", pro_groups=["work"], pro_kinds=["handoff"]
        )
        phone = _pair(store, "app", "ios", None)
        mac = _pair(store, "app", "macos", "mac")
        uploader = _pair(store, "uploader", "macos", "mac")
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url="http://hub") as client:
            yield Hub(client, cache, github, app, phone, mac, uploader)


def by_id(items: list[dict]) -> dict[str, dict]:
    return {item["id"]: item for item in items}


def assert_error(answer: httpx.Response, status: int, code: str, field=None) -> dict:
    assert answer.status_code == status, answer.text
    body = answer.json()
    assert body["code"] == code
    assert body.get("field") == field
    return body


# --- Schedules ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    ("meta", "state", "upcoming"),
    [
        ({"on": "2026-11-25"}, "due", None),
        ({"on": "2026-11-26 10:00"}, "due", None),
        ({"on": "2026-11-26 10:01"}, "later", None),
        ({"on": "2026-11-01", "until": "2026-11-25"}, "expired", None),
        ({"on": "2026-12-05", "until": "2026-12-01"}, "expired", None),
        # Due today at 9, back next Thursday.
        ({"on": "2026-11-05 09:00", "every": "thursday"}, "due", "2026-12-03 09:00"),
        # Done for today: not due, next Thursday.
        (
            {"on": "2026-11-05 09:00", "every": "thursday", "done": "2026-11-26"},
            "later",
            "2026-12-03 09:00",
        ),
        # The first of its times passed: due, and the next one is this afternoon.
        ({"on": "2026-11-01", "every": "day", "times": "14:00, 08:00"}, "due", "2026-11-26 14:00"),
        ({"on": "2026-11-26 11:00", "every": "day"}, "later", "2026-11-26 11:00"),
        ({"on": "2026-11-27 08:00", "every": "weekday"}, "later", "2026-11-27 08:00"),
        ({"on": "2026-11-28 08:00", "every": "weekdays"}, "later", "2026-11-30 08:00"),
        ({"on": "2026-11-20", "every": "3 days"}, "due", "2026-11-29 09:00"),
        ({"on": "2026-11-21", "every": "3days"}, "later", "2026-11-27 09:00"),
        ({"on": "2026-11-20", "every": "0 days"}, "expired", None),
        # Without a start, as the task runner reads it: every day.
        ({"every": "3 days"}, "due", "2026-11-27 09:00"),
        ({"on": "2026-10-31", "every": "month"}, "later", "2026-11-30 09:00"),
        ({"on": "2026-11-05 09:00", "every": "thursday", "until": "2026-11-30"}, "due", None),
        (
            {
                "on": "2026-11-05 09:00",
                "every": "thursday",
                "until": "2026-11-30",
                "done": "2026-11-26",
            },
            "expired",
            None,
        ),
        ({"on": "2026-11-05", "every": "someday"}, "expired", None),
        ({"on": "not a date", "every": "day"}, "expired", None),
    ],
)
def test_state_and_next_follow_the_reminders_format(meta, state, upcoming):
    assert schedule_state(meta, NOW) == (state, upcoming)


def test_a_one_off_has_no_next_time():
    assert next_time({"on": "2026-12-01"}, NOW) is None


# --- Reminders ---------------------------------------------------------------------------


async def test_reminders_are_listed_with_their_state_space_and_sources(hub):
    answer = await hub.get("/reminders")
    assert answer.status_code == 200, answer.text
    assert answer.headers["Cache-Control"] == "no-store"
    body = answer.json()
    assert [r["id"] for r in body["reminders"]] == [
        "raw",
        "2026-11-02-weekly",
        "2026-11-20-call",
        "2026-11-03-client",
        "2026-11-21-later",
        "2026-11-01-expired",
    ]
    shown = by_id(body["reminders"])
    assert shown["2026-11-20-call"] == {
        "id": "2026-11-20-call",
        "rev": hub.rev(f"{R}2026-11-20-call.md"),
        "space": "perso",
        "state": "due",
        "title": "Call the accountant",
        "on": "2026-11-25",
        "until": None,
        "every": None,
        "times": None,
        "next": None,
        "done": None,
        "closed": None,
        "group": "Acme",
        "where": None,
        "machine": None,
        "editable": True,
        "details": "The balance.",
    }
    weekly = shown["2026-11-02-weekly"]
    assert (weekly["state"], weekly["next"], weekly["space"]) == (
        "due",
        "2026-12-03 09:00",
        "perso",
    )
    assert shown["2026-11-03-client"]["space"] == "pro"
    assert shown["2026-11-01-expired"]["state"] == "expired"
    assert shown["raw"]["editable"] is False and shown["raw"]["title"] == "raw"
    assert body["groups"] == ["Acme", "WORK"]
    assert body["sources"]["notes"]["refreshed_by"] == "startup"


async def test_reminders_answer_304_while_unchanged(hub):
    first = await hub.get("/reminders")
    again = await hub.get("/reminders", **{"If-None-Match": first.headers["ETag"]})
    assert again.status_code == 304


async def test_the_space_scope_and_the_past_ones(hub):
    pro = (await hub.get("/reminders?space=pro")).json()["reminders"]
    assert {r["id"] for r in pro} == {"2026-11-03-client"}
    with_past = (await hub.get("/reminders?include=past")).json()["reminders"]
    past = [r for r in with_past if r["state"] == "past"]
    # Closed over 60 days ago: no longer shown.
    assert [r["id"] for r in past] == ["2026-11-10-closed"]
    assert past[0]["closed"] == "2026-11-20 10:00" and past[0]["next"] is None
    assert_error(await hub.get("/reminders?include=done"), 400, "bad_request")
    assert_error(await hub.get("/reminders?space=work"), 400, "bad_request")


async def test_a_new_pro_group_moves_its_reminders_at_once(hub):
    hub.app.state.hub_space.update({"pro_groups": ["acme"]}, "d_test")
    shown = by_id((await hub.get("/reminders")).json()["reminders"])
    assert shown["2026-11-20-call"]["space"] == "pro"
    assert shown["2026-11-03-client"]["space"] == "perso"


async def test_the_routes_are_for_paired_apps_and_need_the_notes_repository(hub):
    assert_error(await hub.get("/reminders", device=None), 401, "unauthorized")
    for path in ("/reminders", "/handoffs", "/tasks"):
        assert_error(await hub.get(path, device="uploader"), 403, "forbidden")
    hub.app.state.hub_cache = None
    for path in ("/reminders", "/handoffs", "/tasks", "/reminders/2026-11-20-call"):
        assert_error(await hub.get(path), 404, "not_found")


async def test_one_reminder_open_or_closed(hub):
    one = (await hub.get("/reminders/2026-11-20-call")).json()["reminder"]
    assert one["state"] == "due"
    past = (await hub.get("/reminders/2026-11-10-closed")).json()["reminder"]
    assert past["state"] == "past"
    assert_error(await hub.get("/reminders/nope"), 404, "not_found")
    assert_error(await hub.get("/reminders/..%2Fsecret"), 404, "not_found")


async def test_a_new_reminder_is_written_in_the_skills_format(hub):
    body = {
        "title": "Call​  the bank",
        "on": "2026-12-01 09:00",
        "until": "2026-12-31",
        "every": "Monday, Thursday",
        "times": ["14:00", "09:00", "14:00"],
        "group": "Home",
        "space": "perso",
    }
    answer = await hub.call("POST", "/reminders", body, **{"Idempotency-Key": "k-1"})
    assert answer.status_code == 201, answer.text
    item = answer.json()["reminder"]
    path = f"{R}2026-11-26-call-the-bank.md"
    assert item["id"] == "2026-11-26-call-the-bank"
    assert item["rev"] == hub.rev(path)
    assert item["times"] == ["09:00", "14:00"]
    # The note's body repeats the title, as the format needs one; the app reads no details.
    assert item["details"] == ""
    meta, details = parse(hub.github.text(path))
    assert meta == {
        "title": "Call the bank",
        "on": "2026-12-01 09:00",
        "until": "2026-12-31",
        "every": "monday, thursday",
        "group": "Home",
        "created": "2026-11-26 10:00",
        "times": "09:00, 14:00",
        "space": "perso",
    }
    assert details == "Call the bank"
    assert hub.cache.file(path) is not None
    replay = await hub.call("POST", "/reminders", body, **{"Idempotency-Key": "k-1"})
    assert replay.headers["Idempotent-Replayed"] == "true"
    assert replay.json() == answer.json()
    assert len([p for p in hub.github.files if "call-the-bank" in p]) == 1


@pytest.mark.parametrize(
    ("body", "field"),
    [
        ({"on": "2026-12-01"}, "title"),
        ({"title": "x"}, "on"),
        ({"title": "x", "on": "2026-02-30"}, "on"),
        ({"title": "x", "on": "2026-12-01 25:00"}, "on"),
        ({"title": "x", "on": "tomorrow"}, "on"),
        ({"title": "x", "on": "2026-12-05", "until": "2026-12-04"}, "until"),
        ({"title": "x", "on": "2026-12-05", "until": "2026-13-01"}, "until"),
        ({"title": "x", "on": "2026-12-05", "every": "0 days"}, "every"),
        ({"title": "x", "on": "2026-12-05", "every": "fortnight"}, "every"),
        ({"title": "x", "on": "2026-12-05", "times": ["09:00"]}, "times"),
        ({"title": "x", "on": "2026-12-05", "every": "day", "times": ["9h"]}, "times"),
        ({"title": "x", "on": "2026-12-05", "every": "day", "times": "09:00"}, "times"),
        ({"title": "x" * 201, "on": "2026-12-05"}, "title"),
        ({"title": "x", "on": "2026-12-05", "group": "g" * 81}, "group"),
        ({"title": "x", "on": "2026-12-05", "details": "d" * 4001}, "details"),
        ({"title": "x", "on": "2026-12-05", "details": "ghp_" + "a" * 36}, "details"),
        ({"title": "x", "on": "2026-12-05", "space": "work"}, "space"),
        ({"title": "x", "on": "2026-12-01", "every": "٣ days"}, "every"),
        ({"title": "x", "on": "٢٠٢٦-١٢-٠١"}, "on"),
    ],
)
async def test_a_reminder_form_is_checked(hub, body, field):
    assert_error(await hub.call("POST", "/reminders", body), 422, "invalid", field)
    assert hub.github.writes() == []


async def test_an_edit_replaces_the_form_fields_and_keeps_the_rest(hub):
    path = f"{R}2026-11-02-weekly.md"
    hub.github.set(path, hub.github.text(path).replace("---\n\n", "done: 2026-11-19\n---\n\n"))
    await hub.cache.refresh_paths([path])
    body = {"title": "Weekly sync", "on": "2026-11-05 09:30", "every": "", "details": "Agenda"}
    answer = await hub.call("PUT", "/reminders/2026-11-02-weekly", body)
    assert answer.status_code == 200, answer.text
    meta, details = parse(hub.github.text(path))
    assert meta == {"title": "Weekly sync", "on": "2026-11-05 09:30", "where": "dev/shop"}
    assert details == "Agenda"
    item = answer.json()["reminder"]
    assert item["rev"] == hub.rev(path) and item["every"] is None


async def test_an_edit_keeps_space_unless_sent_and_sets_times(hub):
    path = f"{R}2026-11-20-call.md"
    body = {"title": "Accountant", "on": "2026-11-25", "every": "day", "times": ["18:00"]}
    await hub.call("PUT", "/reminders/2026-11-20-call", {**body, "space": "pro"})
    assert parse(hub.github.text(path))[0]["space"] == "pro"
    answer = await hub.call("PUT", "/reminders/2026-11-20-call", body)
    meta = parse(hub.github.text(path))[0]
    assert meta["space"] == "pro" and meta["times"] == "18:00" and "group" not in meta
    assert answer.json()["reminder"]["space"] == "pro"


async def test_a_reminder_without_front_matter_is_changed_on_a_computer(hub):
    assert_error(
        await hub.call("PUT", "/reminders/raw", {"title": "x", "on": "2026-12-01"}), 422, "invalid"
    )
    assert_error(
        await hub.call("POST", "/reminders/raw/snooze", {"on": "2026-12-01"}), 422, "invalid"
    )
    assert_error(
        await hub.call("PUT", "/reminders/nope", {"title": "x", "on": "2026-12-01"}),
        404,
        "not_found",
    )


async def test_a_note_with_windows_line_ends_is_edited_as_lf(hub):
    path = f"{R}2026-11-21-later.md"
    hub.github.set(path, FILES[path].replace("\n", "\r\n"))
    await hub.cache.refresh_paths([path])
    assert (await hub.get("/reminders/2026-11-21-later")).json()["reminder"]["editable"] is True
    snoozed = await hub.call("POST", "/reminders/2026-11-21-later/snooze", {"on": "2026-12-09"})
    assert snoozed.json()["reminder"]["on"] == "2026-12-09"
    assert "on: 2026-12-09" in hub.github.text(path) and "\r" not in hub.github.text(path)
    hub.github.set(path, hub.github.text(path).replace("\n", "\r\n"))
    await hub.cache.refresh_paths([path])
    done = (await hub.call("POST", "/reminders/2026-11-21-later/done")).json()["reminder"]
    assert done["closed"] == "2026-11-26 10:00"
    assert "closed: 2026-11-26 10:00" in hub.github.text(f"{R}past/2026-11-21-later.md")


async def test_a_front_matter_the_edit_helpers_cannot_find_is_changed_on_a_computer(hub):
    path = f"{R}2026-11-21-later.md"
    # Read as front matter, but not one the edit helpers rewrite: never a 200 that changed
    # nothing.
    hub.github.set(path, "--- \ntitle: x\non: 2026-12-05\n---\n\nB.\n")
    await hub.cache.refresh_paths([path])
    assert (await hub.get("/reminders/2026-11-21-later")).json()["reminder"]["editable"] is False
    snooze = await hub.call("POST", "/reminders/2026-11-21-later/snooze", {"on": "2026-12-09"})
    assert_error(snooze, 422, "invalid")
    edit = await hub.call("PUT", "/reminders/2026-11-21-later", {"title": "x", "on": "2026-12-09"})
    assert_error(edit, 422, "invalid")
    assert hub.github.writes() == []


async def test_if_match_writes_on_the_version_shown_or_answers_412(hub):
    path = f"{R}2026-11-21-later.md"
    body = {"title": "Return the keys", "on": "2026-12-06"}
    stale = await hub.call("PUT", "/reminders/2026-11-21-later", body, **{"If-Match": '"0000"'})
    error = assert_error(stale, 412, "changed_elsewhere")
    assert error["current"]["rev"] == hub.rev(path) and error["current"]["on"] == "2026-12-05 09:00"
    assert hub.github.writes() == []
    rev = hub.rev(path)
    fresh = await hub.call("PUT", "/reminders/2026-11-21-later", body, **{"If-Match": f'"{rev}"'})
    assert fresh.status_code == 200, fresh.text
    assert fresh.json()["reminder"]["on"] == "2026-12-06"


async def test_a_write_that_loses_a_race_is_made_again_on_the_new_version(hub):
    path = f"{R}2026-11-21-later.md"
    hub.github.races = 1
    answer = await hub.call("POST", "/reminders/2026-11-21-later/snooze", {"on": "2026-12-07"})
    assert answer.status_code == 200, answer.text
    text = hub.github.text(path)
    assert "on: 2026-12-07" in text and "changed elsewhere" in text
    hub.github.races = 2
    answer = await hub.call("POST", "/reminders/2026-11-21-later/snooze", {"on": "2026-12-08"})
    error = assert_error(answer, 412, "changed_elsewhere")
    assert error["current"]["rev"] == hub.rev(path)
    # The copy took the version GitHub has now.
    assert hub.cache.file(path).rev == hub.rev(path)


async def test_a_one_off_reminder_done_moves_to_past(hub):
    answer = await hub.call("POST", "/reminders/2026-11-20-call/done", {})
    assert answer.status_code == 200, answer.text
    item = answer.json()["reminder"]
    assert (item["state"], item["closed"]) == ("past", "2026-11-26 10:00")
    assert f"{R}2026-11-20-call.md" not in hub.github.files
    assert "closed: 2026-11-26 10:00" in hub.github.text(f"{R}past/2026-11-20-call.md")
    assert hub.cache.file(f"{R}2026-11-20-call.md") is None


async def test_a_repeating_reminder_is_done_for_today_unless_stopped(hub):
    item = (await hub.call("POST", "/reminders/2026-11-02-weekly/done")).json()["reminder"]
    assert (item["state"], item["done"], item["next"]) == (
        "later",
        "2026-11-26",
        "2026-12-03 09:00",
    )
    assert f"{R}2026-11-02-weekly.md" in hub.github.files
    answer = await hub.call("POST", "/reminders/2026-11-02-weekly/done", {"stop": True})
    assert answer.json()["reminder"]["state"] == "past"
    assert f"{R}past/2026-11-02-weekly.md" in hub.github.files
    stop = await hub.call("POST", "/reminders/2026-11-21-later/done", {"stop": "yes"})
    assert_error(stop, 422, "invalid", "stop")


async def test_snooze_rewrites_on_within_the_last_day(hub):
    answer = await hub.call("POST", "/reminders/2026-11-20-call/snooze", {"on": "2026-11-27 08:00"})
    item = answer.json()["reminder"]
    assert (item["on"], item["state"]) == ("2026-11-27 08:00", "later")
    hub.github.set(
        f"{R}2026-11-21-later.md", note({"title": "x", "on": "2026-11-20", "until": "2026-11-28"})
    )
    await hub.cache.refresh_paths([f"{R}2026-11-21-later.md"])
    late = await hub.call("POST", "/reminders/2026-11-21-later/snooze", {"on": "2026-11-29"})
    assert_error(late, 422, "invalid", "on")
    for value in (None, "2026-11-31", "soon"):
        bad = await hub.call("POST", "/reminders/2026-11-20-call/snooze", {"on": value})
        assert_error(bad, 422, "invalid", "on")


async def test_a_closed_reminder_is_restored_as_it_was(hub):
    answer = await hub.call("POST", "/reminders/2026-11-10-closed/restore")
    assert answer.status_code == 200, answer.text
    item = answer.json()["reminder"]
    assert (item["id"], item["state"], item["closed"]) == ("2026-11-10-closed", "due", None)
    assert f"{R}past/2026-11-10-closed.md" not in hub.github.files
    assert "closed:" not in hub.github.text(f"{R}2026-11-10-closed.md")
    # Sent again after a lost answer: answered with the restored reminder, nothing written.
    writes = len(hub.github.writes())
    again = await hub.call("POST", "/reminders/2026-11-10-closed/restore")
    assert again.status_code == 200 and again.json()["reminder"] == item
    assert len(hub.github.writes()) == writes
    assert_error(await hub.call("POST", "/reminders/nope/restore"), 404, "not_found")


async def test_delete_removes_an_open_or_a_closed_reminder(hub):
    assert (await hub.call("DELETE", "/reminders/2026-11-20-call")).status_code == 204
    assert f"{R}2026-11-20-call.md" not in hub.github.files
    assert (await hub.call("DELETE", "/reminders/2026-11-10-closed")).status_code == 204
    assert f"{R}past/2026-11-10-closed.md" not in hub.github.files
    # Sent again after a lost answer: already gone, which is what it asked for.
    writes = len(hub.github.writes())
    assert (await hub.call("DELETE", "/reminders/2026-11-20-call")).status_code == 204
    assert len(hub.github.writes()) == writes
    assert_error(await hub.call("DELETE", "/reminders/.hidden"), 404, "not_found")
    stale = await hub.call("DELETE", "/reminders/2026-11-21-later", **{"If-Match": '"0000"'})
    assert_error(stale, 412, "changed_elsewhere")
    assert f"{R}2026-11-21-later.md" in hub.github.files


async def test_the_server_never_gives_an_open_and_a_closed_reminder_one_id(hub):
    body = {"title": "Bread", "on": "2026-11-26"}
    first = (await hub.call("POST", "/reminders", body)).json()["reminder"]
    assert first["id"] == "2026-11-26-bread"
    closed = (await hub.call("POST", "/reminders/2026-11-26-bread/done", {})).json()["reminder"]
    assert closed["id"] == "2026-11-26-bread"
    second = await hub.call("POST", "/reminders", body)
    assert second.status_code == 201, second.text
    assert second.json()["reminder"]["id"] == "2026-11-26-bread-2"
    # A twin a computer made is closed under a name neither folder has.
    third = f"{R}2026-11-26-bread.md"
    hub.github.set(third, note({"title": "Bread", "on": "2026-11-26"}))
    await hub.cache.refresh_paths([third])
    moved = (await hub.call("POST", "/reminders/2026-11-26-bread/done", {})).json()["reminder"]
    assert moved["id"] == "2026-11-26-bread-3"
    assert f"{R}past/2026-11-26-bread-3.md" in hub.github.files


async def _twins(hub, folder: str, closed: str, note_id: str, text: str) -> tuple[str, str]:
    """An open note and a closed one of the same id, as two computers can name them."""
    open_path, closed_path = f"{folder}{note_id}.md", f"{folder}{closed}/{note_id}.md"
    hub.github.set(open_path, text)
    hub.github.set(closed_path, text.replace("Details.", "Closed."))
    await hub.cache.refresh_paths([open_path, closed_path])
    return open_path, closed_path


@pytest.mark.parametrize(
    ("route", "folder", "closed"), [("reminders", R, "past"), ("handoffs", H, "done")]
)
async def test_if_match_picks_which_of_two_notes_of_one_id_a_delete_removes(
    hub, route, folder, closed
):
    text = note({"title": "Bread", "on": "2026-11-26", "from": "mac", "date": "2026-11-26 08:00"})
    open_path, closed_path = await _twins(hub, folder, closed, "2026-11-26-bread", text)
    url = f"/{route}/2026-11-26-bread"
    closed_rev, open_rev = hub.rev(closed_path), hub.rev(open_path)
    assert closed_rev != open_rev
    answer = await hub.call("DELETE", url, **{"If-Match": f'"{closed_rev}"'})
    assert answer.status_code == 204
    assert closed_path not in hub.github.files and open_path in hub.github.files
    await _twins(hub, folder, closed, "2026-11-26-bread", text)
    # The open one, sent again after a lost answer: the closed one stays.
    for _ in range(2):
        answer = await hub.call("DELETE", url, **{"If-Match": f'"{open_rev}"'})
        assert answer.status_code == 204
        assert open_path not in hub.github.files and closed_path in hub.github.files
    await _twins(hub, folder, closed, "2026-11-26-bread", text)
    # A rev that is neither answers 412 with the open one, and nothing goes.
    body = assert_error(
        await hub.call("DELETE", url, **{"If-Match": '"0000"'}), 412, "changed_elsewhere"
    )
    assert body["current"]["rev"] == open_rev
    assert open_path in hub.github.files and closed_path in hub.github.files


async def test_a_note_gone_from_github_answers_404_and_leaves_the_cache(hub):
    hub.github.remove(f"{R}2026-11-21-later.md")
    assert_error(await hub.call("POST", "/reminders/2026-11-21-later/done"), 404, "not_found")
    assert hub.cache.file(f"{R}2026-11-21-later.md") is None


async def test_github_down_answers_502_and_writes_nothing(hub):
    hub.github.down = True
    assert_error(await hub.call("POST", "/reminders/2026-11-20-call/done"), 502, "upstream")
    answer = await hub.call("POST", "/reminders", {"title": "x", "on": "2026-12-01"})
    assert_error(answer, 502, "upstream")


@pytest.mark.parametrize(
    "line", ["ghp_abcdefgh12", "-----BEGIN OPENSSH PRIVATE KEY-----", "AKIA" + "Q7ZX" * 4]
)
async def test_a_reminder_holding_a_key_shape_is_refused(hub, line):
    body = {"title": "Rotate", "on": "2026-12-01", "details": line}
    assert_error(await hub.call("POST", "/reminders", body), 422, "invalid", "details")


# --- Handoffs ----------------------------------------------------------------------------


async def test_handoffs_wait_for_the_device_that_reads_them(hub):
    body = (await hub.get("/handoffs")).json()
    assert [h["id"] for h in body["handoffs"]] == [
        "2026-11-26-plain",
        "2026-11-25-run",
        "2026-11-24-phone",
    ]
    on_phone = by_id(body["handoffs"])
    plain = on_phone["2026-11-26-plain"]
    assert plain["space"] == "pro" and plain["state"] == "open"
    assert (plain["repo"], plain["branch"], plain["editable"]) == (
        "acme/widgets",
        "feat/import/csv",
        True,
    )
    assert plain["waits_for_you"] is True
    # This server signs nothing: no note is launched here; a plain one may be copied.
    assert (plain["launchable"], plain["rescopable"], plain["copyable"]) == (False, False, True)
    assert plain["assistant_job"] is None
    run = on_phone["2026-11-25-run"]
    assert (run["launchable"], run["rescopable"], run["copyable"]) == (False, False, False)
    assert (run["repo"], run["branch"], run["editable"], run["waits_for_you"], run["signed"]) == (
        None,
        None,
        False,
        True,
        True,
    )
    assert (run["for"], run["run"], run["scope"], run["status"], run["run_by"]) == (
        "windows",
        "now",
        "edit",
        "needs-you",
        "windows",
    )
    assert on_phone["2026-11-24-phone"]["waits_for_you"] is False
    on_mac = by_id((await hub.get("/handoffs", device="mac")).json()["handoffs"])
    assert on_mac["2026-11-26-plain"]["waits_for_you"] is False
    assert on_mac["2026-11-24-phone"]["waits_for_you"] is True
    assert body["repos"] == ["acme/widgets"]
    assert "notes" in body["sources"]


async def test_a_note_for_one_computer_waits_only_there(hub):
    path = f"{H}2026-11-27-mac.md"
    meta = {"title": "Install it on the Mac", "from": "windows", "for": "mac", "date": "2026-11-27"}
    hub.github.set(path, note(meta, "## Goal\n\nInstall.\n\n## Next steps\n\nRun it."))
    await hub.cache.refresh_paths([path])
    on_phone = by_id((await hub.get("/handoffs")).json()["handoffs"])
    on_mac = by_id((await hub.get("/handoffs", device="mac")).json()["handoffs"])
    assert on_phone["2026-11-27-mac"]["waits_for_you"] is False
    assert on_mac["2026-11-27-mac"]["waits_for_you"] is True


async def test_done_handoffs_are_listed_on_demand(hub):
    shown = by_id((await hub.get("/handoffs?include=done")).json()["handoffs"])
    old = shown["2026-11-20-old"]
    assert (old["state"], old["closed"], old["waits_for_you"]) == (
        "canceled",
        "2026-11-21 10:00",
        False,
    )
    assert "canceled" not in old
    assert (await hub.get("/handoffs?space=perso")).json()["handoffs"] == []
    assert (await hub.get("/handoffs/2026-11-20-old")).json()["handoff"]["state"] == "canceled"
    assert_error(await hub.get("/handoffs/nope"), 404, "not_found")


async def test_a_new_handoff_comes_from_this_device_and_never_runs(hub):
    body = {
        "title": "Finish the import",
        "repo": "acme/widgets",
        "branch": "feat/import/csv",
        "goal": "Finish.\n\nWith the tests.",
        "where_it_stands": "",
        "next_steps": "1. Tests",
        "for": "Windows",
        "space": "pro",
    }
    answer = await hub.call("POST", "/handoffs", body, device="mac", **{"Idempotency-Key": "h1"})
    assert answer.status_code == 201, answer.text
    item = answer.json()["handoff"]
    assert (item["from"], item["for"], item["run"], item["editable"], item["scope"]) == (
        "mac",
        "windows",
        None,
        True,
        "read",
    )
    meta, text = parse(hub.github.text(f"{H}2026-11-26-finish-the-import.md"))
    assert meta["from"] == "mac" and meta["for"] == "windows" and meta["space"] == "pro"
    assert "run" not in meta and "signature" not in meta
    assert text == "## Goal\n\nFinish.\n\nWith the tests.\n\n## Next steps\n\n1. Tests"
    phone = await hub.call("POST", "/handoffs", {**body, "title": "Other", "for": None})
    assert phone.json()["handoff"]["from"] == "iphone"
    assert phone.json()["handoff"]["waits_for_you"] is False


async def test_a_new_handoff_keeps_the_scope_and_the_pr_chosen(hub):
    base = {"goal": "g", "next_steps": "n"}
    pushed = await hub.call("POST", "/handoffs", {**base, "title": "Push it", "scope": "push"})
    assert pushed.json()["handoff"]["scope"] == "push"
    pr = "https://github.com/acme/widgets/pull/4"
    review = await hub.call(
        "POST", "/handoffs", {**base, "title": "Review it", "scope": "review", "pr": pr}
    )
    assert review.status_code == 201, review.text
    assert parse(hub.github.text(f"{H}2026-11-26-review-it.md"))[0]["pr"] == pr


@pytest.mark.parametrize(
    ("body", "field"),
    [
        ({"goal": "g", "next_steps": "n"}, "title"),
        ({"title": "t", "next_steps": "n"}, "goal"),
        ({"title": "t", "goal": "g"}, "next_steps"),
        ({"title": "t", "goal": "g", "next_steps": "n", "repo": "widgets"}, "repo"),
        ({"title": "t", "goal": "g", "next_steps": "n", "for": "my pc!"}, "for"),
        ({"title": "t", "goal": "g" * 6001, "next_steps": "n"}, "goal"),
        ({"title": "t", "goal": "g", "next_steps": "sk-ant-" + "a" * 30}, "next_steps"),
        ({"title": "t", "goal": "g", "next_steps": "n", "branch": "ghp_" + "a" * 30}, "branch"),
        ({"title": "t", "goal": "g", "next_steps": "n", "scope": "deploy"}, "scope"),
        ({"title": "t", "goal": "g", "next_steps": "n", "scope": "review"}, "pr"),
        ({"title": "t", "goal": "g", "next_steps": "n", "pr": "https://example.com/x"}, "pr"),
        # No note runs by itself from here: this server holds no signing key.
        ({"title": "t", "goal": "g", "next_steps": "n", "for": "mac", "run": "now"}, "run"),
    ],
)
async def test_a_handoff_form_is_checked(hub, body, field):
    assert_error(await hub.call("POST", "/handoffs", body), 422, "invalid", field)
    assert hub.github.writes() == []


async def test_the_writers_refusals_are_not_answered_as_github_failures(hub, monkeypatch):
    async def taken(*args, **kwargs):
        raise NoFreeName("Could not find a free file name for this note.")

    monkeypatch.setattr(hub.cache.writer, "create", taken)
    body = {"title": "t", "goal": "g", "next_steps": "n"}
    assert_error(await hub.call("POST", "/handoffs", body), 409, "name_taken")
    refused = hub_notes.upstream(HoldsSecret("This looks like it contains a key or token."))
    assert (refused.status, refused.code, refused.field) == (422, "invalid", None)
    assert hub_notes.upstream(NoFrontMatter("x")).status == 422
    assert hub_notes.upstream(ToolError("GitHub unavailable")).status == 502


async def test_an_open_plain_handoff_is_edited_and_a_run_one_is_not(hub):
    body = {"title": "Continue the importer!", "body": "## Goal\n\nNew goal."}
    answer = await hub.call("PUT", "/handoffs/2026-11-26-plain", body)
    assert answer.status_code == 200, answer.text
    assert answer.json()["handoff"]["body"] == "## Goal\n\nNew goal."
    assert parse(hub.github.text(f"{H}2026-11-26-plain.md"))[0]["title"] == "Continue the importer!"
    assert_error(await hub.call("PUT", "/handoffs/2026-11-25-run", body), 409, "runs_by_itself")
    assert_error(
        await hub.call("PUT", "/handoffs/2026-11-26-plain", {"title": "t"}), 422, "invalid", "body"
    )


async def test_done_cancel_and_restore_move_the_note(hub):
    done = (await hub.call("POST", "/handoffs/2026-11-26-plain/done")).json()["handoff"]
    assert (done["state"], done["closed"]) == ("done", "2026-11-26 10:00")
    assert f"{H}done/2026-11-26-plain.md" in hub.github.files
    canceled = (await hub.call("POST", "/handoffs/2026-11-24-phone/cancel")).json()["handoff"]
    assert canceled["state"] == "canceled"
    assert "canceled: yes" in hub.github.text(f"{H}done/2026-11-24-phone.md")
    restored = (await hub.call("POST", "/handoffs/2026-11-24-phone/restore")).json()["handoff"]
    assert (restored["state"], restored["closed"]) == ("open", None)
    meta = parse(hub.github.text(f"{H}2026-11-24-phone.md"))[0]
    assert "closed" not in meta and "canceled" not in meta
    # A move sent again after a lost answer is answered as done, with nothing written.
    writes = len(hub.github.writes())
    again = await hub.call("POST", "/handoffs/2026-11-26-plain/done")
    assert again.status_code == 200 and again.json()["handoff"] == done
    assert len(hub.github.writes()) == writes
    assert_error(await hub.call("POST", "/handoffs/nope/done"), 404, "not_found")
    assert_error(await hub.call("POST", "/handoffs/nope/restore"), 404, "not_found")


async def test_a_reply_to_a_signed_run_leaves_it_unsigned_and_waiting(hub):
    path = f"{H}2026-11-25-run.md"
    text = "Use the main branch\nplease, token ghp_" + "a" * 36
    answer = await hub.call("POST", "/handoffs/2026-11-25-run/reply", {"text": text}, device="mac")
    assert answer.status_code == 200, answer.text
    item = answer.json()["handoff"]
    # The server cannot sign: the run is not queued again, and the signature the reply broke
    # is dropped.
    assert (item["status"], item["waits_for_you"], item["signed"]) == ("needs-you", True, False)
    meta, _ = parse(hub.github.text(path))
    assert meta["status"] == "needs-you" and "signed_by" not in meta and "signature" not in meta
    assert hub.github.text(path).endswith(
        "## Replies\n\n- 2026-11-26 10:00 · mac: Use the main branch please, token [redacted]\n"
    )
    again = await hub.call("POST", "/handoffs/2026-11-25-run/reply", {"text": "And the tests"})
    assert again.json()["handoff"]["status"] == "needs-you"
    assert hub.github.text(path).endswith(
        "[redacted]\n- 2026-11-26 10:00 · iphone: And the tests\n"
    )


@pytest.mark.parametrize("status", [None, "queued", "running"])
async def test_a_run_that_has_not_come_back_takes_no_reply(hub, status):
    path = f"{H}2026-11-25-run.md"
    meta, body = parse(hub.github.text(path))
    if status is None:
        del meta["status"]
    else:
        meta["status"] = status
    hub.github.set(path, note(meta, body))
    await hub.cache.refresh_paths([path])
    answer = await hub.call("POST", "/handoffs/2026-11-25-run/reply", {"text": "x"})
    assert_error(answer, 409, "runs_by_itself")
    assert hub.github.writes() == []
    assert "signature: abc" in hub.github.text(path)


async def test_a_reply_to_a_plain_note_keeps_its_status(hub):
    answer = await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": "OK"})
    assert answer.json()["handoff"]["status"] is None
    assert_error(
        await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": " "}),
        422,
        "invalid",
        "text",
    )
    assert_error(
        await hub.call("POST", "/handoffs/2026-11-20-old/reply", {"text": "x"}), 404, "not_found"
    )


async def test_a_write_over_a_note_holding_a_token_is_refused(hub):
    path = f"{H}2026-11-26-plain.md"
    meta, body = parse(hub.github.text(path))
    hub.github.set(path, note(meta, f"{body}\n\nsk-ant-abcdefgh12"))
    await hub.cache.refresh_paths([path])
    answer = await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": "OK"})
    assert_error(answer, 422, "invalid")
    assert_error(await hub.call("POST", "/handoffs/2026-11-26-plain/done"), 422, "invalid")
    assert hub.github.writes() == []
    assert path in hub.github.files


@pytest.mark.parametrize(
    "line", ["TOKEN_TTL=3600", "change the password: router", "https://example.com/reset?token=abc"]
)
async def test_a_note_with_ordinary_text_can_be_answered_and_closed(hub, line):
    path = f"{H}2026-11-26-plain.md"
    meta, body = parse(hub.github.text(path))
    hub.github.set(path, note(meta, f"{body}\n\n{line}"))
    await hub.cache.refresh_paths([path])
    answer = await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": "OK"})
    assert answer.status_code == 200, answer.text
    assert line in hub.github.text(path)
    assert (await hub.call("POST", "/handoffs/2026-11-26-plain/done")).status_code == 200


async def test_a_reply_sent_again_with_its_key_is_added_once(hub):
    path = f"{H}2026-11-26-plain.md"
    key = {"Idempotency-Key": "reply-1"}
    first = await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": "main"}, **key)
    again = await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": "main"}, **key)
    assert first.status_code == again.status_code == 200
    assert again.headers["Idempotent-Replayed"] == "true"
    assert again.json() == first.json()
    assert hub.github.text(path).count("· iphone: main") == 1
    other = await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": "x"}, **key)
    assert_error(other, 422, "invalid", "Idempotency-Key")


async def test_a_run_note_is_one_for_the_list_and_the_writes_alike(hub):
    """Any run, none included, makes a run note."""
    path = f"{H}2026-11-26-plain.md"
    meta, body = parse(hub.github.text(path))
    hub.github.set(path, note({**meta, "run": "none"}, body))
    await hub.cache.refresh_paths([path])
    item = (await hub.get("/handoffs/2026-11-26-plain")).json()["handoff"]
    assert (item["run"], item["editable"], item["waits_for_you"]) == (None, False, False)
    edit = {"title": "t", "body": "b"}
    assert_error(await hub.call("PUT", "/handoffs/2026-11-26-plain", edit), 409, "runs_by_itself")
    reply = await hub.call("POST", "/handoffs/2026-11-26-plain/reply", {"text": "x"})
    assert_error(reply, 409, "runs_by_itself")


async def test_any_handoff_can_be_deleted(hub):
    for note_id in ("2026-11-25-run", "2026-11-20-old"):
        assert (await hub.call("DELETE", f"/handoffs/{note_id}")).status_code == 204
    assert f"{H}2026-11-25-run.md" not in hub.github.files
    assert f"{H}done/2026-11-20-old.md" not in hub.github.files


async def test_the_routes_this_server_does_not_serve_answer_404(hub):
    for method, path in (
        ("POST", "/handoffs/2026-11-26-plain/launch"),
        ("GET", "/handoff-key"),
        ("POST", "/handoffs/draft"),
    ):
        assert (await hub.call(method, path, {})).status_code in (404, 405)


async def test_a_plain_note_is_copied_for_a_second_repo(hub):
    body = {"repo": "acme/gadgets", "scope": "push"}
    key = {"Idempotency-Key": "c1"}
    answer = await hub.call("POST", "/handoffs/2026-11-26-plain/copy", body, **key)
    assert answer.status_code == 201, answer.text
    copy = answer.json()["handoff"]
    assert copy["id"] != "2026-11-26-plain" and copy["title"] == "Continue the importer (gadgets)"
    assert (copy["repo"], copy["branch"], copy["scope"], copy["signed"], copy["run"]) == (
        "acme/gadgets",
        None,
        "push",
        False,
        None,
    )
    text = hub.github.text(f"{H}{copy['id']}.md")
    assert "## Goal\n\nFinish it." in text
    assert text.endswith(
        "- 2026-11-26 10:00 · iphone: Copy of 2026-11-26-plain for the repo acme/gadgets (one "
        "note per repo): handle only this repo here.\n"
    )
    # Sent again after its answer was lost: one copy only.
    twice = await hub.call("POST", "/handoffs/2026-11-26-plain/copy", body, **key)
    assert twice.json()["handoff"]["id"] == copy["id"]
    # The original is left as it was.
    assert parse(hub.github.text(f"{H}2026-11-26-plain.md"))[0]["repo"] == "acme/widgets"


async def test_a_copy_leaves_the_job_and_the_pull_request_behind(hub):
    path = f"{H}2026-11-26-plain.md"
    meta, body = parse(hub.github.text(path))
    fields = {"for": "nova", "assistant_job": "j001", "status": "failed"}
    fields["pr"] = "https://github.com/acme/widgets/pull/7"
    hub.github.set(path, note({**meta, **fields}, body))
    await hub.cache.refresh_paths([path])
    answer = await hub.call(
        "POST", "/handoffs/2026-11-26-plain/copy", {"repo": "acme/gadgets", "branch": "main"}
    )
    assert answer.status_code == 201, answer.text
    copy = answer.json()["handoff"]
    assert (copy["branch"], copy["for"], copy["status"], copy["assistant_job"]) == (
        "main",
        None,
        None,
        None,
    )
    assert "pr" not in parse(hub.github.text(f"{H}{copy['id']}.md"))[0]


async def test_what_is_never_copied(hub):
    url = "/handoffs/2026-11-26-plain/copy"
    assert_error(await hub.call("POST", url, {}), 422, "invalid", "repo")
    assert_error(await hub.call("POST", url, {"repo": "none"}), 422, "invalid", "repo")
    same = await hub.call("POST", url, {"repo": "acme/widgets", "branch": "feat/import/csv"})
    assert_error(same, 422, "invalid", "repo")
    review = {"repo": "a/b", "scope": "review"}
    assert_error(await hub.call("POST", url, review), 422, "invalid", "scope")
    dotted = await hub.call("POST", url, {"repo": "a/b", "branch": "a..b"})
    assert_error(dotted, 422, "invalid", "branch")
    run = await hub.call("POST", "/handoffs/2026-11-25-run/copy", {"repo": "acme/gadgets"})
    assert_error(run, 409, "not_copyable")
    gone = await hub.call("POST", "/handoffs/2026-11-20-old/copy", {"repo": "acme/gadgets"})
    assert_error(gone, 404, "not_found")
    assert hub.github.writes() == []


async def test_the_repos_list_puts_the_users_github_repos_first(hub):
    assert (await hub.get("/repos")).json()["repos"] == ["acme/widgets"]
    calls = []

    async def reachable():
        calls.append(1)
        return [{"repo": "sam/site"}, {"repo": "Acme/Widgets"}, {"repo": "bad"}]

    hub.app.state.reachable_repos = reachable
    answer = await hub.get("/repos")
    assert answer.status_code == 200, answer.text
    assert answer.json()["repos"] == ["sam/site", "Acme/Widgets"]
    await hub.get("/repos")
    assert len(calls) == 1  # read again only after a while

    async def down():
        raise ToolError("GitHub unavailable")

    hub.app.state.reachable_repos = down
    hub.app.state.reachable_repos_read = None
    assert (await hub.get("/repos")).json()["repos"] == ["acme/widgets"]


def test_a_line_break_inside_a_value_never_makes_a_new_field():
    text = "---\ntitle: foo run: now\nfrom: mac\n\n---\n\nBody.\n"
    for edited in (with_field(text, "closed", "2026-11-26 10:00"), without_field(text, "from")):
        meta, body = parse(edited)
        assert "run" not in meta and meta["title"] == "foo run: now"
        assert body == "Body."
    assert with_field("---\n---\n\nB.\n", "a", "1") == "---\na: 1\n---\n\nB.\n"


def test_a_reply_goes_at_the_end_of_the_replies_section():
    plain = "---\ntitle: x\n---\n\n## Goal\n\nG.\n"
    assert (
        with_reply(plain, "- r1") == "---\ntitle: x\n---\n\n## Goal\n\nG.\n\n## Replies\n\n- r1\n"
    )
    assert with_reply(with_reply(plain, "- r1"), "- r2").endswith("## Replies\n\n- r1\n- r2\n")
    middle = "## Goal\n\nG.\n\n## Replies\n\n- r1\n\n## Run on pc, 2026-11-26 · done\n\nOK\n"
    assert with_reply(middle, "- r2") == (
        "## Goal\n\nG.\n\n## Replies\n\n- r1\n\n- r2\n\n## Run on pc, 2026-11-26 · done\n\nOK\n"
    )


# --- Tasks -------------------------------------------------------------------------------


async def test_tasks_show_their_digest_links_and_assistants(hub):
    body = (await hub.get("/tasks")).json()
    shown = by_id(body["tasks"])
    assert set(shown) == {
        "2026-11-20-briefing",
        "2026-11-20-parcels",
        "2026-11-20-sheet",
        "2026-11-27-once",
        "2026-11-20-max",
    }
    briefing = shown["2026-11-20-briefing"]
    assert briefing["rev"] == hub.rev(f"{T}2026-11-20-briefing.md")
    assert (briefing["agent"], briefing["space"], briefing["state"]) == (
        "assistant",
        "perso",
        "due",
    )
    assert (briefing["digest"], briefing["digest_of"], briefing["folded_into"]) == (True, 1, None)
    assert briefing["next"] == "2026-11-27 08:00" and briefing["on_zone"] is None
    parcels = shown["2026-11-20-parcels"]
    assert (parcels["digest"], parcels["digest_of"], parcels["folded_into"]) == (
        False,
        None,
        "2026-11-20-briefing",
    )
    assert parcels["times"] == ["08:00", "18:00"] and parcels["next"] == "2026-11-26 18:00"
    assert shown["2026-11-20-sheet"]["folded_into"] is None
    # Another assistant's task never joins this one's digest.
    assert (shown["2026-11-20-max"]["agent"], shown["2026-11-20-max"]["folded_into"]) == (
        "max",
        None,
    )
    assert shown["2026-11-27-once"]["state"] == "later"
    with_past = by_id((await hub.get("/tasks?include=past")).json()["tasks"])
    assert with_past["2026-11-01-done"]["state"] == "past"
    assert "notes" in body["sources"]


async def test_a_repeating_task_is_skipped_for_today(hub):
    answer = await hub.call("POST", "/tasks/2026-11-20-briefing/skip")
    assert answer.status_code == 200, answer.text
    task = answer.json()["task"]
    assert (task["done"], task["state"]) == ("2026-11-26", "later")
    # The answer carries the digest links the list shows.
    assert (task["digest"], task["digest_of"], task["folded_into"]) == (True, 1, None)
    parcels = (await hub.call("POST", "/tasks/2026-11-20-parcels/skip")).json()["task"]
    assert parcels["folded_into"] == "2026-11-20-briefing"
    path = f"{T}2026-11-20-briefing.md"
    assert ConfigCrypt.is_encrypted(hub.github.files[path])
    assert "done: 2026-11-26" in hub.github.text(path)
    assert_error(await hub.call("POST", "/tasks/2026-11-27-once/skip"), 422, "invalid")


async def test_a_cancelled_task_moves_to_its_past_folder_still_encrypted(hub):
    task = (await hub.call("POST", "/tasks/2026-11-27-once/cancel")).json()["task"]
    assert (task["state"], task["closed"]) == ("past", "2026-11-26 10:00")
    path = f"{T}past/2026-11-27-once.md"
    assert ConfigCrypt.is_encrypted(hub.github.files[path])
    assert f"{T}2026-11-27-once.md" not in hub.github.files
    max_task = await hub.call("POST", "/tasks/2026-11-20-max/cancel")
    assert max_task.json()["task"]["agent"] == "max"
    assert "max/tasks/past/2026-11-20-max.md" in hub.github.files
    writes = len(hub.github.writes())
    again = await hub.call("POST", "/tasks/2026-11-27-once/cancel")
    assert again.status_code == 200 and again.json()["task"] == task
    assert len(hub.github.writes()) == writes
    assert_error(await hub.call("POST", "/tasks/nope/cancel"), 404, "not_found")


async def test_a_task_moves_between_spaces(hub):
    answer = await hub.call("PUT", "/tasks/2026-11-20-sheet/space", {"space": "pro"})
    assert answer.json()["task"]["space"] == "pro"
    assert "space: pro" in hub.github.text(f"{T}2026-11-20-sheet.md")
    parcels = await hub.call("PUT", "/tasks/2026-11-20-parcels/space", {"space": "perso"})
    assert parcels.json()["task"]["folded_into"] == "2026-11-20-briefing"
    stale = await hub.call(
        "PUT", "/tasks/2026-11-20-parcels/space", {"space": "pro"}, **{"If-Match": '"0000"'}
    )
    current = assert_error(stale, 412, "changed_elsewhere")["current"]
    assert (current["folded_into"], current["space"]) == ("2026-11-20-briefing", "perso")
    pro = (await hub.get("/tasks?space=pro")).json()["tasks"]
    assert [t["id"] for t in pro] == ["2026-11-20-sheet"]
    for body in ({}, {"space": "work"}):
        bad = await hub.call("PUT", "/tasks/2026-11-20-sheet/space", body)
        assert_error(bad, 422, "invalid", "space")
    assert_error(await hub.call("PUT", "/tasks/nope/space", {"space": "pro"}), 404, "not_found")


# --- The writer's conditional writes -----------------------------------------------------


async def test_a_move_whose_old_file_changed_takes_its_copy_back(github):
    async with httpx.AsyncClient(transport=httpx.MockTransport(github.handle)) as http:
        writer = NotesRepo(http, "ghp_test", "me/config", crypt=CRYPT)
        path = f"{R}2026-11-20-call.md"
        current = await writer.get(path)
        assert current == RepoFile(path, github.sha(path), FILES[path], False)
        github.races = 1
        with pytest.raises(StaleFile):
            await writer.move(current, f"{R}past", "moved", "close")
        assert f"{R}past/2026-11-20-call.md" not in github.files
        assert path in github.files
        assert await writer.get("reminders/none.md") is None
        stale = RepoFile(path, "0" * 40, "x", False)
        with pytest.raises(StaleFile):
            await writer.replace(stale, "y", "update")
        with pytest.raises(StaleFile):
            await writer.remove(stale)


async def test_a_big_file_is_read_through_its_blob_and_stays_encrypted(github):
    path = f"{T}2026-11-20-briefing.md"
    github.big.add(path)
    async with httpx.AsyncClient(transport=httpx.MockTransport(github.handle)) as http:
        writer = NotesRepo(http, "ghp_test", "me/config", crypt=CRYPT)
        current = await writer.get(path)
        assert current is not None and current.encrypted and current.text == FILES[path]
        assert github.count("blob") == 1


async def test_every_write_route_checks_if_match_and_the_token(hub):
    stale = {"If-Match": '"0000"'}
    writes = [
        ("PUT", "/handoffs/2026-11-26-plain", {"title": "t", "body": "b"}),
        ("POST", "/handoffs/2026-11-26-plain/done", None),
        ("POST", "/handoffs/2026-11-26-plain/reply", {"text": "x"}),
        ("POST", "/tasks/2026-11-20-briefing/skip", None),
        ("PUT", "/tasks/2026-11-20-sheet/space", {"space": "pro"}),
        ("POST", "/reminders/2026-11-10-closed/restore", None),
    ]
    for method, path, body in writes:
        assert_error(await hub.call(method, path, body, **stale), 412, "changed_elsewhere")
        assert_error(await hub.call(method, path, body, device="uploader"), 403, "forbidden")
    assert hub.github.writes() == []
    assert_error(
        await hub.call("PUT", writes[0][1], writes[0][2], **{"If-Match": '""'}), 400, "bad_request"
    )


async def test_written_items_carry_the_rev_the_cache_got(hub):
    cached = hub.cache.file(f"{R}2026-11-20-call.md")
    assert isinstance(cached, CachedFile) and cached.rev == hub.rev(f"{R}2026-11-20-call.md")


# --- Wiring ------------------------------------------------------------------------------


@pytest.fixture
def env(monkeypatch, tmp_path):
    for name in ("GITHUB_TOKEN", "NOTES_REPO", "ASSISTANT_REMINDERS_REPO"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AGENT_API_TOKEN", "secret-token")
    monkeypatch.setenv("ANTHROPIC_API_KEY", "sk-test")
    monkeypatch.setenv("DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("HUB_ENABLED", "true")
    get_settings.cache_clear()
    yield monkeypatch
    get_settings.cache_clear()


def test_without_a_notes_repository_the_notes_routes_answer_404(env):
    with TestClient(main.app) as client:
        minted = client.post(
            f"{BASE}/pairing-codes",
            json={"kind": "app"},
            headers={"Authorization": "Bearer secret-token"},
        ).json()
        token = client.post(
            f"{BASE}/devices/pair", json={"code": minted["code"], "platform": "ios"}
        ).json()["token"]
        headers = {"Authorization": f"Bearer {token}"}
        for path in ("/reminders", "/handoffs", "/tasks"):
            answer = client.get(f"{BASE}{path}", headers=headers)
            assert answer.status_code == 404
            assert answer.json()["code"] == "not_found"
        features = client.get(f"{BASE}/about").json()["features"]
        assert not {"reminders", "handoffs", "tasks"} & set(features)
