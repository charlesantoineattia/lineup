"""Push notifications through a relay (``HUB_PUSH=relay``, docs/hub.md): for the published
app, whose APNs key only its publisher holds. The hub registers once with the relay
(``POST <relay>/relay/v1/hubs``), keeps the secret it gets in ``<HUB_DIR>/push-relay.json``
(mode 600), and hands it each push (``POST <relay>/relay/v1/push``), which the relay sends
to Apple with its own key.

What the relay sees is kept to what Apple needs: the device token, its environment, and a
payload with a generic text and an opaque reference (``hub.n``), which the app turns into
the real text by asking this hub (``GET /hub/v1/notifications/{n}``). The relay never sees
a title, a body or an item.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
from pathlib import Path
from typing import Any

import httpx

from intelligent_home_agent.hub_apns import RETRY_DELAY_SECONDS, TIMEOUT_SECONDS, ApnsResult, Push

log = logging.getLogger(__name__)

REGISTER_PATH = "/relay/v1/hubs"
PUSH_PATH = "/relay/v1/push"
REGISTRATION_FILE = "push-relay.json"


class RelayClient:
    """Sends a ``Push`` through the relay; answers as ``ApnsClient`` does, so the push
    center needs nothing else. A transport error is an ``ApnsResult`` with status 0, never
    an exception."""

    def __init__(
        self,
        url: str,
        hub_dir: str | Path,
        http: httpx.AsyncClient,
        bundle_id: str | None = None,
        name: str | None = None,
        retry_delay: float = RETRY_DELAY_SECONDS,
    ) -> None:
        self.url = url.rstrip("/")
        self.file = Path(hub_dir) / REGISTRATION_FILE
        self._http = http
        self.bundle_id = bundle_id
        self.name = name
        self.retry_delay = retry_delay
        self._registered: dict[str, str] | None = self._load()
        self._lock = asyncio.Lock()

    @property
    def topic(self) -> str | None:
        """The app the relay sends to, when the settings name it: the registration route
        then refuses another one. None leaves it to the relay."""
        return self.bundle_id

    def _load(self) -> dict[str, str] | None:
        try:
            saved = json.loads(self.file.read_text())
        except FileNotFoundError:
            return None
        except (OSError, ValueError) as exc:
            log.warning("Hub push relay: %s unreadable (%s), registering again", self.file, exc)
            return None
        if (
            isinstance(saved, dict)
            and saved.get("url") == self.url
            and isinstance(saved.get("hub_id"), str)
            and isinstance(saved.get("secret"), str)
        ):
            return {"hub_id": saved["hub_id"], "secret": saved["secret"]}
        # Another relay's secret means nothing to this one.
        return None

    def _save(self, registered: dict[str, str]) -> None:
        self.file.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.file.with_name(f".{self.file.name}.tmp")
        descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(descriptor, "w") as out:
            json.dump({"url": self.url, **registered}, out)
        os.chmod(temporary, 0o600)
        os.replace(temporary, self.file)

    async def register(self, again: bool = False) -> dict[str, str] | None:
        """The hub's id and secret at the relay, asked once and kept; None while the relay
        does not answer (tried again at the next push)."""
        async with self._lock:
            if self._registered is not None and not again:
                return self._registered
            body: dict[str, Any] = {}
            if self.bundle_id:
                body["bundle_id"] = self.bundle_id
            if self.name:
                body["name"] = self.name
            try:
                answer = await self._http.post(
                    f"{self.url}{REGISTER_PATH}", json=body, timeout=TIMEOUT_SECONDS
                )
            except httpx.HTTPError as exc:
                log.warning(
                    "Hub push relay did not answer the registration: %s", type(exc).__name__
                )
                return None
            try:
                data = answer.json() if answer.is_success else None
            except ValueError:
                data = None
            if (
                not isinstance(data, dict)
                or not isinstance(data.get("hub_id"), str)
                or not isinstance(data.get("secret"), str)
            ):
                log.error("Hub push relay refused the registration: HTTP %s", answer.status_code)
                return None
            registered = {"hub_id": data["hub_id"], "secret": data["secret"]}
            try:
                self._save(registered)
            except OSError as exc:
                log.error("Hub push relay: could not keep the secret in %s: %s", self.file, exc)
            self._registered = registered
            log.info("Hub push relay: registered as %s", registered["hub_id"])
            return registered

    async def send(self, push: Push) -> ApnsResult:
        """Sends one notification. A secret the relay no longer knows registers again once;
        no answer, a 429 or a 5xx is tried once more after ``retry_delay``."""
        registered = await self.register()
        if registered is None:
            return ApnsResult(0, "RelayUnregistered")
        result = await self._post(push, registered)
        if result.status == 401:
            registered = await self.register(again=True)
            if registered is None:
                return ApnsResult(0, "RelayUnregistered")
            result = await self._post(push, registered)
        if result.transient:
            await asyncio.sleep(self.retry_delay)
            result = await self._post(push, registered)
        return result

    async def _post(self, push: Push, registered: dict[str, str]) -> ApnsResult:
        body: dict[str, Any] = {
            "device_token": push.token,
            "environment": push.environment,
            "payload": push.payload,
            "push_type": push.push_type,
            "priority": push.priority,
            "expiration": push.expiration,
        }
        if push.collapse_id:
            body["collapse_id"] = push.collapse_id
        try:
            answer = await self._http.post(
                f"{self.url}{PUSH_PATH}",
                json=body,
                headers={
                    "Authorization": f"Bearer {registered['secret']}",
                    "X-Hub-Id": registered["hub_id"],
                },
                timeout=TIMEOUT_SECONDS,
            )
        except httpx.HTTPError as exc:
            log.warning("Hub push relay did not answer: %s", type(exc).__name__)
            return ApnsResult(0, type(exc).__name__)
        reason = None
        if not answer.is_success:
            try:
                reason = answer.json().get("reason")
            except (ValueError, AttributeError):
                reason = None
        status = 200 if answer.is_success else answer.status_code
        return ApnsResult(status, reason, answer.headers.get("apns-id"))

    async def aclose(self) -> None:
        await self._http.aclose()


def build_relay(
    url: str | None, hub_dir: str | Path, bundle_id: str | None, name: str | None
) -> RelayClient | None:
    """The relay's client when its address is set; None otherwise, so the push routes
    answer 503 and nothing is sent."""
    if not (url and url.strip()):
        log.error("Hub push notifications off: HUB_PUSH=relay needs HUB_PUSH_RELAY_URL")
        return None
    if not url.strip().startswith("https://"):
        log.error("Hub push notifications off: HUB_PUSH_RELAY_URL must be an https address")
        return None
    return RelayClient(
        url.strip(), hub_dir, httpx.AsyncClient(), (bundle_id or "").strip() or None, name
    )
