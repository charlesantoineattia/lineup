"""The hub's optional features (docs/hub-api.md §2.5): one list, ``FEATURES``, read by
``GET /about`` (what the app shows), ``GET /features`` and ``PUT /features/{name}`` (what
the user turns off and on again from the app).

A feature is on when the server is set up for it and the user did not turn it off. Its
setting in ``.env`` is the default; a switch made in the app is kept in
``<HUB_DIR>/features.json`` and wins over it, at startup too. Turning a feature off hides it
from the app and answers its routes ``404``; its data stays where it is, so turning it on
again brings everything back.

A new feature the app checks for adds one ``Feature`` to ``FEATURES``.
"""

from __future__ import annotations

import json
import logging
import os
import re
import tempfile
import threading
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from fastapi import APIRouter, FastAPI, Request, Response
from pydantic import SecretStr

from lineup_agent import feature_groups
from lineup_agent.config import Settings
from lineup_agent.hub import (
    ROUTE,
    AppDevice,
    HubError,
    bad_request,
    invalid,
    not_found,
    read_json,
    respond,
)
from lineup_agent.hub_store import iso
from lineup_agent.i18n import LANGUAGES
from lineup_agent.service_switches import ServiceSwitches

log = logging.getLogger(__name__)

FEATURES_FILE = "features.json"
# Always served while the hub is on: they are not features one can turn off. The overview
# (Today, hub_overview.py) is built from what the features on serve, so it needs no switch.
CORE = frozenset({"devices", "settings", "overview"})


@dataclass(frozen=True)
class Feature:
    """One optional feature of the app.

    - ``name``: its name in ``GET /about`` (``also``: other names it lists there).
    - ``setting``: what turns it on in ``.env``. When it names a boolean setting
      (``MEALS_ENABLED``), the app may turn the feature on as well as off, and the switch
      replaces that setting at startup. Otherwise (``NOTES_REPO``) the app may only hide
      it, and only once the server runs it.
    - ``label``: its name for the user, ``{"en", "fr"}``.
    - ``needs``: what to do on the server when the app cannot turn it on, ``{"en", "fr"}``.
    - ``paths``: its routes under ``/hub/v1``, answered ``404`` while it is off; ``*`` is one
      path segment, and a path also covers what is under it.
    - ``requires``: for a boolean setting, whether the rest of what it needs is set, so the
      app may turn it on without a new secret.
    - ``switch``: false when the app has its own place for it (push, per device), or when
      only the server's ``.env`` may turn it on or off (the hub's handoff signing); the app
      then only sees it, and ``features.json`` never changes it.
    - ``runs``: for a feature of the assistant (dreams, the car): whether it runs with these
      settings; a switch applies at the server's next start. It is in ``GET /about`` only
      when it has a screen (``paths``, the dreams) and its module serves it.
    - ``off``: for such a feature whose setting is not a plain on/off (``CAR_PROVIDER``), the
      settings that turn it off at startup; turned on again, ``.env`` applies.
    - ``service``: where a warden runs the optional services (deploy/hostinger.yml,
      service_switches.py), the one this feature needs: the app's switch asks the warden to
      turn it on or off, and the agent starts again with its settings.
    """

    name: str
    setting: str
    label: dict[str, str]
    needs: dict[str, str]
    paths: tuple[str, ...] = ()
    also: tuple[str, ...] = ()
    requires: Callable[[Settings], bool] | None = None
    switch: bool = True
    runs: Callable[[Settings], bool] | None = None
    off: dict[str, Any] | None = None
    service: str | None = None

    @property
    def in_app(self) -> bool:
        """Shown by the app: listed in ``GET /about`` while it runs."""
        return self.runs is None or bool(self.paths)

    @property
    def field(self) -> str | None:
        """The boolean setting the app's switch replaces, if there is one."""
        field = Settings.model_fields.get(self.setting.lower())
        return self.setting.lower() if field is not None and field.annotation is bool else None

    @property
    def names(self) -> tuple[str, ...]:
        return (self.name, *self.also)

    def text(self, words: dict[str, str], language: str) -> str:
        return words.get(language) or words["en"]


