"""deploy/hostinger.yml, the Compose file Hostinger's "Deploy on Hostinger" link runs with
no install script and no root helper: its containers keep the rules of the server path
(docs/design/one-click-deploy.md, "A Compose-only deploy"), and the warden that stands in
for root (deploy/setup_drop.py, Warden) takes the answers once, keeps the token and
closes setup."""

from __future__ import annotations

import importlib.util
import io
import ipaddress
import json
import os
import re
import stat
import sys
import time
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parent.parent
COMPOSE = yaml.safe_load((ROOT / "deploy" / "hostinger.yml").read_text())
SERVICES = COMPOSE["services"]
IMAGE = "ghcr.io/robinalexandre/lineup:1"


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


drop = _load("setup_drop_hostinger", ROOT / "deploy" / "setup_drop.py")
web = _load("setup_web_hostinger", ROOT / "scripts" / "setup_web.py")

ADDRESS = "203.0.113.5"
UID = os.getuid()
GID = os.getgid()
GOOD = (
    "LLM_PROVIDER=anthropic\n"
    "LLM_API_KEY=sk-ant-api03-FAKE\n"
    "LLM_MODEL=claude-sonnet-5-5\n"
    f"AGENT_DOMAIN={ADDRESS}\n"
    f"PUBLIC_URL=https://{ADDRESS}\n"
    "HUB_ENABLED=true\n"
)


# --- the Compose file ------------------------------------------------------------------


def test_it_runs_the_published_image_pinned_to_its_major_version():
    images = {name: s.get("image") for name, s in SERVICES.items()}
    assert images["agent"] == images["setup"] == images["warden"] == IMAGE
    assert not any("build" in s for s in SERVICES.values())  # nothing is built there
    # A version tag v1.2.3 publishes :1 too, so the file's tag exists from the first release.
    workflow = yaml.safe_load((ROOT / ".github" / "workflows" / "images.yml").read_text())
    meta = next(s for s in workflow["jobs"]["agent"]["steps"] if s.get("id") == "meta")
    assert "type=semver,pattern={{major}}" in meta["with"]["tags"]


def test_no_container_gets_the_host():
    for name, service in SERVICES.items():
        for volume in service.get("volumes", []):
            source = volume.split(":")[0]
            assert not source.startswith(("/", ".", "~")), f"{name}: {volume}"  # named only
            assert "docker.sock" not in volume
        assert not service.get("privileged")
        assert service.get("pid") != "host"
    # Only the address finder sees the host's network, to read its own address.
    assert [n for n, s in SERVICES.items() if s.get("network_mode") == "host"] == ["address"]


def test_each_part_runs_as_its_own_user_with_what_it_needs_only():
    assert SERVICES["setup"]["user"] == f"{drop.HOSTINGER_PAGE_UID}:{drop.HOSTINGER_PAGE_UID}"
    assert SERVICES["agent"]["user"] == f"{drop.PAGE_UID}:{drop.PAGE_UID}"
    assert SERVICES["warden"]["user"] == "0:0"
    for name in ("setup", "warden"):
        service = SERVICES[name]
        assert service["read_only"] is True and service["cap_drop"] == ["ALL"]
        assert "no-new-privileges:true" in service["security_opt"]
    assert sorted(SERVICES["warden"]["cap_add"]) == ["CHOWN", "DAC_OVERRIDE", "FOWNER"]
    assert "cap_add" not in SERVICES["setup"]


def test_the_page_never_sees_the_agents_settings_and_reads_roots_folder_only():
    setup = SERVICES["setup"]["volumes"]
    assert "setup_drop:/state" in setup and "setup_status:/status:ro" in setup
    assert not any(v.startswith(("agent_config", "agent_data")) for v in setup)
    assert "agent_config:/app/config:ro" in SERVICES["agent"]["volumes"]
    assert "agent_config:/config" in SERVICES["warden"]["volumes"]
    assert "--compose-only" in SERVICES["setup"]["command"]


def test_the_callers_address_comes_from_caddy_alone():
    caddy_ip = SERVICES["caddy"]["networks"]["default"]["ipv4_address"]
    pool = COMPOSE["networks"]["default"]["ipam"]["config"][0]
    assert ipaddress.ip_address(caddy_ip) in ipaddress.ip_network(pool["subnet"])
    # Outside the range Docker hands out, so no other container can be given it.
    assert ipaddress.ip_address(caddy_ip) not in ipaddress.ip_network(pool["ip_range"])
    command = SERVICES["setup"]["command"]
    assert command[command.index("--trust-proxy") + 1] == caddy_ip
    assert f"--forwarded-allow-ips {caddy_ip}" in " ".join(SERVICES["agent"]["entrypoint"])
    assert "ports" not in SERVICES["agent"] and "ports" not in SERVICES["setup"]
    inline = SERVICES["caddy"]["environment"]["CADDYFILE"]
    assert inline.count("header_up X-Forwarded-For {remote_host}") == 2


