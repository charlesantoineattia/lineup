"""The home sentinel in the Lineup app (docs/hub-api.md §16): its rules with their switches,
its latest alerts, and the devices a router showed, which the user marks known or flagged,
labels, or forgets so the next sighting is alerted again (sentinel.py).

A rule the server can't run says what it lacks in ``missing`` (``router``, ``netatmo``,
``presence``, ``nuki_or_netatmo``); with no router set up, the device list stays empty.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Request, Response

from intelligent_home_agent.hub import (
    ROUTE,
    AppDevice,
    choice_field,
    invalid,
    no_content,
    not_found,
    read_json,
    respond,
    text_field,
)
from intelligent_home_agent.sentinel import MAX_LABEL_CHARS, RULES, STATUSES, Sentinel

router = APIRouter(prefix=ROUTE, include_in_schema=False)


def _sentinel(request: Request) -> Sentinel:
    sentinel: Sentinel | None = getattr(request.app.state, "sentinel", None)
    if sentinel is None:
        raise not_found("The sentinel is off on this server (SENTINEL).")
    return sentinel


async def _overview(sentinel: Sentinel) -> dict[str, Any]:
    return {
        "rules": [sentinel.rule_item(rule) for rule in RULES],
        "away": await sentinel.away(),
        "alerts": [
            {k: alert.get(k) for k in ("id", "rule", "at", "title", "text")}
            for alert in sentinel.state["alerts"]
        ],
    }


@router.get("/sentinel")
async def get_sentinel(request: Request, _me: AppDevice) -> Response:
    return respond(request, await _overview(_sentinel(request)))


@router.patch("/sentinel/rules/{rule}")
async def set_rule(rule: str, request: Request, _me: AppDevice) -> Response:
    sentinel = _sentinel(request)
    if rule not in RULES:
        raise not_found("No such rule.")
    body = await read_json(request)
    enabled = body.get("enabled")
    if not isinstance(enabled, bool):
        raise invalid("enabled", "enabled must be true or false.")
    sentinel.set_enabled(rule, enabled)
    return respond(request, {"rule": sentinel.rule_item(rule)})


@router.get("/sentinel/devices")
async def list_devices(request: Request, _me: AppDevice) -> Response:
    return respond(request, {"devices": _sentinel(request).devices()})


@router.patch("/sentinel/devices/{mac}")
async def update_device(mac: str, request: Request, _me: AppDevice) -> Response:
    sentinel = _sentinel(request)
    if sentinel.device(mac) is None:
        raise not_found("No such device.")
    body = await read_json(request)
    if "status" not in body and "label" not in body:
        raise invalid("status", "Send status, label or both.")
    status = choice_field(body, "status", STATUSES) if "status" in body else None
    label: str | None | bool = False
    if "label" in body:
        label = text_field(body, "label", MAX_LABEL_CHARS)
    item = sentinel.update_device(mac, status=status, label=label)
    if item is None:
        raise not_found("No such device.")
    return respond(request, {"device": item})


@router.delete("/sentinel/devices/{mac}")
async def forget_device(mac: str, request: Request, _me: AppDevice) -> Response:
    """Forgotten: its next sighting is a new device again. One gone already answers 204."""
    _sentinel(request).forget_device(mac)
    return no_content()
