"""What the assistant learned about the user, in the Lineup app (docs/hub-api.md §21).

One screen reads it whole: the portrait the night writes (foresight.py), the one adopted and
the one that waits, line by line; the memory's facts (tools/memory.py); the facts a night
would keep that wait for the user's yes (dreams.py); and how well the night guesses the
user's days. Every change is a tap of the user's (an app token is the user, as for every
other route) and goes through the stores the assistant's own tools use, with their guards:

- a waiting portrait is adopted only with the ``rev`` of the text the app showed whole, so
  what is adopted is what the user read; they may drop or reword lines first, and a line
  keeps no link or address, as the night's own;
- a fact is reworded or forgotten as one exact line of the memory, with ``remember``'s
  guards (no password, key or token);
- nothing the model wrote becomes a fact here: the facts a night would keep are only shown,
  and kept or dropped through ``POST /dreams/{night}/facts/{id}`` (hub_dreams.py).
"""

from __future__ import annotations

import hashlib
import logging
from datetime import date, datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Request, Response

from lineup_agent.dreams import DreamBook, open_facts, without_links
from lineup_agent.foresight import (
    MAX_PROFILE_CHARS,
    RECORD_DAYS,
    SHOWN_RECORD_DAYS,
    SURE,
    Foresight,
    Profile,
)
from lineup_agent.hub import (
    ROUTE,
    AppDevice,
    HubError,
    RateLimiter,
    changed_elsewhere,
    invalid,
    not_found,
    read_json,
    respond,
    text_field,
)
from lineup_agent.hub_features import listed
from lineup_agent.tools.base import ToolError
from lineup_agent.tools.memory import MAX_FACT_CHARS, Memory, fact_parts

log = logging.getLogger(__name__)

router = APIRouter(prefix=ROUTE, include_in_schema=False)

WRITES_PER_MINUTE = 30
MAX_LINE_CHARS = 300
# The nights whose facts to keep the screen lists, as the briefing would have asked.
TO_KEEP_NIGHTS = 14


def _limiter(request: Request) -> RateLimiter:
    limiter = getattr(request.app.state, "hub_portrait_limiter", None)
    if limiter is None:
        limiter = request.app.state.hub_portrait_limiter = RateLimiter(WRITES_PER_MINUTE, 60)
    return limiter


def spend(request: Request, device: str, limiter: RateLimiter | None = None) -> None:
    """One write of the device's; too many in a minute is ``429``."""
    wait = (limiter or _limiter(request)).wait(device)
    if wait:
        raise HubError(
            429,
            "rate_limited",
            "Too many changes: try again in a minute.",
            headers={"Retry-After": str(wait)},
        )


def short_hash(*parts: str) -> str:
    return hashlib.sha256("\n".join(parts).encode()).hexdigest()[:12]


# --- The portrait, line by line ----------------------------------------------------------


def portrait_lines(text: str) -> list[tuple[str | None, str, str]]:
    """``(heading, id, line)`` for each line of a portrait under its ``## `` heading; the
    id stays the same while the line and its heading do."""
    found: list[tuple[str | None, str, str]] = []
    heading: str | None = None
    seen: dict[str, int] = {}
    for raw in text.splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("#"):
            heading = line.lstrip("#").strip() or None
            continue
        key = f"{heading or ''}\n{line}"
        seen[key] = seen.get(key, 0) + 1
        found.append((heading, "p_" + short_hash(key, str(seen[key])), line))
    return found


def _words(line: str) -> str:
    for marker in ("- ", "* ", "• "):
        if line.startswith(marker):
            return line[len(marker) :].strip()
    return line


def sections(text: str) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for heading, item_id, line in portrait_lines(text):
        if not out or out[-1]["title"] != heading:
            out.append({"title": heading, "items": []})
        out[-1]["items"].append({"id": item_id, "text": _words(line)})
    return out