def test_setup_containers_stop_for_good_and_the_agent_comes_back():
    assert SERVICES["setup"]["restart"] == SERVICES["warden"]["restart"] == "on-failure"
    assert SERVICES["agent"]["restart"] == SERVICES["caddy"]["restart"] == "unless-stopped"
    assert SERVICES["agent"]["working_dir"] == "/app/config"
    assert SERVICES["agent"]["environment"]["DATA_DIR"] == "/app/data"


def test_caddy_has_the_server_paths_rules():
    inline = SERVICES["caddy"]["environment"]["CADDYFILE"].replace("$$", "$")
    server = (ROOT / "deploy" / "Caddyfile").read_text()

    def rules(text: str) -> list[str]:
        lines = [
            ln.strip() for ln in text.split("\n") if ln.strip() and not ln.strip().startswith("#")
        ]
        return [re.sub(r"\{\$ACME_CA[^}]*\}", "{$ACME_CA}", ln) for ln in lines]

    assert rules(inline) == rules(server)
    assert "443:443" in SERVICES["caddy"]["ports"]


def test_the_image_carries_the_setup_page_and_roots_side():
    dockerfile = (ROOT / "Dockerfile").read_text()
    for path in ("scripts/setup_web.py", "scripts/setup_qr.py", "scripts/setup.py"):
        assert path in dockerfile
    assert "COPY scripts/setup_web ./scripts/setup_web" in dockerfile
    assert "COPY deploy/setup_drop.py ./deploy/" in dockerfile
    commands = {n: s.get("command") for n, s in SERVICES.items()}
    assert "/app/deploy/setup_drop.py" in commands["warden"]
    assert "/app/scripts/setup_web.py" in commands["setup"]


def test_the_site_links_to_this_file():
    build = (ROOT / "site" / "build.py").read_text()
    assert "deploy/hostinger.yml" in build


# --- the warden ------------------------------------------------------------------------


class Agent:
    def __init__(self, up=True):
        self.up = up
        self.minted = 0

    def __call__(self, request, timeout=None):
        url = request if isinstance(request, str) else request.full_url
        if url.endswith("/health"):
            if not self.up:
                raise OSError("down")
            return _Response(b"{}")
        self.minted += 1
        link = f"hub://pair?host={ADDRESS}&code=QDR2SZQ73{self.minted % 10}"
        return _Response(json.dumps({"pair_url": link, "expires_at": "x"}).encode())


class _Response(io.BytesIO):
    status = 200

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class Clock:
    def __init__(self):
        # Real time: root's marker takes the file system's clock.
        self.now = time.time()

    def __call__(self):
        return self.now


@pytest.fixture
def warden(tmp_path, monkeypatch):
    # Only root may give a folder away: the test keeps them its own.
    monkeypatch.setattr(drop.os, "chown", lambda *a, **k: None)
    clock = Clock()
    agent = Agent()
    w = drop.Warden(
        tmp_path / "drop",
        tmp_path / "status",
        tmp_path / "config",
        ADDRESS,
        page_uid=UID,
        page_gid=GID,
        agent_gid=GID,
        opener=agent,
        clock=clock,
        sleep=lambda s: None,
        log=lambda text: None,
    )
    w.prepare()
    w.agent_stub, w.clock_stub = agent, clock
    os.utime(w.drop, None)
    return w


def _mark_now(w):
    os.utime(w.marker, (w.clock_stub.now, w.clock_stub.now))


def test_the_folders_are_each_for_whom_they_are(warden):
    assert stat.S_IMODE(warden.drop.stat().st_mode) == 0o700
    assert stat.S_IMODE(warden.status.stat().st_mode) == 0o750
    assert stat.S_IMODE(warden.config.stat().st_mode) == 0o750


def test_answers_are_taken_once_with_roots_own_token(warden):
    (warden.drop / "apply.env").write_text(GOOD)
    assert warden.tick()
    _mark_now(warden)
    env = (warden.config / ".env").read_text()
    token = drop.read_env_token(warden.config / ".env")
    assert len(token) >= 43 and "sk-ant-api03-FAKE" in env
    info = (warden.config / ".env").stat()
    assert stat.S_IMODE(info.st_mode) == 0o640 and info.st_gid == GID
    assert (warden.status / "apply-status").read_text() == "ready\n"
    assert json.loads((warden.status / "pair.json").read_text())["link"].startswith("hub://pair?")
    assert token not in (warden.status / "pair.json").read_text()
    # A second drop, whoever wrote it, is refused and removed; .env stays as it was.
    (warden.drop / "apply.env").write_text(GOOD.replace("FAKE", "SWAPPED"))
    assert warden.tick()
    assert not (warden.drop / "apply.env").exists()
    assert (warden.config / ".env").read_text() == env


