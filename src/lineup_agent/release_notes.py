"""A release's notes for the people who use it (release-notes/<version>.json, docs/updates.md):
three to six short lines in plain words, in each language the apps speak, read by the
assistant when it proposes the update in the user's chat.

    {"version": "1.4.0", "notes": {"en": [...], "fr": [...], "es": [...], "zh-Hans": [...]}}

``problems`` says what is wrong with a file (scripts/release_notes.py and the release workflow
refuse a tag with any); ``lines`` picks the user's language. Standard library only: the
release check runs it before anything is installed.
"""

from __future__ import annotations

import json
import re
from typing import Any

# Every release speaks these; another language may be added, never one left out.
LANGUAGES = ("en", "fr", "es", "zh-Hans")
MIN_LINES, MAX_LINES = 3, 6
MAX_CHARS = 160
_VERSION = re.compile(r"\d+\.\d+\.\d+")
_LANGUAGE = re.compile(r"[a-z]{2,3}(-[A-Za-z]{2,8})?")
# Words for developers, not for the people the notes are for.
JARGON = re.compile(
    r"\b(PR|PRs|pull request|API|CI|refactor\w*|endpoints?|commits?|merged?|bump\w*|"
    r"dependenc(y|ies)|Docker|containers?|stack trace|TODO|FIXME)\b",
    flags=re.IGNORECASE,
)
# Markup the chats would show as it is.
_MARKUP = re.compile(r"[`*_#<>\[\]]|https?://")


def problems(data: Any, version: str | None = None) -> list[str]:
    """What keeps ``data`` from being a release's notes; empty when it is fine."""
    if not isinstance(data, dict):
        return ["not a JSON object"]
    wrong: list[str] = []
    if data.get("draft"):
        wrong.append('still a draft: edit the lines, then remove "draft"')
    found = data.get("version")
    if not isinstance(found, str) or not _VERSION.fullmatch(found):
        wrong.append("version: MAJOR.MINOR.PATCH")
    elif version is not None and found != version:
        wrong.append(f"version: {found}, not {version}")
    notes = data.get("notes")
    if not isinstance(notes, dict):
        return [*wrong, "notes: an object of languages"]
    for language in LANGUAGES:
        if language not in notes:
            wrong.append(f"notes: no {language}")
    counts = set()
    for language, items in notes.items():
        if not isinstance(language, str) or not _LANGUAGE.fullmatch(language):
            wrong.append(f"notes: {language!r} is not a language code")
            continue
        if not isinstance(items, list) or not MIN_LINES <= len(items) <= MAX_LINES:
            wrong.append(f"{language}: {MIN_LINES} to {MAX_LINES} lines")
            continue
        counts.add(len(items))
        for number, item in enumerate(items, 1):
            where = f"{language} line {number}"
            if not isinstance(item, str) or not item.strip():
                wrong.append(f"{where}: empty")
                continue
            if len(item) > MAX_CHARS:
                wrong.append(f"{where}: over {MAX_CHARS} characters")
            if not item.isprintable() or item != item.strip():
                wrong.append(f"{where}: a line break or a control character")
            if _MARKUP.search(item):
                wrong.append(f"{where}: markup or a link (plain words only)")
            if jargon := JARGON.search(item):
                wrong.append(f"{where}: {jargon.group(0)!r} is a word for developers")
    if len(counts) > 1:
        wrong.append("every language says the same lines: not as many in each")
    return wrong


def parse(text: str, version: str | None = None) -> dict[str, list[str]]:
    """The notes of a file, checked; ValueError naming the first problem."""
    data = json.loads(text)
    wrong = problems(data, version)
    if wrong:
        raise ValueError(wrong[0])
    return {language: list(items) for language, items in data["notes"].items()}


def lines(notes: dict[str, list[str]], language: str) -> list[str]:
    """The lines in ``language``, else in its base language (``zh`` for ``zh-Hans``), else
    in English."""
    if language in notes:
        return notes[language]
    base = language.split("-")[0]
    for code, items in notes.items():
        if code.split("-")[0] == base:
            return items
    return notes.get("en", [])
