import asyncio
import base64
import contextlib
import hashlib
import json
import logging
import stat
from datetime import UTC, datetime, timedelta
from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from intelligent_home_agent import hub_cache, main
from intelligent_home_agent.config import get_settings
from intelligent_home_agent.config_crypt import ConfigCrypt
from intelligent_home_agent.hub import install
from intelligent_home_agent.hub_cache import HubCache, router
from intelligent_home_agent.hub_store import HubStore
from intelligent_home_agent.tools.assistant_notes import NotesRepo

REPO = "/repos/me/config/"
BASE = "/hub/v1"
CRYPT = ConfigCrypt(b"k" * 32, b"h" * 64, ["nova/**"])
START = datetime(2026, 11, 26, 14, 0, tzinfo=UTC)

REMINDER = "---\ntitle: Call the accountant\non: 2026-12-05\n---\n\nThe balance sheet.\n"
HANDOFF = "---\ntitle: Continue the importer\nfrom: mac\ndate: 2026-11-26 17:00\n---\n\n## Goal\n"
TASK = "---\ntitle: Morning briefing\non: 2026-11-20 08:00\nevery: day\n---\n\nThe briefing.\n"
PR = '{"url": "https://github.com/acme/widgets/pull/412", "title": "fix(deps): bump foo"}'


def blob_sha(data: bytes) -> str:
    return hashlib.sha1(b"blob %d\0" % len(data) + data, usedforsecurity=False).hexdigest()


class FakeGitHub:
    """The config repo behind GitHub's contents, commits, trees and blobs APIs."""

    def __init__(self, files: dict[str, str]) -> None:
        self.files: dict[str, bytes] = {}
        self.commits = 0
        self.calls: list[str] = []
        self.truncated = False
        self.down = False
        # While set and cleared, blob reads wait for it.
        self.gate: asyncio.Event | None = None
        # The raw URLs asked, for what a path turns into.
        self.urls: list[str] = []
        # Files over 1 MB, whose text the contents API leaves out.
        self.big: set[str] = set()
        # A listing that lags: the tree shows these older contents.
        self.lagging: dict[str, bytes] = {}
        for path, text in files.items():
            self.set(path, text)

    def set(self, path: str, text: str, encrypted: bool = False) -> None:
        data = text.encode()
        self.files[path] = CRYPT.encrypt(data) if encrypted else data
        self.commits += 1

    def remove(self, path: str) -> None:
        del self.files[path]
        self.commits += 1

    def sha(self, path: str) -> str:
        return blob_sha(self.files[path])

    @property
    def commit(self) -> str:
        return hashlib.sha1(b"%d" % self.commits, usedforsecurity=False).hexdigest()

    def count(self, kind: str) -> int:
        return sum(1 for call in self.calls if call == kind)

    def _file(self, path: str, data: bytes | None = None, contents_api: bool = False) -> dict:
        data = self.files[path] if data is None else data
        big = contents_api and path in self.big
        return {
            "type": "file",
            "path": path,
            "sha": blob_sha(data),
            "size": len(data),
            "encoding": "none" if big else "base64",
            "content": "" if big else base64.encodebytes(data).decode(),
        }

    def _listed(self) -> dict[str, bytes]:
        return {**self.files, **self.lagging}

    def _written(self, path: str, status: int) -> httpx.Response:
        content = {"path": path, "sha": self.sha(path)} if path in self.files else None
        return httpx.Response(status, json={"content": content, "commit": {"sha": self.commit}})

    async def handle(self, request: httpx.Request) -> httpx.Response:
        self.urls.append(str(request.url))
        if self.down:
            return httpx.Response(503)
        rest = request.url.path.removeprefix(REPO)
        if rest == "commits/HEAD":
            self.calls.append("head")
            tree = {"sha": f"tree-{self.commit}"}
            return httpx.Response(200, json={"sha": self.commit, "commit": {"tree": tree}})
        if rest.startswith("git/trees/"):
            self.calls.append("tree")
            assert request.url.params["recursive"] == "1"
            listed = self._listed()
            items = [
                {"path": p, "type": "blob", "sha": blob_sha(listed[p])} for p in sorted(listed)
            ]
            dirs = {p.rpartition("/")[0] for p in listed if "/" in p}
            items += [{"path": d, "type": "tree", "sha": "d" * 40} for d in sorted(dirs)]
            return httpx.Response(200, json={"tree": items, "truncated": self.truncated})
        if rest.startswith("git/blobs/"):
            self.calls.append("blob")
            if self.gate is not None:
                await self.gate.wait()
            sha = rest.removeprefix("git/blobs/")
            for path, data in [*self.files.items(), *self.lagging.items()]:
                if blob_sha(data) == sha:
                    return httpx.Response(200, json=self._file(path, data))
            return httpx.Response(404)
        path = rest.removeprefix("contents/")
        self.calls.append(f"{request.method} {path}")
        if request.method == "GET":
            if path in self.files:
                return httpx.Response(200, json=self._file(path, contents_api=True))
            prefix = path + "/"
            children = {}
            for known in self.files:
                if known.startswith(prefix):
                    head, slash, _ = known[len(prefix) :].partition("/")
                    entry = {"type": "dir" if slash else "file", "path": prefix + head}
                    if not slash:
                        entry["sha"] = self.sha(known)
                    children[prefix + head] = entry
            if not children:
                return httpx.Response(404)
            return httpx.Response(200, json=list(children.values()))
        body = json.loads(request.content)
        if request.method == "PUT":
            if path in self.files and body.get("sha") != self.sha(path):
                return httpx.Response(422 if "sha" not in body else 409)
            created = path not in self.files
            self.files[path] = base64.b64decode(body["content"])
            self.commits += 1
            return self._written(path, 201 if created else 200)
        if request.method == "DELETE":
            if path not in self.files:
                return httpx.Response(404)
            if body.get("sha") != self.sha(path):
                return httpx.Response(409)
            del self.files[path]
            self.commits += 1
            return self._written(path, 200)
        return httpx.Response(405)


class Clock:
    def __init__(self) -> None:
        self.now = START

    def __call__(self) -> datetime:
        return self.now


