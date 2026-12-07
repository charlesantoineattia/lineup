"""Links to Lineup that open the native app where it is installed and the web app at
``<public_url>/lineup/`` anywhere else, and the apple-app-site-association file that lets
the iPhone and the Mac hand those links to the app (universal links, apple/ARCHITECTURE.md
§7.1).

A deep link of apple/DESIGN.md §3.6 and its universal link are the same path:
``hub://<kind>/<rest>?<query>`` is ``https://<host>/lineup/<kind>/<rest>?<query>``. A pairing
link has no universal form: it changes which server the app trusts, so it stays a
``hub://pair`` link with its confirmation screen, and the native app never takes the web
app's own pairing page.

The file names the app as ``<team id>.<bundle id>``, from ``HUB_APNS_TEAM_ID`` and
``HUB_APNS_BUNDLE_ID``: a Lineup you build and sign yourself, whose ``LINEUP_LINK_HOST`` is
this server. Without both, nothing is served (404).

The published app cannot be associated with your domain: with the setting
``LINEUP_LINK_HOST`` naming a shared link host, the links go through that host instead,
``https://<link host>/h/<this server's host>/<kind>/<rest>`` (link_host.py).
"""

from __future__ import annotations

import json
import re
from typing import Any
from urllib.parse import quote, urlencode

from fastapi import APIRouter, HTTPException, Request, Response, status

from intelligent_home_agent.lineup_web import ROUTE
from intelligent_home_agent.link_host import applinks, on_link_host

SITE_ASSOCIATION_PATHS = (
    "/.well-known/apple-app-site-association",
    "/apple-app-site-association",
)
# What stays in the browser: the web app's own files and its pairing page.
WEB_ONLY = (
    f"{ROUTE}/assets/*",
    f"{ROUTE}/icons/*",
    f"{ROUTE}/sw.js",
    f"{ROUTE}/manifest.webmanifest",
    f"{ROUTE}/index.html",
    f"{ROUTE}/pair",
    f"{ROUTE}/pair/*",
)
# Apple's CDN fetches the file again every few hours anyway.
CACHE_CONTROL = "public, max-age=10800"

_HUB_LINK = re.compile(r"^hub://([a-z]+)(/[^?#\s]*)?(\?[^#\s]*)?$", re.IGNORECASE)
_APP_ID_PART = re.compile(r"^[A-Za-z0-9][A-Za-z0-9.-]*$")

router = APIRouter()


def deep_link(kind: str, *segments: str | int, **query: str | int | None) -> str:
    """``hub://<kind>/<segment>…?<query>``, each segment escaped whole."""
    path = "".join(f"/{quote(str(segment), safe='')}" for segment in segments)
    params = {name: value for name, value in query.items() if value not in (None, "")}
    return f"hub://{kind}{path}" + (f"?{urlencode(params)}" if params else "")


def universal_link(link: str, public_url: str | None, link_host: str | None = None) -> str:
    """The universal link of a ``hub://`` deep link: ``hub://pr/x`` is
    ``https://<host>/lineup/pr/x``, or ``https://<link host>/h/<host>/pr/x`` with a shared
    link host. Raises ValueError for a pairing link or anything else."""
    match = _HUB_LINK.match(link.strip())
    if not match:
        raise ValueError(f"Not a hub:// deep link: {link!r}")
    kind = match[1].lower()
    if kind == "pair":
        raise ValueError("A pairing link has no universal link: it stays hub://pair.")
    own = f"{lineup_root(public_url).rstrip('/')}/{kind}{match[2] or ''}{match[3] or ''}"
    return on_link_host(own, link_host)


def lineup_root(public_url: str | None, link_host: str | None = None) -> str:
    """Lineup itself: its home screen in the native app, the web app elsewhere."""
    return on_link_host(f"{(public_url or '').rstrip('/')}{ROUTE}/", link_host)


def site_association(app_ids: list[str]) -> dict[str, Any]:
    """The applinks of apple-app-site-association: every Lineup path but the web app's own
    files and its pairing page. Apple reads the components in order, so the exclusions
    come first."""
    components: list[dict[str, Any]] = [
        {"/": path, "exclude": True, "comment": "Stays in the web app."} for path in WEB_ONLY
    ]
    components += [
        {"/": ROUTE, "comment": "Lineup's home."},
        {"/": f"{ROUTE}/*", "comment": "A deep link: hub://<kind>/<rest>."},
    ]
    return applinks(app_ids, components)


def app_ids(team_id: str | None, bundle_id: str | None) -> list[str]:
    """``<team>.<bundle id>``, or nothing when either is missing or malformed."""
    team, bundle = (team_id or "").strip(), (bundle_id or "").strip()
    if not (_APP_ID_PART.match(team) and _APP_ID_PART.match(bundle)):
        return []
    return [f"{team}.{bundle}"]


async def _site_association(request: Request) -> Response:
    """No auth and no redirect: Apple's CDN fetches it as it is."""
    settings = request.app.state.settings
    ids = app_ids(settings.hub_apns_team_id, settings.hub_apns_bundle_id)
    if not ids:
        raise HTTPException(status.HTTP_404_NOT_FOUND)
    return Response(
        json.dumps(site_association(ids), separators=(",", ":")),
        media_type="application/json",
        headers={"Cache-Control": CACHE_CONTROL},
    )


for _path in SITE_ASSOCIATION_PATHS:
    router.add_api_route(_path, _site_association, methods=["GET"], include_in_schema=False)
