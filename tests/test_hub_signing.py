import shutil
import subprocess
from datetime import datetime

import pytest

from intelligent_home_agent.hub_signing import (
    KEY_FILE,
    NAMESPACE,
    SIGNER,
    HandoffKey,
    NotRescopable,
    canonical,
    continued_note,
    field,
    load_key,
    machines_folder,
    public_path,
    rescoped_note,
    signed_note,
    starts_over,
)
from intelligent_home_agent.tools.assistant_reminders import parse

NOTE = (
    "---\r\n"
    "title:  Review acme/widgets #4  \n"
    "from: iphone\n"
    "for: mac\n"
    "run: now\n"
    "scope: review\n"
    "repo: acme/widgets\n"
    "pr: https://github.com/acme/widgets/pull/4\n"
    "note:has: colons\n"
    "---\n"
    "\n"
    "## Goal\n"
    "\n"
    "Review it.   \n"
    " \t\n"
    "---\n"
    "## Run on pc, 2026-11-30 10:00 · done\n"
    "\n"
    "Report, never signed.\n"
    "## Replies\n"
    "\n"
    "- 2026-11-30 10:05 · iphone: go"
)
STAMP = datetime(2026, 11, 26, 10, 0)


def test_canonical_mirrors_the_runner():
    assert canonical(NOTE).decode() == (
        "for: mac\n"
        "from: iphone\n"
        "run: now\n"
        "scope: review\n"
        "repo: acme/widgets\n"
        "branch: \n"
        "title: Review acme/widgets #4\n"
        "pr: https://github.com/acme/widgets/pull/4\n"
        "---\n"
        "## Goal\n"
        "Review it.   \n"
        "---\n"
        "## Replies\n"
        "- 2026-11-30 10:05 · iphone: go\n"
    )


def test_field_reads_the_front_matter_only():
    assert field(NOTE, "note") == "has: colons"
    assert field(NOTE, "branch") == ""
    assert field("title: x\n", "title") == ""


def test_the_key_is_made_once_and_kept_private(tmp_path):
    path = tmp_path / "hub" / "handoff-key"
    key = HandoffKey(path)
    assert path.stat().st_mode & 0o777 == 0o600
    again = HandoffKey(path)
    assert again.public_line == key.public_line
    assert key.public_line.startswith("ssh-ed25519 ") and key.public_line.endswith(" lineup\n")
    assert key.trust_command.endswith(f"handoff.sh trust lineup {key.fingerprint}")


def test_the_hub_and_the_assistant_share_one_key(tmp_path):
    key = load_key(tmp_path)
    assert load_key(str(tmp_path)) is key and key.path == (tmp_path / KEY_FILE).resolve()


def test_a_key_made_meanwhile_by_another_process_is_the_one_kept(tmp_path, monkeypatch):
    path = tmp_path / "k"
    first = HandoffKey(path)
    monkeypatch.setattr(type(path), "exists", lambda self: False)
    assert HandoffKey(path).public_line == first.public_line


def test_a_signature_verifies_and_breaks_with_the_text(tmp_path):
    key = HandoffKey(tmp_path / "k")
    signature = key.sign(canonical(NOTE))
    signed = NOTE.replace("---\n\n", f"signed_by: {SIGNER}\nsignature: {signature}\n---\n\n", 1)
    assert key.signs(signed)
    assert not key.signs(signed.replace("Review it.", "Push it."))
    assert not key.signs(signed.replace("scope: review", "scope: push"))
    assert not key.signs(signed.replace("for: mac", "for: windows"))
    assert not HandoffKey(tmp_path / "other").signs(signed)
    assert not key.verifies(b"x", "not base64!")
    # Another signer's name over the same signature is not the hub's.
    assert not key.signs(signed.replace(f"signed_by: {SIGNER}", "signed_by: mac"))


def test_the_public_key_sits_next_to_the_computers_keys():
    assert machines_folder("handoffs") == "machines"
    assert machines_folder("/sync/handoffs/") == "sync/machines"
    assert public_path("handoffs") == "machines/lineup.pub"


def _came_back(key: HandoffKey, status: str = "needs-you") -> str:
    note = (
        "---\ntitle: Set the secrets\nfrom: iphone\nfor: mac\nrun: now\nscope: push\n"
        "repo: none\nbranch: none\n---\n\n## Goal\n\nAdd two secrets and redeploy.\n"
    )
    signed = signed_note(key, note)
    report = "\n## Run on mac, 2026-11-26 09:40 · needs-you\n\nThe scope push forbids it.\n"
    return signed.replace("branch: none", f"branch: none\nstatus: {status}\nrun_by: mac") + report


