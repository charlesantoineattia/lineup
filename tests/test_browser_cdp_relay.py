"""The browser-cdp relay (compose/browser/browser-cdp.sh): Chrome's control port relayed to
the agent alone, from the browser's network, and started again in the browser's new network
when the browser restarts without it."""

import shutil
import subprocess
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "compose" / "browser" / "browser-cdp.sh"
COMPOSE = yaml.safe_load((ROOT / "compose" / "browser.yml").read_text())


def run_relay(
    tmp_path: Path, addresses: list[str], restart_seconds: str = "0", timeout: float = 5
) -> subprocess.CompletedProcess:
    """The relay's script with stand-ins for `ip` (the network's addresses, one answer per
    call, the last one repeated) and socat (which records its arguments)."""
    sh = shutil.which("sh")
    if sh is None:
        pytest.skip("no POSIX shell")
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    answers = tmp_path / "answers"
    answers.write_text("\n".join(addresses) + "\n")
    (bin_dir / "ip").write_text(
        "#!/bin/sh\n"
        f'a=$(head -n 1 "{answers}")\n'
        f'[ "$(wc -l < "{answers}")" -gt 1 ] && sed -i.bak 1d "{answers}"\n'
        "echo '1: lo    inet 127.0.0.1/8 scope host lo'\n"
        '[ -n "$a" ] && echo "2: eth0    inet $a/24 brd 10.89.42.255 scope global eth0"\n'
        "exit 0\n"
    )
    record = tmp_path / "socat"
    (bin_dir / "socat").write_text(f'#!/bin/sh\necho "$@" > "{record}"\nexec sleep 30\n')
    for tool in ("ip", "socat"):
        (bin_dir / tool).chmod(0o755)
    try:
        return subprocess.run(
            [sh, str(SCRIPT)],
            env={
                "PATH": f"{bin_dir}:/usr/bin:/bin",
                "CDP_WATCH_SECONDS": "1",
                "CDP_RESTART_SECONDS": restart_seconds,
            },
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout.decode() if isinstance(exc.stdout, bytes) else exc.stdout or ""
        return subprocess.CompletedProcess(exc.cmd, -1, out, "")


def test_the_relay_serves_the_agent_alone_on_the_browsers_address(tmp_path):
    done = run_relay(tmp_path, ["10.89.42.10"])

    assert done.returncode == -1  # still relaying
    assert (tmp_path / "socat").read_text().split() == [
        "TCP-LISTEN:9223,fork,reuseaddr,bind=10.89.42.10,range=10.89.42.20/32",
        "TCP:127.0.0.1:9222",
    ]


def test_the_relay_starts_again_when_the_browser_restarts(tmp_path):
    done = run_relay(tmp_path, ["10.89.42.10", "10.89.42.10", ""])

    assert done.returncode == 1
    assert "the browser restarted" in done.stdout


def test_the_relay_waits_for_the_browser_to_come_back_before_starting_again(tmp_path):
    # Started again by Docker while the browser is still down, it would fail for good.
    waiting = run_relay(tmp_path, ["10.89.42.10", ""], restart_seconds="30", timeout=4)

    assert waiting.returncode == -1
    assert "starting again in 30s" in waiting.stdout


def test_outside_the_browsers_network_the_relay_never_starts(tmp_path):
    done = run_relay(tmp_path, [""])

    assert done.returncode == 1
    assert not (tmp_path / "socat").exists()


def test_the_relay_starts_after_the_browser_in_its_network():
    relay = COMPOSE["services"]["browser-cdp"]

    assert relay["network_mode"] == "service:browser"
    assert relay["entrypoint"] == ["/bin/sh", "/opt/agent/browser-cdp.sh"]
    assert "./compose/browser/browser-cdp.sh:/opt/agent/browser-cdp.sh:ro" in relay["volumes"]
    assert relay["depends_on"] == {"browser": {"condition": "service_started"}}
    assert relay["restart"] == "unless-stopped"
    assert "ports" not in relay and "command" not in relay
