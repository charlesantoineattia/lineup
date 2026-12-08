#!/usr/bin/env python3
"""What root takes from the setup page (deploy/lineup runs it): the page's container runs
as uid 10001 and writes only into its drop folder, which root reads as hostile.

    setup_drop.py apply --drop DIR --address ADDR --out /opt/lineup/.env --marker FILE
    setup_drop.py pair --env /opt/lineup/.env --status DIR
    setup_drop.py code --drop DIR
    setup_drop.py warden --drop D --status D --config D --address-file F   (hostinger.yml)

apply: drop/apply.env is read only when it is a regular file, not a link, with one name,
owned by the page's uid and small; opened with O_NOFOLLOW so that a link made after the
check is not followed either. It is parsed, every key checked against the short list the
page can write and every value against its form, and .env is written by root from what
passed: the Compose files, the address, the image's parts and the agent's API token are
root's own, never the page's. One key or value out of place refuses the whole file. It is
taken once: root's marker (in status/, which the page only reads) refuses any later one,
until the owner reopens setup on the server (lineup setup --reopen).

pair: root mints the app's pairing code with the agent's token, which never reaches the
page, and leaves only the code's link in status/pair.json for the page to show.

warden: the same in a container, for a Compose-only deploy with no root helper
(deploy/hostinger.yml; class Warden).

Standard library only: it runs on the host, before anything is installed.
"""

from __future__ import annotations

import argparse
import ipaddress
import json
import os
import re
import secrets
import shutil
import stat
import sys
import time
import urllib.request
from pathlib import Path