def _wizard(en: str, fr: str) -> dict[str, str]:
    return {
        "en": f"{en}: run the setup wizard on the server (python scripts/setup.py).",
        "fr": f"{fr} : lancez l'assistant de configuration sur le serveur "
        "(python scripts/setup.py).",
    }


def _writable_mail(settings: Settings) -> bool:
    return settings.chat_enabled and any(account.write for account in settings.mail_accounts)


def _mail_watch_ready(settings: Settings) -> bool:
    """What main.build_mail_watch needs besides MAIL_REALTIME: a mailbox and a way to tell."""
    reach = settings.tasks_store != "off" and (settings.chat_enabled or bool(settings.ntfy_url))
    return reach and any(account.realtime for account in settings.mail_accounts)


def _sentinel_ready(settings: Settings) -> bool:
    reach = settings.chat_enabled or bool(settings.ntfy_url)
    watched = (
        settings.nuki_api_token is not None
        or settings.netatmo_refresh_token is not None
        or settings.router_enabled
    )
    return reach and watched


def _memory_notes_ready(settings: Settings) -> bool:
    return bool(settings.notes_repo and settings.github_token) and settings.memory_store != "off"


FEATURES: tuple[Feature, ...] = (
    Feature(
        "push",
        "HUB_PUSH",
        {"en": "Notifications", "fr": "Notifications"},
        _wizard("Needs HUB_PUSH and its keys", "Il faut HUB_PUSH et ses clés"),
        switch=False,
    ),
    Feature(
        "reminders",
        "NOTES_REPO",
        {"en": "Reminders", "fr": "Rappels"},
        _wizard("Needs a notes repository (NOTES_REPO)", "Il faut un dépôt de notes (NOTES_REPO)"),
        paths=("/reminders",),
    ),
    Feature(
        "handoffs",
        "NOTES_REPO",
        {"en": "Handoffs", "fr": "Passations"},
        _wizard("Needs a notes repository (NOTES_REPO)", "Il faut un dépôt de notes (NOTES_REPO)"),
        paths=("/handoffs", "/repos"),
    ),
    Feature(
        "tasks",
        "NOTES_REPO",
        {"en": "Assistant tasks", "fr": "Tâches de l'assistant"},
        _wizard("Needs a notes repository (NOTES_REPO)", "Il faut un dépôt de notes (NOTES_REPO)"),
        paths=("/tasks",),
    ),
    Feature(
        "requests",
        # Served with any chat the assistant answers in (hub_assistant.open_assistant): the
        # app's own (HUB_CHAT, on by default), Telegram or WhatsApp. Not one boolean, so the
        # app's switch hides it and never turns HUB_CHAT off.
        "HUB_CHAT, WAHA_URL or TELEGRAM_BOT_TOKEN",
        {"en": "Requests to the assistant", "fr": "Demandes à l'assistant"},
        _wizard(
            "Needs a chat: the app's (HUB_CHAT), Telegram or WhatsApp",
            "Il faut une discussion : celle de l'app (HUB_CHAT), Telegram ou WhatsApp",
        ),
        paths=("/assistant/requests",),
    ),
    Feature(
        "chat",
        "HUB_CHAT",
        {"en": "Chat with the assistant", "fr": "Discussion avec l'assistant"},
        _wizard("Needs HUB_CHAT", "Il faut HUB_CHAT"),
        paths=("/chat",),
    ),
    Feature(
        "jobs",
        "JOBS_RUNNER",
        {"en": "Coding jobs", "fr": "Tâches de code"},
        _wizard("Needs coding jobs (JOBS_RUNNER)", "Il faut les tâches de code (JOBS_RUNNER)"),
        paths=("/handoffs/*/assistant", "/handoffs/*/scope"),
    ),
    Feature(
        "handoff_signing",
        "HUB_SIGNING",
        {"en": "Handoffs that run by themselves", "fr": "Passations qui se lancent seules"},
        _wizard(
            "Needs a notes repository (NOTES_REPO) and HUB_SIGNING",
            "Il faut un dépôt de notes (NOTES_REPO) et HUB_SIGNING",
        ),
        paths=("/handoffs/*/launch", "/handoff-key"),
        requires=lambda s: bool(s.notes_repo),
        switch=False,
    ),
    Feature(
        "kb",
        "KB_URL",
        {"en": "Knowledge base", "fr": "Base de connaissances"},
        _wizard("Needs KB_URL and KB_TOKEN", "Il faut KB_URL et KB_TOKEN"),
        paths=("/kb",),
        also=("knowledge",),
    ),
    Feature(
        "guides",
        "GUIDES_ENABLED",
        {"en": "Workouts and recipes", "fr": "Séances et recettes"},
        _wizard("Needs GUIDES_ENABLED", "Il faut GUIDES_ENABLED"),
        paths=("/guides", "/logs", "/exercises", "/images"),
    ),
    Feature(
        "meals",
        "MEALS_ENABLED",
        {"en": "Meals", "fr": "Repas"},
        _wizard("Needs MEALS_ENABLED", "Il faut MEALS_ENABLED"),
        paths=("/meals", "/meal-photos"),
    ),
    Feature(
        "location",
        "LOCATION_ENABLED",
        {"en": "Location and places", "fr": "Position et lieux"},
        _wizard("Needs LOCATION_ENABLED", "Il faut LOCATION_ENABLED"),
        paths=("/location",),
    ),
    Feature(
        "sessions",
        "HUB_SESSIONS",
        {"en": "Coding sessions", "fr": "Sessions de code"},
        _wizard("Needs HUB_SESSIONS", "Il faut HUB_SESSIONS"),
        paths=("/sessions",),
    ),
    Feature(
        "dev",
        "HUB_DEV",
        {"en": "Dev activity", "fr": "Activité de dev"},
        _wizard(
            "Needs HUB_DEV, a notes repository (NOTES_REPO) and GITHUB_TOKEN",
            "Il faut HUB_DEV, un dépôt de notes (NOTES_REPO) et GITHUB_TOKEN",
        ),
        paths=("/dev", "/github"),
        requires=lambda s: bool(s.notes_repo and s.github_token),
    ),
    Feature(
        "autonomy",
        "STANDING_APPROVALS",
        {"en": "Standing approvals", "fr": "Accords permanents"},
        _wizard("Needs STANDING_APPROVALS", "Il faut STANDING_APPROVALS"),
        paths=("/autonomy",),
    ),
    Feature(
        "followups",
        "FOLLOW_UPS",
        {"en": "Email follow-ups", "fr": "Relances d'e-mails"},
        _wizard(
            "Needs a mailbox with write access and a chat",
            "Il faut une boîte mail en écriture et une discussion",
        ),
        paths=("/followups",),
        requires=_writable_mail,
    ),
    Feature(
        "sentinel",
        "SENTINEL",
        {"en": "Home sentinel", "fr": "Sentinelle de la maison"},
        _wizard(
            "Needs Netatmo or Nuki and a way to reach you (a chat or ntfy)",
            "Il faut Netatmo ou Nuki et un moyen de vous joindre (une discussion ou ntfy)",
        ),
        paths=("/sentinel",),
        requires=_sentinel_ready,
    ),
    Feature(
        "portrait",
        "MEMORY_STORE or FORESIGHT_ENABLED",
        {"en": "What the assistant knows of you", "fr": "Ce que l'assistant sait de toi"},
        _wizard(
            "Needs the memory (MEMORY_STORE) or foresight (FORESIGHT_ENABLED)",
            "Il faut la mémoire (MEMORY_STORE) ou les prévisions (FORESIGHT_ENABLED)",
        ),
        paths=("/portrait",),
    ),
    # The assistant's own, switched for the next start. The dreams have a screen too
    # (hub_dreams.py), listed in GET /about while they run.
    Feature(
        "dreams",
        "DREAMS_ENABLED",
        {"en": "Night dreams", "fr": "Rêves de la nuit"},
        _wizard("Needs DREAMS_ENABLED", "Il faut DREAMS_ENABLED"),
        paths=("/dreams",),
        runs=lambda s: s.dreams_enabled,
    ),
    Feature(
        "foresight",
        "FORESIGHT_ENABLED",
        {"en": "Foresight and ideas", "fr": "Prévisions et idées"},
        _wizard("Needs the night dreams (DREAMS_ENABLED)", "Il faut les rêves (DREAMS_ENABLED)"),
        requires=lambda s: s.dreams_enabled,
        runs=lambda s: s.foresight_enabled and s.dreams_enabled,
    ),
    Feature(
        "mail_realtime",
        "MAIL_REALTIME",
        {"en": "New mail as it arrives", "fr": "Nouveaux mails en temps réel"},
        _wizard(
            "Needs a mailbox (MAIL_ACCOUNTS) and a way to reach you (a chat or ntfy)",
            "Il faut une boîte mail (MAIL_ACCOUNTS) et un moyen de vous joindre (une "
            "discussion ou ntfy)",
        ),
        requires=_mail_watch_ready,
        runs=lambda s: s.mail_realtime and _mail_watch_ready(s),
    ),
    Feature(
        "memory_notes",
        "MEMORY_NOTES",
        {
            "en": "The assistant's memory on the knowledge map",
            "fr": "La mémoire de l'assistant sur la carte des connaissances",
        },
        _wizard(
            "Needs a notes repository (NOTES_REPO), GITHUB_TOKEN and the memory on",
            "Il faut un dépôt de notes (NOTES_REPO), GITHUB_TOKEN et la mémoire",
        ),
        requires=_memory_notes_ready,
        runs=lambda s: s.memory_notes and _memory_notes_ready(s),
    ),
    Feature(
        "workouts",
        "WITHINGS_CLIENT_ID",
        {"en": "Sport sessions from Withings", "fr": "Séances de sport Withings"},
        _wizard("Needs the Withings login", "Il faut la connexion Withings"),
        runs=lambda s: bool(s.withings_client_id and s.withings_client_secret),
        off={"withings_client_id": None},
    ),
    Feature(
        "investments",
        "TRADE_REPUBLIC_PHONE",
        {"en": "Investments (Trade Republic)", "fr": "Placements (Trade Republic)"},
        _wizard("Needs the Trade Republic login", "Il faut la connexion Trade Republic"),
        runs=lambda s: bool(s.trade_republic_phone and s.trade_republic_pin),
        off={"trade_republic_phone": None},
    ),
    Feature(
        "car",
        "CAR_PROVIDER",
        {"en": "Car", "fr": "Voiture"},
        _wizard("Needs CAR_PROVIDER and the car's login", "Il faut CAR_PROVIDER et la connexion"),
        runs=lambda s: s.car_enabled,
        off={"car_provider": ""},
    ),
    Feature(
        "cameras",
        "CAMERAS_RTSP",
        {"en": "Camera snapshots", "fr": "Photos des caméras"},
        _wizard("Needs CAMERAS_RTSP", "Il faut CAMERAS_RTSP"),
        runs=lambda s: s.cameras_rtsp is not None,
        off={"cameras_rtsp": None},
    ),
    Feature(
        "router",
        "ROUTER_PROVIDER",
        {"en": "Home router (devices on the network)", "fr": "Box (appareils du réseau)"},
        _wizard(
            "Needs ROUTER_PROVIDER and its password", "Il faut ROUTER_PROVIDER et son mot de passe"
        ),
        runs=lambda s: s.router_enabled,
        off={"router_provider": ""},
    ),
    Feature(
        "leaving_home",
        "DEPARTURE_ON_LEAVING_HOME",
        {
            "en": "Check the home when you leave your home zone",
            "fr": "Vérifier la maison quand tu quittes la zone de la maison",
        },
        _wizard(
            "Needs LOCATION_ENABLED and DEPARTURE_CHECK",
            "Il faut LOCATION_ENABLED et DEPARTURE_CHECK",
        ),
        requires=lambda s: s.location_enabled and s.departure_check,
        runs=lambda s: s.departure_on_leaving_home and s.location_enabled and s.departure_check,
    ),
    Feature(
        "leaving_home_wifi",
        "DEPARTURE_WIFI_MINUTES",
        {
            "en": "Check the home when your phone leaves the Wi-Fi",
            "fr": "Vérifier la maison quand ton téléphone quitte le Wi-Fi",
        },
        _wizard(
            "Needs DEPARTURE_WIFI_MINUTES and the router (ROUTER_PROVIDER)",
            "Il faut DEPARTURE_WIFI_MINUTES et la box (ROUTER_PROVIDER)",
        ),
        runs=lambda s: (
            s.departure_wifi_minutes > 0
            and s.router_enabled
            and s.departure_check
            and bool(s.departure_wifi_device.strip() or any(s.router_presence_devices))
        ),
        off={"departure_wifi_minutes": 0},
    ),
    Feature(
        "voice_replies",
        "ELEVENLABS_API_KEY",
        {"en": "Spoken replies", "fr": "Réponses vocales"},
        _wizard("Needs ELEVENLABS_API_KEY", "Il faut ELEVENLABS_API_KEY"),
        runs=lambda s: s.elevenlabs_api_key is not None,
        off={"elevenlabs_api_key": None},
    ),
    Feature(
        "browser",
        "BROWSER_CDP_HOST",
        {"en": "Remote browser", "fr": "Navigateur à distance"},
        _wizard(
            "Needs the browser container (BROWSER_CDP_HOST)",
            "Il faut le navigateur (BROWSER_CDP_HOST)",
        ),
        runs=lambda s: bool(s.browser_cdp_host),
        off={"browser_cdp_host": None},
        service="browser",
    ),
    Feature(
        "whatsapp",
        "WAHA_URL",
        {"en": "WhatsApp", "fr": "WhatsApp"},
        _wizard(
            "Needs the WhatsApp gateway (WAHA_URL)", "Il faut la passerelle WhatsApp (WAHA_URL)"
        ),
        runs=lambda s: bool(s.waha_url and s.waha_api_key),
        off={"waha_url": None},
        service="whatsapp",
    ),
)