def rebuilt(text: str, drop: set[str], edits: dict[str, str]) -> str:
    """The portrait with the lines ``drop`` names left out and those ``edits`` names
    reworded; a heading left with no line goes too."""
    blocks: list[tuple[str | None, list[str]]] = []
    for heading, item_id, line in portrait_lines(text):
        if item_id in drop:
            continue
        if item_id in edits:
            line = f"- {edits[item_id]}" if _words(line) != line else edits[item_id]
        if not blocks or blocks[-1][0] != heading:
            blocks.append((heading, []))
        blocks[-1][1].append(line)
    parts = ["\n".join(([f"## {heading}"] if heading else []) + lines) for heading, lines in blocks]
    return "\n\n".join(parts).strip()


def text_rev(*parts: str) -> str:
    return hashlib.sha256("\n".join(parts).encode()).hexdigest()[:16]


def portrait_json(profile: Profile) -> dict[str, Any]:
    adopted = profile.text()
    pending = profile.pending()
    return {
        "adopted": {
            "since": profile.since() or None,
            "rev": text_rev(adopted),
            "sections": sections(adopted),
        }
        if adopted
        else None,
        "waiting": {
            "night": pending.get("day") or None,
            "what_moved": pending.get("changes") or None,
            "rev": text_rev(str(pending["text"]), str(pending.get("day") or "")),
            "sections": sections(str(pending["text"])),
        }
        if pending
        else None,
    }


# --- The memory, the facts to keep, the guesses --------------------------------------------


async def memory_json(memory: Memory) -> dict[str, Any]:
    try:
        lines = [line for line in (await memory.read()).splitlines() if line.startswith("- ")]
    except ToolError as exc:
        log.warning("The memory could not be read for the app: %s", exc)
        return {"facts": [], "unavailable": True}
    facts = []
    for line in (line.rstrip() for line in lines):
        words, since, until = fact_parts(line)
        if words:
            facts.append(
                {"id": "f_" + short_hash(line), "text": words, "since": since, "until": until}
            )
    return {"facts": facts, "unavailable": False}


def fact_id(night: str, fact: str) -> str:
    return "k_" + short_hash(night, fact)


def to_keep(book: DreamBook, today: date) -> list[dict[str, Any]]:
    since = (today - timedelta(days=TO_KEEP_NIGHTS)).isoformat()
    return [
        {"id": fact_id(str(dream["night"]), fact), "night": dream["night"], "text": fact}
        for dream in book.nights()
        if str(dream.get("night", "")) >= since
        for fact in open_facts(dream)
    ]


def guesses_json(foresight: Foresight, today: date) -> dict[str, Any]:
    book = foresight.book
    hits, checked = book.record(today)
    sure_hits, sure = book.record(today, SURE)
    reliable, _, _ = foresight.reliable(today - timedelta(days=1))
    recent = [
        {
            "day": name,
            "what": guess["what"],
            "confidence": guess.get("confidence", 0),
            "came_true": guess.get("hit"),
        }
        for name, day in reversed(book.last(today - timedelta(days=1), SHOWN_RECORD_DAYS))
        for guess in day.get("expected") or []
    ]
    return {
        "days": RECORD_DAYS,
        "checked": checked,
        "came_true": hits,
        "sure_checked": sure,
        "sure_came_true": sure_hits,
        "sure_from": SURE,
        "told_in_the_briefing": reliable,
        "today": [
            {"what": g["what"], "confidence": g.get("confidence", 0)}
            for g in book.day(today).get("expected") or []
        ],
        "recent": recent,
    }


# --- Routes ------------------------------------------------------------------------------


def _profile(request: Request) -> Profile | None:
    return getattr(request.app.state, "profile", None)


def _memory(request: Request) -> Memory | None:
    return getattr(request.app.state, "memory", None)


def _served(request: Request) -> None:
    if _profile(request) is None and _memory(request) is None:
        raise not_found("The portrait is off on this server: no memory nor foresight.")


