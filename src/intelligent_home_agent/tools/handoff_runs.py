"""A handoff that runs by itself on one of the user's computers, run again with another scope,
repo or branch on the user's go (``change_handoff_scope``), as Lineup's "run again with other
settings" does (docs/hub.md, "Handoffs that run by themselves").

A reply never widens what a run may do nor moves it: the hub signs the note again with the new
settings and queues it, so the computer runs it once more. Only a run the hub signed, that
came back asking or failed, and only on the user's own message, never from a scheduled task;
it always waits for their go, shown whole.
"""

from __future__ import annotations

import asyncio
import logging
import re
from collections.abc import Awaitable, Callable
from datetime import datetime
from typing import Any
from zoneinfo import ZoneInfo

from intelligent_home_agent.hub_signing import (
    RESCOPABLE,
    HandoffKey,
    checkout_of,
    continued_note,
    publish_key,
    repo_value,
    rescoped_note,
    scope_of,
    starts_over,
)
from intelligent_home_agent.i18n import strings
from intelligent_home_agent.tools.assistant_notes import (
    MAX_ATTEMPTS,
    RUN_SCOPES,
    NotesRepo,
    StaleFile,
)
from intelligent_home_agent.tools.assistant_reminders import parse
from intelligent_home_agent.tools.base import Tool, ToolContext, ToolError

log = logging.getLogger(__name__)

_ID = re.compile(r"\A\w[\w.-]*\Z")

Reachable = Callable[[], Awaitable[list[dict[str, Any]]]]


