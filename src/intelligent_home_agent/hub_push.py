"""Push notifications (docs/hub-api.md §11): device registration, the events of §11.3, the
payloads of §11.2, the reminder-due minute check, silent refreshes and
``GET /notifications/{n}``.

Events come from diffs of the notes repository's copy (``HubCache.subscribe``: a poll, a
pull to refresh or one of the server's own writes) and from the server itself (a
reminder's minute). Each side of a diff is read as a ``World``: the handoffs and reminders
the files describe. Comparing the two worlds gives the events to send and the items handled
since, whose notifications a silent push clears on every device.

Pushes leave through one of two transports (``HUB_PUSH``): ``direct``, to Apple with the
operator's own APNs key (``hub_apns.py``), or ``relay``, through the relay of the published
app (``hub_relay.py``), which only ever gets a generic text and an opaque reference.

A push failure never fails the request or the refresh that caused it: sends are queued and
done by background workers.
"""

from __future__ import annotations

import asyncio
import contextlib
import hashlib
import json
import logging
import re
import time
from collections.abc import Callable, Iterable, Mapping
from dataclasses import dataclass, field
from datetime import UTC, date, datetime, timedelta
from typing import Any, Protocol
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Request, Response

from intelligent_home_agent.hub import (
    APP_AUTHOR,
    ROUTE,
    AppDevice,
    HubError,
    choice_field,
    folded,
    hub_store,
    invalid,
    no_content,
    not_found,
    read_json,
    respond,
    text_field,
)
from intelligent_home_agent.hub_apns import MAX_PAYLOAD_BYTES, ApnsResult, Push
from intelligent_home_agent.hub_cache import CachedFile, Change, HubCache
from intelligent_home_agent.hub_relay import RelayClient, relay_payload
from intelligent_home_agent.hub_store import HubStore, PushTarget
from intelligent_home_agent.i18n import Strings, strings
from intelligent_home_agent.tools.assistant_reminders import DEFAULT_AT, is_due, runs_on, times_of

log = logging.getLogger(__name__)

# --- The event table (API §11.3) ---------------------------------------------------------

# The category each kind of push belongs to, and its default when a device leaves it out.
CATEGORIES: dict[str, bool] = {
    "handoff_new": True,
    "handoff_needs_you": True,
    "handoff_done": True,
    "reminder_due": True,
}
LEVELS = {
    "handoff.new": "active",
    "handoff.needs_you": "time-sensitive",
    "handoff.done": "passive",
    "reminder.due": "active",
}
BADGES = ("pro", "all", "none")
ENVIRONMENTS = ("sandbox", "production")
MODES = ("off", "direct", "relay")
# The thread every push without its text is grouped in.
HIDDEN_THREAD = "hub"
# A reminder's moment: a day, or a day and a time.
MOMENT = re.compile(r"\A\d{4}-\d{2}-\d{2}(?: \d{2}:\d{2})?\Z")
_HHMM = re.compile(r"\A([01]\d|2[0-3]):[0-5]\d\Z")
# The sub-folders a closed note moves to: the handoff skill's done/, the reminders' past/.
CLOSED_FOLDERS = ("done", "past")

TITLE_LIMIT = 120
BODY_LIMIT = 300
EXCERPT_LIMIT = 140


def _plain(value: Any, limit: int) -> str:
    """Text on one line, its control and format characters out (API §1), cut at ``limit``
    characters."""
    text = folded(value) if isinstance(value, str) else ""
    return text if len(text) <= limit else text[: limit - 1] + "…"


# --- Reading one side of a diff ----------------------------------------------------------


@dataclass(frozen=True)
class HandoffView:
    id: str
    title: str
    author: str
    open: bool
    run: bool
    status: str
    run_by: str
    space: str


@dataclass(frozen=True)
class ReminderView:
    id: str
    title: str
    details: str
    space: str
    due: bool


@dataclass
class World:
    """What one copy of the notes repository says, as the events need it."""

    handoffs: dict[str, HandoffView] = field(default_factory=dict)
    reminders: dict[str, ReminderView] = field(default_factory=dict)


SpaceRule = Callable[[str, Mapping[str, Any]], str]