REPO_FILES = {
    "reminders/2026-11-26-call-the-accountant.md": REMINDER,
    "reminders/past/2026-10-01-old.md": REMINDER,
    "handoffs/2026-11-26-continue-the-importer.md": HANDOFF,
    "handoffs/watch/widgets-412-ab12cd34.json": PR,
    "handoffs/watch/acks.json": "{}",
    "handoffs/watch/dismissed.txt": "https://github.com/acme/widgets/pull/1\n",
    "handoffs/watch/done/widgets-398-11aa22bb.json": PR,
    "nova/memory.md": "- likes tea\n",
    "machines/mac.json": "{}",
    "README.md": "# config\n",
    "reminders/picture.png": "not text",
}


@pytest.fixture
def github():
    fake = FakeGitHub(REPO_FILES)
    fake.set("nova/tasks/2026-11-20-morning-briefing.md", TASK, encrypted=True)
    return fake


@pytest.fixture
async def http(github):
    async with httpx.AsyncClient(transport=httpx.MockTransport(github.handle)) as client:
        yield client


@pytest.fixture
def clock():
    return Clock()


def make_cache(http, tmp_path: Path, clock=None, tasks_path="nova/tasks") -> HubCache:
    writer = NotesRepo(http, "ghp_test", "me/config", crypt=CRYPT)
    return HubCache(
        writer,
        tmp_path / "hub" / "cache.json",
        "reminders",
        "handoffs",
        tasks_path,
        clock or Clock(),
    )


# --- NotesRepo helpers ------------------------------------------------------------


async def test_list_paths_gives_each_file_of_a_folder_with_its_sha(http, github):
    writer = NotesRepo(http, "ghp_test", "me/config")
    listed = await writer.list_paths("handoffs/watch", ".json")
    assert listed == {
        "handoffs/watch/widgets-412-ab12cd34.json": github.sha(
            "handoffs/watch/widgets-412-ab12cd34.json"
        ),
        "handoffs/watch/acks.json": github.sha("handoffs/watch/acks.json"),
        "handoffs/watch/done/widgets-398-11aa22bb.json": github.sha(
            "handoffs/watch/done/widgets-398-11aa22bb.json"
        ),
    }
    assert list(await writer.list_paths("handoffs/watch", ".json", recursive=False)) == [
        "handoffs/watch/widgets-412-ab12cd34.json",
        "handoffs/watch/acks.json",
    ]
    assert set(await writer.list_paths("handoffs/watch", (".json", ".txt"))) >= {
        "handoffs/watch/dismissed.txt"
    }
    assert await writer.list_paths("nowhere") == {}
    assert await writer.list_paths("README.md") == {}


async def test_files_still_lists_only_markdown(http):
    writer = NotesRepo(http, "ghp_test", "me/config")
    assert await writer.files("reminders") == [
        "reminders/2026-11-26-call-the-accountant.md",
        "reminders/past/2026-10-01-old.md",
    ]
    assert await writer.files("reminders", recursive=False) == [
        "reminders/2026-11-26-call-the-accountant.md"
    ]


async def test_the_tree_lists_every_file_at_the_last_commit_and_blobs_are_decrypted(http, github):
    writer = NotesRepo(http, "ghp_test", "me/config", crypt=CRYPT)
    tree = await writer.tree()
    assert tree.commit == github.commit
    assert tree.blobs["nova/memory.md"] == github.sha("nova/memory.md")
    assert "reminders/past" not in tree.blobs  # folders are not files
    assert not tree.truncated
    task = "nova/tasks/2026-11-20-morning-briefing.md"
    assert ConfigCrypt.is_encrypted(github.files[task])
    assert await writer.blob(github.sha(task)) == TASK
    assert await writer.read_if_any(task) == (github.sha(task), TASK)
    assert await writer.read_if_any("nowhere.md") is None
    assert await writer.read_if_any("reminders") is None


async def test_github_errors_on_the_tree_and_blobs_are_tool_errors(http, github):
    from intelligent_home_agent.tools.base import ToolError

    writer = NotesRepo(http, "ghp_test", "me/config")
    github.down = True
    with pytest.raises(ToolError, match="HTTP 503"):
        await writer.tree()
    with pytest.raises(ToolError, match="HTTP 503"):
        await writer.blob("a" * 40)


async def test_every_write_is_told_to_the_observers_with_its_new_sha(http, github):
    writer = NotesRepo(http, "ghp_test", "me/config")
    seen: list[tuple] = []

    async def observer(path, text, sha):
        seen.append((path, text, sha))

    writer.observe(observer)
    path = await writer.create("reminders", "Appeler Léa", REMINDER, "2026-11-26")
    assert seen[-1] == (path, REMINDER, github.sha(path))
    await writer.put(path, REMINDER + "more\n", "update")
    assert seen[-1] == (path, REMINDER + "more\n", github.sha(path))
    await writer.close_for_day(path, "2026-11-26")
    assert "done: 2026-11-26" in seen[-1][1] and seen[-1][2] == github.sha(path)
    moved = await writer.close(path, "2026-11-26 17:02")
    assert seen[-2][0] == moved and "closed: 2026-11-26 17:02" in seen[-2][1]
    assert seen[-1] == (path, None, None)
    assert await writer.delete(moved)
    assert seen[-1] == (moved, None, None)


async def test_a_failing_observer_never_fails_the_write(http, github, caplog):
    writer = NotesRepo(http, "ghp_test", "me/config")

    async def broken(path, text, sha):
        raise RuntimeError("boom")

    writer.observe(broken)
    with caplog.at_level(logging.ERROR):
        path = await writer.create("reminders", "x", REMINDER, "2026-11-26")
    assert path in github.files
    assert "observer" in caplog.text


# --- The full read -----------------------------------------------------------------------


