import json
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace

import httpx
import pytest

from intelligent_home_agent import hub_dev, hub_github
from intelligent_home_agent.hub_github import (
    NO_DETAILS,
    HostDown,
    build_id,
    run_steps_of,
    steps_path,
)
from intelligent_home_agent.hub_space import SpaceSettings
from tests.test_hub_github import ADO_RUN_URL, BASE, RUN_URL, Wiring, make_app

TOKEN = "ghp_" + "A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8"
JOBS = "repos/acme/widgets/actions/runs/900/jobs"


def step(name, status="completed", conclusion="success"):
    return {
        "name": name,
        "status": status,
        "conclusion": conclusion if status == "completed" else None,
    }


def job(job_id, name, steps, status="completed", conclusion="success"):
    return {
        "id": job_id,
        "name": name,
        "status": status,
        "conclusion": conclusion if status == "completed" else None,
        "steps": steps,
    }


def running_jobs():
    return [
        job(1, "tests", [step("Set up job"), step("Tests")]),
        job(
            2,
            "deploy",
            [
                step("Set up job"),
                step("Build image", "in_progress"),
                step("Push image", "queued"),
            ],
            "in_progress",
        ),
    ]


def failed_jobs():
    return [
        job(1, "tests", [step("Set up job"), step("Tests")]),
        job(
            2,
            "deploy",
            [
                step("Set up job"),
                step("Build image", conclusion="failure"),
                step("Push image", conclusion="skipped"),
                step("Smoke test", conclusion="cancelled"),
            ],
            conclusion="failure",
        ),
    ]


@pytest.fixture
async def routes(tmp_path, monkeypatch):
    # The runs listed are those of the last day (hub_prs.BUILD_HOURS).
    monkeypatch.setattr(hub_dev, "utcnow", lambda: datetime(2026, 11, 26, 13, 0, tzinfo=UTC))
    wired = Wiring(tmp_path)
    del wired.repo.files[steps_path(RUN_URL)]
    wired.host.runs[900] = {"id": 900, "status": "in_progress"}
    wired.host.run_jobs[900] = running_jobs()
    await wired.cache.refresh("startup")
    app, token, _ = make_app(wired, tmp_path)
    app.include_router(hub_dev.router)
    app.state.hub_space = SpaceSettings(tmp_path / "hub" / "settings.json", "Europe/Paris")
    app.state.settings = SimpleNamespace(timezone="Europe/Paris", hub_github_actions=False)
    yield SimpleNamespace(app=app, token=token, w=wired)
    await wired.http.aclose()


