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
kept on that row.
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
    from intelligent_home_agent.tools.place_names import PlaceNamer

log = logging.getLogger(__name__)

HISTORY_DB = "location-history.sqlite"
SETTINGS_FILE = "location-settings.json"
DEFAULT_DAYS = 3
MAX_DAYS = 366
PURGE_EVERY_S = 3600
# Two positions this close (metres) are the same place; a phone standing still in a city
# reports fixes a few hundred metres apart from the cell towers.
STAY_RADIUS_M = 250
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

    def takes(self, row: Row, zone: dict[str, Any] | None) -> bool:
        if self.zone is not None or zone is not None:
            return self.zone is not None and zone is not None and self.zone["id"] == zone["id"]
        return distance_m(self.anchor.here, row.here) <= STAY_RADIUS_M

    def add(self, row: Row) -> None:
        self.start, self.end = min(self.start, row.at), max(self.end, row.at)
        self.count += 1
        if _precision(row) < _precision(self.anchor):
            self.anchor = row
        if self.address is None and row.address:
            self.address = row.address

    @property
    def named(self) -> dict[str, Any] | None:
        return self.anchor.address or self.address

    def as_json(self) -> dict[str, Any]:
        return {
            "start": iso(datetime.fromtimestamp(self.start, UTC)),
            "end": iso(datetime.fromtimestamp(self.end, UTC)),
            "latitude": self.anchor.latitude,
            "longitude": self.anchor.longitude,
            "accuracy_m": self.anchor.accuracy_m,
            "count": self.count,
            "zone": {"id": self.zone["id"], "name": self.zone["name"]} if self.zone else None,
            "address": None if self.zone else self.named,
        }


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
            return stays, stays[-1].start
        stays.append(Stay(row.at, row.at, row, zone, address=row.address))
    return stays, None


class HistorySettings:
    """How many days of positions the hub keeps: ``LOCATION_HISTORY_DAYS`` until the app
    changes it, then the file's."""

    def __init__(self, path: Path, default_days: int) -> None:
        self.path = path
        self.default_days = max(0, min(MAX_DAYS, default_days))
        self._days = self._load()

    def _load(self) -> int:
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except FileNotFoundError:
            return self.default_days
        except (OSError, ValueError) as exc:
            log.warning("Location settings %s unreadable (%s): the default", self.path, exc)
            return self.default_days
        days = data.get("history_days") if isinstance(data, dict) else None
        if isinstance(days, bool) or not isinstance(days, int) or not 0 <= days <= MAX_DAYS:
            log.warning("Location settings %s hold no valid history_days: the default", self.path)
            return self.default_days
        return days

    @property
    def days(self) -> int:
        return self._days

    def set_days(self, days: int, by: str) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        handle, temporary = tempfile.mkstemp(dir=self.path.parent, prefix=".location-settings-")
        try:
            with os.fdopen(handle, "w", encoding="utf-8") as file:
                json.dump({"history_days": days, "updated_by": by}, file)
                file.write("\n")
            os.replace(temporary, self.path)
        except BaseException:
            Path(temporary).unlink(missing_ok=True)
            raise
        self._days = days

    def as_json(self) -> dict[str, Any]:
        return {"history_days": self.days, "default_days": self.default_days, "max_days": MAX_DAYS}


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
        """Keeps a position unless the history is off or it is older than the days kept."""
        when = parse_instant(fix.get("recorded_at"))
        if self.days == 0 or when is None or when < self.cutoff():
            return False
        with self._lock:
            self._db.execute(
                "INSERT OR IGNORE INTO positions (at, latitude, longitude, accuracy_m, source) "
                "VALUES (?, ?, ?, ?, ?)",
                (
                    int(when.timestamp()),
                    fix["latitude"],
                    fix["longitude"],
                    fix.get("accuracy_m"),
                    fix.get("source"),
                ),
            )
        self.purge()
        return True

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
        return [s for s in stays if s.zone is None and not s.named]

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