BY_NAME: dict[str, Feature] = {feature.name: feature for feature in FEATURES}
_OWNER: dict[str, Feature] = {name: feature for feature in FEATURES for name in feature.names}


def _pattern(paths: Iterable[str]) -> re.Pattern[str] | None:
    parts = [re.escape(path).replace(r"\*", "[^/]+") for path in paths]
    return re.compile(f"(?:{'|'.join(parts)})(?:/.*)?") if parts else None


_PATHS = [(feature, _pattern(feature.paths)) for feature in FEATURES if feature.paths]


def feature_of(path: str) -> Feature | None:
    """The feature a hub path (``/meals/…``, without ``/hub/v1``) belongs to. A feature
    whose paths sit under another's (a coding job's handoff) is checked first."""
    found = [f for f, pattern in _PATHS if pattern is not None and pattern.fullmatch(path)]
    return max(found, key=lambda f: max(len(p) for p in f.paths), default=None)


# --- The user's choices ------------------------------------------------------------------


def _read_choices(path: Path) -> dict[str, bool]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as exc:
        log.warning("Hub features %s unreadable (%s): using the settings", path, exc)
        return {}
    if not isinstance(data, dict):
        log.warning("Hub features %s holds no object: using the settings", path)
        return {}
    return {k: v for k, v in data.items() if k in BY_NAME and isinstance(v, bool)}