def _handoff(cached: CachedFile, done: bool, space: SpaceRule) -> HandoffView:
    meta, _ = cached.note
    return HandoffView(
        id=cached.id,
        title=_plain(meta.get("title") or cached.id, 200),
        author=meta.get("from", "").strip().lower(),
        open=not done,
        run=bool(meta.get("run")),
        status=meta.get("status", "").strip().lower(),
        run_by=meta.get("run_by", "").strip() or meta.get("for", "").strip(),
        space=space("handoff", meta),
    )


def _reminder(cached: CachedFile, now: datetime, space: SpaceRule) -> ReminderView:
    meta, details = cached.note
    expired = bool(meta.get("until")) and meta["until"] < f"{now:%Y-%m-%d}"
    return ReminderView(
        id=cached.id,
        title=_plain(meta.get("title") or cached.id, 200),
        details=details,
        space=space("reminder", meta),
        due=bool(meta) and not expired and is_due(meta, now),
    )


def read_world(
    files: Mapping[str, CachedFile],
    at: datetime,
    space: SpaceRule,
    reminders: str = "reminders",
    handoffs: str = "handoffs",
) -> World:
    """``at`` is an aware time in the server's zone: reminders fall due on its local days."""
    now = at.replace(tzinfo=None)
    world = World()
    for path, cached in files.items():
        try:
            if path.startswith(f"{handoffs}/") and path.endswith(".md"):
                rest = path.removeprefix(f"{handoffs}/")
                folder, _, _ = rest.rpartition("/")
                if folder == "" or folder in CLOSED_FOLDERS:
                    handoff = _handoff(cached, folder != "", space)
                    # A note both open and closed (a sync race) counts as open.
                    if handoff.open or handoff.id not in world.handoffs:
                        world.handoffs[handoff.id] = handoff
            elif path.startswith(f"{reminders}/") and path.endswith(".md"):
                if "/" not in path.removeprefix(f"{reminders}/"):
                    reminder = _reminder(cached, now, space)
                    world.reminders[reminder.id] = reminder
        except (KeyError, TypeError, AttributeError, ValueError):
            log.warning("the hub's push events skipped %s: unexpected content", path)
    return world


# --- Events ------------------------------------------------------------------------------


@dataclass(frozen=True)
class Event:
    kind: str
    item_id: str
    space: str
    title: str
    body: str = ""
    subtitle: str = ""
    thread: str = ""
    url: str | None = None
    level: str = ""
    # handoff.new: not sent to the devices of the machine that wrote it.
    skip_machine: str | None = None
    # Set for the kinds sent once per item and occurrence: not sent again while the
    # notifications of the last 7 days hold it (a row leaving a list and coming back).
    occurrence: str | None = None

    @property
    def family(self) -> str:
        return self.kind.partition(".")[0]

    @property
    def category(self) -> str:
        return self.kind.replace(".", "_")

    @property
    def interruption(self) -> str:
        return self.level or LEVELS.get(self.kind, "active")


def machine_name(machine: str, s: Strings) -> str:
    return s.hub_push_the_phone if machine == APP_AUTHOR else machine


def _handoff_events(before: World, after: World, s: Strings) -> list[Event]:
    events = []
    for handoff_id, note in after.handoffs.items():
        old = before.handoffs.get(handoff_id)
        common = {
            "item_id": handoff_id,
            "space": note.space,
            "body": note.title,
            "thread": "handoffs",
            "url": f"hub://handoff/{handoff_id}",
        }
        if old is None:
            if note.open:
                author = machine_name(note.author, s) if note.author else s.hub_push_another_device
                events.append(
                    Event(
                        kind="handoff.new",
                        title=s.hub_push_handoff_new.format(author=author),
                        skip_machine=note.author or None,
                        **common,
                    )
                )
            continue
        if not note.run or note.status == old.status:
            continue
        where = note.run_by or note.author or s.hub_push_other_computer
        if note.status == "needs-you":
            title = s.hub_push_handoff_needs_you.format(where=where)
            events.append(Event(kind="handoff.needs_you", title=title, **common))
        elif note.status == "failed":
            title = s.hub_push_handoff_failed.format(where=where)
            events.append(Event(kind="handoff.needs_you", title=title, **common))
        elif note.status == "done":
            title = s.hub_push_handoff_done.format(where=where)
            events.append(Event(kind="handoff.done", title=title, **common))
    return events


def events_between(before: World, after: World, s: Strings) -> list[Event]:
    return _handoff_events(before, after, s)


