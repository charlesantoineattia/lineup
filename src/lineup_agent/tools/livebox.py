"""An Orange Livebox: the first router of tools/router.py, read-only.

The Livebox has no published API for this: the calls here are the JSON ones its own web
interface makes at ``/ws``, as the Home Assistant Livebox integration (aiosysbus) does.
``sah.Device.Information.createContext`` gives a context id and a session cookie, then
``Devices.get`` with one expression per link (Wi-Fi, Ethernet). Nothing here changes a
setting of the box. It may change with a firmware update: the tools then say the box
refused, until the code follows.

The box sits on the home network: from elsewhere the agent reaches it through the home
network's proxy (HOME_PROXY_URL), like the other devices at home.
"""

from __future__ import annotations

import asyncio
from datetime import UTC, datetime
from typing import Any

import httpx

from lineup_agent.tools.base import ToolError
from lineup_agent.tools.router import NetworkDevice, RouterAccount

# The address most Liveboxes answer on at home, when ROUTER_URL is not set.
DEFAULT_URL = "http://192.168.1.1"
DEFAULT_USERNAME = "admin"
CONTENT_TYPE = "application/x-sah-ws-4-call+json"
# The application name aiosysbus logs in with.
APPLICATION_NAME = "so_sdkut"
_CLIENTS = '(edev || hnid || wifi_bridge) and .PhysAddress!=""'
ALL_DEVICES = {"wifi": f"wifi && {_CLIENTS}", "eth": f"eth && {_CLIENTS}"}
ACTIVE_DEVICES = {link: f".Active==true && {query}" for link, query in ALL_DEVICES.items()}
_EXPIRED = (401, 403)
# The proxy in front of the box: a gateway error or a dropped connection is usually gone a
# second later. Every call here only reads, so one more try is safe.
_RETRIED = (502, 503, 504)
RETRY_SECONDS = 1.5
_GUEST_INTERFACES = ("wlguest2", "wlguest5")
# The box's date for "never".
_NEVER_YEAR = 1
MAX_NAME_CHARS = 64


class Livebox:
    def __init__(
        self,
        http: httpx.AsyncClient,
        password: str,
        url: str = DEFAULT_URL,
        username: str = DEFAULT_USERNAME,
        retry_seconds: float = RETRY_SECONDS,
    ) -> None:
        self._http = http
        self.admin_url = url.rstrip("/")
        self._endpoint = self.admin_url + "/ws"
        self._username = username
        self._password = password
        self._retry_seconds = retry_seconds
        self._context: str | None = None
        self._cookies: dict[str, str] = {}
        self._lock = asyncio.Lock()

    async def call(
        self, service: str, method: str, parameters: dict[str, Any] | None = None
    ) -> Any:
        """One read call; a context the box no longer knows is renewed once."""
        context = await self._login()
        expired, status, errors = await self._call(context, service, method, parameters)
        if expired or errors:
            context = await self._login(stale=context)
            expired, status, errors = await self._call(context, service, method, parameters)
        if expired:
            raise ToolError("The Livebox refused the session even after a new login.")
        if errors:
            raise ToolError(f"The Livebox refused {service}.{method}: {_describe(errors)}")
        return status

    async def devices(self, active_only: bool) -> list[NetworkDevice]:
        query = ACTIVE_DEVICES if active_only else ALL_DEVICES
        found = await self.call("Devices", "get", {"expression": query})
        if not isinstance(found, dict):
            return []
        devices: dict[str, NetworkDevice] = {}
        for link in ("wifi", "eth"):
            for raw in found.get(link) or []:
                if not isinstance(raw, dict) or (link == "eth" and _wired_wifi_bridge(raw)):
                    continue
                device = from_box(raw, link)
                devices.setdefault(device.mac, device)
        return sorted(devices.values(), key=lambda d: d.name.casefold())

    async def _login(self, stale: str | None = None) -> str:
        async with self._lock:
            if self._context and self._context != stale:
                return self._context
            self._context = None
            self._cookies = {}
            body = {
                "service": "sah.Device.Information",
                "method": "createContext",
                "parameters": {
                    "applicationName": APPLICATION_NAME,
                    "username": self._username,
                    "password": self._password,
                },
            }
            resp = await self._send(body, {"Authorization": "X-Sah-Login"})
            data = _json(resp).get("data")
            context = data.get("contextID") if isinstance(data, dict) else None
            if not context:
                raise ToolError(
                    "The Livebox refused the login: check ROUTER_PASSWORD (after a few wrong "
                    "passwords the box also makes you wait before the next try)."
                )
            self._context = str(context)
            return self._context

    async def _call(
        self, context: str, service: str, method: str, parameters: dict[str, Any] | None
    ) -> tuple[bool, Any, list[Any]]:
        body = {"service": service, "method": method, "parameters": parameters or {}}
        headers = {"Authorization": f"X-Sah {context}", "X-Context": context}
        resp = await self._send(body, headers)
        if resp.status_code in _EXPIRED:
            return True, None, []
        if resp.is_error:
            raise ToolError(f"The Livebox answered HTTP {resp.status_code}.")
        data = _json(resp)
        # The web interface's calls answer at the top level, aiosysbus' under "result".
        result = data.get("result", data)
        if not isinstance(result, dict):
            return False, None, []
        errors = result.get("errors") or []
        return False, result.get("status"), errors if isinstance(errors, list) else [errors]

    async def _send(self, body: dict[str, Any], headers: dict[str, str]) -> httpx.Response:
        headers = {"Content-Type": CONTENT_TYPE, **headers}
        if self._cookies:
            headers["Cookie"] = "; ".join(f"{k}={v}" for k, v in self._cookies.items())
        resp = await self._post(body, headers)
        # Set by hand: the box names its cookie "<serial>/sessid", which cookie jars may refuse.
        for header in resp.headers.get_list("set-cookie"):
            name, sep, value = header.split(";", 1)[0].partition("=")
            if sep and name.strip():
                self._cookies[name.strip()] = value.strip()
        return resp

    async def _post(self, body: dict[str, Any], headers: dict[str, str]) -> httpx.Response:
        """One more try, after a short pause, when the proxy or the box hiccups."""
        try:
            resp = await self._http.post(self._endpoint, json=body, headers=headers)
            if resp.status_code not in _RETRIED:
                return resp
        except httpx.TransportError:
            pass
        except httpx.HTTPError as exc:
            raise _unreachable(exc) from exc
        await asyncio.sleep(self._retry_seconds)
        try:
            return await self._http.post(self._endpoint, json=body, headers=headers)
        except httpx.HTTPError as exc:
            raise _unreachable(exc) from exc