def now(request: Request) -> datetime:
    """The server's local time (TIMEZONE), for the nights' days."""
    return datetime.now(ZoneInfo(request.app.state.settings.timezone))


def _today(request: Request) -> date:
    return now(request).date()


async def everything(request: Request) -> dict[str, Any]:
    _served(request)
    profile, memory = _profile(request), _memory(request)
    foresight: Foresight | None = getattr(request.app.state, "foresight", None)
    dreamer = getattr(request.app.state, "dreamer", None)
    today = _today(request)
    # Kept or dropped on the dreams' routes: listed only while those are served.
    dreams = dreamer is not None and "dreams" in listed(request.app)
    return {
        "portrait": portrait_json(profile) if profile else None,
        "memory": await memory_json(memory) if memory else None,
        "to_keep": to_keep(dreamer.book, today) if dreams else [],
        "guesses": guesses_json(foresight, today) if foresight else None,
    }


def _held_profile(request: Request) -> Profile:
    _served(request)
    profile = _profile(request)
    if profile is None:
        raise not_found("The portrait is off on this server (FORESIGHT_ENABLED).")
    return profile


def _held_memory(request: Request) -> Memory:
    _served(request)
    memory = _memory(request)
    if memory is None:
        raise not_found("The memory is off on this server (MEMORY_STORE).")
    return memory


def portrait_line(key: str, value: Any) -> str:
    """A line the user wrote for the portrait: one line, no link nor address in it."""
    text = text_field({key: value}, key, MAX_LINE_CHARS, required=True) or ""
    if without_links(text) != text:
        raise invalid(key, "A line of the portrait keeps no link nor address.")
    return text


def _adopt_form(body: dict[str, Any], waiting: str) -> tuple[set[str], dict[str, str]]:
    ids = {item_id for _, item_id, _ in portrait_lines(waiting)}
    drop = body.get("drop", [])
    if not isinstance(drop, list) or not all(isinstance(i, str) for i in drop):
        raise invalid("drop", "drop is a list of line ids.")
    edits = body.get("edits", {})
    if not isinstance(edits, dict):
        raise invalid("edits", "edits maps line ids to their new words.")
    unknown = [i for i in [*drop, *edits] if i not in ids]
    if unknown:
        raise invalid("drop" if unknown[0] in drop else "edits", f"No line {unknown[0]}.")
    return set(drop), {i: portrait_line("edits", v) for i, v in edits.items()}


def _refresh(request: Request) -> None:
    if (push := getattr(request.app.state, "hub_push", None)) is not None:
        push.refresh_devices({"portrait"}, [])


@router.get("/portrait")
async def read_portrait(request: Request, _me: AppDevice) -> Response:
    return respond(request, await everything(request))


@router.post("/portrait/adopt")
async def adopt_portrait(request: Request, me: AppDevice) -> Response:
    """The waiting portrait the app showed whole (``rev``) becomes the one every request
    reads, with the lines the user dropped or reworded."""
    profile = _held_profile(request)
    body = await read_json(request)
    pending = profile.pending()
    if pending is None:
        raise HubError(409, "nothing_waiting", "No portrait waits to be adopted.")
    text = str(pending["text"])
    if body.get("rev") != text_rev(text, str(pending.get("day") or "")):
        raise changed_elsewhere(portrait_json(profile))
    drop, edits = _adopt_form(body, text)
    adopted = rebuilt(text, drop, edits) if drop or edits else text
    if not adopted:
        raise invalid("drop", "Every line is dropped: drop the portrait instead.")
    if len(adopted) > MAX_PROFILE_CHARS:
        raise invalid("edits", f"The portrait is at most {MAX_PROFILE_CHARS} characters.")
    spend(request, me.id)
    moment = now(request)
    # The rev proves the app showed this very text whole: the user read it.
    profile.mark_asked(moment.strftime("%Y-%m-%d %H:%M"))
    profile.adopt(moment.date().isoformat(), adopted if drop or edits else None)
    log.info(
        "Portrait adopted from %s (%d lines dropped, %d reworded)", me.id, len(drop), len(edits)
    )
    _refresh(request)
    return respond(request, await everything(request))


