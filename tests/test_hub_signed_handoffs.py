"""Handoffs the hub signs (HUB_SIGNING, docs/hub.md "Handoffs that run by themselves")."""

from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from intelligent_home_agent import main
from intelligent_home_agent.config import get_settings
from intelligent_home_agent.hub_assistant import router as assistant_router
from intelligent_home_agent.hub_cache import HubCache
from intelligent_home_agent.hub_signing import HandoffKey
from intelligent_home_agent.tools.assistant_notes import with_field
from intelligent_home_agent.tools.assistant_reminders import parse
from tests.test_hub_cache import env  # noqa: F401 (fixture)
from tests.test_hub_notes import (  # noqa: F401 (fixtures)
    BASE,
    H,
    assert_error,
    github,
    hub,
    note,
)

PR_LINK = "https://github.com/acme/widgets/pull/4"


@pytest.fixture
def signed(hub, tmp_path):  # noqa: F811
    hub.app.include_router(assistant_router)
    hub.app.state.settings = SimpleNamespace(language="en", assistant_name="Nova")
    hub.key = HandoffKey(tmp_path / "hub" / "handoff-key")
    hub.app.state.handoff_key = hub.key
    return hub


async def _rewrite(hub, path: str, **fields: str) -> None:  # noqa: F811
    meta, body = parse(hub.github.text(path))
    hub.github.set(path, note({**meta, **fields}, body))
    await hub.cache.refresh_paths([path])


async def _launch(hub, note_id: str, body: dict):  # noqa: F811
    """``POST /handoffs/{id}/launch`` made against the version shown, as the apps send it."""
    rev = hub.rev(f"{H}{note_id}.md")
    return await hub.call("POST", f"/handoffs/{note_id}/launch", body, **{"If-Match": f'"{rev}"'})


def attempts(text: str) -> int:
    """The runner's ``attempt``: the reply lines under ``## Replies``."""
    count, on = 0, False
    for text_line in text.split("\n"):
        if text_line == "## Replies":
            on = True
        elif on and text_line.startswith("## "):
            on = False
        elif on and text_line.startswith("- "):
            count += 1
    return count


async def _came_back(hub, scope: str = "push", status: str = "needs-you", **extra) -> str:  # noqa: F811
    """A run the hub signed whose computer stopped on ``status``, as the runner leaves it."""
    body = {
        "title": "Set the secrets",
        "goal": "Add two secrets in production and redeploy.",
        "next_steps": "n",
        "for": "mac",
        "run": "now",
        "scope": scope,
        **extra,
    }
    created = (await hub.call("POST", "/handoffs", body)).json()["handoff"]
    path = f"{H}{created['id']}.md"
    report = "\n\n## Run on mac, 2026-11-26 09:40 · needs-you\n\nThe scope push forbids it.\n"
    text = with_field(hub.github.text(path), "status", status).rstrip("\n") + report
    hub.github.set(path, with_field(with_field(text, "run_by", "mac"), "session", "s1"))
    await hub.cache.refresh_paths([path])
    return created["id"]


# --- Signing off -------------------------------------------------------------------------


async def test_a_hub_that_signs_nothing_launches_nothing(hub):  # noqa: F811
    assert_error(await hub.get("/handoff-key"), 404, "not_found")
    launch = await hub.call("POST", "/handoffs/2026-11-26-plain/launch", {"for": "mac"})
    assert_error(launch, 404, "not_found")
    body = {"title": "t", "goal": "g", "next_steps": "n", "for": "mac", "run": "now"}
    assert_error(await hub.call("POST", "/handoffs", body), 422, "invalid", "run")
    assert hub.github.writes() == []


# --- Signed notes ------------------------------------------------------------------------


