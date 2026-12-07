"""The backup of the hub's state (hub_backup.py, docs/hub.md): consistent copies of the live
WAL databases, the small state files, never the decrypted copies the server rebuilds by
itself, the kept positions or the signing key."""

import gzip
import io
import os
import sqlite3
import subprocess
import sys
import tarfile
import tracemalloc
from pathlib import Path

import pytest

from intelligent_home_agent import hub_backup
from intelligent_home_agent.hub_store import HubStore

ROOT = Path(__file__).resolve().parent.parent


@pytest.fixture
def hub_dir(tmp_path):
    folder = tmp_path / "hub"
    store = HubStore(folder / "hub.sqlite")
    store.mint_code("app", "Sam's iPhone", "agent")
    sessions = sqlite3.connect(folder / "sessions.sqlite")
    sessions.execute("PRAGMA journal_mode=WAL")
    sessions.execute("CREATE TABLE sessions (id TEXT)")
    sessions.execute("INSERT INTO sessions VALUES ('s1')")
    sessions.commit()
    (folder / "settings.json").write_text('{"pro_groups": ["work"]}')
    (folder / "features.json").write_text('{"meals": false}')
    (folder / "github.json").write_text('{"refreshed_at": null}')
    (folder / "cache.json").write_text('{"files": {"reminders/a.md": "decrypted"}}')
    (folder / "pr-snapshot.json").write_text("{}")
    (folder / "kb-graph.json").write_text('{"graph": {"nodes": [{"title": "decrypted"}]}}')
    (folder / "github-sync.json").write_text('{"section": {"reviews": [{"title": "decrypted"}]}}')
    (folder / "handoff-key").write_text("-----BEGIN OPENSSH PRIVATE KEY-----\nsigning\n")
    # Both stay open, their writes still in the WAL, as while the agent runs.
    yield folder
    sessions.close()
    store.close()


def opened(data: bytes) -> dict[str, tarfile.TarInfo]:
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        return {member.name: member for member in archive.getmembers()}


def extracted(data: bytes, into: Path) -> Path:
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        archive.extractall(into, filter="data")
    return into / "hub"


def test_the_live_databases_and_the_state_files_are_kept(hub_dir, tmp_path):
    assert (hub_dir / "hub.sqlite-wal").exists()
    out = io.BytesIO()

    kept = hub_backup.backup(hub_dir, out)

    assert kept == [
        "hub.sqlite",
        "sessions.sqlite",
        "settings.json",
        "features.json",
        "github.json",
    ]
    members = opened(out.getvalue())
    folder = members.pop("hub")
    assert folder.isdir() and folder.mode == 0o700
    assert sorted(members) == sorted(f"hub/{name}" for name in kept)
    assert all(member.mode == 0o600 for member in members.values())
    assert {member.uid for member in [folder, *members.values()]} == {os.getuid()}
    restored = extracted(out.getvalue(), tmp_path / "restored")
    assert not list(restored.glob("*-wal")) and not list(restored.glob("*-shm"))
    copy = sqlite3.connect(restored / "hub.sqlite")
    assert copy.execute("PRAGMA journal_mode").fetchone() == ("delete",)
    assert copy.execute("SELECT name FROM pairing_codes").fetchall() == [("Sam's iPhone",)]
    copy.close()
    sessions = sqlite3.connect(restored / "sessions.sqlite")
    assert sessions.execute("SELECT id FROM sessions").fetchall() == [("s1",)]
    sessions.close()
    assert HubStore(restored / "hub.sqlite").devices() == []


def test_the_decrypted_copies_and_the_signing_key_are_left_out(hub_dir):
    assert all((hub_dir / name).is_file() for name in hub_backup.REBUILT)
    out = io.BytesIO()
    hub_backup.backup(hub_dir, out)

    raw = gzip.decompress(out.getvalue())
    assert b"decrypted" not in raw
    assert b"PRIVATE KEY" not in raw
    names = set(opened(out.getvalue()))
    assert not {f"hub/{name}" for name in hub_backup.REBUILT + hub_backup.LEFT_OUT} & names


def test_the_kept_positions_are_never_backed_up_but_their_setting_is(hub_dir):
    """A backup would keep them past the days the hub holds them."""
    (hub_dir / "location.json").write_text('{"last": null, "transitions": []}')
    (hub_dir / "location-settings.json").write_text('{"history_days": 30}')
    history = sqlite3.connect(hub_dir / "location-history.sqlite")
    history.execute("CREATE TABLE positions (at INTEGER, latitude REAL)")
    history.execute("INSERT INTO positions VALUES (1, 0.0)")
    history.commit()
    history.close()
    out = io.BytesIO()
    kept = hub_backup.backup(hub_dir, out)

    assert "location.json" in kept and "location-settings.json" in kept
    assert "location-history.sqlite" not in kept
    assert not any("location-history" in name for name in opened(out.getvalue()))


