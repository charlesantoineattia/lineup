"""lineup-agent.tech (site/): the pages build in both languages, load nothing from elsewhere,
the association file hands /h/ links to the app, the shared link's page never moves on by
itself, and the container and its Traefik labels are locked down."""

import importlib.util
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
TEAM_APP = "ABCDE12345.com.example.lineup"


def _load_build():
    spec = importlib.util.spec_from_file_location("site_build", SITE / "build.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules["site_build"] = module
    spec.loader.exec_module(module)
    return module


build = _load_build()


def built(tmp_path: Path, **env: str) -> Path:
    out = tmp_path / "public"
    build.build(out, env)
    return out


def test_both_languages_and_every_page_are_built(tmp_path):
    out = built(tmp_path)
    for lang in ("en", "fr"):
        for page in ("index.html", "h.html", "404.html"):
            text = (out / lang / page).read_text()
            assert f'<html lang="{lang}">' in text
            assert "{{" not in text and "[[" not in text
    assert (out / "assets" / "site.css").is_file()
    assert (out / "assets" / "h.js").is_file()
    assert (out / "favicon.svg").is_file()
    assert "Disallow: /h/" in (out / "robots.txt").read_text()
    assert "a web page can&#x27;t hijack" in (out / "en" / "index.html").read_text()
    assert "ne peut pas détourner" in (out / "fr" / "index.html").read_text()


def test_the_strings_of_both_languages_have_the_same_keys():
    words = json.loads((SITE / "src" / "strings.json").read_text())
    assert set(words["en"]) == set(words["fr"])


def test_nothing_is_loaded_from_elsewhere_and_nothing_runs_inline(tmp_path):
    out = built(tmp_path, LINEUP_SITE_BUY_ME_A_COFFEE="someone")
    for page in out.rglob("*.html"):
        text = page.read_text()
        for tag, attribute in (("script", "src"), ("link", "href"), ("img", "src")):
            for match in re.finditer(rf"<{tag}\b[^>]*>", text):
                element = match.group(0)
                if tag == "link" and 'rel="alternate"' in element or 'rel="canonical"' in element:
                    continue
                value = re.search(rf'{attribute}="([^"]*)"', element)
                assert value is None or value.group(1).startswith("/"), f"{page}: {element}"
        assert not re.search(r"<script\b(?![^>]*\bsrc=)", text), page
        assert "<style" not in text and " style=" not in text, page
        assert not re.search(r"\son[a-z]+=", text), page
        assert "http-equiv" not in text, page


def test_the_association_hands_every_h_link_but_pairing_to_the_app(tmp_path):
    out = built(tmp_path, LINEUP_SITE_APP_IDS=f"{TEAM_APP}, nonsense")
    association = json.loads((out / ".well-known" / "apple-app-site-association").read_text())
    (details,) = association["applinks"]["details"]
    assert details["appIDs"] == [TEAM_APP]
    components = details["components"]
    assert [c["/"] for c in components] == ["/h/*/pair", "/h/*/pair/*", "/h/*"]
    assert [bool(c.get("exclude")) for c in components] == [True, True, False]
    assert set(association) == {"applinks"}


def test_no_app_id_no_association_and_a_bad_one_stops_the_build(tmp_path):
    assert not (built(tmp_path).joinpath(".well-known")).exists()
    with pytest.raises(build.SettingError):
        built(tmp_path, LINEUP_SITE_APP_IDS="not-an-app-id")


def test_the_app_store_and_donation_buttons_follow_the_settings(tmp_path):
    page = (built(tmp_path) / "en" / "index.html").read_text()
    assert "App Store: coming soon" in page and "apps.apple.com" not in page
    assert 'href="https://github.com/sponsors/robinalexandre"' in page
    assert 'href="https://buymeacoffee.com/robinalexandre"' in page
    page = (
        built(tmp_path, LINEUP_SITE_BUY_ME_A_COFFEE="off", LINEUP_SITE_GITHUB_SPONSORS="OFF")
        / "en"
        / "index.html"
    ).read_text()
    assert "buymeacoffee.com" not in page and "github.com/sponsors" not in page
    page = (
        built(tmp_path, LINEUP_SITE_APP_STORE_ID="1234567890", LINEUP_SITE_BUY_ME_A_COFFEE="jo")
        / "en"
        / "index.html"
    ).read_text()
    assert 'href="https://apps.apple.com/app/id1234567890"' in page
    assert 'content="app-id=1234567890"' in page
    assert 'href="https://buymeacoffee.com/jo"' in page


@pytest.mark.parametrize(
    "env",
    [
        {"LINEUP_SITE_URL": "http://lineup-agent.tech"},
        {"LINEUP_SITE_URL": "https://lineup-agent.tech/sub"},
        {"LINEUP_SITE_REPO_URL": "javascript:alert(1)"},
        {"LINEUP_SITE_APP_STORE_ID": "id123"},
        {"LINEUP_SITE_BUY_ME_A_COFFEE": "a/b"},
        {"LINEUP_SITE_GITHUB_SPONSORS": '"><script>'},
    ],
)
def test_a_setting_that_could_lead_anywhere_else_stops_the_build(tmp_path, env):
    with pytest.raises(build.SettingError):
        built(tmp_path, **env)


def test_the_shared_link_page_never_moves_on_by_itself(tmp_path):
    out = built(tmp_path)
    page = (out / "en" / "h.html").read_text()
    assert 'data-shared-host="lineup-agent.tech"' in page
    button = re.search(r'<a id="open"[^>]*>', page).group(0)
    assert "href" not in button and 'rel="noreferrer noopener"' in button
    assert '<meta name="referrer" content="no-referrer">' in page
    script = (out / "assets" / "h.js").read_text()
    assert "location.href =" not in script and "location.assign" not in script
    assert "location.replace" not in script and "window.open" not in script
    assert ".innerHTML" not in script


NODE = shutil.which("node")


@pytest.mark.skipif(NODE is None, reason="needs Node.js")
def test_the_page_reads_links_as_the_agent_does():
    result = subprocess.run(
        [NODE, "--test", "tests/h.test.js"], cwd=SITE, capture_output=True, text=True
    )
    assert result.returncode == 0, result.stdout[-3000:] + result.stderr[-2000:]


def test_nginx_sends_the_headers_serves_the_association_as_json_and_logs_no_hub():
    conf = (SITE / "nginx.conf").read_text()
    headers = (SITE / "site-headers.conf").read_text()
    csp = re.search(r'Content-Security-Policy "([^"]+)"', headers).group(1)
    assert "default-src 'none'" in csp and "script-src 'self'" in csp
    assert "frame-ancestors 'none'" in csp and "unsafe" not in csp
    for name in ("Strict-Transport-Security", "X-Content-Type-Options", "Referrer-Policy"):
        assert name in headers
    association = re.search(
        r"location = /\.well-known/apple-app-site-association \{(.*?)\}", conf, re.S
    ).group(1)
    assert "default_type application/json;" in association and "return" not in association
    shared = re.search(r"location \^~ /h/ \{(.*?)\}", conf, re.S).group(1)
    assert "access_log off;" in shared and "return" not in shared
    blocks = re.findall(r"location [^{]+\{(.*?)\}", conf, re.S)
    for block in blocks:
        if "add_header" in block:
            assert "include /etc/nginx/site-headers.conf;" in block, block
    assert "application/json" not in re.search(r"charset_types ([^;]+);", conf).group(1)


def test_the_container_is_read_only_unprivileged_and_routed_by_traefik():
    service = yaml.safe_load((SITE / "compose.yml").read_text())["services"]["site"]
    assert service["read_only"] is True
    assert service["cap_drop"] == ["ALL"]
    assert "no-new-privileges:true" in service["security_opt"]
    assert "ports" not in service
    labels = "\n".join(service["labels"])
    assert "Host(`${SITE_DOMAIN:-lineup-agent.tech}`)" in labels
    assert "Host(`www.${SITE_DOMAIN:-lineup-agent.tech}`)" in labels
    assert "certresolver=${TRAEFIK_CERTRESOLVER:-letsencrypt}" in labels
    assert "redirectregex.permanent=true" in labels
    dockerfile = (SITE / "Dockerfile").read_text()
    assert "nginx-unprivileged" in dockerfile
