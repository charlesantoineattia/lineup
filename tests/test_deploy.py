"""The server install (deploy/, docs/install.md): scripts that run as root stay plain POSIX
sh, clean for shellcheck, and never use a fixed path in /tmp; the cloud config parses and
carries no secret; the pieces name each other right."""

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
    }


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


def test_the_service_runs_the_command_the_install_links():
    unit = (DEPLOY / "lineup.service").read_text()
    script = (DEPLOY / "install.sh").read_text()
    assert "ExecStart=/usr/local/bin/lineup start --boot" in unit
    assert 'ln -sf "$LINEUP_DIR/deploy/lineup" /usr/local/bin/lineup' in script
    assert "WantedBy=multi-user.target" in unit and "After=docker.service" in unit
