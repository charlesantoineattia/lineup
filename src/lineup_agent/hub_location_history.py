"""The positions Lineup sent, kept as long as the user chose (docs/location.md).

Lineup's position history screen and the assistant's ``get_my_location_history`` read them;
nothing else does: not the memory, the notes, nor the journal the nightly review reads.

Storage: ``location-history.sqlite`` in the hub's folder, one row per position keyed by its
instant (an index by date), so a period is read without going through the rest, however
long the history. How many days are kept (``LOCATION_HISTORY_DAYS``, 3 by default, changed
from the app) is in ``location-settings.json`` beside it; 0 keeps no history at all, only
the last position of ``location.json``. Past that many days a position is deleted on every
write and by an hourly purge, and at once when the setting is lowered.

Read, the positions come as stays: consecutive positions in the same zone, or within
``STAY_RADIUS_M`` of the stay's most precise fix, make one stay ("Office, 9:00 to 18:00")
with its number of positions. A stay outside the zones gets its place in words from the
reverse geocoder (tools/place_names.py), when it is on, asked for its most precise fix and
kept on that row. Brief stays in a row (the phone on the way, reporting every 100 m with
Lineup's regular tracking) are one move instead, with its distance and its path, never
named.

A visit (iOS's arrivals and departures) is kept as two positions, at the arrival and at the
departure. A phone standing still keeps reporting: of three positions in a row at one spot,
the middle one goes, so the history keeps when the stay began and when it ended.
"""

from __future__ import annotations

import asyncio
import contextlib
import json
import logging
import math
import os
import sqlite3
import tempfile
import threading
from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from lineup_agent.tools.place_names import PlaceNamer

log = logging.getLogger(__name__)

HISTORY_DB = "location-history.sqlite"
SETTINGS_FILE = "location-settings.json"
DEFAULT_DAYS = 3
MAX_DAYS = 366
PURGE_EVERY_S = 3600
# Two positions this close (metres) are the same place; a phone standing still in a city
# reports fixes a few hundred metres apart from the cell towers.
STAY_RADIUS_M = 250
# Three positions in a row this close (metres): the phone stood still, the middle one goes.
STILL_M = 100
# A stay outside the zones shorter than this, followed or preceded by another, is a move.
BRIEF_S = 300
# The points a move's path gives at most.
PATH_POINTS = 100
# Hours without anything from the phone, with regular tracking on, before the user is told.
DEFAULT_LOST_PHONE_HOURS = 6
MAX_LOST_PHONE_HOURS = 72
# Lookups that fail in a row before a naming pass stops (OpenStreetMap unreachable).
NAMING_FAILURES = 3
BATCH = 500

_SCHEMA = """
CREATE TABLE IF NOT EXISTS positions (
    at INTEGER NOT NULL,
    latitude REAL NOT NULL,
    longitude REAL NOT NULL,
    accuracy_m REAL,
    source TEXT,
    address TEXT,
    PRIMARY KEY (at, latitude, longitude)
) WITHOUT ROWID;
"""


