"""The Mails screen: sender rules, offers after two accepted suggestions, the activity and
its undo (autonomy.py, mail_folders.py, mail_automations.py, hub_mail_automations.py)."""

import json
from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from test_hub_autonomy import _pair, assert_error
from test_mail import FakeServer, mailbox
from test_mail_folders import home_server, letter, suggestions_for

from lineup_agent import main
from lineup_agent.autonomy import ELIGIBLE, Autonomy, normalized, offer_id
from lineup_agent.config import get_settings
from lineup_agent.conversations import Conversation
from lineup_agent.hub import install
from lineup_agent.hub_autonomy import router as autonomy_router
from lineup_agent.hub_features import router as features_router
from lineup_agent.hub_mail import router as mail_router
from lineup_agent.hub_mail_automations import router
from lineup_agent.hub_store import HubStore
from lineup_agent.mail_automations import MailAutomations
from lineup_agent.main import with_waiting
from lineup_agent.tools import ToolContext, ToolRegistry, build_draft_tools, build_email_tools
from lineup_agent.tools.base import ToolError
from lineup_agent.tools.proposals import build_proposal_tools
from tests.test_hub_features import BASE as FEATURES_BASE
from tests.test_hub_features import _app, about, switch
from tests.test_hub_features import env as env  # noqa: F401 (the app's settings, a fixture)

JO = "Jo Park <jo@example.com>"
TENANTS = {"account": "Home", "folder": "Tenants/Jo Park", "to_account": "Home"}
JO_RULE = {**TENANTS, "sender": "jo@example.com"}


def jo_server(**more) -> FakeServer:
    inbox = {
        "12": letter(JO, "Repairs", "<r12@example.com>"),
        "13": letter(JO, "Keys", "<r13@example.com>"),
        "14": letter(JO, "Boiler", "<r14@example.com>"),
        "15": letter("Kim Ray <kim@example.com>", "Rent", "<r15@example.com>"),
        **more,
    }
    return home_server(inbox)


async def wired(tmp_path, server):
    """The chat's tools as main wires them: suggestions, standing approvals, the hook."""
    found, (box,) = await suggestions_for(tmp_path, ("Home", server))
    autonomy = Autonomy(tmp_path / "standing-approvals.json")
    found.autonomy = autonomy
    registry = ToolRegistry()
    registry.autonomy = autonomy

    async def suggest(account, uid, ctx):
        return await found.in_chat(account, uid, ctx, registry.get, registry.run)

    registry.extend(build_email_tools([box], "Europe/Paris", suggest=suggest))
    registry.extend(build_draft_tools([box], "en"))
    registry.extend(build_proposal_tools(registry))
    registry.on_approved.append(found.approved)
    return registry, autonomy, found, box


def chat(conv: Conversation, **flags) -> ToolContext:
    return ToolContext(conversation=conv, **flags)


async def read_and_approve(registry, conv, email_id):
    ctx = chat(conv)
    await registry.run("read_email", {"account": "Home", "id": email_id}, ctx)
    with_waiting("Here.", ctx.actions, conv)
    conv.turn += 1
    return await registry.run("run_proposals", {}, chat(conv))


# --- The rules: narrower, never wider -----------------------------------------------------


def test_the_eligible_writes_and_their_optional_keys_are_frozen():
    assert {name: spec.optional for name, spec in ELIGIBLE.items()} == {
        "move_email": ("sender", "domain"),
        "flag_email": (),
        "complete_reminder": (),
    }
    assert normalized("move_email", {**TENANTS, "sender": "Jo@Example.com"}) == JO_RULE
    assert normalized("move_email", {**TENANTS, "domain": "Example.COM"}) == {
        **TENANTS,
        "domain": "example.com",
    }
    for bad in ("jo", "jo@", "<jo@example.com>", "jo@example.com, sam@example.com", "a b@x.y"):
        assert normalized("move_email", {**TENANTS, "sender": bad}) is None, bad
    assert normalized("move_email", {**TENANTS, "domain": "jo@example.com"}) is None
    assert normalized("move_email", {**TENANTS, "list": "x"}) is None
    assert normalized("flag_email", {"account": "Home", "sender": "jo@example.com"}) is None


