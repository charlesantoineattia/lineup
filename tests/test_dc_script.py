"""scripts/dc: docker compose with the .env file, or through Doppler when it is set up for
the folder. docker and doppler are stand-in scripts that log how they were called."""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
LOGGER = """#!/bin/sh
echo "{name} $*" >> "$(dirname "$0")/calls.log"
"""
# `doppler configure get <option> --plain` answers from a file per option, empty otherwise.
DOPPLER = """#!/bin/sh
here="$(dirname "$0")"
if [ "$1" = configure ]; then
  cat "$here/configure-$3" 2>/dev/null || true
  exit 0
fi
echo "doppler $*" >> "$here/calls.log"
"""

pytestmark = pytest.mark.skipif(not shutil.which("sh"), reason="needs a POSIX shell")


class Folder:
    def __init__(self, tmp: Path) -> None:
        self.repo = tmp / "repo"
        self.bin = tmp / "bin"
        (self.repo / "scripts").mkdir(parents=True)
        self.bin.mkdir()
        shutil.copy(ROOT / "scripts" / "dc", self.repo / "scripts" / "dc")
        self.tool("docker", LOGGER.format(name="docker"))

    def tool(self, name: str, text: str) -> None:
        (self.bin / name).write_text(text)
        os.chmod(self.bin / name, 0o700)

    def run(self, *args: str, **env: str) -> tuple[list[str], str]:
        log = self.bin / "calls.log"
        log.unlink(missing_ok=True)
        base = {k: v for k, v in os.environ.items() if k != "DOPPLER_TOKEN"}
        base["PATH"] = f"{self.bin}{os.pathsep}/usr/bin{os.pathsep}/bin"
        done = subprocess.run(
            ["sh", str(self.repo / "scripts" / "dc"), *args],
            cwd=self.bin,  # it finds the stack's folder by itself
            check=True,
            env={**base, **env},
            capture_output=True,
            text=True,
        )
        return (log.read_text().splitlines() if log.exists() else []), done.stderr


@pytest.fixture
def folder(tmp_path):
    return Folder(tmp_path)


def test_with_a_env_file_it_is_plain_docker_compose(folder):
    (folder.repo / ".env").write_text("A=1\n")
    assert folder.run("up", "-d") == (["docker compose up -d"], "")


def test_without_doppler_it_is_plain_docker_compose(folder):
    assert folder.run("ps")[0] == ["docker compose ps"]


def test_a_doppler_cli_with_nothing_set_up_here_is_left_alone(folder):
    folder.tool("doppler", DOPPLER)
    (folder.bin / "configure-token").write_text("dp.ct.personal-login\n")
    assert folder.run("ps")[0] == ["docker compose ps"]


@pytest.mark.parametrize("setup", ["env", "project", "service-token"])
def test_with_doppler_set_up_the_settings_are_mounted_as_an_ephemeral_env(folder, setup):
    folder.tool("doppler", DOPPLER)
    env = {}
    if setup == "env":
        env["DOPPLER_TOKEN"] = "dp.st.example"
    elif setup == "project":
        (folder.bin / "configure-project").write_text("home\n")
    else:
        (folder.bin / "configure-token").write_text("dp.st.example\n")
    calls, _ = folder.run("up", "-d", "--build", **env)
    assert calls == ["doppler run --mount .env --format env -- docker compose up -d --build"]


def test_a_env_file_wins_over_doppler_and_says_so(folder):
    folder.tool("doppler", DOPPLER)
    (folder.repo / ".env").write_text("A=1\n")
    calls, said = folder.run("ps", DOPPLER_TOKEN="dp.st.example")
    assert calls == ["docker compose ps"] and "using .env, not Doppler" in said