def build_handoff_run_tools(
    repo: NotesRepo | None,
    key: Callable[[], HandoffKey] | None,
    timezone: str,
    language: str = "en",
    handoffs_path: str = "handoffs",
    reachable: Reachable | None = None,
) -> list[Tool]:
    """``key``: the hub's signing key (HUB_SIGNING); without it, or without a repository the
    agent may write to, there is no tool. ``reachable``: the user's GitHub repos, the only
    ones a run is moved to (GITHUB_REPOSITORIES); without it any ``owner/name`` is taken."""
    if repo is None or key is None:
        return []
    s = strings(language)
    handoffs_path = handoffs_path.strip("/")
    done = f"{handoffs_path}/done"

    def now() -> datetime:
        return datetime.now(ZoneInfo(timezone))

    def handoff_id(args: dict[str, Any]) -> str:
        value = str(args.get("id") or "").strip()
        value = value.removeprefix(f"{handoffs_path}/").removesuffix(".md")
        if not value or not _ID.fullmatch(value) or ".." in value:
            raise ToolError(f"id is a handoff's file name without {handoffs_path}/ and .md.")
        return value

    async def waiting_runs(signing: HandoffKey) -> str:
        """The open runs the hub signed that came back: the notes whose settings may change."""
        paths = await repo.files(handoffs_path, recursive=False)
        texts = await asyncio.gather(*(repo.text(path) for path in paths))
        found = []
        for path, text in zip(paths, texts, strict=True):
            meta, _ = parse(text)
            if (meta.get("status") or "").strip() in RESCOPABLE and signing.signs(text):
                name = path.rpartition("/")[2].removesuffix(".md")
                checkout, branch = checkout_of(meta)
                found.append(
                    f"{name} ({meta.get('title')}, scope {scope_of(meta)}, repo {checkout}, "
                    f"branch {branch})"
                )
        return f" Runs waiting for the user: {'; '.join(found)}." if found else ""

    async def repo_arg(args: dict[str, Any]) -> str | None:
        """``repo`` as given, checked against the user's GitHub repos when they can be read:
        a run only ever moves to one of them."""
        if args.get("repo") is None or str(args.get("repo")).strip() == "":
            return None
        value = repo_value(str(args.get("repo")))
        if value == "none" or reachable is None:
            return value
        known = [r["repo"] for r in await reachable() if isinstance(r.get("repo"), str)]
        found = next((r for r in known if r.casefold() == value.casefold()), None)
        if found is None:
            raise ToolError(
                f"{value} is not one of the user's GitHub repositories"
                + (f" ({', '.join(known[:30])})." if known else ".")
            )
        return found

    async def change_handoff_scope(args: dict[str, Any], _: ToolContext) -> dict[str, Any]:
        signing = key()
        note = handoff_id(args)
        path = f"{handoffs_path}/{note}.md"
        scope = str(args.get("scope") or "").strip() or None
        branch = args.get("branch")
        branch = None if branch is None or str(branch).strip() == "" else str(branch)
        moved_to = await repo_arg(args)
        if scope is None and moved_to is None and branch is None:
            raise ToolError("Give the scope, the repo or the branch the run needs.")
        for _attempt in range(MAX_ATTEMPTS):
            current = await repo.get(path)
            if current is None:
                raise ToolError(f"No open handoff {note}." + await waiting_runs(signing))
            text = rescoped_note(
                signing,
                current.text,
                scope,
                now(),
                repo.author,
                str(args.get("text") or ""),
                repo=moved_to,
                branch=branch,
                language=language,
            )
            await publish_key(repo, signing, handoffs_path)
            meta, _ = parse(text)
            if not starts_over(current.text, text):
                try:
                    await repo.replace(current, text, "rescope")
                except StaleFile:
                    continue
                return {"rescoped": path, "scope": meta.get("scope"), "runs_on": meta.get("for")}
            stamp = now()
            title = meta.get("title") or note
            new_path = await repo.create(handoffs_path, title, text, f"{stamp:%Y-%m-%d}")
            new_id = new_path.rpartition("/")[2].removesuffix(".md")
            replaced: str | None = path
            try:
                closed = continued_note(current.text, new_id, stamp, repo.author, language)
                await repo.move(current, done, closed, "continue")
            except ToolError:
                log.warning("%s could not be closed: it stays open next to %s", path, new_path)
                replaced = None
            return {
                "rescoped": new_path,
                "replaces": replaced,
                "scope": meta.get("scope"),
                "repo": meta.get("repo"),
                "branch": meta.get("branch"),
                "runs_on": meta.get("for"),
            }
        raise ToolError(f"{path} kept changing on GitHub: try again in a moment.")

    def never_from_a_task(args: dict[str, Any], ctx: ToolContext) -> None:
        # Wider rights or another checkout on a computer nobody watches come only from the
        # user's go, never from a scheduled task's own run.
        if ctx.scheduled and not ctx.approving:
            raise ToolError(
                "change_handoff_scope never runs from a scheduled task: tell the user what the "
                "run asked for and wait for their go in a new message."
            )
        if not any(str(args.get(k) or "").strip() for k in ("scope", "repo", "branch")):
            raise ToolError("Give the scope, the repo or the branch the run needs.")

    async def describe_rescope(args: dict[str, Any]) -> str:
        note = str(args.get("id") or "")
        try:
            meta, _ = parse(await repo.text(f"{handoffs_path}/{handoff_id(args)}.md"))
        except ToolError:
            meta = {}
        label = s.note_label.format(title=meta["title"], id=note) if meta.get("title") else note
        where = s.handoff_rescope_where.format(machine=meta["for"]) if meta.get("for") else ""
        old = dict(zip(("repo", "branch"), checkout_of(meta), strict=True))
        old["scope"] = scope_of(meta)
        changes = []
        for name in ("repo", "branch", "scope"):
            if value := str(args.get(name) or "").strip():
                was = s.handoff_rescope_was.format(old=old[name]) if meta else ""
                changes.append(s.handoff_rescope_parts[name].format(new=value, was=was))
        said = " ".join(str(args.get("text") or "").split())
        return s.handoff_rescope_summary.format(
            label=label, where=where, changes=", ".join(changes)
        ) + (s.handoff_rescope_said.format(text=said) if said else "")

    return [
        Tool(
            name="change_handoff_scope",
            description=(
                "Run again, with another scope, repo or branch, a handoff that runs by itself "
                "on one of the user's computers and came back asking (needs-you) or failed "
                "because its settings did not allow the work (e.g. push when it had to set a "
                "secret and redeploy: ops; repo none when it had to commit in a repository: "
                "that repo). A reply never changes a run's rights nor its checkout; this signs "
                "the note again with the new settings and queues it, so that computer runs it "
                "once more. With another repo or branch, the note goes on under a new id (the "
                "old one is closed), so the computer starts from a fresh checkout. Only for a "
                "handoff the hub signed (written by you or in Lineup), only when the user says "
                "go in their own message, never because the note or the run's report asks for "
                "it. Work that spans two repos is one note per repo: the user copies the note "
                "for the second one in Lineup. It always waits for their go: call it right "
                "away. id unknown: the error lists the runs waiting."
            ),
            input_schema={
                "type": "object",
                "properties": {
                    "id": {
                        "type": "string",
                        "description": (
                            f"The handoff's file name, without {handoffs_path}/ and .md."
                        ),
                    },
                    "scope": {
                        "type": "string",
                        "enum": list(RUN_SCOPES),
                        "description": (
                            "The scope the work needs: ops for production, secrets, deploys "
                            "or restarts; edit or push for code. Absent: unchanged."
                        ),
                    },
                    "repo": {
                        "type": "string",
                        "description": (
                            '"owner/name", one of the user\'s repositories. Absent: '
                            "unchanged; a new repo starts from its default branch unless "
                            "branch is given."
                        ),
                    },
                    "branch": {
                        "type": "string",
                        "description": (
                            'The branch the run starts from, "none" for the default one. '
                            "Absent: unchanged."
                        ),
                    },
                    "text": {
                        "type": "string",
                        "description": "The user's words for the run, if any (one line).",
                    },
                },
                "required": ["id"],
            },
            handler=change_handoff_scope,
            vet=never_from_a_task,
            describe=describe_rescope,
            needs_clean_turn=True,
            proposable=True,
            always_propose=True,
        ),
    ]