def test_the_page_cannot_hand_root_a_token_or_a_model_this_image_cannot_run(warden):
    for bad in (
        GOOD + "AGENT_API_TOKEN=" + "a" * 43 + "\n",
        GOOD.replace("anthropic", "ollama"),
        GOOD + "COMPOSE_FILE=evil.yml\n",
        GOOD + "ENGINE=subscription\nCLAUDE_CODE_OAUTH_TOKEN=tok$(id)\n",
        GOOD + "ENGINE=api\nCLAUDE_CODE_OAUTH_TOKEN=sk-ant-oat01-x\n",
    ):
        (warden.drop / "apply.env").write_text(bad)
        assert warden.tick()
        assert not (warden.config / ".env").exists()
        assert (warden.status / "apply-status").read_text() == "failed\n"
        assert not warden.marker.exists()


def test_a_link_left_by_the_page_is_never_followed(warden, tmp_path):
    target = tmp_path / "root-file"
    target.write_text("keep")
    (warden.drop / "apply.env").symlink_to(target)
    assert warden.tick()
    assert target.read_text() == "keep" and not (warden.config / ".env").exists()


def test_codes_within_the_window_then_setup_closes_by_itself(warden):
    (warden.drop / "apply.env").write_text(GOOD)
    warden.tick()
    _mark_now(warden)
    (warden.drop / "pair-seen").write_text("")
    warden.tick()
    assert not (warden.status / "pair.json").exists()  # shown: root's copy goes
    (warden.drop / "pair-request").write_text("")
    warden.tick()
    assert (warden.status / "pair.json").exists()
    (warden.drop / "state.json").write_text("{}")
    warden.clock_stub.now += drop.PAIRING_WINDOW + 1
    assert warden.tick() is False
    assert list(warden.drop.iterdir()) == []
    assert not (warden.status / "pair.json").exists()
    assert (warden.status / "closed").exists()
    # Started again (a reboot): nothing to do, ever.
    assert warden.run() == 0


def test_done_closes_setup_and_a_failed_start_is_said(warden):
    warden.agent_stub.up = False
    (warden.drop / "apply.env").write_text(GOOD)
    warden.healthy = lambda tries=1, pause=0: False
    warden.tick()
    assert (warden.status / "apply-status").read_text() == "failed\n"
    (warden.drop / "done").write_text("")
    assert warden.tick() is False
    assert (warden.status / "closed").exists()


def test_the_address_file_is_an_address_and_nothing_else(tmp_path):
    path = tmp_path / "address"
    for good in ("203.0.113.5", "lineup.example.com"):
        path.write_text(good + "\n")
        assert drop.read_address(path) == good
    for bad in ("", "203.0.113", "a b", "$(id)", "evil.com/x"):
        path.write_text(bad)
        with pytest.raises(drop.Refused):
            drop.read_address(path)


# --- the page in this deploy -----------------------------------------------------------


def test_the_page_offers_only_what_the_published_image_runs():
    assert web.COMPOSE_ONLY_PROVIDERS == [p for p in web.PROVIDERS if p != "ollama"]
    assert web.wizard.SUBSCRIPTION in web.COMPOSE_ONLY_PROVIDERS
    answers = {"model": {"provider": "ollama", "model": "m"}}
    with pytest.raises(web.BadAnswer):
        web.build_env(answers, address=ADDRESS, providers=web.COMPOSE_ONLY_PROVIDERS)


def test_the_published_image_has_claude_code_in_it():
    workflow = yaml.safe_load((ROOT / ".github" / "workflows" / "images.yml").read_text())
    build = next(
        s for s in workflow["jobs"]["agent"]["steps"] if "build-push-action" in s.get("uses", "")
    )
    args = dict(line.split("=", 1) for line in build["with"]["build-args"].split())
    assert set(args["EXTRAS"].split(",")) == web.wizard.PUBLISHED_EXTRAS
    assert "subscription" in web.wizard.PUBLISHED_EXTRAS
    pyproject = (ROOT / "pyproject.toml").read_text()
    assert re.search(r'^subscription = \["claude-agent-sdk', pyproject, flags=re.M)


TOKEN = "sk-ant-oat01-" + "Q" * 80
SUBSCRIPTION_ANSWERS = {
    "assistant_name": "Ada",
    "language": "fr",
    "timezone": "Europe/Paris",
    "model": {"provider": "claude-subscription", "subscription_token": TOKEN, "model": ""},
    "home": {"city": ""},
    "app": {},
    "telegram": {},
}


