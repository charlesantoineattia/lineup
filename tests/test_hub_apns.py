import base64
import json
import logging

import httpx
import pytest
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature

from intelligent_home_agent.hub_apns import (
    ApnsClient,
    ApnsConfig,
    ApnsKeyError,
    ApnsResult,
    Push,
    build_apns,
    load_key,
    provider_token,
)

TOKEN = "ab" * 32


def pem(key) -> str:
    return key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()


@pytest.fixture
def key():
    return ec.generate_private_key(ec.SECP256R1())


def unb64(part: str) -> bytes:
    return base64.urlsafe_b64decode(part + "=" * (-len(part) % 4))


class Clock:
    def __init__(self) -> None:
        self.now = 1_800_000_000.0

    def __call__(self) -> float:
        return self.now


class Apple:
    """Apple's gateway: answers in order, records every request."""

    def __init__(self, *answers: httpx.Response) -> None:
        self.answers = list(answers)
        self.requests: list[httpx.Request] = []

    def handle(self, request: httpx.Request) -> httpx.Response:
        self.requests.append(request)
        return self.answers.pop(0) if self.answers else httpx.Response(200)


def client(key, apple: Apple, clock=None) -> ApnsClient:
    http = httpx.AsyncClient(transport=httpx.MockTransport(apple.handle))
    config = ApnsConfig(key, "KEY1234567", "TEAM123456", "com.example.lineup")
    return ApnsClient(config, http, clock or Clock(), retry_delay=0)


def test_the_key_loads_from_base64_or_pem(key):
    text = pem(key)
    for value in (base64.b64encode(text.encode()).decode(), text, f"  {text}\n"):
        loaded = load_key(value)
        assert loaded.private_numbers() == key.private_numbers()


@pytest.mark.parametrize("value", ["not base64 !", base64.b64encode(b"garbage").decode(), ""])
def test_an_unreadable_key_is_refused(value):
    with pytest.raises(ApnsKeyError):
        load_key(value)


def test_a_key_of_an_unsupported_kind_is_refused_not_raised(monkeypatch):
    from cryptography.exceptions import UnsupportedAlgorithm
    from cryptography.hazmat.primitives import serialization

    def unsupported(*args, **kwargs):
        raise UnsupportedAlgorithm("no")

    monkeypatch.setattr(serialization, "load_pem_private_key", unsupported)
    with pytest.raises(ApnsKeyError):
        load_key("-----BEGIN PRIVATE KEY-----\nAA==\n-----END PRIVATE KEY-----\n")


def test_a_key_that_is_not_p256_is_refused():
    other = ec.generate_private_key(ec.SECP384R1())
    with pytest.raises(ApnsKeyError, match="P-256"):
        load_key(pem(other))
    rsa_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    with pytest.raises(ApnsKeyError, match="P-256"):
        load_key(pem(rsa_key))


def test_the_provider_token_is_an_es256_jwt_apple_can_verify(key):
    token = provider_token(key, "KEY1234567", "TEAM123456", 1_800_000_000)
    header, claims, signature = token.split(".")
    assert json.loads(unb64(header)) == {"alg": "ES256", "kid": "KEY1234567"}
    assert json.loads(unb64(claims)) == {"iss": "TEAM123456", "iat": 1_800_000_000}
    raw = unb64(signature)
    assert len(raw) == 64
    der = encode_dss_signature(int.from_bytes(raw[:32], "big"), int.from_bytes(raw[32:], "big"))
    key.public_key().verify(der, f"{header}.{claims}".encode(), ec.ECDSA(hashes.SHA256()))


async def test_a_push_goes_to_the_device_with_apples_headers(key):
    apple = Apple(httpx.Response(200, headers={"apns-id": "id-1"}))
    apns = client(key, apple)
    push = Push(TOKEN, "production", {"aps": {"alert": {"title": "é"}}}, "alert", 10, "pr:x", 99)
    result = await apns.send(push)
    assert result == ApnsResult(200, None, "id-1") and result.ok and not result.gone
    [request] = apple.requests
    assert str(request.url) == f"https://api.push.apple.com/3/device/{TOKEN}"
    assert request.headers["apns-topic"] == "com.example.lineup"
    assert request.headers["apns-push-type"] == "alert"
    assert request.headers["apns-priority"] == "10"
    assert request.headers["apns-collapse-id"] == "pr:x"
    assert request.headers["apns-expiration"] == "99"
    assert request.headers["authorization"].startswith("bearer ey")
    assert json.loads(request.content) == {"aps": {"alert": {"title": "é"}}}
    await apns.aclose()


async def test_a_sandbox_device_goes_to_the_sandbox_and_a_silent_one_has_no_collapse_id(key):
    apple = Apple()
    apns = client(key, apple)
    await apns.send(Push(TOKEN, "sandbox", {"aps": {"content-available": 1}}, "background", 5))
    [request] = apple.requests
    assert request.url.host == "api.sandbox.push.apple.com"
    assert "apns-collapse-id" not in request.headers
    assert request.headers["apns-priority"] == "5"


async def test_an_unknown_environment_is_not_sent(key):
    apple = Apple()
    result = await client(key, apple).send(Push(TOKEN, "staging", {}))
    assert result.status == 0 and apple.requests == []


async def test_the_provider_token_is_reused_for_50_minutes_then_signed_again(key):
    apple, clock = Apple(), Clock()
    apns = client(key, apple, clock)
    push = Push(TOKEN, "production", {})
    await apns.send(push)
    clock.now += 49 * 60
    await apns.send(push)
    clock.now += 2 * 60
    await apns.send(push)
    first, second, third = (r.headers["authorization"] for r in apple.requests)
    assert first == second != third


