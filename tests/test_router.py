"""The router's tools (tools/router.py) and their first provider, a Livebox (tools/livebox.py):
what is read, what comes back of others' names, and how the box's session is kept."""

import asyncio
import json

import httpx
import pytest
import respx

from lineup_agent import main
from lineup_agent.config import Settings
from lineup_agent.tools.base import ToolError
from lineup_agent.tools.livebox import ACTIVE_DEVICES, ALL_DEVICES, Livebox
from lineup_agent.tools.router import (
    NetworkDevice,
    RouterAccount,
    build_router,
    build_router_tools,
    providers,
)

URL = "http://192.0.2.1"
WS = f"{URL}/ws"
TZ = "Europe/Paris"
ROUTER_TOOLS = {"list_home_network_devices", "who_is_home"}

PHONE = {
    "Key": "AA:BB:CC:00:00:01",
    "PhysAddress": "AA:BB:CC:00:00:01",
    "Name": "Sams-Phone",
    "IPAddress": "192.168.1.50",
    "Active": True,
    "Tags": "lan edev mac physical wifi",
    "InterfaceName": "wl0",
    "OperatingFrequencyBand": "5GHz",
    "LastChanged": "2026-11-13T07:30:00Z",
    "LastConnection": "2026-11-13T17:00:00Z",
}
TV = {
    "Key": "AA:BB:CC:00:00:02",
    "PhysAddress": "AA:BB:CC:00:00:02",
    "Name": "Lounge TV",
    "IPAddress": "192.168.1.51",
    "Active": True,
    "Tags": "lan edev mac physical eth",
    "InterfaceName": "eth1",
    "LastChanged": "2026-11-10T09:00:00Z",
}
GUEST = {
    "Key": "AA:BB:CC:00:00:03",
    "PhysAddress": "AA:BB:CC:00:00:03",
    "Name": "Guest-Tablet",
    "IPAddress": "192.168.1.52",
    "Active": True,
    "Tags": "lan edev wifi",
    "InterfaceName": "wlguest5",
    "OperatingFrequencyBand": "5GHz",
    "LastChanged": "0001-01-01T00:00:00Z",
}
REPEATER = {
    "Key": "AA:BB:CC:00:00:04",
    "PhysAddress": "AA:BB:CC:00:00:04",
    "Name": "Wifi Extender",
    "Active": True,
    "Tags": "lan wifi_bridge eth",
    "DeviceType": "WiFi Bridge",
}
AWAY_PHONE = {
    "Key": "AA:BB:CC:00:00:05",
    "PhysAddress": "AA:BB:CC:00:00:05",
    "Name": "Jo Phone",
    "Active": False,
    "Tags": "lan edev wifi",
    "LastChanged": "2026-11-13T08:15:00Z",
    "LastConnection": "2026-11-13T08:14:00Z",
}


def login_ok(context="ctx-1"):
    return httpx.Response(
        200,
        json={"status": 0, "data": {"contextID": context, "username": "admin"}},
        headers={"Set-Cookie": "ABC123/sessid=s1; path=/"},
    )


def devices_answer(wifi, eth, wrapped=False):
    result = {"status": {"wifi": wifi, "eth": eth}}
    return httpx.Response(200, json={"result": result} if wrapped else result)


def box(*answers):
    """One route for /ws: logins answered by login_ok, calls by the given answers in turn."""
    calls = iter(answers)
    contexts = iter(f"ctx-{n}" for n in range(1, 10))

    def answer(request):
        if json.loads(request.content)["method"] == "createContext":
            return login_ok(next(contexts))
        return next(calls)

    return respx.post(WS).mock(side_effect=answer)


def sent(route):
    return [(json.loads(c.request.content), c.request.headers) for c in route.calls]


def make_livebox(http):
    return Livebox(http, "pw", URL, retry_seconds=0)


def tools(http, presence=None):
    return {t.name: t for t in build_router_tools(make_livebox(http), TZ, presence)}


@respx.mock
async def test_connected_devices_are_listed_with_their_link(ctx):
    route = box(devices_answer([PHONE, GUEST], [TV, REPEATER]))
    async with httpx.AsyncClient() as http:
        result = await tools(http)["list_home_network_devices"].handler({}, ctx)

    assert result["connected"] == 3
    assert result["devices"] == [
        {
            "name": "Guest-Tablet",
            "ip": "192.168.1.52",
            "mac": "AA:BB:CC:00:00:03",
            "connection": "guest_wifi",
            "band": "5GHz",
        },
        {
            "name": "Lounge TV",
            "ip": "192.168.1.51",
            "mac": "AA:BB:CC:00:00:02",
            "connection": "ethernet",
            "connected_since": "2026-11-10T10:00+01:00",
        },
        {
            "name": "Sams-Phone",
            "ip": "192.168.1.50",
            "mac": "AA:BB:CC:00:00:01",
            "connection": "wifi",
            "band": "5GHz",
            "connected_since": "2026-11-13T08:30+01:00",
        },
    ]
    assert ctx.account_read
    (login, login_headers), (call, call_headers) = sent(route)
    assert login["service"] == "sah.Device.Information"
    assert login["method"] == "createContext"
    assert login["parameters"]["username"] == "admin"
    assert login["parameters"]["password"] == "pw"
    assert login_headers["authorization"] == "X-Sah-Login"
    assert call == {
        "service": "Devices",
        "method": "get",
        "parameters": {"expression": ACTIVE_DEVICES},
    }
    assert call_headers["authorization"] == "X-Sah ctx-1"
    assert call_headers["x-context"] == "ctx-1"
    assert call_headers["content-type"] == "application/x-sah-ws-4-call+json"
    assert call_headers["cookie"] == "ABC123/sessid=s1"


