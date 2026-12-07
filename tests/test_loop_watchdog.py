import asyncio
import logging
import time

from intelligent_home_agent.loop_watchdog import EXIT_CODE, LoopWatchdog, stacks


class Clock:
    def __init__(self) -> None:
        self.now = 100.0

    def __call__(self) -> float:
        return self.now


def watchdog(clock: Clock, exits: list[int]) -> LoopWatchdog:
    return LoopWatchdog(dump_after=30, exit_after=180, clock=clock, exit=exits.append)


def test_a_beating_loop_is_left_alone(caplog):
    clock, exits = Clock(), []
    dog = watchdog(clock, exits)
    clock.now += 29
    with caplog.at_level(logging.ERROR):
        dog.check()
    assert not exits
    assert not caplog.records


def test_a_stuck_loop_logs_its_stacks_once_then_restarts(caplog):
    clock, exits = Clock(), []
    dog = watchdog(clock, exits)
    clock.now += 31
    with caplog.at_level(logging.ERROR):
        dog.check()
        clock.now += 10
        dog.check()
    dumps = [r for r in caplog.records if "Threads" in r.getMessage()]
    assert len(dumps) == 1
    assert "test_a_stuck_loop_logs_its_stacks_once_then_restarts" in dumps[0].getMessage()
    assert not exits
    clock.now += 140
    dog.check()
    assert exits == [EXIT_CODE]


def test_a_second_stall_is_logged_again(caplog):
    clock, exits = Clock(), []
    dog = watchdog(clock, exits)
    clock.now += 31
    with caplog.at_level(logging.ERROR):
        dog.check()
        dog._last = clock.now  # the loop beat again
        dog.check()
        clock.now += 31
        dog.check()
    assert sum("Threads" in r.getMessage() for r in caplog.records) == 2


def test_the_stacks_name_every_thread():
    assert "--- thread MainThread" in stacks()


def test_it_catches_a_loop_blocked_for_real(caplog):
    exits: list[int] = []

    async def scenario() -> None:
        dog = LoopWatchdog(beat=0.05, dump_after=0.3, exit_after=0.6, exit=exits.append)
        dog.start()
        await asyncio.sleep(0.1)
        time.sleep(1.0)  # noqa: ASYNC251 - blocks the loop on purpose
        await dog.stop()

    with caplog.at_level(logging.ERROR):
        asyncio.run(scenario())
    assert EXIT_CODE in exits
    assert any("time.sleep(1.0)" in r.getMessage() for r in caplog.records)
