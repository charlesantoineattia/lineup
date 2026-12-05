"""GitHub's rate limits, kept once for every client of the server's token.

GitHub counts each resource apart (``X-RateLimit-Resource``: ``core``, 5000 requests an hour;
``search``, 30 a minute) and, over them all, a secondary limit on requests made too fast or
too many at once. The search API trips that one first: a ``403`` naming it, with no
``Retry-After``, kept on for as long as the searches keep coming. So:

- a resource refused is waited out alone: the search limit never stops the other reads
  (``core``);
- the process's searches go one at a time, ``SEARCH_SPACING`` apart, whoever asks, as
  GitHub asks of one user's requests;
- a secondary limit met again right after its wait doubles the wait, up to
  ``LONGEST_SECONDARY_WAIT``, since GitHub extends it while the requests go on.
"""

from __future__ import annotations

import asyncio
import logging
from collections.abc import AsyncIterator, Awaitable, Callable
from contextlib import asynccontextmanager
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

import httpx

log = logging.getLogger(__name__)

CORE = "core"
SEARCH = "search"
# Two searches at least this far apart: 30 a minute at most, never two at once.
SEARCH_SPACING = 2.0
# GitHub's advice on a secondary rate limit that says no time: wait at least a minute.
SECONDARY_WAIT = timedelta(seconds=60)
LONGEST_SECONDARY_WAIT = timedelta(minutes=15)
LONGEST_WAIT = timedelta(hours=1)


def utcnow() -> datetime:
    return datetime.now(UTC)


def stamp(moment: datetime) -> str:
    return moment.astimezone(UTC).strftime("%Y-%m-%dT%H:%MZ")


def resource_of(path: str) -> str:
    """The rate limit resource a REST path draws on, before GitHub's answer says."""
    return SEARCH if path.lstrip("/").startswith("search/") else CORE


def reached(resource: str, until: datetime) -> str:
    what = "GitHub's search rate limit" if resource == SEARCH else "GitHub's rate limit"
    return f"{what} is reached: asked again after {stamp(until)}."


def _seconds(value: str | None) -> float | None:
    try:
        found = float(value) if value is not None else None
    except ValueError:
        return None
    return found if found is not None and found >= 0 else None


def _int(value: str | None) -> int | None:
    try:
        return int(value) if value is not None else None
    except ValueError:
        return None


def _message(resp: httpx.Response) -> str:
    try:
        body = resp.json()
    except ValueError:
        return ""
    message = body.get("message") if isinstance(body, dict) else None
    return str(message) if message else ""


@dataclass(frozen=True)
class Verdict:
    """What an answer said of its resource's limit: blocked ``until`` (None: not blocked),
    and whether this very answer was a refusal."""

    resource: str
    until: datetime | None
    refused: bool


class GitHubLimits:
    def __init__(
        self,
        clock: Callable[[], datetime] = utcnow,
        sleep: Callable[[float], Awaitable[object]] = asyncio.sleep,
    ) -> None:
        self._clock = clock
        self._sleep = sleep
        self._blocked: dict[str, datetime] = {}
        # Secondary limits met in a row, by resource: each one doubles the wait.
        self._refusals: dict[str, int] = {}
        # The last ``X-RateLimit-Used`` and ``X-RateLimit-Limit`` read, by resource.
        self.used: dict[str, tuple[int, int]] = {}
        self._search_lock = asyncio.Lock()
        self._last_search: datetime | None = None

    def blocked(self, resource: str = CORE) -> datetime | None:
        """Until when nothing is asked of ``resource``; None when it may be asked now."""
        until = self._blocked.get(resource)
        return until if until is not None and until > self._clock() else None

    def block(self, resource: str, until: datetime) -> datetime:
        """Nothing is asked of ``resource`` before ``until`` (an hour from now at most); a
        longer wait already set stays. The wait in force."""
        now = self._clock()
        until = min(max(until, now), now + LONGEST_WAIT)
        current = self._blocked.get(resource)
        if current is None or until > current:
            self._blocked[resource] = until
            log.warning(
                "GitHub's %s rate limit: nothing asked of it before %s", resource, stamp(until)
            )
        return self._blocked[resource]

    @asynccontextmanager
    async def search(self) -> AsyncIterator[datetime | None]:
        """One search at a time, ``SEARCH_SPACING`` after the last one. Gives the moment the
        search limit holds until, once the turn comes (a search refused meanwhile blocks the
        ones waiting behind it); None when the search may go."""
        async with self._search_lock:
            if (until := self.blocked(SEARCH)) is not None:
                yield until
                return
            last = self._last_search
            if last is not None:
                wait = SEARCH_SPACING - (self._clock() - last).total_seconds()
                if wait > 0:
                    await self._sleep(wait)
            self._last_search = self._clock()
            yield None

    def note(self, resp: httpx.Response, path: str) -> Verdict:
        """Reads an answer's rate limit headers. A refusal (``429``, or a ``403`` for a limit)
        blocks its resource until ``Retry-After``, else the reset of an exhausted window, else
        a minute, doubled at each refusal in a row; a window seen exhausted blocks until its
        reset even when the answer went through."""
        status, headers, now = resp.status_code, resp.headers, self._clock()
        resource = headers.get("x-ratelimit-resource") or resource_of(path)
        used, limit = _int(headers.get("x-ratelimit-used")), _int(headers.get("x-ratelimit-limit"))
        if used is not None and limit is not None:
            self.used[resource] = (used, limit)
        remaining = headers.get("x-ratelimit-remaining")
        reset = _seconds(headers.get("x-ratelimit-reset"))
        retry = _seconds(headers.get("retry-after"))
        refused = status == 429 or (
            status == 403
            and (remaining == "0" or retry is not None or "rate limit" in _message(resp).lower())
        )
        if not refused and status < 400:
            self._refusals.pop(resource, None)
        until: datetime | None = None
        if refused and retry is not None:
            until = now + timedelta(seconds=retry)
        elif remaining == "0" and reset is not None:
            until = datetime.fromtimestamp(reset, UTC)
        elif refused:
            met = self._refusals[resource] = self._refusals.get(resource, 0) + 1
            until = now + min(SECONDARY_WAIT * 2 ** (met - 1), LONGEST_SECONDARY_WAIT)
        if until is None:
            return Verdict(resource, None, False)
        return Verdict(resource, self.block(resource, until), refused)

    def summary(self) -> str:
        """``core 148/5000, search 8/30``: what GitHub last said of each resource's window."""
        parts = [f"{r} {used}/{limit}" for r, (used, limit) in sorted(self.used.items())]
        return ", ".join(parts) if parts else "no rate limit header read yet"
