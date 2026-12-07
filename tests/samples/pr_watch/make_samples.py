"""Builds a synthetic pr-watch folder and shared snapshot, then runs the real
``pr_watch.py status`` on them with a frozen clock, to write the Hub's test samples
(``repo.json``, ``snapshot.json``, ``status.json``) used by ``tests/test_hub_prs.py``.

    python3 -I tests/samples/pr_watch/make_samples.py <pr_watch.py> tests/samples/pr_watch

``pr_watch.py`` is the pr-watch skill's script (``~/.claude/skills/pr-watch/pr_watch.py``
on a computer that has it). It prints the first 12 characters of the script's sha256: keep
them in ``SAMPLES_FROM`` of ``tests/test_hub_prs.py``.
"""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import sys
import tempfile
from datetime import UTC, datetime
from pathlib import Path
from zoneinfo import ZoneInfo

NOW = datetime(2026, 11, 26, 14, 30, tzinfo=UTC)
ZONE = ZoneInfo("Europe/Paris")

GH = "https://github.com/acme/widgets/pull/"
ADO = "https://dev.azure.com/contoso/Shop/_git/shop-api/pullrequest/"


def check(state, required=True, link=None, **extra):
    return {"state": state, "required": required, "link": link, **extra}


def seen(
    title,
    status="open",
    target="main",
    source="",
    votes=None,
    comments=None,
    checks=None,
    conflicts=False,
    updated="2026-11-26T09:25Z",
    description="",
):
    out = {
        "title": title,
        "description": description,
        "status": status,
        "target": target,
        "source": source,
        "conflicts": conflicts,
        "votes": votes or {},
        "comments": comments or {},
        "updated": updated,
    }
    if checks is not None:
        out["checks"] = checks
    return out


def comment(author, text, file=None, author_id=None):
    return {"author": author, "author_id": author_id or author, "text": text, "file": file}


RUN = "https://github.com/acme/widgets/actions/runs/"

