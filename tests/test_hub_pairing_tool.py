"""The pairing link the agent sends from the chat (tools/hub_pairing.py, docs/hub.md): a code
minted for the user's own clean request, written under the reply by the code, never seen by
the model, refused outside the user's own clean request."""

import asyncio
import json
import logging
from datetime import UTC, datetime
from urllib.parse import parse_qs, urlsplit

import pytest
from fastapi.testclient import TestClient

from intelligent_home_agent import main
from intelligent_home_agent.chat import quote_note, reaction_note
from intelligent_home_agent.config import get_settings
from intelligent_home_agent.conversations import Conversation
from intelligent_home_agent.hub_store import HIDDEN, HubStore, grouped, hide_pairing_codes
from intelligent_home_agent.tools.base import ToolContext, ToolError, ToolRegistry
from intelligent_home_agent.tools.hub_pairing import (
    PAIR_ACTION,
    TOOL_NAME,
    build_hub_pairing_tools,
    pairing_lines,
)
from intelligent_home_agent.tools.proposals import build_proposal_tools

NOW = datetime(2026, 11, 27, 13, 32, 40, tzinfo=UTC)


@pytest.fixture
def store(tmp_path):
    hub = HubStore(tmp_path / "hub.sqlite", now=lambda: NOW)
    yield hub
    hub.close()


def registry_for(store: HubStore, language: str = "en") -> ToolRegistry:
    tools = build_hub_pairing_tools(store, "https://agent.example.com", "Europe/Paris", language)
    return ToolRegistry(tools)


def fresh(**flags) -> ToolContext:
    return ToolContext(conversation=Conversation(id="chat", turn=1), **flags)


def codes(store: HubStore) -> int:
    return store._db.execute("SELECT COUNT(*) FROM pairing_codes").fetchone()[0]


def test_the_link_pairs_an_iphone_and_the_model_never_sees_the_code(store):
    ctx = fresh()
    result = asyncio.run(registry_for(store).run(TOOL_NAME, {"name": " Sam's  iPhone "}, ctx))

    [link] = ctx.actions
    assert link["type"] == PAIR_ACTION and link["kind"] == "app"
    query = parse_qs(urlsplit(link["url"]).query)
    assert link["url"].startswith("hub://pair?")
    assert query == {"host": ["agent.example.com"], "code": [link["code"]]}
    assert link["until"] == "14:42"  # 10 minutes, in the server's time zone
    assert link["code"] not in json.dumps(result)
    assert result["kind"] == "app" and result["name"] == "Sam's iPhone"
    assert result["valid_until"] == "14:42"

    paired = store.pair(grouped(link["code"]).lower(), None, "ios", None, "1.0 (1)", "iPhone")
    assert paired is not None
    device, token = paired
    assert device.kind == "app" and device.name == "Sam's iPhone" and token.startswith("hub_")
    assert store.pair(link["code"], None, "ios", None, None, "iPhone") is None  # once only


def test_an_uploader_code_pairs_a_computers_hook(store):
    ctx = fresh()
    asyncio.run(registry_for(store).run(TOOL_NAME, {"kind": "uploader", "name": "mac"}, ctx))

    [link] = ctx.actions
    device, _ = store.pair(link["code"], None, "macos", "mac", None, "Mac")
    assert device.kind == "uploader" and device.name == "mac"


@pytest.mark.parametrize(
    ("args", "message"),
    [
        ({"kind": "admin"}, "kind is one of: app, uploader"),
        ({"name": 42}, "name is a short text"),
        ({"name": "x" * 61}, "at most 60 characters"),
    ],
)
def test_a_wrong_argument_mints_nothing(store, args, message):
    with pytest.raises(ToolError, match=message):
        asyncio.run(registry_for(store).run(TOOL_NAME, args, fresh()))
    assert codes(store) == 0


