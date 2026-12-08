"""A backup of the hub's own state (docs/hub.md, "Backing it up"): a gzipped tar of
``HUB_DIR`` written to standard output, safe to take while the agent runs.

The SQLite databases run in WAL mode, so copying their files could catch a write half
done: each one is copied through SQLite's backup API instead, into one consistent file in
a temporary folder (``TMPDIR``, else ``/tmp``), one at a time. What the server rebuilds
by itself is left out (decrypted copies of the notes repository, kb's map, what GitHub
shows again), and so are the kept positions and the hub's signing key (see below).

    docker compose exec -T agent python -m lineup_agent.hub_backup > hub.tar.gz
"""

from __future__ import annotations

import argparse
import os
import sqlite3
import sys
import tarfile
import tempfile
import time
from pathlib import Path
from typing import BinaryIO

DATABASES = ("hub.sqlite", "sessions.sqlite", "chat.sqlite")
FILES = (
    "settings.json",
    "features.json",
    "main-channels.json",
    "github.json",
    "push-relay.json",
    "location.json",
    "places.json",
    "location-settings.json",
)
# Rebuilt from the notes repository at startup, from kb or from GitHub, and some of them
# decrypted: never worth a copy.
REBUILT = ("cache.json", "pr-snapshot.json", "kb-graph.json", "github-sync.json")
# Never copied: location-history.sqlite holds the positions only as many days as the user
# chose, and a backup would keep them longer; handoff-key (HUB_SIGNING) would let whoever
# holds the archive sign notes that run on the user's computers. A lost key is made again
# and trusted once more on each computer. chat-files/ (the chat's files and voice notes)
# is kept only FILES_KEEP_DAYS, as the chat apps keep theirs.
LEFT_OUT = ("location-history.sqlite", "handoff-key", "chat-files")
ARCHIVE_ROOT = "hub"
# GNU headers write a size of 8 GiB or more in base-256 in the header itself, which
# busybox tar reads; PAX puts it only in an extended record.
FORMAT = tarfile.GNU_FORMAT


def _entry(name: str, mode: int, mtime: float) -> tarfile.TarInfo:
    """Owned by the agent's user, so a restore into an empty volume stays writable."""
    info = tarfile.TarInfo(name)
    info.mode = mode
    info.mtime = int(mtime)
    info.uid, info.gid = os.getuid(), os.getgid()
    return info


def _add(archive: tarfile.TarFile, name: str, path: Path, mtime: float) -> None:
    """Streamed from the file: a transcript store of several GB never sits in memory."""
    info = _entry(f"{ARCHIVE_ROOT}/{name}", 0o600, mtime)
    with path.open("rb") as data:
        info.size = os.fstat(data.fileno()).st_size
        archive.addfile(info, data)


def _snapshot(database: Path, scratch: Path) -> Path:
    """The database as one file in ``scratch``, its WAL folded in, read without blocking
    the agent."""
    copy = scratch / database.name
    source = sqlite3.connect(database)
    try:
        target = sqlite3.connect(copy)
        try:
            source.backup(target)
            target.execute("PRAGMA journal_mode=DELETE")
        finally:
            target.close()
    finally:
        source.close()
    return copy


def backup(hub_dir: Path, out: BinaryIO, *, sessions: bool = True) -> list[str]:
    """Writes the archive to ``out`` and answers the names it holds."""
    if not hub_dir.is_dir():
        raise FileNotFoundError(f"No hub folder at {hub_dir}.")
    kept: list[str] = []
    now = time.time()
    with (
        tempfile.TemporaryDirectory() as scratch,
        tarfile.open(fileobj=out, mode="w:gz", format=FORMAT) as archive,
    ):
        folder = _entry(ARCHIVE_ROOT, 0o700, now)
        folder.type = tarfile.DIRTYPE
        archive.addfile(folder)
        for name in DATABASES:
            database = hub_dir / name
            if not database.is_file() or (name == "sessions.sqlite" and not sessions):
                continue
            copy = _snapshot(database, Path(scratch))
            try:
                _add(archive, name, copy, now)
            finally:
                # One copy at a time in the scratch folder, not the whole folder at once.
                copy.unlink()
            kept.append(name)
        for name in FILES:
            path = hub_dir / name
            if path.is_file():
                _add(archive, name, path, path.stat().st_mtime)
                kept.append(name)
    return kept


def default_hub_dir() -> str:
    """``HUB_DIR``, else ``DATA_DIR/hub``, as the agent picks it."""
    return os.environ.get("HUB_DIR") or str(Path(os.environ.get("DATA_DIR") or "data") / "hub")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="python -m lineup_agent.hub_backup",
        description="Write a backup of the hub's state (HUB_DIR) to standard output.",
    )
    parser.add_argument("--hub-dir", default=default_hub_dir())
    parser.add_argument(
        "--no-sessions",
        action="store_true",
        help="leave out sessions.sqlite (the transcripts, the largest file)",
    )
    args = parser.parse_args(argv)
    if sys.stdout.isatty():
        print("Redirect the output to a file: ... > hub.tar.gz", file=sys.stderr)
        return 2
    try:
        kept = backup(Path(args.hub_dir), sys.stdout.buffer, sessions=not args.no_sessions)
    except (OSError, sqlite3.Error) as exc:
        print(f"Backup failed: {exc}", file=sys.stderr)
        return 1
    sys.stdout.buffer.flush()
    print(f"Backed up {', '.join(kept) or 'nothing'} from {args.hub_dir}.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
