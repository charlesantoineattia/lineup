"""Standing approvals: a few reversible writes the user keeps approving run without a go.

A request that read others' content (an email, a page) parks its writes for the user's go,
as that content could be steering the model. For a handful of writes that are reversible,
send nothing out and stay inside the user's own accounts (``ELIGIBLE``), the user may give
a standing approval instead: a grant fixes the parts of the call that matter (its pattern:
the folder an email goes to, the list of a reminder), while the item it acts on varies.

- Counting: run_proposals counts every write of ``ELIGIBLE`` the user approved as shown,
  under its pattern; a decline (cancel, drop, expiry) resets that pattern's count. At the
  threshold the code, never the model, asks once in a chat choice whose words it writes.
- Granting: only the user's own tap in that choice, or their own message through
  grant_standing_approval, which always waits for their go as allow_task_jobs does. "No"
  means the pattern is never asked about again.
- Applying (ToolRegistry.run): only where the request's reads alone would park the call,
  never after a page or a result that spoke to an assistant, never for a write that only
  the user's own message may ask for in a scheduled task, never beyond the exact pattern.

The model never writes a grant's pattern: it comes from the call's arguments as the tool
reads them (``Tool.pattern``), compared exactly.
"""

from __future__ import annotations

import json
import logging
import os
import secrets
import unicodedata
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from intelligent_home_agent.chat import same_message
from intelligent_home_agent.i18n import Strings, strings

log = logging.getLogger(__name__)

DEFAULT_THRESHOLD = 3
MIN_THRESHOLD, MAX_THRESHOLD = 2, 10
# Folder and list names are the user's, but shown as data: quoted and cut.
SHOWN_CHARS = 60
VALUE_LIMIT = 200
MAX_GRANTS = 50
MAX_COUNTED = 200
MAX_ASKS = 20
# Who gave a grant: a tap in the code's question, the user's message, the Lineup app.
SOURCES = ("vote", "message", "app")
# What the code's question may hold, whatever the chat.
MAX_QUESTION_CHARS = 250

Pattern = dict[str, str]


def shown(value: str) -> str:
    """A name of the user's, on one line, without what could pass for the code's quotes."""
    text = "".join(c for c in " ".join(value.split()) if c.isprintable() and c not in '«»“”"[]')
    return text if len(text) <= SHOWN_CHARS else text[: SHOWN_CHARS - 1] + "…"


@dataclass(frozen=True)
class Eligible:
    # The arguments a grant fixes; the others (the email, the reminder) vary.
    keys: tuple[str, ...]
    # The rule in the user's words.
    rule: Callable[[Strings, Pattern], str]


def _move_rule(s: Strings, p: Pattern) -> str:
    rule = s.autonomy_rule_move.format(folder=shown(p["folder"]), to_account=shown(p["to_account"]))
    if p["account"] != p["to_account"]:
        rule += s.autonomy_rule_move_from.format(account=shown(p["account"]))
    return rule


# Reversible, nothing sent, inside the user's own accounts. Never drafts, sending,
# deleting, paying, connectors, drives, memory, tasks, home devices or coding jobs.
# Adding one is a deliberate change: tests/test_autonomy.py freezes this list.
ELIGIBLE: dict[str, Eligible] = {
    "move_email": Eligible(("account", "folder", "to_account"), _move_rule),
    "flag_email": Eligible(
        ("account",), lambda s, p: s.autonomy_rule_flag.format(account=shown(p["account"]))
    ),
    "complete_reminder": Eligible(
        ("list",), lambda s, p: s.autonomy_rule_complete.format(list=shown(p["list"]))
    ),
}


def normalized(tool: str, pattern: Any) -> Pattern | None:
    """The pattern as kept and compared: exactly the tool's keys, each a visible, non-empty
    string (NFC); None for a tool that is not eligible or a pattern of another shape."""
    spec = ELIGIBLE.get(tool)
    if spec is None or not isinstance(pattern, dict) or set(pattern) != set(spec.keys):
        return None
    out: Pattern = {}
    for key in spec.keys:
        value = pattern[key]
        if not isinstance(value, str):
            return None
        value = unicodedata.normalize("NFC", value)
        if not value.strip() or len(value) > VALUE_LIMIT or not value.isprintable():
            return None
        out[key] = value
    return out


def _now(clock: Callable[[], datetime]) -> str:
    return clock().astimezone(UTC).replace(microsecond=0).isoformat().replace("+00:00", "Z")


