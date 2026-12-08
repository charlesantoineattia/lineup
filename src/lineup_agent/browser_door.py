"""The remote browser's door where its page has no login of its own (``BROWSER_DOOR``, set
by deploy/hostinger.yml): Caddy serves Chrome's page on the server's address, port 8443,
through a gate that asks the agent about every request (compose/browser/gate-door.Caddyfile).

- Links are minted only for a paired app (``POST /hub/v1/browser/door``, the button in
  Settings > Features); each opens the door once: ``/browser-door/open?code=…``, valid
  ten minutes, good for one browser. The model never mints nor sees one: when a site
  needs a login, the browser tool tells it where in the app the user opens the page
  (tools/browser.py, ``DOOR_PLACE``), so a page or a mail read in the request cannot
  make it leak a link.
- That browser then holds a session cookie (``__Host-``, ``HttpOnly``, ``Secure``,
  ``SameSite=Lax``) for twelve hours; the gate asks ``/browser-door/check`` and lets
  through only a request that carries a live one.
- Codes and sessions are kept as hashes, in memory: a restart of the agent closes the door,
  and the next link opens it again.

Cookies are per host and not per port, so the page on 8443 and the agent on 443 share
them; the cookie opens nothing of the agent's, whose routes take a bearer token.
"""

from __future__ import annotations

import hashlib
import secrets
import threading
import time
from collections.abc import Callable

from fastapi import APIRouter, Request, Response
from fastapi.responses import PlainTextResponse, RedirectResponse

from lineup_agent.hub import ROUTE, AppDevice, not_found, respond

CODE_SECONDS = 600
SESSION_SECONDS = 12 * 3600
COOKIE = "__Host-lineup-browser"
# A bound on what is kept: the oldest goes first.
MAX_KEPT = 20


def _hash(value: str) -> str:
    return hashlib.sha256(value.encode()).hexdigest()


class BrowserDoor:
    def __init__(self, page_url: str, clock: Callable[[], float] = time.time) -> None:
        self.page_url = page_url.rstrip("/")
        self.clock = clock
        self._codes: dict[str, float] = {}
        self._sessions: dict[str, float] = {}
        self._lock = threading.Lock()

    @staticmethod
    def _keep(kept: dict[str, float], key: str, until: float, now: float) -> None:
        for old in [k for k, end in kept.items() if end <= now]:
            del kept[old]
        while len(kept) >= MAX_KEPT:
            del kept[min(kept, key=kept.__getitem__)]
        kept[key] = until

    def link(self) -> str:
        """A new link that opens the page once, within CODE_SECONDS."""
        code = secrets.token_urlsafe(24)
        now = self.clock()
        with self._lock:
            self._keep(self._codes, _hash(code), now + CODE_SECONDS, now)
        return f"{self.page_url}/browser-door/open?code={code}"

    def open(self, code: str) -> str | None:
        """A session for a live code, which is spent; None otherwise."""
        now = self.clock()
        with self._lock:
            until = self._codes.pop(_hash(code), 0.0) if code else 0.0
            if until <= now:
                return None
            session = secrets.token_urlsafe(32)
            self._keep(self._sessions, _hash(session), now + SESSION_SECONDS, now)
        return session

    def allows(self, session: str | None) -> bool:
        if not session:
            return False
        with self._lock:
            return self._sessions.get(_hash(session), 0.0) > self.clock()


router = APIRouter(include_in_schema=False)
hub_router = APIRouter(prefix=ROUTE, include_in_schema=False)


def _door(request: Request) -> BrowserDoor | None:
    """The agent's door, which build_agent keeps with its tools (registry.browser_door)."""
    tools = getattr(getattr(request.app.state, "agent", None), "tools", None)
    door = getattr(tools, "browser_door", None)
    return door if isinstance(door, BrowserDoor) else None


@router.get("/browser-door/open")
async def open_door(request: Request, code: str = "") -> Response:
    door = _door(request)
    session = door.open(code) if door is not None else None
    if session is None:
        return PlainTextResponse(
            "This link has been used or is out of date: ask the assistant for a new one.",
            status_code=403,
            headers={"Cache-Control": "no-store"},
        )
    response = RedirectResponse("/", status_code=303, headers={"Cache-Control": "no-store"})
    response.set_cookie(
        COOKIE,
        session,
        max_age=SESSION_SECONDS,
        path="/",
        secure=True,
        httponly=True,
        samesite="lax",
    )
    return response


@hub_router.post("/browser/door")
async def door_link(request: Request, me: AppDevice) -> Response:
    """A new one-time link to the browser's page, for the app's "open the browser"."""
    door = _door(request)
    if door is None:
        raise not_found("The remote browser has no door on this server.")
    return respond(request, {"link": door.link(), "expires_in": CODE_SECONDS})


@router.get("/browser-door/check")
async def check_door(request: Request) -> Response:
    door = _door(request)
    if door is not None and door.allows(request.cookies.get(COOKIE)):
        return Response(status_code=204)
    return PlainTextResponse(
        "Open the remote browser from the link the assistant gives you.", status_code=401
    )
