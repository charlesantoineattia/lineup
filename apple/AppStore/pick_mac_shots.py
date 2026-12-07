#!/usr/bin/env python3
"""Copies the Mac snapshots the store shows out of an exported xcresult (screenshots.sh).

Usage: python3 apple/AppStore/pick_mac_shots.py <exported attachments> <output folder>
"""

from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path

# Snapshot name (ScreenSnapshot.swift) -> the file App Store Connect gets, in store order.
CHOSEN = {
    "shell-today-mac-light": "01-today",
    "shell-link-pr-mac-light": "02-pull-request",
    "shell-sport-mac-light": "03-sport",
    "shell-meals-mac-light": "04-meals",
    "shell-knowledge-mac-light": "05-knowledge",
}


def pick(source: Path, target: Path) -> list[str]:
    target.mkdir(parents=True, exist_ok=True)
    copied = []
    for test in json.loads((source / "manifest.json").read_text()):
        for attachment in test.get("attachments", []):
            name = attachment["suggestedHumanReadableName"].split("_")[0].removesuffix(".png")
            if name in CHOSEN:
                shutil.copy(source / attachment["exportedFileName"], target / f"{CHOSEN[name]}.png")
                copied.append(CHOSEN[name])
    return sorted(copied)


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    copied = pick(Path(sys.argv[1]), Path(sys.argv[2]))
    missing = sorted(set(CHOSEN.values()) - set(copied))
    if missing:
        print(f"missing Mac snapshots: {', '.join(missing)}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