PAGE_UID = 10001
MAX_SIZE = 64 * 1024
# Plain text: no double quote, backslash, "$" (Compose expands it in .env), backtick or
# "#"; an apostrophe ("L'Isle") but not first, where it would open a quoted value.
_TEXT = re.compile(r"[^\x00-\x1f\x7f\"'`\\$#][^\x00-\x1f\x7f\"`\\$#]{0,199}")
_SECRET = re.compile(r"[A-Za-z0-9._~+/=:-]{1,500}")
_URL = re.compile(r"https?://[A-Za-z0-9.-]+(:\d{1,5})?(/[A-Za-z0-9._~/%-]*)?")
_NUMBER = re.compile(r"-?\d{1,3}(\.\d{1,6})?")
PROVIDERS = {
    "anthropic",
    "openai",
    "mistral",
    "gemini",
    "groq",
    "openrouter",
    "ollama",
    "openai-compatible",
}
# Every key the page writes (scripts/setup_web.py, build_env), with the form of its value.
FORMS: dict[str, re.Pattern[str] | set[str]] = {
    "LLM_PROVIDER": PROVIDERS,
    "LLM_API_KEY": _SECRET,
    "LLM_MODEL": re.compile(r"[A-Za-z0-9._:/@+-]{1,120}"),
    "LLM_BASE_URL": _URL,
    "ENGINE": {"subscription", "chatgpt-subscription"},
    "CLAUDE_CODE_OAUTH_TOKEN": _SECRET,
    "SUBSCRIPTION_MODEL": re.compile(r"[A-Za-z0-9._:/@+-]{1,120}"),
    "SUBSCRIPTION_DISPLAYS": re.compile(r"(chat|notification|voice)(,(chat|notification|voice))*"),
    "ASSISTANT_NAME": _TEXT,
    "USER_NAME": _TEXT,
    "LANGUAGE": {"en", "fr"},
    "TIMEZONE": re.compile(r"[A-Za-z0-9_+/-]{1,60}"),
    "HOME_CITY": _TEXT,
    "HOME_COUNTRY": re.compile(r"[A-Z]{2}"),
    "HOME_LATITUDE": _NUMBER,
    "HOME_LONGITUDE": _NUMBER,
    "TELEGRAM_BOT_TOKEN": re.compile(r"\d{1,20}:[A-Za-z0-9_-]{1,100}"),
    "TELEGRAM_CHAT_IDS": re.compile(r"-?\d{1,20}"),
    "HUB_ENABLED": {"true"},
    "HUB_PUSH": {"off"},
    # The groups (lineup_agent.feature_groups): what needs no secret, as it is turned on
    # (or off, for what is on by default); what needs one is only named in WANTED_FEATURES.
    "MEMORY_STORE": {"off"},
    "DREAMS_ENABLED": {"true"},
    "FORESIGHT_ENABLED": {"true"},
    "STANDING_APPROVALS": {"true"},
    "MEMORY_NOTES": {"true"},
    "WHISPER_MODEL": {"small"},
    "SENTINEL": {"true"},
    "DEPARTURE_ON_LEAVING_HOME": {"true"},
    "GUIDES_ENABLED": {"true"},
    "MEALS_ENABLED": {"true"},
    "LOCATION_ENABLED": {"true"},
    "LOCATION_PLACE_NAMES": {"true"},
    "DEPARTURE_CHECK": {"false"},
    "HUB_DEV": {"true"},
    "HUB_SESSIONS": {"true"},
    "HUB_SIGNING": {"true"},
    "WEB_PAGES_ENABLED": {"false"},
    "INVESTIGATIONS_ENABLED": {"true"},
    "WANTED_FEATURES": re.compile(r"[a-z_]{1,30}(,[a-z_]{1,30}){0,59}"),
}
# Written by the page, checked, then set by root itself.
ROOTS_OWN = {
    "COMPOSE_PATH_SEPARATOR": {":"},
    "COMPOSE_FILE": {
        "docker-compose.yml:compose/deploy.yml",
        "docker-compose.yml:compose/deploy.yml:compose/ollama.yml",
    },
    "EXTRAS": {"documents,subscription", "documents,voice", "documents,subscription,voice"},
    "AGENT_DOMAIN": None,  # must be the address root gave
    "PUBLIC_URL": None,
}
AGENT = "http://127.0.0.1:8000"
# The agent's pairing link (lineup_agent.hub.pair_url); "scheme=http" for a server the owner
# chose to reach in plain HTTP on the home network.
PAIR_LINK = r"hub://pair\?host=[A-Za-z0-9.:%\[\]-]+&code=[A-Z0-9-]+(&scheme=http)?"
# After the answers are taken, as the page's own (scripts/setup_web.py, PAIRING_TTL);
# deploy/lineup closes the page at its end (lineup setup-close).
PAIRING_WINDOW = 30 * 60
MAX_CODES = 10
# deploy/hostinger.yml: the page runs as its own uid there, apart from the agent's 10001.
HOSTINGER_PAGE_UID = 10003
# How the server's HTTPS comes (LINEUP_HTTPS in /etc/lineup/lineup.conf, docs/install.md):
# a public certificate for its address (Caddy), a tailnet name and its certificate
# (Tailscale), or none, on the home network only (plain HTTP, the owner's explicit choice).
HTTPS_MODES = {
    "public": [],
    "tailscale": ["compose/deploy-tailscale.yml"],
    "lan-http": ["compose/deploy-http.yml"],
}
# The home network's addresses: plain HTTP is served on these and nowhere else.
HOME_NETWORKS = [
    ipaddress.ip_network(net)
    for net in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16")
]


class Refused(ValueError):
    """The page's file is not taken: why, never with a value."""


def on_home_network(address: str) -> bool:
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return False
    return any(ip in net for net in HOME_NETWORKS)


def read_dropped(path: Path, uid: int = PAGE_UID) -> str:
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | getattr(os, "O_NONBLOCK", 0))
    except FileNotFoundError as error:
        raise Refused(f"{path.name}: not there") from error
    except OSError as error:
        raise Refused(f"{path.name}: not a plain file ({error.strerror})") from error
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode):
            raise Refused(f"{path.name}: not a regular file")
        if info.st_uid != uid:
            raise Refused(f"{path.name}: owned by uid {info.st_uid}, not the page's {uid}")
        if info.st_nlink != 1:
            raise Refused(f"{path.name}: has other names (a hard link)")
        if info.st_size > MAX_SIZE:
            raise Refused(f"{path.name}: too large")
        data = os.read(fd, MAX_SIZE + 1)
    finally:
        os.close(fd)
    try:
        return data.decode()
    except UnicodeDecodeError as error:
        raise Refused(f"{path.name}: not text") from error