def distance_m(a: tuple[float, float], b: tuple[float, float]) -> float:
    lat1, lon1, lat2, lon2 = map(math.radians, (*a, *b))
    h = (
        math.sin((lat2 - lat1) / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    )
    return 2 * 6_371_000 * math.asin(math.sqrt(h))


def iso(when: datetime) -> str:
    return when.astimezone(UTC).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def parse_instant(value: Any) -> datetime | None:
    if not isinstance(value, str):
        return None
    try:
        when = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return when if when.tzinfo else None


@dataclass
class Row:
    at: int
    latitude: float
    longitude: float
    accuracy_m: float | None
    source: str | None
    address: dict[str, Any] | None

    @property
    def here(self) -> tuple[float, float]:
        return (self.latitude, self.longitude)


@dataclass
class Stay:
    """Consecutive positions at one place; ``anchor`` is the most precise of them."""

    start: int
    end: int
    anchor: Row
    zone: dict[str, Any] | None
    count: int = 1
    address: dict[str, Any] | None = None
    rows: list[Row] = field(default_factory=list, repr=False)
    # Brief stays in a row: the way from one place to the next, newest point first.
    moving: bool = False

    def takes(self, row: Row, zone: dict[str, Any] | None) -> bool:
        if self.zone is not None or zone is not None:
            return self.zone is not None and zone is not None and self.zone["id"] == zone["id"]
        return distance_m(self.anchor.here, row.here) <= STAY_RADIUS_M

    def add(self, row: Row) -> None:
        self.start, self.end = min(self.start, row.at), max(self.end, row.at)
        self.count += 1
        self.rows.append(row)
        if _precision(row) < _precision(self.anchor):
            self.anchor = row
        if self.address is None and row.address:
            self.address = row.address

    def brief(self, left_at: int) -> bool:
        """Passed through: outside the zones, no visit, and the next stay began (``left_at``)
        less than BRIEF_S after this one did. A lone position hours before the next is a
        stay, not a passage."""
        return (
            self.zone is None
            and left_at - self.start < BRIEF_S
            and all(row.source != "visit" for row in self.rows)
        )

    @property
    def named(self) -> dict[str, Any] | None:
        if self.moving:
            return None
        return self.anchor.address or self.address

    @property
    def distance_m(self) -> float:
        points = [row.here for row in self.rows]
        return sum(distance_m(a, b) for a, b in zip(points, points[1:], strict=False))

    def path(self) -> list[list[float]]:
        """The move's points, oldest first, at most PATH_POINTS (the first and last kept)."""
        points = [[row.latitude, row.longitude] for row in reversed(self.rows)]
        if len(points) <= PATH_POINTS:
            return points
        step = (len(points) - 1) / (PATH_POINTS - 1)
        return [points[round(i * step)] for i in range(PATH_POINTS)]

    def as_json(self) -> dict[str, Any]:
        shown = {
            "start": iso(datetime.fromtimestamp(self.start, UTC)),
            "end": iso(datetime.fromtimestamp(self.end, UTC)),
            "latitude": self.anchor.latitude,
            "longitude": self.anchor.longitude,
            "accuracy_m": self.anchor.accuracy_m,
            "count": self.count,
            "zone": {"id": self.zone["id"], "name": self.zone["name"]} if self.zone else None,
            "address": None if self.zone else self.named,
        }
        if self.moving:
            shown |= {"moving": True, "distance_m": round(self.distance_m), "path": self.path()}
        return shown


def _precision(row: Row) -> float:
    return row.accuracy_m if row.accuracy_m is not None else 10_000.0


def zone_at(row: Row, zones: list[dict[str, Any]]) -> dict[str, Any] | None:
    inside = [
        (distance_m(row.here, (z["latitude"], z["longitude"])), z)
        for z in zones
        if distance_m(row.here, (z["latitude"], z["longitude"])) <= z["radius_m"]
    ]
    return min(inside, key=lambda pair: pair[0])[1] if inside else None


def stays_of(
    rows_newest_first: Iterable[Row], zones: list[dict[str, Any]], limit: int
) -> tuple[list[Stay], int | None]:
    """The stays of these rows, newest first, ``limit`` at most, each one whole; back with
    them the instant (exclusive) the next page ends at, or None when nothing is left."""
    stays: list[Stay] = []
    for row in rows_newest_first:
        zone = zone_at(row, zones)
        if stays and stays[-1].takes(row, zone):
            stays[-1].add(row)
            continue
        if len(stays) == limit:
            end = stays[-1].start
            return moves_of(stays), end
        stays.append(Stay(row.at, row.at, row, zone, address=row.address, rows=[row]))
    return moves_of(stays), None


def moves_of(stays: list[Stay]) -> list[Stay]:
    """Brief stays in a row (newest first) made one move: the phone was on its way. The
    newest stay is never brief: nothing says the phone left it."""
    brief = [i > 0 and stay.brief(stays[i - 1].start) for i, stay in enumerate(stays)]
    merged: list[Stay] = []
    for i, stay in enumerate(stays):
        last = merged[-1] if merged else None
        if last is not None and brief[i] and (last.moving or brief[i - 1]):
            last.moving = True
            last.start = min(last.start, stay.start)
            last.count += stay.count
            last.rows.extend(stay.rows)
            if _precision(stay.anchor) < _precision(last.anchor):
                last.anchor = stay.anchor
            continue
        merged.append(stay)
    return merged


class HistorySettings:
    """How many days of positions the hub keeps (``LOCATION_HISTORY_DAYS``) and after how
    many hours of silence a phone on regular tracking is said lost
    (``LOCATION_LOST_PHONE_HOURS``, 0: never), until the app changes them, then the file's."""

    def __init__(
        self, path: Path, default_days: int, default_lost_hours: int = DEFAULT_LOST_PHONE_HOURS
    ) -> None:
        self.path = path
        self.default_days = max(0, min(MAX_DAYS, default_days))
        self.default_lost_hours = max(0, min(MAX_LOST_PHONE_HOURS, default_lost_hours))
        self._days, self._lost_hours = self._load()

    def _load(self) -> tuple[int, int]:
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except FileNotFoundError:
            return self.default_days, self.default_lost_hours
        except (OSError, ValueError) as exc:
            log.warning("Location settings %s unreadable (%s): the default", self.path, exc)
            return self.default_days, self.default_lost_hours
        data = data if isinstance(data, dict) else {}
        days = data.get("history_days")
        if not _whole(days, MAX_DAYS):
            log.warning("Location settings %s hold no valid history_days: the default", self.path)
            days = self.default_days
        hours = data.get("lost_phone_hours", self.default_lost_hours)
        if not _whole(hours, MAX_LOST_PHONE_HOURS):
            hours = self.default_lost_hours
        return days, hours

    @property
    def days(self) -> int:
        return self._days

    @property
    def lost_phone_hours(self) -> int:
        return self._lost_hours

    def set_days(self, days: int, by: str) -> None:
        self._write(days, self._lost_hours, by)
        self._days = days

    def set_lost_phone_hours(self, hours: int, by: str) -> None:
        self._write(self._days, hours, by)
        self._lost_hours = hours

    def _write(self, days: int, hours: int, by: str) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        handle, temporary = tempfile.mkstemp(dir=self.path.parent, prefix=".location-settings-")
        try:
            with os.fdopen(handle, "w", encoding="utf-8") as file:
                json.dump({"history_days": days, "lost_phone_hours": hours, "updated_by": by}, file)
                file.write("\n")
            os.replace(temporary, self.path)
        except BaseException:
            Path(temporary).unlink(missing_ok=True)
            raise

    def as_json(self) -> dict[str, Any]:
        return {
            "history_days": self.days,
            "default_days": self.default_days,
            "max_days": MAX_DAYS,
            "lost_phone_hours": self.lost_phone_hours,
            "default_lost_phone_hours": self.default_lost_hours,
            "max_lost_phone_hours": MAX_LOST_PHONE_HOURS,
        }


def _whole(value: Any, high: int) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and 0 <= value <= high


class LocationHistory:
    def __init__(
        self,
        path: Path,
        settings: HistorySettings,
        clock: Callable[[], datetime] = lambda: datetime.now(UTC),
    ) -> None:
        self.path = path
        self.settings = settings
        self._clock = clock
        self._lock = threading.Lock()
        path.parent.mkdir(parents=True, exist_ok=True)
        self._db = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
        with contextlib.suppress(OSError):
            os.chmod(path, 0o600)
        self._db.execute("PRAGMA journal_mode=WAL")
        self._db.executescript(_SCHEMA)
        self.namer: PlaceNamer | None = None
        self._naming: asyncio.Task | None = None

    @property
    def days(self) -> int:
        return self.settings.days

    def cutoff(self) -> datetime:
        return self._clock() - timedelta(days=self.days)

    def close(self) -> None:
        with self._lock:
            self._db.close()

    def add(self, fix: dict[str, Any]) -> bool:
        """Keeps a position unless the history is off or it is older than the days kept; a
        visit at its arrival and at its departure."""
        instants = [fix.get("arrived_at"), fix.get("departed_at")]
        if fix.get("source") != "visit" or not any(instants):
            instants = [fix.get("recorded_at")]
        kept = False
        for when in filter(None, map(parse_instant, instants)):
            if self.days == 0 or when < self.cutoff():
                continue
            at = int(when.timestamp())
            with self._lock:
                self._db.execute(
                    "INSERT OR IGNORE INTO positions (at, latitude, longitude, accuracy_m, source) "
                    "VALUES (?, ?, ?, ?, ?)",
                    (
                        at,
                        fix["latitude"],
                        fix["longitude"],
                        fix.get("accuracy_m"),
                        fix.get("source"),
                    ),
                )
                self._thin(at)
            kept = True
        if kept:
            self.purge()
        return kept

    def _thin(self, at: int) -> None:
        """A phone standing still: of the three newest positions at one spot, the middle one
        goes, unless it is a visit's or the most precise of the three."""
        three = self._db.execute(
            "SELECT at, latitude, longitude, accuracy_m, source FROM positions "
            "ORDER BY at DESC LIMIT 3"
        ).fetchall()
        if len(three) < 3 or three[0][0] != at:
            return
        rows = [Row(a, lat, lon, acc, src, None) for a, lat, lon, acc, src in three]
        newest, middle, oldest = rows
        if middle.source == "visit" or _precision(middle) < min(map(_precision, (newest, oldest))):
            return
        if all(distance_m(middle.here, row.here) <= STILL_M for row in (newest, oldest)):
            self._db.execute(
                "DELETE FROM positions WHERE at = ? AND latitude = ? AND longitude = ?",
                (middle.at, middle.latitude, middle.longitude),
            )

    def set_days(self, days: int, by: str) -> int:
        """Changes how many days are kept; back, how many positions went at once."""
        self.settings.set_days(days, by)
        return self.purge()

    def purge(self) -> int:
        """Deletes what is past the days kept (everything at 0); back, how many went."""
        with self._lock:
            if self.days == 0:
                cursor = self._db.execute("DELETE FROM positions")
            else:
                cursor = self._db.execute(
                    "DELETE FROM positions WHERE at < ?", (int(self.cutoff().timestamp()),)
                )
            return cursor.rowcount

    async def purge_forever(self) -> None:
        while True:
            try:
                if dropped := self.purge():
                    log.info("Location history: %d position(s) past the days kept deleted", dropped)
            except Exception:
                log.exception("Location history purge failed")
            await asyncio.sleep(PURGE_EVERY_S)

    def clear(self) -> None:
        with self._lock:
            self._db.execute("DELETE FROM positions")

    def count(self) -> int:
        with self._lock:
            return self._db.execute("SELECT COUNT(*) FROM positions").fetchone()[0]

    def rows(self, start: datetime, end: datetime) -> Iterator[Row]:
        """The positions from ``start`` (included) to ``end`` (excluded), newest first, read
        a few hundred at a time through the primary key, so a long history is never read
        whole."""
        if self.days == 0:
            return
        low = int(max(start, self.cutoff()).timestamp())
        after: tuple[int, float, float] = (int(end.timestamp()), -1000.0, -1000.0)
        while True:
            with self._lock:
                batch = self._db.execute(
                    "SELECT at, latitude, longitude, accuracy_m, source, address FROM positions "
                    "WHERE at >= ? AND (at, latitude, longitude) < (?, ?, ?) "
                    "ORDER BY at DESC, latitude DESC, longitude DESC LIMIT ?",
                    (low, *after, BATCH),
                ).fetchall()
            for at, lat, lon, accuracy, source, address in batch:
                yield Row(at, lat, lon, accuracy, source, _words(address))
            if len(batch) < BATCH:
                return
            after = (batch[-1][0], batch[-1][1], batch[-1][2])

    def stays(
        self, start: datetime, end: datetime, zones: list[dict[str, Any]], limit: int
    ) -> tuple[list[Stay], int | None]:
        return stays_of(self.rows(start, end), zones, limit)

    def name(self, row: Row, words: dict[str, Any]) -> None:
        with self._lock:
            self._db.execute(
                "UPDATE positions SET address = ? WHERE at = ? AND latitude = ? AND longitude = ?",
                (json.dumps(words, ensure_ascii=False), row.at, row.latitude, row.longitude),
            )
        row.address = words

    def unnamed(self, stays: Iterable[Stay]) -> list[Stay]:
        return [s for s in stays if s.zone is None and not s.moving and not s.named]

    def name_in_background(self, stays: list[Stay]) -> int:
        """Starts naming these stays' places, newest first, unless a pass already runs;
        back, how many wait for their words."""
        waiting = self.unnamed(stays)
        if waiting and self.namer is not None and (self._naming is None or self._naming.done()):
            self._naming = asyncio.create_task(self._name_all(waiting))
        return len(waiting) if self.namer is not None else 0

    async def name_now(self, stays: list[Stay], budget: int) -> None:
        """Names up to ``budget`` stays before answering (the assistant's tool)."""
        await self._name_all(self.unnamed(stays)[:budget])

    async def _name_all(self, stays: list[Stay]) -> None:
        if self.namer is None:
            return
        failures = 0
        for stay in stays:
            row = stay.anchor
            try:
                words = await self.namer.name(row.latitude, row.longitude, row.accuracy_m)
            except Exception:
                log.exception("Naming a stay of the history failed")
                words = None
            if words is None:
                failures += 1
                if failures >= NAMING_FAILURES:
                    return
                continue
            failures = 0
            with contextlib.suppress(sqlite3.Error):
                self.name(row, words)
            stay.address = words


def _words(text: str | None) -> dict[str, Any] | None:
    if not text:
        return None
    try:
        words = json.loads(text)
    except ValueError:
        return None
    return words if isinstance(words, dict) else None
