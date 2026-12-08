#!/usr/bin/env python3
"""Print the pin of a new version of an engine's program, for src/lineup_agent/engine_cli.py,
from the checksums its vendor publishes. Standard library only.

    python3 scripts/engine_pins.py claude-code 2.1.340
    python3 scripts/engine_pins.py codex 0.175.0

Claude Code: the release's manifest.json on downloads.claude.ai, the same file Anthropic's
installer checks against. Bump CLAUDE_AGENT_SDK and pyproject.toml's pin with it, to the SDK
release that bundles that version (its _cli_version.py).

Codex: GitHub's own SHA-256 digest of each release archive; each archive is then downloaded
(some 120 MB each), checked against that digest, and the program inside is hashed too.
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import re
import sys
import tarfile
import urllib.request

CLAUDE_CODE = "https://downloads.claude.ai/claude-code-releases"
PLATFORMS = (
    "linux-x64",
    "linux-arm64",
    "linux-x64-musl",
    "linux-arm64-musl",
    "darwin-arm64",
    "darwin-x64",
)
CODEX_RELEASE = "https://api.github.com/repos/openai/codex/releases/tags/rust-v{version}"
CODEX_TARGETS = (
    "x86_64-unknown-linux-musl",
    "aarch64-unknown-linux-musl",
    "aarch64-apple-darwin",
    "x86_64-apple-darwin",
)


def fetch(url: str) -> bytes:
    if not url.startswith("https://"):
        raise SystemExit(f"refused: {url}")
    with urllib.request.urlopen(url, timeout=120) as response:  # noqa: S310 (https only)
        return response.read()


def fetch_json(url: str) -> dict:
    return json.loads(fetch(url))


def claude_code(version: str) -> str:
    manifest = fetch_json(f"{CLAUDE_CODE}/{version}/manifest.json")
    if manifest.get("version") != version:
        raise SystemExit(f"the manifest is for {manifest.get('version')!r}, not {version}")
    lines = [f'CLAUDE_CODE = _claude_code(\n    "{version}",\n    {{']
    for key in PLATFORMS:
        entry = manifest["platforms"][key]
        checksum, size = entry["checksum"], int(entry["size"])
        if not re.fullmatch(r"[0-9a-f]{64}", checksum):
            raise SystemExit(f"{key}: not a SHA-256: {checksum!r}")
        lines.append(f'        "{key}": ("{checksum}", {size}),')
    lines.append("    },\n)")
    return "\n".join(lines)


def program_sha256(archive: bytes, member: str) -> str:
    with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
        source = tar.extractfile(tar.getmember(member))
        if source is None:
            raise SystemExit(f"{member}: not a regular file")
        return hashlib.sha256(source.read()).hexdigest()


def codex(version: str) -> str:
    release = fetch_json(CODEX_RELEASE.format(version=version))
    assets = {asset["name"]: asset for asset in release.get("assets", [])}
    lines = [f'CODEX = _codex(\n    "{version}",\n    {{']
    for target in CODEX_TARGETS:
        asset = assets[f"codex-{target}.tar.gz"]
        digest = str(asset.get("digest") or "").removeprefix("sha256:")
        if not re.fullmatch(r"[0-9a-f]{64}", digest):
            raise SystemExit(f"{target}: GitHub gives no SHA-256 for the archive")
        archive = fetch(asset["browser_download_url"])
        if hashlib.sha256(archive).hexdigest() != digest or len(archive) != asset["size"]:
            raise SystemExit(f"{target}: the archive doesn't match GitHub's digest")
        inside = program_sha256(archive, f"codex-{target}")
        lines.append(f'        "{target}": ("{digest}", {asset["size"]}, "{inside}"),')
    lines.append("    },\n)")
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("program", choices=["claude-code", "codex"])
    parser.add_argument("version", help="an exact version, e.g. 2.1.340 (never latest)")
    args = parser.parse_args(argv)
    if not re.fullmatch(r"\d+\.\d+\.\d+", args.version):
        parser.error("an exact version, like 2.1.340")
    print(claude_code(args.version) if args.program == "claude-code" else codex(args.version))
    print("\nThen run `ruff format src/lineup_agent/engine_cli.py`.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
