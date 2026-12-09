"""The folder suggested for an email, in the Lineup app (docs/hub-api.md §23).

The app reading an email of an inbox asks where it belongs (mail_folders.py) and shows the
answer under the email's header, « Ranger dans « … » ? », with Accept and a cross. Accept
runs exactly the suggestion the app was shown, named by its ``id``: the folder made first
when it is a new one, then the email filed. The cross leaves that sender's emails without a
suggestion for 30 days. Nothing else moves an email from here.

An app that finds no ``mail_folders`` in ``GET /about`` (an older server, or the user turned
it off) shows no chip; a route of a feature turned off answers ``404``.
"""

from __future__ import annotations

import logging
import re
from typing import Any

from fastapi import APIRouter, Request, Response

from lineup_agent.hub import ROUTE, AppDevice, HubError, invalid, not_found, read_json, respond
from lineup_agent.i18n import LANGUAGES
from lineup_agent.mail_automations import MailAutomations
from lineup_agent.mail_folders import FolderSuggestions, Suggestion
from lineup_agent.tools.base import ToolError

log = logging.getLogger(__name__)

router = APIRouter(prefix=ROUTE, include_in_schema=False)

# Only an inbox's emails get a suggestion: their id is the UID alone.
_ID = re.compile(r"\A[0-9]{1,12}\Z")
_TOKEN = re.compile(r"\A[0-9a-f]{16}\Z")


def language_of(request: Request) -> str:
    """``?lang=``, else the first of the caller's ``Accept-Language`` the server speaks,
    else its own: the language of the suggestion's ``label`` and the Mails screen's
    sentences."""
    asked = request.query_params.get("lang", "").strip().lower()
    if asked in LANGUAGES:
        return asked
    for part in request.headers.get("accept-language", "").split(","):
        tag = part.split(";")[0].strip().lower()[:2]
        if tag in LANGUAGES:
            return tag
    settings = getattr(request.app.state, "settings", None)
    return settings.language if settings is not None else "en"


def _suggestions(request: Request) -> FolderSuggestions:
    found: FolderSuggestions | None = getattr(request.app.state, "folder_suggestions", None)
    if found is None:
        raise not_found("Folder suggestions need a mailbox with write access on this server.")
    return found


def _email(suggestions: FolderSuggestions, account: str, email_id: str) -> str:
    if not _ID.fullmatch(email_id):
        raise not_found("Only an email of an inbox gets a folder suggestion.")
    try:
        return suggestions.box(account).name
    except ToolError as exc:
        raise not_found("No such mail account.") from exc


async def _current(
    suggestions: FolderSuggestions, account: str, email_id: str
) -> Suggestion | None:
    try:
        return await suggestions.suggest(account, email_id)
    except ToolError as exc:
        raise HubError(502, "upstream", str(exc)) from exc


async def _chosen(
    request: Request, account: str, email_id: str
) -> tuple[FolderSuggestions, Suggestion]:
    """The suggestion the app's body names, still the one the server would make."""
    suggestions = _suggestions(request)
    name = _email(suggestions, account, email_id)
    body = await read_json(request)
    token = body.get("id")
    if not isinstance(token, str) or not _TOKEN.fullmatch(token):
        raise invalid("id", "id is the suggestion's id from GET folder-suggestion.")
    found = suggestions.cached(name, email_id) or await _current(suggestions, name, email_id)
    if found is None or found.token != token:
        raise HubError(
            409,
            "suggestion_changed",
            "This suggestion no longer stands: ask for the email's suggestion again.",
        )
    return suggestions, found


def _shown(
    suggestions: FolderSuggestions, found: Suggestion | None, language: str
) -> dict[str, Any]:
    return {"suggestion": suggestions.as_json(found, language) if found else None}


@router.get("/mail/{account}/{email_id}/folder-suggestion")
async def folder_suggestion(
    account: str, email_id: str, request: Request, _me: AppDevice
) -> Response:
    suggestions = _suggestions(request)
    name = _email(suggestions, account, email_id)
    found = await _current(suggestions, name, email_id)
    return respond(request, _shown(suggestions, found, language_of(request)))


@router.post("/mail/{account}/{email_id}/folder-suggestion/accept")
async def accept_folder_suggestion(
    account: str, email_id: str, request: Request, me: AppDevice
) -> Response:
    suggestions, found = await _chosen(request, account, email_id)
    try:
        filed = await suggestions.accept(found)
    except ToolError as exc:
        raise HubError(409, "not_filed", str(exc)) from exc
    log.info("Folder suggestion accepted by %s: %s %s", me.id, found.account, found.reason)
    # The second acceptance for this sender and folder offers the rule (mail_automations.py).
    due = suggestions.accepted(found.account, filed["folder"], filed["account"], found.sender)
    automations: MailAutomations | None = getattr(request.app.state, "mail_automations", None)
    offer = automations.offer_json(due, language_of(request)) if due and automations else None
    return respond(request, {"filed": filed, "offer": offer})


@router.post("/mail/{account}/{email_id}/folder-suggestion/dismiss")
async def dismiss_folder_suggestion(
    account: str, email_id: str, request: Request, me: AppDevice
) -> Response:
    suggestions, found = await _chosen(request, account, email_id)
    suggestions.dismiss(found.sender)
    log.info("Folder suggestion dismissed by %s", me.id)
    return respond(request, {"suggestion": None})