records = {
    # CI failed, an unread comment kept by a quiet check, and the snapshot newer with a vote,
    # a bot comment and a comment by the person checking (left out).
    GH + "412": {
        "note": "opened by you",
        "auto": "opened",
        "added": "2026-11-20T08:00Z",
        "checked": "2026-11-26T10:00Z",
        "unread": ["new comment by jane on src/a.py: please rename this"],
        "seen": seen(
            "fix(deps): bump foo",
            source="fix/deps/bump-foo",
            comments={"issue/1": comment("jane", "please rename this", "src/a.py")},
            checks={
                "build": check("passed", None, RUN + "1/job/11", run=11),
                "lint": check("running", None, RUN + "2/job/22", run=22),
            },
        ),
    },
    # Stacked on #412, no CI: waits for it.
    GH + "413": {
        "note": "",
        "added": "2026-11-21T08:00Z",
        "checked": "2026-11-26T14:00Z",
        "seen": seen("feat: use foo", target="fix/deps/bump-foo", source="feat/use-foo", checks={}),
    },
    # Approved, CI green: the merge; acked with the same alert.
    GH + "420": {
        "note": "",
        "added": "2026-11-21T08:00Z",
        "checked": "2026-11-26T14:00Z",
        "seen": seen(
            "docs: readme",
            source="docs/readme",
            votes={"bob": "approved"},
            checks={"build": check("passed", None, RUN + "3/job/33", run=33)},
        ),
    },
    # Conflicts, parked: its news are hidden.
    GH + "421": {
        "note": "",
        "added": "2026-11-21T08:00Z",
        "checked": "2026-11-26T10:00Z",
        "parked": "2026-11-20T10:00Z",
        "parkedWhy": "waiting for a decision",
        "unread": ["bob voted approved"],
        "seen": seen(
            "refactor: split",
            source="refactor/split",
            conflicts=True,
            checks={"build": check("passed", None)},
        ),
    },
    # Changes requested, reviewed by the user.
    GH + "430": {
        "note": "approved by you",
        "auto": "approved",
        "reviewed": True,
        "added": "2026-11-22T08:00Z",
        "checked": "2026-11-26T14:00Z",
        "seen": seen(
            "feat: big one",
            source="feat/big",
            votes={"carol": "changes requested"},
            checks={"build": check("passed", None)},
        ),
    },
    # A review, CI green.
    GH + "431": {
        "note": "",
        "added": "2026-11-22T08:00Z",
        "checked": "2026-11-26T14:00Z",
        "seen": seen("chore: tidy", source="chore/tidy", checks={"build": check("passed", None)}),
    },
    # Merged according to the snapshot, the record not moved yet.
    GH + "432": {
        "note": "",
        "added": "2026-11-22T08:00Z",
        "checked": "2026-11-26T08:00Z",
        "seen": seen("fix: typo", source="fix/typo", checks={"build": check("passed", None)}),
    },
    # Azure DevOps: approved, its required build expired: queue it again. The ack is for an
    # older alert, so it no longer holds.
    ADO + "77": {
        "note": "opened by you",
        "auto": "opened",
        "added": "2026-11-20T08:00Z",
        "checked": "2026-11-26T11:00Z",
        "seen": seen(
            "Feature/77 orders",
            status="active",
            target="develop",
            source="feature/orders",
            votes={"Jane Doe": "approved"},
            checks={
                "build-validation": check(
                    "expired",
                    True,
                    "https://dev.azure.com/contoso/Shop/_build/results?buildId=9",
                    build=9,
                    evaluation="e9",
                ),
                "sonar": check("failed", False),
            },
        ),
    },
    # Azure DevOps: required CI running, no vote; acked until a day already passed.
    ADO + "78": {
        "note": "",
        "added": "2026-11-20T08:00Z",
        "checked": "2026-11-26T11:00Z",
        "seen": seen(
            "Feature/78 basket",
            status="active",
            target="develop",
            source="feature/basket",
            checks={"build-validation": check("running", True)},
        ),
    },
    # Azure DevOps: a review, then CI queued again; a new comment from a human in the snapshot.
    ADO + "79": {
        "note": "",
        "added": "2026-11-20T08:00Z",
        "checked": "2026-11-26T11:00Z",
        "seen": seen(
            "Feature/79 search",
            status="active",
            target="develop",
            source="feature/search",
            comments={"1/1": comment("Jane Doe", "Looks good", None, "jd-1")},
            checks={"build-validation": check("expired", True)},
        ),
    },
    # A failed required check, no snapshot entry: the record is what is shown.
    ADO + "80": {
        "note": "",
        "added": "2026-11-20T08:00Z",
        "checked": "2026-11-26T11:00Z",
        "seen": seen(
            "Feature/80 export",
            status="active",
            target="develop",
            source="feature/export",
            votes={"Jane Doe": "waiting for author"},
            checks={"build-validation": check("failed", True)},
        ),
    },
}

shared_prs = {
    GH + "412": {
        "at": "2026-11-26T14:28:10Z",
        "me": "ana",
        "seen": seen(
            "fix(deps): bump foo",
            source="fix/deps/bump-foo",
            votes={"bob": "approved"},
            comments={
                "issue/1": comment("jane", "please rename this", "src/a.py"),
                "issue/2": comment("renovate", "Rebased", None),
                "review/3": comment("ana", "done", "src/a.py"),
                "summary/4": comment("bob", "LGTM\nnice", None),
            },
            checks={
                "build": check("failed", None, RUN + "1/job/11", run=11),
                "lint": check("passed", None, RUN + "2/job/22", run=22),
            },
            updated="2026-11-26T14:20Z",
        ),
    },
    GH + "432": {
        "at": "2026-11-26T14:28:10Z",
        "me": "ana",
        "seen": seen(
            "fix: typo",
            status="merged",
            source="fix/typo",
            checks={"build": check("passed", None)},
            updated="2026-11-26T13:00Z",
        ),
    },
    # Older than its record: the record wins.
    GH + "431": {
        "at": "2026-11-26T09:00:00Z",
        "me": "ana",
        "seen": seen(
            "chore: tidy (old)", source="chore/tidy", checks={"build": check("failed", None)}
        ),
    },
    ADO + "79": {
        "at": "2026-11-26T12:00:00Z",
        "me": "me-id",
        "seen": seen(
            "Feature/79 search",
            status="active",
            target="develop",
            source="feature/search",
            comments={
                "1/1": comment("Jane Doe", "Looks good", None, "jd-1"),
                "2/1": comment("Jane Doe", "One more thing", "/src/search.ts", "jd-1"),
                "3/1": comment("Me", "ok", None, "me-id"),
            },
            checks={"build-validation": check("expired", True)},
        ),
    },
}