async def test_a_handoff_that_runs_by_itself_is_signed_by_the_hub(signed):
    body = {
        "title": "Review widgets #4",
        "repo": "acme/widgets",
        "goal": "Review.",
        "next_steps": "Post the review.",
        "for": "windows",
        "scope": "review",
        "pr": PR_LINK,
        "run": "now",
    }
    answer = await signed.call("POST", "/handoffs", body)
    assert answer.status_code == 201, answer.text
    item = answer.json()["handoff"]
    assert item["signed"] is True and item["editable"] is False
    text = signed.github.text(f"{H}2026-11-26-review-widgets-4.md")
    meta, _ = parse(text)
    assert (meta["run"], meta["for"], meta["scope"], meta["pr"]) == (
        "now",
        "windows",
        "review",
        PR_LINK,
    )
    assert meta["signed_by"] == "lineup" and signed.key.signs(text)
    # Where each computer finds the key it trusts once.
    assert signed.github.text("machines/lineup.pub") == signed.key.public_line
    shown = (await signed.get("/handoff-key")).json()
    assert (shown["signer"], shown["fingerprint"]) == ("lineup", signed.key.fingerprint)
    assert shown["trust"].endswith(f"handoff.sh trust lineup {signed.key.fingerprint}")


async def test_the_key_is_published_once(signed):
    await signed.get("/handoff-key")
    await signed.get("/handoff-key")
    published = [c for c in signed.github.writes() if "machines/lineup.pub" in c]
    assert len(published) == 1


@pytest.mark.parametrize(
    ("extra", "field"),
    [
        ({"run": "now"}, "for"),
        ({"run": "tomorrow", "for": "mac"}, "run"),
        ({"scope": "review"}, "pr"),
        ({"pr": "https://github.com/acme/widgets/issues/4"}, "pr"),
        ({"pr": "https://evil.example.com/acme/widgets/pull/4"}, "pr"),
    ],
)
async def test_a_run_or_a_pr_is_checked(signed, extra, field):
    body = {"title": "t", "goal": "g", "next_steps": "n", **extra}
    assert_error(await signed.call("POST", "/handoffs", body), 422, "invalid", field)
    assert signed.github.writes() == []


async def test_a_handoff_can_run_by_itself_later(signed):
    body = {"title": "Night", "goal": "g", "next_steps": "n", "for": "mac"}
    body["run"] = "2026-11-27 02:00"
    answer = await signed.call("POST", "/handoffs", body)
    assert answer.status_code == 201, answer.text
    item = answer.json()["handoff"]
    assert (item["run"], item["scope"], item["signed"], item["launchable"]) == (
        "2026-11-27 02:00",
        "read",
        True,
        True,
    )
    assert item["editable"] is False
    assert signed.key.signs(signed.github.text(f"{H}{item['id']}.md"))


@pytest.mark.parametrize("run", ["2026-11-26 09:59", "2026-02-30 08:00", "2026-11-27T02:00", 3])
async def test_a_run_later_is_a_real_time_still_to_come(signed, run):
    body = {"title": "t", "goal": "g", "next_steps": "n", "for": "mac", "run": run}
    assert_error(await signed.call("POST", "/handoffs", body), 422, "invalid", "run")
    launch = await _launch(signed, "2026-11-26-plain", {"for": "mac", "run": run})
    assert_error(launch, 422, "invalid", "run")


# --- Launch ------------------------------------------------------------------------------


async def test_a_plain_handoff_is_launched_on_a_computer_signed_by_the_hub(signed):
    path = f"{H}2026-11-26-plain.md"
    before = (await signed.get("/handoffs/2026-11-26-plain")).json()["handoff"]
    assert (before["launchable"], before["editable"]) == (True, True)
    launch = {"for": "mac", "run": "now", "scope": "push"}
    answer = await _launch(signed, "2026-11-26-plain", launch)
    assert answer.status_code == 200, answer.text
    item = answer.json()["handoff"]
    assert (item["for"], item["run"], item["scope"], item["signed"]) == ("mac", "now", "push", True)
    # It runs now: from here on it is changed on its computer only.
    assert (item["launchable"], item["editable"]) == (False, False)
    text = signed.github.text(path)
    assert signed.key.signs(text) and parse(text)[1] == before["body"]
    again = await _launch(signed, "2026-11-26-plain", {"for": "windows"})
    assert_error(again, 409, "runs_by_itself")


async def test_a_launch_is_made_against_the_version_shown(signed):
    url = "/handoffs/2026-11-26-plain/launch"
    launch = {"for": "mac", "run": "now", "scope": "read"}
    for headers in ({}, {"If-Match": "*"}):
        answer = await signed.call("POST", url, launch, **headers)
        assert_error(answer, 428, "precondition_required")
    stale = await signed.call("POST", url, launch, **{"If-Match": '"0000"'})
    assert_error(stale, 412, "changed_elsewhere")
    assert "signed_by" not in parse(signed.github.text(f"{H}2026-11-26-plain.md"))[0]


