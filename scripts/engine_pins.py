#!/usr/bin/env python3
"""Print the pin of a new version of an engine's program, for src/lineup_agent/engine_cli.py,
from the checksums its vendor publishes. Standard library only.

    python3 scripts/engine_pins.py claude-code 2.1.340

Claude Code: the release's manifest.json on downloads.claude.ai, the same file Anthropic's
installer checks against. Bump CLAUDE_AGENT_SDK and pyproject.toml's pin with it, to the SDK
release that bundles that version (its _cli_version.py).
"""

from __future__ import annotations

import argparse
import json
import re
import sys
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


def fetch_json(url: str) -> dict:
    if not url.startswith("https://"):
        raise SystemExit(f"refused: {url}")
    with urllib.request.urlopen(url, timeout=30) as response:  # noqa: S310 (https only)
        return json.load(response)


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


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("program", choices=["claude-code"])
    parser.add_argument("version", help="an exact version, e.g. 2.1.340 (never latest)")
    args = parser.parse_args(argv)
    if not re.fullmatch(r"\d+\.\d+\.\d+", args.version):
        parser.error("an exact version, like 2.1.340")
    print(claude_code(args.version))
    print("\nThen run `ruff format src/lineup_agent/engine_cli.py`.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
