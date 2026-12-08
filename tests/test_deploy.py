"""The server install (deploy/, docs/install.md): scripts that run as root stay plain POSIX
sh, clean for shellcheck, and never use a fixed path in /tmp; the cloud config parses and
carries no secret; the pieces name each other right."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parent.parent
DEPLOY = ROOT / "deploy"
SCRIPTS = [DEPLOY / "install.sh", DEPLOY / "lineup", DEPLOY / "motd.sh"]


@pytest.mark.parametrize("script", SCRIPTS, ids=lambda p: p.name)
def test_scripts_are_posix_sh_and_executable(script):
    assert script.read_text().startswith("#!/bin/sh\n")
    assert script.stat().st_mode & 0o111, f"{script.name} is not executable"


@pytest.mark.parametrize("script", SCRIPTS, ids=lambda p: p.name)
def test_no_fixed_path_in_tmp(script):
    """A root script writing to a name in /tmp another user can make first is a classic
    hole: temporary files come from mktemp."""
    code = "\n".join(
        line for line in script.read_text().splitlines() if not line.lstrip().startswith("#")
    )
    assert not re.search(r"/tmp/|/var/tmp/", code), f"{script.name} names a path in /tmp"


@pytest.mark.skipif(not shutil.which("shellcheck"), reason="shellcheck is not installed")
def test_shellcheck_is_clean():
    result = subprocess.run(
        ["shellcheck", "-s", "sh", *map(str, SCRIPTS)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stdout


def test_the_cloud_config_parses_and_holds_no_secret():
    text = (DEPLOY / "cloud-init.yaml").read_text()
    assert text.startswith("#cloud-config\n")
    config = yaml.safe_load(text)
    commands = " ".join(" ".join(c) if isinstance(c, list) else c for c in config["runcmd"])
    assert "deploy/install.sh" in commands
    # What any process on the server and the provider can read back: no key, no token.
    assert not re.search(r"(?i)(token|password|api_key|authkey)\s*=", text)
    # Within the smallest user-data field of the providers docs/install.md lists.
    assert len(text.encode()) < 16 * 1024


def test_the_install_reads_only_its_own_settings_from_the_cloud_config():
    script = (DEPLOY / "install.sh").read_text()
    read = re.search(r"grep -E '\^\(LINEUP_\(([A-Z_|]+)\)\|ACME_CA\)=", script)
    assert read and set(read.group(1).split("|")) == {
        "DIR",
        "REPO",
        "REF",
        "SWAP",
        "ADDRESS",
        "SETUP_HASH",
        "HTTPS",
        "ACCEPT_HTTP",
        "BUILD",
    }
    # A Tailscale key never comes from user data, which stays readable on the server.
    assert "TAILSCALE_AUTHKEY" not in read.group(0)


def _compose(name):
    return yaml.safe_load((ROOT / "compose" / name).read_text().replace("!override", ""))


def test_plain_http_listens_on_the_home_address_only_and_never_on_443():
    """compose/deploy-http.yml: Caddy's ports replaced by port 80 of the server's address
    (deploy/install.sh allows a home network's address only), no certificate, no redirect."""
    text = (ROOT / "compose" / "deploy-http.yml").read_text()
    caddy = _compose("deploy-http.yml")["services"]["caddy"]
    assert "ports: !override" in text and "volumes: !override" in text
    assert caddy["ports"] == ["${AGENT_DOMAIN:?Set AGENT_DOMAIN in .env}:80:80"]
    assert "./deploy/Caddyfile.http:/etc/caddy/Caddyfile:ro" in caddy["volumes"]
    caddyfile = (DEPLOY / "Caddyfile.http").read_text()
    assert "auto_https off" in caddyfile and "443" not in caddyfile
    assert "reverse_proxy setup:8090" in caddyfile and "reverse_proxy agent:8000" in caddyfile


def test_tailscale_takes_caddys_place_and_its_address():
    """The agent and the setup page trust X-Forwarded-For from Caddy's fixed address only:
    Tailscale serves in its place, at that address; never through Funnel."""
    deploy = _compose("deploy.yml")
    tailscale = _compose("deploy-tailscale.yml")["services"]
    fixed = deploy["services"]["caddy"]["networks"]["default"]["ipv4_address"]
    assert tailscale["tailscale"]["networks"]["default"]["ipv4_address"] == fixed
    assert deploy["services"]["agent"]["environment"]["FORWARDED_ALLOW_IPS"] == fixed
    assert tailscale["caddy"]["profiles"] == ["public-address"]
    assert "ports" not in tailscale["tailscale"]
    serve = json.loads((ROOT / "compose" / "tailscale-serve-deploy.json").read_text())
    assert serve["AllowFunnel"] == {"${TS_CERT_DOMAIN}:443": False}
    handlers = serve["Web"]["${TS_CERT_DOMAIN}:443"]["Handlers"]
    assert handlers == {
        "/": {"Proxy": "http://agent:8000"},
        "/setup": {"Proxy": "http://setup:8090/setup"},
    }


def test_the_command_starts_what_the_install_chose_and_root_applies_it():
    script = (DEPLOY / "lineup").read_text()
    assert "compose/deploy-tailscale.yml" in script and "compose/deploy-http.yml" in script
    assert '--https "$LINEUP_HTTPS"' in script
    # The auth key is root's file, read for Tailscale's first start and deleted once signed in.
    assert 'rm -f "$TS_ENV"' in script
    install = (DEPLOY / "install.sh").read_text()
    assert "LINEUP_HTTPS=$LINEUP_HTTPS" in install and "umask 077" in install


def test_root_never_writes_into_the_pages_folder_nor_copies_its_answers():
    """deploy/setup_drop.py reads drop/ as hostile; the helper writes only to status/."""
    script = (DEPLOY / "lineup").read_text()
    assert "setup_drop.py apply" in script and "setup_drop.py code" in script
    code = [line for line in script.splitlines() if not line.lstrip().startswith("#")]
    assert not [line for line in code if re.search(r'>>?\s*"?\$DROP', line)]
    assert not [line for line in code if re.search(r"(cat|cp|install|mv)\b[^\n]*\$DROP/", line)]
    unit = (DEPLOY / "lineup-apply.path").read_text()
    assert "/var/lib/lineup/setup/drop/apply.env" in unit
    compose = (ROOT / "compose" / "deploy.yml").read_text()
    assert "setup}/status:/status:ro" in compose and "setup}/drop:/state" in compose


@pytest.mark.parametrize(
    ("address", "private"),
    [
        ("192.168.1.20", True),
        ("10.0.0.5", True),
        ("172.20.1.1", True),
        ("100.80.1.2", True),
        ("127.0.0.1", True),
        ("203.0.113.5", False),
        ("172.32.0.1", False),
        ("100.128.0.1", False),
        ("lineup.example.com", False),
    ],
)
def test_a_private_address_is_told_it_gets_no_certificate(address, private):
    """Let's Encrypt never names a private address: the page would only show a TLS error,
    so the command says so instead of telling the user to wait and reload."""
    script = (DEPLOY / "lineup").read_text()
    function = re.search(r"^private_address\(\) \{\n.*?^\}\n", script, re.S | re.M)
    assert function and 'if private_address "$LINEUP_ADDRESS"; then' in script
    result = subprocess.run(["sh", "-c", f'{function.group()}private_address "$1"', "sh", address])
    assert (result.returncode == 0) is private


@pytest.mark.parametrize(
    ("timers", "pending"), [("", False), ("Tue … lineup-setup-close-1.timer", True)]
)
def test_the_page_is_closed_once_nothing_would_close_it(tmp_path, timers, pending):
    """close_later's timer is a transient unit: a reboot drops it, so a start at boot after
    the answers closes the page, as does any start once the timer is gone or the window over."""
    script = (DEPLOY / "lineup").read_text()
    start = script[script.index("  start)") : script.index("  stop)")]
    assert '[ -d "$DROP" ] && [ -e "$STATUS/applied" ] && { [ "${2:-}" = --boot ]' in start
    assert "-mmin +30" in start and "! close_pending; }; then" in start
    assert start.index("close_page") < start.index('\n    start "${2:-}"\n')
    assert '[ -z "${LINEUP_ADDRESS:-}" ] || setup_compose rm -sf setup' in script
    function = re.search(r"^close_pending\(\) \{\n.*?^\}\n", script, re.S | re.M)
    assert function
    fake = tmp_path / "systemctl"
    fake.write_text(f"#!/bin/sh\nprintf '%s' '{timers}'\n")
    fake.chmod(0o755)
    result = subprocess.run(
        ["sh", "-c", f"{function.group()}close_pending"], env={"PATH": f"{tmp_path}:/usr/bin:/bin"}
    )
    assert (result.returncode == 0) is pending


@pytest.mark.parametrize(
    ("address", "home", "private"),
    [
        ("192.168.1.20", True, True),
        ("10.0.0.5", True, True),
        ("172.16.0.1", True, True),
        ("172.31.9.9", True, True),
        ("169.254.1.1", True, True),
        ("100.80.1.2", False, True),
        ("127.0.0.1", False, True),
        ("172.32.0.1", False, False),
        ("203.0.113.5", False, False),
        ("lineup.example.com", False, False),
    ],
)
def test_the_install_asks_for_a_private_address_and_offers_plain_http_at_home_only(
    address, home, private
):
    """A private address gets the choice; plain HTTP only on a home network's address, the
    same list as root's check (deploy/setup_drop.py on_home_network)."""
    script = (DEPLOY / "install.sh").read_text()
    functions = "".join(
        re.search(rf"^{name}\(\) \{{\n.*?^\}}\n", script, re.S | re.M).group()
        for name in ("home_network", "private_address")
    )
    for name, expected in (("home_network", home), ("private_address", private)):
        result = subprocess.run(["sh", "-c", f'{functions}{name} "$1"', "sh", address])
        assert (result.returncode == 0) is expected, name
    assert 'if [ -n "$LINEUP_ADDRESS" ] && private_address "$LINEUP_ADDRESS"; then' in script
    assert 'home_network "$LINEUP_ADDRESS" \\\n    || fail "plain HTTP' in script


def test_the_service_runs_the_command_the_install_links():
    unit = (DEPLOY / "lineup.service").read_text()
    script = (DEPLOY / "install.sh").read_text()
    assert "ExecStart=/usr/local/bin/lineup start --boot" in unit
    assert 'ln -sf "$LINEUP_DIR/deploy/lineup" /usr/local/bin/lineup' in script
    assert "WantedBy=multi-user.target" in unit and "After=docker.service" in unit
