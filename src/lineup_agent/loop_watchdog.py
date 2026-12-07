"""A watchdog on the event loop: a loop stuck on a blocking call freezes the whole agent,
health checks included, with nothing in the log.

A task on the loop beats every few seconds; a thread outside it watches the beat. When the
loop has not beaten for ``dump_after`` seconds, the thread writes every thread's stack and
the loop's tasks to the log (what it was stuck on), once per stall. When the stall lasts
``exit_after`` seconds, it ends the process: the compose file's ``restart: unless-stopped``
starts the agent again, and every chat comes back on its own.
"""

from __future__ import annotations

import asyncio
import contextlib
import logging
import os
import sys
import threading
import time
import traceback
from collections.abc import Callable

log = logging.getLogger(__name__)

BEAT_SECONDS = 2.0
DUMP_AFTER_SECONDS = 30.0
EXIT_AFTER_SECONDS = 180.0
EXIT_CODE = 70


def stacks() -> str:
    """Every thread's stack, the stuck loop's thread included."""
    names = {t.ident: t.name for t in threading.enumerate()}
    parts = []
    for ident, frame in sys._current_frames().items():
        parts.append(f"--- thread {names.get(ident, '?')} ({ident})")
        parts.append("".join(traceback.format_stack(frame)).rstrip())
    return "\n".join(parts)


def tasks(loop: asyncio.AbstractEventLoop) -> str:
    """The loop's tasks and where each waits; read from another thread, so best effort."""
    try:
        found = list(asyncio.all_tasks(loop))
    except RuntimeError:
        return "(the tasks could not be listed)"
    lines = []
    for task in found:
        frames = task.get_stack(limit=1)
        where = f"{frames[0].f_code.co_filename}:{frames[0].f_lineno}" if frames else "-"
        lines.append(f"{task.get_name()} {task.get_coro()!r} at {where}")
    return "\n".join(sorted(lines))


class LoopWatchdog:
    def __init__(
        self,
        *,
        beat: float = BEAT_SECONDS,
        dump_after: float = DUMP_AFTER_SECONDS,
        exit_after: float = EXIT_AFTER_SECONDS,
        clock: Callable[[], float] = time.monotonic,
        exit: Callable[[int], object] = os._exit,
    ) -> None:
        self._beat = beat
        self._dump_after = dump_after
        self._exit_after = exit_after
        self._clock = clock
        self._exit = exit
        self._last = clock()
        self._dumped = False
        self._stop = threading.Event()
        self._task: asyncio.Task[None] | None = None
        self._thread: threading.Thread | None = None
        self._loop: asyncio.AbstractEventLoop | None = None

    def start(self) -> None:
        """From the loop to watch."""
        self._loop = asyncio.get_running_loop()
        self._last = self._clock()
        self._task = asyncio.create_task(self._beating(), name="loop-watchdog-beat")
        self._thread = threading.Thread(target=self._watch, name="loop-watchdog", daemon=True)
        self._thread.start()
        log.info(
            "Loop watchdog: stacks logged after %g s stuck, restart after %g s",
            self._dump_after,
            self._exit_after,
        )

    async def stop(self) -> None:
        self._stop.set()
        if self._task is not None:
            self._task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._task

    async def _beating(self) -> None:
        while True:
            self._last = self._clock()
            await asyncio.sleep(self._beat)

    def _watch(self) -> None:
        while not self._stop.wait(self._beat):
            self.check()

    def check(self) -> None:
        """One look at the beat (the watching thread's step, called by the tests)."""
        stuck = self._clock() - self._last
        if stuck < self._dump_after:
            self._dumped = False
            return
        if not self._dumped:
            self._dumped = True
            log.error(
                "The event loop has been stuck for %.0f s. Threads:\n%s\nTasks:\n%s",
                stuck,
                stacks(),
                tasks(self._loop) if self._loop is not None else "-",
            )
        if stuck >= self._exit_after:
            log.critical("The event loop has been stuck for %.0f s: restarting the agent", stuck)
            for handler in logging.getLogger().handlers:
                with contextlib.suppress(Exception):
                    handler.flush()
            self._exit(EXIT_CODE)
