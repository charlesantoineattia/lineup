"""The home sentinel in the Lineup app: rules, alerts and the network's devices (§16)."""

from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI
from test_hub_autonomy import _pair, assert_error
from test_sentinel import NOON, Away, FakeRouter, S, World, device

from intelligent_home_agent.hub import install
from intelligent_home_agent.hub_sentinel import router
from intelligent_home_agent.hub_store import HubStore
from intelligent_home_agent.sentinel import MOTION_AWAY, NEW_DEVICE, Sentinel

BASE = "/hub/v1"


class Client:
    def __init__(self, http: httpx.AsyncClient, token: str, app: FastAPI) -> None:
        self.http, self.token, self.app = http, token, app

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
    app.state.sentinel = None
    token = _pair(store, "app", "ios", None)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as http:
        yield Client(http, token, app)


@pytest.fixture
def watched(hub, tmp_path):
    world, box = World(), FakeRouter(device("AA:00:00:00:00:01", "Sam's phone"))
    sentinel = Sentinel(
        tmp_path / "sentinel.json", "Europe/Paris", router=box, clock=lambda: world.now
    )
    hub.app.state.sentinel = sentinel
    return hub, sentinel, world, box


async def test_the_routes_answer_404_when_the_sentinel_is_off(hub):
    assert_error(await hub.call("GET", "/sentinel"), 404, "not_found")
    assert_error(await hub.call("GET", "/sentinel/devices"), 404, "not_found")


async def test_the_routes_need_a_paired_app(watched):
    hub, *_ = watched
    assert_error(await hub.call("GET", "/sentinel", token="hub_wrong"), 401, "unauthorized")


async def test_the_overview_lists_the_rules_and_the_latest_alerts(watched):
    hub, sentinel, world, box = watched
    await sentinel.check(NEW_DEVICE, world.out)
    box.connected.append(device("BB:00:00:00:00:02", "Tablet", "192.168.1.30"))
    await sentinel.check(NEW_DEVICE, world.out)

    answer = await hub.call("GET", "/sentinel")

    assert answer.status_code == 200, answer.text
    body = answer.json()
    rules = {r["id"]: r for r in body["rules"]}
    assert list(rules) == ["new_device", "motion_away", "batteries"]
    assert rules[NEW_DEVICE] == {
        "id": NEW_DEVICE,
        "title": S.sentinel_rules[NEW_DEVICE],
        "enabled": True,
        "available": True,
        "missing": None,
        "every_seconds": 300,
        "last_check": "2026-12-05T11:00:00Z",
        "last_error": None,
    }
    assert rules[MOTION_AWAY]["available"] is False and rules[MOTION_AWAY]["missing"] == "netatmo"
    assert body["away"] is None
    [alert] = body["alerts"]
    assert alert["rule"] == NEW_DEVICE and alert["at"] == "2026-12-05T11:00:00Z"
    assert "Tablet" in alert["text"]

    again = await hub.call("GET", "/sentinel", **{"If-None-Match": answer.headers["etag"]})
    assert again.status_code == 304


async def test_without_a_router_the_new_device_rule_says_what_it_lacks(hub, tmp_path):
    hub.app.state.sentinel = Sentinel(
        tmp_path / "sentinel.json", "Europe/Paris", presence=Away(), clock=lambda: NOON
    )

    body = (await hub.call("GET", "/sentinel")).json()

    rules = {r["id"]: r for r in body["rules"]}
    assert (rules[NEW_DEVICE]["available"], rules[NEW_DEVICE]["missing"]) == (False, "router")
    assert body["away"] is True
    assert (await hub.call("GET", "/sentinel/devices")).json() == {"devices": []}


async def test_a_rule_is_switched_from_the_app(watched):
    hub, sentinel, *_ = watched
    answer = await hub.call("PATCH", f"/sentinel/rules/{NEW_DEVICE}", {"enabled": False})
    assert answer.status_code == 200
    assert answer.json()["rule"]["enabled"] is False and not sentinel.enabled(NEW_DEVICE)
    assert_error(
        await hub.call("PATCH", f"/sentinel/rules/{NEW_DEVICE}", {"enabled": "off"}),
        422,
        "invalid",
        "enabled",
    )
    unknown = await hub.call("PATCH", "/sentinel/rules/doors", {"enabled": True})
    assert_error(unknown, 404, "not_found")


async def test_the_devices_are_marked_labelled_and_forgotten(watched):
    hub, sentinel, world, box = watched
    await sentinel.check(NEW_DEVICE, world.out)
    box.connected.append(device("BB:00:00:00:00:02", "Tablet", "192.168.1.20"))
    await sentinel.check(NEW_DEVICE, world.out)

    devices = (await hub.call("GET", "/sentinel/devices")).json()["devices"]
    assert [(d["mac"], d["status"]) for d in devices] == [
        ("BB:00:00:00:00:02", "new"),
        ("AA:00:00:00:00:01", "known"),
    ]
    assert devices[0] == {
        "mac": "BB:00:00:00:00:02",
        "name": "Tablet",
        "label": None,
        "connection": "wifi",
        "ip": "192.168.1.20",
        "first_seen": "2026-12-05T11:00:00Z",
        "last_seen": "2026-12-05T11:00:00Z",
        "status": "new",
        "baseline": False,
    }

    path = "/sentinel/devices/bb:00:00:00:00:02"
    answer = await hub.call("PATCH", path, {"status": "flagged", "label": "  Neighbour's\ntablet "})
    assert answer.status_code == 200, answer.text
    assert answer.json()["device"]["status"] == "flagged"
    assert answer.json()["device"]["label"] == "Neighbour's tablet"
    cleared = (await hub.call("PATCH", path, {"label": None})).json()["device"]
    assert cleared["label"] is None and cleared["status"] == "flagged"
    assert_error(await hub.call("PATCH", path, {"status": "new"}), 422, "invalid", "status")
    assert_error(await hub.call("PATCH", path, {}), 422, "invalid", "status")
    assert_error(await hub.call("PATCH", path, {"label": "x" * 61}), 422, "invalid", "label")
    assert_error(
        await hub.call("PATCH", "/sentinel/devices/00:00:00:00:00:00", {"status": "known"}),
        404,
        "not_found",
    )

    assert (await hub.call("DELETE", path)).status_code == 204
    assert (await hub.call("DELETE", path)).status_code == 204
    assert sentinel.device("BB:00:00:00:00:02") is None
    world.now = NOON.replace(hour=12)
    await sentinel.check(NEW_DEVICE, world.out)
    assert len(world.polls) == 2