def checked(text: str, address: str) -> dict[str, str]:
    """The settings of apply.env, every one checked; Refused at the first one out of place."""
    env: dict[str, str] = {}
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    # Compose and python-dotenv do not split lines alike: a character one of them reads as
    # a line break (\r, \x0b, \x0c, \x1c-\x1e, \x85,  ,  ) could carry a second
    # KEY= past this check. Only "\n" ends a line here, and only when every reader agrees.
    if text.splitlines() != lines:
        raise Refused("a line break other than \\n")
    for number, line in enumerate(lines, 1):
        if not line.isprintable():
            raise Refused(f"line {number}: a character that is not printable")
        if not line.strip() or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        if not sep or not re.fullmatch(r"[A-Z][A-Z0-9_]*", key):
            raise Refused(f"line {number}: not KEY=value")
        if key in env:
            raise Refused(f"{key}: set twice")
        if key == "AGENT_API_TOKEN":
            raise Refused("AGENT_API_TOKEN: made by root, never taken from the page")
        if key in ROOTS_OWN:
            allowed = ROOTS_OWN[key]
            if key == "AGENT_DOMAIN":
                allowed = {address}
            elif key == "PUBLIC_URL":
                allowed = {f"https://{address}"}
            if value not in allowed:
                raise Refused(f"{key}: not a value the page may write")
            env[key] = value
            continue
        form = FORMS.get(key)
        if form is None:
            raise Refused(f"{key}: not a setting the page may write")
        ok = value in form if isinstance(form, set) else bool(form.fullmatch(value))
        if not ok:
            raise Refused(f"{key}: not in the form it must have")
        env[key] = value
    if "LLM_PROVIDER" not in env:
        raise Refused("LLM_PROVIDER: missing")
    # On a ChatGPT plan without an API key, Codex picks the plan's own model.
    plan_alone = env.get("ENGINE") == "chatgpt-subscription" and "LLM_API_KEY" not in env
    if "LLM_MODEL" not in env and not plan_alone:
        raise Refused("LLM_MODEL: missing")
    return env


def check_https(https: str, address: str) -> None:
    """Plain HTTP only on the home network: never for a public address."""
    if https not in HTTPS_MODES:
        raise Refused(f"--https: one of {', '.join(HTTPS_MODES)}")
    if https == "lan-http" and not on_home_network(address):
        raise Refused("plain HTTP is for an address of the home network only")


def render(
    env: dict[str, str], address: str, acme_ca: str | None = None, https: str = "public"
) -> str:
    """.env as root writes it: the page's checked settings, then root's own, the agent's
    API token included, made here."""
    check_https(https, address)
    files = ["docker-compose.yml", "compose/deploy.yml", *HTTPS_MODES[https]]
    if env.get("LLM_PROVIDER") == "ollama" and "LLM_BASE_URL" not in env:
        files.append("compose/ollama.yml")
    scheme = "http" if https == "lan-http" else "https"
    own = {
        "AGENT_API_TOKEN": secrets.token_urlsafe(32),
        "COMPOSE_PATH_SEPARATOR": ":",
        "COMPOSE_FILE": ":".join(files),
        "AGENT_DOMAIN": address,
        "PUBLIC_URL": f"{scheme}://{address}",
    }
    # The image's optional parts, from the checked settings that need them.
    extras = ["documents"]
    if env.get("ENGINE") == "subscription":
        extras.append("subscription")
    if env.get("WHISPER_MODEL"):
        extras.append("voice")
    if len(extras) > 1:
        own["EXTRAS"] = ",".join(extras)
    if acme_ca:
        # Kept from /etc/lineup/lineup.conf, so that Caddy keeps the same CA after setup.
        own["ACME_CA"] = acme_ca
    lines = [
        "# Written by deploy/setup_drop.py from the setup page's answers (docs/install.md).",
        "",
    ]
    lines += [f"{k}={v}" for k, v in env.items() if k not in ROOTS_OWN]
    lines += ["", "# The server's own (deploy/install.sh)"]
    lines += [f"{k}={v}" for k, v in own.items()]
    return "\n".join(lines) + "\n"


def write_root_file(path: Path, text: str, mode: int = 0o600, group: int | None = None) -> None:
    """The mode (and group) from the first byte, through a new file renamed over the old
    one: never through a link someone left at either name."""
    tmp = path.with_name(f".{path.name}.new")
    try:
        tmp.unlink()
    except FileNotFoundError:
        pass
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode)
    if group is not None:
        os.fchown(fd, -1, group)
    os.fchmod(fd, mode)
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.replace(tmp, path)