async def test_the_first_read_caches_the_notes_folders_with_their_revs(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    assert not cache.ready
    changes = await cache.refresh("startup")
    assert cache.ready
    cached = {c.path for c in cache.folder("", recursive=True)}
    assert cached == {
        "reminders/2026-11-26-call-the-accountant.md",
        "reminders/past/2026-10-01-old.md",
        "handoffs/2026-11-26-continue-the-importer.md",
        "handoffs/watch/widgets-412-ab12cd34.json",
        "handoffs/watch/acks.json",
        "handoffs/watch/dismissed.txt",
        "handoffs/watch/done/widgets-398-11aa22bb.json",
        "nova/tasks/2026-11-20-morning-briefing.md",
    }
    assert {c.path for c in changes} == cached
    assert all(c.old is None for c in changes)
    reminder = cache.file("reminders/2026-11-26-call-the-accountant.md")
    assert reminder.rev == github.sha(reminder.path)
    assert reminder.id == "2026-11-26-call-the-accountant"
    assert reminder.note == (
        {"title": "Call the accountant", "on": "2026-12-05"},
        "The balance sheet.",
    )
    assert (
        cache.file("handoffs/watch/widgets-412-ab12cd34.json").data["title"]
        == "fix(deps): bump foo"
    )
    assert cache.file("handoffs/watch/dismissed.txt").data is None
    assert cache.file("nova/tasks/2026-11-20-morning-briefing.md").text == TASK
    assert cache.file("nova/memory.md") is None


async def test_folder_lists_one_level_unless_recursive(http, tmp_path):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    assert [c.id for c in cache.folder("reminders")] == ["2026-11-26-call-the-accountant"]
    assert [c.id for c in cache.folder("reminders/past")] == ["2026-10-01-old"]
    assert len(cache.folder("reminders/", recursive=True)) == 2
    assert cache.folder("nowhere") == []


async def test_a_poll_fetches_only_the_files_whose_sha_changed(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    first = github.count("blob")
    assert first == 8

    assert await cache.refresh("poll") == []
    assert github.count("blob") == first
    assert github.count("head") == 2
    assert github.count("tree") == 1  # the last commit is the one listed: no tree

    old = cache.file("handoffs/watch/acks.json")
    github.set("handoffs/watch/acks.json", '{"https://x": {}}')
    github.set("handoffs/2026-11-27-new.md", HANDOFF)
    github.remove("reminders/past/2026-10-01-old.md")
    github.set("nova/memory.md", "- likes coffee\n")  # outside the cache
    changes = {c.path: c for c in await cache.refresh("poll")}
    assert github.count("blob") == first + 2
    assert set(changes) == {
        "handoffs/watch/acks.json",
        "handoffs/2026-11-27-new.md",
        "reminders/past/2026-10-01-old.md",
    }
    assert changes["handoffs/watch/acks.json"].old == old
    assert changes["handoffs/watch/acks.json"].new.data == {"https://x": {}}
    assert changes["handoffs/2026-11-27-new.md"].old is None
    assert changes["reminders/past/2026-10-01-old.md"].new is None
    assert cache.file("reminders/past/2026-10-01-old.md") is None


async def test_listeners_get_the_changes_and_why_and_a_broken_one_is_only_logged(
    http, github, tmp_path, caplog
):
    cache = make_cache(http, tmp_path)
    heard: list[tuple[list[str], str]] = []

    async def listener(changes, why):
        heard.append(([c.path for c in changes], why))

    async def broken(changes, why):
        raise RuntimeError("boom")

    cache.subscribe(broken)
    cache.subscribe(listener)
    with caplog.at_level(logging.ERROR):
        await cache.refresh("startup")
    assert heard[0][1] == "startup" and len(heard[0][0]) == 8
    assert "listener" in caplog.text
    await cache.refresh("poll")
    assert len(heard) == 1  # nothing changed, nobody is told


async def test_agents_json_names_more_tasks_folders(http, github, tmp_path):
    agents = [{"name": "nova", "dir": "nova/tasks"}, {"name": "ada", "dir": "ada/jobs/"}]
    github.set("handoffs/agents.json", json.dumps(agents))
    github.set("ada/jobs/2026-11-21-check.md", TASK)
    github.set("ada/notes.md", "outside the tasks folder")
    cache = make_cache(http, tmp_path, tasks_path=None)
    await cache.refresh("startup")
    assert cache.task_folders() == {"nova/tasks": "nova", "ada/jobs": "ada"}
    assert cache.file("ada/jobs/2026-11-21-check.md").text == TASK
    assert cache.file("ada/notes.md") is None

    github.set("handoffs/agents.json", json.dumps(agents[:1]))
    changes = {c.path for c in await cache.refresh("poll")}
    assert "ada/jobs/2026-11-21-check.md" in changes
    assert cache.file("ada/jobs/2026-11-21-check.md") is None
    assert cache.task_folders() == {"nova/tasks": "nova"}


@pytest.mark.parametrize(
    "agents",
    [
        "not json",
        '{"name": "x"}',
        '[{"name": "x"}, "y", {"name": 3, "dir": "a"}, {"name": "z", "dir": "../etc"}]',
        '[{"name": "x", "dir": "/"}]',
    ],
)
async def test_a_malformed_agents_json_names_no_folder(http, github, tmp_path, agents):
    github.set("reminders/agents.json", agents)
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    assert cache.task_folders() == {"nova/tasks": "assistant"}


async def test_the_old_agents_json_place_is_read_too_and_the_new_one_wins(http, github, tmp_path):
    github.set("reminders/agents.json", '[{"name": "old", "dir": "nova/tasks"}]')
    cache = make_cache(http, tmp_path, tasks_path=None)
    await cache.refresh("startup")
    assert cache.task_folders() == {"nova/tasks": "old"}
    github.set("handoffs/agents.json", '[{"name": "nova", "dir": "nova/tasks"}]')
    await cache.refresh("poll")
    assert cache.task_folders() == {"nova/tasks": "nova"}


async def test_a_truncated_tree_is_listed_folder_by_folder(http, github, tmp_path):
    github.truncated = True
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    assert cache.file("handoffs/watch/done/widgets-398-11aa22bb.json") is not None
    assert cache.file("nova/tasks/2026-11-20-morning-briefing.md").text == TASK
    assert "GET handoffs/watch" in github.calls and "GET nova/tasks" in github.calls


async def test_a_poll_made_during_a_read_joins_it(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    github.gate = asyncio.Event()
    first = asyncio.create_task(cache.refresh("startup"))
    await asyncio.sleep(0.01)
    second = asyncio.create_task(cache.refresh("poll"))
    await asyncio.sleep(0.01)
    github.gate.set()
    assert await first == await second
    assert github.count("head") == github.count("tree") == 1
    assert cache.freshness()["refreshed_by"] == "startup"


async def test_a_change_pushed_during_a_read_is_read_by_one_more_read(
    http, github, tmp_path, clock
):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    clock.now += timedelta(minutes=10)
    github.set("handoffs/watch/acks.json", '{"changed": true}')
    github.gate = asyncio.Event()
    polling = asyncio.create_task(cache.refresh("poll"))
    await asyncio.sleep(0.01)  # the poll listed the repo, its blob read waits
    github.set("handoffs/agents.json", '[{"name": "ada", "dir": "ada/jobs"}]')
    github.set("ada/jobs/2026-11-21-check.md", TASK)
    github.set("reminders/2026-11-30-pushed.md", REMINDER)
    webhook = asyncio.create_task(cache.refresh_paths(["handoffs/agents.json"]))
    manual = asyncio.create_task(cache.refresh("manual"))
    await asyncio.sleep(0.01)
    github.gate.set()
    await asyncio.gather(polling, webhook, manual)
    assert cache.file("ada/jobs/2026-11-21-check.md").text == TASK
    assert cache.file("reminders/2026-11-30-pushed.md") is not None
    assert github.count("tree") == 3  # startup, the poll, one more for both callers
    assert cache.freshness()["refreshed_by"] == "webhook"
    await cache.refresh("manual")  # within 10 s of a read that began after the push
    assert github.count("head") == 3


async def test_a_pull_to_refresh_right_after_a_read_is_answered_from_the_copy(
    http, github, tmp_path, clock
):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    clock.now += timedelta(seconds=5)
    await cache.refresh("manual")
    assert github.count("head") == 1
    await cache.refresh("poll")  # only a manual refresh waits
    assert github.count("head") == 2
    clock.now += timedelta(seconds=11)
    await cache.refresh("manual")
    assert github.count("head") == 3
    assert cache.freshness()["refreshed_by"] == "manual"


# --- Freshness ---------------------------------------------------------------------------


async def test_freshness_says_when_why_and_at_which_commit(http, github, tmp_path, clock):
    cache = make_cache(http, tmp_path, clock)
    assert cache.freshness() == {
        "refreshed_at": None,
        "refreshed_by": None,
        "stale": True,
        "commit": None,
        "errors": [],
    }
    await cache.refresh("startup")
    assert cache.freshness() == {
        "refreshed_at": "2026-11-26T14:00:00Z",
        "refreshed_by": "startup",
        "stale": False,
        "commit": github.commit[:7],
        "errors": [],
    }
    clock.now += timedelta(hours=2)
    assert not cache.freshness()["stale"]
    clock.now += timedelta(seconds=1)
    assert cache.freshness()["stale"]


async def test_a_failed_read_keeps_the_copy_and_says_why_until_one_works(
    http, github, tmp_path, clock
):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    clock.now += timedelta(hours=3)
    github.down = True
    assert await cache.refresh("poll") == []
    fresh = cache.freshness()
    assert fresh["stale"] and fresh["refreshed_by"] == "startup"
    assert fresh["errors"] == ["GitHub could not read the last commit: HTTP 503"]
    assert cache.file("reminders/2026-11-26-call-the-accountant.md") is not None
    github.down = False
    await cache.refresh("manual")  # a manual one is not held back after an error
    assert cache.freshness()["errors"] == []
    assert not cache.freshness()["stale"]


HEAD = {"sha": "c" * 40, "commit": {"tree": {"sha": "t" * 40}}}


@pytest.mark.parametrize(
    ("head", "tree"),
    [
        ({"sha": "x"}, None),
        ([], None),
        ({"sha": "x", "commit": ["tree"]}, None),
        (b"<html>", None),
        (HEAD, []),
        (HEAD, {"tree": {"a": 1}}),
        (HEAD, b"not json"),
    ],
)
async def test_an_odd_answer_from_github_is_an_error_not_a_crash(tmp_path, head, tree):
    def answer(value):
        if isinstance(value, bytes):
            return httpx.Response(200, content=value)
        return httpx.Response(200, json=value)

    async def odd(request):
        return answer(tree if "/git/trees/" in request.url.path else head)

    async with httpx.AsyncClient(transport=httpx.MockTransport(odd)) as odd_http:
        cache = make_cache(odd_http, tmp_path)
        assert await cache.refresh("startup") == []
    assert cache.freshness()["errors"] == ["GitHub answered oddly."]


@pytest.mark.parametrize(
    "content", [[{"content": "x"}], {"sha": "x"}, {"content": 3}, {"content": "%%not base64"}]
)
async def test_an_odd_file_answer_is_an_error_of_that_file(tmp_path, content):
    from intelligent_home_agent.tools.base import ToolError

    async def odd(request):
        return httpx.Response(200, json=content)

    async with httpx.AsyncClient(transport=httpx.MockTransport(odd)) as odd_http:
        writer = NotesRepo(odd_http, "ghp_test", "me/config")
        with pytest.raises(ToolError, match="answered oddly"):
            await writer.blob("a" * 40)
        if isinstance(content, dict):
            with pytest.raises(ToolError, match="answered oddly"):
                await writer.read_if_any("reminders/a.md")


async def test_an_odd_blob_keeps_the_old_copy_and_the_rest_of_the_read_goes_on(github, tmp_path):
    odd: set[str] = set()

    async def handle(request):
        if request.url.path.rpartition("/")[2] in odd:
            return httpx.Response(200, json=["not", "a", "blob"])
        return await github.handle(request)

    async with httpx.AsyncClient(transport=httpx.MockTransport(handle)) as odd_http:
        cache = make_cache(odd_http, tmp_path)
        await cache.refresh("startup")
        github.set("handoffs/watch/acks.json", '{"changed": true}')
        github.set("reminders/2026-11-28-new.md", REMINDER)
        odd.add(github.sha("handoffs/watch/acks.json"))
        await cache.refresh("poll")
    assert cache.file("handoffs/watch/acks.json").data == {}
    assert cache.file("reminders/2026-11-28-new.md") is not None
    assert cache.freshness()["errors"] == ["handoffs/watch/acks.json: GitHub answered oddly."]


async def test_a_file_the_key_cannot_read_is_an_error_and_keeps_its_old_copy(
    http, github, tmp_path
):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    task = "nova/tasks/2026-11-20-morning-briefing.md"
    other = ConfigCrypt(b"o" * 32, b"p" * 64)
    github.files[task] = other.encrypt(b"---\ntitle: changed\n---\n")
    github.commits += 1
    github.set("reminders/2026-11-28-new.md", REMINDER)
    await cache.refresh("poll")
    assert cache.file(task).text == TASK
    assert cache.file("reminders/2026-11-28-new.md") is not None
    [error] = cache.freshness()["errors"]
    assert error.startswith(f"{task}: Encrypted file the agent cannot read")

    heads, trees = github.count("head"), github.count("tree")
    await cache.refresh("poll")  # same commit, but an error: listed again
    assert (github.count("head"), github.count("tree")) == (heads + 1, trees + 1)
    for _ in range(20):
        await cache.refresh("manual")  # a file's error does not lift the 10 s wait
    assert github.count("head") == heads + 1

    github.set("reminders/2026-11-28-new.md", REMINDER + "more\n")
    await cache.refresh_paths(["reminders/2026-11-28-new.md"])
    assert cache.freshness()["errors"] == [error]  # the webhook did not read that file

    await cache.refresh_paths([task])
    [error] = cache.freshness()["errors"]
    assert error.startswith(f"{task}: Encrypted file the agent cannot read")


async def test_many_files_that_fail_log_a_few_lines_and_a_count(http, github, tmp_path, caplog):
    other = ConfigCrypt(b"o" * 32, b"p" * 64)
    for n in range(12):
        github.files[f"reminders/past/2026-01-{n + 10}-x.md"] = other.encrypt(b"x")
    cache = make_cache(http, tmp_path)
    with caplog.at_level(logging.WARNING):
        await cache.refresh("startup")
    lines = [
        r.getMessage() for r in caplog.records if "notes repository startup read" in r.getMessage()
    ]
    assert len(lines) == hub_cache.MAX_ERRORS + 1
    assert lines[-1].endswith("7 more errors")
    assert len(cache.freshness()["errors"]) == hub_cache.MAX_ERRORS


# --- cache.json --------------------------------------------------------------------------


async def test_the_copy_is_saved_for_the_owner_only_and_served_after_a_restart(
    http, github, tmp_path, clock
):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    saved = tmp_path / "hub" / "cache.json"
    assert stat.S_IMODE(saved.stat().st_mode) == 0o600
    assert not list(saved.parent.glob(".*.tmp"))
    payload = json.loads(saved.read_text())
    assert payload["version"] == 1 and payload["commit"] == github.commit

    restarted = make_cache(http, tmp_path, clock)
    restarted.load()
    assert restarted.ready
    assert restarted.freshness() == cache.freshness()
    task = "nova/tasks/2026-11-20-morning-briefing.md"
    assert restarted.file(task) == cache.file(task)
    blobs = github.count("blob")
    assert await restarted.refresh("startup") == []
    assert github.count("blob") == blobs


@pytest.mark.parametrize(
    "content",
    [
        "{not json",
        '{"version": 99, "files": {}}',
        '{"version": 1}',
        "[]",
        '{"version": 1, "files": {"a": 3}}',
    ],
)
async def test_an_unreadable_cache_json_starts_empty(http, tmp_path, caplog, content):
    saved = tmp_path / "hub" / "cache.json"
    saved.parent.mkdir(parents=True)
    saved.write_text(content)
    cache = make_cache(http, tmp_path)
    with caplog.at_level(logging.WARNING):
        cache.load()
    assert not cache.ready
    assert cache.folder("", recursive=True) == []
    assert "unreadable" in caplog.text


def test_a_missing_cache_json_starts_empty_quietly(tmp_path, caplog):
    cache = HubCache(NotesRepo(httpx.AsyncClient(), "t", "me/config"), tmp_path / "x.json")
    with caplog.at_level(logging.WARNING):
        cache.load()
    assert not cache.ready and caplog.text == ""


async def test_a_cache_json_that_cannot_be_written_is_only_logged(http, tmp_path, caplog):
    blocker = tmp_path / "hub"
    blocker.write_text("a file where the folder should be")
    cache = make_cache(http, tmp_path)
    with caplog.at_level(logging.WARNING):
        await cache.refresh("startup")
    assert cache.ready
    assert "could not save" in caplog.text


# --- Own writes and the webhook's paths --------------------------------------------------


async def test_own_writes_are_applied_at_once(http, github, tmp_path, clock):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    writer = cache._writer
    clock.now += timedelta(minutes=1)
    path = await writer.create("reminders", "Appeler Léa", REMINDER, "2026-11-26")
    assert cache.file(path).rev == github.sha(path)
    assert cache.freshness()["refreshed_by"] == "write"
    assert cache.freshness()["refreshed_at"] == "2026-11-26T14:01:00Z"
    moved = await writer.close(path, "2026-11-26 17:02")
    assert cache.file(path) is None
    assert "closed: 2026-11-26 17:02" in cache.file(moved).text
    await writer.put("nova/memory.md", "- likes tea a lot\n", "update")
    assert cache.file("nova/memory.md") is None
    saved = json.loads((tmp_path / "hub" / "cache.json").read_text())
    assert moved in saved["files"] and path not in saved["files"]


async def test_a_write_made_during_a_read_is_not_undone_by_it(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    path = "reminders/2026-11-26-call-the-accountant.md"
    github.set("handoffs/watch/acks.json", '{"changed": true}')
    github.gate = asyncio.Event()
    reading = asyncio.create_task(cache.refresh("poll"))
    await asyncio.sleep(0.01)  # the listing is taken, the blob read waits
    await cache._writer.put(path, REMINDER + "written meanwhile\n", "update")
    github.gate.set()
    await reading
    assert cache.file(path).text.endswith("written meanwhile\n")
    assert cache.file(path).rev == github.sha(path)
    assert cache.file("handoffs/watch/acks.json").data == {"changed": True}


async def test_a_delete_made_during_a_read_is_not_undone_by_it(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    path = "handoffs/2026-11-26-continue-the-importer.md"
    github.set("handoffs/watch/acks.json", '{"changed": true}')
    github.gate = asyncio.Event()
    reading = asyncio.create_task(cache.refresh("poll"))
    await asyncio.sleep(0.01)
    await cache._writer.delete(path)
    github.gate.set()
    await reading
    assert cache.file(path) is None


async def test_a_write_without_a_sha_is_fetched_again_at_the_next_read(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    path = "handoffs/watch/acks.json"
    await cache.on_write(path, "{}", None)
    assert cache.file(path).rev is None
    blobs = github.count("blob")
    await cache.refresh("poll")
    assert github.count("blob") == blobs + 1
    assert cache.file(path).rev == github.sha(path)


async def test_the_webhook_refreshes_only_its_paths(http, github, tmp_path, clock):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    github.set("handoffs/2026-11-26-continue-the-importer.md", HANDOFF + "more\n")
    github.set("reminders/2026-11-29-pushed.md", REMINDER)
    github.remove("handoffs/watch/acks.json")
    github.set("handoffs/watch/config.json", '{"not": "in the push"}')
    clock.now += timedelta(minutes=3)
    changes = await cache.refresh_paths(
        [
            "handoffs/2026-11-26-continue-the-importer.md",
            "reminders/2026-11-29-pushed.md",
            "handoffs/watch/acks.json",
            "nova/memory.md",
            "reminders/never-existed.md",
        ],
        commit="abcdef1234567890",
    )
    assert {c.path for c in changes} == {
        "handoffs/2026-11-26-continue-the-importer.md",
        "reminders/2026-11-29-pushed.md",
        "handoffs/watch/acks.json",
    }
    assert cache.file("handoffs/watch/acks.json") is None
    assert cache.file("handoffs/watch/config.json") is None
    assert "GET nova/memory.md" not in github.calls
    assert github.count("tree") == 1
    fresh = cache.freshness()
    assert fresh["refreshed_by"] == "webhook" and fresh["commit"] == "abcdef1"
    assert fresh["refreshed_at"] == "2026-11-26T14:03:00Z"
    assert await cache.refresh_paths(["nova/memory.md", "README.md"]) == []


async def test_the_webhook_reads_everything_when_agents_json_changes(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    github.set("handoffs/agents.json", '[{"name": "ada", "dir": "ada/jobs"}]')
    github.set("ada/jobs/2026-11-21-check.md", TASK)
    await cache.refresh_paths(["handoffs/agents.json"])
    assert github.count("tree") == 2
    assert cache.file("ada/jobs/2026-11-21-check.md") is not None
    assert cache.freshness()["refreshed_by"] == "webhook"


async def test_a_webhook_path_github_cannot_give_is_an_error(http, github, tmp_path, clock):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    before = cache.freshness()
    clock.now += timedelta(minutes=3)
    github.down = True
    path = "reminders/2026-11-26-call-the-accountant.md"
    assert await cache.refresh_paths([path], commit="fffffff000") == []
    assert cache.file(path) is not None
    fresh = cache.freshness()
    assert fresh["errors"] == [f"GitHub could not read {path}: HTTP 503"]
    # Nothing was read: the last read's time, reason and commit stay.
    assert {k: fresh[k] for k in ("refreshed_at", "refreshed_by", "commit")} == {
        k: before[k] for k in ("refreshed_at", "refreshed_by", "commit")
    }
    github.down = False
    await cache.refresh_paths([path], commit="eeeeeee000")
    assert cache.freshness()["errors"] == []
    assert cache.freshness()["commit"] == "eeeeeee"


async def test_a_big_push_reads_its_paths_eight_at_a_time(github, tmp_path):
    reading = peak = 0

    async def handle(request):
        nonlocal reading, peak
        if "/contents/" not in request.url.path:
            return await github.handle(request)
        reading += 1
        peak = max(peak, reading)
        try:
            await asyncio.sleep(0.001)
            return await github.handle(request)
        finally:
            reading -= 1

    async with httpx.AsyncClient(transport=httpx.MockTransport(handle)) as counted:
        cache = make_cache(counted, tmp_path)
        await cache.refresh("startup")
        paths = [f"reminders/2026-12-{n:03d}-pushed.md" for n in range(60)]
        for path in paths:
            github.set(path, REMINDER)
        changes = await cache.refresh_paths(paths)
    assert len(changes) == 60
    assert peak == hub_cache.FETCH_CONCURRENCY


async def test_a_branch_reset_to_the_listed_commit_is_seen_after_a_webhook(
    http, github, tmp_path, clock
):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    listed = github.commits
    path = "handoffs/watch/acks.json"
    github.set(path, '{"pushed": 1}')
    await cache.refresh_paths([path])
    assert cache.file(path).data == {"pushed": 1}
    # A force-push back to the listed commit: its webhook carries no paths.
    github.files[path] = b"{}"
    github.commits = listed
    clock.now += timedelta(minutes=10)
    await cache.refresh("poll")
    assert cache.file(path).data == {}


async def test_a_read_started_as_the_queued_one_takes_over_is_not_left_untracked(
    http, github, tmp_path
):
    cache = make_cache(http, tmp_path)
    github.gate = asyncio.Event()
    startup = asyncio.create_task(cache.refresh("startup"))
    await asyncio.sleep(0.01)
    running = cache._full
    follow_up = asyncio.create_task(cache.refresh("manual"))
    await asyncio.sleep(0.01)
    github.gate.set()
    await running
    # The queued read has not woken up yet: a refresh starting in this very tick.
    poll = asyncio.eager_task_factory(asyncio.get_running_loop(), cache.refresh("poll"))
    await asyncio.gather(startup, follow_up, poll)
    assert github.count("head") == 2  # startup and the one more read, joined by the poll
    assert cache._full.done() and cache._next is None


HOSTILE = [
    "reminders/../../../../other/private/contents/secret.md",
    "reminders/./a.md",
    "reminders//a.md",
    "reminders/a\\..\\b.md",
    "reminders/a\nb.md",
    "reminders/a\x00.md",
    "reminders/a\udc80.md",
]


@pytest.mark.parametrize("path", HOSTILE)
async def test_a_hostile_webhook_path_makes_no_call_and_changes_nothing(
    http, github, tmp_path, path
):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    before = {c.path: c for c in cache.folder("", recursive=True)}
    calls = len(github.urls)
    assert not cache.covers(path)
    assert await cache.refresh_paths([path]) == []
    await cache.on_write(path, "x", "a" * 40)
    assert len(github.urls) == calls
    assert {c.path: c for c in cache.folder("", recursive=True)} == before


async def test_the_writer_never_builds_a_url_outside_the_repo(http, github):
    from intelligent_home_agent.tools.base import ToolError

    writer = NotesRepo(http, "ghp_test", "me/config")
    for path in (
        "reminders/../../../../other/private/contents/secret.md",
        "./a.md",
        "reminders/a\udc80.md",
    ):
        with pytest.raises(ToolError, match="Not a path of the notes repository"):
            await writer.read_if_any(path)
    assert github.urls == []


async def test_a_sha_stays_one_segment_of_the_url(http, github):
    from intelligent_home_agent.tools.base import ToolError

    writer = NotesRepo(http, "ghp_test", "me/config")
    with pytest.raises(ToolError):
        await writer.blob("../../../other/private")
    with contextlib.suppress(ToolError):
        await writer.tree(("c" * 40, "../../commits/HEAD"))
    assert len(github.urls) == 2
    for url in github.urls:
        assert httpx.URL(url).raw_path.split(b"?")[0].count(b"/") == 6


@pytest.mark.parametrize(
    "name", ["what?.md", "a.md?ref=some-branch&x=.md", "what#now.md", "100%.md", "été.md"]
)
async def test_a_file_name_with_url_characters_is_read_at_its_own_url(http, github, tmp_path, name):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    before = {c.path: c for c in cache.folder("", recursive=True)}
    path = f"reminders/{name}"
    await cache.refresh_paths([path])
    asked = httpx.URL(github.urls[-1])
    assert asked.host == "api.github.com"
    assert asked.path == f"{REPO}contents/{path}"
    assert asked.query == b"" and asked.fragment == ""
    # Not there: nothing cached, nothing else touched.
    assert {c.path: c for c in cache.folder("", recursive=True)} == before
    github.set(path, REMINDER)
    [change] = await cache.refresh_paths([path])
    assert change.new.text == REMINDER and cache.file(path).rev == github.sha(path)
    github.set(path, REMINDER + "more\n")
    await cache.refresh("poll")
    assert cache.file(path).text.endswith("more\n")


async def test_a_file_over_a_megabyte_is_read_through_its_blob(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    await cache.refresh("startup")
    path = "handoffs/watch/acks.json"
    github.set(path, '{"big": true}')
    github.big.add(path)
    assert await cache._writer.read_if_any(path) == (github.sha(path), '{"big": true}')
    await cache.refresh_paths([path])
    assert cache.file(path).data == {"big": True}


async def test_a_write_the_listing_does_not_show_yet_is_kept(http, github, tmp_path, clock):
    cache = make_cache(http, tmp_path, clock)
    await cache.refresh("startup")
    path = "reminders/2026-11-26-call-the-accountant.md"
    gone = "handoffs/2026-11-26-continue-the-importer.md"
    github.lagging = {path: github.files[path], gone: github.files[gone]}
    clock.now += timedelta(minutes=1)
    await cache._writer.put(path, REMINDER + "just written\n", "update")
    await cache._writer.delete(gone)
    clock.now += timedelta(seconds=5)
    assert await cache.refresh("poll") == []
    assert cache.file(path).text.endswith("just written\n")
    assert cache.file(gone) is None

    github.lagging = {}
    trees = github.count("tree")
    await cache.refresh("poll")  # same commit, but the listing was not taken whole
    assert github.count("tree") == trees + 1
    assert cache.file(path).rev == github.sha(path)

    github.lagging = {path: REMINDER.encode()}
    github.commits += 1
    clock.now += timedelta(minutes=1)
    await cache.refresh("poll")  # long after the write: the listing wins
    assert cache.file(path).text == REMINDER


# --- The background task -----------------------------------------------------------------


async def test_the_background_task_reads_at_startup_then_polls(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    reasons: list[str] = []
    calls = 0
    real = cache.refresh

    async def counted(why="manual"):
        nonlocal calls
        calls += 1
        reasons.append(why)
        if calls == 2:
            raise RuntimeError("an unplanned failure")
        return await real(why)

    cache.refresh = counted
    task = asyncio.create_task(cache.run(poll_seconds=0.01))
    for _ in range(100):
        if calls >= 3:
            break
        await asyncio.sleep(0.01)
    task.cancel()
    with pytest.raises(asyncio.CancelledError):
        await task
    assert reasons[:3] == ["startup", "poll", "poll"]
    assert cache.ready


async def test_stopping_the_background_task_stops_the_read_it_runs(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    github.gate = asyncio.Event()
    task = asyncio.create_task(cache.run())
    await asyncio.sleep(0.01)  # the startup read waits on its blobs
    follow_up = asyncio.create_task(cache.refresh("manual"))
    await asyncio.sleep(0.01)
    reading, queued = cache._full, cache._next
    task.cancel()
    with pytest.raises(asyncio.CancelledError):
        await task
    assert reading.done() and queued.done()
    follow_up.cancel()
    await asyncio.gather(follow_up, return_exceptions=True)
    assert not (tmp_path / "hub" / "cache.json").exists()


# --- POST /refresh -----------------------------------------------------------------------


def refresh_app(tmp_path: Path, cache: HubCache | None) -> tuple[FastAPI, str, str]:
    app = FastAPI()
    install(app)
    app.include_router(router)
    store = HubStore(tmp_path / "store" / "hub.sqlite")
    app.state.hub = store
    app.state.hub_cache = cache
    tokens = []
    for kind in ("app", "uploader"):
        minted = store.mint_code(kind, None, "agent")
        _, token = store.pair(minted.code, None, "ios", None, None, "iPhone")
        tokens.append(token)
    return app, tokens[0], tokens[1]


async def call(app: FastAPI, token: str | None, body=None) -> httpx.Response:
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as client:
        return await client.post(f"{BASE}/refresh", json=body, headers=headers)


async def test_refresh_reads_the_notes_and_says_why_the_others_are_skipped(http, github, tmp_path):
    cache = make_cache(http, tmp_path)
    app, token, _ = refresh_app(tmp_path, cache)
    answer = await call(app, token, {"sources": ["notes", "github", "ado", "notes"]})
    assert answer.status_code == 202, answer.text
    assert answer.headers["Cache-Control"] == "no-store"
    body = answer.json()
    assert body["refreshing"] == ["notes"]
    # Without the hub's GitHub (hub_github.py), GitHub is not asked.
    assert body["skipped"] == {"github": "not_configured", "ado": "not_configured"}
    assert body["pending"] == []
    assert body["sources"]["notes"]["refreshed_by"] == "manual"
    assert body["sources"]["notes"]["commit"] == github.commit[:7]
    assert cache.file("handoffs/watch/acks.json") is not None


async def test_refresh_without_a_body_asks_for_every_source(http, tmp_path):
    app, token, _ = refresh_app(tmp_path, make_cache(http, tmp_path))
    body = (await call(app, token)).json()
    assert body["refreshing"] == ["notes"]
    assert body["skipped"] == {
        "github": "not_configured",
        "ado": "not_configured",
        "sessions": "not_configured",
        "kb": "not_configured",
    }


async def test_refresh_answers_before_a_slow_read_ends(http, github, tmp_path, monkeypatch):
    monkeypatch.setattr(hub_cache, "REFRESH_WAIT_SECONDS", 0.05)
    cache = make_cache(http, tmp_path)
    app, token, _ = refresh_app(tmp_path, cache)
    github.gate = asyncio.Event()
    body = (await call(app, token, {"sources": ["notes"]})).json()
    assert body["refreshing"] == body["pending"] == ["notes"]
    assert body["sources"]["notes"]["refreshed_at"] is None
    github.gate.set()
    await cache.refresh("poll")  # joins the read still running
    assert cache.ready
    assert github.count("tree") == 1


async def test_refresh_without_a_config_repo_skips_the_notes(tmp_path):
    app, token, _ = refresh_app(tmp_path, None)
    body = (await call(app, token, {"sources": ["notes"]})).json()
    assert body == {"refreshing": [], "skipped": {"notes": "not_configured"}, "pending": []}


@pytest.mark.parametrize(
    "body",
    [{"sources": ["notes", "mail"]}, {"sources": "notes"}, {"sources": [3]}, {"sources": None}],
)
async def test_refresh_checks_the_sources(http, tmp_path, body):
    app, token, _ = refresh_app(tmp_path, make_cache(http, tmp_path))
    answer = await call(app, token, body)
    assert answer.status_code == 422
    assert answer.json()["code"] == "invalid" and answer.json()["field"] == "sources"


async def test_refresh_is_for_paired_apps_only(http, tmp_path):
    app, _, uploader = refresh_app(tmp_path, make_cache(http, tmp_path))
    assert (await call(app, None)).json()["code"] == "unauthorized"
    answer = await call(app, uploader)
    assert answer.status_code == 403 and answer.json()["code"] == "forbidden"


async def test_routes_find_the_cache_or_answer_404(http, tmp_path):
    from intelligent_home_agent.hub import HubError
    from intelligent_home_agent.hub_cache import cache_of, notes_source

    cache = make_cache(http, tmp_path)
    app, _, _ = refresh_app(tmp_path, cache)

    class Fake:
        pass

    request = Fake()
    request.app = app
    assert cache_of(request) is cache
    assert notes_source(request) == {"notes": cache.freshness()}
    app.state.hub_cache = None
    with pytest.raises(HubError) as raised:
        cache_of(request)
    assert raised.value.status == 404


# --- Wiring ------------------------------------------------------------------------------


@pytest.fixture
def env(monkeypatch, tmp_path):
    for name in ("GITHUB_TOKEN", "ANTHROPIC_API_KEY", "NTFY_URL", "HA_TOKEN", "NOTES_REPO"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AGENT_API_TOKEN", "secret-token")
    monkeypatch.setenv("LLM_API_KEY", "sk-test")
    monkeypatch.setenv("DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("HUB_ENABLED", "true")
    monkeypatch.setenv("HUB_DIR", str(tmp_path / "hub"))
    monkeypatch.setenv("ASSISTANT_NAME", "Nova")
    get_settings.cache_clear()
    yield monkeypatch
    get_settings.cache_clear()


def test_the_app_runs_the_cache_over_the_writer_the_tools_use(env, tmp_path):
    started: list[HubCache] = []

    async def no_patterns(settings, http):
        return None

    async def run(self, poll_seconds=hub_cache.POLL_SECONDS):
        started.append(self)

    env.setattr(main, "load_crypt_patterns", no_patterns)
    env.setattr(HubCache, "run", run)
    env.setenv("GITHUB_TOKEN", "ghp_test")
    env.setenv("NOTES_REPO", "me/config")
    env.setenv("NOTES_WRITE", "true")
    env.setenv("TASKS_STORE", "github")
    get_settings.cache_clear()
    with TestClient(main.app) as client:
        cache = client.app.state.hub_cache
        assert isinstance(cache, HubCache)
        assert started == [cache]
        assert cache._file == tmp_path / "hub" / "cache.json"
        assert cache.writer is client.app.state.agent.tools.notes
        assert cache.task_folders() == {"nova/tasks": "assistant"}
        # What the agent's own tools write shows in the copy at once.
        path = "reminders/2026-11-26-call.md"
        client.portal.call(cache.writer._tell, path, REMINDER, "a" * 40)
        assert cache.file(path) == hub_cache.CachedFile(path, "a" * 40, REMINDER)
        client.portal.call(cache.writer._tell, path, None, None)
        assert cache.file(path) is None
        features = client.get(f"{BASE}/about").json()["features"]
        assert {"reminders", "handoffs", "tasks"} <= set(features)


def test_without_a_notes_repository_the_app_has_no_cache_and_refresh_skips_the_notes(env):
    with TestClient(main.app) as client:
        assert client.app.state.hub_cache is None
        minted = client.post(
            f"{BASE}/pairing-codes",
            json={"kind": "app"},
            headers={"Authorization": "Bearer secret-token"},
        ).json()
        paired = client.post(
            f"{BASE}/devices/pair", json={"code": minted["code"], "platform": "ios"}
        ).json()
        answer = client.post(
            f"{BASE}/refresh",
            json={"sources": ["notes"]},
            headers={"Authorization": f"Bearer {paired['token']}"},
        )
        assert answer.status_code == 202
        assert answer.json()["skipped"] == {"notes": "not_configured"}
