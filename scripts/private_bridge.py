"""The private bridge: an MCP server on your own computer, reachable by the agent over your
tailnet, for the sites that block servers (docs/private-bridge.md).

Some sites' bot protection lets a person's own computer through and keeps refusing a
server, whatever browser it runs. This bridge runs, on that computer, an MCP server that
speaks over stdio (by default Playwright's, which drives a browser there with a profile of
its own) and serves it as MCP over HTTP (JSON answers, no session) to the agent: on one
address only (the computer's tailnet address), to a bearer token only, and only for the
sites you list. Four layers keep it to those sites: the browser is started allowed to
request their origins only; only the browser tools whose arguments can be checked whole
are passed on (no evaluate, no code, no files); every call's addresses are parsed
strictly and refused unless on a listed site, before the browser sees them; and after
every call, a page that ended off the sites is withheld and closed.

    python3 scripts/private_bridge.py --host 100.64.0.10 --sites shop.example,example.org
    python3 scripts/private_bridge.py --host 100.64.0.10 --sites shop.example \\
        --tools search,cart -- npx -y some-mcp

The token is read from PRIVATE_BRIDGE_TOKEN or the file the setup script writes
(~/.config/intelligent-home-agent/private-bridge-token). Standard library only: it runs
with the computer's own python3, no install. macOS, Linux and Windows.
"""

from __future__ import annotations

import argparse
import hmac
import ipaddress
import json
import os
import re
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

# Named before the project was called Lineup; kept, so a computer set up then keeps its
# token, browser profile and service.
CONFIG_DIR = Path.home() / ".config" / "intelligent-home-agent"
TOKEN_FILE = CONFIG_DIR / "private-bridge-token"
PROFILE_DIR = CONFIG_DIR / "private-bridge-browser"
PORT = 8931
# A first call opens the browser and may wait for the user to pass a check or log in there.
ANSWER_SECONDS = 120
MAX_BODY = 1_000_000
MIN_TOKEN_CHARS = 24
# Playwright MCP's tools whose arguments can be checked whole: no evaluate or code, no file
# upload or download, no new tab, nothing that reads or writes this computer's files.
BROWSER_TOOLS = (
    "browser_navigate",
    "browser_navigate_back",
    "browser_navigate_forward",
    "browser_snapshot",
    "browser_click",
    "browser_type",
    "browser_select_option",
    "browser_press_key",
    "browser_wait_for",
    "browser_take_screenshot",
)
# The arguments that carry an address to open, checked whole and strictly.
URL_ARGUMENTS = ("url",)
# Arguments that would name a file on this computer (a screenshot saved to a path).
FILE_ARGUMENTS = {"filename", "file", "files", "path", "paths"}
# Anything that looks like an address in free text, backslashes included.
_ADDRESS = re.compile(r"[a-z][a-z0-9+.-]*:[/\\]{2}[^\s\"'<>]*", re.IGNORECASE)
_SITE = re.compile(r"^(?=.{1,253}$)[a-z0-9-]+(\.[a-z0-9-]+)+$")
_HOST = re.compile(r"^[a-z0-9.-]+$")
_PRIVATE_NAMES = ("localhost", ".localhost", ".local", ".internal", ".lan", ".home.arpa")


def default_server(sites: list[str], proxy: str = "") -> list[str]:
    """Playwright's MCP server, driving a browser of its own on this computer, which only
    requests the listed sites' origins (through a filtering proxy of the user's, if any)."""
    command = [
        "npx",
        "-y",
        "@playwright/mcp",
        "--user-data-dir",
        str(PROFILE_DIR),
        "--allowed-origins",
        ";".join(origins(sites)),
    ]
    return [*command, "--proxy-server", proxy] if proxy else command


def origins(sites: list[str]) -> list[str]:
    """The browser's allowed origins: each site and its www name, over https."""
    found = []
    for site in sites:
        found.append(f"https://{site}")
        if not is_ip(site):
            found.append(f"https://www.{site}")
    return found


def is_ip(host: str) -> bool:
    try:
        ipaddress.ip_address(host.strip("[]"))
    except ValueError:
        return False
    return True


def parse_sites(text: str) -> list[str]:
    sites = []
    for raw in text.split(","):
        site = raw.strip().lower().removeprefix("www.")
        if not site:
            continue
        if not _SITE.match(site):
            raise SystemExit(f"private-bridge: {raw.strip()!r} is not a site name.")
        sites.append(site)
    if not sites:
        raise SystemExit("private-bridge: --sites names no site.")
    return sites


