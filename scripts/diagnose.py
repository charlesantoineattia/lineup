#!/usr/bin/env python3
"""A diagnostic to share when Lineup is stuck on a server (docs/install.md, "When it is
stuck"): what runs, how it is set up and what its logs say, with no secret in it.

    sudo lineup diagnose                     # on the server: writes the file, says where
    python3 scripts/diagnose.py --env .env --logs-from-compose > diagnostic.txt

Secret-free by construction, not by luck:
- settings: every name, but a value only for the short list of settings that are a
  choice (a provider, a model, on or off); everything else is "(set)";
- logs: only the lines that say how it runs (errors and warnings, what is on and off, the
  start), never what it read or was told; each line then loses every value of .env,
  whatever looks like a secret (lineup_agent.redaction), e-mail and IP addresses, URLs'
  queries and anything in quotes.
It is plain text: read it before you send it.

Standard library only, like scripts/setup.py: it runs on the host and in the setup
page's container.
"""

from __future__ import annotations

import argparse
import ast
import ipaddress
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import time
from collections.abc import Iterable
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src"))

try:
    from lineup_agent.redaction import redact as _redact
except ImportError:  # pragma: no cover - the copy of the code is always next to it
    _redact = None

# Settings whose value is a choice, never a secret or something personal.
SHOWN = {
    "LLM_PROVIDER",
    "LLM_MODEL",
    "ENGINE",
    "SUBSCRIPTION_DISPLAYS",
    "LANGUAGE",
    "EXTRAS",
    "COMPOSE_FILE",
    "COMPOSE_PATH_SEPARATOR",
    "HUB_PUSH",
    "WEB_SEARCH_BACKEND",
    "BRIEF_SECTIONS",
    "WEATHER_DETAIL",
    "MEMORY_STORE",
    "TASKS_STORE",
    "JOBS_RUNNER",
    "TS_SERVE",
    "WHISPER_MODEL",
}
_BOOL = re.compile(r"(?i)true|false|on|off|yes|no|\d{1,3}")
# The log lines kept: how it runs, never what it read or was told.
_KEPT = re.compile(
    r"\b(WARNING|ERROR|CRITICAL|Traceback|Error\b|Exception\b)"
    r"|\b(tools|on|off|hub chat): "
    r"|Application startup|Uvicorn running|Started server process|Waiting for application"
    r"|^\s+File \"|^\w+(\.\w+)*(Error|Exception):"
    r"|^setup: |^lineup: |\b(Built|Started|Created|Running|Exited|Healthy|healthy|unhealthy)\b"
    r"|certificate obtained|obtaining certificate|could not get certificate|acme"
)
_EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
_IPV4 = re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b")
# Anything shaped like an IPv6 address, glued to other text or not, with a ":port" or a
# "%zone": all go (_ipv6) but a clock time (17:44:20,968), which looks the same.
_IPV6 = re.compile(r"[0-9A-Fa-f]{0,4}(?::[0-9A-Fa-f]{0,4}){2,8}(?:%[0-9A-Za-z_.-]+)?")
_CLOCK = re.compile(r"\d{1,2}:\d{2}(?::\d{2})?(?:[,.]\d+)?")
_MAC = re.compile(r"\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b")
_QUOTED = re.compile(r"\"[^\"\n]*\"|'[^'\n]*'|«[^»\n]*»|“[^”\n]*”")
_QUERY = re.compile(r"(https?://[^\s?#]+)[?#]\S*")
_LONG = re.compile(r"\b[A-Za-z0-9_\-+/=.]{24,}\b")
_PAIRING = re.compile(r"\b[2-9A-Z]{5}-?[2-9A-Z]{5}(?:-[2-9A-Z]{5})?\b")
MAX_LINES = 200
# What a Caddy certificate line keeps (caddy_line): what failed, for what, and when again.
_CADDY_FIELDS = (
    "level",
    "logger",
    "msg",
    "identifier",
    "issuer",
    "error",
    "attempt",
    "retrying_in",
)