def with_choices(settings: Settings) -> Settings:
    """``settings`` with the boolean settings the app switched replaced by its choice, and
    the ``off`` settings of an assistant's feature turned off: what the server starts with.
    Without the hub, nothing changes."""
    if not settings.hub_enabled:
        return settings
    choices = _read_choices(Path(settings.hub_path) / FEATURES_FILE)
    update: dict[str, Any] = {}
    for name, on in choices.items():
        feature = BY_NAME[name]
        if not feature.switch or (feature.service and settings.service_switches_dir):
            # A service the warden runs: its settings in .env are already the switch's.
            continue
        if feature.field is not None:
            if getattr(settings, feature.field) != on:
                update[feature.field] = on
        elif not on and feature.off:
            update.update(feature.off)
    if update:
        log.info("Hub features switched in the app: %s", ", ".join(sorted(update)))
    return settings.model_copy(update=update) if update else settings


class FeatureSwitches:
    """The user's switches, shared by every device, kept in ``features.json`` (written
    atomically, mode 600): a feature named there takes that choice, the others their
    setting.

    ``defaults`` are the boolean settings as ``.env`` says (before ``with_choices``),
    ``started`` the features the server set up at startup, and ``live`` what may start or
    stop a feature while the server runs (``name -> (on) -> bool``, true when nothing is
    left for a restart)."""

    def __init__(
        self,
        path: Path,
        env: Settings,
        *,
        now: Callable[[], datetime] | None = None,
    ) -> None:
        self.path = path
        self.env = env
        self.now = now or (lambda: datetime.now(UTC))
        self.live: dict[str, Callable[[bool], bool]] = {}
        self.pending: set[str] = set()
        self._lock = threading.Lock()
        self._choices = _read_choices(path)

    def choice(self, name: str) -> bool | None:
        with self._lock:
            return self._choices.get(name)

    def default(self, feature: Feature) -> bool:
        """On or off as ``.env`` says. A feature without a boolean setting is on once the
        server is set up for it."""
        if feature.field:
            return getattr(self.env, feature.field)
        return feature.runs(self.env) if feature.runs else True

    def wanted(self, feature: Feature) -> bool:
        choice = self.choice(feature.name) if feature.switch else None
        return self.default(feature) if choice is None else choice

    def set(self, name: str, on: bool, by: str) -> None:
        with self._lock:
            choices = {**self._choices, name: on}
            content: dict[str, Any] = dict(sorted(choices.items()))
            content.update({"updated_at": iso(self.now()), "updated_by": by})
            self.path.parent.mkdir(parents=True, exist_ok=True)
            handle, temporary = tempfile.mkstemp(dir=self.path.parent, prefix=".features-")
            try:
                with os.fdopen(handle, "w", encoding="utf-8") as file:
                    json.dump(content, file, ensure_ascii=False, indent=2)
                    file.write("\n")
                    file.flush()
                    os.fsync(file.fileno())
                os.replace(temporary, self.path)
            except BaseException:
                Path(temporary).unlink(missing_ok=True)
                raise
            self._choices = choices