def test_a_sender_rule_covers_only_that_sender_and_a_paused_one_nothing(tmp_path):
    autonomy = Autonomy(tmp_path / "a.json")
    jo_call = {**JO_RULE, "domain": "example.com"}
    kim_call = {**TENANTS, "sender": "kim@example.com", "domain": "example.com"}
    rule = autonomy.grant("move_email", JO_RULE, "app")

    assert autonomy.grant_for("move_email", jo_call) is rule
    assert autonomy.grant_for("move_email", kim_call) is None
    assert autonomy.grant_for("move_email", TENANTS) is None
    # A rule for the whole folder covers everyone; the narrowest one is used first.
    folder = autonomy.grant("move_email", TENANTS, "vote")
    assert autonomy.grant_for("move_email", kim_call) is folder
    assert autonomy.grant_for("move_email", jo_call) is rule

    autonomy.set_enabled(rule["id"], False)
    assert autonomy.grant_for("move_email", jo_call) is folder
    autonomy.set_enabled(folder["id"], False)
    assert autonomy.grant_for("move_email", jo_call) is None
    assert Autonomy(tmp_path / "a.json").grants()[0]["enabled"] is False  # kept
    autonomy.set_enabled(rule["id"], True)
    assert autonomy.grant_for("move_email", jo_call)["id"] == rule["id"]


async def test_the_code_reads_the_sender_and_an_odd_one_leaves_the_pattern_whole(tmp_path):
    odd = letter("Lee <lee'o@example.com>", "Hi", "<o1@example.com>")
    registry, *_ = await wired(tmp_path, jo_server(**{"16": odd}))
    pattern = registry.get("move_email").pattern

    jo = await pattern({"account": "home", "id": "12", "folder": "Tenants/Jo Park"})
    lee = await pattern({"account": "Home", "id": "16", "folder": "Tenants/Jo Park"})
    gone = await pattern({"account": "Home", "id": "99", "folder": "Tenants/Jo Park"})

    assert jo == {**JO_RULE, "domain": "example.com"}
    assert lee == gone == TENANTS


def test_the_approvals_still_count_toward_the_whole_folder(tmp_path):
    autonomy = Autonomy(tmp_path / "a.json")
    for sender in ("jo@example.com", "kim@example.com", "sam@example.com"):
        autonomy.approved("move_email", {**TENANTS, "sender": sender, "domain": "example.com"})
    [ask] = autonomy.pending_asks()
    assert ask["pattern"] == TENANTS
    assert "file an email in “Tenants/Jo Park” (Home)" in autonomy.question(ask)


# --- From suggestions to rules: twice accepted, offered once --------------------------------


async def test_two_suggestions_accepted_in_the_chat_offer_the_senders_rule(tmp_path):
    server = jo_server()
    registry, autonomy, _, _ = await wired(tmp_path, server)
    conv = Conversation(id="chat", turn=1)

    await read_and_approve(registry, conv, "12")
    assert autonomy.pending_asks() == [] and autonomy.offers() == []
    await read_and_approve(registry, conv, "13")

    [ask] = autonomy.pending_asks()
    assert ask["pattern"] == JO_RULE
    assert (
        autonomy.question(ask) == "Always file the emails from jo@example.com in “Tenants/Jo Park”?"
    )
    # The code's own choice: only the user's tap grants it.
    autonomy.asked(ask, "P7")
    assert autonomy.answer("P1", ["Yes, without asking"]) is None and autonomy.grants() == []
    autonomy.answer("P7", ["Yes, without asking"])
    [grant] = autonomy.grants()
    assert (grant["pattern"], grant["source"]) == (JO_RULE, "vote")

    # Jo's next email is filed at once, under the rule, and the reply says so.
    ctx = chat(conv)
    result = await registry.run("read_email", {"account": "Home", "id": "14"}, ctx)
    assert "under a rule the user gave" in result["folder_suggestion"]
    assert "14" not in server.boxes["INBOX"]
    assert conv.open_proposals() == []
    [written] = [a for a in ctx.actions if a["type"] == "written"]
    assert "done without asking" in written["summary"]
    [done] = autonomy.activity()
    assert done["about"] == {
        "subject": "Boiler",
        "from": JO,
        "message_id": "<r14@example.com>",
    }
    assert done["result"] == {"moved_to": "Home/Tenants/Jo Park"} and done["grant"] == grant["id"]


