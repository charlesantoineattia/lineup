"""Passkeys for the web app (docs/hub-api.md §2.6): the web's lock on past positions.

The Apple app shows « Mes positions » behind the device owner's lock (Face ID, Touch ID or
the passcode). A browser has no such lock, so a web device reads the position history only
after a passkey check (WebAuthn, with user verification) on that device, less than
``STEP_UP_LIFETIME`` ago.

- **Enrollment** only in the minutes after pairing (``hub_store.ENROLLMENT_WINDOW``), from
  a code the agent or a trusted native device minted, one passkey per pairing: a stolen web
  session later on cannot add its own passkey. Paired again, a browser enrolls anew.
- **Check**: a fresh challenge per ceremony, bound to the device, single use and short
  lived; the origin and the rpId the browser signed, user verification and the signature
  counter are checked by py_webauthn. A check that passes gives a step-up token (``su_…``),
  sent as ``X-Hub-Step-Up``, good for that device only and for a few minutes.
- **The rpId** is the host name the browser shows, which must be a domain: WebAuthn refuses
  a bare IP address, so a hub reached by IP keeps the history locked on the web.
- A device paired with an untrusted code (minted by a browser, or by a device itself paired
  with one) never reads the history: see ``hub._minter``.

Challenges and step-up tokens live in memory (the agent runs one worker): a restart only
asks for a new check. The passkeys themselves, public keys only, are in ``hub.sqlite``.
"""

from __future__ import annotations

import hashlib
import ipaddress
import json
import logging
import secrets
import time
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any
from urllib.parse import urlsplit

from fastapi import APIRouter, Request, Response

from lineup_agent.hub import (
    ROUTE,
    AppDevice,
    HubError,
    RateLimiter,
    bad_request,
    hub_store,
    invalid,
    no_content,
    not_found,
    read_json,
    respond,
)
from lineup_agent.hub_store import Device, KnownCredential, iso

try:
    import webauthn
    from webauthn.helpers import bytes_to_base64url
    from webauthn.helpers.exceptions import WebAuthnException
    from webauthn.helpers.structs import (
        AuthenticatorSelectionCriteria,
        PublicKeyCredentialDescriptor,
        ResidentKeyRequirement,
        UserVerificationRequirement,
    )
except ImportError:  # the "hub" extra is not installed: passkeys answer 503
    webauthn = None  # type: ignore[assignment]

log = logging.getLogger(__name__)

STEP_UP_HEADER = "X-Hub-Step-Up"
STEP_UP_PREFIX = "su_"
STEP_UP_LIFETIME = 5 * 60.0
CHALLENGE_LIFETIME = 2 * 60.0
# What the browser waits for the person, in milliseconds (under CHALLENGE_LIFETIME).
CEREMONY_TIMEOUT_MS = 60_000
CHECKS_PER_MINUTE = 10
CREDENTIAL_LIMIT = 16 * 1024
REGISTER = "register"
ASSERT = "assert"

router = APIRouter(prefix=ROUTE, include_in_schema=False)


@dataclass(frozen=True, slots=True)
class Challenge:
    challenge: bytes
    rp_id: str
    origin: str
    expires: float


@dataclass(frozen=True, slots=True)
class StepUp:
    device_id: str
    expires: float


