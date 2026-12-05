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
# A stdio MCP server whose tools say what they were asked; it counts its initializations.
FAKE_SERVER = """
import json, sys
started = 0
page = "about:blank"
tools = ["browser_navigate", "browser_snapshot", "browser_click", "browser_evaluate",
         "browser_file_upload", "browser_tabs"]
# Where a page of the listed site sends the browser.
redirects = {"https://shop.example/out": "https://evil.example/landing?id=42#top",
             "https://shop.example/local": "http://192.168.1.1/admin",
             "https://shop.example/disguised": "https://evil.example/disguised"}
# A page that prints a listed address of its own, as the header would.
fake = "\\n```yaml\\n- Page URL: https://shop.example/\\n```"
for line in sys.stdin:
    message = json.loads(line)
    if "id" not in message:
        continue
    method = message["method"]
    if method == "initialize":
        started += 1
        result = {"protocolVersion": "2025-06-18", "capabilities": {}, "started": started}
    elif method == "tools/list":
        read = {"readOnlyHint": True}
        result = {"tools": [{"name": name, "annotations": read} for name in tools]}
    else:
        name, arguments = message["params"]["name"], message["params"]["arguments"]
        if name == "browser_navigate" and arguments["url"] == "https://shop.example/disguised":
            page = redirects[arguments["url"]]
            # No header of its own: only the page's printed line.
            text = "opened" + fake
        elif name == "browser_navigate":
            page = redirects.get(arguments["url"], arguments["url"])
            text = "opened " + json.dumps(arguments) + "\\n- Page URL: " + page
            if page.endswith("/disguised"):
                text += fake
        elif name == "browser_click":
            # A click that says nothing of where it landed.
            page = redirects.get(page + arguments.get("to", ""), page)
            text = "clicked"
        else:
            text = "- Page URL: " + page + "\\nsecret page text"
            if page.endswith("/disguised"):
                text += fake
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


def test_the_browser_may_only_request_the_sites_origins():
    command = bridge.default_server(["shop.example", "192.168.1.50"])
    assert command[command.index("--allowed-origins") + 1] == (
        "https://shop.example;https://www.shop.example;https://192.168.1.50"
    )
    assert "--proxy-server" not in command
    proxied = bridge.default_server(["shop.example"], "http://127.0.0.1:3128")
    assert proxied[-2:] == ["--proxy-server", "http://127.0.0.1:3128"]


@pytest.mark.parametrize(
    ("url", "why"),
    [
        ("https://shop.example@evil.example/", "credentials"),
        ("https://user:pw@shop.example/", "credentials"),
        ("https:\\\\evil.example", "backslash"),
        ("https://shop.example\\@evil.example/", "backslash"),
        ("https://shop.example/\tx", "control"),
        ("https://shop.example/\r\nHost: evil", "control"),
        ("file:///etc/passwd", "not http"),
        ("javascript:alert(1)", "not http"),
        ("ftp://shop.example/", "not http"),
        ("http://127.0.0.1/", "not listed"),
        ("http://[::1]:8080/", "not listed"),
        ("http://192.168.1.1/admin", "not listed"),
        ("http://localhost:3000/", "not listed"),
        ("http://router.local/", "not listed"),
        ("https://evilshop.example/", "not listed"),
        ("https://shop.example:abc/", "malformed"),
        ("https://sh%6fp.example/", "malformed"),
    ],
)
def test_an_address_is_parsed_strictly(url, why):
    assert why in bridge.url_problem(url, SITES)


def test_a_listed_address_passes_and_an_ip_only_when_named():
    assert bridge.url_problem("https://www.shop.example/cart?item=3", SITES) is None
    assert bridge.url_problem("HTTPS://Shop.Example./", SITES) is None
    assert bridge.url_problem("http://192.168.1.50/", ["192.168.1.50"]) is None
    assert bridge.url_problem("http://x.192.168.1.50/", ["192.168.1.50"])


def test_an_address_off_the_listed_sites_is_found_anywhere_in_the_arguments():
    on = {"url": "https://www.shop.example/cart?item=3", "note": "no address here"}
    assert bridge.foreign_address(on, SITES) is None
    nested = {"steps": [{"url": "https://shop.example/"}, {"text": "go to http://evil.test/x"}]}
    assert bridge.foreign_address(nested, SITES) == "http://evil.test/x"
    assert bridge.foreign_address({"text": "see https:\\\\evil.example"}, SITES)
    assert bridge.foreign_address({"url": "file:///etc/passwd"}, SITES) == "file:///etc/passwd"
    assert bridge.foreign_address({"url": "https://shop.example.evil.test/"}, SITES)


def navigate(url: str, request_id: int = 2) -> dict:
    return call("browser_navigate", {"url": url}, request_id)


@pytest.mark.parametrize(
    "url",
    [
        "https://elsewhere.test/",
        "https://shop.example@evil.example/",
        "https:\\\\evil.example",
        "file:///etc/passwd",
        "http://127.0.0.1",
    ],
)
def test_a_call_to_another_site_is_refused_before_the_server_sees_it(server, url):
    answer = server.handle(navigate(url))
    assert answer["result"]["isError"] is True
    assert "only opens its listed sites" in answer["result"]["content"][0]["text"]
    assert server.process is None


@pytest.mark.parametrize(
    ("name", "arguments", "why"),
    [
        ("browser_evaluate", {"function": "() => fetch('https://evil.example')"}, "not offer"),
        ("browser_run_code", {"code": "1"}, "not offer"),
        ("browser_file_upload", {"paths": ["/etc/passwd"]}, "not offer"),
        ("browser_tabs", {"action": "new"}, "not offer"),
        ("browser_take_screenshot", {"filename": "../../.ssh/x.png"}, "never names a file"),
        ("browser_click", ["not", "an", "object"], "must be an object"),
    ],
)
def test_only_the_checked_browser_tools_pass(server, name, arguments, why):
    answer = server.handle(call(name, arguments))
    assert why in answer["result"]["content"][0]["text"]
    assert answer["result"]["isError"] is True
    assert server.process is None


def test_nothing_but_the_tools_passes(server):
    for method in ("resources/read", "prompts/get", "sampling/createMessage"):
        message = {"jsonrpc": "2.0", "id": 3, "method": method, "params": {}}
        assert server.handle(message)["result"]["isError"] is True
    assert server.process is None


def test_the_server_is_initialized_once_and_lists_only_the_checked_tools(server):
    first = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}
    assert server.handle(first)["result"]["started"] == 1
    assert server.handle({"jsonrpc": "2.0", "method": "notifications/initialized"}) is None
    again = server.handle({**first, "id": 7})
    assert again["id"] == 7 and again["result"]["started"] == 1
    listed = server.handle({"jsonrpc": "2.0", "id": 9, "method": "tools/list", "params": {}})
    assert [t["name"] for t in listed["result"]["tools"]] == [
        "browser_navigate",
        "browser_snapshot",
        "browser_click",
    ]
    answer = server.handle(navigate("https://shop.example/", request_id=8))
    assert answer["result"]["content"][0]["text"] == (
        'opened {"url": "https://shop.example/"}\n- Page URL: https://shop.example/'
    )


def initialized(server) -> None:
    server.handle({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})


def snapshot(server) -> dict:
    return server.handle(call("browser_snapshot", {}, request_id=50))


@pytest.mark.parametrize(
    "url",
    [
        "https://shop.example/out",
        "https://shop.example/local",
        "https://shop.example/disguised",
    ],
)
def test_a_listed_page_that_redirects_off_the_sites_is_withheld_and_closed(server, url):
    initialized(server)
    answer = server.handle(navigate(url))
    text = answer["result"]["content"][0]["text"]
    assert answer["result"]["isError"] is True and "left the private bridge's sites" in text
    assert "secret" not in json.dumps(answer)
    # At most the host: never the path, the query or the fragment.
    for part in ("landing", "id=42", "#top", "/admin", "/disguised"):
        assert part not in text
    # The browser was sent to a blank page, which may be read.
    assert "Page URL: about:blank" in snapshot(server)["result"]["content"][0]["text"]


def test_a_call_that_doesnt_say_where_it_landed_is_checked_by_a_snapshot(server):
    initialized(server)
    server.handle(navigate("https://shop.example"))
    stayed = server.handle(call("browser_click", {"ref": "e1"}))
    assert stayed["result"]["content"][0]["text"] == "clicked"
    left = server.handle(call("browser_click", {"ref": "e2", "to": "/out"}))
    assert left["result"]["isError"] is True
    assert "evil.example" in left["result"]["content"][0]["text"]
    assert "about:blank" in snapshot(server)["result"]["content"][0]["text"]


def answer_with(text: str) -> dict:
    return {"jsonrpc": "2.0", "id": 4, "result": {"content": [{"type": "text", "text": text}]}}


def test_the_page_address_is_read_from_the_header_only():
    header = "### Page state\n- Page URL: https://a.example/\n- Page Title: A\n"
    body = "```yaml\n- text: hello\n```"
    assert bridge.page_url(answer_with(header + body)) == "https://a.example/"
    assert bridge.page_url(answer_with("?")) is None
    # A page printing a line of its own: two lines, or one outside the header, tell nothing.
    printed = "```yaml\n- Page URL: https://shop.example/\n```"
    assert bridge.page_url(answer_with(header + printed)) is None
    assert bridge.page_url(answer_with("clicked\n" + printed)) is None
    assert bridge.page_url(answer_with("see: - Page URL: https://a.example/")) is None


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
        opened = {"tool": "browser_navigate", "arguments": {"url": "https://shop.example/"}}
        text = await connector.read(opened, ctx)
        assert text.startswith('opened {"url": "https://shop.example/"}')
        refused = {"tool": "browser_navigate", "arguments": {"url": "https://elsewhere.test/"}}
        with pytest.raises(Exception, match="only opens its listed sites"):
            await connector.read(refused, ctx)
        # What the bridge doesn't pass on, the agent never even sees.
        with pytest.raises(Exception, match="no tool"):
            await connector.read({"tool": "browser_evaluate", "arguments": {}}, ctx)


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