async def test_a_senders_rule_never_files_after_a_hostile_read_nor_another_sender(tmp_path):
    server = jo_server()
    registry, autonomy, _, _ = await wired(tmp_path, server)
    autonomy.grant("move_email", JO_RULE, "app")
    conv = Conversation(id="chat", turn=1)

    hostile = chat(conv)
    hostile.hostile_read = True
    await registry.run("read_email", {"account": "Home", "id": "12"}, hostile)
    other = chat(conv)
    await registry.run("read_email", {"account": "Home", "id": "15"}, other)
    task = chat(Conversation(id="task", turn=1), scheduled=True)
    await registry.run("read_email", {"account": "Home", "id": "13"}, task)

    assert {"12", "13", "15"} <= set(server.boxes["INBOX"])
    assert [p.args["id"] for p in conv.proposals] == ["12", "15"]
    assert autonomy.activity() == []


async def test_a_declined_offer_is_never_made_again(tmp_path):
    autonomy = Autonomy(tmp_path / "a.json")
    assert autonomy.accepted_suggestion(JO_RULE) is None
    offer = autonomy.accepted_suggestion(JO_RULE)
    assert offer is not None

    [made] = autonomy.offers()
    assert autonomy.settle_offer(offer_id("move_email", JO_RULE), False) is made
    for _ in range(4):
        assert autonomy.accepted_suggestion(JO_RULE) is None
    assert autonomy.offers() == [] and autonomy.grants() == []
    # A rule for the whole folder already covers the sender: nothing to offer.
    other = {**TENANTS, "sender": "kim@example.com"}
    autonomy.grant("move_email", TENANTS, "app")
    autonomy.accepted_suggestion(other)
    assert autonomy.accepted_suggestion(other) is None


# --- The routes -----------------------------------------------------------------------------


@pytest.fixture
async def hub(tmp_path: Path):
    server = jo_server()
    registry, autonomy, found, box = await wired(tmp_path / "data", server)
    app = FastAPI()
    install(app)
    for each in (router, mail_router, autonomy_router, features_router):
        app.include_router(each)
    store = HubStore(tmp_path / "hub" / "hub.sqlite")
    app.state.hub = store
    app.state.autonomy = autonomy
    app.state.folder_suggestions = found
    app.state.mail_automations = MailAutomations(autonomy, [box])
    app.state.hub_features = {"mail_folders", "mail_automations", "autonomy"}
    token = _pair(store, "app", "ios", None)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as http:

        async def call(method, path, body=None, **headers):
            sent = {"Authorization": f"Bearer {token}", "Accept-Language": "fr", **headers}
            return await http.request(method, f"/hub/v1{path}", json=body, headers=sent)

        call.server = server  # type: ignore[attr-defined]
        call.autonomy = autonomy  # type: ignore[attr-defined]
        call.registry = registry  # type: ignore[attr-defined]
        call.conv = Conversation(id="chat", turn=1)  # type: ignore[attr-defined]
        yield call


async def accept(hub, email_id):
    suggestion = (await hub("GET", f"/mail/Home/{email_id}/folder-suggestion")).json()
    answer = await hub(
        "POST",
        f"/mail/Home/{email_id}/folder-suggestion/accept",
        {"id": suggestion["suggestion"]["id"]},
    )
    assert answer.status_code == 200, answer.text
    return answer.json()