def read_env(path: Path) -> dict[str, str]:
    env: dict[str, str] = {}
    try:
        text = path.read_text()
    except OSError:
        return env
    # Split as Compose does, on "\n" only (scripts/setup.py, env_lines).
    for line in text.split("\n"):
        if found := re.match(r"([A-Za-z_][A-Za-z0-9_]*)=(.*)", line.removesuffix("\r")):
            env[found.group(1)] = found.group(2).strip()
    return env


def _shown(key: str, value: str) -> str:
    if not value:
        return "(empty)"
    if (key in SHOWN and len(value) < 200) or _BOOL.fullmatch(value):
        return value
    return "(set)"


def settings_lines(env: dict[str, str]) -> list[str]:
    return [f"{key} = {_shown(key, env[key])}" for key in sorted(env)]


def feature_settings(source: Path | None = None) -> dict[str, str]:
    """Each hub feature and the setting that turns it on, in the app's order, read from
    src/lineup_agent/hub_features.py without importing it (that needs the agent's packages)."""
    try:
        tree = ast.parse((source or ROOT / "src" / "lineup_agent" / "hub_features.py").read_text())
    except (OSError, SyntaxError, ValueError):
        return {}
    found: dict[str, str] = {}
    for node in ast.walk(tree):
        if not (isinstance(node, ast.Call) and getattr(node.func, "id", None) == "Feature"):
            continue
        values = [arg.value for arg in node.args[:2] if isinstance(arg, ast.Constant)]
        if len(values) == 2 and all(isinstance(value, str) for value in values):
            found[values[0]] = values[1]
    return found


def features_lines(
    env: dict[str, str],
    switches: dict[str, bool] | None,
    served: list[str] | None,
    settings: dict[str, str],
) -> list[str]:
    """What the app's switches (HUB_DIR/features.json) change over .env, feature by feature,
    and what the agent serves now. A switch wins over .env at every start."""
    lines = [
        "served now (GET /hub/v1/about): "
        + (", ".join(served) if served is not None else "(the agent did not answer)"),
        "app switches (features.json): "
        + (
            "(not read: the agent did not answer)"
            if switches is None
            else f"{len(switches)}, they win over .env"
            if switches
            else "none made"
        ),
    ]
    by_default = []
    for name, setting in settings.items():
        keys = [key for key in re.split(r",\s*|\s+or\s+", setting) if key]
        in_env = ", ".join(f"{key} = {_shown(key, env[key])}" for key in keys if key in env)
        if switches and name in switches:
            state = "on" if switches[name] else "off"
            lines.append(f"{name}: {state}, from features.json; .env: {in_env or 'not set'}")
        elif in_env:
            lines.append(f"{name}: from .env ({in_env})")
        else:
            by_default.append(name)
    for name in sorted(set(switches or {}) - set(settings)):
        lines.append(f"{name}: {'on' if switches[name] else 'off'}, from features.json (unknown)")
    if by_default:
        lines.append("left to the defaults: " + ", ".join(by_default))
    return lines


def secret_values(env: dict[str, str]) -> list[str]:
    """Every value of .env worth hiding wherever it shows up, longest first; for JSON
    values (mailboxes) the strings inside too."""
    found: set[str] = set()
    for key, value in env.items():
        if key in SHOWN or _BOOL.fullmatch(value or ""):
            continue
        if len(value) >= 4:
            found.add(value)
        try:
            data = json.loads(value)
        except ValueError:
            continue
        stack = [data]
        while stack:
            item = stack.pop()
            if isinstance(item, dict):
                stack.extend(item.values())
            elif isinstance(item, list):
                stack.extend(item)
            elif isinstance(item, str) and len(item) >= 4:
                found.add(item)
    return sorted(found, key=len, reverse=True)


def _is_ipv6(text: str) -> bool:
    try:
        ipaddress.IPv6Address(text)
    except ValueError:
        return False
    return True


