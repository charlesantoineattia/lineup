"""The emails the assistant follows up, in the Lineup app (docs/hub-api.md §18).

The app lists them with where each stands, moves the day the user is asked, drops one, and
turns the questions off or sets the days waited by default (followups.py). Turned off, the
follow-ups are kept and nothing is asked until it is on again.
"""

from __future__ import annotations

import logging
import re
from collections.abc import Callable
from datetime import date
from typing import Any

from fastapi import APIRouter, Request, Response

from intelligent_home_agent.followups import CLOSED, MAX_DAYS, MIN_DAYS, FollowUp, FollowUps
from intelligent_home_agent.hub import (
    ROUTE,
    AppDevice,
    HubError,
    choice_field,
    invalid,
    not_found,
    read_json,
    respond,
)
from intelligent_home_agent.hub_space import Space, SpaceSettings, space_of

log = logging.getLogger(__name__)

router = APIRouter(prefix=ROUTE, include_in_schema=False)

_DAY = re.compile(r"\A[0-9]{4}-[0-9]{2}-[0-9]{2}\Z")


def _followups(request: Request) -> FollowUps:
    followups: FollowUps | None = getattr(request.app.state, "followups", None)
    if followups is None:
        raise not_found("Follow-ups are off on this server (FOLLOW_UPS).")
    return followups


def _space(request: Request) -> Space:
    rules: SpaceSettings | None = getattr(request.app.state, "hub_space", None)
    return rules.space("followup", {}) if rules else space_of("followup", {})


def followup_item(entry: FollowUp, space: Space) -> dict[str, Any]:
    return {
        "id": str(entry.id),
        "to": entry.to,
        "name": entry.name or None,
        "subject": entry.subject,
        "status": entry.status,
        "days": entry.days,
        "created_at": entry.created,
        "sent_at": entry.sent_at or None,
        "account": entry.account or None,
        "due": entry.due or None,
        "asked_at": entry.asked_at or None,
        "closed_at": entry.closed_at or None,
        "space": space,
    }


def _settings(followups: FollowUps) -> dict[str, Any]:
    return {"enabled": followups.enabled, "default_days": followups.default_days}


def _days(body: dict[str, Any], key: str) -> int:
    value = body.get(key)
    if isinstance(value, bool) or not isinstance(value, int) or not MIN_DAYS <= value <= MAX_DAYS:
        raise invalid(key, f"{key} is a whole number of days, {MIN_DAYS} to {MAX_DAYS}.")
    return value


def _day(body: dict[str, Any], key: str) -> date:
    value = body.get(key)
    try:
        if not isinstance(value, str) or not _DAY.fullmatch(value):
            raise ValueError(value)
        return date.fromisoformat(value)
    except ValueError as exc:
        raise invalid(key, f'{key} must be "YYYY-MM-DD".') from exc


def _written(change: Callable[[], None]) -> None:
    try:
        change()
    except OSError as exc:
        log.exception("Could not write the follow-ups")
        raise HubError(503, "storage", "The hub could not keep the change.") from exc


@router.get("/followups")
async def list_followups(request: Request, _me: AppDevice) -> Response:
    followups = _followups(request)
    space = _space(request)
    items = [followup_item(e, space) for e in followups.newest_first()]
    return respond(request, {"followups": items})


@router.get("/followups/settings")
async def get_followup_settings(request: Request, _me: AppDevice) -> Response:
    return respond(request, _settings(_followups(request)))


@router.put("/followups/settings")
async def put_followup_settings(request: Request, me: AppDevice) -> Response:
    """The switch and the default days; a key left out keeps its value."""
    followups = _followups(request)
    body = await read_json(request)
    enabled = body.get("enabled")
    if "enabled" in body and not isinstance(enabled, bool):
        raise invalid("enabled", "enabled must be true or false.")
    days = _days(body, "default_days") if "default_days" in body else None
    _written(lambda: followups.set_settings(enabled=enabled, default_days=days))
    log.info("Follow-ups settings changed by %s: %s", me.id, _settings(followups))
    return respond(request, _settings(followups))


@router.patch("/followups/{fid}")
async def patch_followup(fid: str, request: Request, _me: AppDevice) -> Response:
    """``days`` or ``due`` moves the day the user is asked; ``status: "dropped"`` stops it."""
    followups = _followups(request)
    body = await read_json(request)
    entry = followups.get(fid) if fid.isdigit() else None
    if entry is None:
        raise not_found("No such follow-up.")
    sent = [key for key in ("days", "due", "status") if key in body]
    if len(sent) != 1:
        raise invalid(sent[-1] if sent else "status", "Send one of days, due or status.")
    if "status" in body:
        choice_field(body, "status", ("dropped",))
        _written(lambda: followups.drop(entry))
        return respond(request, {"followup": followup_item(entry, _space(request))})
    if entry.status in CLOSED:
        raise HubError(409, "closed", "This follow-up is over: it waits for nothing more.")
    if "days" in body:
        days = _days(body, "days")
        _written(lambda: followups.set_days(entry, days))
    else:
        day = _day(body, "due")
        if not entry.sent_at:
            raise invalid("due", "The day to ask is known once the email is sent: send days.")
        _written(lambda: followups.set_due(entry, day))
    return respond(request, {"followup": followup_item(entry, _space(request))})