async def test_a_launch_that_runs_never_keeps_a_scope_it_was_not_given(signed):
    path = f"{H}2026-11-26-plain.md"
    await _rewrite(signed, path, scope="ops")
    answer = await _launch(signed, "2026-11-26-plain", {"for": "mac", "run": "now"})
    assert answer.status_code == 200, answer.text
    text = signed.github.text(path)
    assert parse(text)[0]["scope"] == "read" and signed.key.signs(text)


@pytest.mark.parametrize(
    "head",
    [
        "for: mac\nfor: windows",
        "repo: acme/widgets\nrepo : evil/x",
        "--- x\nrepo: evil/x",
        "title: t\t",
    ],
)
async def test_the_hub_never_signs_a_note_read_two_ways(signed, head):
    path = f"{H}2026-11-26-plain.md"
    signed.github.set(path, f"---\n{head}\nfrom: iphone\n---\n\n## Goal\n\ng\n")
    await signed.cache.refresh_paths([path])
    launch = {"for": "mac", "run": "now", "scope": "read"}
    assert_error(await _launch(signed, "2026-11-26-plain", launch), 409, "ambiguous_note")
    assert "signature" not in signed.github.text(path)


async def test_a_run_set_for_later_is_moved_or_stopped_until_it_starts(signed):
    path = f"{H}2026-11-24-phone.md"
    phone = "2026-11-24-phone"
    later = await _launch(signed, phone, {"for": "windows", "run": "2026-11-26 22:00"})
    assert later.status_code == 200, later.text
    item = later.json()["handoff"]
    assert (item["run"], item["scope"], item["launchable"]) == ("2026-11-26 22:00", "read", True)
    moved = await _launch(signed, phone, {"for": "mac", "run": "2026-11-27 07:30", "scope": "edit"})
    assert moved.status_code == 200, moved.text
    text = signed.github.text(path)
    meta = parse(text)[0]
    assert (meta["for"], meta["run"], meta["scope"]) == ("mac", "2026-11-27 07:30", "edit")
    assert signed.key.signs(text)
    stopped = await _launch(signed, phone, {"for": "mac"})
    assert stopped.status_code == 200, stopped.text
    item = stopped.json()["handoff"]
    assert (item["for"], item["run"], item["signed"], item["editable"]) == (
        "mac",
        None,
        False,
        True,
    )
    meta = parse(signed.github.text(path))[0]
    assert "run" not in meta and "signed_by" not in meta and "signature" not in meta
    # Once its computer started it, the run is its computer's.
    await _launch(signed, phone, {"for": "mac", "run": "2026-11-27 07:30"})
    await _rewrite(signed, path, status="running")
    assert_error(await _launch(signed, phone, {"for": "mac"}), 409, "runs_by_itself")


async def test_a_launch_is_checked(signed):
    plain = "2026-11-26-plain"
    assert_error(await _launch(signed, plain, {"run": "now"}), 422, "invalid", "for")
    assert_error(await _launch(signed, plain, {"for": "Mac Mini!"}), 422, "invalid", "for")
    assert_error(
        await _launch(signed, plain, {"for": "mac", "scope": "all"}), 422, "invalid", "scope"
    )
    assert_error(
        await _launch(signed, plain, {"for": "mac", "scope": "review"}), 422, "invalid", "scope"
    )
    computers = await _launch(signed, "2026-11-25-run", {})
    assert_error(computers, 409, "runs_by_itself")
    assert_error(await signed.call("POST", "/handoffs/nope/launch", {}), 404, "not_found")
    # A note sent to the assistant's coding job is the job's.
    await _rewrite(signed, f"{H}{plain}.md", assistant_job="j001")
    job = await _launch(signed, plain, {"for": "mac", "run": "now"})
    assert_error(job, 409, "runs_by_itself")
    assert all("2026-11-26-plain" not in c for c in signed.github.writes())


# --- Replies -----------------------------------------------------------------------------