def test_a_blank_or_invisible_name_falls_back_to_the_platforms(store):
    ctx = fresh()
    asyncio.run(registry_for(store).run(TOOL_NAME, {"name": " ​‮ "}, ctx))

    device, _ = store.pair(ctx.actions[0]["code"], None, "macos", None, None, "Mac")
    assert device.name == "Mac"


@pytest.mark.parametrize(
    "flags",
    [{"tainted": True}, {"scheduled": True}, {"quoted": "other"}],
    ids=["after reading others' words", "in a scheduled task", "in a quoting reply"],
)
def test_only_the_users_own_clean_request_mints_a_code(store, flags):
    ctx = fresh(**flags)
    with pytest.raises(ToolError, match="disabled"):
        asyncio.run(registry_for(store).run(TOOL_NAME, {}, ctx))
    assert codes(store) == 0 and ctx.actions == []


def test_a_request_that_read_others_words_cannot_even_park_it(store):
    registry = registry_for(store)
    tool = registry.get(TOOL_NAME)
    assert tool.needs_clean_turn and tool.needs_user_request and tool.never_park
    assert not tool.parks

    registry.extend(build_proposal_tools(registry))
    ctx = fresh(tainted=True)
    with pytest.raises(ToolError):
        asyncio.run(registry.propose(TOOL_NAME, {}, ctx))
    assert ctx.conversation.proposals == [] and codes(store) == 0


def test_a_scheduled_task_cannot_even_propose_it(store):
    registry = registry_for(store)
    registry.extend(build_proposal_tools(registry))
    ctx = fresh(scheduled=True)
    proposal = {"tool": TOOL_NAME, "arguments": {"kind": "app"}}

    with pytest.raises(ToolError, match="disabled in a scheduled task"):
        asyncio.run(registry.run("propose_action", proposal, ctx))
    assert ctx.conversation.proposals == [] and codes(store) == 0


@pytest.mark.parametrize(
    ("language", "summaries"),
    [
        (
            "en",
            [
                "Send a pairing link for the app “iPhone”",
                "Send a pairing link for the session upload",
            ],
        ),
        (
            "fr",
            [
                "Envoyer un lien d'appairage pour l'app “iPhone”",
                "Envoyer un lien d'appairage pour l'envoi des sessions",
            ],
        ),
    ],
)
def test_the_go_shows_it_in_the_users_language(store, language, summaries):
    registry = registry_for(store, language)
    registry.extend(build_proposal_tools(registry))
    ctx = fresh()
    proposal = {"tool": TOOL_NAME, "arguments": {"kind": "app", "name": " iPhone "}}
    uploader = {"tool": TOOL_NAME, "arguments": {"kind": "uploader"}}

    asyncio.run(registry.run("propose_action", proposal, ctx))
    asyncio.run(registry.run("propose_action", uploader, ctx))

    assert [p.summary for p in ctx.conversation.proposals] == summaries
    assert codes(store) == 0


def test_one_link_of_each_kind_per_request(store):
    registry, ctx = registry_for(store), fresh()
    asyncio.run(registry.run(TOOL_NAME, {}, ctx))

    with pytest.raises(ToolError, match="already in this message"):
        asyncio.run(registry.run(TOOL_NAME, {"name": "Mac"}, ctx))
    asyncio.run(registry.run(TOOL_NAME, {"kind": "uploader"}, ctx))
    assert codes(store) == 2 and [a["kind"] for a in ctx.actions] == ["app", "uploader"]


def test_on_the_users_go_the_model_is_told_the_code_sends_it(store):
    ctx = fresh()
    result = asyncio.run(registry_for(store).run(TOOL_NAME, {}, ctx, approved=True))

    assert result["status"] == "sent_by_the_code"
    assert "with the report of the user's go or under your reply" in result["say"]
    assert ctx.actions[0]["code"] not in json.dumps(result)


