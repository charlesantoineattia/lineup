"""The optional services of a Compose-only deploy (deploy/hostinger.yml): WhatsApp and the
remote browser are declared there, each held at a gate until the warden turns it on
(deploy/setup_drop.py, ``Gates``). The agent never starts a container: it asks the warden,
one file per service in ``SERVICE_SWITCHES_DIR`` holding ``on`` or ``off``, and reads the
answer in ``services.json`` next to its ``.env``.

The warden writes the agent's settings for what is on into ``.env``, which the agent reads
once, at startup: ``watch_settings`` notices the change and stops the agent, which Docker
starts again (``restart: unless-stopped``) with them.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import logging
import os
import signal
from collections.abc import Callable
from pathlib import Path

log = logging.getLogger(__name__)

STATUS_FILE = "services.json"


class ServiceSwitches:
    def __init__(self, folder: Path, status: Path) -> None:
        self.folder = folder
        self.status_file = status

    def status(self) -> dict[str, list[str]]:
        """``{"on": [...], "available": [...]}`` as the warden last wrote it."""
        try:
            data = json.loads(self.status_file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {"on": [], "available": []}
        if not isinstance(data, dict):
            return {"on": [], "available": []}
        return {
            key: [str(name) for name in data.get(key, []) if isinstance(name, str)]
            for key in ("on", "available")
        }

    def available(self, service: str) -> bool:
        return service in self.status()["available"]

    def is_on(self, service: str) -> bool:
        return service in self.status()["on"]

    def ask(self, service: str, on: bool) -> None:
        """Asks the warden to turn ``service`` on or off: a file it takes within seconds.
        Written under a dotted name first, which the warden leaves alone, then renamed."""
        self.folder.mkdir(parents=True, exist_ok=True)
        temporary = self.folder / f".{service}.new"
        temporary.write_text("on\n" if on else "off\n", encoding="utf-8")
        os.replace(temporary, self.folder / service)
        log.info("Asked the warden to turn %s %s", service, "on" if on else "off")


def open_switches(folder: str | None, env_file: Path = Path(".env")) -> ServiceSwitches | None:
    if not folder:
        return None
    return ServiceSwitches(Path(folder), env_file.resolve().parent / STATUS_FILE)


def _digest(path: Path) -> str | None:
    try:
        return hashlib.sha256(path.read_bytes()).hexdigest()
    except OSError:
        return None


async def watch_settings(
    env_file: Path,
    *,
    every: float = 5,
    stop: Callable[[], None] | None = None,
) -> None:
    """Stops the agent once ``env_file`` is not what it started with: Docker starts it
    again, with the settings the warden wrote. Gracefully, as ``docker stop`` would."""
    started = _digest(env_file)
    stop = stop or (lambda: os.kill(os.getpid(), signal.SIGTERM))
    while True:
        await asyncio.sleep(every)
        now = _digest(env_file)
        if now is not None and now != started:
            log.warning("The settings changed (an optional service switched): starting again")
            stop()
            return