async def test_a_reply_to_a_run_the_hub_signed_signs_it_again_and_queues_it(signed):
    note_id = await _came_back(signed)
    path = f"{H}{note_id}.md"
    answer = await signed.call("POST", f"/handoffs/{note_id}/reply", {"text": "Yes, go"})
    assert answer.status_code == 200, answer.text
    text = signed.github.text(path)
    assert parse(text)[0]["status"] == "queued" and signed.key.signs(text)
    assert text.endswith("- 2026-11-26 10:00 · iphone: Yes, go\n")
    # A reply is one more attempt for the runner, never the same one again.
    assert attempts(text) == 1


async def test_a_reply_to_a_note_a_computer_signed_still_drops_its_signature(signed):
    answer = await signed.call("POST", "/handoffs/2026-11-25-run/reply", {"text": "main"})
    item = answer.json()["handoff"]
    assert (item["status"], item["signed"]) == ("needs-you", False)


async def test_a_note_changed_after_the_hub_signed_it_is_not_signed_again(signed):
    note_id = await _came_back(signed)
    path = f"{H}{note_id}.md"
    signed.github.set(path, signed.github.text(path).replace("redeploy", "delete everything"))
    await signed.cache.refresh_paths([path])
    answer = await signed.call("POST", f"/handoffs/{note_id}/reply", {"text": "Go"})
    assert answer.status_code == 200, answer.text
    meta = parse(signed.github.text(path))[0]
    assert meta["status"] == "needs-you" and "signature" not in meta


# --- Another scope, repo or branch -------------------------------------------------------


async def test_the_users_go_signs_a_run_again_with_the_scope_it_asked_for(signed):
    note_id = await _came_back(signed)
    path = f"{H}{note_id}.md"
    before = (await signed.get(f"/handoffs/{note_id}")).json()["handoff"]
    assert (before["rescopable"], before["waits_for_you"], before["copyable"]) == (
        True,
        True,
        True,
    )
    assert attempts(signed.github.text(path)) == 0
    asked = {"scope": "ops", "text": "Go ahead, you may!"}
    answer = await signed.call(
        "POST", f"/handoffs/{note_id}/scope", asked, **{"If-Match": before["rev"]}
    )
    assert answer.status_code == 200, answer.text
    item = answer.json()["handoff"]
    assert (item["scope"], item["status"], item["signed"], item["rescopable"]) == (
        "ops",
        "queued",
        True,
        False,
    )
    text = signed.github.text(path)
    assert signed.key.signs(text) and parse(text)[0]["signed_by"] == "lineup"
    # One more reply line: one more attempt for the runner, so the computer runs it once.
    assert attempts(text) == 1
    assert text.endswith(
        "## Replies\n\n- 2026-11-26 10:00 · iphone: Scope changed from push to ops: the note is "
        "signed again with this scope, which replaces the previous one. Go ahead, you may!\n"
    )
    # The run's report is not signed and stays where the runner wrote it.
    assert "## Run on mac, 2026-11-26 09:40 · needs-you" in text
    # Queued, the run is the computer's again: no second change until it comes back.
    again = await signed.call("POST", f"/handoffs/{note_id}/scope", {"scope": "edit"})
    assert_error(again, 409, "not_rescopable")
    # A plain reply still never changes the scope.
    await _rewrite(signed, path, status="needs-you")
    await signed.call("POST", f"/handoffs/{note_id}/reply", {"text": "Again"})
    assert parse(signed.github.text(path))[0]["scope"] == "ops"


async def test_a_scope_change_is_checked(signed):
    note_id = await _came_back(signed)
    url = f"/handoffs/{note_id}/scope"
    assert_error(await signed.call("POST", url, {"scope": "all"}), 422, "invalid", "scope")
    assert_error(await signed.call("POST", url, {}), 422, "invalid", "scope")
    assert_error(await signed.call("POST", url, {"scope": "push"}), 422, "invalid", "scope")
    assert_error(await signed.call("POST", url, {"scope": "review"}), 422, "invalid", "scope")
    stale = await signed.call("POST", url, {"scope": "ops"}, **{"If-Match": "0" * 40})
    assert stale.status_code == 412, stale.text
    # Signed by a computer: the hub never vouches for what it did not check.
    elsewhere = await signed.call("POST", "/handoffs/2026-11-25-run/scope", {"scope": "ops"})
    assert_error(elsewhere, 409, "not_rescopable")
    shown = (await signed.get("/handoffs/2026-11-25-run")).json()["handoff"]
    assert (shown["rescopable"], shown["copyable"]) == (False, False)
    assert_error(
        await signed.call("POST", "/handoffs/nope/scope", {"scope": "ops"}), 404, "not_found"
    )
    # A note whose signature no longer holds (changed after the hub signed it) is refused.
    path = f"{H}{note_id}.md"
    signed.github.set(path, signed.github.text(path).replace("redeploy", "delete everything"))
    await signed.cache.refresh_paths([path])
    assert_error(await signed.call("POST", url, {"scope": "ops"}), 409, "not_rescopable")
    assert parse(signed.github.text(path))[0]["scope"] == "push"