@router.post("/portrait/drop")
async def drop_waiting_portrait(request: Request, me: AppDevice) -> Response:
    profile = _held_profile(request)
    body = await read_json(request)
    pending = profile.pending()
    if pending is not None:
        if body.get("rev") != text_rev(str(pending["text"]), str(pending.get("day") or "")):
            raise changed_elsewhere(portrait_json(profile))
        spend(request, me.id)
        profile.drop_pending()
        log.info("Waiting portrait dropped from %s", me.id)
        _refresh(request)
    return respond(request, await everything(request))


@router.delete("/portrait/adopted")
async def forget_portrait(request: Request, me: AppDevice) -> Response:
    """No portrait read by the requests any more; one that waits stays."""
    profile = _held_profile(request)
    spend(request, me.id)
    if profile.text():
        profile.forget()
        log.info("Adopted portrait forgotten from %s", me.id)
        _refresh(request)
    return respond(request, await everything(request))


def _adopted_line(profile: Profile, item_id: str) -> str:
    text = profile.text()
    if not any(i == item_id for _, i, _ in portrait_lines(text)):
        raise not_found("No such line in the adopted portrait: it changed meanwhile.")
    return text


@router.patch("/portrait/items/{item_id}")
async def reword_portrait_line(item_id: str, request: Request, me: AppDevice) -> Response:
    profile = _held_profile(request)
    body = await read_json(request)
    text = _adopted_line(profile, item_id)
    words = portrait_line("text", body.get("text"))
    spend(request, me.id)
    changed = rebuilt(text, set(), {item_id: words})
    if len(changed) > MAX_PROFILE_CHARS:
        raise invalid("text", f"The portrait is at most {MAX_PROFILE_CHARS} characters.")
    profile.edit(changed)
    _refresh(request)
    return respond(request, await everything(request))


@router.delete("/portrait/items/{item_id}")
async def forget_portrait_line(item_id: str, request: Request, me: AppDevice) -> Response:
    profile = _held_profile(request)
    text = _adopted_line(profile, item_id)
    spend(request, me.id)
    profile.edit(rebuilt(text, {item_id}, {}))
    _refresh(request)
    return respond(request, await everything(request))


async def _fact_line(memory: Memory, fact: str) -> str:
    try:
        lines = await memory.lines()
    except ToolError as exc:
        raise HubError(502, "upstream", str(exc)) from exc
    line = next((line for line in lines if "f_" + short_hash(line) == fact), None)
    if line is None:
        raise not_found("No such fact in the memory: it changed meanwhile.")
    return line


@router.patch("/portrait/facts/{fact}")
async def reword_fact(fact: str, request: Request, me: AppDevice) -> Response:
    memory = _held_memory(request)
    body = await read_json(request)
    words = text_field(body, "text", MAX_FACT_CHARS, required=True) or ""
    line = await _fact_line(memory, fact)
    spend(request, me.id)
    try:
        changed = await memory.replace_line(line, words)
    except ToolError as exc:
        raise invalid("text", str(exc)) from exc
    if changed is None:
        raise not_found("No such fact in the memory: it changed meanwhile.")
    log.info("A fact of the memory reworded from %s", me.id)
    _refresh(request)
    return respond(request, await everything(request))


@router.delete("/portrait/facts/{fact}")
async def forget_fact(fact: str, request: Request, me: AppDevice) -> Response:
    memory = _held_memory(request)
    line = await _fact_line(memory, fact)
    spend(request, me.id)
    try:
        await memory.forget_line(line)
    except ToolError as exc:
        raise HubError(502, "upstream", str(exc)) from exc
    log.info("A fact of the memory forgotten from %s", me.id)
    _refresh(request)
    return respond(request, await everything(request))