@respx.mock
async def test_answers_wrapped_in_result_are_read_too(ctx):
    box(devices_answer([PHONE], [], wrapped=True))
    async with httpx.AsyncClient() as http:
        result = await tools(http)["list_home_network_devices"].handler({}, ctx)

    assert [d["name"] for d in result["devices"]] == ["Sams-Phone"]


@respx.mock
async def test_who_is_home_reads_every_known_device(ctx):
    route = box(devices_answer([PHONE, AWAY_PHONE], [TV]))
    async with httpx.AsyncClient() as http:
        result = await tools(http, ["Sams-Phone", "jo-phone", "Old Phone"])["who_is_home"].handler(
            {}, ctx
        )

    assert result["devices"] == [
        {
            "device": "Sams-Phone",
            "connected": True,
            "connection": "wifi",
            "since": "2026-11-13T08:30+01:00",
        },
        {
            "device": "jo-phone",
            "connected": False,
            "last_seen": "2026-11-13T09:15+01:00",
        },
        {"device": "Old Phone", "known_to_the_router": False},
    ]
    assert ctx.account_read
    assert sent(route)[1][0]["parameters"] == {"expression": ALL_DEVICES}


@respx.mock
async def test_names_given_replace_the_defaults_and_match_by_part_or_mac(ctx):
    box(devices_answer([PHONE, AWAY_PHONE], []))
    async with httpx.AsyncClient() as http:
        result = await tools(http, ["Sams-Phone"])["who_is_home"].handler(
            {"devices": ["phone", "aa:bb:cc:00:00:05"]}, ctx
        )

    first, second = result["devices"]
    assert first["connected"] is True
    assert first["devices_matched"] == 2
    assert second["connected"] is False
    # The router's names, written by each device's owner, never come back.
    assert "Jo" not in str(result)


async def test_who_is_home_without_names_says_how_to_set_them(ctx):
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="ROUTER_PRESENCE_DEVICES"):
            await tools(http)["who_is_home"].handler({}, ctx)


@respx.mock
async def test_an_expired_context_logs_in_again_once(ctx):
    denied = {"errors": [{"error": 13, "description": "Permission denied"}]}
    route = box(httpx.Response(200, json=denied), devices_answer([PHONE], []))
    async with httpx.AsyncClient() as http:
        result = await tools(http)["list_home_network_devices"].handler({}, ctx)

    assert result["connected"] == 1
    methods = [body["method"] for body, _ in sent(route)]
    assert methods == ["createContext", "get", "createContext", "get"]
    assert sent(route)[3][1]["authorization"] == "X-Sah ctx-2"


@respx.mock
async def test_a_401_logs_in_again_and_a_second_refusal_is_an_error(ctx):
    box(httpx.Response(401), httpx.Response(401))
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="even after a new login"):
            await tools(http)["list_home_network_devices"].handler({}, ctx)


@respx.mock
async def test_the_context_is_reused_and_logged_in_once_for_concurrent_calls(ctx):
    route = box(*(devices_answer([PHONE], []) for _ in range(3)))
    async with httpx.AsyncClient() as http:
        livebox = make_livebox(http)
        await asyncio.gather(livebox.devices(active_only=True), livebox.devices(active_only=True))
        await livebox.devices(active_only=False)

    methods = [body["method"] for body, _ in sent(route)]
    assert methods.count("createContext") == 1


@respx.mock
async def test_a_refused_login_names_the_setting(ctx):
    respx.post(WS).mock(
        return_value=httpx.Response(
            200, json={"status": None, "errors": [{"error": 13, "description": "denied"}]}
        )
    )
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="ROUTER_PASSWORD"):
            await tools(http)["list_home_network_devices"].handler({}, ctx)
    assert not ctx.account_read


@respx.mock
async def test_an_unreachable_box_is_a_tool_error_after_one_more_try(ctx):
    route = respx.post(WS).mock(side_effect=httpx.ConnectError("no route"))
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="unreachable"):
            await tools(http)["who_is_home"].handler({"devices": ["x"]}, ctx)
    assert route.call_count == 2


@pytest.mark.parametrize("status", [502, 503, 504])
@respx.mock
async def test_a_gateway_error_is_tried_once_more(ctx, status):
    route = box(httpx.Response(status), devices_answer([PHONE], []))
    async with httpx.AsyncClient() as http:
        result = await tools(http)["list_home_network_devices"].handler({}, ctx)

    assert result["connected"] == 1
    assert [body["method"] for body, _ in sent(route)] == ["createContext", "get", "get"]


