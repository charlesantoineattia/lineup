"""What the assistant thought about at night, in the Lineup app (docs/hub-api.md §22).

The app reads the nights as dreams.py and foresight.py keep them: last night's dream, the
ones before, the facts a night would keep, and the idea the night proposed for the morning
after (with foresight on). Nothing is made up here: a night that left nothing is not
listed, and the actions are those the stores know:

- a dream or an idea is kept or dropped (the next nights see the answer, as they see an
  idea taken up or not); turning one into a reminder is the app's own reminder form,
  prefilled, which the user saves (§6.1);
- a fact the night would keep goes to the memory only on the user's tap, through the
  memory's own ``remember`` and its guards, or is dropped; either way the briefing no
  longer asks about it.

A dream's proposal (its line starting with ``→``) is shown apart; nothing here runs it.
"""

from __future__ import annotations

import logging
from datetime import UTC, date, datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Request, Response

from lineup_agent.dreams import KEEP_DREAMS, PROPOSAL_MARK, Dreamer
from lineup_agent.foresight import Foresight
from lineup_agent.hub import (
    ROUTE,
    AppDevice,
    HubError,
    RateLimiter,
    choice_field,
    invalid,
    not_found,
    read_json,
    respond,
)
from lineup_agent.hub_portrait import fact_id, now, spend
from lineup_agent.hub_store import iso
from lineup_agent.tools.base import ToolError
from lineup_agent.tools.memory import Memory

log = logging.getLogger(__name__)

router = APIRouter(prefix=ROUTE, include_in_schema=False)

WRITES_PER_MINUTE = 30
DEFAULT_DAYS = 30
ANSWERS = ("kept", "dropped")


def _limiter(request: Request) -> RateLimiter:
    limiter = getattr(request.app.state, "hub_dreams_limiter", None)
    if limiter is None:
        limiter = request.app.state.hub_dreams_limiter = RateLimiter(WRITES_PER_MINUTE, 60)
    return limiter


def _dreamer(request: Request) -> Dreamer:
    dreamer: Dreamer | None = getattr(request.app.state, "dreamer", None)
    if dreamer is None:
        raise not_found("The night dreams are off on this server (DREAMS_ENABLED).")
    return dreamer


def instant(local: Any, tz: ZoneInfo) -> str | None:
    """A moment the stores keep as local ``YYYY-MM-DD HH:MM``, as an instant (API §1)."""
    if not isinstance(local, str) or not local:
        return None
    try:
        moment = datetime.strptime(local[:16], "%Y-%m-%d %H:%M").replace(tzinfo=tz)
    except ValueError:
        return None
    return iso(moment.astimezone(UTC))


def split_dream(text: str) -> tuple[str | None, str | None]:
    """The dream's words, and its proposal (the line starting with →) apart."""
    lines = text.splitlines()
    proposal = next((ln for ln in lines if ln.startswith(PROPOSAL_MARK)), None)
    words = "\n".join(ln for ln in lines if ln is not proposal).strip()
    asked = proposal.removeprefix(PROPOSAL_MARK).strip() if proposal else ""
    return words or None, asked or None


def _answer(record: dict[str, Any]) -> str | None:
    answer = record.get("answer")
    return answer if answer in ANSWERS else None


def idea_json(day: str, idea: dict[str, Any], tz: ZoneInfo) -> dict[str, Any]:
    return {
        "morning": day,
        "text": idea["text"],
        "told_at": instant(idea.get("told"), tz),
        "taken": idea.get("taken") if isinstance(idea.get("taken"), bool) else None,
        "answer": _answer(idea),
    }


def night_json(
    night: str, dream: dict[str, Any] | None, idea: dict[str, Any] | None, tz: ZoneInfo
) -> dict[str, Any]:
    dream = dream or {}
    words, proposal = split_dream(str(dream.get("text") or ""))
    answered = dream.get("facts_answered") or {}
    facts = [
        {
            "id": fact_id(night, fact),
            "text": fact,
            "answer": (answered.get(fact) or {}).get("answer"),
        }
        for fact in dream.get("keep") or []
    ]
    morning = (date.fromisoformat(night) + timedelta(days=1)).isoformat()
    return {
        "night": night,
        "text": words,
        "proposal": proposal,
        "told_at": instant(dream.get("told"), tz),
        "answer": _answer(dream) if words or proposal else None,
        "facts": facts,
        "idea": idea_json(morning, idea, tz) if idea else None,
    }


def _ideas(request: Request, until: date) -> dict[str, dict[str, Any]]:
    """The ideas by the night before their morning, with foresight on."""
    foresight: Foresight | None = getattr(request.app.state, "foresight", None)
    if foresight is None:
        return {}
    return {
        (date.fromisoformat(day) - timedelta(days=1)).isoformat(): idea
        for day, idea in foresight.book.ideas(until)
        if idea.get("text")
    }