def switches(app: FastAPI) -> FeatureSwitches | None:
    return getattr(app.state, "hub_switches", None)


def open_features(app: FastAPI, env: Settings) -> FeatureSwitches:
    """The switches, once the hub is open; ``env`` is the settings before ``with_choices``."""
    app.state.hub_switches = FeatureSwitches(Path(env.hub_path) / FEATURES_FILE, env)
    return app.state.hub_switches


def _running(app: FastAPI) -> set[str]:
    """What the feature modules say they serve now (``app.state.hub_features``)."""
    return set(getattr(app.state, "hub_features", set()))


class _State:
    """Where one feature stands, for ``GET /features`` and the routes' gate."""

    def __init__(self, app: FastAPI, feature: Feature) -> None:
        held = switches(app)
        settings: Settings | None = getattr(app.state, "settings", None)
        self.wanted = held.wanted(feature) if held else True
        gates: ServiceSwitches | None = getattr(app.state, "service_switches", None)
        if feature.service is not None and gates is not None:
            self._service(feature, feature.service, gates, held, settings)
            return
        if feature.runs is not None:
            self._assistant_only(feature, held, settings)
            return
        running = feature.name in _running(app)
        if feature.field is None:
            # Only hidden by the app: ready once the server runs it.
            self.ready = running
        else:
            started_on = settings is not None and bool(getattr(settings, feature.field))
            env = held.env if held else settings
            requires = feature.requires(env) if feature.requires and env else True
            # On at startup and still not running: something else it needs is missing.
            self.ready = running or (requires and not started_on)
        self.on = self.wanted and self.ready
        self.served = self.on and running
        self.restart_needed = feature.name in (held.pending if held else set()) or (
            self.on and not running
        )
        self.switchable = feature.switch and self.ready

    def _service(
        self,
        feature: Feature,
        service: str,
        gates: ServiceSwitches,
        held: FeatureSwitches | None,
        settings: Settings | None,
    ) -> None:
        """A feature whose service the warden runs: on as the warden says (or as just
        asked, until the agent starts again with it), served as this start's settings say."""
        asked = held.choice(feature.name) if held and feature.name in held.pending else None
        self.ready = gates.available(service)
        self.on = self.ready and (gates.is_on(service) if asked is None else asked)
        self.wanted = self.on
        self.served = settings is not None and feature.runs is not None and feature.runs(settings)
        self.restart_needed = asked is not None or self.on != self.served
        self.switchable = self.ready

    def _assistant_only(
        self, feature: Feature, held: FeatureSwitches | None, settings: Settings | None
    ) -> None:
        """A feature of the assistant alone: it runs as the settings it started with say,
        and a switch waits for the next start."""
        assert feature.runs is not None
        env = held.env if held else settings
        running = settings is not None and feature.runs(settings)
        if feature.field is not None:
            self.ready = env is not None and (feature.requires(env) if feature.requires else True)
        else:
            # Only turned off from the app: on again is what .env sets up.
            self.ready = env is not None and feature.runs(env)
        self.on = self.wanted and self.ready
        self.served = running
        self.restart_needed = self.on != running
        self.switchable = feature.switch and self.ready


