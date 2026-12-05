"""The private bridge: an MCP server on your own computer, reachable by the agent over your
tailnet, for the sites that block servers (docs/private-bridge.md).

Some sites' bot protection lets a person's own computer through and keeps refusing a
server, whatever browser it runs. This bridge runs, on that computer, an MCP server that
speaks over stdio (by default Playwright's, which drives a browser there with a profile of
its own) and serves it as MCP over HTTP (JSON answers, no session) to the agent: on one
address only (the computer's tailnet address), to a bearer token only, and only for the
sites you list. A call whose arguments name an address on another site is refused here,
before the browser sees it.

    python3 scripts/private_bridge.py --host 100.64.0.10 --sites shop.example,example.org
    python3 scripts/private_bridge.py --host 100.64.0.10 --sites shop.example -- npx -y some-mcp

The token is read from PRIVATE_BRIDGE_TOKEN or the file the setup script writes
(~/.config/intelligent-home-agent/private-bridge-token). Standard library only: it runs
with the computer's own python3, no install. macOS, Linux and Windows.
"""

from __future__ import annotations

import argparse
import hmac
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

CONFIG_DIR = Path.home() / ".config" / "intelligent-home-agent"
TOKEN_FILE = CONFIG_DIR / "private-bridge-token"
PROFILE_DIR = CONFIG_DIR / "private-bridge-browser"
PORT = 8931
# A first call opens the browser and may wait for the user to pass a check or log in there.
ANSWER_SECONDS = 120
MAX_BODY = 1_000_000
MIN_TOKEN_CHARS = 24
_ADDRESS = re.compile(r"\b(?:https?|wss?|ftp|file)://[^\s\"'<>]+", re.IGNORECASE)
_SITE = re.compile(r"^(?=.{1,253}$)[a-z0-9-]+(\.[a-z0-9-]+)+$")


def default_server() -> list[str]:
    """Playwright's MCP server, driving a browser of its own on this computer."""
    return ["npx", "-y", "@playwright/mcp", "--user-data-dir", str(PROFILE_DIR)]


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
    return any(host == site or host.endswith("." + site) for site in sites)


def _strings(value: Any) -> list[str]:
    if isinstance(value, dict):
        return [s for item in value.values() for s in _strings(item)]
    if isinstance(value, list):
        return [s for item in value for s in _strings(item)]
    return [value] if isinstance(value, str) else []


def foreign_address(arguments: Any, sites: list[str]) -> str | None:
    """The first address in a call's arguments that is not on the listed sites."""
    for text in _strings(arguments):
        for address in _ADDRESS.findall(text):
            parts = urlsplit(address)
            if parts.scheme.lower() not in ("http", "https") or not on_sites(
                parts.hostname or "", sites
            ):
                return address
    return None


def refusal(request_id: Any, address: str) -> dict[str, Any]:
    return {
        "jsonrpc": "2.0",
        "id": request_id,
        "result": {
            "content": [
                {
                    "type": "text",
                    "text": f"The private bridge only opens its listed sites, not {address[:200]}.",
                }
            ],
            "isError": True,
        },
    }


class Server:
    """The stdio MCP server, started on the first call and again after it dies. One call
    at a time: its answers come back on one pipe."""

    def __init__(self, command: list[str], sites: list[str]) -> None:
        self.command = command
        self.sites = sites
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
            address = foreign_address(params.get("arguments"), self.sites)
            if address is not None:
                return refusal(message["id"], address)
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
            return answer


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
    args = parser.parse_args(argv)
    server = Server(command or default_server(), parse_sites(args.sites))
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