def handled_between(before: World, after: World) -> set[tuple[str, str]]:
    """The items whose notifications are stale now: done or gone, here or on another
    device. As ``(family, item id)``."""
    handled: set[tuple[str, str]] = set()
    for handoff_id, note in before.handoffs.items():
        new = after.handoffs.get(handoff_id)
        waiting_on_you = note.status in ("needs-you", "failed")
        if note.open and (new is None or not new.open):
            handled.add(("handoff", handoff_id))
        elif waiting_on_you and (new is None or new.status not in ("needs-you", "failed")):
            handled.add(("handoff", handoff_id))
    for reminder_id, reminder in before.reminders.items():
        new = after.reminders.get(reminder_id)
        if reminder.due and (new is None or not new.due):
            handled.add(("reminder", reminder_id))
    return handled


def changed_resources(
    paths: Iterable[str], task_folders: Iterable[str], reminders: str, handoffs: str
) -> set[str]:
    """What a silent push tells the app to reload (API §11.2)."""
    folders = tuple(f"{f}/" for f in task_folders)
    changed: set[str] = set()
    for path in paths:
        if path.endswith("agents.json"):
            changed.add("tasks")
        elif path.startswith(f"{reminders}/"):
            changed.add("reminders")
        elif path.startswith(f"{handoffs}/"):
            changed.add("handoffs")
        elif path.startswith(folders):
            changed.add("tasks")
    return changed


def attention_count(world: World, scope: str, machine: str | None) -> int:
    """The count of a device's badge (API §5): due reminders, run notes waiting or failed
    and handoffs open from another machine, in ``scope`` (``pro`` or ``all``)."""

    def counted(space: str) -> bool:
        return scope == "all" or space == "pro"

    count = sum(1 for r in world.reminders.values() if r.due and counted(r.space))
    for note in world.handoffs.values():
        if not note.open or not counted(note.space):
            continue
        if note.run:
            count += note.status in ("needs-you", "failed")
        else:
            count += note.author != (machine or APP_AUTHOR)
    return count


# --- Reminders falling due ---------------------------------------------------------------


def reminder_moments(meta: dict[str, str], day: date) -> list[tuple[str, bool]]:
    """When the reminder falls due on ``day``: ``HH:MM`` times, each with whether the note
    gave it (a bare date comes at 09:00, as the reminders skill shows it in the morning)."""
    today = day.isoformat()
    until = meta.get("until", "")
    if until and until < today:
        return []
    on = meta.get("on", "")
    if meta.get("every"):
        try:
            first = date.fromisoformat(on[:10]) if on else None
        except ValueError:
            return []
        if (first is not None and first > day) or meta.get("done") == today:
            return []
        if not runs_on(meta["every"], first, day):
            return []
        timed = bool(meta.get("times", "").strip()) or len(on) > 10
        return [(t, timed) for t in times_of(meta) if _HHMM.match(t)]
    if not MOMENT.match(on) or on[:10] != today:
        return []
    if len(on) > 10:
        return [(on[11:16], True)] if _HHMM.match(on[11:16]) else []
    return [(DEFAULT_AT, False)]


def _first_line(text: str) -> str:
    for line in text.splitlines():
        line = line.strip().lstrip("-*# ").strip()
        if line:
            return _plain(line, EXCERPT_LIMIT)
    return ""


def reminder_events(
    files: Iterable[CachedFile], start: datetime, end: datetime, zone: ZoneInfo, space: SpaceRule
) -> list[Event]:
    """The reminders whose moment falls in ``(start, end]``, that moment as their
    occurrence."""
    found: list[Event] = []
    local_start, local_end = start.astimezone(zone), end.astimezone(zone)
    days = [local_start.date() + timedelta(days=i) for i in range(2)]
    days = [d for d in days if d <= local_end.date()]
    for cached in files:
        meta, details = cached.note
        if not meta:
            continue
        for day in days:
            for at, timed in reminder_moments(meta, day):
                hour, minute = int(at[:2]), int(at[3:])
                moment = datetime(day.year, day.month, day.day, hour, minute, tzinfo=zone)
                if not local_start < moment <= local_end:
                    continue
                found.append(
                    Event(
                        kind="reminder.due",
                        item_id=cached.id,
                        space=space("reminder", meta),
                        title=_plain(meta.get("title") or cached.id, TITLE_LIMIT),
                        body=_first_line(details),
                        thread="reminders",
                        url=f"hub://reminder/{cached.id}",
                        level="time-sensitive" if timed else "active",
                        occurrence=moment.isoformat(),
                    )
                )
    return found


