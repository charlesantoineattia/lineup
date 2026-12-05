# Private bridge: a browser on your own computer, for sites that block servers

| | |
|---|---|
| **What it does** | Lets the agent use a browser running on your own computer, for the few sites whose bot protection refuses the server whatever it does. Only the sites you list. |
| **What you need** | A computer of yours (macOS, Linux or Windows) on the same tailnet as the agent ([setup, step 4](setup.md#4-reaching-the-agent), Tailscale), with Python 3 and Node.js; the agent's `compose/tailscale.yml`, or the agent's host on the tailnet. |
| **Settings** | On the computer: the sites, given to `scripts/private_bridge_setup.sh`. On the server: one `MCP_SERVERS` entry with the bridge's address, its token and `proxy` ([connectors.md](connectors.md)). The wizard does not ask for it. |
| **Check it works** | `bridge_help` and `bridge_read` are in the startup log's tools; ask the agent to look something up on one of the listed sites. |
| **Verified** | Not run from this repository: the bridge and the connector's proxy are tested against a fake MCP server only. The same transport ran for real with a site-specific MCP server in an earlier form of this code. |

## Why

Some sites put a bot check in front of everything (DataDome, Cloudflare's managed
challenge, Akamai...). They often judge the address a visit comes from more than the
browser: a data centre's address is refused, whatever the browser shows. The remote browser
([browser.md](browser.md)) runs on the server, so for those sites it stays blocked, through
a VPN too, while the same site opens at once from your laptop at home.

The private bridge turns that around: the browser runs on your computer, on your home
connection, with a profile of its own, and the agent drives it from the server over your
tailnet.

```
agent (server) ──► tailscale sidecar :1055 ──► your computer :8931 (scripts/private_bridge.py)
                                               ──► an MCP server over stdio ──► a browser there ──► the site
```

## What is in it

- **`scripts/private_bridge.py`**, on your computer (Python's standard library only). It
  runs an MCP server that speaks over stdio and serves it as MCP over HTTP to the agent:
  - on one address only, the computer's tailnet address, never on the home network or the
    internet;
  - to a bearer token only (the setup script writes one, 64 hex characters, mode 600);
  - for the sites you list only: a call whose arguments hold an address on another site
    (`https://elsewhere.example/...`) is refused by the bridge before the browser sees it.
  By default the MCP server is [Playwright's](https://github.com/microsoft/playwright-mcp),
  which drives a browser on the computer with a profile of its own
  (`~/.config/intelligent-home-agent/private-bridge-browser`): its tools open a page,
  read it, click and type. Any other stdio MCP server can take its place after `--`, for
  example one made for a single site that calls the site's own API from inside its page:
  `python3 scripts/private_bridge.py --host 100.64.0.10 --sites shop.example -- npx -y <server>`.
- **`scripts/private_bridge_setup.sh`**, on your computer (macOS and Linux): the token, and
  a service that keeps the bridge running while you are logged in (a LaunchAgent on macOS,
  a systemd user unit on Linux), on the tailnet address it finds. It prints the line to add
  on the server.
- **On the server**, nothing new: the bridge is a [connector](connectors.md). The `proxy`
  field lets the agent reach it through the Tailscale sidecar (`compose/tailscale.yml`
  runs Tailscale in userspace, so the agent's own container can't reach the tailnet
  directly). With Tailscale on the agent's host instead, leave `proxy` out.

## Set it up

On your computer, with Tailscale connected (no exit node), Python 3 and Node.js:

```bash
sh scripts/private_bridge_setup.sh shop.example,example.org
```

The sites are domain names, comma separated; each covers its subdomains. Run it again to
change them; `sh scripts/private_bridge_setup.sh remove` stops it. On Windows, run
`python scripts/private_bridge.py --host <tailnet address> --sites ...` from a Task Scheduler
task started at logon, with the token in `%USERPROFILE%\.config\intelligent-home-agent\private-bridge-token`
or in `PRIVATE_BRIDGE_TOKEN`.

On the server, add the line the script printed to `MCP_SERVERS` in `.env`, with the token
from the file, and restart the agent:

```
MCP_SERVERS=[{"name":"bridge","label":"my computer's browser","url":"http://100.64.0.10:8931/mcp","token":"<64 hex characters>","proxy":"http://tailscale:1055","writes":"confirm"}]
```

The first call opens the browser on your computer. When the site asks you to log in or to
pass a check, do it there, once: the profile keeps the session.

## What the agent may and may not do

The connector's rules hold ([connectors.md](connectors.md#what-the-agent-may-do)):

- what the bridge returns is the site's content, written by others: reading it taints the
  request, so nothing acts on the home or leaves it afterwards without your go;
- what the server doesn't flag read-only (opening a page, a click, typing) waits for your
  yes, one by one, shown whole; with `"writes": "off"` the agent can only use the server's
  read tools;
- the bridge itself refuses any address outside the listed sites, whatever the agent was
  told.

What it does not cover yet:

- **A click can still lead elsewhere.** The bridge checks the addresses the agent sends,
  not where a link on a listed site goes once clicked. List sites you trust.
- **One call at a time, one browser.** The browser is yours to watch while it works; the
  agent and you share it.
- **Your computer must be on, awake and on the tailnet.** When it isn't, the connector says
  the server is unavailable; the agent can then try the remote browser.
- **No dedicated tools yet.** Through the connector, each page opened and each click waits
  for your yes. The next step is tools of their own with the remote browser's rules
  (`browser_open` routed to the bridge for the listed sites, clicks and typing in a row as
  long as the request read nothing but that site, a login link when the site asks) and a
  setting that names the sites on the server too; they are not written.

## If it doesn't work

- `private-bridge: can't listen`: Tailscale isn't connected on the computer; the service
  starts it again every 30 seconds.
- The agent says the server refused the connection (`401`): the token in `MCP_SERVERS` is
  not the one in the computer's token file.
- The agent can't reach it at all: check from the server's sidecar,
  `docker compose exec tailscale tailscale ping <computer>`, and that `proxy` is set.
- Logs: `~/Library/Logs/intelligent-home-agent-private-bridge.log` on macOS,
  `journalctl --user -u intelligent-home-agent-private-bridge` on Linux.
