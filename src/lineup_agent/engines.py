"""The subscription engines of the server, one per model (ENGINE=subscription).

The chat's turns run on one model, the server's own model calls (a web search, a scan to
read) on smaller ones: each gets the user's Claude plan first and the API only when the
plan can't take it (engine.subscription_first). None when the subscription is off, or
when the Agent SDK isn't installed (the "subscription" extra): the API takes everything.
They share one Claude Code, installed at the first start (engine_cli.py, engine_program).
"""

from __future__ import annotations

import logging
from pathlib import Path

from lineup_agent.config import Settings
from lineup_agent.engine import ClaudeCodeEngine, sdk_installed
from lineup_agent.engine_cli import CLAUDE_CODE, Program

log = logging.getLogger(__name__)

MISSING_SDK = (
    "ENGINE=subscription needs the Claude Agent SDK, which isn't installed: "
    'pip install ".[subscription]", or with Docker EXTRAS=documents,subscription in .env '
    "and docker compose up -d --build (docs/subscription.md)."
)

_ENGINES: dict[tuple[str, str], ClaudeCodeEngine] = {}
_PROGRAMS: dict[tuple[str, str], Program] = {}


def config_dir(settings: Settings) -> Path:
    """Claude Code's own files (its config, its transcripts), with what the agent keeps.
    Never the CLAUDE_CONFIG_DIR of the shell that starts the agent: that one is the user's
    own Claude Code, whose settings and sessions are not the agent's."""
    return Path(settings.data_dir) / "claude"


def engines_dir(settings: Settings) -> Path:
    """Where the engines' programs are installed, on the data volume (engine_cli.py)."""
    return Path(settings.data_dir) / "engines"


def check_subscription(settings: Settings) -> None:
    """Said once at startup. With an API key the agent still works without the SDK, on
    the API alone; without a key nothing could answer, so it doesn't start."""
    if not settings.subscription_enabled or sdk_installed():
        return
    if settings.llm_api_key is None:
        raise RuntimeError(MISSING_SDK + " Or set LLM_API_KEY and ENGINE=api.")
    log.warning("%s Until then the API answers everything.", MISSING_SDK)


def engine_program(settings: Settings) -> Program | None:
    """The program the configured engine runs, to install at startup; None without one."""
    if not settings.subscription_enabled or not sdk_installed():
        return None
    root = engines_dir(settings)
    key = (CLAUDE_CODE.name, str(root))
    if key not in _PROGRAMS:
        _PROGRAMS[key] = Program(CLAUDE_CODE, root)
    return _PROGRAMS[key]


def subscription_engine(settings: Settings, model: str) -> ClaudeCodeEngine | None:
    token = settings.claude_code_oauth_token
    program = engine_program(settings)
    if program is None or token is None:
        return None
    folder = config_dir(settings)
    key = (model, str(folder))
    if key not in _ENGINES:
        _ENGINES[key] = ClaudeCodeEngine(
            model=model, token=token.get_secret_value(), config_dir=folder, program=program
        )
    return _ENGINES[key]