# --- Device preferences and payloads -----------------------------------------------------


@dataclass(frozen=True)
class Prefs:
    categories: dict[str, bool]
    # No text of any item on the lock screen: the push says only that something is new.
    hide_titles: bool
    badge: str
    bundle_id: str | None = None
    locale: str | None = None
    # A Pro item's text never travels in the push itself; with this off, the app fetches
    # it to show it (its notification service extension), else the generic text stays.
    hide_work_titles: bool = True

    @classmethod
    def of(cls, stored: dict[str, Any]) -> Prefs:
        categories = dict(CATEGORIES)
        raw = stored.get("categories")
        for key, value in (raw if isinstance(raw, dict) else {}).items():
            if key in categories and isinstance(value, bool):
                categories[key] = value
        badge = stored.get("badge")
        hide = stored.get("hide_titles")
        work = stored.get("hide_work_titles")
        return cls(
            categories,
            hide if isinstance(hide, bool) else False,
            badge if badge in BADGES else "all",
            stored.get("bundle_id") if isinstance(stored.get("bundle_id"), str) else None,
            stored.get("locale") if isinstance(stored.get("locale"), str) else None,
            work if isinstance(work, bool) else True,
        )

    def as_json(self) -> dict[str, Any]:
        return {
            "categories": self.categories,
            "hide_titles": self.hide_titles,
            "hide_work_titles": self.hide_work_titles,
            "badge": self.badge,
            "bundle_id": self.bundle_id,
            "locale": self.locale,
        }

    def withholds(self, event: Event, relayed: bool) -> bool:
        """The push carries a generic text instead of the item's: relayed, a device that
        hides every title, or a Pro item."""
        return relayed or self.hide_titles or event.space == "pro"

    def fetches(self, event: Event) -> bool:
        """The app may fetch the withheld text to show it (``mutable-content``)."""
        return not self.hide_titles and not (event.space == "pro" and self.hide_work_titles)


def collapse_id(family: str, item: str) -> str:
    """``<family>:<item id>``; Apple allows 64 bytes, so a long id is hashed."""
    value = f"{family}:{item}"
    if len(value.encode()) <= 64:
        return value
    return f"{family}:{hashlib.sha256(item.encode()).hexdigest()[:32]}"


def alert_payload(
    event: Event,
    notification_id: str,
    prefs: Prefs,
    badge: int | None,
    s: Strings,
    relayed: bool = False,
) -> dict[str, Any]:
    """The push for one device. Relayed, for a device that hides titles, or for a Pro
    item, it carries a generic text and the notification's id only: the app asks the hub
    for the real text (``mutable-content``, its notification service extension) when the
    device lets it (``Prefs.fetches``), else the generic text stays on the lock screen."""
    level = event.interruption
    hidden = prefs.withholds(event, relayed)
    aps: dict[str, Any] = {"interruption-level": level}
    if hidden:
        aps["alert"] = {"title": s.hub_push_hidden_title, "body": s.hub_push_hidden_body}
        aps["thread-id"] = HIDDEN_THREAD
        if prefs.fetches(event):
            aps["mutable-content"] = 1
        if relayed:
            aps["category"] = event.kind
    else:
        alert = {"title": _plain(event.title, TITLE_LIMIT)}
        if event.subtitle:
            alert["subtitle"] = _plain(event.subtitle, TITLE_LIMIT)
        if event.body:
            alert["body"] = _plain(event.body, BODY_LIMIT)
        aps["alert"] = alert
        aps["category"] = event.kind
        aps["thread-id"] = event.thread or event.family
    if badge is not None:
        aps["badge"] = badge
    if level != "passive":
        aps["sound"] = "default"
    if relayed:
        return relay_payload({"aps": aps, "ref": notification_id})
    hub: dict[str, Any] = {"n": notification_id}
    if not hidden:
        hub.update({"kind": event.kind, "space": event.space, "id": event.item_id})
        if event.url:
            hub["url"] = event.url
    return {"aps": aps, "hub": hub}