def _ipv6(found: re.Match[str]) -> str:
    """Fails closed: what is not a clock time goes, an address or not; only a port after an
    address that is one without it stays, as it says how the agent is reached."""
    text = found.group()
    if _CLOCK.fullmatch(text):
        return text
    address, _, port = text.rpartition(":")
    if port.isdigit() and not _is_ipv6(text) and _is_ipv6(address):
        return f"[address]:{port}"
    return "[address]"


def clean_line(line: str, hidden: Iterable[str], *, quotes: bool = True) -> str:
    for value in hidden:
        if value in line:
            line = line.replace(value, "[hidden]")
    if _redact is not None:
        line = _redact(line)
    line = _QUERY.sub(r"\1?[…]", line)
    line = _EMAIL.sub("[email]", line)
    if quotes:
        line = _QUOTED.sub('"[…]"', line)
    line = _IPV4.sub("[address]", line)
    line = _MAC.sub("[address]", line)
    line = _IPV6.sub(_ipv6, line)
    line = _PAIRING.sub("[code]", line)
    line = _LONG.sub("[hidden]", line)
    return line[:400]


def caddy_line(line: str, hidden: Iterable[str]) -> str | None:
    """A line of Caddy's JSON log about its certificate (its "tls" and ACME loggers), made
    readable: the fields that say what failed and when it tries again, each scrubbed like
    any line but for quotes, as these say what failed and hold no user's words. None for
    any other line."""
    prefix, brace, rest = line.partition("{")
    if not brace:
        return None
    try:
        entry = json.loads(brace + rest)
    except ValueError:
        return None
    if not isinstance(entry, dict):
        return None
    logger = str(entry.get("logger", ""))
    if not (logger == "tls" or logger.startswith(("tls.", "http.acme"))):
        return None
    fields = []
    if isinstance(entry.get("ts"), (int, float)):
        fields.append(time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(entry["ts"])))
    for key in _CADDY_FIELDS:
        value = entry.get(key)
        if not isinstance(value, (str, int, float)) or isinstance(value, bool):
            continue
        text = str(value)
        # The certificate authority's own name (Let's Encrypt's, or "local") is no secret.
        ca_name = key == "issuer" and re.fullmatch(r"[a-z0-9.-]{1,80}", text)
        if not ca_name or any(secret in text for secret in hidden):
            text = clean_line(text, hidden, quotes=False)
        fields.append(f"{key}={text}")
    return clean_line(prefix, hidden) + " ".join(fields)[:400]


def clean_log(text: str, hidden: list[str], limit: int = MAX_LINES) -> list[str]:
    kept = []
    for line in text.splitlines():
        if (readable := caddy_line(line, hidden)) is not None:
            kept.append(readable)
        elif _KEPT.search(line):
            kept.append(clean_line(line, hidden))
    return kept[-limit:]


def _run(*command: str, timeout: int = 20) -> str:
    try:
        done = subprocess.run(  # noqa: S603 (fixed commands, no shell)
            command, capture_output=True, text=True, timeout=timeout, check=False
        )
    except (OSError, subprocess.SubprocessError) as error:
        return f"({command[0]}: {type(error).__name__})"
    return (done.stdout + done.stderr).strip()


def facts() -> list[str]:
    lines = [f"python: {platform.python_version()}", f"machine: {platform.machine()}"]
    try:
        release = Path("/etc/os-release").read_text()
        if found := re.search(r'^PRETTY_NAME="?([^"\n]*)', release, flags=re.M):
            lines.append(f"system: {found.group(1)}")
    except OSError:
        pass
    lines.append(f"kernel: {platform.release()}")
    try:
        meminfo = Path("/proc/meminfo").read_text()
        for name in ("MemTotal", "MemAvailable", "SwapTotal"):
            if found := re.search(rf"^{name}:\s+(\d+)", meminfo, flags=re.M):
                lines.append(f"{name}: {int(found.group(1)) // 1024} MB")
    except OSError:
        pass
    usage = shutil.disk_usage("/")
    lines.append(f"disk: {usage.free // 2**30} GB free of {usage.total // 2**30} GB")
    return lines