async def test_an_expired_provider_token_is_signed_again_and_the_push_sent_once_more(key):
    expired = httpx.Response(403, json={"reason": "ExpiredProviderToken"})
    apple, clock = Apple(expired, httpx.Response(200)), Clock()
    apns = client(key, apple, clock)
    apns._bearer()
    clock.now += 60
    assert (await apns.send(Push(TOKEN, "production", {}))).ok
    assert len(apple.requests) == 2
    first, second = (r.headers["authorization"] for r in apple.requests)
    assert first != second


async def test_an_invalid_provider_token_is_not_signed_again(key):
    invalid = httpx.Response(403, json={"reason": "InvalidProviderToken"})
    apple = Apple(invalid)
    result = await client(key, apple).send(Push(TOKEN, "production", {}))
    assert (result.status, result.reason) == (403, "InvalidProviderToken")
    assert len(apple.requests) == 1


@pytest.mark.parametrize(
    ("answer", "gone"),
    [
        (httpx.Response(410, json={"reason": "Unregistered"}), True),
        (httpx.Response(400, json={"reason": "BadDeviceToken"}), True),
        (httpx.Response(400, json={"reason": "DeviceTokenNotForTopic"}), True),
        (httpx.Response(400, json={"reason": "PayloadTooLarge"}), False),
        (httpx.Response(429, json={"reason": "TooManyRequests"}), False),
        (httpx.Response(500, text="not json"), False),
    ],
)
async def test_apples_refusals_say_whether_the_token_is_dead(key, answer, gone):
    apple = Apple(answer, answer)
    result = await client(key, apple).send(Push(TOKEN, "production", {}))
    assert not result.ok
    assert result.gone is gone
    assert len(apple.requests) == (2 if result.transient else 1)


@pytest.mark.parametrize(
    "first",
    [
        httpx.Response(429, json={"reason": "TooManyRequests"}),
        httpx.Response(503, json={"reason": "ServiceUnavailable"}),
        httpx.Response(500, json={"reason": "InternalServerError"}),
    ],
)
async def test_a_transient_failure_is_tried_once_more(key, first):
    apple = Apple(first, httpx.Response(200, headers={"apns-id": "id-2"}))
    result = await client(key, apple).send(Push(TOKEN, "production", {}))
    assert result.ok and result.apns_id == "id-2" and len(apple.requests) == 2


async def test_a_gateway_down_is_tried_once_more_after_a_delay(key, monkeypatch):
    from intelligent_home_agent import hub_apns

    calls = []

    def fail(request):
        calls.append(request)
        if len(calls) == 1:
            raise httpx.ConnectError("down")
        return httpx.Response(200)

    sleeps = []

    async def fake_sleep(seconds):
        sleeps.append(seconds)

    monkeypatch.setattr(hub_apns.asyncio, "sleep", fake_sleep)
    http = httpx.AsyncClient(transport=httpx.MockTransport(fail))
    config = ApnsConfig(key, "K", "T", "com.example.lineup")
    assert (await ApnsClient(config, http).send(Push(TOKEN, "production", {}))).ok
    assert sleeps == [hub_apns.RETRY_DELAY_SECONDS] and len(calls) == 2


async def test_a_gateway_that_does_not_answer_is_a_result_not_an_exception(key, caplog):
    def fail(request):
        raise httpx.ConnectError("down")

    http = httpx.AsyncClient(transport=httpx.MockTransport(fail))
    config = ApnsConfig(key, "K", "T", "com.example.lineup")
    with caplog.at_level(logging.WARNING):
        result = await ApnsClient(config, http, retry_delay=0).send(Push(TOKEN, "production", {}))
    assert result == ApnsResult(0, "ConnectError")
    assert TOKEN not in caplog.text


def test_build_apns_needs_all_four_settings_and_a_key_that_loads(key, caplog):
    encoded = base64.b64encode(pem(key).encode()).decode()
    assert build_apns(None, "K", "T", "b") is None
    assert build_apns(encoded, "", "T", "b") is None
    assert build_apns(encoded, "K", None, "b") is None
    with caplog.at_level(logging.ERROR):
        assert build_apns(encoded, "K", "T", None) is None
    assert "Hub push notifications off: HUB_APNS_BUNDLE_ID missing" in caplog.text
    caplog.clear()
    with caplog.at_level(logging.ERROR):
        assert build_apns(None, None, " ", None) is None
    assert caplog.text == ""  # none set: push is off by choice, nothing to say
    with caplog.at_level(logging.ERROR):
        assert build_apns("broken", "K", "T", "b") is None
    assert "Hub push notifications off" in caplog.text


def test_without_h2_build_apns_turns_pushes_off_instead_of_stopping_the_agent(
    key, monkeypatch, caplog
):
    import sys

    monkeypatch.setitem(sys.modules, "h2", None)
    encoded = base64.b64encode(pem(key).encode()).decode()
    with caplog.at_level(logging.ERROR):
        assert build_apns(encoded, "K", "T", "com.example.lineup") is None
    assert "h2" in caplog.text


async def test_build_apns_speaks_http2(key):
    pytest.importorskip("h2")
    encoded = base64.b64encode(pem(key).encode()).decode()
    apns = build_apns(encoded, " K ", "T", "com.example.lineup")
    assert apns is not None and apns.topic == "com.example.lineup"
    assert apns.config.key_id == "K"
    assert apns._http._transport._pool._http2 is True
    await apns.aclose()
