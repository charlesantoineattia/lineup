"""The user's home connection, for the sites that refuse a server's and a VPN's addresses.

The filtering proxy (compose/browser/squid.conf) hands those sites (BROWSER_HOME_SITES) to
an HTTP proxy whose connections leave from the user's home (BROWSER_HOME_PROXY): either the
browser-home service of compose/browser-home.yml, a Tailscale node of the stack going out
through an exit node at home, or a proxy the user runs at home themselves, reached from this
machine. Nothing here starts or stops: the home connection is on as long as the machine at
home is. Before the remote browser opens such a site, the agent asks a page through that
proxy, so it can say plainly when home doesn't answer instead of a page that never loads.
"""

from __future__ import annotations

import asyncio
import logging
import time

import httpx

from intelligent_home_agent.tools.base import ToolError

log = logging.getLogger(__name__)

# Where the home connection comes out, as the internet sees it (city and country code).
PROBE_URL = "https://ipinfo.io/json"
PROBE_TIMEOUT_SECONDS = 15
# A check that passed holds that long: the browser asks it before each action on the site.
FRESH_SECONDS = 60
WAKE_TIMEOUT_SECONDS = 10
WAKE_RETRY_SECONDS = 1.0

NOT_RUNNING = (
    "The home connection's proxy (BROWSER_HOME_PROXY) refuses connections: with "
    "compose/browser-home.yml, BROWSER_HOME_EXIT_NODE or BROWSER_HOME_TS_AUTHKEY is missing "
    "or the service failed to start; with a proxy of your own, it is not running "
    "(docs/browser.md). {host} only goes out through it, never directly nor through the VPN: "
    "tell the user it is not set up."
)
NO_ANSWER = (
    "The home connection doesn't answer ({reason}): the machine at home that pages go out "
    "through (the exit node, or the proxy) is off, offline, or its Tailscale stopped. {host} "
    "only goes out through it, never directly nor through the VPN: tell the user, so they "
    "check that machine is on and online, then try again."
)


class HomeExit:
    def __init__(self, proxy: str, *, probe_url: str = PROBE_URL, filter_proxy: str = "") -> None:
        self.proxy = proxy
        self.filter_proxy = filter_proxy
        self._probe_url = probe_url
        self._seen = ""
        self._until = 0.0

    def _client(self) -> httpx.AsyncClient:
        return httpx.AsyncClient(proxy=self.proxy, trust_env=False, timeout=PROBE_TIMEOUT_SECONDS)

    async def check(self, host: str) -> str:
        """Where the home connection comes out, once a page goes through it; a clear error
        when the proxy or the machine at home doesn't answer."""
        if self._seen and time.monotonic() < self._until:
            return self._seen
        try:
            async with self._client() as client:
                response = await client.get(self._probe_url)
        except httpx.ConnectError as exc:
            # Refused by the proxy itself: the service is idle or not started.
            raise ToolError(NOT_RUNNING.format(host=host)) from exc
        except httpx.HTTPError as exc:
            # The proxy answers but nothing comes back from home.
            raise ToolError(NO_ANSWER.format(host=host, reason=type(exc).__name__)) from exc
        if not response.is_success:
            reason = f"HTTP {response.status_code}"
            raise ToolError(NO_ANSWER.format(host=host, reason=reason))
        try:
            seen = response.json()
        except ValueError:
            seen = {}
        if not isinstance(seen, dict):
            seen = {}
        place = ", ".join(str(seen[k]) for k in ("city", "country") if seen.get(k))
        self._seen = f"the user's home connection ({place})" if place else "the user's home"
        self._until = time.monotonic() + FRESH_SECONDS
        log.info("Home connection up, seen from %s", place or "an unknown place")
        await self.wake_filter_proxy(host)
        return self._seen

    async def wake_filter_proxy(self, host: str) -> None:
        """Has the filtering proxy try its home parent again, which it marks DEAD when it
        started before the home connection: a CONNECT to the site through it, which runs
        that try; when it is refused, the parent was dead and is tried a second time."""
        if not self.filter_proxy:
            return
        for attempt in range(2):
            if attempt:
                await asyncio.sleep(WAKE_RETRY_SECONDS)
            try:
                status = await asyncio.wait_for(self._connect(host), WAKE_TIMEOUT_SECONDS)
            except (OSError, TimeoutError, ValueError) as exc:
                log.warning("Filtering proxy not woken up for %s: %s", host, exc)
                return
            if status == 200:
                return
        log.warning("The filtering proxy still can't reach the home connection for %s", host)

    async def _connect(self, host: str) -> int:
        proxy_host, _, port = self.filter_proxy.rpartition(":")
        reader, writer = await asyncio.open_connection(proxy_host, int(port))
        try:
            writer.write(f"CONNECT {host}:443 HTTP/1.1\r\nHost: {host}:443\r\n\r\n".encode())
            await writer.drain()
            status_line = await reader.readline()
        finally:
            writer.close()
        parts = status_line.split()
        return int(parts[1]) if len(parts) > 1 and parts[1].isdigit() else 0