@respx.mock
async def test_a_gateway_error_twice_is_a_tool_error(ctx):
    route = box(httpx.Response(502), httpx.Response(502))
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="HTTP 502"):
            await tools(http)["list_home_network_devices"].handler({}, ctx)
    assert route.call_count == 3


@respx.mock
async def test_a_dropped_connection_is_tried_once_more(ctx):
    answers = iter([httpx.ConnectError("proxy restarting"), login_ok(), devices_answer([], [])])

    def answer(request):
        reply = next(answers)
        if isinstance(reply, Exception):
            raise reply
        return reply

    route = respx.post(WS).mock(side_effect=answer)
    async with httpx.AsyncClient() as http:
        result = await tools(http)["list_home_network_devices"].handler({}, ctx)

    assert result["connected"] == 0
    assert route.call_count == 3


@respx.mock
async def test_other_errors_are_not_tried_again(ctx):
    route = box(httpx.Response(500))
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="HTTP 500"):
            await tools(http)["list_home_network_devices"].handler({}, ctx)
    assert route.call_count == 2


async def test_every_tool_only_reads_and_listing_names_taints():
    async with httpx.AsyncClient() as http:
        built = {t.name: t for t in build_router_tools(Livebox(http, "pw"), TZ)}
    assert set(built) == ROUTER_TOOLS
    for tool in built.values():
        assert not tool.needs_clean_turn
        assert not tool.needs_user_request
        assert "Read-only" in tool.description
    assert built["list_home_network_devices"].taints
    assert not built["who_is_home"].taints


class FakeRouter:
    """Any router: what the tools need of it is the list of its devices."""

    admin_url = ""

    async def devices(self, active_only):
        sam = NetworkDevice("AA:BB:CC:00:00:01", "Sams-Phone", connection="wifi")
        gone = NetworkDevice("AA:BB:CC:00:00:02", "Jo Phone", active=False)
        return [sam] if active_only else [sam, gone]


async def test_any_router_gets_the_same_tools(ctx):
    assert build_router_tools(None, TZ) == []
    built = {t.name: t for t in build_router_tools(FakeRouter(), TZ, ["Sams-Phone"])}
    listed = await built["list_home_network_devices"].handler({}, ctx)
    assert listed == {
        "connected": 1,
        "devices": [{"name": "Sams-Phone", "mac": "AA:BB:CC:00:00:01", "connection": "wifi"}],
    }
    home = await built["who_is_home"].handler({"devices": ["Sams-Phone", "Jo Phone"]}, ctx)
    assert home["devices"] == [
        {"device": "Sams-Phone", "connected": True, "connection": "wifi"},
        {"device": "Jo Phone", "connected": False},
    ]


def settings(monkeypatch, tmp_path, **env) -> Settings:
    for key in ("ROUTER_PROVIDER", "ROUTER_URL", "ROUTER_PASSWORD", "ROUTER_PRESENCE_DEVICES"):
        monkeypatch.delenv(key, raising=False)
    monkeypatch.setenv("AGENT_API_TOKEN", "test-token")
    monkeypatch.setenv("LLM_API_KEY", "test-key")
    monkeypatch.setenv("DATA_DIR", str(tmp_path))
    for key, value in env.items():
        monkeypatch.setenv(key, value)
    return Settings(_env_file=None)


def test_the_router_is_off_until_its_provider_and_password_are_set(monkeypatch, tmp_path):
    field = Settings.model_fields["router_provider"].annotation
    assert set(providers()) == set(field.__args__) - {""}
    assert build_router("", None, None) is None

    def names(**env):
        conf = settings(monkeypatch, tmp_path, **env)
        return main.build_registry(conf, ha=None, http=None, llm=None).names() & ROUTER_TOOLS

    assert names() == set()
    assert names(ROUTER_PASSWORD="pw") == set()
    assert names(ROUTER_PROVIDER="livebox") == set()
    assert names(ROUTER_PROVIDER="livebox", ROUTER_PASSWORD="pw") == ROUTER_TOOLS
    with pytest.raises(ValueError):
        settings(monkeypatch, tmp_path, ROUTER_PROVIDER="another-router")
    livebox = build_router("livebox", None, RouterAccount(password="pw"))
    assert isinstance(livebox, Livebox) and livebox.admin_url == "http://192.168.1.1"
    custom = build_router("livebox", None, RouterAccount(password="pw", url=URL + "/"))
    assert custom.admin_url == URL


def test_the_sentinel_watches_new_devices_through_the_router(monkeypatch, tmp_path):
    router = {"ROUTER_PROVIDER": "livebox", "ROUTER_PASSWORD": "pw"}
    reach = {"SENTINEL": "true", "NTFY_URL": "https://ntfy.example.com/topic"}
    conf = settings(monkeypatch, tmp_path, **router, **reach)
    sentinel = main.build_registry(conf, ha=None, http=None, llm=None).sentinel
    assert sentinel is not None and sentinel.available("new_device")
    alone = settings(monkeypatch, tmp_path, **reach)
    assert main.build_registry(alone, ha=None, http=None, llm=None).sentinel is None
