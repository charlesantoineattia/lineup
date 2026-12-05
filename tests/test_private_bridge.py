"""The private bridge (scripts/private_bridge.py): an MCP server over stdio on the user's
computer, served over HTTP to the agent for the listed sites only."""

from __future__ import annotations

import importlib.util
import json
import sys
import threading
from http.server import ThreadingHTTPServer
from pathlib import Path

import httpx
import pytest

from intelligent_home_agent import main
from intelligent_home_agent.tools.connectors import Connector
from intelligent_home_agent.tools.mcp_client import MCPClient, StaticToken

SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "private_bridge.py"
spec = importlib.util.spec_from_file_location("private_bridge", SCRIPT)
bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bridge)

TOKEN = "t" * 40
SITES = ["shop.example", "example.org"]
# A stdio MCP server: one tool, which says what it was asked; it counts its initializations.
FAKE_SERVER = """
import json, sys
started = 0
for line in sys.stdin:
    message = json.loads(line)
    if "id" not in message:
        continue
    method = message["method"]
    if method == "initialize":
        started += 1
        result = {"protocolVersion": "2025-06-18", "capabilities": {}, "started": started}
    elif method == "tools/list":
        result = {"tools": [{"name": "open", "annotations": {"readOnlyHint": True}}]}
    else:
        text = "opened " + json.dumps(message["params"]["arguments"])
        result = {"content": [{"type": "text", "text": text}], "isError": False}
    print(json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}), flush=True)
"""


@pytest.fixture
def server(tmp_path):
    script = tmp_path / "fake_mcp.py"
    script.write_text(FAKE_SERVER)
    found = bridge.Server([sys.executable, str(script)], SITES)
    yield found
    if found.process is not None:
        found.process.kill()


@pytest.fixture
def address(server):
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), bridge.make_handler(server, TOKEN))
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{httpd.server_address[1]}/mcp"
    httpd.shutdown()


def call(name: str, arguments: dict, request_id: int = 2) -> dict:
    params = {"name": name, "arguments": arguments}
    return {"jsonrpc": "2.0", "id": request_id, "method": "tools/call", "params": params}


def test_sites_are_domain_names_and_cover_their_subdomains():
    assert bridge.parse_sites(" Shop.example, www.example.org ,") == SITES
    for bad in ("", "shop", "https://shop.example", "shop.example/path", "a b.example"):
        with pytest.raises(SystemExit):
            bridge.parse_sites(bad)
    assert bridge.on_sites("www.shop.example", SITES)
    assert bridge.on_sites("shop.example.", SITES)
    assert not bridge.on_sites("evilshop.example", SITES)
    assert not bridge.on_sites("shop.example.evil.test", SITES)


def test_an_address_off_the_listed_sites_is_found_anywhere_in_the_arguments():
    on = {"url": "https://www.shop.example/cart?item=3", "note": "no address here"}
    assert bridge.foreign_address(on, SITES) is None
    nested = {"steps": [{"url": "https://shop.example/"}, {"text": "go to http://evil.test/x"}]}
    assert bridge.foreign_address(nested, SITES) == "http://evil.test/x"
    assert bridge.foreign_address({"url": "file:///etc/passwd"}, SITES) == "file:///etc/passwd"
    assert bridge.foreign_address({"url": "https://shop.example.evil.test/"}, SITES)


def test_a_call_to_another_site_is_refused_before_the_server_sees_it(server):
    answer = server.handle(call("open", {"url": "https://elsewhere.test/"}))
    assert answer["result"]["isError"] is True
    assert "only opens its listed sites" in answer["result"]["content"][0]["text"]
    assert server.process is None


def test_the_server_is_initialized_once_whatever_the_agent_reopens(server):
    first = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}
    assert server.handle(first)["result"]["started"] == 1
    assert server.handle({"jsonrpc": "2.0", "method": "notifications/initialized"}) is None
    again = server.handle({**first, "id": 7})
    assert again["id"] == 7 and again["result"]["started"] == 1
    answer = server.handle(call("open", {"url": "https://shop.example/"}, request_id=8))
    assert answer["result"]["content"][0]["text"] == 'opened {"url": "https://shop.example/"}'


def test_only_the_token_reaches_the_server(address):
    message = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}
    assert httpx.post(address, json=message).status_code == 401
    wrong = {"Authorization": "Bearer " + "x" * 40}
    assert httpx.post(address, json=message, headers=wrong).status_code == 401
    right = {"Authorization": f"Bearer {TOKEN}"}
    assert httpx.post(address, json=message, headers=right).json()["result"]["started"] == 1
    assert httpx.post(address, json=[message], headers=right).status_code == 400
    assert httpx.get(address, headers=right).status_code == 405


def test_the_token_is_long_enough(monkeypatch, tmp_path):
    monkeypatch.delenv("PRIVATE_BRIDGE_TOKEN", raising=False)
    file = tmp_path / "token"
    with pytest.raises(SystemExit):
        bridge.read_token(file)
    file.write_text("short\n")
    with pytest.raises(SystemExit):
        bridge.read_token(file)
    file.write_text(TOKEN + "\n")
    assert bridge.read_token(file) == TOKEN
    monkeypatch.setenv("PRIVATE_BRIDGE_TOKEN", "e" * 30)
    assert bridge.read_token(file) == "e" * 30


async def test_the_agent_reaches_it_as_a_connector(address, ctx):
    async with httpx.AsyncClient() as http:
        client = MCPClient(http, StaticToken(TOKEN), address, "my computer's browser")
        connector = Connector("bridge", client)
        text = await connector.read(
            {"tool": "open", "arguments": {"url": "https://shop.example/"}}, ctx
        )
        assert text == 'opened {"url": "https://shop.example/"}'
        refused = {"tool": "open", "arguments": {"url": "https://elsewhere.test/"}}
        with pytest.raises(Exception, match="only opens its listed sites"):
            await connector.read(refused, ctx)


def test_a_connector_with_a_proxy_gets_a_client_of_its_own(monkeypatch, tmp_path):
    for name in ("ANTHROPIC_API_KEY", "LLM_PROVIDER"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AGENT_API_TOKEN", "secret-token")
    monkeypatch.setenv("LLM_API_KEY", "sk-test")
    monkeypatch.setenv("DATA_DIR", str(tmp_path))
    servers = [
        {"name": "bridge", "url": "http://100.64.0.10:8931/mcp", "token": TOKEN,
         "proxy": "http://tailscale:1055"},
        {"name": "bank", "url": "https://mcp.bank.test/mcp"},
    ]  # fmt: skip
    monkeypatch.setenv("MCP_SERVERS", json.dumps(servers))
    shared = httpx.AsyncClient()
    bridged, bank = main.build_connectors(main.Settings(_env_file=None), shared)
    assert bridged._client._http is not shared
    assert bank._client._http is shared
    monkeypatch.setenv("MCP_SERVERS", json.dumps([{**servers[0], "proxy": "tailscale:1055"}]))
    with pytest.raises(ValueError, match="proxy must start with http"):
        main.Settings(_env_file=None)
