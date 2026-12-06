"""Pushes through the published app's relay (hub_relay.py, docs/hub-api.md §11.4): one
registration kept for the owner only, the push handed over with the hub's secret, and
nothing of the item's text in what the relay gets."""

import json
import stat
import sys

import httpx
import pytest

from intelligent_home_agent.hub_apns import Push
from intelligent_home_agent.hub_push import Event, Prefs, alert_payload
from intelligent_home_agent.hub_relay import REGISTRATION_FILE, RelayClient, build_relay
from intelligent_home_agent.i18n import strings

RELAY = "https://relay.example.com"
TOKEN = "ab" * 32


class FakeRelay:
    def __init__(self) -> None:
        self.registrations = 0
        self.pushes: list[httpx.Request] = []
        self.secrets = {"s_1"}
        self.answers: list[httpx.Response] = []
        self.down = False

    def handle(self, request: httpx.Request) -> httpx.Response:
        if self.down:
            raise httpx.ConnectError("down")
        if request.url.path == "/relay/v1/hubs":
            self.registrations += 1
            secret = f"s_{self.registrations}"
            self.secrets.add(secret)
            return httpx.Response(201, json={"hub_id": f"h_{self.registrations}", "secret": secret})
        assert request.url.path == "/relay/v1/push"
        self.pushes.append(request)
        if request.headers["authorization"].removeprefix("Bearer ") not in self.secrets:
            return httpx.Response(401, json={"reason": "UnknownHub"})
        if self.answers:
            return self.answers.pop(0)
        return httpx.Response(200, headers={"apns-id": "id-1"})


def client_for(relay: FakeRelay, tmp_path, **kwargs) -> RelayClient:
    http = httpx.AsyncClient(transport=httpx.MockTransport(relay.handle))
    return RelayClient(RELAY, tmp_path, http, retry_delay=0, **kwargs)


def push(payload=None) -> Push:
    return Push(TOKEN, "production", payload or {"aps": {"badge": 1}}, collapse_id="badge")


async def test_the_hub_registers_once_and_keeps_its_secret_for_its_owner(tmp_path):
    relay = FakeRelay()
    client = client_for(relay, tmp_path, bundle_id="com.example.lineup")
    assert (await client.send(push())).ok
    assert (await client.send(push())).ok
    assert relay.registrations == 1
    saved = json.loads((tmp_path / REGISTRATION_FILE).read_text())
    assert saved == {"url": RELAY, "hub_id": "h_1", "secret": "s_1"}
    if sys.platform != "win32":
        assert stat.S_IMODE((tmp_path / REGISTRATION_FILE).stat().st_mode) == 0o600
    # After a restart the kept secret is used, with no new registration.
    again = client_for(relay, tmp_path)
    assert (await again.send(push())).ok and relay.registrations == 1


async def test_a_push_carries_the_token_the_environment_and_the_payload_only(tmp_path):
    relay = FakeRelay()
    await client_for(relay, tmp_path).send(push())
    [sent] = relay.pushes
    assert sent.headers["authorization"] == "Bearer s_1" and sent.headers["x-hub-id"] == "h_1"
    assert json.loads(sent.content) == {
        "device_token": TOKEN,
        "environment": "production",
        "payload": {"aps": {"badge": 1}},
        "push_type": "alert",
        "priority": 10,
        "expiration": 0,
        "collapse_id": "badge",
    }


async def test_what_the_relay_gets_holds_no_text_of_the_item(tmp_path):
    relay = FakeRelay()
    event = Event("reminder.due", "call-jo", "perso", "Call Jo", body="About the lease")
    payload = alert_payload(event, "n_1", Prefs.of({}), 2, strings("en"), relayed=True)
    await client_for(relay, tmp_path).send(push(payload))
    sent = relay.pushes[0].content.decode()
    assert "Call Jo" not in sent and "lease" not in sent and "call-jo" not in sent
    assert '"n":"n_1"' in sent.replace(" ", "")


async def test_a_secret_the_relay_forgot_registers_again_once(tmp_path):
    relay = FakeRelay()
    client = client_for(relay, tmp_path)
    await client.send(push())
    relay.secrets.clear()
    assert (await client.send(push())).ok
    assert relay.registrations == 2


async def test_a_gone_token_and_a_transient_failure_answer_as_apple_would(tmp_path):
    relay = FakeRelay()
    client = client_for(relay, tmp_path)
    relay.answers = [httpx.Response(410, json={"reason": "Unregistered"})]
    assert (await client.send(push())).gone
    relay.answers = [httpx.Response(503), httpx.Response(200)]
    assert (await client.send(push())).ok and len(relay.pushes) == 3


async def test_a_relay_that_does_not_answer_is_a_result_never_an_exception(tmp_path):
    relay = FakeRelay()
    relay.down = True
    result = await client_for(relay, tmp_path).send(push())
    assert result.status == 0 and not (tmp_path / REGISTRATION_FILE).exists()


async def test_another_relays_secret_is_not_used(tmp_path):
    (tmp_path / REGISTRATION_FILE).write_text(
        json.dumps({"url": "https://other.example.com", "hub_id": "h_9", "secret": "s_9"})
    )
    relay = FakeRelay()
    await client_for(relay, tmp_path).send(push())
    assert relay.registrations == 1


@pytest.mark.parametrize("url", [None, "", "http://relay.example.com"])
def test_a_relay_without_an_https_address_is_off(tmp_path, url):
    assert build_relay(url, tmp_path, None, None) is None