def test_the_archive_has_gnu_headers(hub_dir):
    out = io.BytesIO()
    hub_backup.backup(hub_dir, out)

    raw = gzip.decompress(out.getvalue())
    assert raw[257:265] == tarfile.GNU_MAGIC


def test_a_member_of_8_gib_or_more_keeps_its_size_in_the_header_itself():
    # busybox tar reads only path and linkpath from PAX records: the size must be in the
    # 512-byte header, as base-256 (high bit set), with no extended header before it.
    info = tarfile.TarInfo("hub/sessions.sqlite")
    info.size = 9 * 1024**3
    header = info.tobuf(hub_backup.FORMAT, "utf-8", "surrogateescape")

    assert len(header) == tarfile.BLOCKSIZE
    assert header[124] & 0x80
    assert tarfile.TarInfo.frombuf(header, "utf-8", "surrogateescape").size == info.size


def test_the_transcripts_can_be_left_out(hub_dir):
    out = io.BytesIO()
    assert "sessions.sqlite" not in hub_backup.backup(hub_dir, out, sessions=False)
    assert "hub/sessions.sqlite" not in opened(out.getvalue())


def test_a_large_database_is_streamed_rather_than_held_in_memory(hub_dir, tmp_path):
    # The copy and gzip buffers take about 3 MB whatever the size.
    size = 24 * 1024 * 1024
    big = sqlite3.connect(hub_dir / "sessions.sqlite")
    big.execute("CREATE TABLE blobs (data BLOB)")
    big.execute("INSERT INTO blobs VALUES (randomblob(?))", (size,))
    big.commit()
    big.close()
    out = tmp_path / "hub.tar.gz"

    tracemalloc.start()
    try:
        with out.open("wb") as file:
            hub_backup.backup(hub_dir, file)
        peak = tracemalloc.get_traced_memory()[1]
    finally:
        tracemalloc.stop()

    assert out.stat().st_size > size  # random bytes do not compress
    assert peak < size / 4


def test_a_hub_not_started_yet_has_nothing_to_back_up(tmp_path):
    (tmp_path / "empty").mkdir()
    out = io.BytesIO()
    assert hub_backup.backup(tmp_path / "empty", out) == []
    assert list(opened(out.getvalue())) == ["hub"]
    with pytest.raises(FileNotFoundError, match="No hub folder"):
        hub_backup.backup(tmp_path / "missing", io.BytesIO())


def test_the_folder_is_the_one_the_agent_uses(monkeypatch):
    monkeypatch.delenv("HUB_DIR", raising=False)
    monkeypatch.delenv("DATA_DIR", raising=False)
    assert hub_backup.default_hub_dir() == str(Path("data") / "hub")
    monkeypatch.setenv("DATA_DIR", "/srv/agent")
    assert hub_backup.default_hub_dir() == str(Path("/srv/agent") / "hub")
    monkeypatch.setenv("HUB_DIR", "/srv/hub")
    assert hub_backup.default_hub_dir() == "/srv/hub"


def run(*args: str) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(
        [sys.executable, "-m", "intelligent_home_agent.hub_backup", *args],
        capture_output=True,
        cwd=ROOT,
        env={"PYTHONPATH": str(ROOT / "src")},
        check=False,
    )


def test_the_command_writes_the_archive_to_its_output(hub_dir):
    done = run("--hub-dir", str(hub_dir), "--no-sessions")

    assert done.returncode == 0, done.stderr
    names = sorted(opened(done.stdout))
    assert names == [
        "hub",
        "hub/features.json",
        "hub/github.json",
        "hub/hub.sqlite",
        "hub/settings.json",
    ]
    assert b"Backed up hub.sqlite, settings.json, features.json, github.json" in done.stderr


def test_the_command_says_why_it_failed(tmp_path):
    done = run("--hub-dir", str(tmp_path / "missing"))
    assert done.returncode == 1 and b"Backup failed: No hub folder" in done.stderr


def test_the_command_refuses_to_write_the_archive_to_a_terminal(monkeypatch, capsys):
    monkeypatch.setattr(sys.stdout, "isatty", lambda: True)
    assert hub_backup.main(["--hub-dir", "anywhere"]) == 2
    assert "Redirect the output" in capsys.readouterr().err
