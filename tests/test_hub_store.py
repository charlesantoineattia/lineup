import sqlite3
import stat
import sys
from datetime import UTC, datetime, timedelta

import pytest

from lineup_agent import hub_store
from lineup_agent.hub_store import (
    CODE_ALPHABET,
    CODE_LENGTH,
    HubStore,
    digest,
    iso,
    normalized_code,
)

START = datetime(2026, 11, 26, 9, 0, tzinfo=UTC)


class Clock:
    def __init__(self) -> None:
        self.at = START

    def __call__(self) -> datetime:
        return self.at

    def advance(self, **delta: float) -> None:
        self.at += timedelta(**delta)


@pytest.fixture
def clock():
    return Clock()


@pytest.fixture
def store(tmp_path, clock):
    hub = HubStore(tmp_path / "hub" / "hub.sqlite", now=clock)
    yield hub
    hub.close()


def paired(store, kind="app", name="Sam's iPhone", platform="ios", machine=None):
    code = store.mint_code(kind, None, "agent").code
    result = store.pair(code, name, platform, machine, "1.0 (12)", "iPhone")
    assert result is not None
    return result


@pytest.mark.skipif(sys.platform == "win32", reason="POSIX modes")
def test_the_hub_folder_and_its_database_are_the_agent_users_only(tmp_path, clock):
    folder = tmp_path / "hub"
    hub = HubStore(folder / "hub.sqlite", now=clock)
    try:
        paired(hub)
        assert stat.S_IMODE(folder.stat().st_mode) == 0o700
        files = [p for p in folder.iterdir() if p.name.startswith("hub.sqlite")]
        assert {p.name for p in files} >= {"hub.sqlite", "hub.sqlite-wal", "hub.sqlite-shm"}
        assert all(stat.S_IMODE(p.stat().st_mode) == 0o600 for p in files)
    finally:
        hub.close()


def test_a_code_is_ten_unambiguous_characters_valid_ten_minutes(store):
    minted = store.mint_code("app", None, "agent")
    assert len(minted.code) == CODE_LENGTH
    assert set(minted.code) <= set(CODE_ALPHABET)
    assert not set("01ILOUV") & set(CODE_ALPHABET)
    assert minted.expires_at == START + timedelta(minutes=10)


def test_pairing_spends_the_code_and_returns_the_token_once(store):
    device, token = paired(store)
    assert token.startswith("hub_") and len(token) == 47
    assert device.id.startswith("d_") and len(device.id) == 10
    assert (device.kind, device.name, device.platform) == ("app", "Sam's iPhone", "ios")
    assert device.app_version == "1.0 (12)"
    assert device.created_at == device.last_seen_at == START
    assert device.revoked_at is None and device.push_environment is None


def test_neither_the_token_nor_the_code_is_stored(tmp_path, store):
    minted = store.mint_code("app", None, "agent")
    _, token = store.pair(minted.code, "Mac", "macos", "mac", None, "Mac")
    db = sqlite3.connect(tmp_path / "hub" / "hub.sqlite")
    dump = "\n".join(db.iterdump())
    assert token not in dump and minted.code not in dump
    assert digest(token) in dump and digest(minted.code) in dump


def test_a_code_works_once(store):
    code = store.mint_code("app", None, "agent").code
    assert store.pair(code, "A", "ios", None, None, "iPhone") is not None
    assert store.pair(code, "B", "ios", None, None, "iPhone") is None


def test_a_code_expires_after_ten_minutes(store, clock):
    code = store.mint_code("app", None, "agent").code
    clock.advance(minutes=10)
    assert store.pair(code, "A", "ios", None, None, "iPhone") is None


def test_a_wrong_code_pairs_nothing(store):
    store.mint_code("app", None, "agent")
    assert store.pair("ABCDEFGHJK", "A", "ios", None, None, "iPhone") is None
    assert store.devices() == []


def test_a_code_still_pairs_after_fewer_failures_than_its_lock(store, monkeypatch):
    monkeypatch.setattr(hub_store, "CODE_FAILED_ATTEMPTS", 3)
    code = store.mint_code("app", None, "agent").code
    for _ in range(2):
        assert store.pair("ABCDEFGHJK", "A", "ios", None, None, "iPhone") is None
    assert store.pair(code, "A", "ios", None, None, "iPhone") is not None


