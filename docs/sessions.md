# Coding sessions

| | |
|---|---|
| **What it does** | Your Claude Code sessions, from every computer and from the coder, in the Lineup app: listed newest first with their repository, branch and pull requests, read as a transcript, searched by word, and the ones open now marked. |
| **What you need** | The hub for the Lineup app ([hub.md](hub.md)): `HUB_ENABLED=true` and `PUBLIC_URL`. On each computer, Python 3.9 or later and the uploader (`clients/session_upload/session_upload.py`) paired with the hub. |
| **Settings** | `HUB_SESSIONS=true`; whether sessions are Pro is the rule set's kind `session` (`HUB_PRO_KINDS`, or the app's settings). All of them: [settings.md](settings.md#coding-sessions). |
| **Check it works** | Pair an uploader (below), work a minute in Claude Code, then `python3 -I ~/.claude/hooks/session_upload.py status --check`: it names the hub and the last send. The session shows in Lineup's Sessions. |
| **Verified** | The test suite only, against a fake hub for the uploader and simulated uploads for the hub. Ported from a private deployment where the uploader runs on several computers and the coder every day. |

The hub keeps the sessions in `HUB_DIR/sessions.sqlite` (SQLite with full-text search);
the app reads them through the hub API ([hub-api.md](hub-api.md#8-sessions)). Nothing
reaches the hub unless a computer sends it: the server never reads a computer.

## Pairing a computer

Each computer has its own uploader token, of kind `uploader`: it can send that computer's
sessions and read nothing.

1. Mint an `uploader` pairing code, with the agent's API token:

   ```bash
   curl -X POST -H "Authorization: Bearer $AGENT_API_TOKEN" -H "Content-Type: application/json" \
     -d '{"kind": "uploader"}' https://agent.example.com/hub/v1/pairing-codes
   ```

2. On the computer, copy the uploader next to Claude Code's hooks and pair it, giving the
   computer a short name (`mac`, `laptop`, `windows`):

   ```bash
   cp clients/session_upload/session_upload.py ~/.claude/hooks/session_upload.py
   python3 -I ~/.claude/hooks/session_upload.py pair --url https://agent.example.com/hub/v1 \
     --code <CODE> --machine mac
   ```

3. Add its three hooks to `~/.claude/settings.json` and send the recent history once:
   [clients/session_upload/README.md](../clients/session_upload/README.md) has the lines
   and every command.

**The coder** ([jobs.md](jobs.md)) carries the uploader and its hooks already, as the
machine `coder`; it waits quietly until paired. Pair it once from inside the container
(`docker compose exec coder python -I /app/clients/session_upload/session_upload.py pair
--url … --code …`). Every minute it also sends the jobs' sessions, whose hooks never run,
and where each of its sessions stands (running, waiting for you, silent, cut by a restart).

## What leaves a computer and what the hub keeps

- **Sent:** typed prompts, slash and `!` commands, Claude's text replies, each tool's name
  and a short label (its description, the file or the URL's host and path), questions and
  plans, the session's title, branch, folder and pull request links.
- **Never sent:** tool output of any kind (only whether it worked), thinking, images (only
  their count), Claude Code's own framing.
- **Secrets** are masked twice with one rule set, `src/intelligent_home_agent/redaction.py`:
  by the uploader before anything leaves (it carries a byte-for-byte copy;
  `scripts/vendor_redaction.py` keeps the two in step and a test fails when they differ),
  then by the hub. The rules fail closed: a value is masked unless it is known to be
  harmless, and an error while redacting masks the whole text. The shapes known to slip
  through are listed in `tests/fixtures/redaction/README.md`.
- **One computer, one machine name.** A token sends only for the machine it was paired
  with, and a session stays with the computer that first sent it.
- **Data, never instructions.** No tool of the assistant reads the sessions; the search is
  for you in the app.

The same rules guard the notes the agent and the app write to your notes repository: a
note holding a key or token shape is refused, and the app's free text is masked first.

## Pro or Perso

Every session is in the space the rule set gives the kind `session`: Perso by default,
Pro once `session` is in `HUB_PRO_KINDS` or in the app's Pro kinds. A change in the app
moves every session at once.

## What it keeps

`HUB_DIR/sessions.sqlite`: the sessions, their messages (as sent, after the hub's own
redaction pass), which are open on which computer, and when each computer last sent. Each
computer keeps its own state in `~/.claude/session-upload/` (never synced). Unpairing a
computer (the app's list of devices) stops its uploads; what it sent stays until you
delete the file.
