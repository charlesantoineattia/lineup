"""The standing approvals in the Lineup app (docs/hub-api.md §17)."""

from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI

from intelligent_home_agent.autonomy import Autonomy
from intelligent_home_agent.hub import install
from intelligent_home_agent.hub_autonomy import router
from intelligent_home_agent.hub_store import HubStore

BASE = "/hub/v1"


def _pair(store: HubStore, kind: str, platform: str, machine: str | None) -> str:
    code = store.mint_code(kind, None, "agent").code
    _, token = store.pair(code, None, platform, machine, None, "iPhone")
    return token


def assert_error(answer, status: int, code: str, field: str | None = None) -> None:
    assert answer.status_code == status, answer.text
    assert answer.json()["code"] == code and answer.json().get("field") == field


INVOICES = {"account": "Personal", "folder": "Invoices", "to_account": "Personal"}


class Client:
    def __init__(self, http: httpx.AsyncClient, token: str, autonomy: Autonomy) -> None:
        self.http, self.token, self.autonomy = http, token, autonomy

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
    app.state.autonomy = Autonomy(tmp_path / "autonomy.json")
    phone = _pair(store, "app", "ios", None)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as http:
        yield Client(http, phone, app.state.autonomy)


async def test_the_app_reads_grants_counts_and_what_can_be_granted(hub):
    hub.autonomy.grant("move_email", INVOICES, "vote")
    hub.autonomy.approved("complete_reminder", {"list": "Groceries"})
    hub.autonomy.approved("flag_email", {"account": "Work"})

    answer = await hub.call("GET", "/autonomy")

    assert answer.status_code == 200, answer.text
    body = answer.json()
    assert body["settings"] == {"enabled": True, "threshold": 3}
    [grant] = body["grants"]
    assert grant | {"id": "", "created_at": ""} == {
        "id": "",
        "tool": "move_email",
        "label": "File an email in one of your folders",
        "pattern": INVOICES,
        "rule": "file an email in “Invoices” (Personal)",
        "source": "vote",
        "created_at": "",
        "uses": 0,
        "last_used_at": None,
    }
    assert [(c["rule"], c["count"], c["asked"]) for c in body["counting"]] == [
        ("tick a reminder of the list “Groceries”", 1, False),
        ("flag an email (Work)", 1, False),
    ]
    assert body["declined"] == []
    assert [e["tool"] for e in body["eligible"]] == [
        "move_email",
        "flag_email",
        "complete_reminder",
    ]
    again = await hub.call("GET", "/autonomy", **{"If-None-Match": answer.headers["etag"]})
    assert again.status_code == 304


async def test_only_a_paired_app_reaches_them(hub):
    assert_error(await hub.call("GET", "/autonomy", token=None), 401, "unauthorized")
    assert_error(await hub.call("GET", "/autonomy", token="hub_wrong"), 401, "unauthorized")


async def test_the_app_grants_an_eligible_write_with_a_pattern_of_its_shape(hub):
    body = {"tool": "move_email", "pattern": {"account": "Personal", "folder": " Invoices "}}
    created = await hub.call("POST", "/autonomy/grants", body, **{"Idempotency-Key": "k1"})
    assert created.status_code == 201, created.text
    grant = created.json()["grant"]
    assert (grant["pattern"], grant["source"]) == (INVOICES, "app")

    replayed = await hub.call("POST", "/autonomy/grants", body, **{"Idempotency-Key": "k1"})
    assert replayed.json() == created.json()
    assert replayed.headers["idempotent-replayed"] == "true"
    same = await hub.call("POST", "/autonomy/grants", body)
    assert same.status_code == 200 and same.json()["grant"]["id"] == grant["id"]
    assert len(hub.autonomy.grants()) == 1


@pytest.mark.parametrize(
    ("body", "field"),
    [
        ({"tool": "save_email_draft", "pattern": {"account": "Personal"}}, "tool"),
        ({"tool": "delete_icloud_file", "pattern": {}}, "tool"),
        ({"tool": "move_email", "pattern": {"account": "Personal"}}, "pattern"),
        ({"tool": "move_email", "pattern": {**INVOICES, "id": "INBOX:1"}}, "pattern"),
        ({"tool": "complete_reminder", "pattern": {"list": ""}}, "pattern"),
        ({"tool": "complete_reminder", "pattern": {"list": 3}}, "pattern"),
        ({"tool": "flag_email", "pattern": "Personal"}, "pattern"),
        ({"tool": "flag_email"}, "pattern"),
    ],
)
async def test_a_grant_outside_the_eligible_writes_is_refused(hub, body, field):
    assert_error(await hub.call("POST", "/autonomy/grants", body), 422, "invalid", field)
    assert hub.autonomy.grants() == []


async def test_the_app_takes_a_grant_back(hub):
    grant = hub.autonomy.grant("move_email", INVOICES, "vote")

    gone = await hub.call("DELETE", f"/autonomy/grants/{grant['id']}")
    again = await hub.call("DELETE", f"/autonomy/grants/{grant['id']}")

    assert gone.status_code == again.status_code == 204
    body = (await hub.call("GET", "/autonomy")).json()
    assert body["grants"] == []
    assert [d["rule"] for d in body["declined"]] == ["file an email in “Invoices” (Personal)"]
    # Granted again from the app: no longer declined.
    await hub.call("POST", "/autonomy/grants", {"tool": "move_email", "pattern": INVOICES})
    assert (await hub.call("GET", "/autonomy")).json()["declined"] == []


async def test_the_settings_turn_grants_off_and_set_the_threshold(hub):
    assert (await hub.call("GET", "/autonomy/settings")).json() == {
        "enabled": True,
        "threshold": 3,
    }
    changed = await hub.call("PUT", "/autonomy/settings", {"enabled": False, "threshold": 5})
    assert changed.json() == {"enabled": False, "threshold": 5}
    hub.autonomy.grant("move_email", INVOICES, "vote")
    assert hub.autonomy.grant_for("move_email", INVOICES) is None
    kept = await hub.call("PUT", "/autonomy/settings", {"enabled": True})
    assert kept.json() == {"enabled": True, "threshold": 5}
    assert hub.autonomy.grant_for("move_email", INVOICES) is not None
    for _ in range(4):
        hub.autonomy.approved("complete_reminder", {"list": "Groceries"})
    assert hub.autonomy.pending_asks() == []
    hub.autonomy.approved("complete_reminder", {"list": "Groceries"})
    assert len(hub.autonomy.pending_asks()) == 1


@pytest.mark.parametrize(
    ("body", "field"),
    [
        ({"threshold": 1}, "threshold"),
        ({"threshold": 11}, "threshold"),
        ({"threshold": 3.0}, "threshold"),
        ({"threshold": True}, "threshold"),
        ({"enabled": "yes"}, "enabled"),
    ],
)
async def test_settings_are_checked(hub, body, field):
    assert_error(await hub.call("PUT", "/autonomy/settings", body), 422, "invalid", field)
    assert hub.autonomy.settings() == {"enabled": True, "threshold": 3}


async def test_without_the_store_the_routes_say_so(hub, tmp_path):
    app = FastAPI()
    install(app)
    app.include_router(router)
    store = HubStore(tmp_path / "other.sqlite")
    app.state.hub = store
    token = _pair(store, "app", "ios", None)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as http:
        off = Client(http, token, hub.autonomy)
        assert_error(await off.call("GET", "/autonomy"), 404, "not_found")