def test_every_live_code_is_locked_after_too_many_failures(store, monkeypatch):
    monkeypatch.setattr(hub_store, "CODE_FAILED_ATTEMPTS", 3)
    first = store.mint_code("app", None, "agent").code
    second = store.mint_code("uploader", None, "agent").code
    for _ in range(3):
        assert store.pair("ABCDEFGHJK", "A", "ios", None, None, "iPhone") is None
    assert store.pair(first, "A", "ios", None, None, "iPhone") is None
    assert store.pair(second, "A", "ios", None, None, "iPhone") is None
    fresh = store.mint_code("app", None, "agent").code
    assert store.pair(fresh, "A", "ios", None, None, "iPhone") is not None


def test_a_failure_counts_only_against_codes_still_live(store, monkeypatch):
    monkeypatch.setattr(hub_store, "CODE_FAILED_ATTEMPTS", 1)
    used = store.mint_code("app", None, "agent").code
    assert store.pair(used, "A", "ios", None, None, "iPhone") is not None
    assert store.pair(used, "A", "ios", None, None, "iPhone") is None
    counted = store._db.execute("SELECT failed_attempts FROM pairing_codes").fetchall()
    assert counted == [(0,)]


def test_a_code_may_be_typed_in_lower_case_with_dashes(store):
    code = store.mint_code("app", None, "agent").code
    typed = f"{code[:5].lower()}-{code[5:]} "
    assert normalized_code(typed) == code
    assert store.pair(typed, "A", "ios", None, None, "iPhone") is not None


def test_the_device_gets_the_codes_kind_and_name_when_it_gives_none(store):
    code = store.mint_code("uploader", "mac", "agent").code
    device, _ = store.pair(code, None, "macos", "mac", None, "Mac")
    assert (device.kind, device.name, device.machine) == ("uploader", "mac", "mac")
    code = store.mint_code("app", None, "agent").code
    device, _ = store.pair(code, None, "ios", None, None, "iPhone")
    assert device.name == "iPhone"


def test_authenticate_finds_the_live_device_by_its_token(store):
    device, token = paired(store)
    assert store.authenticate(token).id == device.id
    assert store.authenticate("hub_" + "x" * 43) is None


def test_a_revoked_token_stops_working_at_once(store):
    device, token = paired(store)
    assert store.revoke(device.id)
    assert store.authenticate(token) is None


def test_revoking_a_device_cancels_the_codes_it_minted(tmp_path, store):
    device, _ = paired(store)
    pending = store.mint_code("app", None, device.id).code
    spent = store.mint_code("uploader", None, device.id).code
    assert store.pair(spent, None, "macos", "mac", None, "Mac") is not None
    by_agent = store.mint_code("app", None, "agent").code
    store.revoke(device.id)
    assert store.pair(pending, "Thief", "ios", None, None, "iPhone") is None
    db = sqlite3.connect(tmp_path / "hub" / "hub.sqlite")
    left = {row[0] for row in db.execute("SELECT code_hash FROM pairing_codes")}
    assert digest(pending) not in left
    assert {digest(spent), digest(by_agent)} <= left
    assert store.pair(by_agent, "B", "ios", None, None, "iPhone") is not None


def test_a_device_keeps_who_paired_it_after_its_code_is_purged(tmp_path, store, clock):
    phone, _ = paired(store)
    code = store.mint_code("app", None, phone.id).code
    child, _ = store.pair(code, "iPad", "ios", None, None, "iPhone")
    clock.advance(minutes=11)
    store.mint_code("app", None, "agent")
    db = sqlite3.connect(tmp_path / "hub" / "hub.sqlite")
    spent = db.execute("SELECT 1 FROM pairing_codes WHERE used_at IS NOT NULL").fetchall()
    assert spent == []
    paired_by = dict(db.execute("SELECT id, paired_by FROM devices"))
    db.close()
    assert paired_by == {phone.id: "agent", child.id: phone.id}