class Ceremonies:
    """The live challenges, one per device and ceremony, and the step-up tokens (by their
    hash), in memory."""

    def __init__(self, clock: Callable[[], float] = time.time) -> None:
        self.clock = clock
        self._challenges: dict[tuple[str, str], Challenge] = {}
        self._step_ups: dict[str, StepUp] = {}
        self.checks = RateLimiter(CHECKS_PER_MINUTE, 60.0, clock=clock)

    def _purge(self) -> None:
        now = self.clock()
        for key in [k for k, c in self._challenges.items() if c.expires <= now]:
            del self._challenges[key]
        for key in [k for k, s in self._step_ups.items() if s.expires <= now]:
            del self._step_ups[key]

    def issue(self, device_id: str, purpose: str, rp_id: str, origin: str) -> Challenge:
        """A new challenge, which replaces the device's earlier one for this ceremony."""
        self._purge()
        challenge = Challenge(
            secrets.token_bytes(32), rp_id, origin, self.clock() + CHALLENGE_LIFETIME
        )
        self._challenges[(device_id, purpose)] = challenge
        return challenge

    def take(self, device_id: str, purpose: str) -> Challenge | None:
        """The device's live challenge, spent whatever the answer: a replay finds none."""
        challenge = self._challenges.pop((device_id, purpose), None)
        if challenge is None or challenge.expires <= self.clock():
            return None
        return challenge

    def grant(self, device_id: str) -> tuple[str, float]:
        self._purge()
        token = STEP_UP_PREFIX + secrets.token_urlsafe(32)
        expires = self.clock() + STEP_UP_LIFETIME
        self._step_ups[_digest(token)] = StepUp(device_id, expires)
        return token, expires

    def holds(self, device_id: str, token: str | None) -> bool:
        """The token was granted to this device and has not expired."""
        if not token or not token.startswith(STEP_UP_PREFIX) or len(token) > 100:
            return False
        step_up = self._step_ups.get(_digest(token))
        return (
            step_up is not None
            and secrets.compare_digest(step_up.device_id, device_id)
            and step_up.expires > self.clock()
        )

    def forget(self, device_id: str) -> None:
        self._challenges = {k: c for k, c in self._challenges.items() if k[0] != device_id}
        self._step_ups = {k: s for k, s in self._step_ups.items() if s.device_id != device_id}


