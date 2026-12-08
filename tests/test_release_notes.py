"""A release's notes for the people who use it (release-notes/, docs/updates.md): every file
is valid, a bad one is refused for a reason a person understands, and the draft comes from
the pull requests merged since the last tag."""

from __future__ import annotations

import importlib.util
import json
import subprocess
from pathlib import Path

import pytest

from lineup_agent import __version__
from lineup_agent.release_notes import LANGUAGES, lines, parse, problems

ROOT = Path(__file__).resolve().parent.parent
GOOD = {
    "version": "1.4.0",
    "notes": {
        "en": ["Your server updates itself.", "Clearer settings.", "Faster answers."],
        "fr": ["Ton serveur se met à jour.", "Des réglages plus clairs.", "Plus rapide."],
        "es": ["Tu servidor se actualiza.", "Ajustes más claros.", "Más rápido."],
        "zh-Hans": ["服务器会自动更新。", "设置更清晰。", "回答更快。"],
    },
}


def _script(name: str):
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.mark.parametrize("path", sorted((ROOT / "release-notes").glob("*.json")), ids=str)
def test_every_release_has_valid_notes(path):
    assert problems(json.loads(path.read_text()), path.stem) == []


def test_the_releases_since_notes_began_all_have_theirs():
    for version in ("1.1.0", "1.2.0", "1.3.0", __version__):
        assert (ROOT / "release-notes" / f"{version}.json").is_file(), version


def _with(**changes) -> dict:
    data = json.loads(json.dumps(GOOD))
    for language, items in changes.items():
        data["notes"][language.replace("_", "-")] = items
    return data


@pytest.mark.parametrize(
    ("data", "said"),
    [
        ({**GOOD, "draft": True}, "draft"),
        ({**GOOD, "version": "1.4"}, "version"),
        ({**GOOD, "notes": {k: v for k, v in GOOD["notes"].items() if k != "es"}}, "no es"),
        (_with(en=["One.", "Two."]), "3 to 6 lines"),
        (_with(en=["a"] * 7), "3 to 6 lines"),
        (_with(en=["Merged the API refactor.", "Two.", "Three."]), "developers"),
        (_with(fr=["Voir https://example.com", "Deux.", "Trois."]), "markup"),
        (_with(en=["**Bold** news.", "Two.", "Three."]), "markup"),
        (_with(en=["x" * 161, "Two.", "Three."]), "160"),
        (_with(en=["One\nmore.", "Two.", "Three."]), "line break"),
        (_with(en=["One.", "Two.", "Three.", "Four."]), "not as many"),
        (_with(zh_Hans=["", "设置更清晰。", "回答更快。"]), "empty"),
    ],
)
def test_a_bad_file_is_refused_for_a_reason(data, said):
    found = problems(data)
    assert any(said in line for line in found), found


def test_the_other_version_than_the_files_name_is_refused():
    assert problems(GOOD, "1.5.0") == ["version: 1.4.0, not 1.5.0"]
    with pytest.raises(ValueError):
        parse(json.dumps(GOOD), "1.5.0")


def test_the_users_language_else_its_base_else_english():
    notes = parse(json.dumps(GOOD))
    assert lines(notes, "fr")[0] == "Ton serveur se met à jour."
    assert lines(notes, "zh-Hant")[0] == "服务器会自动更新。"
    assert lines(notes, "de")[0] == "Your server updates itself."
    assert set(LANGUAGES) == {"en", "fr", "es", "zh-Hans"}


def test_the_draft_comes_from_the_merged_features_and_fixes():
    drafted = _script("release_notes").drafted(
        [
            "feat(hub): choose the main chat channels from the app (#132)",
            "chore(release): 1.4.0",
            "fix(deploy): tell a server on a private address that it cannot open (#129)",
            "docs: a typo",
            "feat(web): the web app in English (#134)",
        ]
    )
    assert drafted == [
        "Choose the main chat channels from the app.",
        "The web app in English.",
        "Tell a server on a private address that it cannot open.",
    ]


def test_a_drafted_file_is_refused_until_a_person_edits_it(tmp_path):
    repo = tmp_path / "repo"
    repo.mkdir()

    def git(*args):
        subprocess.run(["git", *args], cwd=repo, check=True, capture_output=True)  # noqa: S603, S607

    git("init", "-q")
    git(
        "-c",
        "user.email=sam@example.com",
        "-c",
        "user.name=Sam",
        "commit",
        "-q",
        "--allow-empty",
        "-m",
        "feat: first",
    )
    git("tag", "v1.0.0")
    git(
        "-c",
        "user.email=sam@example.com",
        "-c",
        "user.name=Sam",
        "commit",
        "-q",
        "--allow-empty",
        "-m",
        "feat(app): a new screen (#2)",
    )
    script = _script("release_notes")
    out = script.draft("1.1.0", None, repo)
    data = json.loads(out.read_text())
    assert data["draft"] is True and data["notes"]["fr"] == ["A new screen."]
    assert script.check(["1.1.0"], repo / "release-notes")


def test_the_github_release_says_the_notes_in_every_language():
    text = _script("release_notes").body("1.3.0")
    assert text.startswith("### English\n\n- On a Hostinger server")
    assert "### Français" in text and "### Español" in text and "### 简体中文" in text
    workflow = (ROOT / ".github" / "workflows" / "images.yml").read_text()
    # Made once every image is published, from those notes.
    assert "needs: image" in workflow and "scripts/release_notes.py body" in workflow


def test_a_tag_without_valid_notes_is_refused():
    check = _script("release_check")
    assert check.problems(f"v{__version__}") == []
    assert any("release-notes/9.0.0.json" in line for line in check.problems("v9.0.0"))
    workflow = (ROOT / ".github" / "workflows" / "images.yml").read_text()
    assert "scripts/release_check.py" in workflow