done = {
    GH + "398": {
        "note": "",
        "added": "2026-11-18T08:00Z",
        "checked": "2026-11-25T18:00Z",
        "ended": "2026-11-25T18:00Z",
        "reviewed": True,
        "seen": seen("feat: first", status="merged", source="feat/first", checks={}),
    },
    ADO + "70": {
        "note": "",
        "added": "2026-11-18T08:00Z",
        "checked": "2026-11-26T07:00Z",
        "ended": "2026-11-26T07:00Z",
        "seen": seen("Feature/70 old", status="abandoned", target="develop", checks={}),
    },
}

ADO_BUILD = "https://dev.azure.com/contoso/Shop/_build/results?buildId="


def build(url, repo, status, queued, started="", ended="", **extra):
    return {
        "url": url,
        "repo": repo,
        "pipeline": extra.pop("pipeline", "deploy"),
        "number": extra.pop("number", url.rsplit("=", 1)[-1].rsplit("/", 1)[-1]),
        "branch": extra.pop("branch", "main"),
        "status": status,
        "requestedBy": extra.pop("requestedBy", "Ana"),
        "trigger": extra.pop("trigger", "manual"),
        "commit": extra.pop("commit", "fix: something"),
        "queued": queued,
        "started": started,
        "ended": ended,
        **extra,
    }


stored_builds = {
    "checked": "2026-11-26T13:00Z",
    "builds": [
        build(ADO_BUILD + "101", "Shop", "running", "2026-11-26T12:55Z", "2026-11-26T12:56Z"),
        build(
            ADO_BUILD + "100",
            "Shop",
            "failed",
            "2026-11-26T11:00Z",
            "2026-11-26T11:01Z",
            "2026-11-26T11:20Z",
            number="20261126.1",
        ),
        build(
            ADO_BUILD + "99",
            "Shop",
            "succeeded",
            "2026-11-26T09:00Z",
            "2026-11-26T09:01Z",
            "2026-11-26T09:10Z",
            trigger="push",
        ),
        build(
            ADO_BUILD + "90",
            "Shop",
            "failed",
            "2026-11-24T09:00Z",
            "2026-11-24T09:01Z",
            "2026-11-24T09:10Z",
        ),
        build(
            ADO_BUILD + "98",
            "Shop",
            "partially succeeded",
            "2026-11-26T08:00Z",
            "2026-11-26T08:01Z",
            "2026-11-26T08:30Z",
            stale=True,
        ),
        build(
            RUN + "500",
            "widgets",
            "failed",
            "2026-11-26T10:00Z",
            "2026-11-26T10:00Z",
            "2026-11-26T10:05Z",
            pipeline="CI",
            trigger="push",
        ),
    ],
}

shared_builds = [
    build(RUN + "501", "widgets", "queued", "2026-11-26T14:27Z", pipeline="Release"),
    build(
        RUN + "500",
        "widgets",
        "failed",
        "2026-11-26T10:00Z",
        "2026-11-26T10:00Z",
        "2026-11-26T10:05Z",
        pipeline="CI",
        trigger="push",
    ),
    build(
        RUN + "499",
        "widgets",
        "canceled",
        "2026-11-26T09:00Z",
        "2026-11-26T09:00Z",
        "2026-11-26T09:02Z",
        pipeline="CI",
        trigger="push",
    ),
]

stored_reviews = {
    "checked": "2026-11-26T13:00Z",
    "reviews": [
        {
            "url": GH.replace("widgets", "gadgets") + "77",
            "repo": "gadgets",
            "number": "77",
            "title": "old github request",
            "author": "jane",
            "updated": "2026-11-25T10:00Z",
        },
        {
            "url": ADO + "81",
            "repo": "shop-api",
            "number": "81",
            "title": "Feature/81 cart",
            "author": "Jane Doe",
            "updated": "2026-11-26T09:00Z",
        },
    ],
    "announced": [],
}