def is_off(app: FastAPI, feature: Feature) -> bool:
    return not _State(app, feature).on


def listed(app: FastAPI) -> set[str]:
    """What ``GET /about`` lists: the core, and every feature running that is not off. A
    name no feature claims is listed as it runs."""
    names = set(CORE)
    for name in _running(app):
        owner = _OWNER.get(name)
        if owner is None or not is_off(app, owner):
            names.add(name)
    return names


def gate(request: Request, path: str) -> None:
    """Raises ``404`` for a route of a feature that is off (``path`` without ``/hub/v1``)."""
    feature = feature_of(path)
    if feature is not None and switches(request.app) is not None and is_off(request.app, feature):
        raise not_found(f"{feature.label['en']} is turned off on this hub.")


# --- Routes ------------------------------------------------------------------------------

router = APIRouter(prefix=ROUTE, include_in_schema=False)


def _language(request: Request) -> str:
    """``?lang=``, else the first of the caller's ``Accept-Language`` the server speaks,
    else its own."""
    asked = request.query_params.get("lang", "").strip().lower()
    if asked in LANGUAGES:
        return asked
    for part in request.headers.get("accept-language", "").split(","):
        tag = part.split(";")[0].strip().lower()[:2]
        if tag in LANGUAGES:
            return tag
    return request.app.state.settings.language