def configured(env_file: Path) -> bool:
    try:
        return bool(re.search(r"^AGENT_API_TOKEN=.", env_file.read_text(), flags=re.M))
    except OSError:
        return False


def apply(
    drop: Path,
    address: str,
    out: Path,
    marker: Path,
    uid: int,
    acme_ca: str | None,
    *,
    out_group: int | None = None,
    compose_only: bool = False,
    https: str = "public",
) -> None:
    """Takes the page's answers once: refused when they were taken already (the marker)
    or the server is set up (.env with a token). ``out_group``: .env readable by that group
    too (the agent's, when no root starts it); ``compose_only``: nothing that needs another
    container than the published image (deploy/hostinger.yml), which has Claude Code in it
    for the subscription but runs no Ollama next to it."""
    try:
        if os.path.lexists(marker):
            raise Refused("answers already applied once: sudo lineup setup --reopen first")
        if configured(out):
            raise Refused(f"{out} is set up already: sudo lineup setup --reopen first")
        if acme_ca and not _URL.fullmatch(acme_ca):
            raise Refused("--acme-ca: not an https URL")
        env = checked(read_dropped(drop / "apply.env", uid), address)
        if compose_only and env.get("LLM_PROVIDER") == "ollama" and "LLM_BASE_URL" not in env:
            raise Refused("this model needs a server installed by deploy/install.sh")
        if compose_only and env.get("WHISPER_MODEL"):
            raise Refused("voice messages need a server installed by deploy/install.sh")
        mode = 0o600 if out_group is None else 0o640
        write_root_file(out, render(env, address, acme_ca, https), mode, group=out_group)
        write_root_file(marker, time.strftime("%Y-%m-%dT%H:%M:%SZ\n", time.gmtime()), 0o644)
    finally:
        # Taken or refused, never read again.
        try:
            (drop / "apply.env").unlink()
        except (FileNotFoundError, IsADirectoryError, PermissionError):
            pass


def read_env_token(env_file: Path) -> str:
    found = re.search(r"^AGENT_API_TOKEN=(.+)$", env_file.read_text(), flags=re.M)
    if not found:
        raise Refused("no AGENT_API_TOKEN in .env")
    return found.group(1).strip()


def pair(
    env_file: Path,
    status: Path,
    agent: str = AGENT,
    opener=urllib.request.urlopen,
    group: int = PAGE_UID,
    marker: Path | None = None,
    clock=time.time,
) -> None:
    """A fresh pairing code from the agent, with its token from .env; status/pair.json
    gets the link only. Only within PAIRING_WINDOW of the answers being taken (root's
    marker) and MAX_CODES times in all, whatever the page asks."""
    if marker is not None:
        try:
            taken_at = os.lstat(marker).st_mtime
        except FileNotFoundError as error:
            raise Refused("no answers taken: no pairing code") from error
        if clock() - taken_at > PAIRING_WINDOW:
            raise Refused("the pairing window is over: sudo lineup setup --reopen")
        count_file = status / "pair-count"
        try:
            count = int(count_file.read_text().strip() or 0)
        except (FileNotFoundError, ValueError):
            count = 0
        if count >= MAX_CODES:
            raise Refused(f"{MAX_CODES} pairing codes made already: ask the assistant for more")
        write_root_file(count_file, f"{count + 1}\n")
    token = read_env_token(env_file)
    request = urllib.request.Request(  # noqa: S310 (a fixed http URL on this machine)
        f"{agent}/hub/v1/pairing-codes",
        data=json.dumps({"kind": "app"}).encode(),
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
        method="POST",
    )
    try:
        with opener(request, timeout=10) as response:
            minted = json.load(response)
    except (OSError, ValueError) as error:
        raise Refused(f"the agent minted no pairing code ({type(error).__name__})") from error
    link = str(minted.get("pair_url", ""))
    if not re.fullmatch(PAIR_LINK, link):
        raise Refused("the agent's answer is not a pairing link")
    shown = {"link": link, "expires_at": str(minted.get("expires_at", ""))[:40]}
    # Readable by root and the page's group only (status/ is root:10001 0750); deleted
    # when setup is done.
    write_root_file(status / "pair.json", json.dumps(shown), 0o640, group=group)


