"""The optional services of a Compose-only deploy, from the agent's side
(service_switches.py, hub_features.py, browser_door.py, hub_whatsapp.py): the app's switch
asks the warden, the agent starts again on the settings it writes, the browser's page opens
only from a link the agent gave, and WhatsApp is linked from the app's QR code."""

import asyncio
import json

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from lineup_agent import main
from lineup_agent.browser_door import COOKIE, BrowserDoor
from lineup_agent.config import get_settings
from lineup_agent.service_switches import ServiceSwitches, open_switches, watch_settings
from tests.test_hub_features import _app, features
from tests.test_hub_guides import AGENT_TOKEN, BASE

WAHA = "http://waha:3000"


@pytest.fixture
def hub_env(monkeypatch, tmp_path):
    for name in ("GITHUB_TOKEN", "ANTHROPIC_API_KEY", "NTFY_URL", "HA_TOKEN", "NOTES_REPO"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AGENT_API_TOKEN", AGENT_TOKEN)
    monkeypatch.setenv("LLM_API_KEY", "sk-test")
    monkeypatch.setenv("DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("HUB_ENABLED", "true")
    monkeypatch.setenv("HUB_DIR", str(tmp_path / "hub"))
    monkeypatch.setenv("GUIDES_ENABLED", "false")
    get_settings.cache_clear()
    yield tmp_path
    get_settings.cache_clear()


def _status(folder, on, available=("whatsapp", "browser")):
    (folder / "services.json").write_text(json.dumps({"on": on, "available": list(available)}))


# --- Asking the warden ----------------------------------------------------------------------


def test_an_ask_is_one_whole_file_named_after_the_service(tmp_path):
    switches = ServiceSwitches(tmp_path / "switches", tmp_path / "services.json")
    switches.ask("whatsapp", True)
    switches.ask("browser", False)
    assert sorted(p.name for p in (tmp_path / "switches").iterdir()) == ["browser", "whatsapp"]
    assert (tmp_path / "switches" / "whatsapp").read_text() == "on\n"
    assert (tmp_path / "switches" / "browser").read_text() == "off\n"


def test_the_wardens_answer_is_read_safely(tmp_path):
    switches = ServiceSwitches(tmp_path, tmp_path / "services.json")
    assert switches.status() == {"on": [], "available": []}
    (tmp_path / "services.json").write_text("not json")
    assert not switches.is_on("whatsapp")
    (tmp_path / "services.json").write_text(json.dumps({"on": ["whatsapp", 3], "available": []}))
    assert switches.is_on("whatsapp") and not switches.available("whatsapp")


def test_switches_only_where_a_warden_runs_them(tmp_path):
    assert open_switches(None) is None
    env = tmp_path / "config" / ".env"
    env.parent.mkdir()
    switches = open_switches(str(tmp_path / "switches"), env)
    assert switches.status_file == tmp_path / "config" / "services.json"


def test_the_agent_starts_again_when_the_warden_changes_its_settings(tmp_path):
    env = tmp_path / ".env"
    env.write_text("A=1\n")
    stopped: list[bool] = []

    async def run():
        task = asyncio.create_task(watch_settings(env, every=0.01, stop=lambda: stopped.append(1)))
        await asyncio.sleep(0.05)
        assert not stopped  # unchanged: it keeps running
        env.write_text("A=1\nWAHA_URL=http://waha:3000\n")
        await asyncio.wait_for(task, 2)

    asyncio.run(run())
    assert stopped == [1]


# --- The app's switch on this deploy ----------------------------------------------------------


@pytest.fixture
def deploy(hub_env, monkeypatch, tmp_path):
    """The agent as deploy/hostinger.yml runs it: its settings folder is the working one."""
    config = tmp_path / "config"
    config.mkdir()
    monkeypatch.chdir(config)
    monkeypatch.setenv("SERVICE_SWITCHES_DIR", str(tmp_path / "switches"))
    for name in ("WAHA_URL", "WAHA_API_KEY", "WHATSAPP_CHAT_ID", "BROWSER_CDP_HOST"):
        monkeypatch.delenv(name, raising=False)
    get_settings.cache_clear()
    return config


def test_the_switch_asks_the_warden_and_says_a_restart_is_coming(deploy, tmp_path):
    _status(deploy, [])
    with TestClient(main.app) as client:
        app = _app(client)
        listed = features(app)
        assert listed["whatsapp"]["switchable"] and not listed["whatsapp"]["on"]
        answer = app.put(f"{BASE}/features/whatsapp", json={"on": True})
        assert answer.status_code == 200, answer.text
        shown = answer.json()["feature"]
        assert shown["on"] and shown["restart_needed"] and not shown["served"]
        assert (tmp_path / "switches" / "whatsapp").read_text() == "on\n"
        # Until the agent starts again, the list says what was asked.
        assert features(app)["whatsapp"]["on"]


def test_a_service_the_warden_runs_is_on_and_served_after_the_restart(deploy, monkeypatch):
    _status(deploy, ["whatsapp"])
    monkeypatch.setenv("WAHA_URL", WAHA)
    monkeypatch.setenv("WAHA_API_KEY", "k" * 64)
    get_settings.cache_clear()
    with TestClient(main.app) as client:
        app = _app(client)
        shown = features(app)["whatsapp"]
        assert shown["on"] and shown["served"] and not shown["restart_needed"]
        answer = app.put(f"{BASE}/features/whatsapp", json={"on": False})
        assert answer.json()["feature"]["restart_needed"]


def test_a_service_this_image_cannot_run_is_not_offered(deploy, tmp_path):
    _status(deploy, [], available=("whatsapp",))
    with TestClient(main.app) as client:
        app = _app(client)
        assert not features(app)["browser"]["switchable"]
        answer = app.put(f"{BASE}/features/browser", json={"on": True})
        assert answer.status_code == 409
    assert not (tmp_path / "switches" / "browser").exists()


def test_elsewhere_the_switch_stays_what_it_was(hub_env, tmp_path):
    with TestClient(main.app) as client:
        app = _app(client)
        app.put(f"{BASE}/features/whatsapp", json={"on": True})
    assert not (tmp_path / "switches").exists()


# --- The browser's door -------------------------------------------------------------------------


class Clock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


def test_a_link_opens_the_door_once_for_one_browser():
    clock = Clock()
    door = BrowserDoor("https://203.0.113.5:8443/", clock)
    link = door.link()
    assert link.startswith("https://203.0.113.5:8443/browser-door/open?code=")
    code = link.split("code=")[1]
    session = door.open(code)
    assert session and door.allows(session)
    assert door.open(code) is None  # spent
    assert not door.allows("forged") and not door.allows(None) and not door.allows("")
    clock.now += 12 * 3600 + 1
    assert not door.allows(session)


def test_a_link_left_unused_dies():
    clock = Clock()
    door = BrowserDoor("https://203.0.113.5:8443", clock)
    code = door.link().split("code=")[1]
    clock.now += 601
    assert door.open(code) is None
    assert door.open("") is None


def test_the_door_keeps_a_bounded_number_of_codes_and_sessions():
    door = BrowserDoor("https://203.0.113.5:8443", Clock())
    codes = [door.link().split("code=")[1] for _ in range(25)]
    assert door.open(codes[0]) is None  # the oldest went
    assert door.open(codes[-1])


def test_the_gate_lets_through_only_a_browser_the_door_opened(hub_env, monkeypatch):
    monkeypatch.setenv("BROWSER_DOOR", "true")
    monkeypatch.setenv("BROWSER_PUBLIC_URL", "https://203.0.113.5:8443")
    get_settings.cache_clear()
    with TestClient(main.app, base_url="https://203.0.113.5:8443") as client:
        door = client.app.state.agent.tools.browser_door
        assert client.get("/browser-door/check").status_code == 401
        client.cookies.set(COOKIE, "forged")
        assert client.get("/browser-door/check").status_code == 401
        client.cookies.clear()
        code = door.link().split("code=")[1]
        opened = client.get(f"/browser-door/open?code={code}", follow_redirects=False)
        assert opened.status_code == 303 and opened.headers["location"] == "/"
        cookie = opened.headers["set-cookie"]
        for part in ("HttpOnly", "Secure", "SameSite=lax", "Path=/", "Max-Age=43200"):
            assert part.lower() in cookie.lower()
        assert client.get("/browser-door/check").status_code == 204
        again = client.get(f"/browser-door/open?code={code}", follow_redirects=False)
        assert again.status_code == 403


def test_the_browser_tool_is_told_where_to_send_the_user_not_a_link(hub_env, monkeypatch):
    monkeypatch.setenv("BROWSER_CDP_HOST", "browser")
    monkeypatch.setenv("BROWSER_PUBLIC_URL", "https://203.0.113.5:8443")
    monkeypatch.setattr(main, "browser_available", lambda: True)
    get_settings.cache_clear()
    door = BrowserDoor("https://203.0.113.5:8443")
    remote = main.build_browser(get_settings(), httpx.AsyncClient(), door)
    assert remote.door and "login_link" not in remote.login_way()
    assert not door._codes  # nothing minted for the model
    plain = main.build_browser(get_settings(), httpx.AsyncClient())
    assert plain.login_way() == {"login_link": "https://203.0.113.5:8443"}


def test_the_app_asks_for_a_door_link(hub_env, monkeypatch):
    monkeypatch.setenv("BROWSER_DOOR", "true")
    monkeypatch.setenv("BROWSER_PUBLIC_URL", "https://203.0.113.5:8443")
    get_settings.cache_clear()
    with TestClient(main.app) as client:
        assert client.post(f"{BASE}/browser/door").status_code == 401  # a paired app only
        answer = _app(client).post(f"{BASE}/browser/door")
        assert answer.status_code == 200, answer.text
        link = answer.json()["link"]
        assert link.startswith("https://203.0.113.5:8443/browser-door/open?code=")
        door = client.app.state.agent.tools.browser_door
        assert door.open(link.split("code=")[1])


def test_without_the_door_nothing_gets_through(hub_env):
    with TestClient(main.app) as client:
        assert client.get("/browser-door/check").status_code == 401
        assert client.get("/browser-door/open?code=x").status_code == 403
        assert _app(client).post(f"{BASE}/browser/door").status_code == 404


# --- WhatsApp linked from the app ---------------------------------------------------------------


@pytest.fixture
def waha(hub_env, monkeypatch):
    monkeypatch.setenv("WAHA_URL", WAHA)
    monkeypatch.setenv("WAHA_API_KEY", "k" * 64)
    monkeypatch.delenv("WHATSAPP_CHAT_ID", raising=False)
    get_settings.cache_clear()


@respx.mock
def test_the_app_shows_the_qr_code_and_the_session_starts_by_itself(waha):
    respx.get(f"{WAHA}/api/sessions/default").mock(return_value=httpx.Response(404))
    made = respx.post(f"{WAHA}/api/sessions").mock(
        return_value=httpx.Response(201, json={"name": "default", "status": "SCAN_QR_CODE"})
    )
    respx.get(f"{WAHA}/api/default/auth/qr").mock(
        return_value=httpx.Response(200, json={"mimetype": "image/png", "data": "iVBORw0KGgo="})
    )
    with TestClient(main.app) as client:
        answer = _app(client).get(f"{BASE}/whatsapp/link")
    assert answer.status_code == 200, answer.text
    assert answer.json() == {
        "state": "scan",
        "qr": "data:image/png;base64,iVBORw0KGgo=",
        "chat": False,
    }
    assert json.loads(made.calls[0].request.content) == {"name": "default", "start": True}
    assert made.calls[0].request.headers["X-Api-Key"] == "k" * 64


@respx.mock
def test_a_linked_number_shows_no_code(waha):
    respx.get(f"{WAHA}/api/sessions/default").mock(
        return_value=httpx.Response(200, json={"status": "WORKING"})
    )
    with TestClient(main.app) as client:
        answer = _app(client).get(f"{BASE}/whatsapp/link")
    assert answer.json() == {"state": "linked", "qr": None, "chat": False}


@respx.mock
def test_a_gateway_down_says_so(waha):
    respx.get(f"{WAHA}/api/sessions/default").mock(side_effect=httpx.ConnectError("down"))
    with TestClient(main.app) as client:
        app = _app(client)
        assert app.get(f"{BASE}/whatsapp/link").status_code == 503
        # Only for a paired app.
        assert client.get(f"{BASE}/whatsapp/link", headers={"Authorization": ""}).status_code == 401


def test_whatsapp_off_has_no_link(hub_env):
    with TestClient(main.app) as client:
        assert _app(client).get(f"{BASE}/whatsapp/link").status_code == 404
