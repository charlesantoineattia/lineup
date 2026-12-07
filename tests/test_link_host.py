import json
from pathlib import Path

import pytest

from intelligent_home_agent.link_host import (
    SHARED_LINK_HOST,
    app_id_list,
    hub_host,
    hub_url,
    link_host,
    on_link_host,
    shared_site_association,
)

CASES = json.loads((Path(__file__).parent / "fixtures" / "shared-links.json").read_text())
HUB = "https://hub.example.com"


@pytest.mark.parametrize("case", CASES["cases"], ids=lambda case: case["path"] + case["query"])
def test_a_shared_link_is_the_hubs_own_address_or_nothing(case):
    assert hub_url(case["path"], case["query"], CASES["shared_host"]) == case["url"]


def test_the_shared_host_is_the_cases_host():
    assert CASES["shared_host"] == SHARED_LINK_HOST


@pytest.mark.parametrize(
    "host",
    ["", None, "192.0.2.10", "hub", "hub.example.com:443", "hub.example.com.", "a..b", "x" * 254],
)
def test_a_hub_host_is_a_plain_dns_name(host):
    assert hub_host(host) is None


def test_every_address_out_is_https_on_the_hub_with_nothing_before_lineup():
    for case in CASES["cases"]:
        if case["url"]:
            assert case["url"].startswith("https://")
            assert "/lineup/" in case["url"].split("?")[0]
            assert "@" not in case["url"]


@pytest.mark.parametrize(
    ("own", "shared"),
    [
        (f"{HUB}/lineup/", "https://lineup-agent.tech/h/hub.example.com/"),
        (f"{HUB}/lineup/guide/g1", "https://lineup-agent.tech/h/hub.example.com/guide/g1"),
        (
            f"{HUB}/lineup/meals/2026-11-26?new=photo",
            "https://lineup-agent.tech/h/hub.example.com/meals/2026-11-26?new=photo",
        ),
        (f"{HUB}/lineup/review/a%2Fb", "https://lineup-agent.tech/h/hub.example.com/review/a%2Fb"),
    ],
)
def test_a_hub_link_goes_through_the_shared_host_and_back(own, shared):
    assert on_link_host(own, "lineup-agent.tech") == shared
    assert on_link_host(own, "https://lineup-agent.tech/") == shared
    path, _, query = shared.removeprefix("https://lineup-agent.tech").partition("?")
    assert hub_url(path, query) == own


@pytest.mark.parametrize(
    "own",
    [
        "https://hub.example.com:8443/lineup/guide/g1",
        "https://example.com/agent/lineup/guide/g1",
        "http://hub.example.com/lineup/guide/g1",
        "https://192.0.2.10/lineup/guide/g1",
        "https://hub.example.com/lineup/session/s1?m=3&token=x",
        "https://hub.example.com/lineup/pair?host=x&code=y",
        "/lineup/guide/g1",
    ],
)
def test_a_link_with_no_shared_form_stays_on_the_hub(own):
    assert on_link_host(own, "lineup-agent.tech") == own


@pytest.mark.parametrize("host", [None, "", "not a host", "hub.example.com"])
def test_no_shared_host_or_the_hubs_own_host_leaves_links_alone(host):
    assert on_link_host(f"{HUB}/lineup/guide/g1", host) == f"{HUB}/lineup/guide/g1"


def test_link_host_setting_forgives_a_scheme_and_a_slash():
    assert link_host(" https://Lineup-Agent.tech/ ") == "lineup-agent.tech"
    assert link_host("http://lineup-agent.tech") is None


def test_the_shared_site_association_hands_every_h_link_but_pairing_to_the_app():
    ids = ["ABCDE12345.com.example.lineup"]
    (details,) = shared_site_association(ids)["applinks"]["details"]
    assert details["appIDs"] == ids
    components = details["components"]
    excluded = [c["/"] for c in components if c.get("exclude")]
    assert excluded == ["/h/*/pair", "/h/*/pair/*"]
    assert components[: len(excluded)] == [c for c in components if c.get("exclude")]
    assert [c["/"] for c in components if not c.get("exclude")] == ["/h/*"]


def test_app_ids_need_a_team_and_a_bundle_id():
    text = "ABCDE12345.com.example.lineup, bad, abcde12345.com.x, ABCDE12345.lineup, ,"
    assert app_id_list(text) == ["ABCDE12345.com.example.lineup"]
    assert app_id_list(None) == []