def alert_push(
    event: Event,
    notification_id: str,
    target: PushTarget,
    badge: int | None,
    now: float,
    s: Strings,
    relayed: bool = False,
) -> Push:
    prefs = Prefs.of(target.prefs)
    payload = alert_payload(event, notification_id, prefs, badge, s, relayed)
    hidden = prefs.withholds(event, relayed)
    item = hashlib.sha256(event.item_id.encode()).hexdigest()[:32] if hidden else event.item_id
    return Push(
        token=target.token,
        environment=target.environment,
        payload=payload,
        push_type="alert",
        priority=5 if event.interruption == "passive" else 10,
        collapse_id=collapse_id("hub" if hidden else event.family, item),
        expiration=int(now) + 24 * 3600,
    )


def badge_push(target: PushTarget, badge: int, now: float) -> Push:
    """Only the app icon's count: no banner, no sound, nothing to wake the app for. Unlike a
    silent push, the system applies it at once and does not hold it back."""
    return Push(
        token=target.token,
        environment=target.environment,
        payload={"aps": {"badge": badge}},
        push_type="alert",
        priority=5,
        collapse_id="badge",
        expiration=int(now) + 3600,
    )


def silent_payload(changed: Iterable[str], cleared: Iterable[str]) -> dict[str, Any]:
    return {
        "aps": {"content-available": 1},
        "hub": {"changed": sorted(set(changed)), "cleared": list(dict.fromkeys(cleared))},
    }


# --- The push center ---------------------------------------------------------------------


class Transport(Protocol):
    """Where pushes leave: Apple directly (``ApnsClient``) or the relay (``RelayClient``)."""

    @property
    def topic(self) -> str | None: ...

    async def send(self, push: Push) -> ApnsResult: ...

    async def aclose(self) -> None: ...


SEND_WORKERS = 2
SILENT_DELAY_SECONDS = 5.0
# Ids a silent push carries at most: Apple refuses a payload over 4 KB.
MAX_CLEARED = 100
# After a gap (a restart, the server asleep, a long pause), reminders are sent for this
# long back.
REMINDER_CATCH_UP = timedelta(minutes=15)
REMINDERS_CHECKED = "push.reminders_checked"
# How long a shutdown waits for the pushes still queued.
FLUSH_TIMEOUT_SECONDS = 5.0


def _perso(kind: str, item: Mapping[str, Any]) -> str:
    return "perso"