def test_the_subscription_needs_its_token_on_this_path_too():
    for model in (
        {"provider": "claude-subscription", "model": ""},
        {"provider": "claude-subscription", "subscription_token": "tok\nENGINE=api"},
        {"provider": "claude-subscription", "subscription_token": "tok$(id)"},
    ):
        with pytest.raises(web.BadAnswer) as error:
            web.build_env(
                {**SUBSCRIPTION_ANSWERS, "model": model},
                address=ADDRESS,
                providers=web.COMPOSE_ONLY_PROVIDERS,
            )
        assert error.value.field == "subscription_token"


def test_the_subscription_goes_from_the_page_to_the_agent_through_the_warden(warden, capsys):
    logged: list[str] = []
    warden.log = logged.append
    page = web.Setup(
        warden.drop,
        address=ADDRESS,
        status=warden.status,
        providers=web.COMPOSE_ONLY_PROVIDERS,
        clock=warden.clock_stub,
    )
    page.open()
    assert page.defaults()["providers"] == web.COMPOSE_ONLY_PROVIDERS
    status, _ = page.apply(SUBSCRIPTION_ANSWERS)
    assert status == 200
    dropped = warden.drop / "apply.env"
    assert stat.S_IMODE(dropped.stat().st_mode) == 0o600
    assert "AGENT_API_TOKEN" not in dropped.read_text()  # root makes it

    assert warden.tick()
    _mark_now(warden)
    assert not dropped.exists()
    env = dict(
        line.split("=", 1)
        for line in (warden.config / ".env").read_text().splitlines()
        if "=" in line and not line.startswith("#")
    )
    assert env["ENGINE"] == "subscription" and env["CLAUDE_CODE_OAUTH_TOKEN"] == TOKEN
    assert env["LLM_PROVIDER"] == "anthropic" and "LLM_API_KEY" not in env
    assert env["COMPOSE_FILE"] == "docker-compose.yml:compose/deploy.yml"  # no other container
    info = (warden.config / ".env").stat()
    assert stat.S_IMODE(info.st_mode) == 0o640 and info.st_gid == GID  # root's, the agent reads
    assert (warden.status / "apply-status").read_text() == "ready\n"

    # Never written anywhere else, never logged, never shown to the page.
    for path in [*warden.status.iterdir(), *warden.drop.iterdir()]:
        assert TOKEN not in path.read_text(errors="replace"), path.name
    assert not any(TOKEN in line for line in logged)
    assert TOKEN not in capsys.readouterr().out


def test_the_chatgpt_plan_goes_through_the_warden_without_a_model_or_a_secret(warden):
    page = web.Setup(
        warden.drop,
        address=ADDRESS,
        status=warden.status,
        providers=web.COMPOSE_ONLY_PROVIDERS,
        clock=warden.clock_stub,
    )
    page.open()
    answers = {**SUBSCRIPTION_ANSWERS, "model": {"provider": "chatgpt-subscription"}}
    assert page.apply(answers)[0] == 200
    assert warden.tick()
    env = dict(
        line.split("=", 1)
        for line in (warden.config / ".env").read_text().splitlines()
        if "=" in line and not line.startswith("#")
    )
    assert (env["ENGINE"], env["LLM_PROVIDER"]) == ("chatgpt-subscription", "openai")
    assert "LLM_MODEL" not in env and "EXTRAS" not in env


def test_a_restart_after_an_unused_hour_gives_a_new_code_never_after_answers(tmp_path):
    clock = Clock()
    setup = web.Setup(tmp_path / "state", address=ADDRESS, clock=clock)
    first = setup.open()
    clock.now += web.WINDOW + 1
    assert setup.closed() == "expired"
    again = web.Setup(tmp_path / "state", address=ADDRESS, clock=clock)
    assert again.reopen_if_unused()
    second = again.open()
    assert second and second != first and again.closed() is None
    # Once answers were taken, a restart opens nothing.
    again.state["applied_at"] = clock.now
    again._save()
    clock.now += web.WINDOW + 1
    third = web.Setup(tmp_path / "state", address=ADDRESS, clock=clock)
    assert not third.reopen_if_unused()
    assert third.open() is None


def test_the_code_goes_to_the_containers_log_only(tmp_path, capsys):
    address = tmp_path / "address"
    address.write_text(ADDRESS + "\n")
    status = tmp_path / "status"
    status.mkdir()
    (status / "closed").write_text("setup is done\n")
    args = ["--state", str(tmp_path / "state"), "--address-file", str(address)]
    assert web.main([*args, "--status", str(status), "--compose-only"]) == 0
    assert "setup is done" in capsys.readouterr().out  # closed by the warden: nothing served
