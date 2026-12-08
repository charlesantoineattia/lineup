"""The web app's passkeys (hub_passkeys.py, docs/hub-api.md §2.6): enrollment right after
pairing only, the check that gives a step-up token, and the position history it unlocks.

A software authenticator signs as a browser would: ES256, its client data with the page's
origin, the rpId's hash and the user-verified flag in its authenticator data.
"""

import base64
import hashlib
import json
import os
import sqlite3
from datetime import UTC, datetime, timedelta
from pathlib import Path

import cbor2
import pytest
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

from lineup_agent import hub_store
from lineup_agent.hub_passkeys import (
    CHALLENGE_LIFETIME,
    STEP_UP_HEADER,
    STEP_UP_LIFETIME,
    Ceremonies,
)
from lineup_agent.hub_store import HubStore, digest, iso
from tests.test_hub import AGENT_TOKEN, BASE, assert_error, bearer, env  # noqa: F401

HOST = "lineup.example.com"
ORIGIN = f"https://{HOST}"
WEB = {"Origin": ORIGIN, "Sec-Fetch-Mode": "cors", "Sec-Fetch-Site": "same-origin"}


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def unb64(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


class Authenticator:
    """A passkey as a platform authenticator holds it."""

    def __init__(self) -> None:
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.credential_id = os.urandom(16)
        self.count = 0

    def _cose(self) -> bytes:
        numbers = self.key.public_key().public_numbers()
        return cbor2.dumps(
            {
                1: 2,
                3: -7,
                -1: 1,
                -2: numbers.x.to_bytes(32, "big"),
                -3: numbers.y.to_bytes(32, "big"),
            }
        )

    def _auth_data(self, rp_id: str, uv: bool, attested: bool = False) -> bytes:
        flags = 0x01 | (0x04 if uv else 0) | (0x40 if attested else 0)
        data = hashlib.sha256(rp_id.encode()).digest() + bytes([flags])
        data += self.count.to_bytes(4, "big")
        if attested:
            data += bytes(16) + len(self.credential_id).to_bytes(2, "big") + self.credential_id
            data += self._cose()
        return data

    @staticmethod
    def _client_data(kind: str, challenge: str, origin: str) -> bytes:
        return json.dumps(
            {"type": kind, "challenge": challenge, "origin": origin, "crossOrigin": False}
        ).encode()

    def create(self, options: dict, origin: str = ORIGIN, rp_id: str | None = None, uv=True):
        client_data = self._client_data("webauthn.create", options["challenge"], origin)
        auth_data = self._auth_data(rp_id or options["rp"]["id"], uv, attested=True)
        attestation = cbor2.dumps({"fmt": "none", "attStmt": {}, "authData": auth_data})
        return {
            "id": b64(self.credential_id),
            "rawId": b64(self.credential_id),
            "type": "public-key",
            "response": {"clientDataJSON": b64(client_data), "attestationObject": b64(attestation)},
            "clientExtensionResults": {},
        }

    def get(self, options: dict, origin: str = ORIGIN, rp_id: str | None = None, uv=True, count=1):
        self.count += count
        client_data = self._client_data("webauthn.get", options["challenge"], origin)
        auth_data = self._auth_data(rp_id or options["rpId"], uv)
        signed = auth_data + hashlib.sha256(client_data).digest()
        signature = self.key.sign(signed, ec.ECDSA(hashes.SHA256()))
        return {
            "id": b64(self.credential_id),
            "rawId": b64(self.credential_id),
            "type": "public-key",
            "response": {
                "clientDataJSON": b64(client_data),
                "authenticatorData": b64(auth_data),
                "signature": b64(signature),
                "userHandle": None,
            },
            "clientExtensionResults": {},
        }


class Clock:
    def __init__(self) -> None:
        self.at = 1_800_000_000.0

    def __call__(self) -> float:
        return self.at


@pytest.fixture
def hub(env, monkeypatch):  # noqa: F811
    monkeypatch.setenv("LOCATION_ENABLED", "true")
    monkeypatch.setenv("HOME_LATITUDE", "0.2184")
    monkeypatch.setenv("HOME_LONGITUDE", "-0.0536")
    from lineup_agent import main
    from lineup_agent.config import get_settings

    get_settings.cache_clear()
    with TestClient(main.app, base_url=ORIGIN) as client:
        client.clock = Clock()
        client.app.state.hub_passkeys = Ceremonies(clock=client.clock)
        yield client
    get_settings.cache_clear()


def code(client, token=AGENT_TOKEN) -> dict:
    answer = client.post(f"{BASE}/pairing-codes", json={"kind": "app"}, headers=bearer(token))
    assert answer.status_code == 201, answer.text
    return answer.json()


def pair_web(client, minter=AGENT_TOKEN, name="Browser") -> tuple[dict, str]:
    answer = client.post(
        f"{BASE}/devices/pair",
        json={"code": code(client, minter)["code"], "name": name, "platform": "macos"},
        headers=WEB,
    )
    assert answer.status_code == 201, answer.text
    return answer.json()["device"], answer.json()["token"]


def pair_native(client, minter=AGENT_TOKEN) -> tuple[dict, str]:
    answer = client.post(
        f"{BASE}/devices/pair",
        json={"code": code(client, minter)["code"], "name": "Sam's iPhone", "platform": "ios"},
    )
    assert answer.status_code == 201, answer.text
    return answer.json()["device"], answer.json()["token"]


def web(token: str, **extra: str) -> dict[str, str]:
    return {**WEB, **bearer(token), **extra}


def enroll(client, token: str, key: Authenticator | None = None) -> Authenticator:
    key = key or Authenticator()
    options = client.post(f"{BASE}/passkeys/registration-options", headers=web(token))
    assert options.status_code == 200, options.text
    answer = client.post(
        f"{BASE}/passkeys",
        json={"credential": key.create(options.json()["options"])},
        headers=web(token),
    )
    assert answer.status_code == 201, answer.text
    return key


def assertion(client, token: str) -> dict:
    answer = client.post(f"{BASE}/passkeys/assertion-options", headers=web(token))
    assert answer.status_code == 200, answer.text
    return answer.json()["options"]


def step_up(client, token: str, key: Authenticator) -> str:
    answer = client.post(
        f"{BASE}/passkeys/step-up",
        json={"credential": key.get(assertion(client, token))},
        headers=web(token),
    )
    assert answer.status_code == 200, answer.text
    return answer.json()["step_up"]


def history(client, token: str, step: str | None = None, browser=True):
    headers = web(token) if browser else bearer(token)
    if step:
        headers[STEP_UP_HEADER] = step
    return client.get(f"{BASE}/location/history", headers=headers)


# --- Pairing tells a browser from a native app ---------------------------------------------


def test_a_browser_pairs_as_a_web_device_with_a_short_enrollment_window(hub):
    device, token = pair_web(hub)
    assert (device["client"], device["trusted"], device["passkeys"]) == ("web", True, 0)
    me = hub.get(f"{BASE}/passkeys/me", headers=web(token)).json()
    assert me["available"] and me["reason"] is None and me["rp_id"] == HOST
    assert me["enroll_until"] and me["passkeys"] == [] and me["step_up"] is False
    # The web app also says so in its body; a browser cannot pass for a native app.
    answer = hub.post(
        f"{BASE}/devices/pair",
        json={"code": code(hub)["code"], "platform": "linux", "client": "native"},
        headers={"Origin": ORIGIN},
    )
    assert answer.json()["device"]["client"] == "web"
    said = hub.post(
        f"{BASE}/devices/pair",
        json={"code": code(hub)["code"], "platform": "linux", "client": "web"},
    )
    assert said.json()["device"]["client"] == "web"
    assert_error(
        hub.post(f"{BASE}/devices/pair", json={"code": "x", "platform": "linux", "client": "tv"}),
        422,
        "invalid",
        "client",
    )
    native, native_token = pair_native(hub)
    assert native["client"] == "native"
    status = hub.get(f"{BASE}/passkeys/me", headers=bearer(native_token)).json()
    assert status["available"] is False and status["enroll_until"] is None


# --- Enrollment ---------------------------------------------------------------------------


def test_a_passkey_enrolled_right_after_pairing_unlocks_the_history(hub):
    _device, token = pair_web(hub)
    assert_error(history(hub, token), 403, "no_passkey")
    options = hub.post(f"{BASE}/passkeys/registration-options", headers=web(token)).json()
    assert options["options"]["rp"]["id"] == HOST
    assert options["options"]["authenticatorSelection"]["userVerification"] == "required"
    key = Authenticator()
    created = hub.post(
        f"{BASE}/passkeys", json={"credential": key.create(options["options"])}, headers=web(token)
    )
    assert created.status_code == 201
    passkey = created.json()["passkey"]
    assert passkey["rp_id"] == HOST and passkey["id"].startswith("pk_")
    # One passkey per pairing: the window closed.
    assert_error(
        hub.post(f"{BASE}/passkeys/registration-options", headers=web(token)),
        409,
        "enrollment_closed",
    )

    assert_error(history(hub, token), 403, "passkey_required")
    options = assertion(hub, token)
    assert options["userVerification"] == "required"
    assert options["allowCredentials"] == [{"id": b64(key.credential_id), "type": "public-key"}]
    checked = hub.post(
        f"{BASE}/passkeys/step-up", json={"credential": key.get(options)}, headers=web(token)
    )
    assert checked.status_code == 200
    step = checked.json()["step_up"]
    assert step.startswith("su_") and checked.json()["expires_at"]
    answer = history(hub, token, step)
    assert answer.status_code == 200 and answer.json()["stays"] == []
    me = hub.get(f"{BASE}/passkeys/me", headers=web(token, **{STEP_UP_HEADER: step})).json()
    assert me["step_up"] is True and me["passkeys"][0]["last_used_at"]


def test_enrollment_outside_the_window_is_refused(hub):
    _device, token = pair_web(hub)
    store = hub.app.state.hub
    later = datetime.now(UTC) + timedelta(minutes=11)
    store.now = lambda: later
    assert_error(
        hub.post(f"{BASE}/passkeys/registration-options", headers=web(token)),
        409,
        "enrollment_closed",
    )
    assert hub.get(f"{BASE}/passkeys/me", headers=web(token)).json()["enroll_until"] is None

    # Options asked inside the window, the answer sent after it.
    store.now = lambda: datetime.now(UTC)
    _device, token = pair_web(hub)
    options = hub.post(f"{BASE}/passkeys/registration-options", headers=web(token)).json()
    store.now = lambda: later
    assert_error(
        hub.post(
            f"{BASE}/passkeys",
            json={"credential": Authenticator().create(options["options"])},
            headers=web(token),
        ),
        409,
        "enrollment_closed",
    )


def test_skipping_the_passkey_closes_the_window_for_good(hub):
    _device, token = pair_web(hub)
    assert hub.delete(f"{BASE}/passkeys/enrollment", headers=web(token)).status_code == 204
    assert_error(
        hub.post(f"{BASE}/passkeys/registration-options", headers=web(token)),
        409,
        "enrollment_closed",
    )


def test_a_native_app_enrolls_no_passkey_and_keeps_its_history(hub):
    _device, token = pair_native(hub)
    assert history(hub, token, browser=False).status_code == 200
    for path in ("registration-options", "assertion-options", "step-up"):
        assert_error(
            hub.post(f"{BASE}/passkeys/{path}", json={}, headers=bearer(token)), 403, "forbidden"
        )


def test_a_registration_without_user_verification_is_refused(hub):
    _device, token = pair_web(hub)
    options = hub.post(f"{BASE}/passkeys/registration-options", headers=web(token)).json()
    refused = hub.post(
        f"{BASE}/passkeys",
        json={"credential": Authenticator().create(options["options"], uv=False)},
        headers=web(token),
    )
    assert_error(refused, 422, "invalid", "credential")
    # The challenge is spent: the window stays open for a new try.
    assert_error(
        hub.post(
            f"{BASE}/passkeys",
            json={"credential": Authenticator().create(options["options"])},
            headers=web(token),
        ),
        409,
        "challenge_expired",
    )
    enroll(hub, token)


@pytest.mark.parametrize(
    "tamper", [{"origin": "https://evil.example.net"}, {"rp_id": "evil.example.net"}]
)
def test_a_registration_for_another_origin_or_rp_id_is_refused(hub, tamper):
    _device, token = pair_web(hub)
    options = hub.post(f"{BASE}/passkeys/registration-options", headers=web(token)).json()
    refused = hub.post(
        f"{BASE}/passkeys",
        json={"credential": Authenticator().create(options["options"], **tamper)},
        headers=web(token),
    )
    assert_error(refused, 422, "invalid", "credential")


# --- The check and its step-up token -------------------------------------------------------


def test_an_assertion_replayed_is_refused(hub):
    _device, token = pair_web(hub)
    key = enroll(hub, token)
    answer = key.get(assertion(hub, token))
    first = hub.post(f"{BASE}/passkeys/step-up", json={"credential": answer}, headers=web(token))
    assert first.status_code == 200
    again = hub.post(f"{BASE}/passkeys/step-up", json={"credential": answer}, headers=web(token))
    assert_error(again, 409, "challenge_expired")
    # Against a new challenge, the old signed answer does not match it.
    assertion(hub, token)
    replayed = hub.post(f"{BASE}/passkeys/step-up", json={"credential": answer}, headers=web(token))
    assert_error(replayed, 422, "invalid", "credential")


def test_a_signature_counter_that_went_back_is_refused(hub):
    _device, token = pair_web(hub)
    key = enroll(hub, token)
    step_up(hub, token, key)
    key.count = 0  # a cloned authenticator starts again from where the copy was made
    cloned = key.get(assertion(hub, token), count=0)
    answer = hub.post(f"{BASE}/passkeys/step-up", json={"credential": cloned}, headers=web(token))
    assert_error(answer, 422, "invalid", "credential")


@pytest.mark.parametrize(
    "tamper",
    [{"origin": "https://evil.example.net"}, {"rp_id": "evil.example.net"}, {"uv": False}],
)
def test_an_assertion_for_another_origin_rp_id_or_unverified_is_refused(hub, tamper):
    _device, token = pair_web(hub)
    key = enroll(hub, token)
    answer = key.get(assertion(hub, token), **tamper)
    refused = hub.post(f"{BASE}/passkeys/step-up", json={"credential": answer}, headers=web(token))
    assert_error(refused, 422, "invalid", "credential")
    assert_error(history(hub, token), 403, "passkey_required")


def test_a_ceremony_from_another_address_is_refused(hub):
    _device, token = pair_web(hub)
    enroll(hub, token)
    other = web(token, Origin="https://evil.example.net")
    assert_error(hub.post(f"{BASE}/passkeys/assertion-options", headers=other), 403, "forbidden")
    # PUBLIC_URL's address is the hub's too.
    public = web(token, Origin=hub.app.state.settings.public_url)
    assert_error(hub.post(f"{BASE}/passkeys/assertion-options", headers=public), 409, "no_passkey")
    no_origin = bearer(token)
    assert_error(
        hub.post(f"{BASE}/passkeys/assertion-options", headers=no_origin), 400, "bad_request"
    )


def test_an_expired_challenge_is_refused(hub):
    _device, token = pair_web(hub)
    key = enroll(hub, token)
    options = assertion(hub, token)
    hub.clock.at += CHALLENGE_LIFETIME + 1
    answer = hub.post(
        f"{BASE}/passkeys/step-up", json={"credential": key.get(options)}, headers=web(token)
    )
    assert_error(answer, 409, "challenge_expired")


def test_the_step_up_token_expires(hub):
    _device, token = pair_web(hub)
    key = enroll(hub, token)
    step = step_up(hub, token, key)
    hub.clock.at += STEP_UP_LIFETIME - 1
    assert history(hub, token, step).status_code == 200
    hub.clock.at += 2
    assert_error(history(hub, token, step), 403, "passkey_required")
    assert_error(history(hub, token, "su_made-up"), 403, "passkey_required")


def test_another_devices_token_or_passkey_is_refused(hub):
    _first, first_token = pair_web(hub, name="Laptop")
    first_key = enroll(hub, first_token)
    _second, second_token = pair_web(hub, name="Desktop")
    second_key = enroll(hub, second_token)
    first_step = step_up(hub, first_token, first_key)
    assert_error(history(hub, second_token, first_step), 403, "passkey_required")
    # The first device's passkey answering the second's challenge.
    options = assertion(hub, second_token)
    options["allowCredentials"] = []
    stolen = first_key.get(options)
    answer = hub.post(
        f"{BASE}/passkeys/step-up", json={"credential": stolen}, headers=web(second_token)
    )
    assert_error(answer, 422, "invalid", "credential")
    assert history(hub, second_token, step_up(hub, second_token, second_key)).status_code == 200


def test_checks_are_rate_limited_per_device(hub):
    _device, token = pair_web(hub)
    enroll(hub, token)
    for _ in range(10):
        hub.post(f"{BASE}/passkeys/step-up", json={"credential": {"id": "x"}}, headers=web(token))
    limited = hub.post(
        f"{BASE}/passkeys/step-up", json={"credential": {"id": "x"}}, headers=web(token)
    )
    assert_error(limited, 429, "rate_limited")
    assert limited.headers["Retry-After"]


# --- Codes a browser mints are untrusted --------------------------------------------------


def test_a_browser_code_never_pairs_a_device_that_reads_the_history(hub):
    _browser, browser_token = pair_web(hub)
    minted = code(hub, browser_token)
    assert minted["trusted"] is False
    # A stolen web session pairing a native app with curl: no history.
    native, native_token = pair_native(hub, minter=browser_token)
    assert native["trusted"] is False
    assert_error(history(hub, native_token, browser=False), 403, "untrusted_pairing")
    # Nor through the codes that device mints in turn, nor through a new browser's passkey.
    assert code(hub, native_token)["trusted"] is False
    _web, web_token = pair_web(hub, minter=native_token)
    assert_error(
        hub.post(f"{BASE}/passkeys/registration-options", headers=web(web_token)),
        409,
        "enrollment_closed",
    )
    _phone, phone_token = pair_native(hub)
    assert code(hub, phone_token)["trusted"] is True


def test_a_report_from_a_device_without_the_right_only_reads_back_what_it_sent(hub):
    _phone, phone_token = pair_native(hub)
    now = datetime.now(UTC)
    kept = {"latitude": 0.5, "longitude": 0.5, "recorded_at": iso(now)}
    hub.put(f"{BASE}/location", json=kept, headers=bearer(phone_token))
    _browser, token = pair_web(hub)
    old = {"latitude": 0.1, "longitude": 0.1, "recorded_at": iso(now - timedelta(hours=3))}
    answer = hub.put(f"{BASE}/location", json=old, headers=web(token)).json()["location"]
    assert answer["last"]["latitude"] == 0.1 and answer["transitions"] == []
    moved = hub.post(
        f"{BASE}/location/transitions",
        json={"zone": "home", "kind": "exit", "position": old},
        headers=web(token),
    ).json()
    assert moved["location"]["last"]["latitude"] == 0.1
    assert [t["zone"] for t in moved["location"]["transitions"]] == ["home"]
    full = hub.put(f"{BASE}/location", json=old, headers=bearer(phone_token)).json()["location"]
    assert full["last"]["latitude"] == 0.5


# --- Revocation and the list ---------------------------------------------------------------


def test_the_list_shows_each_devices_passkeys_and_unpairing_removes_them(hub):
    browser, token = pair_web(hub, name="Laptop")
    enroll(hub, token)
    _phone, phone_token = pair_native(hub)
    listed = hub.get(f"{BASE}/passkeys", headers=bearer(phone_token)).json()["passkeys"]
    assert [(p["device"], p["device_name"]) for p in listed] == [(browser["id"], "Laptop")]
    devices = hub.get(f"{BASE}/devices", headers=bearer(phone_token)).json()["devices"]
    assert {d["id"]: d["passkeys"] for d in devices}[browser["id"]] == 1

    assert (
        hub.delete(f"{BASE}/devices/{browser['id']}", headers=bearer(phone_token)).status_code
        == 204
    )
    assert hub.get(f"{BASE}/passkeys", headers=bearer(phone_token)).json()["passkeys"] == []
    with sqlite3.connect(hub_db(hub)) as db:
        assert db.execute("SELECT COUNT(*) FROM passkeys").fetchone() == (0,)


def test_a_passkey_deleted_locks_the_history_again(hub):
    _device, token = pair_web(hub)
    key = enroll(hub, token)
    step = step_up(hub, token, key)
    passkey = hub.get(f"{BASE}/passkeys/me", headers=web(token)).json()["passkeys"][0]
    _phone, phone_token = pair_native(hub)
    assert (
        hub.delete(f"{BASE}/passkeys/{passkey['id']}", headers=bearer(phone_token)).status_code
        == 204
    )
    assert_error(history(hub, token, step), 403, "no_passkey")
    assert_error(
        hub.delete(f"{BASE}/passkeys/{passkey['id']}", headers=bearer(phone_token)),
        404,
        "not_found",
    )


def test_a_hub_reached_by_ip_keeps_the_history_locked(env, monkeypatch):  # noqa: F811
    monkeypatch.setenv("LOCATION_ENABLED", "true")
    from lineup_agent import main
    from lineup_agent.config import get_settings

    get_settings.cache_clear()
    with TestClient(main.app, base_url="https://192.0.2.10") as client:
        _device, token = pair_web(client)
        headers = {**bearer(token), "Origin": "https://192.0.2.10"}
        me = client.get(f"{BASE}/passkeys/me", headers=headers).json()
        assert me["available"] is False and me["reason"] == "needs_domain"
        assert_error(
            client.post(f"{BASE}/passkeys/registration-options", headers=headers),
            409,
            "needs_domain",
        )
    get_settings.cache_clear()


def token_of(device_id: str) -> str:
    """A device token in the hub's format, the same for a device each time."""
    return "hub_" + b64(hashlib.sha256(device_id.encode()).digest())


def test_devices_paired_before_passkeys_keep_their_rights(env, monkeypatch):  # noqa: F811
    """An upgraded hub: every device paired before keeps what it could do, whoever minted
    its code; a browser gets the history's new lock only."""
    monkeypatch.setenv("LOCATION_ENABLED", "true")
    from lineup_agent import main
    from lineup_agent.config import get_settings

    get_settings.cache_clear()
    path = Path(get_settings().hub_dir) / "hub.sqlite"
    path.parent.mkdir(parents=True, exist_ok=True)
    # The hub's database as it was before passkeys: the first four steps only.
    schema = hub_store._SCHEMA
    hub_store._SCHEMA = schema[:4]
    try:
        before = HubStore(path)
    finally:
        hub_store._SCHEMA = schema
    now = datetime.now(UTC)
    devices = (
        ("d_00000001", "ios", "1.4 (40)", "agent"),
        # Paired with a code from the iPhone.
        ("d_00000002", "macos", "1.4 (40)", "d_00000001"),
        ("d_00000003", "macos", "web 0.3.0", "agent"),
        # Paired with a code the browser made: no trust was recorded then.
        ("d_00000004", "ios", "1.4 (40)", "d_00000003"),
    )
    with before._db:
        for device_id, platform, version, paired_by in devices:
            before._db.execute(
                "INSERT INTO devices (id, token_hash, kind, name, platform, app_version, "
                "paired_by, created_at) VALUES (?, ?, 'app', 'x', ?, ?, ?, ?)",
                (device_id, digest(token_of(device_id)), platform, version, paired_by, iso(now)),
            )
        # A code the browser made just before the upgrade, not spent yet.
        before._db.execute(
            "INSERT INTO pairing_codes (code_hash, kind, name, created_by, created_at, "
            "expires_at) VALUES (?, 'app', NULL, 'd_00000003', ?, ?)",
            (digest("ABCDE23456"), iso(now), iso(now + timedelta(minutes=10))),
        )
    before.close()

    with TestClient(main.app, base_url=ORIGIN) as client:
        for device_id in ("d_00000001", "d_00000002", "d_00000004"):
            token = token_of(device_id)
            answer = client.get(f"{BASE}/devices/me", headers=bearer(token))
            assert answer.status_code == 200, (device_id, answer.text)
            me = answer.json()["device"]
            assert (me["client"], me["trusted"]) == ("native", True), device_id
            assert history(client, token, browser=False).status_code == 200, device_id

        browser = token_of("d_00000003")
        assert client.get(f"{BASE}/location/zones", headers=web(browser)).status_code == 200
        assert_error(history(client, browser), 403, "no_passkey")
        me = client.get(f"{BASE}/passkeys/me", headers=web(browser)).json()
        assert me["client"] == "web" and me["trusted"] and me["enroll_until"] is None

        paired = client.post(
            f"{BASE}/devices/pair",
            json={"code": "ABCDE23456", "name": "iPad", "platform": "ios"},
        )
        assert paired.status_code == 201, paired.text
        assert paired.json()["device"]["trusted"] is True
        assert history(client, paired.json()["token"], browser=False).status_code == 200
    get_settings.cache_clear()


# --- The store ----------------------------------------------------------------------------


def test_a_device_paired_from_the_web_before_passkeys_is_a_web_device(tmp_path, monkeypatch):
    path = tmp_path / "hub.sqlite"
    monkeypatch.setattr(hub_store, "_SCHEMA", hub_store._SCHEMA[:4])
    first = HubStore(path)
    now = iso(datetime.now(UTC))
    with first._db:
        for device_id, version in (("d_00000001", "web 0.1.0"), ("d_00000002", "1.0 (12)")):
            first._db.execute(
                "INSERT INTO devices (id, token_hash, kind, name, platform, app_version, "
                "paired_by, created_at) VALUES (?, ?, 'app', 'x', 'macos', ?, 'agent', ?)",
                (device_id, digest(device_id), version, now),
            )
    first.close()
    monkeypatch.undo()
    again = HubStore(path)
    assert again.device("d_00000001").client == "web"
    assert again.device("d_00000002").client == "native"
    assert again.device("d_00000001").trusted and again.device("d_00000001").passkey_until is None
    again.close()


def test_passkeys_are_kept_with_the_agent_users_rights_only(hub):
    _device, token = pair_web(hub)
    enroll(hub, token)
    db = hub_db(hub)
    assert db.stat().st_mode & 0o777 == 0o600
    with sqlite3.connect(db) as connection:
        rows = connection.execute("SELECT public_key, credential_id FROM passkeys").fetchall()
    assert len(rows) == 1 and unb64(rows[0][1])


def hub_db(client) -> Path:
    """The hub's database file, as the store opened it."""
    return Path(client.app.state.hub._db.execute("PRAGMA database_list").fetchone()[2])