async def get(routes, url: str = RUN_URL) -> httpx.Response:
    transport = httpx.ASGITransport(app=routes.app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as client:
        return await client.get(
            f"{BASE}/dev/builds/{build_id(url)}",
            headers={"Authorization": f"Bearer {routes.token}"},
        )


def end(w) -> None:
    w.host.runs[900] = {"id": 900, "status": "completed"}
    w.host.run_jobs[900] = failed_jobs()
    w.host.annotations[2] = [
        {"annotation_level": "warning", "message": "Node 16 is deprecated"},
        {"annotation_level": "failure", "path": "Dockerfile", "message": "COPY failed"},
    ]


async def test_a_running_runs_steps_are_read_on_github(routes):
    answer = await get(routes)
    assert answer.status_code == 200, answer.text
    body = answer.json()
    assert body["steps_available"] is True and body["live"] is True and body["ended"] is False
    assert [(s["job"], s["name"], s["state"]) for s in body["steps"]] == [
        ("tests", "Set up job", "succeeded"),
        ("tests", "Tests", "succeeded"),
        ("deploy", "Set up job", "succeeded"),
        ("deploy", "Build image", "running"),
        ("deploy", "Push image", "queued"),
    ]
    assert body["fetched"]
    # Nothing is kept while it runs: the steps still change.
    assert steps_path(RUN_URL) not in routes.w.repo.files


async def test_an_ended_run_says_why_it_failed_and_its_steps_are_kept(routes):
    w = routes.w
    end(w)
    body = (await get(routes)).json()
    assert body["live"] is True and body["ended"] is True
    by_name = {s["name"]: s for s in body["steps"]}
    assert by_name["Build image"] == {
        "name": "Build image",
        "job": "deploy",
        "state": "failed",
        "errors": ["Dockerfile: COPY failed"],
    }
    assert by_name["Push image"]["errors"] == []
    assert by_name["Smoke test"]["state"] == "canceled"
    assert by_name["Smoke test"]["errors"] == [NO_DETAILS]
    kept = json.loads(w.repo.files[steps_path(RUN_URL)])
    assert kept["url"] == RUN_URL and kept["steps"] == body["steps"]

    # From then on the kept steps answer, GitHub is not asked again.
    await w.cache.refresh("poll")
    w.clock.now += hub_github.RUN_KEPT + timedelta(seconds=1)
    asked = len(w.host.asked("GET", JOBS))
    again = (await get(routes)).json()
    assert again["live"] is False and again["steps"] == body["steps"]
    assert len(w.host.asked("GET", JOBS)) == asked


async def test_steps_a_computer_kept_meanwhile_stay_as_they_are(routes):
    w = routes.w
    end(w)
    computer = '{"url": "' + RUN_URL + '", "steps": []}'
    real_version = w.writer.version

    async def computer_wrote_first(path):
        if path == steps_path(RUN_URL):
            w.repo.set(path, computer)
        return await real_version(path)

    w.writer.version = computer_wrote_first
    assert (await get(routes)).json()["ended"] is True
    assert json.loads(w.repo.files[steps_path(RUN_URL)]) == json.loads(computer)


async def test_jobs_that_all_ended_in_a_run_still_going_are_not_kept(routes):
    w = routes.w
    end(w)
    w.host.runs[900] = {"id": 900, "status": "in_progress"}
    body = (await get(routes)).json()
    assert body["ended"] is False
    assert steps_path(RUN_URL) not in w.repo.files


async def test_github_is_asked_again_only_once_the_read_is_old(routes):
    w = routes.w
    await get(routes)
    await get(routes)
    assert len(w.host.asked("GET", JOBS)) == 1
    w.clock.now += hub_github.RUN_KEPT + timedelta(seconds=1)
    await get(routes)
    assert len(w.host.asked("GET", JOBS)) == 2


async def test_a_step_name_holding_a_token_is_masked(routes):
    routes.w.host.run_jobs[900][1]["steps"][1]["name"] = f"Deploy with {TOKEN}"
    body = (await get(routes)).json()
    assert TOKEN not in json.dumps(body)


async def test_github_down_leaves_the_steps_unavailable(routes):
    routes.w.host.down = True
    answer = await get(routes)
    assert answer.status_code == 200, answer.text
    body = answer.json()
    assert body["steps"] == [] and body["steps_available"] is False
    assert body["live"] is False and body["steps_error"].startswith("GitHub")


async def test_an_azure_devops_run_never_asks_github(routes):
    body = (await get(routes, ADO_RUN_URL)).json()
    assert body["steps_available"] is False and body["live"] is False
    assert routes.w.host.asked("GET", "repos/") == []


@pytest.mark.parametrize("found", [None, {}, {"jobs": "x"}, []])
def test_an_odd_answer_is_not_steps(found):
    with pytest.raises(HostDown):
        run_steps_of(found, {})


def test_odd_jobs_and_steps_are_left_out():
    steps, ended = run_steps_of(
        {"jobs": ["x", job(1, "a", ["y", step("Ok"), step("Odd", conclusion="stale")])]}, {}
    )
    assert [s["name"] for s in steps] == ["Ok"] and ended is True


def test_no_jobs_yet_is_not_ended():
    assert run_steps_of({"jobs": []}, {}) == ([], False)
