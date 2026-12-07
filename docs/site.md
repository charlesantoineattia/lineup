# The project's site: lineup-agent.tech

| | |
|---|---|
| **What it does** | A static site in `site/`: the landing page in English and French (the browser's language at `/`, a switch to `/en/` and `/fr/`), the page of a shared link (`/h/<hub host>/<kind>/<rest>`), and the `apple-app-site-association` that hands those links to the published app ([hub.md](hub.md#universal-links)). No cookie, no tracker, nothing loaded from elsewhere. |
| **What you need** | Only whoever publishes the app runs it: a domain whose `A` record points to a server, Docker Compose, and a Traefik already running there with the Docker provider and a certificate resolver. A hub does not run it. |
| **Settings** | `site/site.env` (copied from `site/site.env.example`): `SITE_DOMAIN`, `LINEUP_SITE_APP_IDS`, `LINEUP_SITE_APP_STORE_ID`, `LINEUP_SITE_GITHUB_SPONSORS`, `LINEUP_SITE_BUY_ME_A_COFFEE`, optionally `LINEUP_SITE_REPO_URL`, `LINEUP_SITE_DOCS_URL` and the Traefik names. |
| **Check it works** | `curl -sI https://lineup-agent.tech/.well-known/apple-app-site-association` answers `200` with `content-type: application/json` and no redirect; `https://lineup-agent.tech/h/hub.example.com/meals` shows "Open meals on your hub hub.example.com?"; `https://www.lineup-agent.tech/` redirects to the apex. |
| **Verified** | Built and served by its container on a computer (pages, headers, the association file, the `/h/` page in a browser); `tests/test_site.py` and `site/tests/h.test.js`. Not yet checked by Apple's CDN: that happens once the domain is live and the app's build names it. |

## What it serves

| Path | What |
|---|---|
| `/` | The landing page in the browser's language (French when it comes first, else English), `Vary: Accept-Language`. |
| `/en/`, `/fr/` | The landing page in one language; the language switch links there. |
| `/h/<hub host>/<kind>/<rest>` | The page of a shared link, when the app is not installed. It shows the hub's host and the address it would open, `https://<hub host>/lineup/<kind>/<rest>`, behind a button, and never moves on by itself. Not logged: the hub's host is in the path. |
| `/.well-known/apple-app-site-association`, `/apple-app-site-association` | `application/json`, no redirect: every `/h/*` path for the app ids of `LINEUP_SITE_APP_IDS`, except `/h/*/pair` (a pairing link never opens the app from a link). Not served without an app id. |

The shared link's page reads the link in the browser (`site/src/assets/h.js`), with the same
rules as the agent's `link_host.hub_url`; `tests/fixtures/shared-links.json` holds the cases
both are tested against. It refuses, with no button: a host that is not a plain DNS name (an
IP address, a port, a user or password, a name that is not ASCII, the site's own domain), a
kind that is not plain letters, `pair`, and any path segment with other characters than the
hub's link builders write (`.` and `..` included). The query keeps only `m` and `new` with
their expected values; everything else is dropped. The address it shows is always `https`.

The pages load only their own stylesheet, script and icon. The server sends a strict
Content-Security-Policy (`default-src 'none'`, scripts, styles and images from the site
itself, no frames, no forms), HSTS, `nosniff`, `Referrer-Policy: no-referrer` and a
Permissions-Policy that turns the sensors off.

## Settings

`site/build.py` writes the pages from `site/src/` and these settings (from the environment,
or `--env site/site.env`); a value that could send a visitor anywhere unexpected stops the
build.

| Setting | Default | What |
|---|---|---|
| `SITE_DOMAIN` | `lineup-agent.tech` | The domain; `www.<domain>` redirects to it. |
| `LINEUP_SITE_APP_IDS` | empty | `<team id>.<bundle id>` of the published app, comma-separated. Empty: no association file. |
| `LINEUP_SITE_APP_STORE_ID` | empty | The app's number on the App Store: the App Store button and Safari's app banner. Empty: "coming soon". |
| `LINEUP_SITE_REPO_URL`, `LINEUP_SITE_DOCS_URL` | the project's repository, its `docs` folder | Where GitHub and Docs lead. |
| `LINEUP_SITE_GITHUB_SPONSORS` | `robinalexandre` | The GitHub Sponsors account of the Support button. `off`: no button. |
| `LINEUP_SITE_BUY_ME_A_COFFEE` | `robinalexandre` | The Buy Me a Coffee handle of the second button. `off`: no button. |
| `TRAEFIK_ENTRYPOINT`, `TRAEFIK_CERTRESOLVER`, `TRAEFIK_NETWORK` | `websecure`, `letsencrypt`, `lineup-site_default` | The Traefik in front. The default network suits a Traefik on the host network. |

## Sponsors

The Support section lists the sponsors from one file, `site/src/sponsors.json`, by the
GitHub Sponsors tiers it names (monthly amounts in dollars): from `name` a sponsor's name
is listed, from `logo` their logo, from `featured` a featured place with logo and name.
With no sponsor it says "No sponsors yet: become the first."; with
`LINEUP_SITE_GITHUB_SPONSORS=off` the block is not shown.

```json
{
  "tiers": {"name": 10, "logo": 25, "featured": 100},
  "sponsors": [
    {"name": "Acme", "tier": "featured", "url": "https://acme.example", "logo": "acme.svg"},
    {"name": "Sam", "tier": "name"}
  ]
}
```

A logo is a file in `site/src/sponsors/` (`.svg`, `.png` or `.webp`, lowercase name), served
from the site itself like everything else; a link must be `https://`. A sponsor without a
valid tier, name, link or logo file stops the build. The README's Sponsors section lists the
same people and tiers, and `tests/test_site.py` checks the two agree: add a sponsor to both.

## Deploying it

`site/compose.yml` is a stack of its own (`lineup-site`), not an overlay of the agent's
`docker-compose.yml`. Its one container serves the built pages with nginx as an
unprivileged user, on a read-only file system with `/tmp` in memory, every capability
dropped and `no-new-privileges`; it opens no port, Traefik reaches it.

1. Point the domain's `A` record (and `www`) to the server.
2. On the server, in the folder you keep stacks in:

   ```bash
   git clone https://github.com/robinalexandre/lineup.git lineup-site
   cd lineup-site
   cp site/site.env.example site/site.env      # then fill it in
   docker compose -f site/compose.yml --env-file site/site.env up -d --build
   ```

3. Check it (the table at the top), then turn on the app's side: its build names
   `applinks:<domain>` (`LINEUP_LINK_HOST` in its xcconfig, `LINEUP_UNIVERSAL_LINKS = YES`),
   and each hub that wants its links to open that app sets `LINEUP_LINK_HOST=<domain>`.

To update: `git pull --ff-only` and the same `docker compose … up -d --build`. To try it on
a computer: `python3 site/build.py --out site/public` writes the pages; serving them with
`site/nginx.conf` needs the container (the language and `/h/` routes live there).