def _as_json(app: FastAPI, feature: Feature, language: str) -> dict[str, Any]:
    state = _State(app, feature)
    held = switches(app)
    return {
        "name": feature.name,
        "label": feature.text(feature.label, language),
        "setting": feature.setting,
        "on": state.on,
        "default": held.default(feature) if held else True,
        "served": state.served,
        "switchable": state.switchable,
        "missing": None if state.ready else feature.text(feature.needs, language),
        "restart_needed": state.restart_needed,
    }


def _held(request: Request) -> FeatureSwitches:
    held = switches(request.app)
    if held is None:
        raise not_found("The hub is off on this server (HUB_ENABLED).")
    return held


@router.get("/features")
async def list_features(request: Request, me: AppDevice) -> Response:
    _held(request)
    language = _language(request)
    features = [_as_json(request.app, feature, language) for feature in FEATURES]
    return respond(request, {"features": features})


def _setting(settings: Settings) -> Callable[[str], object]:
    def value(name: str) -> object:
        found = getattr(settings, name.lower(), None)
        return found.get_secret_value() if isinstance(found, SecretStr) else found

    return value


@router.get("/to-connect")
async def to_connect(request: Request, me: AppDevice) -> Response:
    """What the user chose at setup that still needs an account, a key or a login
    (``WANTED_FEATURES``, docs/hub-api.md §2.6), read against ``.env`` as the server
    started: a feature the app turned off is not one to connect again."""
    held = switches(request.app)
    settings = held.env if held else request.app.state.settings
    language = _language(request)
    items = []
    for item in feature_groups.still_to_connect(settings.wanted_features, _setting(settings)):
        group = feature_groups.GROUP_OF[item.key]
        items.append(
            {
                "key": item.key,
                "label": item.label.get(language) or item.label["en"],
                "group": group.key,
                "group_label": group.label.get(language) or group.label["en"],
                "wizard": item.wizard,
                "doc": item.doc,
            }
        )
    return respond(request, {"count": len(items), "items": items})