async def test_the_second_accept_in_the_app_offers_the_rule_and_a_tap_grants_it(hub):
    first = await accept(hub, "12")
    assert first["offer"] is None and first["filed"]["folder"] == "Tenants/Jo Park"

    second = await accept(hub, "13")

    offer = second["offer"]
    assert (
        offer["question"]
        == "Toujours ranger les mails de jo@example.com dans « Tenants/Jo Park » ?"
    )
    assert offer["rule"] == "Les mails de jo@example.com sont rangés dans « Tenants/Jo Park »"
    assert (offer["pattern"], offer["accepted"]) == (JO_RULE, 2)
    listed = (await hub("GET", "/mail/automations/rules")).json()
    assert listed == {"applying": True, "rules": [], "offers": [offer]}

    answer = await hub("POST", f"/mail/automations/offers/{offer['id']}", {"accept": True})

    assert answer.status_code == 200, answer.text
    rule = answer.json()["rule"]
    assert rule | {"id": "", "created_at": ""} == {
        "id": "",
        "kind": "file",
        "tool": "move_email",
        "account": "Home",
        "folder": "Tenants/Jo Park",
        "to_account": "Home",
        "sender": "jo@example.com",
        "domain": None,
        "rule": "Les mails de jo@example.com sont rangés dans « Tenants/Jo Park »",
        "enabled": True,
        "source": "app",
        "created_at": "",
        "uses": 0,
        "last_used_at": None,
        "last": None,
    }
    after = (await hub("GET", "/mail/automations/rules")).json()
    assert after["offers"] == [] and [r["id"] for r in after["rules"]] == [rule["id"]]
    again = await hub("POST", f"/mail/automations/offers/{offer['id']}", {"accept": True})
    assert again.json()["rule"]["id"] == rule["id"]  # the rule already there


async def test_an_offer_declined_from_the_app_is_gone_for_good(hub):
    await accept(hub, "12")
    offer = (await accept(hub, "13"))["offer"]

    answer = await hub("POST", f"/mail/automations/offers/{offer['id']}", {"accept": False})

    assert answer.json() == {"rule": None}
    assert hub.autonomy.declined("move_email", JO_RULE)
    assert (await accept(hub, "14"))["offer"] is None
    assert_error(
        await hub("POST", "/mail/automations/offers/o_000000000000", {"accept": True}),
        404,
        "not_found",
    )
    assert_error(
        await hub("POST", f"/mail/automations/offers/{offer['id']}", {}), 422, "invalid", "accept"
    )


async def test_rules_are_listed_in_words_paused_and_deleted(hub):
    folder = hub.autonomy.grant("move_email", TENANTS, "vote")
    flag = hub.autonomy.grant("flag_email", {"account": "Home"}, "message")
    hub.autonomy.grant("complete_reminder", {"list": "Groceries"}, "vote")  # not a mail rule

    listed = (await hub("GET", "/mail/automations/rules", **{"Accept-Language": "en"})).json()
    assert [(r["kind"], r["rule"]) for r in listed["rules"]] == [
        ("file", "Emails filed in “Tenants/Jo Park” go there without asking"),
        ("flag", "Emails flagged in Home are flagged without asking"),
    ]

    paused = await hub("PATCH", f"/mail/automations/rules/{folder['id']}", {"enabled": False})
    assert paused.status_code == 200 and paused.json()["rule"]["enabled"] is False
    assert hub.autonomy.grant_for("move_email", TENANTS) is None
    assert_error(
        await hub("PATCH", f"/mail/automations/rules/{folder['id']}", {}), 422, "invalid", "enabled"
    )
    assert_error(
        await hub("PATCH", "/mail/automations/rules/g_00000000", {"enabled": True}),
        404,
        "not_found",
    )

    gone = await hub("DELETE", f"/mail/automations/rules/{flag['id']}")
    assert gone.status_code == 204
    assert (await hub("DELETE", f"/mail/automations/rules/{flag['id']}")).status_code == 204
    assert hub.autonomy.declined("flag_email", {"account": "Home"})
    assert [r["id"] for r in (await hub("GET", "/mail/automations/rules")).json()["rules"]] == [
        folder["id"]
    ]
    # Standing approvals off: the rules are kept and say they don't apply.
    hub.autonomy.set_settings(enabled=False)
    assert (await hub("GET", "/mail/automations/rules")).json()["applying"] is False