shared_reviews = [
    {
        "url": "https://github.com/acme/gadgets/pull/78",
        "repo": "gadgets",
        "number": "78",
        "title": "feat: gizmo",
        "author": "dan",
        "updated": "2026-11-26T12:00Z",
    },
]

ISSUE = "https://github.com/acme/widgets/issues/"
stored_issues = {
    "checked": "2026-11-26T13:00Z",
    "issues": [],
    "seen": {
        ISSUE + "9": {
            "state": "open",
            "reason": "",
            "labels": ["bug"],
            "comments": 2,
            "at": "2026-11-25T10:00:00Z",
        },
        ISSUE + "10": {
            "state": "open",
            "reason": "",
            "labels": [],
            "comments": 0,
            "at": "2026-11-20T10:00:00Z",
        },
    },
    "unread": {ISSUE + "10": ["labeled question"]},
    "dismissed": [ISSUE + "11"],
}

shared_issues = [
    {
        "url": ISSUE + "9",
        "repo": "widgets",
        "owner": "acme",
        "number": "9",
        "title": "Crash on start",
        "author": "erin",
        "state": "closed",
        "reason": "not planned",
        "labels": ["bug", "wontfix"],
        "comments": 4,
        "at": "2026-11-26T12:00:00Z",
        "updated": "2026-11-26T12:00Z",
        "closed": "2026-11-26T12:00Z",
        "newComments": [
            {"author": "erin", "at": "2026-11-26T11:00:00Z", "text": "still\nbroken"},
            {"author": "renovate", "at": "2026-11-26T11:30:00Z", "text": "bump"},
            {"author": "erin", "at": "2026-11-24T11:30:00Z", "text": "older"},
        ],
    },
    {
        "url": ISSUE + "10",
        "repo": "widgets",
        "owner": "acme",
        "number": "10",
        "title": "Docs",
        "author": "ana",
        "state": "open",
        "reason": "",
        "labels": ["question"],
        "comments": 0,
        "at": "2026-11-21T10:00:00Z",
        "updated": "2026-11-21T10:00Z",
        "closed": "",
    },
    {
        "url": ISSUE + "11",
        "repo": "widgets",
        "owner": "acme",
        "number": "11",
        "title": "Dismissed",
        "author": "ana",
        "state": "open",
        "reason": "",
        "labels": [],
        "comments": 0,
        "at": "2026-11-26T13:00:00Z",
        "updated": "2026-11-26T13:00Z",
        "closed": "",
    },
]

config = {"bots": ["renovate"], "ignoreAuthors": ["ignored-bot"]}


