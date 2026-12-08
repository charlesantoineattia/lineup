"""Where the user is, in words, from what Lineup sent the hub (hub_location.py).

Read-only: the last position and the latest zone transitions, as the phone reported them.
The tool says the place (a zone's name, or, outside the zones and with LOCATION_PLACE_NAMES,
the street, neighbourhood and town from the reverse geocoder), whether the user is at home,
since when, and how fresh and precise the position is, so the model never reads coordinates
aloud. A map link of the last position and its time serve when the phone itself is lost.

get_my_location_history reads the positions kept as many days as the user chose
(hub_location_history.py), as stays ("Office, 9:00 to 18:00"), in words with map links.

The position is the user's alone: once read, a write carrying its words (memory, a note, a
task, a message, a draft) is refused (ToolContext.position_words), and the turn's journal
keeps neither its arguments nor its reply.
"""

from __future__ import annotations

import math
from datetime import UTC, datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from lineup_agent.hub_location import NEAR_M, HubLocation, distance_m
from lineup_agent.hub_location_history import Stay
from lineup_agent.tools.base import POSITIONS_LOCKED, Tool, ToolContext, ToolError
from lineup_agent.tools.place_names import PlaceNamer

# A position older than this is given as stale: the phone may be off or offline.
STALE_MINUTES = 180
# get_my_location_history: the stays given at most, the places named before answering,
# the period without one, and around a moment asked ("around 3 pm").
HISTORY_STAYS = 60
HISTORY_NAMED = 8
HISTORY_DEFAULT = timedelta(hours=24)
AROUND_AT = timedelta(hours=6)


def _parse(instant: str | None) -> datetime | None:
    if not instant:
        return None
    try:
        return datetime.fromisoformat(instant.replace("Z", "+00:00"))
    except ValueError:
        return None


def map_link(latitude: float, longitude: float) -> str:
    """OpenStreetMap at that spot, with a marker: it opens in any browser."""
    return (
        f"https://www.openstreetmap.org/?mlat={latitude:.5f}&mlon={longitude:.5f}"
        f"#map=17/{latitude:.5f}/{longitude:.5f}"
    )


def position_words(fix: dict[str, Any], words: dict[str, Any] | None) -> set[str]:
    """What, written out, would tell where the user is: the coordinates, the map link, the
    street, the neighbourhood and the landmark (the town alone tells too little to keep out
    of every write)."""
    lat, lon = fix["latitude"], fix["longitude"]
    # Cut, not rounded, to three decimals: what any longer writing of them starts with.
    found = {f"{math.trunc(c * 1000) / 1000:.3f}" for c in (lat, lon)} | {map_link(lat, lon)}
    for key in ("street", "neighbourhood", "district"):
        if words and words.get(key):
            found.add(str(words[key]))
    if words and words.get("street"):
        # The street without its number tells the place all the same.
        found.add(str(words["street"]).lstrip("0123456789 ,"))
    if words and words.get("landmark"):
        found.add(str(words["landmark"]["name"]))
    return found


