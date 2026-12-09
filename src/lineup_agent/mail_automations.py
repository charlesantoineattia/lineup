"""What runs by itself on the user's mail, for the Lineup app's Mails screen
(hub_mail_automations.py, docs/hub-api.md §25).

Nothing here acts on its own: the rules are the user's standing approvals of mail writes
(autonomy.py: ``move_email``, ``flag_email``), and the activity is what the registry did
under them, kept by the same store. The screen lists the rules as sentences, pauses,
resumes or deletes one, shows the offers the code made (a sender's folder suggestion
accepted twice), and undoes a write when the mailbox can: an email filed goes back where
it came from (the inbox, or the user's own folder it was in), found again by its
Message-ID; an email flagged loses its flag. Nothing is ever deleted.
"""

from __future__ import annotations

import logging
from typing import Any, Protocol

from lineup_agent.autonomy import Autonomy, offer_id, shown
from lineup_agent.i18n import Strings, strings
from lineup_agent.tools.base import ToolError

log = logging.getLogger(__name__)

# The standing approvals of mail writes: the rules the screen lists.
MAIL_TOOLS = ("move_email", "flag_email")


class MailBox(Protocol):
    """A mailbox as the undo uses it (tools/mail.ImapMailbox)."""

    name: str

    async def return_email(
        self, folder: str, message_id: str, back_to: str = "", uid: str = "", validity: str = ""
    ) -> dict[str, Any]: ...

    async def unflag(self, uid: str) -> None: ...


class NotUndoable(Exception):
    """The write can't be undone from here (already undone, across accounts, a label)."""


def _accounts(pattern: dict[str, str]) -> str:
    if pattern.get("to_account", pattern.get("account")) == pattern.get("account"):
        return ""
    return f" ({shown(pattern['account'])} → {shown(pattern['to_account'])})"


def rule_sentence(tool: str, pattern: dict[str, str], s: Strings) -> str:
    """The rule as the Mails screen says it: « Les mails de X sont rangés dans « X » »."""
    if tool == "flag_email":
        return s.mail_rule_flag.format(account=shown(pattern["account"]))
    folder = shown(pattern["folder"])
    accounts = _accounts(pattern)
    if who := pattern.get("sender") or pattern.get("domain"):
        return s.mail_rule_sender.format(sender=shown(who), folder=folder, accounts=accounts)
    return s.mail_rule_folder.format(folder=folder, accounts=accounts)


def _folder_of(result: dict[str, Any], box: str) -> str:
    """The folder a move answered (``"Home/Invoices"``), without its account."""
    where = str(result.get("moved_to") or result.get("copied_to") or result.get("labelled") or "")
    return where[len(box) + 1 :] if where.startswith(f"{box}/") else where


