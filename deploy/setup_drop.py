#!/usr/bin/env python3
"""What root takes from the setup page (deploy/lineup runs it): the page's container runs
as uid 10001 and writes only into its drop folder, which root reads as hostile.

    setup_drop.py apply --drop DIR --address ADDR --out /opt/lineup/.env --marker FILE
    setup_drop.py pair --env /opt/lineup/.env --status DIR
    setup_drop.py code --drop DIR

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

Standard library only: it runs on the host, before anything is installed.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import secrets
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
    "ENGINE": {"subscription"},
    "CLAUDE_CODE_OAUTH_TOKEN": _SECRET,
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
    "GUIDES_ENABLED": {"true"},
    "MEALS_ENABLED": {"true"},
    "LOCATION_ENABLED": {"true"},
}
# Written by the page, checked, then set by root itself.
ROOTS_OWN = {
    "COMPOSE_PATH_SEPARATOR": {":"},
    "COMPOSE_FILE": {
        "docker-compose.yml:compose/deploy.yml",
        "docker-compose.yml:compose/deploy.yml:compose/ollama.yml",
    },
    "EXTRAS": {"documents,subscription"},
    "AGENT_DOMAIN": None,  # must be the address root gave
    "PUBLIC_URL": None,
}
AGENT = "http://127.0.0.1:8000"
# After the answers are taken, as the page's own (scripts/setup_web.py, PAIRING_TTL);
# deploy/lineup closes the page at its end (lineup setup-close).
PAIRING_WINDOW = 30 * 60
MAX_CODES = 10


class Refused(ValueError):
    """The page's file is not taken: why, never with a value."""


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
    for key in ("LLM_PROVIDER", "LLM_MODEL"):
        if key not in env:
            raise Refused(f"{key}: missing")
    return env


def render(env: dict[str, str], address: str, acme_ca: str | None = None) -> str:
    """.env as root writes it: the page's checked settings, then root's own, the agent's
    API token included, made here."""
    files = ["docker-compose.yml", "compose/deploy.yml"]
    if env.get("LLM_PROVIDER") == "ollama" and "LLM_BASE_URL" not in env:
        files.append("compose/ollama.yml")
    own = {
        "AGENT_API_TOKEN": secrets.token_urlsafe(32),
        "COMPOSE_PATH_SEPARATOR": ":",
        "COMPOSE_FILE": ":".join(files),
        "AGENT_DOMAIN": address,
        "PUBLIC_URL": f"https://{address}",
    }
    if env.get("ENGINE") == "subscription":
        own["EXTRAS"] = "documents,subscription"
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


def apply(drop: Path, address: str, out: Path, marker: Path, uid: int, acme_ca: str | None) -> None:
    """Takes the page's answers once: refused when they were taken already (the marker)
    or the server is set up (.env with a token)."""
    try:
        if os.path.lexists(marker):
            raise Refused("answers already applied once: sudo lineup setup --reopen first")
        if configured(out):
            raise Refused(f"{out} is set up already: sudo lineup setup --reopen first")
        if acme_ca and not _URL.fullmatch(acme_ca):
            raise Refused("--acme-ca: not an https URL")
        env = checked(read_dropped(drop / "apply.env", uid), address)
        write_root_file(out, render(env, address, acme_ca))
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
    if not re.fullmatch(r"hub://pair\?host=[A-Za-z0-9.:%\[\]-]+&code=[A-Z0-9-]+", link):
        raise Refused("the agent's answer is not a pairing link")
    shown = {"link": link, "expires_at": str(minted.get("expires_at", ""))[:40]}
    # Readable by root and the page's group only (status/ is root:10001 0750); deleted
    # when setup is done.
    write_root_file(status / "pair.json", json.dumps(shown), 0o640, group=group)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("what", choices=["apply", "code", "pair"])
    parser.add_argument("--drop", type=Path)
    parser.add_argument("--address")
    parser.add_argument("--out", type=Path, help="apply: the .env to write")
    parser.add_argument("--marker", type=Path, help="apply: root's mark of answers taken")
    parser.add_argument("--env", type=Path, help="pair: the agent's .env")
    parser.add_argument("--status", type=Path, help="pair: root's folder the page reads")
    parser.add_argument("--uid", type=int, default=PAGE_UID)
    parser.add_argument("--acme-ca", help="root's ACME directory, kept in .env")
    args = parser.parse_args(argv)
    try:
        if args.what == "code":
            code = read_dropped(args.drop / "setup-code", args.uid).strip()
            if not re.fullmatch(r"[2-9A-Z]{5}(-[2-9A-Z]{5}){2}", code):
                raise Refused("setup-code: not a setup code")
            print(code)
        elif args.what == "pair":
            if not (args.env and args.status and args.marker):
                parser.error("pair needs --env, --status and --marker")
            pair(args.env, args.status, marker=args.marker)
        else:
            if not (args.drop and args.address and args.out and args.marker):
                parser.error("apply needs --drop, --address, --out and --marker")
            apply(args.drop, args.address, args.out, args.marker, args.uid, args.acme_ca)
    except Refused as error:
        print(f"setup_drop: refused: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