async def test_the_activity_lists_what_a_rule_did_and_undo_puts_the_email_back(hub):
    rule = hub.autonomy.grant("move_email", JO_RULE, "app")
    ctx = ToolContext(conversation=hub.conv)
    await hub.registry.run("read_email", {"account": "Home", "id": "12"}, ctx)
    assert "12" not in hub.server.boxes["INBOX"]

    activity = (await hub("GET", "/mail/automations/activity")).json()

    assert activity["days"] == 30
    [action] = activity["activity"]
    assert action | {"id": "", "at": ""} == {
        "id": "",
        "rule_id": rule["id"],
        "kind": "file",
        "account": "Home",
        "folder": "Tenants/Jo Park",
        "to_account": "Home",
        "subject": "Repairs",
        "from": JO,
        "done": "Rangé dans « Tenants/Jo Park »",
        "at": "",
        "undoable": True,
        "undone_at": None,
    }
    listed = (await hub("GET", "/mail/automations/rules")).json()["rules"]
    assert listed[0]["uses"] == 1 and listed[0]["last"]["subject"] == "Repairs"

    undone = await hub("POST", f"/mail/automations/activity/{action['id']}/undo", {})

    assert undone.status_code == 200, undone.text
    assert undone.json()["action"]["undone_at"] and undone.json()["action"]["undoable"] is False
    back = [raw for raw in hub.server.boxes["INBOX"].values() if b"<r12@example.com>" in raw]
    assert back and not hub.server.boxes["Tenants/Jo Park"].get("12")
    assert not any(
        b"<r12@example.com>" in raw for raw in hub.server.boxes["Tenants/Jo Park"].values()
    )
    assert not hub.server.boxes["Deleted Messages"]  # nothing went to the trash
    assert_error(
        await hub("POST", f"/mail/automations/activity/{action['id']}/undo", {}),
        409,
        "not_undoable",
    )
    assert_error(
        await hub("POST", "/mail/automations/activity/a_0000000000/undo", {}), 404, "not_found"
    )
    # The rule stays.
    assert hub.autonomy.grant_for("move_email", {**JO_RULE, "domain": "example.com"}) is not None


async def test_a_copy_to_another_account_cannot_be_undone_but_a_flag_can(hub):
    grant = hub.autonomy.grant("flag_email", {"account": "Home"}, "vote")
    done = {"args": {"account": "Home", "id": "15"}, "about": {"subject": "Rent"}, "summary": ""}
    hub.autonomy.used(grant, {**done, "result": {"flagged": True}})
    move = hub.autonomy.grant("move_email", {**TENANTS, "to_account": "Work"}, "vote")
    copied = {"args": {"account": "Home", "id": "13", "folder": "X", "to_account": "Work"}}
    hub.autonomy.used(
        move,
        {**copied, "about": {"message_id": "<r13@example.com>"}, "result": {"copied_to": "Work/X"}},
    )

    copy_action, flag_action = (await hub("GET", "/mail/automations/activity")).json()["activity"]

    assert copy_action["undoable"] is False and copy_action["done"] == "Copié dans « X » (Work)"
    assert_error(
        await hub("POST", f"/mail/automations/activity/{copy_action['id']}/undo", {}),
        409,
        "not_undoable",
    )
    assert flag_action["undoable"] and flag_action["done"] == "Signalé"
    assert (
        await hub("POST", f"/mail/automations/activity/{flag_action['id']}/undo", {})
    ).status_code == 200
    assert ("STORE", "15", "-FLAGS", r"(\Flagged)") in hub.server.commands