class PushCenter:
    """Turns events into pushes for every registered device and sends them in the
    background. Without a transport (``HUB_PUSH=off``) nothing is computed or sent."""

    def __init__(
        self,
        store: HubStore,
        transport: Transport | None,
        timezone: str,
        space: SpaceRule = _perso,
        cache: HubCache | None = None,
        language: str = "en",
        relayed: bool = False,
        clock: Callable[[], datetime] = lambda: datetime.now(UTC),
    ) -> None:
        self.store = store
        self.transport = transport
        self.zone = ZoneInfo(timezone)
        self.space = space
        self.cache = cache
        self.strings = strings(language)
        self.relayed = relayed
        self._clock = clock
        self._queue: asyncio.Queue[tuple[str, Push]] = asyncio.Queue()
        self._changed: set[str] = set()
        # The last count each device's icon was sent, so a badge push goes only on a change.
        self._badges: dict[str, int] = {}
        self._cleared: list[str] = []
        self._silent_wake = asyncio.Event()
        self._tasks: list[asyncio.Task[None]] = []
        self._was_ready = cache.ready if cache is not None else False
        self._reminders_checked = clock()
        if self.enabled and cache is not None:
            cache.subscribe(self.on_changes)

    @property
    def enabled(self) -> bool:
        return self.transport is not None

    def _now_local(self) -> datetime:
        return self._clock().astimezone(self.zone)

    def _files(self) -> dict[str, CachedFile]:
        if self.cache is None:
            return {}
        return {c.path: c for c in self.cache.folder("", recursive=True)}

    def _read(self, files: Mapping[str, CachedFile], at: datetime) -> World:
        if self.cache is None:
            return World()
        return read_world(files, at, self.space, self.cache.reminders, self.cache.handoffs)

    def world(self, files: Mapping[str, CachedFile] | None = None) -> World:
        return self._read(self._files() if files is None else files, self._now_local())

    # --- Inputs ------------------------------------------------------------------------

    async def on_changes(self, changes: list[Change], why: str) -> None:
        """A cache listener: the diff's events and the items handled since. A copy that
        was never listed whole before (an empty start) is a baseline, not news."""
        ready_before, self._was_ready = self._was_ready, self.cache is not None and self.cache.ready
        if not changes or not ready_before or self.cache is None:
            return
        after_files = self._files()
        before_files = dict(after_files)
        for change in changes:
            if change.old is None:
                before_files.pop(change.path, None)
            else:
                before_files[change.path] = change.old
        now = self._now_local()
        before, after = self._read(before_files, now), self._read(after_files, now)
        cleared = self.store.clear_notifications(sorted(handled_between(before, after)))
        for event in events_between(before, after, self.strings):
            self.notify(event, after)
        changed = changed_resources(
            [c.path for c in changes],
            self.cache.task_folders(),
            self.cache.reminders,
            self.cache.handoffs,
        )
        self.refresh_devices(changed, cleared)
        log.info("Hub push: %s change of %d files", why, len(changes))

    def check_reminders(self, start: datetime, end: datetime) -> int:
        """Sends the reminders falling due in ``(start, end]``; answers how many."""
        if self.cache is None:
            return 0
        files = self.cache.folder(self.cache.reminders)
        found = reminder_events(files, start, end, self.zone, self.space)
        world: World | None = None
        sent = 0
        for event in found:
            world = world or self.world()
            sent += self.notify(event, world) is not None
        return sent

    def _last_check(self) -> datetime:
        """When the reminders were last checked, by this process or the one before it."""
        stored = self.store.state(REMINDERS_CHECKED)
        try:
            checked = datetime.fromisoformat(stored) if stored else None
        except ValueError:
            checked = None
        now = self._clock()
        if checked is None or checked.tzinfo is None or checked > now:
            return now
        return checked

    def check_minute(self) -> None:
        """Sends what fell due since the last check (15 minutes back at most), and
        remembers the check in hub.sqlite so a restart catches up what it missed."""
        now = self._clock()
        last = self._reminders_checked
        self.check_reminders(max(last, now - REMINDER_CATCH_UP), now)
        self._reminders_checked = now
        self.store.set_state(REMINDERS_CHECKED, now.isoformat())

    # --- Fan-out -----------------------------------------------------------------------

    def notify(self, event: Event, world: World | None = None) -> str | None:
        """Queues the event for every device that wants it; answers the notification id,
        None when no device does or it was sent already."""
        if not self.enabled:
            return None
        if event.occurrence is not None and self.store.notified(
            event.kind, event.item_id, event.occurrence
        ):
            log.info("Hub push %s skipped: sent already", event.kind)
            return None
        wanted = []
        for target in self.store.push_targets():
            prefs = Prefs.of(target.prefs)
            if not prefs.categories.get(event.category, False):
                continue
            if event.skip_machine and (target.machine or APP_AUTHOR) == event.skip_machine:
                continue
            wanted.append((target, prefs))
        if not wanted:
            return None
        notification = self.store.add_notification(
            event.kind,
            event.item_id,
            event.space,
            event.title,
            event.subtitle,
            event.body,
            event.occurrence or "",
        )
        world = world if world is not None else self.world()
        now = time.time()
        for target, prefs in wanted:
            badge = (
                None
                if prefs.badge == "none"
                else attention_count(world, prefs.badge, target.machine)
            )
            if badge is not None:
                self._badges[target.device_id] = badge
            push = alert_push(
                event, notification.id, target, badge, now, self.strings, self.relayed
            )
            self._queue.put_nowait((target.device_id, push))
        log.info("Hub push %s queued for %d devices", event.kind, len(wanted))
        return notification.id

    def refresh_devices(self, changed: Iterable[str], cleared: Iterable[str]) -> None:
        """A silent push soon, gathering what changes meanwhile."""
        if not self.enabled:
            return
        changed, cleared = set(changed), list(cleared)
        if not changed and not cleared:
            return
        self._changed |= changed
        self._cleared += [n for n in cleared if n not in self._cleared]
        self._silent_wake.set()

    def _silent_pushes(self) -> list[tuple[str, Push]]:
        changed, cleared = self._changed, self._cleared[-MAX_CLEARED:]
        self._changed, self._cleared = set(), []
        self._silent_wake.clear()
        if not changed and not cleared:
            return []
        payload = silent_payload(changed, cleared)
        now = time.time()
        expires = int(now) + 3600
        targets = self.store.push_targets()
        pushes = [
            (
                target.device_id,
                Push(target.token, target.environment, payload, "background", 5, None, expires),
            )
            for target in targets
        ]
        return pushes + self._badge_pushes(targets, now)

    def _badge_pushes(self, targets: list[PushTarget], now: float) -> list[tuple[str, Push]]:
        """A badge-only push to each device whose count moved since the last one it got: a
        silent push may never wake the app, so the icon would keep an old count."""
        wanting = [(t, Prefs.of(t.prefs)) for t in targets]
        wanting = [(t, p) for t, p in wanting if p.badge != "none"]
        if not wanting:
            return []
        try:
            world = self.world()
        except Exception:
            log.exception("Hub push: the badge counts could not be computed")
            return []
        pushes = []
        for target, prefs in wanting:
            badge = attention_count(world, prefs.badge, target.machine)
            if self._badges.get(target.device_id) == badge:
                continue
            self._badges[target.device_id] = badge
            pushes.append((target.device_id, badge_push(target, badge, now)))
        return pushes

    # --- Sending -----------------------------------------------------------------------

    async def _send(self, device_id: str, push: Push) -> ApnsResult | None:
        assert self.transport is not None
        size = len(json.dumps(push.payload, ensure_ascii=False, separators=(",", ":")).encode())
        if size > MAX_PAYLOAD_BYTES:
            log.warning("Hub push to %s dropped: its payload is %d bytes", device_id, size)
            return None
        try:
            result = await self.transport.send(push)
            if result.gone:
                self.store.forget_apns_token(push.token)
                log.info(
                    "Hub push: %s's APNs token is gone (%s), cleared", device_id, result.reason
                )
            elif not result.ok:
                log.warning(
                    "Hub push to %s refused: %s %s", device_id, result.status, result.reason or ""
                )
        except Exception:
            log.exception("Hub push to %s failed", device_id)
            return None
        return result

    async def flush(self) -> list[ApnsResult | None]:
        """Sends everything queued now, the silent push included (tests, shutdown)."""
        results = []
        while not self._queue.empty():
            results.append(await self._send(*self._queue.get_nowait()))
        for device_id, push in self._silent_pushes():
            results.append(await self._send(device_id, push))
        return results

    async def _sender(self) -> None:
        while True:
            device_id, push = await self._queue.get()
            try:
                await self._send(device_id, push)
            except Exception:
                log.exception("the hub's push sender failed")

    async def _silent(self) -> None:
        while True:
            await self._silent_wake.wait()
            await asyncio.sleep(SILENT_DELAY_SECONDS)
            try:
                for device_id, push in self._silent_pushes():
                    await self._send(device_id, push)
            except Exception:
                log.exception("the hub's silent push failed")

    async def _minutes(self) -> None:
        while True:
            now = self._clock()
            await asyncio.sleep(60.5 - now.second - now.microsecond / 1e6)
            try:
                self.check_minute()
            except Exception:
                log.exception("the hub's reminder check failed")

    def start(self) -> None:
        """The background workers; nothing to start without a transport."""
        if not self.enabled or self._tasks:
            return
        try:
            self._reminders_checked = self._last_check()
        except Exception:
            log.exception("the hub's last reminder check could not be read")
            self._reminders_checked = self._clock()
        self._tasks = [asyncio.create_task(self._sender()) for _ in range(SEND_WORKERS)]
        self._tasks.append(asyncio.create_task(self._silent()))
        self._tasks.append(asyncio.create_task(self._minutes()))

    async def aclose(self) -> None:
        """Sends what is still queued, for a few seconds at most, then stops."""
        if self._tasks:
            try:
                await asyncio.wait_for(self.flush(), FLUSH_TIMEOUT_SECONDS)
            except TimeoutError:
                log.warning("Hub push: shutdown left queued pushes unsent")
            except Exception:
                log.exception("the hub's last pushes failed")
        for task in self._tasks:
            task.cancel()
        for task in self._tasks:
            with contextlib.suppress(asyncio.CancelledError):
                await task
        self._tasks = []
        if self.transport is not None:
            await self.transport.aclose()