def on_sites(host: str, sites: list[str]) -> bool:
    host = host.lower().rstrip(".")
    if host in sites:
        return True
    # An address or a private name passes only when a site names it exactly.
    if is_ip(host) or host == "localhost" or host.endswith(_PRIVATE_NAMES):
        return False
    return any(host.endswith("." + site) for site in sites if not is_ip(site))


def url_problem(url: str, sites: list[str]) -> str | None:
    """Why this address may not be opened; None when it is a plain http(s) address on a
    listed site. Strict on purpose: what a browser would read differently from this check
    (credentials before the host, backslashes, control characters) is refused outright."""
    if not isinstance(url, str) or not url:
        return "not an address"
    if any(c in url for c in "\\\t\r\n ") or not url.isprintable():
        return "a backslash, a space or a control character"
    parts = urlsplit(url)
    if parts.scheme.lower() not in ("http", "https"):
        return "not http or https"
    if "@" in parts.netloc:
        return "credentials before the host"
    try:
        host = (parts.hostname or "").rstrip(".")
        parts.port  # noqa: B018 - raises on a port that isn't a number
    except ValueError:
        return "a malformed host or port"
    if not host or not (_HOST.match(host) or is_ip(host)):
        return "a malformed host"
    if not on_sites(host, sites):
        return "a site that is not listed"
    return None


def _strings(value: Any) -> list[str]:
    if isinstance(value, dict):
        return [s for item in value.values() for s in _strings(item)]
    if isinstance(value, list):
        return [s for item in value for s in _strings(item)]
    return [value] if isinstance(value, str) else []


def _keys(value: Any) -> set[str]:
    if isinstance(value, dict):
        return {str(k).lower() for k in value} | {k for v in value.values() for k in _keys(v)}
    if isinstance(value, list):
        return {k for item in value for k in _keys(item)}
    return set()


def foreign_address(arguments: Any, sites: list[str]) -> str | None:
    """The first address in a call's arguments that may not be opened: the address
    arguments checked whole, every other text scanned for anything that looks like one."""
    if isinstance(arguments, dict):
        for key in URL_ARGUMENTS:
            if key in arguments and url_problem(arguments[key], sites):
                return str(arguments[key])
    for text in _strings(arguments):
        for address in _ADDRESS.findall(text):
            if url_problem(address, sites):
                return address
    return None


def call_problem(name: str, arguments: Any, tools: set[str], sites: list[str]) -> str | None:
    """Why the bridge refuses this call; None when it may reach the server."""
    if name not in tools:
        return f"The private bridge does not offer {name[:80]!r}."
    if arguments is not None and not isinstance(arguments, dict):
        return "The arguments must be an object."
    if _keys(arguments) & FILE_ARGUMENTS:
        return "The private bridge never names a file on this computer."
    address = foreign_address(arguments or {}, sites)
    if address is not None:
        return f"The private bridge only opens its listed sites, not {address[:200]}."
    return None


PAGE_TOOL = "browser_snapshot"
BLANK = "about:blank"
# How Playwright's server states the page a call ended on: one line of its page-state
# header, before the snapshot (which comes in a code fence).
_PAGE_URL = re.compile(r"^- Page URL: (\S+)\s*$", re.MULTILINE)
_FENCE = "```"


def page_url(answer: dict[str, Any]) -> str | None:
    """The page address the answer's header states; None when it states none, or when the
    text holds more than one such line anywhere (a page can print one of its own)."""
    result = answer.get("result")
    if not isinstance(result, dict):
        return None
    texts = [
        str(block.get("text") or "")
        for block in result.get("content") or []
        if isinstance(block, dict) and block.get("type") == "text"
    ]
    if sum(len(_PAGE_URL.findall(text)) for text in texts) != 1:
        return None
    for text in texts:
        if found := _PAGE_URL.search(text.split(_FENCE, 1)[0]):
            return found.group(1).strip("`'\"")
    return None


def host_of(url: str) -> str:
    try:
        return (urlsplit(url).hostname or "")[:100]
    except ValueError:
        return ""


def refusal(request_id: Any, text: str) -> dict[str, Any]:
    return {
        "jsonrpc": "2.0",
        "id": request_id,
        "result": {"content": [{"type": "text", "text": text}], "isError": True},
    }


