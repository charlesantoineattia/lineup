#!/usr/bin/env python3
"""A release's notes for the people who use it (release-notes/<version>.json, docs/updates.md).

    python3 scripts/release_notes.py draft 1.4.0          # from the merges since the last tag
    python3 scripts/release_notes.py check                # every file in release-notes/
    python3 scripts/release_notes.py check 1.4.0          # one release

``draft`` writes release-notes/<version>.json from the titles of the pull requests merged
since the last release tag: the features and fixes, their type and number taken off, in
English, copied as they are in the other languages and marked ``"draft": true``. A person
rewrites them in plain words, three to six lines, translates them, and removes the mark:
``check`` (and the release workflow) refuses a draft, a missing language or a word for
developers.

Standard library only.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NOTES = ROOT / "release-notes"
sys.path.insert(0, str(ROOT / "src"))

from lineup_agent.release_notes import LANGUAGES, MAX_LINES, parse, problems  # noqa: E402

# A squashed pull request's title: "feat(scope): what it does (#123)".
_TITLE = re.compile(r"(?P<type>[a-z]+)(\([^)]*\))?!?: (?P<what>.+?)( \(#\d+\))?")
KEPT = ("feat", "fix")


def _git(*args: str, root: Path = ROOT) -> str:
    return subprocess.run(  # noqa: S603
        ["git", *args],  # noqa: S607 (git from PATH, as a person runs it)
        cwd=root,
        check=True,
        capture_output=True,
        text=True,
    ).stdout


def last_tag(root: Path = ROOT) -> str:
    return _git("describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", root=root).strip()


def drafted(titles: list[str]) -> list[str]:
    """The features first, then the fixes, each as a sentence; at most MAX_LINES."""
    found: dict[str, list[str]] = {kind: [] for kind in KEPT}
    for title in titles:
        match = _TITLE.fullmatch(title.strip())
        if match and match.group("type") in KEPT:
            what = match.group("what").strip().rstrip(".")
            found[match.group("type")].append(what[:1].upper() + what[1:] + ".")
    return [*found["feat"], *found["fix"]][:MAX_LINES]


def draft(version: str, since: str | None, root: Path = ROOT) -> Path:
    since = since or last_tag(root)
    titles = _git("log", "--format=%s", f"{since}..HEAD", root=root).splitlines()
    english = drafted(titles) or ["(nothing merged since " + since + ")"]
    data = {
        "version": version,
        "draft": True,
        "notes": {language: list(english) for language in LANGUAGES},
    }
    out = root / "release-notes" / f"{version}.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    return out


def check(versions: list[str], folder: Path = NOTES) -> list[str]:
    files = [folder / f"{v}.json" for v in versions] or sorted(folder.glob("*.json"))
    wrong: list[str] = []
    for path in files:
        if not path.is_file():
            wrong.append(f"{path.name}: missing (python3 scripts/release_notes.py draft ...)")
            continue
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except ValueError as error:
            wrong.append(f"{path.name}: not JSON ({error})")
            continue
        wrong += [f"{path.name}: {line}" for line in problems(data, path.stem)]
    return wrong


# The GitHub release's text: every language, each under its name.
NAMES = {"en": "English", "fr": "Français", "es": "Español", "zh-Hans": "简体中文"}


def body(version: str, folder: Path = NOTES) -> str:
    notes = parse((folder / f"{version}.json").read_text(encoding="utf-8"), version)
    parts = []
    for language, items in notes.items():
        lines = "\n".join(f"- {item}" for item in items)
        parts.append(f"### {NAMES.get(language, language)}\n\n{lines}\n")
    return "\n".join(parts)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    drafting = commands.add_parser("draft", help="draft a release's notes from the merges")
    drafting.add_argument("version")
    drafting.add_argument("--since", help="the tag to start from (default: the last one)")
    checking = commands.add_parser("check", help="check the notes")
    checking.add_argument("versions", nargs="*")
    showing = commands.add_parser("body", help="the GitHub release's text, in Markdown")
    showing.add_argument("version")
    args = parser.parse_args(argv)
    if args.command == "body":
        print(body(args.version), end="")
        return 0
    if args.command == "draft":
        if not re.fullmatch(r"\d+\.\d+\.\d+", args.version):
            parser.error("the version is MAJOR.MINOR.PATCH")
        print(f'{draft(args.version, args.since)}: edit it, translate it, remove "draft"')
        return 0
    wrong = check(args.versions)
    for line in wrong:
        print(f"release_notes: {line}", file=sys.stderr)
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