def test_revoking_with_cascade_takes_the_devices_it_paired_down_the_line(store):
    phone, _ = paired(store)
    child, child_token = store.pair(
        store.mint_code("app", None, phone.id).code, "iPad", "ios", None, None, "iPad"
    )
    grandchild, grandchild_token = store.pair(
        store.mint_code("app", None, child.id).code, "Mac", "macos", "mac", None, "Mac"
    )
    other, other_token = paired(store, name="Mac")
    assert store.device(child.id).as_json()["paired_by"] == phone.id
    assert store.revoke(phone.id)
    assert store.authenticate(child_token) is not None
    assert store.revoke(phone.id, cascade=True)
    assert store.authenticate(child_token) is None and store.authenticate(grandchild_token) is None
    assert store.authenticate(other_token) is not None
    assert store.device(other.id).paired_by == "agent"


def test_a_code_minted_by_a_revoked_device_never_pairs(tmp_path, store):
    device, _ = paired(store)
    code = store.mint_code("app", None, device.id).code
    db = sqlite3.connect(tmp_path / "hub" / "hub.sqlite")
    with db:
        db.execute("UPDATE devices SET revoked_at = ? WHERE id = ?", (iso(START), device.id))
    assert store.pair(code, "Thief", "ios", None, None, "iPhone") is None


def test_last_seen_moves_at_most_once_a_minute(store, clock):
    device, token = paired(store)
    clock.advance(seconds=59)
    assert store.authenticate(token).last_seen_at == START
    assert store.device(device.id).last_seen_at == START
    clock.advance(seconds=1)
    assert store.authenticate(token).last_seen_at == START + timedelta(minutes=1)
    assert store.device(device.id).last_seen_at == START + timedelta(minutes=1)


def test_devices_lists_the_live_ones_last_seen_first_then_the_unpaired(store, clock):
    phone, phone_token = paired(store, name="iPhone")
    mac, _ = paired(store, name="Mac", platform="macos")
    old, _ = paired(store, name="Ancien iPad")
    clock.advance(minutes=5)
    store.authenticate(phone_token)
    store.revoke(old.id)
    assert [d.name for d in store.devices()] == ["iPhone", "Mac", "Ancien iPad"]
    assert store.devices()[-1].revoked_at == START + timedelta(minutes=5)


def test_an_unpaired_device_leaves_the_list_after_thirty_days(store, clock):
    device, _ = paired(store)
    store.revoke(device.id)
    clock.advance(days=30, seconds=1)
    assert store.devices() == []


def test_revoking_twice_keeps_the_first_date_and_unknown_ids_are_false(store, clock):
    device, _ = paired(store)
    store.revoke(device.id)
    clock.advance(hours=1)
    assert store.revoke(device.id)
    assert store.device(device.id).revoked_at == START
    assert not store.revoke("d_00000000")


def test_update_changes_only_the_named_fields(store):
    device, _ = paired(store, machine="mac", platform="macos")
    updated = store.update(device.id, {"name": "MacBook", "machine": None})
    assert (updated.name, updated.machine, updated.app_version) == ("MacBook", None, "1.0 (12)")
    assert store.update(device.id, {}) == updated


def test_update_refuses_other_columns(store):
    device, _ = paired(store)
    with pytest.raises(ValueError, match="token_hash"):
        store.update(device.id, {"token_hash": "x"})


def test_a_push_registration_shows_on_the_device(tmp_path, store):
    device, _ = paired(store)
    db = sqlite3.connect(tmp_path / "hub" / "hub.sqlite")
    with db:
        db.execute(
            "UPDATE devices SET apns_token = 'ab', apns_environment = 'sandbox' WHERE id = ?",
            (device.id,),
        )
    assert store.device(device.id).as_json()["push"] == {
        "registered": True,
        "environment": "sandbox",
    }
    store.revoke(device.id)
    assert store.device(device.id).as_json()["push"]["registered"] is False


def test_device_json_matches_the_contract(store):
    device, _ = paired(store)
    assert device.as_json(me=device.id) == {
        "id": device.id,
        "name": "Sam's iPhone",
        "kind": "app",
        "platform": "ios",
        "machine": None,
        "app_version": "1.0 (12)",
        "created_at": "2026-11-26T09:00:00Z",
        "last_seen_at": "2026-11-26T09:00:00Z",
        "revoked_at": None,
        "paired_by": "agent",
        "push": {"registered": False, "environment": None},
        "client": "native",
        "trusted": True,
        "passkeys": 0,
        "is_me": True,
    }
    assert device.as_json(me="d_other")["is_me"] is False