class Autonomy:
    """The grants, the patterns being counted and those the user said no to, in one file.
    It is the registry's ``Standing`` (tools/base.py)."""

    def __init__(
        self,
        file: Path,
        language: str = "en",
        threshold: int = DEFAULT_THRESHOLD,
        clock: Callable[[], datetime] = lambda: datetime.now(UTC),
    ) -> None:
        if not MIN_THRESHOLD <= threshold <= MAX_THRESHOLD:
            raise ValueError(f"threshold must be {MIN_THRESHOLD} to {MAX_THRESHOLD}")
        self._file = file
        self._s = strings(language)
        self._clock = clock
        # The app's switch and threshold, once it wrote them; until then, on and the
        # setting's threshold (STANDING_APPROVALS_THRESHOLD).
        self._seed_threshold = threshold
        self.state: dict[str, Any] = {
            "settings": {},
            "grants": [],
            "counts": [],
            "declined": [],
            "asks": [],
        }
        try:
            saved = json.loads(file.read_text(encoding="utf-8"))
        except FileNotFoundError:
            saved = None
        except (OSError, ValueError) as exc:
            log.warning("Standing approvals unreadable, starting empty: %s", exc)
            saved = None
        if isinstance(saved, dict):
            for key, value in saved.items():
                if key in self.state and isinstance(value, type(self.state[key])):
                    self.state[key] = value

    # --- Settings -----------------------------------------------------------------------

    @property
    def enabled(self) -> bool:
        """Off: no grant applies and nothing is counted or asked; the grants are kept."""
        return self.state["settings"].get("enabled", True) is not False

    @property
    def threshold(self) -> int:
        value = self.state["settings"].get("threshold", self._seed_threshold)
        if isinstance(value, bool) or not isinstance(value, int):
            return self._seed_threshold
        return min(max(value, MIN_THRESHOLD), MAX_THRESHOLD)

    def settings(self) -> dict[str, Any]:
        return {"enabled": self.enabled, "threshold": self.threshold}

    def set_settings(self, enabled: bool | None = None, threshold: int | None = None) -> None:
        if threshold is not None and not MIN_THRESHOLD <= threshold <= MAX_THRESHOLD:
            raise ValueError(f"threshold must be {MIN_THRESHOLD} to {MAX_THRESHOLD}")
        if enabled is not None:
            self.state["settings"]["enabled"] = enabled
        if threshold is not None:
            self.state["settings"]["threshold"] = threshold
        self.save()

    def save(self) -> None:
        self._file.parent.mkdir(parents=True, exist_ok=True)
        tmp = self._file.with_name(self._file.name + ".tmp")
        tmp.write_text(json.dumps(self.state, ensure_ascii=False), encoding="utf-8")
        os.chmod(tmp, 0o600)
        tmp.replace(self._file)

    def rule(self, tool: str, pattern: Pattern) -> str:
        return ELIGIBLE[tool].rule(self._s, pattern)

    def label(self, tool: str) -> str:
        return self._s.autonomy_labels.get(tool, tool)

    # --- Grants -------------------------------------------------------------------------

    @staticmethod
    def _is(entry: dict[str, Any], tool: str, pattern: Pattern) -> bool:
        return entry.get("tool") == tool and entry.get("pattern") == pattern

    def grants(self) -> list[dict[str, Any]]:
        return [g for g in self.state["grants"] if normalized(g.get("tool"), g.get("pattern"))]

    def granted(self, tool: str, pattern: Pattern) -> dict[str, Any] | None:
        return next((g for g in self.grants() if self._is(g, tool, pattern)), None)

    def grant_for(self, tool: str, pattern: Pattern) -> dict[str, Any] | None:
        """The grant that lets this call run without a go now, if any."""
        if not self.enabled or normalized(tool, pattern) != pattern:
            return None
        return self.granted(tool, pattern)

    def grant(self, tool: str, pattern: Pattern, source: str, poll: str = "") -> dict[str, Any]:
        """Only ever called on the user's own answer: their tap, their message's go. A
        grant already there is returned as it is."""
        if normalized(tool, pattern) != pattern or source not in SOURCES:
            raise ValueError("not an eligible tool and pattern")
        if (found := self.granted(tool, pattern)) is not None:
            return found
        if len(self.state["grants"]) >= MAX_GRANTS:
            raise ValueError(f"{MAX_GRANTS} standing approvals at most")
        grant = {
            "id": f"g_{secrets.token_hex(4)}",
            "tool": tool,
            "pattern": pattern,
            "created": _now(self._clock),
            "source": source,
            "poll": poll,
            "uses": 0,
            "last_used": None,
        }
        self.state["grants"].append(grant)
        self._forget(tool, pattern, "counts", "declined")
        log.info("Standing approval %s granted (%s): %s", grant["id"], source, tool)
        self.save()
        return grant

    def used(self, grant: dict[str, Any]) -> None:
        grant["uses"] = int(grant.get("uses") or 0) + 1
        grant["last_used"] = _now(self._clock)
        self.save()

    def done_line(self, summary: str, grant: dict[str, Any]) -> str:
        """How a write done under a grant is listed under the reply."""
        return self._s.autonomy_done.format(
            summary=summary, rule=self.rule(grant["tool"], grant["pattern"])
        )

    def revoke(self, grant_id: str) -> dict[str, Any] | None:
        """Taken back: the pattern is not asked about again."""
        found = next((g for g in self.state["grants"] if g.get("id") == grant_id), None)
        if found is None:
            return None
        self.state["grants"].remove(found)
        if normalized(found.get("tool"), found.get("pattern")):
            self._decline(found["tool"], found["pattern"])
        log.info("Standing approval %s revoked", grant_id)
        self.save()
        return found

    def matching(self, words: str) -> list[dict[str, Any]]:
        """The grants whose id, rule or kind holds these words."""
        wanted = " ".join(words.split()).casefold()
        if not wanted:
            return []
        return [
            g
            for g in self.grants()
            if wanted == g["id"].casefold()
            or wanted in self.rule(g["tool"], g["pattern"]).casefold()
            or wanted in self.label(g["tool"]).casefold()
        ]

    # --- Counting -----------------------------------------------------------------------

    def _forget(self, tool: str, pattern: Pattern, *lists: str) -> None:
        for name in lists:
            self.state[name] = [e for e in self.state[name] if not self._is(e, tool, pattern)]

    def _decline(self, tool: str, pattern: Pattern) -> None:
        self._forget(tool, pattern, "counts", "declined")
        self.state["declined"].append({"tool": tool, "pattern": pattern, "at": _now(self._clock)})

    def declined(self, tool: str, pattern: Pattern) -> bool:
        return any(self._is(e, tool, pattern) for e in self.state["declined"])

    def _asking(self, tool: str, pattern: Pattern) -> bool:
        return any(self._is(a, tool, pattern) and not a.get("answer") for a in self.state["asks"])

    def approved(self, tool: str, pattern: Pattern | None) -> None:
        """The user approved this write as shown and it ran: one more toward asking."""
        if not self.enabled or pattern is None or normalized(tool, pattern) != pattern:
            return
        if self.granted(tool, pattern) or self.declined(tool, pattern):
            return
        entry = next((c for c in self.state["counts"] if self._is(c, tool, pattern)), None)
        if entry is None:
            entry = {"tool": tool, "pattern": pattern, "count": 0}
            self.state["counts"].append(entry)
            self.state["counts"] = self.state["counts"][-MAX_COUNTED:]
        entry["count"] = int(entry.get("count") or 0) + 1
        entry["last"] = _now(self._clock)
        if entry["count"] >= self.threshold and not self._asking(tool, pattern):
            self.state["asks"].append(
                {"tool": tool, "pattern": pattern, "count": entry["count"], "poll_id": ""}
            )
            self.state["asks"] = self.state["asks"][-MAX_ASKS:]
        self.save()

    def reset(self, proposals: Iterable[Any]) -> None:
        """Writes the user turned down or let expire: their patterns count from zero."""
        changed = False
        for proposal in proposals:
            pattern = getattr(proposal, "pattern", None)
            if pattern is None:
                continue
            before = len(self.state["counts"])
            self._forget(proposal.tool, pattern, "counts")
            changed = changed or len(self.state["counts"]) != before
        if changed:
            self.save()

    # --- The question -------------------------------------------------------------------

    def pending_asks(self) -> list[dict[str, Any]]:
        if not self.enabled:
            return []
        return [a for a in self.state["asks"] if not a.get("asked") and not a.get("answer")]

    def question(self, ask: dict[str, Any]) -> str:
        rule = self.rule(ask["tool"], ask["pattern"])
        return self._s.autonomy_question.format(count=ask["count"], rule=rule)[:MAX_QUESTION_CHARS]

    def options(self) -> list[str]:
        return [self._s.autonomy_yes, self._s.autonomy_no]

    def asked(self, ask: dict[str, Any], poll_id: str) -> None:
        ask["poll_id"], ask["asked"] = poll_id, _now(self._clock)
        self.save()

    def answer(self, poll_id: str, selected: list[str]) -> str | None:
        """The user's tap in one of the code's questions: the reply, "" for nothing to say,
        None when the choice is not one. Their latest tap wins."""
        s = self._s
        ask = next(
            (a for a in self.state["asks"] if same_message(a.get("poll_id", ""), poll_id)), None
        )
        if ask is None or normalized(ask.get("tool"), ask.get("pattern")) is None:
            return None
        tool, pattern = ask["tool"], ask["pattern"]
        rule = self.rule(tool, pattern)
        if s.autonomy_yes in selected and ask.get("answer") != "yes":
            try:
                self.grant(tool, pattern, "vote", ask["poll_id"])
            except ValueError:
                return s.autonomy_too_many.format(max=MAX_GRANTS)
            ask["answer"] = "yes"
            self.save()
            return s.autonomy_granted.format(rule=rule)
        if s.autonomy_no in selected and ask.get("answer") != "no":
            ask["answer"] = "no"
            self.state["grants"] = [
                g
                for g in self.state["grants"]
                if not (self._is(g, tool, pattern) and same_message(g.get("poll", ""), poll_id))
            ]
            if self.granted(tool, pattern) is None:
                self._decline(tool, pattern)
            self.save()
            return s.autonomy_kept_asking
        return ""

    # --- What the user is shown ---------------------------------------------------------

    def overview(self) -> dict[str, Any]:
        def valid(entries: list[dict[str, Any]]) -> list[dict[str, Any]]:
            return [e for e in entries if normalized(e.get("tool"), e.get("pattern"))]

        return {
            "threshold": self.threshold,
            "grants": [
                {
                    "id": g["id"],
                    "rule": self.rule(g["tool"], g["pattern"]),
                    "uses": int(g.get("uses") or 0),
                    "since": g.get("created"),
                }
                for g in self.grants()
            ],
            "counting": [
                {"rule": self.rule(c["tool"], c["pattern"]), "approved": int(c.get("count") or 0)}
                for c in valid(self.state["counts"])
            ],
            "never_asked_again": [
                self.rule(d["tool"], d["pattern"]) for d in valid(self.state["declined"])
            ],
        }

    # --- What the Lineup app shows (hub_autonomy.py) ------------------------------------

    def grant_json(self, grant: dict[str, Any]) -> dict[str, Any]:
        return {
            "id": grant["id"],
            "tool": grant["tool"],
            "label": self.label(grant["tool"]),
            "pattern": grant["pattern"],
            "rule": self.rule(grant["tool"], grant["pattern"]),
            "source": grant.get("source") or "vote",
            "created_at": grant.get("created"),
            "uses": int(grant.get("uses") or 0),
            "last_used_at": grant.get("last_used"),
        }

    def as_json(self, available: Callable[[str], bool] = lambda _tool: True) -> dict[str, Any]:
        def valid(entries: list[dict[str, Any]]) -> list[dict[str, Any]]:
            return [e for e in entries if normalized(e.get("tool"), e.get("pattern"))]

        return {
            "settings": self.settings(),
            "grants": [self.grant_json(g) for g in self.grants()],
            "counting": [
                {
                    "tool": c["tool"],
                    "pattern": c["pattern"],
                    "rule": self.rule(c["tool"], c["pattern"]),
                    "count": int(c.get("count") or 0),
                    "last_at": c.get("last"),
                    "asked": self._asking(c["tool"], c["pattern"]),
                }
                for c in valid(self.state["counts"])
            ],
            "declined": [
                {
                    "tool": d["tool"],
                    "pattern": d["pattern"],
                    "rule": self.rule(d["tool"], d["pattern"]),
                    "declined_at": d.get("at"),
                }
                for d in valid(self.state["declined"])
            ],
            "eligible": [
                {
                    "tool": name,
                    "label": self.label(name),
                    "pattern_keys": list(spec.keys),
                    "available": available(name),
                }
                for name, spec in ELIGIBLE.items()
            ],
        }