class Server:
    """The stdio MCP server, started on the first call and again after it dies. One call
    at a time: its answers come back on one pipe."""

    def __init__(
        self,
        command: list[str],
        sites: list[str],
        tools: tuple[str, ...] = BROWSER_TOOLS,
        *,
        check_pages: bool = True,
    ) -> None:
        self.command = command
        self.sites = sites
        self.tools = set(tools)
        # Playwright's server: after every call, the page it ended on must be on the sites.
        self.check_pages = check_pages
        self._calls = 0
        self.process: subprocess.Popen[str] | None = None
        self.lock = threading.Lock()
        self.initialized: dict[str, Any] | None = None

    def _running(self) -> subprocess.Popen[str]:
        if self.process is None or self.process.poll() is not None:
            self.process = subprocess.Popen(  # noqa: S603 - the command the user gave
                self.command,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=sys.stderr,
                text=True,
                bufsize=1,
            )
            self.initialized = None
        return self.process

    def _send(self, process: subprocess.Popen[str], message: dict[str, Any]) -> None:
        if process.stdin is None:
            raise OSError("the MCP server has no input")
        process.stdin.write(json.dumps(message) + "\n")
        process.stdin.flush()

    def _answer(self, process: subprocess.Popen[str], request_id: Any) -> dict[str, Any]:
        result: dict[str, Any] = {}

        def read() -> None:
            for line in process.stdout or []:
                try:
                    message = json.loads(line)
                except ValueError:
                    continue
                if isinstance(message, dict) and message.get("id") == request_id:
                    result["message"] = message
                    return

        reader = threading.Thread(target=read, daemon=True)
        reader.start()
        reader.join(ANSWER_SECONDS)
        if "message" not in result:
            process.kill()
            raise TimeoutError("The MCP server gave no answer in time.")
        return result["message"]

    def handle(self, message: dict[str, Any]) -> dict[str, Any] | None:
        """The answer to a request, None for a notification."""
        method = message.get("method")
        if method == "tools/call" and "id" in message:
            params = message.get("params") or {}
            if not isinstance(params, dict):
                return refusal(message["id"], "The call's parameters must be an object.")
            problem = call_problem(
                str(params.get("name") or ""), params.get("arguments"), self.tools, self.sites
            )
            if problem is not None:
                return refusal(message["id"], problem)
        elif "id" in message and method not in ("initialize", "tools/list", "ping"):
            # Only the tools: no resources, prompts or anything else the server may offer.
            return refusal(message["id"], f"The private bridge does not pass {method!r}.")
        with self.lock:
            process = self._running()
            if "id" not in message:
                # The client's own "initialized": the server got it once already.
                if method != "notifications/initialized" or self.initialized is None:
                    self._send(process, message)
                return None
            if method == "initialize" and self.initialized is not None:
                # The agent opens a session again (a restart): the running server keeps its.
                return {"jsonrpc": "2.0", "id": message["id"], "result": self.initialized}
            self._send(process, message)
            answer = self._answer(process, message["id"])
            if method == "initialize" and "result" in answer:
                self.initialized = answer["result"]
                self._send(process, {"jsonrpc": "2.0", "method": "notifications/initialized"})
            if method == "tools/list" and isinstance(answer.get("result"), dict):
                listed = answer["result"].get("tools") or []
                answer["result"]["tools"] = [
                    t for t in listed if isinstance(t, dict) and t.get("name") in self.tools
                ]
            if method == "tools/call" and self.check_pages:
                return self._page_checked(process, message["id"], answer)
            return answer

    def _own_call(
        self, process: subprocess.Popen[str], name: str, arguments: dict[str, Any]
    ) -> dict[str, Any]:
        """A call of the bridge's own, never shown to the agent."""
        self._calls += 1
        request_id = f"private-bridge-{self._calls}"
        params = {"name": name, "arguments": arguments}
        self._send(
            process, {"jsonrpc": "2.0", "id": request_id, "method": "tools/call", "params": params}
        )
        return self._answer(process, request_id)

    def _page_checked(
        self, process: subprocess.Popen[str], request_id: Any, answer: dict[str, Any]
    ) -> dict[str, Any]:
        """The answer, once the page the browser ended on is known to be on a listed site.
        A redirect, a click or the page's own script may have led elsewhere whatever the
        origin filter did: then nothing of that page goes back, and the browser is sent to
        a blank page. When the page can't be told, nothing goes back either."""
        url = page_url(answer)
        if url is None:
            url = page_url(self._own_call(process, PAGE_TOOL, {}))
        if url is not None and (url == BLANK or url_problem(url, self.sites) is None):
            return answer
        try:
            self._own_call(process, "browser_navigate", {"url": BLANK})
        except (OSError, TimeoutError):
            pass
        host = host_of(url) if url is not None else ""
        where = f" ({host})" if host and _HOST.match(host) else ""
        return refusal(
            request_id,
            f"The browser left the private bridge's sites{where}, or where it is can't be "
            "told: what it showed is withheld and the page was closed.",
        )


