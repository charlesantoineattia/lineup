import pytest
from fastapi.testclient import TestClient

from intelligent_home_agent import main
from intelligent_home_agent.config import get_settings
from intelligent_home_agent.lineup_links import (
    SITE_ASSOCIATION_PATHS,
    app_ids,
    deep_link,
    lineup_root,
    universal_link,
)
from intelligent_home_agent.lineup_web import lineup_link

HOST = "https://agent.example.com"
TEAM = "ABCDE12345"
BUNDLE = "com.example.lineup"


@pytest.mark.parametrize(
    ("link", "expected"),
    [
        ("hub://pr/widgets-412-117f2240", f"{HOST}/lineup/pr/widgets-412-117f2240"),
        ("hub://session/s1?m=42", f"{HOST}/lineup/session/s1?m=42"),
        ("hub://workout/g1/2", f"{HOST}/lineup/workout/g1/2"),
        ("hub://meals/2026-11-26?new=photo", f"{HOST}/lineup/meals/2026-11-26?new=photo"),
        ("hub://meals", f"{HOST}/lineup/meals"),
        ("hub://timers", f"{HOST}/lineup/timers"),
        ("HUB://Reminder/call-jo", f"{HOST}/lineup/reminder/call-jo"),
        ("hub://review/a%2Fb", f"{HOST}/lineup/review/a%2Fb"),
    ],
)
def test_a_deep_link_becomes_the_same_path_under_lineup(link, expected):
    assert universal_link(link, HOST) == expected
    assert universal_link(link, HOST + "/") == expected


@pytest.mark.parametrize(
    "link",
    [
        "hub://pair?host=agent.example.com&code=K7M4P9X2QF",
        "HUB://PAIR?host=x&code=y",
        "https://agent.example.com/lineup/pr/1",
        "hub://pr/1#frag",
        "hub://pr 1",
        "hub://",
        "",
    ],
)
def test_a_pairing_link_or_anything_else_has_no_universal_link(link):
    with pytest.raises(ValueError):
        universal_link(link, HOST)


def test_deep_links_escape_each_segment_and_drop_empty_query_values():
    assert deep_link("guide", "programme-a") == "hub://guide/programme-a"
    assert deep_link("review", "a/b c") == "hub://review/a%2Fb%20c"
    assert deep_link("workout", "g1", 0) == "hub://workout/g1/0"
    assert deep_link("session", "s1", m=3) == "hub://session/s1?m=3"
    assert deep_link("meals", new=None) == "hub://meals"


def test_lineup_root_without_a_public_url_is_a_path():
    assert lineup_root(None) == "/lineup/"
    assert universal_link("hub://guide/g1", None) == "/lineup/guide/g1"
    assert lineup_root(HOST + "/") == f"{HOST}/lineup/"


def test_the_links_the_tools_send_are_the_universal_links_of_their_deep_links():
    assert lineup_link(HOST, "guide", "a b") == universal_link(deep_link("guide", "a b"), HOST)
    assert lineup_link(HOST) == lineup_root(HOST)


SHARED = "lineup-agent.tech"


def test_with_a_shared_link_host_the_links_go_through_it():
    shared = f"https://{SHARED}/h/agent.example.com"
    assert universal_link("hub://guide/g1", HOST, SHARED) == f"{shared}/guide/g1"
    assert universal_link("hub://session/s1?m=4", HOST, SHARED) == f"{shared}/session/s1?m=4"
    assert lineup_link(HOST, "guide", "a b", link_host=SHARED) == f"{shared}/guide/a%20b"
    assert lineup_link(HOST, "meals", link_host=SHARED) == f"{shared}/meals"
    assert lineup_root(HOST, SHARED) == f"{shared}/"
    assert lineup_link(HOST, link_host=SHARED) == lineup_root(HOST, SHARED)


def test_a_shared_link_host_never_carries_a_pairing_link():
    with pytest.raises(ValueError):
        universal_link("hub://pair?host=agent.example.com&code=K7M4P9X2QF", HOST, SHARED)


def test_own_domain_mode_when_the_link_host_is_this_server_or_unset():
    for host in (None, "", "agent.example.com"):
        assert lineup_link(HOST, "guide", "g1", link_host=host) == f"{HOST}/lineup/guide/g1"
    port = "https://agent.example.com:8443"
    assert lineup_link(port, "guide", "g1", link_host=SHARED) == f"{port}/lineup/guide/g1"


@pytest.mark.parametrize(
    ("team", "bundle"),
    [(None, BUNDLE), (TEAM, None), ("", BUNDLE), (TEAM, " "), (TEAM, "a/b"), ("A B", BUNDLE)],
)
def test_no_app_id_without_a_clean_team_and_bundle_id(team, bundle):
    assert app_ids(team, bundle) == []


@pytest.fixture
def env(monkeypatch, tmp_path):
    monkeypatch.setenv("AGENT_API_TOKEN", "secret-token")
    monkeypatch.setenv("ANTHROPIC_API_KEY", "sk-test")
    monkeypatch.setenv("DATA_DIR", str(tmp_path))
    monkeypatch.setenv("PUBLIC_URL", HOST)
    monkeypatch.setenv("HUB_APNS_TEAM_ID", TEAM)
    monkeypatch.setenv("HUB_APNS_BUNDLE_ID", BUNDLE)
    get_settings.cache_clear()
    yield monkeypatch
    get_settings.cache_clear()


@pytest.mark.parametrize("path", SITE_ASSOCIATION_PATHS)
def test_the_site_association_names_the_app_and_every_lineup_path(env, path):
    with TestClient(main.app) as client:
        answer = client.get(path, follow_redirects=False)
    assert answer.status_code == 200
    assert answer.headers["content-type"] == "application/json"
    assert "max-age=10800" in answer.headers["cache-control"]
    (details,) = answer.json()["applinks"]["details"]
    assert details["appIDs"] == [f"{TEAM}.{BUNDLE}"]
    components = details["components"]
    excluded = {c["/"] for c in components if c.get("exclude")}
    assert {
        "/lineup/assets/*",
        "/lineup/sw.js",
        "/lineup/manifest.webmanifest",
        "/lineup/pair",
        "/lineup/pair/*",
    } <= excluded
    included = [c["/"] for c in components if not c.get("exclude")]
    assert included == ["/lineup", "/lineup/*"]
    assert all(c.get("exclude") for c in components[: len(excluded)])
    assert "webcredentials" not in answer.json()


@pytest.mark.parametrize("missing", ["HUB_APNS_TEAM_ID", "HUB_APNS_BUNDLE_ID"])
def test_no_team_or_bundle_id_no_site_association(env, missing):
    env.delenv(missing)
    get_settings.cache_clear()
    with TestClient(main.app) as client:
        for path in SITE_ASSOCIATION_PATHS:
            assert client.get(path).status_code == 404
