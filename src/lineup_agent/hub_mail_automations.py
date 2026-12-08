"""The Mails screen of the Lineup app: what runs by itself on the user's mail
(docs/hub-api.md §25, over mail_automations.py).

The rules are the user's standing approvals of mail writes; the screen pauses, resumes and
deletes them, answers the code's offers of a sender's rule, lists what was done under them
in the last 30 days and undoes one. An app token is the user, as for every other route.

An app that finds no ``mail_automations`` in ``GET /about`` (an older server, standing
approvals off, no mailbox with write access, or the user turned it off) shows no Mails tab;
an older app never calls these routes.
"""

from __future__ import annotations

import logging
import re

from fastapi import APIRouter, Request, Response

from lineup_agent.hub import (
    ROUTE,
    AppDevice,
    HubError,
    idempotent,
    invalid,
    no_content,
    not_found,
    read_json,
    respond,
)
from lineup_agent.hub_mail import language_of
from lineup_agent.mail_automations import MailAutomations, NotUndoable
from lineup_agent.tools.base import ToolError

log = logging.getLogger(__name__)

router = APIRouter(prefix=ROUTE, include_in_schema=False)

_RULE_ID = re.compile(r"\Ag_[0-9a-f]{8}\Z")
_ACTION_ID = re.compile(r"\Aa_[0-9a-f]{10}\Z")
_OFFER_ID = re.compile(r"\Ao_[0-9a-f]{12}\Z")


def _automations(request: Request) -> MailAutomations:
    found: MailAutomations | None = getattr(request.app.state, "mail_automations", None)
    if found is None:
        raise not_found("Mail automations need standing approvals and a mailbox with write access.")
    return found


@router.get("/mail/automations/rules")
async def mail_rules(request: Request, _me: AppDevice) -> Response:
    automations = _automations(request)
    language = language_of(request)
    return respond(
        request,
        {
            "applying": automations.autonomy.enabled,
            "rules": automations.rules(language),
            "offers": automations.offers(language),
        },
    )


@router.patch("/mail/automations/rules/{rule_id}")
async def switch_mail_rule(rule_id: str, request: Request, me: AppDevice) -> Response:
    automations = _automations(request)
    body = await read_json(request)
    enabled = body.get("enabled")
    if not isinstance(enabled, bool):
        raise invalid("enabled", "enabled must be true or false.")
    grant = automations.set_enabled(rule_id, enabled) if _RULE_ID.fullmatch(rule_id) else None
    if grant is None:
        raise not_found("No such mail rule.")
    log.info("Mail rule %s %s by %s", rule_id, "resumed" if enabled else "paused", me.id)
    return respond(request, {"rule": automations.rule_json(grant, language_of(request))})


@router.delete("/mail/automations/rules/{rule_id}")
async def delete_mail_rule(rule_id: str, request: Request, me: AppDevice) -> Response:
    """Taken back for good; one gone already answers 204 too."""
    automations = _automations(request)
    if _RULE_ID.fullmatch(rule_id) and automations.delete(rule_id):
        log.info("Mail rule %s deleted by %s", rule_id, me.id)
    return no_content()


@router.post("/mail/automations/offers/{offer_id}")
async def answer_mail_offer(offer_id: str, request: Request, me: AppDevice) -> Response:
    automations = _automations(request)
    body = await read_json(request)
    accept = body.get("accept")
    if not isinstance(accept, bool):
        raise invalid("accept", "accept must be true or false.")
    if not _OFFER_ID.fullmatch(offer_id):
        raise not_found("No such offer.")

    async def settle() -> tuple[int, object]:
        try:
            found = automations.answer_offer(offer_id, accept)
        except ValueError as exc:
            raise HubError(409, "too_many", str(exc)) from exc
        if found is None:
            raise not_found("No such offer.")
        if not accept:
            return 200, {"rule": None}
        log.info("Mail rule %s given from %s", found["id"], me.id)
        return 200, {"rule": automations.rule_json(found, language_of(request))}

    return await idempotent(request, me.id, settle, body)


@router.get("/mail/automations/activity")
async def mail_activity(request: Request, _me: AppDevice) -> Response:
    automations = _automations(request)
    return respond(request, {"days": 30, "activity": automations.activity(language_of(request))})


@router.post("/mail/automations/activity/{action_id}/undo")
async def undo_mail_action(action_id: str, request: Request, me: AppDevice) -> Response:
    automations = _automations(request)
    entry = automations.find_action(action_id) if _ACTION_ID.fullmatch(action_id) else None
    if entry is None:
        raise not_found("No such action in the last 30 days.")
    try:
        await automations.undo(entry)
    except NotUndoable as exc:
        raise HubError(409, "not_undoable", str(exc)) from exc
    except ToolError as exc:
        raise HubError(409, "not_undone", str(exc)) from exc
    log.info("Mail action %s undone by %s", action_id, me.id)
    return respond(request, {"action": automations.action_json(entry, language_of(request))})