def nights_json(request: Request, days: int) -> dict[str, Any]:
    dreamer = _dreamer(request)
    tz = ZoneInfo(request.app.state.settings.timezone)
    today = now(request).date()
    since = (today - timedelta(days=days)).isoformat()
    dreams = {str(d["night"]): d for d in dreamer.book.nights() if str(d.get("night")) >= since}
    ideas = {n: i for n, i in _ideas(request, today).items() if n >= since}
    nights = [
        night_json(night, dreams.get(night), ideas.get(night), tz)
        for night in sorted(set(dreams) | set(ideas), reverse=True)
    ]
    last = (today - timedelta(days=1)).isoformat()
    return {
        "today": today.isoformat(),
        "last_night": next((n for n in nights if n["night"] == last), None),
        "nights": nights,
        "ideas": getattr(request.app.state, "foresight", None) is not None,
    }


def _night_of(request: Request, night: str) -> dict[str, Any]:
    tz = ZoneInfo(request.app.state.settings.timezone)
    dream = _dreamer(request).book.night(night)
    idea = _ideas(request, now(request).date()).get(night)
    if not (dream and (dream.get("text") or dream.get("keep"))) and idea is None:
        raise not_found("No such night.")
    return {"night": night_json(night, dream, idea, tz)}


def _night(value: str) -> str:
    try:
        return date.fromisoformat(value).isoformat() if len(value) == 10 else ""
    except ValueError:
        return ""


def _stamp(request: Request) -> str:
    return now(request).strftime("%Y-%m-%d %H:%M")


def _refresh(request: Request) -> None:
    if (push := getattr(request.app.state, "hub_push", None)) is not None:
        push.refresh_devices({"dreams", "portrait"}, [])


@router.get("/dreams")
async def read_dreams(request: Request, _me: AppDevice) -> Response:
    raw = request.query_params.get("days", str(DEFAULT_DAYS))
    if not raw.isdigit() or not 1 <= int(raw) <= KEEP_DREAMS:
        raise HubError(400, "bad_request", f"days is a whole number from 1 to {KEEP_DREAMS}.")
    return respond(request, nights_json(request, int(raw)))


@router.post("/dreams/{night}/answer")
async def answer_dream(night: str, request: Request, me: AppDevice) -> Response:
    """The user keeps the night's dream or drops it."""
    book = _dreamer(request).book
    body = await read_json(request)
    answer = choice_field(body, "answer", ANSWERS)
    day = _night(night)
    dream = book.night(day) if day else None
    if dream is None or not dream.get("text"):
        raise not_found("No dream that night.")
    spend(request, me.id, _limiter(request))
    book.answer(day, answer, _stamp(request))
    log.info("Dream of %s %s from %s", day, answer, me.id)
    _refresh(request)
    return respond(request, _night_of(request, day))


@router.post("/dreams/{night}/facts/{fact}")
async def answer_fact(night: str, fact: str, request: Request, me: AppDevice) -> Response:
    """``kept``: the memory remembers the fact, with its own guards; ``dropped``: it is
    not asked about again."""
    book = _dreamer(request).book
    body = await read_json(request)
    answer = choice_field(body, "answer", ANSWERS)
    day = _night(night)
    dream = book.night(day) if day else None
    found = next((f for f in (dream or {}).get("keep") or [] if fact_id(day, f) == fact), None)
    if found is None:
        raise not_found("No such fact that night.")
    if ((dream or {}).get("facts_answered") or {}).get(found):
        raise HubError(409, "answered", "This fact was already answered.")
    memory: Memory | None = getattr(request.app.state, "memory", None)
    if answer == "kept" and memory is None:
        raise HubError(
            409,
            "not_set_up",
            "The memory is off on this server (MEMORY_STORE).",
            extra={"missing": "MEMORY_STORE"},
        )
    spend(request, me.id, _limiter(request))
    if answer == "kept" and memory is not None:
        try:
            await memory.remember(found)
        except ToolError as exc:
            raise invalid("answer", str(exc)) from exc
    book.answer_fact(day, found, answer, _stamp(request))
    log.info("A fact of the night of %s %s from %s", day, answer, me.id)
    _refresh(request)
    return respond(request, _night_of(request, day))


@router.post("/dreams/{night}/idea")
async def answer_idea(night: str, request: Request, me: AppDevice) -> Response:
    """The user keeps the idea proposed the morning after ``night``, or drops it."""
    _dreamer(request)
    foresight: Foresight | None = getattr(request.app.state, "foresight", None)
    body = await read_json(request)
    answer = choice_field(body, "answer", ANSWERS)
    day = _night(night)
    if foresight is None or not day:
        raise not_found("No idea that night.")
    spend(request, me.id, _limiter(request))
    morning = date.fromisoformat(day) + timedelta(days=1)
    try:
        foresight.book.answer_idea(morning, answer, _stamp(request))
    except KeyError as exc:
        raise not_found("No idea that night.") from exc
    log.info("The idea of %s %s from %s", morning, answer, me.id)
    _refresh(request)
    return respond(request, _night_of(request, day))
