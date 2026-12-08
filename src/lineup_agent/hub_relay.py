"""Push notifications through a relay (``HUB_PUSH=relay``, the default without an APNs key
of your own, docs/hub.md): for the published app, whose APNs key only its publisher holds.
The hub registers once with the relay at its first start
(``POST <relay>/relay/v1/hubs``), keeps the id and secret it gets in
``<HUB_DIR>/push-relay.json`` (mode 600), registers each device token
(``POST <relay>/relay/v1/devices``) and hands it each push (``POST <relay>/relay/v1/push``),
which the relay sends to Apple with its own key.

What the relay sees is kept to what Apple needs: the device token, its environment, and a
payload with a generic text and an opaque ``ref`` (the notification's id), which the app
turns into the real text by asking this hub (``GET /hub/v1/notifications/{n}``). The relay
never sees a title, a body or an item. It adds ``relay_hub`` (this hub's relay id) to every
payload, and the app shows only the pushes whose ``relay_hub`` is its own hub's: the hub
tells it in ``GET /about`` and ``PUT /devices/me/push``.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
from pathlib import Path
from typing import Any

import httpx

from lineup_agent.hub_apns import RETRY_DELAY_SECONDS, TIMEOUT_SECONDS, ApnsResult, Push

log = logging.getLogger(__name__)

RELAY_ROOT = "/relay/v1"
REGISTER_PATH = f"{RELAY_ROOT}/hubs"
DEVICES_PATH = f"{RELAY_ROOT}/devices"
PUSH_PATH = f"{RELAY_ROOT}/push"
REGISTRATION_FILE = "push-relay.json"
DEFAULT_NAME = "Home hub"
NAME_LIMIT = 60
APS_KEYS = frozenset(
    {"alert", "content-available", "badge", "sound", "category", "mutable-content"}
)
REF_LIMIT = 200


def relay_base(url: str) -> str:
    """The relay's host part: ``https://relay.example`` and
    ``https://relay.example/relay/v1`` name the same relay, and the registration kept in
    HUB_DIR stays valid whichever one the settings give."""
    base = url.strip().rstrip("/")
    return base.removesuffix(RELAY_ROOT)


def relay_payload(payload: dict[str, Any]) -> dict[str, Any]:
    """The payload in the relay's fixed set (docs/hub-api.md §11.4): ``aps`` with only the
    keys the relay takes, an alert of a title and a body, and the notification's id as
    ``ref``. A push with neither an alert nor ``content-available`` (a badge only) becomes a
    ``content-available`` one, as the relay asks."""
    aps = {k: v for k, v in payload.get("aps", {}).items() if k in APS_KEYS}
    alert = aps.get("alert")
    if isinstance(alert, dict):
        aps["alert"] = {k: alert[k] for k in ("title", "body") if alert.get(k)}
    if "alert" not in aps:
        aps.pop("sound", None)
        aps.pop("mutable-content", None)
        aps["content-available"] = 1
    out: dict[str, Any] = {"aps": aps}
    ref = payload.get("ref")
    if ref is None and isinstance(payload.get("hub"), dict):
        ref = payload["hub"].get("n")
    if isinstance(ref, str) and 0 < len(ref) <= REF_LIMIT:
        out["ref"] = ref
    return out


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
        self.url = relay_base(url)
        self.file = Path(hub_dir) / REGISTRATION_FILE
        self._http = http
        self.bundle_id = bundle_id
        self.name = ((name or "").strip() or DEFAULT_NAME)[:NAME_LIMIT]
        self.retry_delay = retry_delay
        self._registered: dict[str, str] | None = self._load()
        self._lock = asyncio.Lock()

    @property
    def topic(self) -> str | None:
        """The app the relay sends to, when the settings name it: the registration route
        then refuses another one. None leaves it to the relay."""
        return self.bundle_id

    @property
    def hub_id(self) -> str | None:
        """This hub's id at the relay, once registered: not a secret, the app compares it
        with a push's ``relay_hub``."""
        return self._registered["hub_id"] if self._registered else None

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
            try:
                answer = await self._http.post(
                    f"{self.url}{REGISTER_PATH}", json={"name": self.name}, timeout=TIMEOUT_SECONDS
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
            hub = data.get("hub") if isinstance(data, dict) else None
            if (
                not isinstance(hub, dict)
                or not isinstance(hub.get("id"), str)
                or not isinstance(data.get("secret"), str)
            ):
                log.error("Hub push relay refused the registration: HTTP %s", answer.status_code)
                return None
            registered = {"hub_id": hub["id"], "secret": data["secret"]}
            try:
                self._save(registered)
            except OSError as exc:
                log.error("Hub push relay: could not keep the secret in %s: %s", self.file, exc)
            self._registered = registered
            log.info("Hub push relay: registered as %s", registered["hub_id"])
            return registered

    async def _call(
        self, method: str, path: str, body: dict[str, Any], registered: dict[str, str]
    ) -> httpx.Response | None:
        try:
            return await self._http.request(
                method,
                f"{self.url}{path}",
                json=body,
                headers={"Authorization": f"Bearer {registered['secret']}"},
                timeout=TIMEOUT_SECONDS,
            )
        except httpx.HTTPError as exc:
            log.warning("Hub push relay did not answer: %s", type(exc).__name__)
            return None

    async def add_device(self, token: str) -> bool:
        """Registers a device token with the relay, which pushes only to the tokens a hub
        registered first. A secret the relay no longer knows registers the hub again once."""
        registered = await self.register()
        if registered is None:
            return False
        answer = await self._call("POST", DEVICES_PATH, {"device_token": token}, registered)
        if answer is not None and answer.status_code == 401:
            registered = await self.register(again=True)
            if registered is None:
                return False
            answer = await self._call("POST", DEVICES_PATH, {"device_token": token}, registered)
        if answer is None or not answer.is_success:
            status = answer.status_code if answer is not None else 0
            log.warning("Hub push relay refused a device token: HTTP %s", status)
            return False
        return True

    async def remove_device(self, token: str) -> None:
        """Releases a device token at the relay, so another hub may take it later."""
        if self._registered is None:
            return
        await self._call("DELETE", DEVICES_PATH, {"device_token": token}, self._registered)

    async def send(self, push: Push) -> ApnsResult:
        """Sends one notification. A secret the relay no longer knows registers again once;
        a token the relay does not hold for this hub (``403``) is registered and the push
        tried again; no answer, a 429 or a 5xx is tried once more after ``retry_delay``."""
        registered = await self.register()
        if registered is None:
            return ApnsResult(0, "RelayUnregistered")
        result = await self._post(push, registered)
        if result.status == 401:
            registered = await self.register(again=True)
            if registered is None:
                return ApnsResult(0, "RelayUnregistered")
            result = await self._post(push, registered)
        if result.status == 403 and await self.add_device(push.token):
            registered = self._registered or registered
            result = await self._post(push, registered)
        if result.transient:
            await asyncio.sleep(self.retry_delay)
            result = await self._post(push, registered)
        return result

    async def _post(self, push: Push, registered: dict[str, str]) -> ApnsResult:
        body = {
            "device_token": push.token,
            "environment": push.environment,
            "payload": relay_payload(push.payload),
        }
        answer = await self._call("POST", PUSH_PATH, body, registered)
        if answer is None:
            return ApnsResult(0, "RelayUnreachable")
        try:
            data = answer.json()
        except ValueError:
            data = None
        data = data if isinstance(data, dict) else {}
        if answer.is_success:
            return ApnsResult(200, None, data.get("apns_id"))
        return ApnsResult(answer.status_code, data.get("reason"))

    async def aclose(self) -> None:
        await self._http.aclose()


def build_relay(
    url: str | None, hub_dir: str | Path, bundle_id: str | None, name: str | None
) -> RelayClient | None:
    """The relay's client when its address is set; None otherwise, so the push routes
    answer 503 and nothing is sent."""
    if not (url and url.strip()):
        log.error("Hub push notifications off: HUB_PUSH_RELAY_URL is off")
        return None
    if not url.strip().startswith("https://"):
        log.error("Hub push notifications off: HUB_PUSH_RELAY_URL must be an https address")
        return None
    return RelayClient(
        url.strip(), hub_dir, httpx.AsyncClient(), (bundle_id or "").strip() or None, name
    )
