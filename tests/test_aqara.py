"""An Aqara camera through Aqara's cloud (tools/aqara.py): signed calls, the video switch,
turns that always stop, and a session that ended."""

import asyncio
import hashlib
import importlib.util
import json
import os
import stat
from pathlib import Path

import httpx
import pytest
import respx

from intelligent_home_agent.tools import ToolError
from intelligent_home_agent.tools.aqara import (
    APP_ID,
    APP_KEY,
    MOVE_RETRY,
    MOVE_TRIES,
    OPERATE_PATH,
    READ_PATH,
    SERVERS,
    VIDEO_SWITCH,
    WRITE_PATH,
    AqaraCamera,
    AqaraCloud,
)

EU = SERVERS["EU"]
DID = "lumi1.000000000001"
LOGIN_SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "aqara_login.py"


@pytest.mark.skipif(os.name == "nt", reason="POSIX modes and links")
def test_the_login_script_writes_its_token_file_owner_only_and_never_through_a_link(tmp_path):
    spec = importlib.util.spec_from_file_location("aqara_login", LOGIN_SCRIPT)
    script = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(script)

    out = tmp_path / "aqara-credentials.env"
    out.write_text("old")
    out.chmod(0o644)
    script.write_secret(out, "AQARA_TOKEN=t\n")
    assert out.read_text() == "AQARA_TOKEN=t\n"
    assert stat.S_IMODE(out.stat().st_mode) == 0o600

    target = tmp_path / "elsewhere"
    target.write_text("kept")
    link = tmp_path / "link.env"
    link.symlink_to(target)
    with pytest.raises(OSError):
        script.write_secret(link, "AQARA_TOKEN=t\n")
    assert target.read_text() == "kept"


def ok(result=None) -> httpx.Response:
    return httpx.Response(200, json={"code": 0, "result": result})


def camera(http) -> AqaraCamera:
    return AqaraCamera(AqaraCloud(http, "t0k3n", "PHONE-1"), DID)


@respx.mock
async def test_a_call_is_signed_as_the_app_signs_it():
    route = respx.post(f"{EU}{READ_PATH}").mock(
        return_value=ok([{"resourceId": VIDEO_SWITCH, "value": "0"}])
    )
    async with httpx.AsyncClient() as http:
        assert await camera(http).awake() is False

    sent = route.calls.last.request
    body = sent.content.decode()
    assert json.loads(body) == {"data": [{"options": [VIDEO_SWITCH], "subjectId": DID}]}
    source = (
        f"Appid={APP_ID}&Nonce={sent.headers['Nonce']}&Time={sent.headers['Time']}"
        f"&Token=t0k3n&{body}&{APP_KEY}"
    )
    assert sent.headers["Sign"] == hashlib.md5(source.encode()).hexdigest()  # noqa: S324
    assert sent.headers["Token"] == "t0k3n" and sent.headers["PhoneId"] == "PHONE-1"


def test_the_region_picks_the_server_and_an_unknown_one_is_refused():
    assert AqaraCloud(None, None, region="US")._server == SERVERS["US"]
    with pytest.raises(ValueError, match="EU, US, CN"):
        AqaraCloud(None, None, region="XX")


@respx.mock
async def test_waking_and_sleeping_write_the_video_switch():
    route = respx.post(f"{EU}{WRITE_PATH}").mock(return_value=ok({"timestamp": 1}))
    async with httpx.AsyncClient() as http:
        await camera(http).set_awake(True)
        await camera(http).set_awake(False)

    values = [json.loads(c.request.content)["data"][VIDEO_SWITCH] for c in route.calls]
    assert values == ["1", "0"]


@respx.mock
async def test_a_turn_always_ends_with_a_stop(monkeypatch):
    route = respx.post(f"{EU}{OPERATE_PATH}").mock(return_value=ok())

    async def cut(_):
        raise asyncio.CancelledError

    monkeypatch.setattr("intelligent_home_agent.tools.aqara.asyncio.sleep", cut)
    async with httpx.AsyncClient() as http:
        with pytest.raises(asyncio.CancelledError):
            await camera(http).turn("left", 3)

    actions = [json.loads(c.request.content)["params"]["action"] for c in route.calls]
    assert actions == ["left_always", "stop"]


@respx.mock
async def test_an_ended_session_asks_for_a_new_login_without_the_token():
    respx.post(f"{EU}{READ_PATH}").mock(
        return_value=httpx.Response(200, json={"code": 108, "message": "Token t0k3n expired"})
    )
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="aqara_login") as error:
            await camera(http).awake()

    assert "t0k3n" not in str(error.value)


def no_wait(monkeypatch) -> list[float]:
    waits: list[float] = []

    async def wait(seconds):
        waits.append(seconds)

    monkeypatch.setattr("intelligent_home_agent.tools.aqara.asyncio.sleep", wait)
    return waits


REFUSED = httpx.Response(200, json={"code": 302, "message": "Request failed."})


@respx.mock
async def test_a_move_refused_every_time_is_an_error(monkeypatch):
    waits = no_wait(monkeypatch)
    route = respx.post(f"{EU}{OPERATE_PATH}").mock(return_value=REFUSED)
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="code 302"):
            await camera(http).turn("up", 1)

    actions = [json.loads(c.request.content)["params"]["action"] for c in route.calls]
    # Nothing moved, so there is nothing to stop.
    assert actions == ["up_always"] * MOVE_TRIES
    assert waits == [MOVE_RETRY] * (MOVE_TRIES - 1)


@respx.mock
async def test_a_camera_still_waking_takes_the_move_on_a_later_try(monkeypatch):
    waits = no_wait(monkeypatch)
    route = respx.post(f"{EU}{OPERATE_PATH}").mock(side_effect=[REFUSED, ok(), REFUSED, ok()])
    async with httpx.AsyncClient() as http:
        await camera(http).turn("right", 2)

    actions = [json.loads(c.request.content)["params"]["action"] for c in route.calls]
    assert actions == ["right_always", "right_always", "stop", "stop"]
    assert waits == [MOVE_RETRY, 2, MOVE_RETRY]


@respx.mock
async def test_an_ended_session_is_not_tried_again(monkeypatch):
    no_wait(monkeypatch)
    route = respx.post(f"{EU}{OPERATE_PATH}").mock(
        return_value=httpx.Response(200, json={"code": 108, "message": "Token expired"})
    )
    async with httpx.AsyncClient() as http:
        with pytest.raises(ToolError, match="aqara_login"):
            await camera(http).turn("left", 1)

    assert route.call_count == 1