def bundle(
    *,
    env: dict[str, str],
    sections: dict[str, str],
    logs: dict[str, str],
    host: list[str] | None = None,
    switches: dict[str, bool] | None = None,
    served: list[str] | None = None,
) -> str:
    """The diagnostic as text: the facts, the settings, the features, then each section and
    each log, cleaned. ``sections`` are short outputs (containers, versions), cleaned line
    by line; ``logs`` keep only the lines that say how it runs. ``switches`` are the app's
    (features.json), ``served`` what the agent serves now (None: it did not answer)."""
    hidden = secret_values(env)
    features = features_lines(env, switches, served, feature_settings()) if env else []
    out = [
        "Lineup diagnostic",
        f"made: {time.strftime('%Y-%m-%d %H:%M:%S UTC', time.gmtime())}",
        "No secret is meant to be in it: settings show their names, logs only how it runs.",
        "Read it before you share it.",
        "",
        "## The machine",
        *(host if host is not None else facts()),
        "",
        "## Settings (.env)",
        *(settings_lines(env) or ["(no .env: not set up yet)"]),
    ]
    if features:
        out += ["", "## Features", *[clean_line(line, hidden) for line in features]]
    for title, text in sections.items():
        out += ["", f"## {title}", *[clean_line(line, hidden) for line in text.splitlines()]]
    for title, text in logs.items():
        lines = clean_log(text, hidden)
        out += ["", f"## Log: {title} (last {len(lines)} lines kept)", *lines]
    return "\n".join(out) + "\n"


def from_server(root: Path, env_path: Path, status: Path | None) -> str:
    """Everything a server installed by deploy/install.sh can say about itself."""
    env = read_env(env_path)
    compose = ["docker", "compose"]
    os.chdir(root)
    sections = {
        "Versions": "\n".join(
            [
                _run("git", "-C", str(root), "describe", "--always", "--tags", "--dirty"),
                _run("docker", "--version"),
                _run(*compose, "version"),
            ]
        ),
        "Containers": _run(*compose, "ps", "-a", "--format", "{{.Service}} {{.State}} {{.Status}}"),
    }
    switches, served = _agent_features(compose)
    logs = {}
    for service in ("agent", "caddy", "setup"):
        logs[service] = _run(*compose, "logs", "--no-color", "--tail", "2000", service, timeout=60)
    if status:
        for name in ("apply-status", "apply.log"):
            try:
                logs[f"setup page, {name}"] = (status / name).read_text()
            except OSError:
                pass
    return bundle(env=env, sections=sections, logs=logs, switches=switches, served=served)


# Read inside the agent's container, where its data volume is: the app's switches, and
# what GET /hub/v1/about lists now (a route that needs no token).
_SWITCHES = 'cat "${HUB_DIR:-${DATA_DIR:-data}/hub}/features.json" 2>/dev/null || echo "{}"'
_ABOUT = (
    "import urllib.request, sys; sys.stdout.write(urllib.request.urlopen("
    "'http://127.0.0.1:8000/hub/v1/about', timeout=5).read().decode())"
)


def _agent_features(compose: list[str]) -> tuple[dict[str, bool] | None, list[str] | None]:
    def as_json(text: str) -> object:
        try:
            return json.loads(text)
        except ValueError:
            return None

    found = as_json(_run(*compose, "exec", "-T", "agent", "sh", "-c", _SWITCHES))
    switches = (
        {k: v for k, v in found.items() if isinstance(v, bool)} if isinstance(found, dict) else None
    )
    about = as_json(_run(*compose, "exec", "-T", "agent", "python", "-c", _ABOUT))
    listed = about.get("features") if isinstance(about, dict) else None
    served = [str(name) for name in listed] if isinstance(listed, list) else None
    return switches, served


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--env", type=Path, default=ROOT / ".env")
    parser.add_argument("--status", type=Path, help="the setup page's status folder")
    args = parser.parse_args(argv)
    sys.stdout.write(from_server(ROOT, args.env, args.status))
    return 0


if __name__ == "__main__":
    sys.exit(main())