def test_a_run_signed_again_opens_exactly_one_more_attempt(tmp_path):
    key = HandoffKey(tmp_path / "k")
    text = _came_back(key)
    assert key.signs(text)
    note = rescoped_note(key, text, "ops", STAMP, "iphone", "Go ahead", language="en")
    meta, _ = parse(note)
    assert (meta["scope"], meta["status"], meta["signed_by"]) == ("ops", "queued", "lineup")
    assert key.signs(note)
    assert note.endswith(
        "## Replies\n\n- 2026-11-26 10:00 · iphone: Scope changed from push to ops: the note is "
        "signed again with this scope, which replaces the previous one. Go ahead\n"
    )
    assert not starts_over(text, note) and meta["run_by"] == "mac"


def test_a_run_given_another_repo_starts_over(tmp_path):
    key = HandoffKey(tmp_path / "k")
    text = _came_back(key, "failed")
    note = rescoped_note(key, text, None, STAMP, "nova", repo="acme/widgets", language="en")
    meta, _ = parse(note)
    assert starts_over(text, note) and "run_by" not in meta and "status: queued" in note
    assert "Run again with the repo acme/widgets instead of none:" in note
    closed = continued_note(text, "2026-11-26-x", STAMP, "nova", "en")
    assert parse(closed)[0]["closed"] == "2026-11-26 10:00"
    assert "Continued in 2026-11-26-x" in closed


@pytest.mark.parametrize(
    ("change", "field_name"),
    [
        ({"scope": "push"}, "scope"),
        ({"scope": "all"}, "scope"),
        ({"scope": "review"}, "scope"),
        ({"repo": "widgets"}, "repo"),
        ({"repo": "none"}, "repo"),
        ({"branch": "a..b"}, "branch"),
    ],
)
def test_a_rescope_is_checked(tmp_path, change, field_name):
    key = HandoffKey(tmp_path / "k")
    text = _came_back(key)
    args = {"scope": None, **change}
    scope = args.pop("scope")
    with pytest.raises(NotRescopable) as refused:
        rescoped_note(key, text, scope, STAMP, "iphone", **args)
    assert refused.value.field == field_name


@pytest.mark.parametrize("status", ["queued", "running", "done"])
def test_only_a_run_that_came_back_asking_or_failed_is_signed_again(tmp_path, status):
    key = HandoffKey(tmp_path / "k")
    with pytest.raises(NotRescopable) as refused:
        rescoped_note(key, _came_back(key, status), "ops", STAMP, "iphone")
    assert refused.value.field is None


def test_a_note_the_hub_did_not_sign_as_it_is_is_never_signed_again(tmp_path):
    key = HandoffKey(tmp_path / "k")
    changed = _came_back(key).replace("redeploy", "delete everything")
    with pytest.raises(NotRescopable):
        rescoped_note(key, changed, "ops", STAMP, "iphone")
    other = HandoffKey(tmp_path / "other")
    with pytest.raises(NotRescopable):
        rescoped_note(key, _came_back(other), "ops", STAMP, "iphone")


@pytest.mark.skipif(shutil.which("ssh-keygen") is None, reason="needs ssh-keygen")
def test_ssh_keygen_accepts_the_signature_and_the_fingerprint(tmp_path):
    key = HandoffKey(tmp_path / "k")
    public = tmp_path / "lineup.pub"
    public.write_text(key.public_line)
    printed = subprocess.run(
        ["ssh-keygen", "-lf", str(public)], capture_output=True, text=True, check=True
    )
    assert printed.stdout.split()[1] == key.fingerprint
    message = canonical(NOTE)
    signature = key.sign(message)
    armored = tmp_path / "note.sig"
    folded = "\n".join(signature[i : i + 70] for i in range(0, len(signature), 70))
    armored.write_text(f"-----BEGIN SSH SIGNATURE-----\n{folded}\n-----END SSH SIGNATURE-----\n")
    trusted = tmp_path / "trusted"
    kind, blob = key.public_line.split()[:2]
    trusted.write_text(f'{SIGNER} namespaces="{NAMESPACE}" {kind} {blob}\n')
    verify = [
        "ssh-keygen", "-Y", "verify", "-f", str(trusted), "-I", SIGNER, "-n", NAMESPACE,
        "-s", str(armored),
    ]  # fmt: skip
    assert subprocess.run(verify, input=message, capture_output=True).returncode == 0
    assert subprocess.run(verify, input=message + b"x", capture_output=True).returncode != 0
