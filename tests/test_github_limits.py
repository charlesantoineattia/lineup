import asyncio
from datetime import UTC, datetime, timedelta

import httpx

from intelligent_home_agent.github_limits import (
    CORE,
    LONGEST_SECONDARY_WAIT,
    SEARCH,
    GitHubLimits,
    reached,
    resource_of,
)

START = datetime(2026, 11, 26, 14, 0, tzinfo=UTC)
SECONDARY = "You have exceeded a secondary rate limit. Please wait a few minutes"


class Clock:
    def __init__(self) -> None:
        self.now = START
        self.naps: list[float] = []

    def __call__(self) -> datetime:
        return self.now

    async def nap(self, seconds: float) -> None:
        self.naps.append(seconds)
        self.now += timedelta(seconds=seconds)


def limits() -> tuple[GitHubLimits, Clock]:
    clock = Clock()
    return GitHubLimits(clock, clock.nap), clock


def answer(status: int, message: str = "", **headers: str) -> httpx.Response:
    return httpx.Response(status, headers=headers, json={"message": message})


def test_the_resource_of_a_path():
    assert resource_of("search/issues?q=x") == SEARCH
    assert resource_of("/search/code") == SEARCH
    assert resource_of("repos/acme/widgets/pulls/1") == CORE
    assert resource_of("user") == CORE


def test_a_search_refusal_blocks_the_search_alone():
    found, clock = limits()
    verdict = found.note(answer(403, SECONDARY), "search/issues?q=x")
    assert verdict.refused and verdict.resource == SEARCH
    assert verdict.until == START + timedelta(seconds=60)
    assert found.blocked(SEARCH) == START + timedelta(seconds=60)
    assert found.blocked(CORE) is None
    assert found.blocked() is None
    clock.now += timedelta(seconds=61)
    assert found.blocked(SEARCH) is None


def test_the_resource_header_wins_over_the_path():
    found, _ = limits()
    found.note(answer(403, SECONDARY, **{"x-ratelimit-resource": "search"}), "issues")
    assert found.blocked(SEARCH) is not None
    assert found.blocked(CORE) is None


def test_a_secondary_limit_met_again_doubles_its_wait_up_to_a_cap():
    found, clock = limits()
    waits = []
    for _ in range(6):
        verdict = found.note(answer(403, SECONDARY), "search/issues")
        waits.append((verdict.until - clock.now).total_seconds())
        clock.now = verdict.until + timedelta(seconds=1)
    assert waits == [60, 120, 240, 480, 900, 900]
    assert LONGEST_SECONDARY_WAIT == timedelta(minutes=15)
    # An answer that goes through ends the run: the next refusal waits a minute again.
    found.note(answer(200), "search/issues")
    verdict = found.note(answer(403, SECONDARY), "search/issues")
    assert verdict.until == clock.now + timedelta(seconds=60)


def test_a_304_counts_as_an_answer_that_went_through():
    found, clock = limits()
    found.note(answer(403, SECONDARY), "search/issues")
    clock.now += timedelta(minutes=2)
    found.note(httpx.Response(304), "search/issues")
    verdict = found.note(answer(403, SECONDARY), "search/issues")
    assert verdict.until == clock.now + timedelta(seconds=60)


def test_retry_after_and_an_exhausted_window_are_followed():
    found, clock = limits()
    verdict = found.note(answer(429, "slow down", **{"retry-after": "90"}), "user")
    assert verdict.refused and verdict.until == START + timedelta(seconds=90)
    reset = int((START + timedelta(minutes=20)).timestamp())
    headers = {"x-ratelimit-remaining": "0", "x-ratelimit-reset": str(reset)}
    verdict = found.note(answer(200, **headers), "repos/acme/widgets/pulls/1")
    # Not a refusal (the answer came), yet nothing more is asked before the reset.
    assert not verdict.refused
    assert verdict.until == START + timedelta(minutes=20)
    assert found.blocked(CORE) == START + timedelta(minutes=20)
    # A shorter wait never shortens the one in force; an hour is the most.
    found.note(answer(429, "slow down", **{"retry-after": "5"}), "user")
    assert found.blocked(CORE) == START + timedelta(minutes=20)
    far = int((START + timedelta(hours=5)).timestamp())
    found.note(
        answer(
            403,
            "API rate limit exceeded",
            **{"x-ratelimit-remaining": "0", "x-ratelimit-reset": str(far)},
        ),
        "user",
    )
    assert found.blocked(CORE) == START + timedelta(hours=1)


def test_the_windows_are_summed_up_from_the_headers():
    found, _ = limits()
    assert found.summary() == "no rate limit header read yet"
    found.note(
        answer(
            200,
            **{
                "x-ratelimit-resource": "core",
                "x-ratelimit-used": "148",
                "x-ratelimit-limit": "5000",
            },
        ),
        "user",
    )
    found.note(
        answer(
            200,
            **{
                "x-ratelimit-resource": "search",
                "x-ratelimit-used": "8",
                "x-ratelimit-limit": "30",
            },
        ),
        "search/issues",
    )
    assert found.summary() == "core 148/5000, search 8/30"


async def test_searches_go_one_at_a_time_two_seconds_apart():
    found, clock = limits()
    moments: list[datetime] = []
    running = 0
    most = 0

    async def search() -> None:
        nonlocal running, most
        async with found.search() as held:
            assert held is None
            running += 1
            most = max(most, running)
            moments.append(clock.now)
            await asyncio.sleep(0)
            running -= 1

    await asyncio.gather(search(), search(), search())
    assert most == 1
    assert [(m - START).total_seconds() for m in moments] == [0, 2, 2 + 2]
    assert clock.naps == [2.0, 2.0]


async def test_a_search_refused_blocks_the_ones_waiting_behind_it():
    found, clock = limits()
    outcomes: list[datetime | None] = []

    async def search(refuse: bool) -> None:
        async with found.search() as held:
            outcomes.append(held)
            if held is None and refuse:
                found.note(answer(403, SECONDARY), "search/issues")

    await asyncio.gather(search(True), search(False), search(False))
    assert outcomes == [None, START + timedelta(seconds=60), START + timedelta(seconds=60)]
    # The ones turned away neither waited nor counted as searches.
    assert clock.naps == []


def test_the_message_names_the_resource():
    until = START + timedelta(minutes=1)
    assert reached(SEARCH, until) == (
        "GitHub's search rate limit is reached: asked again after 2026-11-26T14:01Z."
    )
    assert (
        reached(CORE, until)
        == "GitHub's rate limit is reached: asked again after 2026-11-26T14:01Z."
    )