def main() -> None:
    script, out = Path(sys.argv[1]), Path(sys.argv[2])
    work = Path(tempfile.mkdtemp(prefix="pr-watch-samples-"))
    watch = work / "sync" / "pr-watch"
    (watch / "done").mkdir(parents=True)
    (watch / "steps").mkdir()
    os.environ.update(
        {
            "PR_WATCH_DIR": str(watch),
            "PR_WATCH_SHARED": "off",
            "XDG_CACHE_HOME": str(work / "cache"),
            "CLAUDE_CONFIG_DIR": str(work / "claude"),
            "GITHUB_TOKEN": "none",
        }
    )
    spec = importlib.util.spec_from_file_location("pr_watch", script)
    pr_watch = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(pr_watch)

    class Frozen(datetime):
        @classmethod
        def now(cls, tz=None):
            return NOW.astimezone(tz) if tz else NOW.astimezone(ZONE).replace(tzinfo=None)

    pr_watch.datetime = Frozen
    files: dict[str, str] = {}

    def put(path: Path, value) -> None:
        if isinstance(value, str):
            text = value
        else:
            text = json.dumps(value, ensure_ascii=False, indent=1) + "\n"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        files[str(path.relative_to(watch.parent))] = text

    for url, entry in records.items():
        put(pr_watch.entry_path(url), {"url": url, **entry})
    for url, entry in done.items():
        put(watch / "done" / pr_watch.entry_path(url).name, {"url": url, **entry})
    put(watch / "builds.json", stored_builds)
    put(watch / "reviews.json", stored_reviews)
    put(watch / "issues.json", stored_issues)
    put(watch / "config.json", config)
    put(watch / "dismissed.txt", "https://github.com/acme/widgets/pull/1\n")
    steps = {
        "url": ADO_BUILD + "100",
        "steps": [
            {"name": "Restore", "job": "Build", "state": "succeeded", "errors": []},
            {"name": "Test", "job": "Build", "state": "failed", "errors": ["3 tests failed"]},
        ],
    }
    put(pr_watch._steps_path(ADO_BUILD + "100"), steps)

    # The acks: #420 for its current alert, #77 for an older one, #78 until a passed day, a
    # failed run, and a URL nobody tracks.
    alert_420 = {"waiting": "the merge", "conflicts": False, "comments": []}
    acks = {
        GH + "420": {
            "alert": alert_420,
            "until": "",
            "note": "after the release",
            "at": "2026-11-26T09:00Z",
        },
        ADO + "77": {
            "alert": {"waiting": "a review", "conflicts": False, "comments": []},
            "until": "",
            "note": "",
            "at": "2026-11-25T09:00Z",
        },
        ADO + "78": {
            "alert": {"waiting": "CI", "conflicts": False, "comments": []},
            "until": "2026-11-25",
            "note": "",
            "at": "2026-11-24T09:00Z",
        },
        ADO_BUILD + "100": {
            "alert": {"status": "failed", "ended": "2026-11-26T11:20Z"},
            "until": "2026-12-02",
            "note": "known",
            "at": "2026-11-26T12:00Z",
        },
        "https://github.com/acme/gone/pull/5": {"alert": {}, "until": "", "note": "", "at": ""},
    }
    put(watch / "acks.json", acks)

    snapshot = {
        "version": 1,
        "sections": {
            "github": {
                "at": "2026-11-26T14:28:10Z",
                "by": "mac",
                "prs": {u: v for u, v in shared_prs.items() if u.startswith(GH)},
                "builds": shared_builds,
                "reviews": shared_reviews,
                "issues": shared_issues,
                "kinds": {
                    "prs": "2026-11-26T14:28:10Z",
                    "runs": "2026-11-26T14:28:10Z",
                    "lists": "2026-11-26T14:28:10Z",
                    "running": "2026-11-26T14:28:10Z",
                },
            },
            "ado": {
                "at": "2026-11-26T12:00:00Z",
                "by": "windows",
                "prs": {u: v for u, v in shared_prs.items() if u.startswith(ADO)},
                "builds": [],
                "reviews": [],
                "issues": [],
                # Lists older than reviews.json: the stored Azure DevOps requests are kept.
                "kinds": {
                    "prs": "2026-11-26T12:00:00Z",
                    "runs": "2026-11-26T12:00:00Z",
                    "lists": "2026-11-26T10:00:00Z",
                },
            },
        },
    }
    (work / "cache" / "pr-watch").mkdir(parents=True)
    shared = work / "cache" / "pr-watch" / "shared.json"
    shared.write_text(json.dumps(snapshot), encoding="utf-8")
    pr_watch.low_power = lambda: False

    printed = io.StringIO()
    with contextlib.redirect_stdout(printed):
        pr_watch.status("cached")
    status = json.loads(printed.getvalue())
    # The steps file's path is this run's temporary folder: kept as its name.
    for row in status["builds"]:
        if "stepsFile" in row:
            row["stepsFile"] = Path(row["stepsFile"]).name

    out.mkdir(parents=True, exist_ok=True)
    listed = json.dumps(files, ensure_ascii=False, indent=1, sort_keys=True)
    (out / "repo.json").write_text(listed + "\n")
    (out / "snapshot.json").write_text(json.dumps(snapshot, ensure_ascii=False, indent=1) + "\n")
    (out / "status.json").write_text(json.dumps(status, ensure_ascii=False, indent=1) + "\n")
    digest = hashlib.sha256(script.read_bytes()).hexdigest()[:12]
    print(f"written to {out} from pr_watch.py {digest}")


if __name__ == "__main__":
    main()