async def test_the_routes_answer_404_without_the_screen(tmp_path):
    app = FastAPI()
    install(app)
    app.include_router(router)
    store = HubStore(tmp_path / "hub.sqlite")
    app.state.hub = store
    token = _pair(store, "app", "ios", None)
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://hub"
    ) as http:
        answer = await http.get(
            "/hub/v1/mail/automations/rules", headers={"Authorization": f"Bearer {token}"}
        )
    assert_error(answer, 404, "not_found")


async def test_a_sender_rule_can_be_given_from_standing_approvals_too(hub):
    answer = await hub(
        "POST",
        "/autonomy/grants",
        {"tool": "move_email", "pattern": {**TENANTS, "sender": "Jo@Example.com"}},
    )
    assert answer.status_code == 201, answer.text
    assert answer.json()["grant"]["pattern"] == JO_RULE
    bad = await hub(
        "POST", "/autonomy/grants", {"tool": "move_email", "pattern": {**TENANTS, "sender": "jo"}}
    )
    assert_error(bad, 422, "invalid", "pattern")


# --- Undo in the mailbox ------------------------------------------------------------------


async def test_undo_never_moves_into_the_trash_nor_without_move(tmp_path):
    server = jo_server()
    server.boxes["Tenants/Jo Park"]["50"] = letter(JO, "Old", "<old@example.com>")
    box = mailbox("Home", server)
    with pytest.raises(ToolError):
        await box.return_email("Tenants/Jo Park", "<old@example.com>", "Deleted Messages")
    plain = FakeServer(["IMAP4REV1"], {"Bank": ""})
    plain.boxes["Bank"]["9"] = letter(JO, "Loan", "<loan@example.com>")
    with pytest.raises(ToolError, match="can't move an email back"):
        await mailbox("Home", plain).return_email("Bank", "<loan@example.com>")
    assert "9" in plain.boxes["Bank"] and not plain.boxes["INBOX"]
    assert await box.return_email("Tenants/Jo Park", "<old@example.com>") == {
        "moved_to": "Home/INBOX"
    }


# --- Feature detection --------------------------------------------------------------------


@pytest.fixture
def mail_app(env, monkeypatch):
    account = {"name": "Home", "host": "imap.example.com", "username": "sam", "password": "p"}
    monkeypatch.setenv("MAIL_ACCOUNTS", json.dumps([{**account, "write": True}]))
    # Nothing that would reach the mailbox while the app runs.
    monkeypatch.setenv("MAIL_REALTIME", "false")
    monkeypatch.setenv("FOLLOW_UPS", "false")
    get_settings.cache_clear()
    with TestClient(main.app) as test_client:
        yield _app(test_client)


def test_the_screen_is_listed_with_standing_approvals_and_goes_with_them(mail_app):
    assert {"mail_automations", "mail_folders", "autonomy"} <= set(about(mail_app))
    assert mail_app.get(f"{FEATURES_BASE}/mail/automations/rules").status_code == 200

    switch(mail_app, "autonomy", False)

    assert "mail_automations" not in about(mail_app)
    assert_error(mail_app.get(f"{FEATURES_BASE}/mail/automations/rules"), 404, "not_found")
    switch(mail_app, "autonomy", True)
    assert "mail_automations" in about(mail_app)
    # The app may hide the screen alone; the standing approvals stay.
    switch(mail_app, "mail_automations", False)
    assert "mail_automations" not in about(mail_app) and "autonomy" in about(mail_app)


def test_without_a_mailbox_that_writes_there_is_no_screen(env):
    with TestClient(main.app) as test_client:
        listed = about(_app(test_client))
    assert "autonomy" in listed and "mail_automations" not in listed