@router.put("/features/{name}")
async def switch_feature(name: str, request: Request, me: AppDevice) -> Response:
    """Turns a feature on or off for every device. Off hides it at once and keeps its data;
    on starts it at once where it can, else at the server's next start
    (``restart_needed``)."""
    held = _held(request)
    feature = BY_NAME.get(name)
    if feature is None:
        raise not_found("No such feature.")
    body = await read_json(request)
    on = body.get("on")
    if not isinstance(on, bool):
        raise invalid("on", "on must be true or false.")
    state = _State(request.app, feature)
    if not feature.switch:
        where = f"on the server ({feature.setting})" if feature.field else "on each device"
        raise bad_request(f"{feature.label['en']} is set {where}, not here.")
    if not state.ready:
        raise HubError(
            409,
            "not_set_up",
            feature.text(feature.needs, "en"),
            extra={"missing": feature.text(feature.needs, _language(request))},
        )
    before = state.on
    held.set(name, on, me.id)
    held.pending.discard(name)
    started = feature.name in _running(request.app)
    gates: ServiceSwitches | None = getattr(request.app.state, "service_switches", None)
    if feature.service is not None and gates is not None:
        # The warden turns the service on or off and writes its settings; the agent then
        # starts again with them (service_switches.watch_settings).
        if before != on or gates.is_on(feature.service) != on:
            gates.ask(feature.service, on)
            held.pending.add(name)
    elif feature.field is not None and (live := held.live.get(name)) is not None:
        if not live(on):
            held.pending.add(name)
    elif feature.field is not None and started and not on:
        # Hidden now; what the assistant does with it (its tools, its watch) stops at the
        # next start.
        held.pending.add(name)
    if before != on:
        log.info("Hub feature %s turned %s by %s", name, "on" if on else "off", me.id)
        if (push := getattr(request.app.state, "hub_push", None)) is not None:
            # The other devices read GET /about again.
            push.refresh_devices({"features"}, [])
    return respond(request, {"feature": _as_json(request.app, feature, _language(request))})