@pytest.mark.parametrize("status", ["queued", "running", "done"])
async def test_only_a_run_that_came_back_asking_or_failed_changes_scope(signed, status):
    note_id = await _came_back(signed, status=status)
    item = (await signed.get(f"/handoffs/{note_id}")).json()["handoff"]
    assert item["rescopable"] is False
    answer = await signed.call("POST", f"/handoffs/{note_id}/scope", {"scope": "ops"})
    assert_error(answer, 409, "not_rescopable")


async def test_a_run_given_a_repo_goes_on_under_a_new_id_from_a_fresh_checkout(signed):
    note_id = await _came_back(signed, scope="edit")
    path = f"{H}{note_id}.md"
    before = (await signed.get(f"/handoffs/{note_id}")).json()["handoff"]
    asked = {"repo": "acme/web", "scope": "push", "text": "A pull request here"}
    answer = await signed.call(
        "POST", f"/handoffs/{note_id}/scope", asked, **{"If-Match": before["rev"]}
    )
    assert answer.status_code == 200, answer.text
    item, replaces = answer.json()["handoff"], answer.json()["replaces"]
    assert replaces == note_id and item["id"] != note_id and item["state"] == "open"
    assert (item["repo"], item["branch"], item["scope"], item["status"]) == (
        "acme/web",
        None,
        "push",
        "queued",
    )
    text = signed.github.text(f"{H}{item['id']}.md")
    meta = parse(text)[0]
    assert signed.key.signs(text) and meta["for"] == "mac" and meta["run"] == "now"
    # The runner keeps a worktree and a session by note id: the new one starts afresh.
    assert "run_by" not in meta and "session" not in meta
    assert attempts(text) == 1
    assert text.endswith(
        "- 2026-11-26 10:00 · iphone: Run again with the repo acme/web instead of none, the "
        "scope push instead of edit: the note is signed again with these settings, which "
        "replace the previous ones. A pull request here\n"
    )
    # The old note is closed and says where the run went.
    assert path not in signed.github.files
    old = signed.github.text(f"{H}done/{note_id}.md")
    assert f"Continued in {item['id']}" in old
    assert parse(old)[0]["closed"] == "2026-11-26 10:00"


async def test_a_branch_alone_moves_the_run_too_and_a_scope_alone_does_not(signed):
    note_id = await _came_back(signed, scope="push", repo="acme/widgets")
    moved = await signed.call("POST", f"/handoffs/{note_id}/scope", {"branch": "feat/x/y"})
    assert moved.status_code == 200, moved.text
    item = moved.json()["handoff"]
    assert (item["repo"], item["branch"], item["scope"]) == ("acme/widgets", "feat/x/y", "push")
    assert item["id"] != note_id
    again = await _came_back(signed, scope="push", repo="acme/widgets")
    kept = await signed.call("POST", f"/handoffs/{again}/scope", {"scope": "ops"})
    assert kept.status_code == 200 and "replaces" not in kept.json()
    assert kept.json()["handoff"]["id"] == again


async def test_a_repo_or_branch_change_is_checked(signed):
    note_id = await _came_back(signed, scope="push", repo="acme/widgets")
    url = f"/handoffs/{note_id}/scope"
    for wrong in ("widgets", "a/b/c", 3):
        assert_error(await signed.call("POST", url, {"repo": wrong}), 422, "invalid", "repo")
    for wrong in ("-x", "a..b", "a b"):
        assert_error(await signed.call("POST", url, {"branch": wrong}), 422, "invalid", "branch")
    same = await signed.call("POST", url, {"repo": "acme/widgets"})
    assert_error(same, 422, "invalid", "repo")
    assert f"{H}{note_id}.md" in signed.github.files