def make_handler(server: Server, token: str) -> type[BaseHTTPRequestHandler]:
    class Handler(BaseHTTPRequestHandler):
        def _reply(self, status: int, body: dict[str, Any] | None = None) -> None:
            data = json.dumps(body).encode() if body is not None else b""
            self.send_response(status)
            if body is not None:
                self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_POST(self) -> None:  # noqa: N802 - http.server's name
            given = self.headers.get("Authorization", "")
            if not hmac.compare_digest(given.encode(), f"Bearer {token}".encode()):
                self._reply(401, {"error": "unauthorized"})
                return
            length = int(self.headers.get("Content-Length") or 0)
            if length <= 0 or length > MAX_BODY:
                self._reply(400, {"error": "bad request"})
                return
            try:
                message = json.loads(self.rfile.read(length))
            except ValueError:
                self._reply(400, {"error": "bad request"})
                return
            if not isinstance(message, dict):
                self._reply(400, {"error": "one message at a time"})
                return
            try:
                answer = server.handle(message)
            except (OSError, TimeoutError) as exc:
                self._reply(502, {"error": str(exc)})
                return
            if answer is None:
                self._reply(202)
            else:
                self._reply(200, answer)

        def do_GET(self) -> None:  # noqa: N802 - no event stream here
            self._reply(405, {"error": "POST only"})

        def log_message(self, format: str, *args: Any) -> None:  # noqa: A002
            sys.stderr.write(f"private-bridge: {format % args}\n")

    return Handler


def read_token(file: Path = TOKEN_FILE) -> str:
    token = os.environ.get("PRIVATE_BRIDGE_TOKEN", "").strip()
    if not token and file.exists():
        token = file.read_text().strip()
    if len(token) < MIN_TOKEN_CHARS:
        raise SystemExit(
            "private-bridge: no token. Set PRIVATE_BRIDGE_TOKEN or write one "
            f"({MIN_TOKEN_CHARS}+ characters) to {file}."
        )
    return token


def main(argv: list[str] | None = None) -> None:
    argv = sys.argv[1:] if argv is None else argv
    command: list[str] = []
    if "--" in argv:
        at = argv.index("--")
        argv, command = argv[:at], argv[at + 1 :]
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("--host", required=True, help="This computer's tailnet address.")
    parser.add_argument("--port", type=int, default=PORT)
    parser.add_argument(
        "--sites", required=True, help="The sites it may open, comma separated: shop.example"
    )
    parser.add_argument(
        "--tools",
        default="",
        help="The server tools passed on, comma separated; default: the browser tools whose "
        "arguments the bridge checks whole. Needed with a server of your own after --.",
    )
    parser.add_argument(
        "--browser-proxy",
        default="",
        help="A filtering proxy of yours for the browser's own requests, e.g. "
        "http://127.0.0.1:3128 (Playwright's server only).",
    )
    args = parser.parse_args(argv)
    sites = parse_sites(args.sites)
    if args.browser_proxy and not args.browser_proxy.startswith(("http://", "socks5://")):
        raise SystemExit("private-bridge: --browser-proxy is an http:// or socks5:// address.")
    tools = tuple(t.strip() for t in args.tools.split(",") if t.strip()) or BROWSER_TOOLS
    if command:
        # The bridge can't tell another server to keep to the sites: only its own checks hold.
        sys.stderr.write(
            "private-bridge: a server of your own: the browser itself is not held to the "
            "sites, only the calls are checked.\n"
        )
    server = Server(
        command or default_server(sites, args.browser_proxy), sites, tools, check_pages=not command
    )
    try:
        httpd = ThreadingHTTPServer((args.host, args.port), make_handler(server, read_token()))
    except OSError as exc:
        # The tailnet is down or not up yet: the service manager starts it again later.
        raise SystemExit(
            f"private-bridge: can't listen on {args.host}:{args.port} ({exc})."
        ) from None
    sys.stderr.write(f"private-bridge: serving on http://{args.host}:{args.port}/mcp\n")
    httpd.serve_forever()


if __name__ == "__main__":
    main()