def describe_location(
    location: HubLocation, now: datetime, tz: ZoneInfo, home_name: str
) -> dict[str, Any]:
    state = location.store.read()
    zones = location.zones()
    home = next((z for z in zones if z["home"]), None)
    result: dict[str, Any] = {
        "known": state.last is not None,
        "home_zone": home["name"] if home else None,
        "recent_transitions": [
            {
                "zone": t.get("name"),
                "kind": t.get("kind"),
                "at": local(_parse(t.get("at")), tz),
            }
            for t in (state.transitions or [])[:5]
        ],
    }
    if state.last is None:
        result["note"] = (
            "No position yet: Lineup on the phone has not sent one (sharing off, or no "
            "significant move since it was turned on)."
        )
        return result
    fix = state.last
    here = (fix["latitude"], fix["longitude"])
    recorded = _parse(fix.get("recorded_at"))
    age_minutes = int((now - recorded).total_seconds() // 60) if recorded else None
    result.update(
        {
            "recorded_at": local(recorded, tz),
            "age_minutes": age_minutes,
            "stale": age_minutes is None or age_minutes > STALE_MINUTES,
            "accuracy_m": fix.get("accuracy_m"),
            "source": fix.get("source"),
            "map_link": map_link(*here),
        }
    )
    inside = [
        z for z in zones if distance_m(here, (z["latitude"], z["longitude"])) <= z["radius_m"]
    ]
    nearest = min(
        zones, key=lambda z: distance_m(here, (z["latitude"], z["longitude"])), default=None
    )
    if inside:
        zone = inside[0]
        result["zone"] = zone["name"]
        result["place"] = "at home" if zone["home"] else f"at {zone['name']}"
    elif (
        nearest is not None
        and (d := distance_m(here, (nearest["latitude"], nearest["longitude"])))
        <= nearest["radius_m"] + NEAR_M
    ):
        result["zone"] = None
        result["place"] = f"near {nearest['name']} ({d / 1000:.1f} km away)"
    else:
        result["zone"] = None
        result["place"] = "away from every known place"
    if home is not None:
        km = distance_m(here, (home["latitude"], home["longitude"])) / 1000
        result["at_home"] = bool(inside) and inside[0]["home"]
        result["km_from_home"] = round(km, 1)
        if not result["at_home"] and result["place"] == "away from every known place":
            result["place"] = f"{km:.0f} km from {home_name}"
    since = next(
        (
            t
            for t in state.transitions or []
            if (result.get("zone") and t.get("name") == result["zone"] and t.get("kind") == "enter")
            or (not result.get("zone") and t.get("kind") == "exit")
        ),
        None,
    )
    result["since"] = local(_parse(since.get("at")), tz) if since else None
    if result["stale"] and inside:
        # The phone watches this zone's boundary: leaving it would have been reported, so an
        # old position inside it still says where the user most likely is.
        left = any(
            t.get("name") == inside[0]["name"]
            and t.get("kind") == "exit"
            and (at := _parse(t.get("at"))) is not None
            and (recorded is None or at >= recorded)
            for t in state.transitions or []
        )
        if not left:
            result["likely_still_there"] = True
            result["note"] = (
                f"The position is old, but Lineup watches {inside[0]['name']} and has reported "
                "no exit since: the user is most likely still there. Say so, with that caveat."
            )
    return result


def here_since(
    result: dict[str, Any], location: HubLocation, fix: dict[str, Any], tz: ZoneInfo
) -> None:
    """From the history, since when the user is where the last position puts them: the
    first position of the stay holding it, and the end of the stay before."""
    history = location.history
    recorded = _parse(fix.get("recorded_at"))
    if history is None or history.days == 0 or recorded is None:
        return
    stays, _ = history.stays(history.cutoff(), recorded + timedelta(seconds=1), location.zones(), 2)
    if not stays or stays[0].end < int(recorded.timestamp()):
        return
    result["here_since"] = local(datetime.fromtimestamp(stays[0].start, UTC), tz)
    result["positions_here"] = stays[0].count
    if len(stays) > 1:
        result["left_previous_place_after"] = local(datetime.fromtimestamp(stays[1].end, UTC), tz)


def local(when: datetime | None, tz: ZoneInfo) -> str | None:
    return when.astimezone(tz).strftime("%Y-%m-%d %H:%M") if when else None


async def with_address(
    result: dict[str, Any], location: HubLocation, namer: PlaceNamer | None
) -> dict[str, Any]:
    """Outside the known zones, the place in words from the reverse geocoder."""
    fix = location.store.read().last
    if fix is None or result.get("zone") or namer is None:
        return result
    accuracy = fix.get("accuracy_m")
    words = await namer.name(fix["latitude"], fix["longitude"], accuracy)
    if words is None:
        result["address_note"] = (
            "The map service could not name this spot right now: say how far from home it "
            "is and give the map link."
        )
    else:
        result["address"] = words
    return result


def _local_instant(value: Any, key: str, tz: ZoneInfo) -> datetime | None:
    if value in (None, ""):
        return None
    if isinstance(value, str):
        for form in ("%Y-%m-%d %H:%M", "%Y-%m-%dT%H:%M", "%Y-%m-%d"):
            try:
                return datetime.strptime(value.strip(), form).replace(tzinfo=tz)
            except ValueError:
                continue
    raise ToolError(f'{key} must be a local time, "YYYY-MM-DD HH:MM" (or a day "YYYY-MM-DD").')


def stay_words(stay: Stay, tz: ZoneInfo) -> dict[str, Any]:
    """A stay as the model reads it: its times, the place in words, never coordinates."""
    words = stay.named if stay.zone is None else None
    start = datetime.fromtimestamp(stay.start, UTC)
    end = datetime.fromtimestamp(stay.end, UTC)
    if stay.moving:
        place = f"on the way ({stay.distance_m / 1000:.1f} km), between the stays around it"
    elif stay.zone is not None:
        place = stay.zone["name"]
    elif words:
        place = ", ".join(
            str(words[k]) for k in ("street", "neighbourhood", "district", "town") if words.get(k)
        )
    else:
        place = "a place not named: give the map link"
    item: dict[str, Any] = {
        "from": local(start, tz),
        "to": local(end, tz),
        "place": place,
        "zone": stay.zone["name"] if stay.zone else None,
        "positions": stay.count,
        "accuracy_m": stay.anchor.accuracy_m,
        "map_link": map_link(stay.anchor.latitude, stay.anchor.longitude),
    }
    if words:
        item["address"] = words
    return item


def build_location_tools(
    location: HubLocation | None,
    timezone: str,
    home_name: str,
    namer: PlaceNamer | None = None,
) -> list[Tool]:
    if location is None:
        return []
    tz = ZoneInfo(timezone)

    async def get_my_location(_args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        if ctx.positions_locked:
            raise ToolError(POSITIONS_LOCKED)
        ctx.account_read = True
        result = await with_address(
            describe_location(location, datetime.now(UTC), tz, home_name), location, namer
        )
        if (fix := location.store.read().last) is not None:
            ctx.position_words |= position_words(fix, result.get("address"))
            here_since(result, location, fix, tz)
        return result

    async def get_my_location_history(args: dict[str, Any], ctx: ToolContext) -> dict[str, Any]:
        if ctx.positions_locked:
            raise ToolError(POSITIONS_LOCKED)
        ctx.account_read = True
        history = location.history
        if history is None or history.days == 0:
            return {
                "note": "The hub keeps no history of positions (0 days in Lineup's settings): "
                "only the last position, from get_my_location."
            }
        now = datetime.now(UTC)
        at = _local_instant(args.get("at"), "at", tz)
        if at is not None:
            start, end = at - AROUND_AT, at + AROUND_AT
        else:
            end = _local_instant(args.get("to"), "to", tz) or now
            start = _local_instant(args.get("from"), "from", tz) or end - HISTORY_DEFAULT
            if isinstance(args.get("to"), str) and len(args["to"].strip()) == 10:
                end += timedelta(days=1)
        if start >= end:
            raise ToolError("from must come before to.")
        oldest = history.cutoff()
        stays, more = history.stays(start, end, location.zones(), HISTORY_STAYS)
        if at is not None:
            moment = at.timestamp()
            stays.sort(key=lambda s: 0 if s.start <= moment <= s.end else abs(s.start - moment))
        await history.name_now(stays, HISTORY_NAMED)
        stays.sort(key=lambda s: s.start)
        result: dict[str, Any] = {
            "kept_days": history.days,
            "kept_since": local(oldest, tz),
            "period": {"from": local(max(start, oldest), tz), "to": local(end, tz)},
            "stays": [stay_words(stay, tz) for stay in stays],
        }
        for stay in stays:
            anchor = {"latitude": stay.anchor.latitude, "longitude": stay.anchor.longitude}
            ctx.position_words |= position_words(anchor, stay.named if not stay.zone else None)
        if more is not None:
            result["truncated"] = (
                f"Only the latest {HISTORY_STAYS} stays of the period: ask a shorter one for "
                "the earlier ones."
            )
        if at is not None:
            moment = at.timestamp()
            during = next((s for s in stays if s.start <= moment <= s.end), None)
            before = max((s for s in stays if s.end < moment), key=lambda s: s.end, default=None)
            after = min((s for s in stays if s.start > moment), key=lambda s: s.start, default=None)
            if during is not None:
                result["at_that_time"] = stay_words(during, tz)
            else:
                result["at_that_time"] = None
                result["last_before"] = stay_words(before, tz) if before else None
                result["first_after"] = stay_words(after, tz) if after else None
                result["note"] = (
                    "No position at that very time: the user was between these two places "
                    "(without its regular tracking, Lineup only reports moves of about 500 m, "
                    "arrivals, departures and zone crossings). Say so."
                )
        if start < oldest:
            result["kept_note"] = (
                f"The hub keeps {history.days} day(s) of positions: nothing before "
                f"{local(oldest, tz)}."
            )
        if not stays:
            result["note"] = "No position in that period."
        return result

    address = (
        "outside them `address`: street, neighbourhood, district, town and the nearest "
        "landmark, as precise as the fix allows, `precision`"
        if namer is not None
        else "outside them how far from home"
    )
    return [
        Tool(
            name="get_my_location",
            description=(
                "Where the user and their phone are, from the Lineup app on it: the place in "
                f"words (at home, at a named place, near one; {address}), whether they are "
                "home, since when (the latest zone entries and exits; here_since from the kept "
                "history: the first position at this place), when the position was taken "
                "(recorded_at), how old (age_minutes; stale past 3 hours, say so; stale but "
                "likely_still_there: the user has not left that place, answer with it) and how "
                "precise (accuracy_m: say 'about' past a few hundred metres), and map_link, a "
                "map link of that last position. Use it for 'where am I', 'am I home?', 'since "
                "when did I leave', 'where is my phone', 'last position of my phone'; for a "
                "lost phone, give the last position's time and the map link in writing so the "
                "user can go there. Never give coordinates, only the link; with no position "
                "yet, say Lineup has not sent one. The position is the user's alone: never in "
                "memory, a note, a task, or a message or draft to anyone else."
            ),
            input_schema={"type": "object", "properties": {}},
            handler=get_my_location,
        ),
        Tool(
            name="get_my_location_history",
            description=(
                "Where the user was earlier, from the positions Lineup sent the hub, kept as "
                "many days as the user chose (kept_days): stays, oldest first, each with its "
                "local times (from, to), the place in words (a zone's name, or street, "
                "neighbourhood and town when places are named), how many positions it holds, "
                "its accuracy and a map_link. Use it for 'where was I yesterday around 3 pm' "
                "(at), 'where did I go this weekend' (from, to), 'since when am I here' (no "
                "arguments: the last 24 hours, the last stay says since when). Times are "
                'local, "YYYY-MM-DD HH:MM", or a day "YYYY-MM-DD". Give places in words and '
                "the map link in writing, never coordinates; say 'around' when the times are "
                "those of the positions, not of the arrival. The positions are the user's "
                "alone: never in memory, a note, a task, or a message or draft to anyone else."
            ),
            input_schema={
                "type": "object",
                "properties": {
                    "at": {
                        "type": "string",
                        "description": "A moment asked about: the stays around it.",
                    },
                    "from": {"type": "string", "description": "Start of the period."},
                    "to": {"type": "string", "description": "End of the period."},
                },
            },
            handler=get_my_location_history,
        ),
    ]
