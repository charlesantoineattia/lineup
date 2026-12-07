"""Copies the shared redaction rules (src/intelligent_home_agent/redaction.py) into the session
uploader (clients/session_upload/session_upload.py), which runs alone on each computer and
cannot import them. Run it after changing the rules; ``--check`` only says whether the two
copies differ (exit 1 when they do), as tests/test_redaction.py does.

    python3 scripts/vendor_redaction.py [--check]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "src" / "intelligent_home_agent" / "redaction.py"
UPLOADER = ROOT / "clients" / "session_upload" / "session_upload.py"
BEGIN = "# --- shared redaction: begin"
END = "# --- shared redaction: end ---"


def block(text: str, where: Path) -> tuple[int, int]:
    """Where the shared block starts and ends in ``text``: its begin line to the end of its
    end line."""
    start = text.find(BEGIN)
    end = text.find(END, start + 1)
    if start < 0 or end < 0 or text.count(BEGIN) != 1 or text.count(END) != 1:
        raise SystemExit(f"{where}: needs exactly one shared redaction block")
    return start, end + len(END)


def shared(text: str, where: Path) -> str:
    start, end = block(text, where)
    return text[start:end]


def vendored(source: str, uploader: str) -> str:
    """The uploader's text with the source's block in place of its own."""
    start, end = block(uploader, UPLOADER)
    return uploader[:start] + shared(source, SOURCE) + uploader[end:]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--check", action="store_true", help="only compare the two copies")
    args = parser.parse_args(argv)
    source = SOURCE.read_text(encoding="utf-8")
    uploader = UPLOADER.read_text(encoding="utf-8")
    updated = vendored(source, uploader)
    if updated == uploader:
        print("The uploader's redaction is the server's.")
        return 0
    if args.check:
        print(f"{UPLOADER.relative_to(ROOT)} differs from {SOURCE.relative_to(ROOT)}.")
        return 1
    UPLOADER.write_text(updated, encoding="utf-8", newline="\n")
    print(f"Copied the redaction rules into {UPLOADER.relative_to(ROOT)}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