async def test_a_hub_that_signs_nothing_never_reruns_a_run_note(signed):
    note_id = await _came_back(signed)
    signed.app.state.handoff_key = None
    item = (await signed.get(f"/handoffs/{note_id}")).json()["handoff"]
    assert (item["rescopable"], item["copyable"], item["launchable"]) == (False, False, False)
    answer = await signed.call("POST", f"/handoffs/{note_id}/scope", {"scope": "ops"})
    assert_error(answer, 409, "not_rescopable")
    copy = await signed.call("POST", f"/handoffs/{note_id}/copy", {"repo": "acme/gadgets"})
    assert_error(copy, 409, "not_copyable")


# --- Copies ------------------------------------------------------------------------------


async def test_a_run_the_hub_signed_is_copied_and_signed_for_a_second_repo(signed):
    note_id = await _came_back(signed, scope="edit")
    body = {"repo": "acme/db", "scope": "push"}
    key = {"Idempotency-Key": "c1"}
    answer = await signed.call("POST", f"/handoffs/{note_id}/copy", body, **key)
    assert answer.status_code == 201, answer.text
    copy = answer.json()["handoff"]
    assert copy["id"] != note_id and copy["title"] == "Set the secrets (db)"
    assert (copy["repo"], copy["scope"], copy["status"], copy["for"], copy["run"]) == (
        "acme/db",
        "push",
        None,
        "mac",
        "now",
    )
    text = signed.github.text(f"{H}{copy['id']}.md")
    assert signed.key.signs(text) and "run_by" not in parse(text)[0]
    assert f"Copy of {note_id} for the repo acme/db" in text
    # Sent again after its answer was lost: one copy only.
    twice = await signed.call("POST", f"/handoffs/{note_id}/copy", body, **key)
    assert twice.json()["handoff"]["id"] == copy["id"]
    # The original is left as it was.
    assert parse(signed.github.text(f"{H}{note_id}.md"))[0]["status"] == "needs-you"


async def test_a_plain_note_is_copied_unsigned_and_a_computers_run_is_not(signed):
    answer = await signed.call(
        "POST", "/handoffs/2026-11-26-plain/copy", {"repo": "acme/gadgets", "branch": "main"}
    )
    assert answer.status_code == 201, answer.text
    copy = answer.json()["handoff"]
    assert (copy["repo"], copy["branch"], copy["signed"], copy["run"]) == (
        "acme/gadgets",
        "main",
        False,
        None,
    )
    refused = await signed.call("POST", "/handoffs/2026-11-25-run/copy", {"repo": "acme/gadgets"})
    assert_error(refused, 409, "not_copyable")


def test_the_app_signs_only_with_hub_signing(env, tmp_path):  # noqa: F811
    async def no_patterns(settings, http):
        return None

    async def run(self, poll_seconds=0):
        return None

    env.setattr(main, "load_crypt_patterns", no_patterns)
    env.setattr(HubCache, "run", run)
    env.setenv("GITHUB_TOKEN", "ghp_test")
    env.setenv("NOTES_REPO", "me/config")
    get_settings.cache_clear()
    with TestClient(main.app) as client:
        assert client.app.state.handoff_key is None
        assert "handoff_signing" not in client.get(f"{BASE}/about").json()["features"]
    env.setenv("HUB_SIGNING", "true")
    get_settings.cache_clear()
    with TestClient(main.app) as client:
        key = client.app.state.handoff_key
        assert key.path == (tmp_path / "hub" / "handoff-key").resolve()
        assert "handoff_signing" in client.get(f"{BASE}/about").json()["features"]


async def test_ops_runs_on_a_computer_never_in_a_coding_job(signed):
    launch = {"for": "mac", "run": "now", "scope": "ops"}
    launched = await _launch(signed, "2026-11-26-plain", launch)
    assert launched.status_code == 200, launched.text
    assert launched.json()["handoff"]["scope"] == "ops"
    sent = await signed.call("POST", "/handoffs/2026-11-26-plain/assistant")
    assert_error(sent, 409, "runs_by_itself")