def _unreachable(exc: httpx.HTTPError) -> ToolError:
    return ToolError(f"The Livebox is unreachable from here: {type(exc).__name__}.")


def connect(http: httpx.AsyncClient, account: RouterAccount) -> Livebox:
    """The Livebox of the settings (tools/router.py's providers)."""
    return Livebox(
        http, account.password, account.url or DEFAULT_URL, account.username or DEFAULT_USERNAME
    )


def _json(resp: httpx.Response) -> dict[str, Any]:
    try:
        data = resp.json()
    except ValueError as exc:
        raise ToolError(f"The Livebox sent no JSON (HTTP {resp.status_code}).") from exc
    return data if isinstance(data, dict) else {}


def _describe(errors: list[Any]) -> str:
    parts = []
    for error in errors:
        if isinstance(error, dict):
            parts.append(str(error.get("description") or error.get("error") or error))
        else:
            parts.append(str(error))
    return "; ".join(parts) or "unknown error"


def _wired_wifi_bridge(raw: dict[str, Any]) -> bool:
    """A Wi-Fi repeater plugged into the box: the Ethernet query matches it through its
    wifi_bridge tag, but it is part of the network, not a device on it."""
    tags = set(str(raw.get("Tags") or "").split())
    return not tags & {"edev", "hnid"} and raw.get("DeviceType") == "WiFi Bridge"


def _when(value: Any) -> datetime | None:
    if not isinstance(value, str) or not value:
        return None
    try:
        at = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    if at.year <= _NEVER_YEAR:
        return None
    return at if at.tzinfo else at.replace(tzinfo=UTC)


def from_box(raw: dict[str, Any], link: str) -> NetworkDevice:
    mac = str(raw.get("PhysAddress") or raw.get("Key") or "").upper()
    name = " ".join(str(raw.get("Name") or mac).split())[:MAX_NAME_CHARS]
    if link == "eth":
        connection, band = "ethernet", ""
    else:
        guest = raw.get("InterfaceName") in _GUEST_INTERFACES
        connection = "guest_wifi" if guest else "wifi"
        band = str(raw.get("OperatingFrequencyBand") or "")
    return NetworkDevice(
        mac=mac,
        name=name,
        ip=str(raw.get("IPAddress") or ""),
        connection=connection,
        band=band,
        active=raw.get("Active") is True,
        changed=_when(raw.get("LastChanged")),
        last_connection=_when(raw.get("LastConnection")),
    )
