"""The coder's Claude Code settings, written at each start (idempotent).

- The PermissionRequest hook (coder/permission_hook.py) in the user settings, so every
  Remote Control session asks the user through the agent.
- The repositories' folder marked trusted: Remote Control refuses an untrusted folder, and
  nobody is at a terminal to accept it.
- The session uploader's hooks (clients/session_upload), so the coder's sessions reach the
  hub like a computer's, as the machine ``coder``. They do nothing until it is paired
  (docs/sessions.md): with no token the uploader skips quietly. The hooks only run in the
  Remote Control sessions; coder/hub_report.py sends the jobs' too, every minute.
- The machine name ``coder`` where the uploader reads a computer's sync name, so pairing
  it without ``--machine`` still pairs it as ``coder``.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

CONFIG = Path(os.environ.get("CLAUDE_CONFIG_DIR", "/work/.claude"))
REPOS = Path(os.environ.get("CODER_REPOS", "/work/repos"))
MACHINE = os.environ.get("CODER_MACHINE", "coder")
SYNC = Path(os.environ.get("CLAUDE_SYNC_DIR") or Path.home() / ".claude-sync")
HOOK = {
    "matcher": "*",
    "hooks": [
        {
            "type": "command",
            "command": "python /app/coder/permission_hook.py",
            "timeout": 300,
        }
    ],
}


def _read(path: Path) -> dict[str, Any]:
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _write(path: Path, data: dict[str, Any]) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False))
    tmp.replace(path)


UPLOADER = "/app/clients/session_upload/session_upload.py"
UPLOAD_HOOKS = {
    "Stop": f"python -I {UPLOADER} upload --hook",
    "SessionStart": f"python -I {UPLOADER} open --hook",
    "SessionEnd": f"python -I {UPLOADER} open --hook",
}


def upload_hook(command: str) -> dict[str, Any]:
    return {"hooks": [{"type": "command", "command": command, "timeout": 10}]}


def settings(data: dict[str, Any]) -> dict[str, Any]:
    hooks = data.setdefault("hooks", {})
    others = [h for h in hooks.get("PermissionRequest", []) if h != HOOK and not _ours(h)]
    hooks["PermissionRequest"] = [*others, HOOK]
    for event, command in UPLOAD_HOOKS.items():
        kept = [h for h in hooks.get(event, []) if not _ours(h, "session_upload.py")]
        hooks[event] = [*kept, upload_hook(command)]
    return data


def _ours(entry: Any, script: str = "permission_hook.py") -> bool:
    return isinstance(entry, dict) and any(
        script in str(h.get("command", "")) for h in entry.get("hooks", [])
    )


def trusted(data: dict[str, Any], folder: Path) -> dict[str, Any]:
    project = data.setdefault("projects", {}).setdefault(str(folder), {})
    project["hasTrustDialogAccepted"] = True
    return data


def main() -> None:
    CONFIG.mkdir(parents=True, exist_ok=True)
    REPOS.mkdir(parents=True, exist_ok=True)
    _write(CONFIG / "settings.json", settings(_read(CONFIG / "settings.json")))
    _write(CONFIG / ".claude.json", trusted(_read(CONFIG / ".claude.json"), REPOS))
    SYNC.mkdir(parents=True, exist_ok=True)
    (SYNC / ".machine").write_text(MACHINE)


if __name__ == "__main__":
    main()