# --- Routes ------------------------------------------------------------------------------

router = APIRouter(prefix=ROUTE, include_in_schema=False)
_APNS_TOKEN = re.compile(r"(?:[0-9a-f]{2}){16,100}")
_NOTIFICATION_ID = re.compile(r"n_[0-9a-f]{24}")
_LOCALE = re.compile(r"[A-Za-z]{2,8}(?:[-_][A-Za-z0-9]{1,8}){0,4}")


def push_center(request: Request) -> PushCenter:
    """The push center, for the push routes; 503 when pushes are off (API §11.3)."""
    center: PushCenter | None = getattr(request.app.state, "hub_push", None)
    if center is None or not center.enabled:
        raise HubError(503, "disabled", "Push notifications are not set up on this server.")
    return center


def _registration(body: dict[str, Any], bundle_id: str | None) -> tuple[str, str, dict[str, Any]]:
    token = body.get("apns_token")
    if not isinstance(token, str) or not _APNS_TOKEN.fullmatch(token.strip().lower()):
        raise invalid("apns_token", "apns_token is the device token in hexadecimal.")
    environment = choice_field(body, "environment", ENVIRONMENTS)
    sent_bundle = text_field(body, "bundle_id", 155)
    if bundle_id is not None and sent_bundle is not None and sent_bundle != bundle_id:
        raise invalid("bundle_id", f"This server sends to {bundle_id} only.")
    locale = text_field(body, "locale", 35)
    if locale is not None and not _LOCALE.fullmatch(locale):
        raise invalid("locale", "locale is a language tag such as en-US.")
    categories = body.get("categories", {})
    if not isinstance(categories, dict):
        raise invalid("categories", "categories maps each category to true or false.")
    for key, value in categories.items():
        if key in CATEGORIES and not isinstance(value, bool):
            raise invalid("categories", f"categories.{key} must be true or false.")
    hide = body.get("hide_titles", False)
    if not isinstance(hide, bool):
        raise invalid("hide_titles", "hide_titles must be true or false.")
    work = body.get("hide_work_titles", True)
    if not isinstance(work, bool):
        raise invalid("hide_work_titles", "hide_work_titles must be true or false.")
    badge = body.get("badge", "all")
    if badge not in BADGES:
        raise invalid("badge", f"badge must be one of: {', '.join(BADGES)}.")
    prefs = Prefs.of(
        {
            "categories": categories,
            "hide_titles": hide,
            "hide_work_titles": work,
            "badge": badge,
            "bundle_id": bundle_id or sent_bundle,
            "locale": locale,
        }
    )
    return token.strip().lower(), environment, prefs.as_json()


