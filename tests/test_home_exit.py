"""The user's home connection (tools/home_exit.py): whether the machine at home answers,
asked through the home connection's proxy, and the plain error when it doesn't."""

import asyncio

import httpx
import pytest

from intelligent_home_agent.tools import home_exit as module
from intelligent_home_agent.tools.base import ToolError
from intelligent_home_agent.tools.home_exit import HomeExit

SHOP = "www.shop.example"


def through(handler):
    home = HomeExit("http://10.89.44.40:1055")
    calls = []

    def answer(request):
        calls.append(request)
        return handler(request)

    home._client = lambda: httpx.AsyncClient(transport=httpx.MockTransport(answer))
    home.calls = calls
    return home


async def test_the_home_connection_says_where_it_comes_out_and_holds_a_minute(monkeypatch):
    home = through(lambda r: httpx.Response(200, json={"city": "Springfield", "country": "US"}))

    assert await home.check(SHOP) == "the user's home connection (Springfield, US)"
    assert await home.check(SHOP) == "the user's home connection (Springfield, US)"
    assert len(home.calls) == 1 and str(home.calls[0].url) == module.PROBE_URL

    now = module.time.monotonic()
    monkeypatch.setattr(module.time, "monotonic", lambda: now + module.FRESH_SECONDS + 1)
    await home.check(SHOP)
    assert len(home.calls) == 2


async def test_a_proxy_that_is_not_running_says_what_is_missing():
    def refused(request):
        raise httpx.ConnectError("Connection refused")

    with pytest.raises(ToolError, match="refuses connections") as error:
        await through(refused).check(SHOP)
    assert "BROWSER_HOME_EXIT_NODE" in str(error.value) and "never directly" in str(error.value)


@pytest.mark.parametrize(
    "failure",
    [
        httpx.ProxyError("502 Bad Gateway"),
        httpx.ConnectTimeout("timed out"),
        httpx.ReadTimeout("timed out"),
    ],
)
async def test_a_machine_at_home_off_or_asleep_is_said_plainly(failure):
    def fails(request):
        raise failure

    home = through(fails)
    with pytest.raises(ToolError, match="doesn't answer") as error:
        await home.check(SHOP)
    assert "offline" in str(error.value) and SHOP in str(error.value)
    # A failure is not kept: the next check asks again.
    with pytest.raises(ToolError):
        await home.check(SHOP)
    assert len(home.calls) == 2


async def test_a_bad_gateway_from_the_proxy_is_the_machine_at_home_too():
    with pytest.raises(ToolError, match=r"doesn't answer \(HTTP 502\)"):
        await through(lambda r: httpx.Response(502)).check(SHOP)


async def test_an_answer_without_a_place_is_still_the_home():
    home = through(lambda r: httpx.Response(200, text="not json"))
    assert await home.check(SHOP) == "the user's home"


async def filter_proxy(statuses: list[int]):
    """A stand-in for the filtering proxy: answers each CONNECT with the next status and
    records the request lines."""
    seen: list[str] = []

    async def serve(reader, writer):
        seen.append((await reader.readline()).decode().strip())
        status = statuses.pop(0) if statuses else 200
        writer.write(f"HTTP/1.1 {status} Whatever\r\n\r\n".encode())
        await writer.drain()
        writer.close()

    server = await asyncio.start_server(serve, "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    return server, f"127.0.0.1:{port}", seen


def woken(address: str) -> HomeExit:
    home = through(lambda r: httpx.Response(200, json={"city": "Springfield", "country": "US"}))
    home.filter_proxy = address
    return home


async def test_a_passed_check_wakes_the_filtering_proxys_home_parent(monkeypatch):
    monkeypatch.setattr(module, "WAKE_RETRY_SECONDS", 0)
    # Its parent marked DEAD: the first CONNECT is refused and has Squid try it again.
    server, address, seen = await filter_proxy([503, 200])
    async with server:
        assert "Springfield" in await woken(address).check(SHOP)
    assert seen == [f"CONNECT {SHOP}:443 HTTP/1.1"] * 2


async def test_a_parent_already_up_is_asked_once():
    server, address, seen = await filter_proxy([200])
    async with server:
        await woken(address).check(SHOP)
    assert len(seen) == 1


async def test_a_filtering_proxy_that_does_not_answer_never_fails_the_check():
    server = await asyncio.start_server(lambda r, w: None, "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    server.close()
    await server.wait_closed()

    home = woken(f"127.0.0.1:{port}")
    assert "Springfield" in await home.check(SHOP)