class Warden:
    """Root's part when no root helper runs: Hostinger's Docker deploy runs only a Compose
    file (deploy/hostinger.yml), so this container, root without the dangerous
    capabilities, does what deploy/lineup does on a server: takes the page's answers once,
    writes the agent's .env with its own token, mints the pairing codes within the window
    and closes setup at its end. The page's drop folder is read as hostile, as there."""

    def __init__(
        self,
        drop: Path,
        status: Path,
        config: Path,
        address: str,
        *,
        agent: str = "http://agent:8000",
        page_uid: int = HOSTINGER_PAGE_UID,
        page_gid: int | None = None,
        agent_gid: int = PAGE_UID,
        opener=urllib.request.urlopen,
        clock=time.time,
        sleep=time.sleep,
        log=None,
    ) -> None:
        self.drop, self.status, self.config = drop, status, config
        self.address = address
        self.agent = agent
        self.page_uid, self.agent_gid = page_uid, agent_gid
        self.page_gid = page_uid if page_gid is None else page_gid
        self.opener, self.clock, self.sleep = opener, clock, sleep
        self.log = log or (lambda text: print(f"setup-warden: {text}", flush=True))
        self.marker = status / "applied"
        self.env = config / ".env"

    def prepare(self) -> None:
        """The three folders, each for whom it is: drop/ the page's alone; status/ root's,
        read by the page's group; config/ root's, read by the agent's group."""
        for path, owner, group, mode in (
            (self.drop, self.page_uid, self.page_gid, 0o700),
            (self.status, 0, self.page_gid, 0o750),
            (self.config, 0, self.agent_gid, 0o750),
        ):
            path.mkdir(parents=True, exist_ok=True)
            if path.is_symlink():
                raise Refused(f"{path}: a link")
            os.chown(path, owner, group)
            os.chmod(path, mode)

    def _say_status(self, stage: str) -> None:
        write_root_file(self.status / "apply-status", stage + "\n", 0o640, group=self.page_gid)

    def _taken(self, name: str) -> bool:
        """Whether the page left this file; it is removed either way, never followed."""
        path = self.drop / name
        if not os.path.lexists(path):
            return False
        if path.is_dir() and not path.is_symlink():
            shutil.rmtree(path, ignore_errors=True)
        else:
            path.unlink(missing_ok=True)
        return True

    def window_over(self) -> bool:
        try:
            return self.clock() - os.lstat(self.marker).st_mtime > PAIRING_WINDOW
        except FileNotFoundError:
            return False

    def healthy(self, tries: int = 120, pause: float = 5) -> bool:
        for _ in range(tries):
            try:
                with self.opener(f"{self.agent}/health", timeout=5) as response:  # noqa: S310
                    if response.status == 200:
                        return True
            except (OSError, ValueError):
                pass
            self.sleep(pause)
        return False

    def _pair(self) -> None:
        pair(
            self.env,
            self.status,
            agent=self.agent,
            opener=self.opener,
            group=self.page_gid,
            marker=self.marker,
            clock=self.clock,
        )

    def close(self, why: str) -> None:
        for entry in list(self.drop.iterdir()) if self.drop.is_dir() else []:
            if entry.is_dir() and not entry.is_symlink():
                shutil.rmtree(entry, ignore_errors=True)
            else:
                entry.unlink(missing_ok=True)
        for name in ("pair.json", "pair-count", "apply-status"):
            (self.status / name).unlink(missing_ok=True)
        write_root_file(self.status / "closed", why + "\n", 0o640, group=self.page_gid)
        self.log(f"setup is closed for good ({why})")

    def tick(self) -> bool:
        """One look at the drop folder; False once setup is over for good."""
        if self.window_over():
            self.close("the pairing window is over")
            return False
        if os.path.lexists(self.drop / "apply.env"):
            if os.path.lexists(self.marker) or configured(self.env):
                self._taken("apply.env")
                self.log("refused: the setup page's answers were applied once already")
            else:
                self._say_status("building")
                try:
                    apply(
                        self.drop,
                        self.address,
                        self.env,
                        self.marker,
                        self.page_uid,
                        None,
                        out_group=self.agent_gid,
                        compose_only=True,
                    )
                except Refused as error:
                    self.log(f"refused: {error}")
                    self._say_status("failed")
                    return True
                self.log("answers taken: the agent starts")
                self._say_status("starting")
                try:
                    if not self.healthy():
                        raise Refused("the agent did not answer")
                    self._pair()
                    self._say_status("ready")
                except Refused as error:
                    self.log(f"failed: {error}")
                    self._say_status("failed")
        if self._taken("pair-seen"):
            (self.status / "pair.json").unlink(missing_ok=True)
        if self._taken("pair-request") and os.path.lexists(self.marker):
            try:
                self._pair()
            except Refused as error:
                self.log(f"refused: {error}")
        if self._taken("done"):
            self.close("setup is done")
            return False
        return True

    def run(self, interval: float = 2) -> int:
        self.prepare()
        if os.path.lexists(self.status / "closed"):
            self.log("setup was closed for good: nothing to do")
            return 0
        self.log("waiting for the setup page's answers")
        while self.tick():
            self.sleep(interval)
        return 0