@router.put("/devices/me/push")
async def register_push(request: Request, me: AppDevice) -> Response:
    center = push_center(request)
    assert center.transport is not None
    body = await read_json(request)
    token, environment, prefs = _registration(body, center.transport.topic)
    device = hub_store(request).set_push(me.id, token, environment, prefs)
    if device is None:
        raise not_found("No such device.")
    log.info("Hub device %s registered for %s pushes", me.id, environment)
    content: dict[str, Any] = {"device": device.as_json(me=me.id)}
    relay = center.transport if isinstance(center.transport, RelayClient) else None
    if relay is not None:
        # Never fails the registration: a token the relay missed is registered again when a
        # push to it is refused.
        await relay.add_device(token)
        if relay.hub_id:
            content["relay_hub"] = relay.hub_id
    return respond(request, content)


@router.delete("/devices/me/push")
async def unregister_push(request: Request, me: AppDevice) -> Response:
    center = push_center(request)
    if isinstance(center.transport, RelayClient):
        token = next(
            (t.token for t in hub_store(request).push_targets() if t.device_id == me.id), None
        )
        if token:
            await center.transport.remove_device(token)
    hub_store(request).clear_push(me.id)
    log.info("Hub device %s unregistered from pushes", me.id)
    return no_content()


@router.get("/notifications/{notification_id}")
async def read_notification(notification_id: str, request: Request, me: AppDevice) -> Response:
    push_center(request)
    found = (
        hub_store(request).notification(notification_id)
        if _NOTIFICATION_ID.fullmatch(notification_id)
        else None
    )
    if found is None:
        raise not_found("No such notification, or it is older than 7 days.")
    content = {
        "title": found.title,
        "subtitle": found.subtitle,
        "body": found.body,
        "kind": found.kind,
        "id": found.item_id,
        "space": found.space,
    }
    return respond(request, content)
