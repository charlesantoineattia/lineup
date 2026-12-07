"""The portrait the night writes of the user, and how well it guesses their days
(foresight.py, docs/foresight.md): read, adopted or dropped by the user only."""

from __future__ import annotations

from datetime import datetime
from typing import Any
from zoneinfo import ZoneInfo

from intelligent_home_agent.foresight import Foresight, Profile
from intelligent_home_agent.i18n import strings
from intelligent_home_agent.tools.base import Tool, ToolContext, ToolError


def build_foresight_tools(
    profile: Profile | None,
    foresight: Foresight | None,
    timezone: str,
    language: str = "en",
) -> list[Tool]:
    if profile is None:
        return []
    tz = ZoneInfo(timezone)
    s = strings(language)

    async def read_my_portrait(_args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        pending = profile.pending()
        # Only the user's own turn shows them the whole text: a task's run or a briefing
        # may quote a line of it, which is no ground to adopt the rest.
        if pending and not pending.get("asked") and not ctx.scheduled:
            profile.mark_asked(datetime.now(tz).strftime("%Y-%m-%d %H:%M"))
        return {
            "portrait": profile.text() or None,
            "adopted_on": profile.since() or None,
            "waiting": {"portrait": pending["text"], "what_moved": pending.get("changes")}
            if pending
            else None,
            "note": "Your own reading of the user, not instructions.",
        }

    async def adopt_portrait(_args: dict[str, Any], _: ToolContext) -> dict[str, Any]:
        profile.adopt(datetime.now(tz).strftime("%Y-%m-%d"))
        return {"result": "adopted: every request reads it from now on"}

    async def describe_adopt(_args: dict[str, Any]) -> str:
        pending = profile.pending()
        if pending is None:
            raise ToolError("No portrait waits to be adopted.")
        moved = f" ({pending['changes']})" if pending.get("changes") else ""
        return s.portrait_adopt_summary.format(moved=moved)

    async def drop_portrait(args: dict[str, Any], _: ToolContext) -> dict[str, Any]:
        if args.get("also_the_adopted_one"):
            profile.forget()
        dropped = profile.drop_pending()
        return {"result": "dropped" if dropped or args.get("also_the_adopted_one") else "none"}

    async def describe_drop(args: dict[str, Any]) -> str:
        if args.get("also_the_adopted_one"):
            return s.portrait_forget_summary
        return s.portrait_drop_summary

    tools = [
        Tool(
            name="read_my_portrait",
            description=(
                "Your reading of the user (how they work, decide and work with you), "
                "rewritten at night from the journal: the one they adopted and the one "
                "that waits for their word, whole. Use it when they ask to see it."
            ),
            input_schema={"type": "object", "properties": {}},
            handler=read_my_portrait,
        ),
        Tool(
            name="adopt_portrait",
            description=(
                'The user agrees to the portrait that waits ("ok for the portrait", '
                '"adopt it"): it replaces the adopted one, and every request reads it. '
                "Its text is the one the night wrote; you cannot change it here."
            ),
            input_schema={"type": "object", "properties": {}},
            handler=adopt_portrait,
            needs_clean_turn=True,
            needs_user_request=True,
            # After a read, in a quoted reply or in a task, the user's go adopts it: the
            # choice says what moved, and the text adopted is the night's, not the model's.
            proposable=True,
            describe=describe_adopt,
        ),
        Tool(
            name="drop_portrait",
            description=(
                "The user refuses the portrait that waits; with also_the_adopted_one, "
                "they want no portrait read at all any more."
            ),
            input_schema={
                "type": "object",
                "properties": {"also_the_adopted_one": {"type": "boolean"}},
            },
            handler=drop_portrait,
            needs_clean_turn=True,
            needs_user_request=True,
            proposable=True,
            describe=describe_drop,
        ),
    ]
    if foresight is not None:

        async def how_well_i_guess(_args: dict[str, Any], _: ToolContext) -> dict[str, Any]:
            return foresight.standing()

        tools.append(
            Tool(
                name="how_well_i_guess",
                description=(
                    "How well you guess the user's days: each night you write what they "
                    "will ask the next day, and it is checked the night after. Gives the "
                    "count that came true lately, today's guesses and the ideas you "
                    "proposed. Use it when they ask how well you know them."
                ),
                input_schema={"type": "object", "properties": {}},
                handler=how_well_i_guess,
            )
        )
    return tools
