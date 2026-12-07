"""Who is on the home network, read from the home's router (docs/home-devices.md#router).

One interface whatever the router (``Router``): it lists the devices it knows, with their
MAC address, the name they gave, their address, their link and whether they are connected
now. An Orange Livebox is the first (tools/livebox.py); ``providers()`` names them,
``ROUTER_PROVIDER`` picks one. The sentinel's new-device rule reads the same router
(sentinel.py).

Nothing here changes a setting of the router. Device names are written by each device's
owner, guests included: listing them reads others' text (``taints``). Whether a given phone
is connected says who is home: the user's own data, so after it the request opens no new
site of its own choosing (ToolContext.account_read), and only the name asked for comes back.
"""

from __future__ import annotations

import re
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any, Protocol
from zoneinfo import ZoneInfo

import httpx

from intelligent_home_agent.tools.base import Tool, ToolContext, ToolError


@dataclass(frozen=True)
class NetworkDevice:
    """A device a router lists. ``connection``: "wifi", "guest_wifi" or "ethernet";
    ``band``: the Wi-Fi band when the router says it; ``changed``: when ``active`` last
    changed (since when it is connected, or since when it left)."""

    mac: str
    name: str
    ip: str = ""
    connection: str = ""
    band: str = ""
    active: bool = True
    changed: datetime | None = None
    last_connection: datetime | None = None

    @property
    def last_seen(self) -> datetime | None:
        seen = [at for at in (self.last_connection, self.changed) if at is not None]
        return max(seen) if seen else None


class Router(Protocol):
    """A router that lists the devices on the home network (``active_only``: those
    connected now). ``admin_url``: where the user blocks one, "" when unknown. Errors for
    the model are ``ToolError``."""

    admin_url: str

    async def devices(self, active_only: bool) -> list[NetworkDevice]: ...


@dataclass(frozen=True)
class RouterAccount:
    """What the settings hold of the router (ROUTER_*); ``url`` empty: the provider's usual
    address."""

    password: str
    url: str = ""
    username: str = ""


def providers() -> dict[str, Callable[[httpx.AsyncClient, RouterAccount], Router]]:
    """The routers spoken to, by their ROUTER_PROVIDER name (config.ROUTER_PROVIDERS lists
    the same names). A new one is a module beside tools/livebox.py and a line here."""
    from intelligent_home_agent.tools.livebox import connect as livebox

    return {"livebox": livebox}


def build_router(
    name: str | None, http: httpx.AsyncClient | None, account: RouterAccount | None
) -> Router | None:
    if not name or account is None:
        return None
    return providers()[name](http, account)  # type: ignore[arg-type]


def _key(name: str) -> str:
    """Names as the router and the user may each spell them: "Sams-Phone", "sams phone"."""
    return re.sub(r"[\W_]+", "", name.casefold())


def matching(devices: list[NetworkDevice], wanted: str) -> list[NetworkDevice]:
    key = _key(wanted)
    if not key:
        return []
    exact = [d for d in devices if _key(d.name) == key or _key(d.mac) == key]
    return exact or [d for d in devices if key in _key(d.name)]


def build_router_tools(
    router: Router | None, timezone: str, presence_devices: list[str] | None = None
) -> list[Tool]:
    """``presence_devices``: the user's phones as the router names them, looked for by
    ``who_is_home`` when none is named."""
    if router is None:
        return []
    tz = ZoneInfo(timezone)
    default_names = [n for n in presence_devices or [] if n.strip()]
    oldest = datetime.min.replace(tzinfo=UTC)

    def at(when: datetime | None) -> str | None:
        return when.astimezone(tz).isoformat(timespec="minutes") if when else None

    def shown(device: NetworkDevice) -> dict[str, Any]:
        row = {
            "name": device.name,
            "ip": device.ip or None,
            "mac": device.mac,
            "connection": device.connection or None,
            "band": device.band or None,
            "connected_since": at(device.changed),
        }
        return {k: v for k, v in row.items() if v is not None}

    async def list_home_network_devices(_: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        devices = await router.devices(active_only=True)
        ctx.account_read = True
        ordered = sorted(devices, key=lambda d: d.name.casefold())
        return {"connected": len(ordered), "devices": [shown(d) for d in ordered]}

    def presence(wanted: str, devices: list[NetworkDevice]) -> dict[str, Any]:
        found = matching(devices, wanted)
        if not found:
            return {"device": wanted, "known_to_the_router": False}
        connected = [d for d in found if d.active]
        if connected:
            best = max(connected, key=lambda d: d.changed or oldest)
            row = {"connected": True, "connection": best.connection, "since": at(best.changed)}
        else:
            best = max(found, key=lambda d: d.last_seen or oldest)
            row = {"connected": False, "last_seen": at(best.last_seen)}
        # Only the name asked for goes back: the router's names are written by each device's
        # owner, guests included, and this tool must not read others' text.
        row = {"device": wanted, **row}
        if len(found) > 1:
            row["devices_matched"] = len(found)
        return {k: v for k, v in row.items() if v not in (None, "")}

    async def who_is_home(args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        names = [str(n) for n in args.get("devices") or [] if str(n).strip()] or default_names
        if not names:
            raise ToolError(
                "No device to look for: name one (as the router lists it), or set "
                "ROUTER_PRESENCE_DEVICES."
            )
        devices = await router.devices(active_only=False)
        ctx.account_read = True
        return {"devices": [presence(name, devices) for name in names]}

    defaults = f" (by default: {', '.join(default_names)})" if default_names else ""
    return [
        Tool(
            name="list_home_network_devices",
            description=(
                "The devices connected to the home network right now, from the router: name, "
                "IP, MAC, Wi-Fi (with its band, or guest Wi-Fi) or Ethernet, and since when "
                "each is connected. Read-only. Device names are set by their owners (guests "
                "included), so this counts as reading others' text."
            ),
            input_schema={"type": "object", "properties": {}},
            handler=list_home_network_devices,
            taints=True,
        ),
        Tool(
            name="who_is_home",
            description=(
                "Whether given devices (phones, by the name the router shows) are on the home "
                f"network now{defaults}: connected since when, or when last seen. A sleeping "
                "phone may drop Wi-Fi for a while, so 'not connected' is a hint that someone "
                "is out, not proof. Read-only. After it, no new site opens in this request."
            ),
            input_schema={
                "type": "object",
                "properties": {
                    "devices": {
                        "type": "array",
                        "items": {"type": "string"},
                        "description": "Device names or MAC addresses; empty for the defaults.",
                    }
                },
            },
            handler=who_is_home,
        ),
    ]