def test_idempotency_keys_last_a_day_per_scope(store, clock):
    store.remember("d_1", "k", "POST", "/hub/v1/x", 201, {"a": 1}, "abc")
    hit = store.remembered("d_1", "k")
    assert (hit.method, hit.path, hit.status, hit.body) == ("POST", "/hub/v1/x", 201, {"a": 1})
    assert hit.request_hash == "abc"
    assert store.remembered("d_2", "k") is None
    clock.advance(hours=24, seconds=1)
    assert store.remembered("d_1", "k") is None


def test_old_idempotency_keys_are_purged(tmp_path, store, clock):
    store.remember("d_1", "old", "POST", "/x", 201, {})
    clock.advance(hours=25)
    store.remember("d_1", "new", "POST", "/x", 201, {})
    db = sqlite3.connect(tmp_path / "hub" / "hub.sqlite")
    assert [row[0] for row in db.execute("SELECT key FROM idempotency_keys")] == ["new"]


def test_the_database_survives_a_restart(tmp_path, clock):
    path = tmp_path / "hub.sqlite"
    first = HubStore(path, now=clock)
    device, token = paired(first)
    first.close()
    again = HubStore(path, now=clock)
    assert again.authenticate(token).id == device.id
    assert again._db.execute("PRAGMA user_version").fetchone()[0] == len(hub_store._SCHEMA)
    again.close()


def test_a_first_version_database_gains_the_push_tables_and_keeps_its_devices(
    tmp_path, monkeypatch, clock
):
    path = tmp_path / "hub.sqlite"
    monkeypatch.setattr(hub_store, "_SCHEMA", hub_store._SCHEMA[:1])
    first = HubStore(path, now=clock)
    token = "hub_paired_on_the_first_version"
    with first._db:
        first._db.execute(
            "INSERT INTO devices (id, token_hash, kind, name, platform, paired_by, created_at) "
            "VALUES ('d_00000001', ?, 'app', 'iPhone', 'ios', 'agent', ?)",
            (digest(token), iso(clock())),
        )
        # A code minted by the first version, with its columns only.
        code = "ABCDE23456"
        first._db.execute(
            "INSERT INTO pairing_codes (code_hash, kind, name, created_by, created_at, "
            "expires_at) VALUES (?, 'app', NULL, 'agent', ?, ?)",
            (digest(code), iso(clock()), iso(clock() + timedelta(minutes=10))),
        )
    first.close()
    monkeypatch.undo()
    again = HubStore(path, now=clock)
    assert again._db.execute("PRAGMA user_version").fetchone()[0] == len(hub_store._SCHEMA)
    assert again.authenticate(token).id == "d_00000001"
    assert again.set_push("d_00000001", "ab" * 32, "sandbox", {"badge": "pro"}) is not None
    assert again.add_notification("pr.ready", "x", "pro", "t", "s", "b").id.startswith("n_")
    assert again.pair(code, None, "ios", None, None, "iPhone") is not None
    again.close()


def test_a_failed_migration_leaves_nothing_behind(tmp_path, monkeypatch):
    path = tmp_path / "hub.sqlite"
    broken = "CREATE TABLE first (x TEXT); CREATE TABLE first (x TEXT);"
    monkeypatch.setattr(hub_store, "_SCHEMA", (broken,))
    with pytest.raises(sqlite3.OperationalError, match="already exists"):
        HubStore(path)
    db = sqlite3.connect(path)
    assert db.execute("PRAGMA user_version").fetchone()[0] == 0
    assert db.execute("SELECT name FROM sqlite_master").fetchall() == []
    db.close()
    monkeypatch.undo()
    healed = HubStore(path)
    assert healed._db.execute("PRAGMA user_version").fetchone()[0] == len(hub_store._SCHEMA)
    healed.close()


# --- Push registration and notification texts ---------------------------------------------


def test_a_push_registration_shows_on_the_device_and_goes_with_it(store):
    device, _ = paired(store)
    assert device.as_json()["push"] == {"registered": False, "environment": None}
    registered = store.set_push(device.id, "ab" * 32, "production", {"badge": "all"})
    assert registered.as_json()["push"] == {"registered": True, "environment": "production"}
    [target] = store.push_targets()
    assert (target.device_id, target.token, target.environment) == (
        device.id,
        "ab" * 32,
        "production",
    )
    assert target.prefs == {"badge": "all"}
    store.clear_push(device.id)
    assert store.push_targets() == []
    assert store.device(device.id).as_json()["push"]["registered"] is False