def read_address(path: Path) -> str:
    address = path.read_text().strip()
    ipv4 = r"(25[0-5]|2[0-4]\d|1?\d?\d)(\.(25[0-5]|2[0-4]\d|1?\d?\d)){3}"
    name = r"([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}"
    if not re.fullmatch(f"{ipv4}|{name}", address):
        raise Refused(f"{path}: not an IPv4 address or a DNS name")
    return address


def tailscale_status(text: str) -> str:
    """``tailscale status --json`` read for deploy/lineup: its state, the server's tailnet
    name, and whether the tailnet gives HTTPS certificates ("yes" or "no")."""
    try:
        status = json.loads(text)
        state = str(status.get("BackendState") or "")
        name = str((status.get("Self") or {}).get("DNSName") or "").rstrip(".").lower()
        certs = bool(status.get("CertDomains"))
    except (ValueError, AttributeError) as error:
        raise Refused("not Tailscale's status") from error
    if not re.fullmatch(r"[A-Za-z]{1,20}", state):
        raise Refused("not Tailscale's status")
    if not re.fullmatch(r"([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+ts\.net", name):
        name = ""
    return f"{state} {name or '-'} {'yes' if certs else 'no'}"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("what", choices=["apply", "code", "pair", "warden", "tailscale-status"])
    parser.add_argument("--config", type=Path, help="warden: the agent's settings folder")
    parser.add_argument("--address-file", type=Path, help="warden: the server's address")
    parser.add_argument("--drop", type=Path)
    parser.add_argument("--address")
    parser.add_argument("--out", type=Path, help="apply: the .env to write")
    parser.add_argument("--marker", type=Path, help="apply: root's mark of answers taken")
    parser.add_argument("--env", type=Path, help="pair: the agent's .env")
    parser.add_argument("--status", type=Path, help="pair: root's folder the page reads")
    parser.add_argument("--uid", type=int, default=PAGE_UID)
    parser.add_argument("--acme-ca", help="root's ACME directory, kept in .env")
    parser.add_argument(
        "--https",
        default="public",
        help="apply: how the server's HTTPS comes (LINEUP_HTTPS): public, tailscale, lan-http",
    )
    args = parser.parse_args(argv)
    try:
        if args.what == "tailscale-status":
            print(tailscale_status(sys.stdin.read(1_000_000)))
            return 0
        if args.what == "code":
            code = read_dropped(args.drop / "setup-code", args.uid).strip()
            if not re.fullmatch(r"[2-9A-Z]{5}(-[2-9A-Z]{5}){2}", code):
                raise Refused("setup-code: not a setup code")
            print(code)
        elif args.what == "warden":
            if not (args.drop and args.status and args.config and args.address_file):
                parser.error("warden needs --drop, --status, --config and --address-file")
            address = read_address(args.address_file)
            return Warden(args.drop, args.status, args.config, address).run()
        elif args.what == "pair":
            if not (args.env and args.status and args.marker):
                parser.error("pair needs --env, --status and --marker")
            pair(args.env, args.status, marker=args.marker)
        else:
            if not (args.drop and args.address and args.out and args.marker):
                parser.error("apply needs --drop, --address, --out and --marker")
            apply(
                args.drop,
                args.address,
                args.out,
                args.marker,
                args.uid,
                args.acme_ca,
                https=args.https,
            )
    except Refused as error:
        print(f"setup_drop: refused: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
