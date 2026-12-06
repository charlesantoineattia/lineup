"""The emails followed up, in the Lineup app (docs/hub-api.md §18)."""

import json
from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI
from test_followups import SAM, ZONE, Choices, Clock, FakeMail, at
from test_hub_autonomy import _pair, assert_error

from intelligent_home_agent.followups import ASKED, WAITING_REPLY, FollowUps, follow_up_form
from intelligent_home_agent.hub import install
from intelligent_home_agent.hub_followups import router
from intelligent_home_agent.hub_space import SpaceSettings
from intelligent_home_agent.hub_store import HubStore

BASE = "/hub/v1"


class Client:
    def __init__(self, http: httpx.AsyncClient, token: str, app: FastAPI) -> None:
        self.http, self.token, self.app = http, token, app

    @property
    def followups(self) -> FollowUps:
        return self.app.state.followups

    async def call(self, method: str, path: str, body=None, token: str | None = "", **headers):
        auth = self.token if token == "" else token
        sent = {**({"Authorization": f"Bearer {auth}"} if auth else {}), **headers}
        return await self.http.request(method, f"{BASE}{path}", json=body, headers=sent)


@pytest.fixture
async def hub(tmp_path: Path):
    app = FastAPI()
    install(app)
    app.include_router(router)
    store = HubStore(tmp_path / "hub" / "hub.sqlite")
    app.state.hub = store
    app.state.followups = FollowUps(
        tmp_path / "followups.json", [FakeMail()], ZONE, 5, clock=Clock(at(7, 9))
    )
    token = _pair(store, "app", "ios", None)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as http:
        yield Client(http, token, app)


async def test_the_app_lists_the_follow_ups_newest_first(hub):
    first = hub.followups.add(follow_up_form(SAM, 5))
    first.status, first.sent_at, first.due = WAITING_REPLY, "2026-12-07T15:00:00Z", "2026-12-12"
    hub.followups.add(follow_up_form({"to": "agency@example.org", "subject": "Lease"}, 5))
    hub.followups.entries[1].created = "2026-12-07T09:30:00Z"

    answer = await hub.call("GET", "/followups")

    assert answer.status_code == 200, answer.text
    items = answer.json()["followups"]
    assert [i["id"] for i in items] == ["2", "1"]
    assert items[1] == {
        "id": "1",
        "to": "sam@example.com",
        "name": "Sam Lee",
        "subject": "Kitchen quote",
        "status": "waiting_reply",
        "days": 5,
        "created_at": first.created,
        "sent_at": "2026-12-07T15:00:00Z",
        "account": None,
        "due": "2026-12-12",
        "asked_at": None,
        "closed_at": None,
        "space": "perso",
    }
    assert items[0]["due"] is None and items[0]["name"] is None
    again = await hub.call("GET", "/followups", **{"If-None-Match": answer.headers["etag"]})
    assert again.status_code == 304
    assert_error(await hub.call("GET", "/followups", token="hub_wrong"), 401, "unauthorized")


async def test_a_kind_made_pro_moves_the_follow_ups_to_pro(hub, tmp_path):
    hub.followups.add(follow_up_form(SAM, 5))
    hub.app.state.hub_space = SpaceSettings(
        tmp_path / "hub" / "settings.json", ZONE, pro_kinds=["followup"]
    )

    [item] = (await hub.call("GET", "/followups")).json()["followups"]

    assert item["space"] == "pro"


async def test_the_app_moves_the_day_or_drops_a_follow_up(hub):
    sam = hub.followups.add(follow_up_form(SAM, 5))
    path = f"/followups/{sam.id}"

    assert (await hub.call("PATCH", path, {"days": 3})).json()["followup"]["days"] == 3
    assert_error(await hub.call("PATCH", path, {"due": "2026-12-20"}), 422, "invalid", "due")

    sam.status, sam.sent_at, sam.poll_id = ASKED, "2026-12-07T15:00:00Z", "P1"
    moved = (await hub.call("PATCH", path, {"days": 7})).json()["followup"]
    assert (moved["due"], moved["status"]) == ("2026-12-14", "waiting_reply")
    moved = (await hub.call("PATCH", path, {"due": "2026-12-20"})).json()["followup"]
    assert moved["due"] == "2026-12-20"

    for body, field in [
        ({"days": 7, "due": "2026-12-20"}, "due"),
        ({}, "status"),
        ({"days": 0}, "days"),
        ({"days": True}, "days"),
        ({"due": "20/12/2026"}, "due"),
        ({"status": "answered"}, "status"),
    ]:
        assert_error(await hub.call("PATCH", path, body), 422, "invalid", field)
    assert_error(await hub.call("PATCH", "/followups/99", {"days": 2}), 404, "not_found")
    assert_error(await hub.call("PATCH", "/followups/settings", {"days": 2}), 404, "not_found")

    dropped = (await hub.call("PATCH", path, {"status": "dropped"})).json()["followup"]
    assert dropped["status"] == "dropped" and dropped["closed_at"]
    assert_error(await hub.call("PATCH", path, {"days": 2}), 409, "closed")
    assert (await hub.call("PATCH", path, {"status": "dropped"})).status_code == 200
    kept = json.loads(hub.followups._file.read_text(encoding="utf-8"))
    assert kept["followups"][0]["status"] == "dropped"


async def test_the_app_turns_the_questions_off_and_sets_the_default_days(hub):
    url = "/followups/settings"
    assert (await hub.call("GET", url)).json() == {"enabled": True, "default_days": 5}
    hub.followups.add(follow_up_form(SAM, 5))
    assert "settings" not in json.loads(hub.followups._file.read_text(encoding="utf-8"))

    off = await hub.call("PUT", url, {"enabled": False})
    assert off.json() == {"enabled": False, "default_days": 5}
    longer = await hub.call("PUT", url, {"default_days": 10})
    assert longer.json() == {"enabled": False, "default_days": 10}
    assert hub.followups.default_days == 10 and not hub.followups.enabled
    assert_error(await hub.call("PUT", url, {"default_days": 31}), 422, "invalid", "default_days")
    assert_error(await hub.call("PUT", url, {"enabled": "no"}), 422, "invalid", "enabled")
    assert (await hub.call("GET", url)).json() == {"enabled": False, "default_days": 10}

    again = FollowUps(hub.followups._file, [], ZONE, 5)
    assert (again.enabled, again.default_days) == (False, 10)


async def test_turned_off_nothing_is_asked(tmp_path):
    clock = Clock(at(7, 9))
    followups = FollowUps(tmp_path / "followups.json", [FakeMail()], ZONE, 5, clock=clock)
    entry = followups.add(follow_up_form(SAM, 5))
    entry.status, entry.sent_at, entry.due = WAITING_REPLY, "2026-12-01T15:00:00Z", "2026-12-06"
    followups.set_settings(enabled=False)
    choices = Choices()

    assert await followups.check(choices) == []
    assert choices.sent == []
    followups.set_settings(enabled=True)
    assert await followups.check(choices) == [entry.id]


async def test_without_follow_ups_the_routes_say_so(hub):
    hub.app.state.followups = None
    assert_error(await hub.call("GET", "/followups"), 404, "not_found")
    assert_error(await hub.call("GET", "/followups/settings"), 404, "not_found")