def _digest(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def ceremonies(request: Request) -> Ceremonies:
    state = request.app.state
    found = getattr(state, "hub_passkeys", None)
    if found is None:
        found = state.hub_passkeys = Ceremonies()
    return found


# --- Who may read past positions ------------------------------------------------------------


def positions_refusal(request: Request, device: Device) -> HubError | None:
    """Why this device may not read past positions now, or None when it may: a trusted
    native app (its own lock is the device owner's), or a web device with a live step-up
    token."""
    if device.client == "web":
        if ceremonies(request).holds(device.id, request.headers.get(STEP_UP_HEADER)):
            return None
        if hub_store(request).passkeys(device.id):
            return HubError(
                403,
                "passkey_required",
                "The position history needs a passkey check on this browser.",
            )
        return HubError(
            403,
            "no_passkey",
            "This browser has no passkey: the position history stays in the Apple app.",
        )
    if not device.trusted:
        return HubError(
            403,
            "untrusted_pairing",
            "This device was paired with a code from a browser: it never reads the history.",
        )
    return None


def check_positions(request: Request, device: Device) -> None:
    refusal = positions_refusal(request, device)
    if refusal is not None:
        raise refusal


def positions_locked_for(request: Request, device: Device) -> bool:
    """The device may not read the user's positions now (``positions_refusal``)."""
    return positions_refusal(request, device) is not None


async def as_device[T](locked: bool, work: Awaitable[T]) -> T:
    """Runs the work a device's message or tap started (a chat turn): with ``locked``, the
    location tools of every request answered inside it refuse (``ToolContext``)."""
    # Here, not at the top: the tools package imports the location module, which imports
    # this one.
    from lineup_agent.tools.base import positions_locked

    token = positions_locked.set(locked)
    try:
        return await work
    finally:
        positions_locked.reset(token)


# --- The relying party -----------------------------------------------------------------------


def _ip(host: str) -> bool:
    try:
        ipaddress.ip_address(host.strip("[]"))
    except ValueError:
        return False
    return True


def _local(host: str) -> bool:
    return host == "localhost" or host.endswith(".localhost")


def _allowed_hosts(request: Request) -> set[str]:
    hosts = {request.headers.get("host", "").lower()}
    public_url = request.app.state.settings.public_url
    if public_url:
        hosts.add(urlsplit(public_url).netloc.lower())
    return hosts - {""}


def relying_party(request: Request) -> tuple[str, str]:
    """The rpId and the origin of a ceremony: the page's own (``Origin``), which must be
    this hub's address (its Host, or ``PUBLIC_URL``), a domain and https (localhost
    aside)."""
    origin = request.headers.get("origin")
    if not origin:
        raise bad_request("Passkeys are used from a browser, which sends Origin.")
    parts = urlsplit(origin)
    host = (parts.hostname or "").lower()
    if not host or parts.netloc.lower() not in _allowed_hosts(request):
        raise HubError(403, "forbidden", "Origin is not this hub's address.")
    if _ip(host):
        raise HubError(409, "needs_domain", "A passkey needs a domain name, not an IP address.")
    if parts.scheme != "https" and not _local(host):
        raise HubError(409, "needs_https", "A passkey needs the hub over https.")
    return host, f"{parts.scheme}://{parts.netloc.lower()}"


def _status_reason(request: Request) -> str | None:
    if webauthn is None:
        return "unavailable"
    host = (request.url.hostname or "").lower()
    if _ip(host):
        return "needs_domain"
    return None


def _web_only(device: Device) -> None:
    if device.client != "web":
        raise HubError(
            403,
            "forbidden",
            "Passkeys are for the web app; the Apple app uses the device owner's lock.",
        )


def _library() -> None:
    if webauthn is None:
        raise HubError(503, "disabled", "Passkeys need the hub extra (py_webauthn).")


def _options(options: Any) -> dict[str, Any]:
    return json.loads(webauthn.options_to_json(options))


def _instant(moment: float) -> str:
    return iso(datetime.fromtimestamp(moment, UTC))


async def _credential(request: Request) -> tuple[dict[str, Any], dict[str, Any]]:
    body = await read_json(request, CREDENTIAL_LIMIT)
    credential = body.get("credential")
    if not isinstance(credential, dict) or not isinstance(credential.get("id"), str):
        raise invalid("credential", "credential is the browser's PublicKeyCredential as JSON.")
    return body, credential


def _refused(device: Device, what: str, error: Exception) -> HubError:
    log.warning("Hub passkey %s refused for %s: %s", what, device.id, error)
    return invalid("credential", f"The passkey's answer could not be verified ({what}).")


# --- Routes (API §2.6) -----------------------------------------------------------------------


@router.get("/passkeys")
async def list_passkeys(request: Request, _me: AppDevice) -> Response:
    """Every live device's passkeys, for the list in Réglages."""
    return respond(request, {"passkeys": [p.as_json() for p in hub_store(request).passkeys()]})


@router.get("/passkeys/me")
async def my_passkeys(request: Request, me: AppDevice) -> Response:
    store = hub_store(request)
    reason = _status_reason(request)
    open_until = me.passkey_until if store.enrollment_open(me.id) else None
    content = {
        "client": me.client,
        "trusted": me.trusted,
        "available": me.client == "web" and reason is None,
        "reason": reason,
        "rp_id": None if reason else (request.url.hostname or "").lower(),
        "enroll_until": iso(open_until) if open_until else None,
        "passkeys": [p.as_json() for p in store.passkeys(me.id)],
        "step_up": ceremonies(request).holds(me.id, request.headers.get(STEP_UP_HEADER)),
    }
    return respond(request, content)


@router.post("/passkeys/registration-options")
async def registration_options(request: Request, me: AppDevice) -> Response:
    _web_only(me)
    _library()
    store = hub_store(request)
    if not store.enrollment_open(me.id):
        raise HubError(
            409,
            "enrollment_closed",
            "A passkey is enrolled right after pairing only: pair this browser again.",
        )
    rp_id, origin = relying_party(request)
    challenge = ceremonies(request).issue(me.id, REGISTER, rp_id, origin)
    settings = request.app.state.settings
    options = webauthn.generate_registration_options(
        rp_id=rp_id,
        rp_name=f"Lineup · {settings.assistant_name}",
        user_name=me.name,
        user_id=hashlib.sha256(f"lineup:{me.id}".encode()).digest()[:16],
        user_display_name=me.name,
        challenge=challenge.challenge,
        timeout=CEREMONY_TIMEOUT_MS,
        authenticator_selection=AuthenticatorSelectionCriteria(
            resident_key=ResidentKeyRequirement.PREFERRED,
            user_verification=UserVerificationRequirement.REQUIRED,
        ),
        exclude_credentials=[
            PublicKeyCredentialDescriptor(id=webauthn.base64url_to_bytes(p.credential_id))
            for p in store.passkeys(me.id)
        ],
    )
    return respond(
        request, {"options": _options(options), "expires_at": _instant(challenge.expires)}
    )


@router.post("/passkeys")
async def register_passkey(request: Request, me: AppDevice) -> Response:
    _web_only(me)
    _library()
    store = hub_store(request)
    _body, credential = await _credential(request)
    challenge = ceremonies(request).take(me.id, REGISTER)
    if challenge is None:
        raise HubError(409, "challenge_expired", "Ask for new registration options.")
    if not store.enrollment_open(me.id):
        raise HubError(409, "enrollment_closed", "This browser's enrollment window is over.")
    try:
        verified = webauthn.verify_registration_response(
            credential=credential,
            expected_challenge=challenge.challenge,
            expected_rp_id=challenge.rp_id,
            expected_origin=challenge.origin,
            require_user_verification=True,
        )
    except (WebAuthnException, ValueError, KeyError, TypeError) as error:
        raise _refused(me, "registration", error) from None
    try:
        passkey = store.add_passkey(
            me.id,
            bytes_to_base64url(verified.credential_id),
            verified.credential_public_key,
            verified.sign_count,
            challenge.rp_id,
            challenge.origin,
            verified.credential_backed_up,
        )
    except KnownCredential:
        raise invalid("credential", "This passkey is enrolled already.") from None
    if passkey is None:
        raise HubError(409, "enrollment_closed", "This browser's enrollment window is over.")
    log.info("Hub passkey %s enrolled by %s for %s", passkey.id, me.id, challenge.rp_id)
    return respond(request, {"passkey": passkey.as_json()}, 201)


@router.delete("/passkeys/enrollment")
async def skip_enrollment(request: Request, me: AppDevice) -> Response:
    """The person went on without a passkey: the window closes now."""
    hub_store(request).close_enrollment(me.id)
    return no_content()


@router.post("/passkeys/assertion-options")
async def assertion_options(request: Request, me: AppDevice) -> Response:
    _web_only(me)
    _library()
    rp_id, origin = relying_party(request)
    mine = [p for p in hub_store(request).passkeys(me.id) if p.rp_id == rp_id]
    if not mine:
        raise HubError(409, "no_passkey", "This browser has no passkey for this address.")
    challenge = ceremonies(request).issue(me.id, ASSERT, rp_id, origin)
    options = webauthn.generate_authentication_options(
        rp_id=rp_id,
        challenge=challenge.challenge,
        timeout=CEREMONY_TIMEOUT_MS,
        allow_credentials=[
            PublicKeyCredentialDescriptor(id=webauthn.base64url_to_bytes(p.credential_id))
            for p in mine
        ],
        user_verification=UserVerificationRequirement.REQUIRED,
    )
    return respond(
        request, {"options": _options(options), "expires_at": _instant(challenge.expires)}
    )


@router.post("/passkeys/step-up")
async def step_up(request: Request, me: AppDevice) -> Response:
    """A passkey check: its answer to the device's live challenge gives a step-up token."""
    _web_only(me)
    _library()
    found = ceremonies(request)
    wait = found.checks.wait(me.id)
    if wait:
        raise HubError(
            429, "rate_limited", "Too many passkey checks.", headers={"Retry-After": str(wait)}
        )
    store = hub_store(request)
    _body, credential = await _credential(request)
    challenge = found.take(me.id, ASSERT)
    if challenge is None:
        raise HubError(409, "challenge_expired", "Ask for new assertion options.")
    passkey = next(
        (
            p
            for p in store.passkeys(me.id)
            if p.rp_id == challenge.rp_id
            and secrets.compare_digest(p.credential_id, credential["id"])
        ),
        None,
    )
    if passkey is None:
        raise _refused(me, "check", ValueError("not one of this device's passkeys"))
    try:
        verified = webauthn.verify_authentication_response(
            credential=credential,
            expected_challenge=challenge.challenge,
            expected_rp_id=challenge.rp_id,
            expected_origin=challenge.origin,
            credential_public_key=passkey.public_key,
            credential_current_sign_count=passkey.sign_count,
            require_user_verification=True,
        )
    except (WebAuthnException, ValueError, KeyError, TypeError) as error:
        raise _refused(me, "check", error) from None
    store.used_passkey(passkey.id, verified.new_sign_count)
    token, expires = found.grant(me.id)
    log.info("Hub passkey check passed for %s (%s)", me.id, passkey.id)
    return respond(request, {"step_up": token, "expires_at": _instant(expires)})


@router.delete("/passkeys/{passkey_id}")
async def delete_passkey(passkey_id: str, request: Request, me: AppDevice) -> Response:
    store = hub_store(request)
    passkey = store.passkey(passkey_id)
    if passkey is None or not store.delete_passkey(passkey_id):
        raise not_found("No such passkey.")
    ceremonies(request).forget(passkey.device_id)
    log.info("Hub passkey %s of %s deleted by %s", passkey_id, passkey.device_id, me.id)
    return no_content()