class MailAutomations:
    """The mail rules and what they did, over the standing approvals."""

    def __init__(self, autonomy: Autonomy, mailboxes: list[MailBox]) -> None:
        self.autonomy = autonomy
        self.mailboxes = {box.name.casefold(): box for box in mailboxes}

    # --- The rules ------------------------------------------------------------------------

    def _mail_grants(self) -> list[dict[str, Any]]:
        return [g for g in self.autonomy.grants() if g["tool"] in MAIL_TOOLS]

    def find(self, rule_id: str) -> dict[str, Any] | None:
        return next((g for g in self._mail_grants() if g["id"] == rule_id), None)

    def rule_json(self, grant: dict[str, Any], language: str) -> dict[str, Any]:
        s = strings(language)
        pattern = grant["pattern"]
        last = next((a for a in self.autonomy.activity() if a.get("grant") == grant["id"]), None)
        about = (last or {}).get("about") or {}
        return {
            "id": grant["id"],
            "kind": "flag" if grant["tool"] == "flag_email" else "file",
            "tool": grant["tool"],
            "account": pattern["account"],
            "folder": pattern.get("folder"),
            "to_account": pattern.get("to_account"),
            "sender": pattern.get("sender"),
            "domain": pattern.get("domain"),
            "rule": rule_sentence(grant["tool"], pattern, s),
            # A sender's rule never files by itself for now (tools/mail.move_pattern): each
            # of its emails is proposed for one tap.
            "proposes": bool(pattern.get("sender") or pattern.get("domain")),
            "enabled": grant.get("enabled", True) is not False,
            "source": grant.get("source") or "vote",
            "created_at": grant.get("created"),
            "uses": int(grant.get("uses") or 0),
            "last_used_at": grant.get("last_used"),
            "last": {
                "subject": about.get("subject") or "",
                "from": about.get("from") or "",
                "at": last.get("at"),
            }
            if last
            else None,
        }

    def rules(self, language: str) -> list[dict[str, Any]]:
        return [self.rule_json(g, language) for g in self._mail_grants()]

    def set_enabled(self, rule_id: str, on: bool) -> dict[str, Any] | None:
        if self.find(rule_id) is None:
            return None
        return self.autonomy.set_enabled(rule_id, on)

    def delete(self, rule_id: str) -> bool:
        """Taken back for good (the pattern is never offered again); False when it is gone."""
        if self.find(rule_id) is None:
            return False
        return self.autonomy.revoke(rule_id) is not None

    # --- The offers -----------------------------------------------------------------------

    def offer_json(self, ask: dict[str, Any], language: str) -> dict[str, Any]:
        s = strings(language)
        pattern = ask["pattern"]
        return {
            "id": offer_id(ask["tool"], pattern),
            "tool": ask["tool"],
            "pattern": pattern,
            "sender": pattern.get("sender") or pattern.get("domain"),
            "folder": pattern["folder"],
            "account": pattern["account"],
            "to_account": pattern["to_account"],
            "question": self.autonomy.question(ask, s),
            "rule": rule_sentence(ask["tool"], pattern, s),
            "accepted": int(ask.get("count") or 0),
        }

    def offers(self, language: str) -> list[dict[str, Any]]:
        return [
            self.offer_json(a, language) for a in self.autonomy.offers() if a["tool"] in MAIL_TOOLS
        ]

    def answer_offer(self, ident: str, yes: bool) -> dict[str, Any] | None:
        """The grant when accepted, the offer when declined, None for no such offer."""
        found = self.autonomy.settle_offer(ident, yes, "app")
        if found is not None:
            log.info("Mail rule offer %s %s", ident, "accepted" if yes else "declined")
        return found

    # --- The activity ---------------------------------------------------------------------

    def _undo_plan(self, entry: dict[str, Any]) -> tuple[str, MailBox] | None:
        """How to undo this write here, or None: ("move", box) or ("unflag", box)."""
        if entry.get("undone_at"):
            return None
        args, result = entry.get("args") or {}, entry.get("result") or {}
        if entry.get("tool") == "flag_email":
            box = self.mailboxes.get(str(args.get("account") or "").casefold())
            return ("unflag", box) if box is not None and result.get("flagged") else None
        account = str(args.get("account") or "")
        to_account = str(args.get("to_account") or account)
        box = self.mailboxes.get(account.casefold())
        # Only a move inside one account can be taken back: a copy into another account, or
        # a Gmail label added from All Mail, has no single place to go back to.
        if box is None or account.casefold() != to_account.casefold():
            return None
        if not result.get("moved_to") or not (entry.get("about") or {}).get("message_id"):
            return None
        return "move", box

    def action_json(self, entry: dict[str, Any], language: str) -> dict[str, Any]:
        s = strings(language)
        args, result = entry.get("args") or {}, entry.get("result") or {}
        about = entry.get("about") or {}
        account = str(args.get("account") or "")
        to_account = str(args.get("to_account") or account)
        if entry.get("tool") == "flag_email":
            kind, folder, done = "flag", None, s.mail_done_flagged
        else:
            kind = "file"
            folder = _folder_of(result, to_account) or str(args.get("folder") or "")
            if result.get("copied_to"):
                done = s.mail_done_copied.format(folder=shown(folder), to_account=shown(to_account))
            else:
                done = s.mail_done_moved.format(folder=shown(folder))
        return {
            "id": entry["id"],
            "rule_id": entry.get("grant"),
            "kind": kind,
            "account": account,
            "folder": folder,
            "to_account": to_account if kind == "file" else None,
            "subject": about.get("subject") or "",
            "from": about.get("from") or "",
            "done": done,
            "at": entry.get("at"),
            "undoable": self._undo_plan(entry) is not None,
            "undone_at": entry.get("undone_at"),
        }

    def activity(self, language: str) -> list[dict[str, Any]]:
        return [
            self.action_json(a, language)
            for a in self.autonomy.activity()
            if a.get("tool") in MAIL_TOOLS
        ]

    def find_action(self, action_id: str) -> dict[str, Any] | None:
        return next(
            (
                a
                for a in self.autonomy.activity()
                if a.get("id") == action_id and a.get("tool") in MAIL_TOOLS
            ),
            None,
        )

    async def undo(self, entry: dict[str, Any]) -> dict[str, Any]:
        """Takes one write back: the email filed goes back where it came from, the flag
        comes off. Raises NotUndoable, or ToolError when the mailbox refused."""
        plan = self._undo_plan(entry)
        if plan is None:
            raise NotUndoable("This one can't be undone from here.")
        how, box = plan
        args = entry.get("args") or {}
        if how == "unflag":
            await box.unflag(str(args.get("id") or ""))
        else:
            result = entry.get("result") or {}
            folder = _folder_of(result, box.name)
            # The id says where the email was: "UID" in the inbox, "UID@Folder" elsewhere.
            source = str(args.get("id") or "").partition("@")[2]
            message_id = str((entry.get("about") or {}).get("message_id") or "")
            # Where the server said it filed it (COPYUID), when it said so.
            at = str(result.get("uid") or ""), str(result.get("uidvalidity") or "")
            try:
                await box.return_email(folder, message_id, source, *at)
            except ToolError:
                if not source:
                    raise
                await box.return_email(folder, message_id, "", *at)
        self.autonomy.undone(entry["id"])
        log.info("Mail automation %s undone", entry["id"])
        return entry
