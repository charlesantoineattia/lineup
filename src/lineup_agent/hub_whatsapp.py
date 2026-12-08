"""Linking WhatsApp from the Lineup app (docs/hub-api.md): where WAHA's dashboard is not
reachable (deploy/hostinger.yml publishes no port of it), the app shows the QR code that
links the number, read by the agent from WAHA with its key.

``GET /hub/v1/whatsapp/link`` starts WAHA's session if it is not running and answers
``{"state": "linked" | "scan" | "starting" | "failed", "qr": "data:image/png;base64,…"}``
(``qr`` only while ``state`` is ``scan``). Once linked, the warden learns the number and the
agent starts again talking in your own chat (deploy/setup_drop.py, ``Gates``).
"""

from __future__ import annotations

import base64
import binascii
import logging
from typing import Any

import httpx
from fastapi import APIRouter, Request, Response

from lineup_agent.hub import ROUTE, AppDevice, HubError, not_found, respond

log = logging.getLogger(__name__)

router = APIRouter(prefix=ROUTE, include_in_schema=False)

_STATES = {
    "WORKING": "linked",
    "SCAN_QR_CODE": "scan",
    "STARTING": "starting",
    "STOPPED": "starting",
    "FAILED": "failed",
}


async def _session(http: httpx.AsyncClient, url: str, name: str, key: str) -> dict[str, Any]:
    headers = {"X-Api-Key": key}
    found = await http.get(f"{url}/api/sessions/{name}", headers=headers, timeout=10)
    if found.status_code == 404:
        made = await http.post(
            f"{url}/api/sessions", json={"name": name, "start": True}, headers=headers, timeout=20
        )
        made.raise_for_status()
        return made.json()
    found.raise_for_status()
    session = found.json()
    if session.get("status") in ("STOPPED", "FAILED"):
        started = await http.post(f"{url}/api/sessions/{name}/start", headers=headers, timeout=20)
        started.raise_for_status()
        return started.json()
    return session


async def _qr(http: httpx.AsyncClient, url: str, name: str, key: str) -> str | None:
    answer = await http.get(
        f"{url}/api/{name}/auth/qr",
        params={"format": "image"},
        headers={"X-Api-Key": key, "Accept": "application/json"},
        timeout=20,
    )
    if answer.status_code != 200:
        return None
    body = answer.json()
    data = body.get("data") if isinstance(body, dict) else None
    if not isinstance(data, str) or body.get("mimetype") != "image/png":
        return None
    try:
        base64.b64decode(data, validate=True)
    except (binascii.Error, ValueError):
        return None
    return f"data:image/png;base64,{data}"


@router.get("/whatsapp/link")
async def whatsapp_link(request: Request, me: AppDevice) -> Response:
    settings = request.app.state.settings
    if not (settings.waha_url and settings.waha_api_key):
        raise not_found("WhatsApp is off on this server.")
    url = settings.waha_url.rstrip("/")
    key = settings.waha_api_key.get_secret_value()
    http: httpx.AsyncClient = request.app.state.http
    try:
        session = await _session(http, url, settings.waha_session, key)
        state = _STATES.get(str(session.get("status")), "starting")
        qr = await _qr(http, url, settings.waha_session, key) if state == "scan" else None
    except (httpx.HTTPError, ValueError) as exc:
        log.warning("WhatsApp gateway not reached for the link: %s", type(exc).__name__)
        raise HubError(503, "unavailable", "The WhatsApp gateway does not answer yet.") from exc
    return respond(request, {"state": state, "qr": qr, "chat": bool(settings.whatsapp_chat_id)})