def test_the_app_is_told_to_take_the_link_not_a_bare_code(store):
    app = asyncio.run(registry_for(store).run(TOOL_NAME, {}, fresh()))
    uploader = asyncio.run(registry_for(store).run(TOOL_NAME, {"kind": "uploader"}, fresh()))

    assert "the link opened" in app["say"]
    assert "takes the code" in uploader["say"]


def test_a_public_url_without_a_host_offers_no_tool(store, caplog):
    with caplog.at_level(logging.WARNING):
        assert build_hub_pairing_tools(store, "agent.example.com", "Europe/Paris") == []
    assert "no hub pairing link from the chat" in caplog.text


# --- Written by the code, hidden from the model ------------------------------------------

APP = {
    "type": PAIR_ACTION,
    "kind": "app",
    "code": "ABCDE23456",
    "url": "hub://pair?host=agent.example.com&code=ABCDE23456",
    "until": "14:42",
}
UPLOADER = {"type": PAIR_ACTION, "kind": "uploader", "code": "ABCDE23456", "until": "14:42"}


def test_the_code_writes_the_link_and_the_bare_code_alone_on_their_lines():
    assert pairing_lines([APP]) == [
        "📱 *Pair the Lineup app*: valid until 14:42, once",
        "hub://pair?host=agent.example.com&code=ABCDE23456",
    ]
    assert pairing_lines([UPLOADER], "fr") == [
        "💻 *Envoi des sessions* : valable jusqu'à 14:42, une seule fois",
        "ABCDE-23456",
    ]
    assert pairing_lines([{"type": "written", "summary": "x"}]) == []


def test_the_reply_carries_the_link_under_what_waits_for_a_go():
    conv = Conversation(id="chat")
    text = main.with_waiting("It is below.", [APP], conv)
    assert text.splitlines() == [
        "It is below.",
        "",
        "📱 *Pair the Lineup app*: valid until 14:42, once",
        "hub://pair?host=agent.example.com&code=ABCDE23456",
    ]
    written = main.with_waiting("Done.", [{"type": "written", "summary": "W"}, UPLOADER], conv)
    assert written.splitlines()[-3:] == [
        "",
        "💻 *Session upload*: valid until 14:42, once",
        "ABCDE-23456",
    ]


def test_the_link_and_the_code_are_masked_in_what_is_quoted_back():
    message = main.with_waiting("Below.", [APP, UPLOADER], Conversation(id="chat"))
    hidden = hide_pairing_codes(message)
    assert "ABCDE" not in hidden and "hub://pair" not in hidden
    assert hidden.count(HIDDEN) == 2
    # An ordinary word of ten capitals in a sentence stays.
    assert hide_pairing_codes("Code word ABCDEFGHJK here") == "Code word ABCDEFGHJK here"
    for note in (quote_note("own", message), reaction_note("👍", message)):
        assert "ABCDE" not in note and "hub://pair" not in note and HIDDEN in note


# --- Wiring ------------------------------------------------------------------------------


@pytest.fixture
def started(monkeypatch, tmp_path):
    for name in ("GITHUB_TOKEN", "ANTHROPIC_API_KEY", "NTFY_URL", "HA_TOKEN", "PUBLIC_URL"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AGENT_API_TOKEN", "secret-token")
    monkeypatch.setenv("LLM_API_KEY", "sk-test")
    monkeypatch.setenv("DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("HUB_ENABLED", "true")

    def start(public_url: str | None):
        if public_url is not None:
            monkeypatch.setenv("PUBLIC_URL", public_url)
        get_settings.cache_clear()
        with TestClient(main.app) as client:
            return client.app.state.agent.tools

    yield start
    get_settings.cache_clear()


def test_the_agent_offers_the_tool_only_with_a_public_address(started, caplog):
    assert started("https://agent.example.com").get(TOOL_NAME) is not None


def test_without_a_public_address_there_is_no_tool(started):
    assert started(None).get(TOOL_NAME) is None