def test_a_token_moves_to_the_device_that_registers_it_last(store):
    first, _ = paired(store)
    second, _ = paired(store)
    store.set_push(first.id, "cd" * 32, "sandbox", {})
    store.set_push(second.id, "cd" * 32, "sandbox", {})
    assert [t.device_id for t in store.push_targets()] == [second.id]


def test_uploaders_and_revoked_devices_get_no_push(store):
    app, _ = paired(store)
    uploader, _ = paired(store, kind="uploader")
    store.set_push(app.id, "01" * 32, "sandbox", {})
    store.set_push(uploader.id, "02" * 32, "sandbox", {})
    assert [t.device_id for t in store.push_targets()] == [app.id]
    store.revoke(app.id)
    assert store.push_targets() == []
    assert store.set_push(app.id, "01" * 32, "sandbox", {}).push_environment is None


def test_a_dead_token_is_forgotten(store):
    device, _ = paired(store)
    store.set_push(device.id, "ef" * 32, "production", {})
    assert store.forget_apns_token("ef" * 32) == 1
    assert store.push_targets() == []
    assert store.forget_apns_token("ef" * 32) == 0


def test_unreadable_push_preferences_read_as_none(store):
    device, _ = paired(store)
    store.set_push(device.id, "ab" * 32, "sandbox", {})
    store._db.execute("UPDATE devices SET push_prefs = '[1'")
    assert store.push_targets()[0].prefs == {}


def test_notification_texts_are_kept_seven_days(store, clock):
    kept = store.add_notification("pr.attention", "w-1", "pro", "w #1", "Fix", "CI à réparer")
    found = store.notification(kept.id)
    assert (found.kind, found.item_id, found.title, found.subtitle, found.body) == (
        "pr.attention",
        "w-1",
        "w #1",
        "Fix",
        "CI à réparer",
    )
    clock.advance(days=7, seconds=1)
    assert store.notification(kept.id) is None
    store.add_notification("pr.ready", "w-2", "pro", "t", "", "b")
    count = store._db.execute("SELECT COUNT(*) FROM notifications").fetchone()[0]
    assert count == 1


def test_clearing_answers_each_notification_once(store, clock):
    one = store.add_notification("pr.attention", "w-1", "pro", "t", "", "b")
    two = store.add_notification("pr.comment", "w-1", "pro", "t", "", "b")
    other = store.add_notification("run.failed", "w-1", "pro", "t", "", "b")
    cleared = store.clear_notifications([("pr", "w-1")])
    assert sorted(cleared) == sorted([one.id, two.id])
    assert store.clear_notifications([("pr", "w-1")]) == []
    assert store.clear_notifications([("run", "w-1"), ("issue", "nope")]) == [other.id]


def test_a_notification_sent_is_known_by_kind_item_and_occurrence_for_seven_days(store, clock):
    store.add_notification("run.failed", "b_1", "pro", "t", "", "b", "2026-11-26T13:58Z")
    store.add_notification("pr.final", "w-1", "pro", "t", "", "b")
    assert store.notified("run.failed", "b_1", "2026-11-26T13:58Z")
    assert not store.notified("run.failed", "b_1", "2026-11-26T14:30Z")
    assert not store.notified("run.failed", "b_2", "2026-11-26T13:58Z")
    assert store.notified("pr.final", "w-1") and not store.notified("pr.ready", "w-1")
    clock.advance(days=7, seconds=1)
    assert not store.notified("pr.final", "w-1")


def test_the_server_state_is_kept_across_restarts(tmp_path, clock):
    path = tmp_path / "hub.sqlite"
    first = HubStore(path, now=clock)
    assert first.state("push.reminders_checked") is None
    first.set_state("push.reminders_checked", "2026-11-26T14:00:00+00:00")
    first.set_state("push.reminders_checked", "2026-11-26T14:01:00+00:00")
    first.close()
    again = HubStore(path, now=clock)
    assert again.state("push.reminders_checked") == "2026-11-26T14:01:00+00:00"
    again.close()


def test_iso_is_utc_with_a_z():
    assert iso(datetime(2026, 11, 26, 15, 32, 5, 123, tzinfo=UTC)) == "2026-11-26T15:32:05Z"
