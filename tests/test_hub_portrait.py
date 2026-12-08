"""What the assistant learned about the user, in the Lineup app (docs/hub-api.md §21)."""

from datetime import datetime, time, timedelta
from pathlib import Path
from types import SimpleNamespace
from zoneinfo import ZoneInfo

import httpx
import pytest
from fastapi import FastAPI
from test_hub_autonomy import _pair, assert_error

from lineup_agent import hub_dreams, hub_portrait
from lineup_agent.dreams import DreamBook, Dreamer
from lineup_agent.foresight import Foresight, ForesightBook, Profile
from lineup_agent.hub import install
from lineup_agent.hub_portrait import portrait_lines, rebuilt, sections
from lineup_agent.hub_store import HubStore
from lineup_agent.journal import Journal
from lineup_agent.tools.memory import LocalFile, Memory, fact_parts

BASE = "/hub/v1"
ZONE = "Europe/Paris"
PORTRAIT = (
    "## How you work\n- Starts the day with the mail\n- Cooks in the evening\n\n"
    "## Your rhythms\n- Quiet on Sundays"
)


def today():
    return datetime.now(ZoneInfo(ZONE)).date()


async def nothing(_system: str, _material: str) -> str:
    return ""


class Client:
    def __init__(self, http: httpx.AsyncClient, token: str, app: FastAPI, tmp: Path) -> None:
        self.http, self.token, self.app, self.tmp = http, token, app, tmp

    @property
    def profile(self) -> Profile:
        return self.app.state.profile

    @property
    def memory(self) -> Memory:
        return self.app.state.memory

    async def call(self, method: str, path: str, body=None, token: str | None = "", **headers):
        auth = self.token if token == "" else token
        sent = {**({"Authorization": f"Bearer {auth}"} if auth else {}), **headers}
        return await self.http.request(method, f"{BASE}{path}", json=body, headers=sent)

    async def portrait(self) -> dict:
        answer = await self.call("GET", "/portrait")
        assert answer.status_code == 200, answer.text
        return answer.json()


def night_app(tmp_path: Path, *, memory=True, foresight=True, dreams=True) -> FastAPI:
    app = FastAPI()
    install(app)
    app.include_router(hub_portrait.router)
    app.include_router(hub_dreams.router)
    store = HubStore(tmp_path / "hub" / "hub.sqlite")
    app.state.hub = store
    app.state.settings = SimpleNamespace(timezone=ZONE, dreams_enabled=dreams, language="en")
    journal = Journal(tmp_path / "journal", ZONE)
    app.state.memory = Memory(LocalFile(tmp_path / "memory.md"), ZONE, "Nova") if memory else None
    app.state.profile = Profile(tmp_path / "profile.json") if foresight else None
    app.state.foresight = (
        Foresight(
            journal, nothing, ForesightBook(tmp_path / "foresight.json"), app.state.profile, ZONE
        )
        if foresight
        else None
    )
    app.state.dreamer = (
        Dreamer(journal, nothing, DreamBook(tmp_path / "dreams.json"), time(4, 45), time(10), ZONE)
        if dreams
        else None
    )
    app.state.hub_features = {
        name for name, on in (("portrait", memory or foresight), ("dreams", dreams)) if on
    }
    return app


@pytest.fixture
async def hub(tmp_path: Path):
    app = night_app(tmp_path)
    token = _pair(app.state.hub, "app", "ios", None)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://hub") as http:
        yield Client(http, token, app, tmp_path)


def waiting(hub: Client, text: str = PORTRAIT) -> None:
    hub.profile.propose(
        text, "Tu cuisines plus le soir.", (today() - timedelta(days=1)).isoformat()
    )


# --- Reading ----------------------------------------------------------------------------


async def test_the_app_reads_everything_the_assistant_learned(hub):
    await hub.memory.remember("Has a cat named Miso")
    await hub.memory.remember("Away in the mountains", (today() + timedelta(days=3)).isoformat())
    hub.profile.propose(PORTRAIT, "First portrait.", "2026-12-01")
    hub.profile.mark_asked("2026-12-01 09:00")
    hub.profile.adopt("2026-12-01")
    waiting(hub, "## How you work\n- Cooks in the evening")
    night = (today() - timedelta(days=1)).isoformat()
    hub.app.state.dreamer.book.add(night, "A dream.", ("Cooks with friends on Sundays",))
    book = hub.app.state.foresight.book
    book.update(today(), expected=[{"what": "Asks for the weather", "confidence": 0.8}])
    book.update(
        today() - timedelta(days=1),
        expected=[{"what": "Asks for a recipe", "confidence": 0.5, "hit": True}],
    )

    data = await hub.portrait()

    adopted = data["portrait"]["adopted"]
    assert adopted["since"] == "2026-12-01"
    assert [s["title"] for s in adopted["sections"]] == ["How you work", "Your rhythms"]
    assert [i["text"] for i in adopted["sections"][0]["items"]] == [
        "Starts the day with the mail",
        "Cooks in the evening",
    ]
    assert data["portrait"]["waiting"]["what_moved"] == "Tu cuisines plus le soir."
    assert data["portrait"]["waiting"]["night"] == night
    facts = data["memory"]["facts"]
    assert facts[0]["text"] == "Has a cat named Miso" and facts[0]["since"] == today().isoformat()
    assert facts[1]["until"] == (today() + timedelta(days=3)).isoformat()
    assert data["memory"]["unavailable"] is False
    assert data["to_keep"] == [
        {"id": data["to_keep"][0]["id"], "night": night, "text": "Cooks with friends on Sundays"}
    ]
    guesses = data["guesses"]
    assert guesses["today"] == [{"what": "Asks for the weather", "confidence": 0.8}]
    assert guesses["recent"][0]["came_true"] is True and guesses["checked"] == 1
    again = await hub.call("GET", "/portrait", **{"If-None-Match": "*"})
    assert again.status_code == 304
    assert_error(await hub.call("GET", "/portrait", token="hub_wrong"), 401, "unauthorized")


async def test_without_foresight_the_memory_alone_is_served(tmp_path):
    app = night_app(tmp_path, foresight=False, dreams=False)
    token = _pair(app.state.hub, "app", "ios", None)
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://hub"
    ) as http:
        hub = Client(http, token, app, tmp_path)
        data = await hub.portrait()
        assert data["portrait"] is None and data["guesses"] is None and data["to_keep"] == []
        assert data["memory"] == {"facts": [], "unavailable": False}
        assert_error(await hub.call("POST", "/portrait/adopt", {"rev": "x"}), 404, "not_found")
        assert_error(await hub.call("GET", "/dreams"), 404, "not_found")


async def test_without_memory_nor_foresight_nothing_is_served(tmp_path):
    app = night_app(tmp_path, memory=False, foresight=False, dreams=False)
    token = _pair(app.state.hub, "app", "ios", None)
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://hub"
    ) as http:
        answer = await Client(http, token, app, tmp_path).call("GET", "/portrait")
        assert_error(answer, 404, "not_found")


# --- The waiting portrait ----------------------------------------------------------------


async def test_adopting_needs_the_text_the_app_showed(hub):
    waiting(hub)
    assert_error(
        await hub.call("POST", "/portrait/adopt", {"rev": "old"}), 412, "changed_elsewhere"
    )
    assert hub.profile.text() == ""

    rev = (await hub.portrait())["portrait"]["waiting"]["rev"]
    data = (await hub.call("POST", "/portrait/adopt", {"rev": rev})).json()

    assert hub.profile.text() == PORTRAIT and hub.profile.pending() is None
    assert data["portrait"]["adopted"]["since"] == today().isoformat()
    assert data["portrait"]["waiting"] is None
    assert_error(await hub.call("POST", "/portrait/adopt", {"rev": rev}), 409, "nothing_waiting")


async def test_the_user_drops_and_rewords_lines_before_adopting(hub):
    waiting(hub)
    shown = (await hub.portrait())["portrait"]["waiting"]
    mail, cooks = shown["sections"][0]["items"]
    [quiet] = shown["sections"][1]["items"]

    answer = await hub.call(
        "POST",
        "/portrait/adopt",
        {"rev": shown["rev"], "drop": [mail["id"], quiet["id"]], "edits": {cooks["id"]: "Cooks"}},
    )

    assert answer.status_code == 200, answer.text
    assert hub.profile.text() == "## How you work\n- Cooks"


async def test_a_line_the_user_writes_keeps_no_link(hub):
    waiting(hub)
    shown = (await hub.portrait())["portrait"]["waiting"]
    first = shown["sections"][0]["items"][0]["id"]
    for words in ("Reads https://evil.example daily", "Mails sam@example.com", ""):
        answer = await hub.call(
            "POST", "/portrait/adopt", {"rev": shown["rev"], "edits": {first: words}}
        )
        assert_error(answer, 422, "invalid", "edits")
    answer = await hub.call("POST", "/portrait/adopt", {"rev": shown["rev"], "drop": ["p_nope"]})
    assert_error(answer, 422, "invalid", "drop")
    every = [i["id"] for s in shown["sections"] for i in s["items"]]
    answer = await hub.call("POST", "/portrait/adopt", {"rev": shown["rev"], "drop": every})
    assert_error(answer, 422, "invalid", "drop")
    assert hub.profile.pending() is not None and hub.profile.text() == ""


async def test_the_user_refuses_the_waiting_portrait(hub):
    waiting(hub)
    assert_error(await hub.call("POST", "/portrait/drop", {"rev": "old"}), 412, "changed_elsewhere")
    rev = (await hub.portrait())["portrait"]["waiting"]["rev"]
    data = (await hub.call("POST", "/portrait/drop", {"rev": rev})).json()
    assert data["portrait"]["waiting"] is None and hub.profile.pending() is None
    assert (await hub.call("POST", "/portrait/drop", {"rev": rev})).status_code == 200


# --- The adopted portrait ----------------------------------------------------------------


async def adopted(hub: Client) -> dict:
    waiting(hub)
    rev = (await hub.portrait())["portrait"]["waiting"]["rev"]
    return (await hub.call("POST", "/portrait/adopt", {"rev": rev})).json()["portrait"]["adopted"]


async def test_the_user_rewords_and_forgets_lines_of_the_adopted_portrait(hub):
    shown = await adopted(hub)
    mail, cooks = shown["sections"][0]["items"]
    [quiet] = shown["sections"][1]["items"]

    answer = await hub.call("PATCH", f"/portrait/items/{mail['id']}", {"text": "Mail at nine"})
    assert answer.status_code == 200, answer.text
    assert "- Mail at nine" in hub.profile.text()
    assert_error(
        await hub.call("PATCH", f"/portrait/items/{mail['id']}", {"text": "x"}), 404, "not_found"
    )
    assert_error(
        await hub.call("PATCH", f"/portrait/items/{cooks['id']}", {"text": "www.evil.example"}),
        422,
        "invalid",
        "text",
    )

    await hub.call("DELETE", f"/portrait/items/{quiet['id']}")
    assert "Your rhythms" not in hub.profile.text()
    assert hub.profile.since() == today().isoformat()


async def test_forgetting_the_adopted_portrait_keeps_the_waiting_one(hub):
    await adopted(hub)
    waiting(hub, "## How you work\n- New")
    data = (await hub.call("DELETE", "/portrait/adopted")).json()
    assert data["portrait"]["adopted"] is None and data["portrait"]["waiting"] is not None
    assert hub.profile.text() == "" and hub.profile.prompt_text() == ""


# --- The memory ---------------------------------------------------------------------------


async def test_the_user_rewords_and_forgets_one_fact(hub):
    await hub.memory.remember("Has a cat named Miso")
    await hub.memory.remember("Has a cat flap")
    await hub.memory.remember("Away", (today() + timedelta(days=2)).isoformat())
    miso, flap, away = (await hub.portrait())["memory"]["facts"]

    answer = await hub.call("PATCH", f"/portrait/facts/{miso['id']}", {"text": "Has two cats"})
    assert answer.status_code == 200, answer.text
    assert answer.json()["memory"]["facts"][0]["text"] == "Has two cats"
    await hub.call("PATCH", f"/portrait/facts/{away['id']}", {"text": "Away skiing"})
    assert (await hub.memory.facts())[2].endswith(f"until {(today() + timedelta(days=2))})")

    answer = await hub.call("DELETE", f"/portrait/facts/{flap['id']}")
    assert [f["text"] for f in answer.json()["memory"]["facts"]] == ["Has two cats", "Away skiing"]
    assert_error(await hub.call("DELETE", f"/portrait/facts/{flap['id']}"), 404, "not_found")


async def test_a_fact_keeps_no_secret(hub):
    await hub.memory.remember("Has a cat named Miso")
    [miso] = (await hub.portrait())["memory"]["facts"]
    for words in ("The wifi password is hunter2", "token ghp_abcdefghijklmnop"):
        answer = await hub.call("PATCH", f"/portrait/facts/{miso['id']}", {"text": words})
        assert_error(answer, 422, "invalid", "text")
    assert await hub.memory.facts() == [f"Has a cat named Miso ({today()})"]


async def test_the_writes_are_rate_limited(hub):
    await hub.memory.remember("Has a cat named Miso")
    [miso] = (await hub.portrait())["memory"]["facts"]
    hub.app.state.hub_portrait_limiter = hub_portrait.RateLimiter(2, 60)
    for n in range(2):
        answer = await hub.call("PATCH", f"/portrait/facts/{miso['id']}", {"text": f"Cat {n}"})
        miso = answer.json()["memory"]["facts"][0]
    answer = await hub.call("PATCH", f"/portrait/facts/{miso['id']}", {"text": "Cat 3"})
    assert_error(answer, 429, "rate_limited")
    assert answer.headers["retry-after"]


# --- Helpers ------------------------------------------------------------------------------


def test_a_portrait_is_read_and_rebuilt_line_by_line():
    lines = portrait_lines(PORTRAIT)
    assert [(h, line) for h, _, line in lines] == [
        ("How you work", "- Starts the day with the mail"),
        ("How you work", "- Cooks in the evening"),
        ("Your rhythms", "- Quiet on Sundays"),
    ]
    assert len({i for _, i, _ in lines}) == 3
    assert portrait_lines("- Same\n- Same")[0][1] != portrait_lines("- Same\n- Same")[1][1]
    assert rebuilt(PORTRAIT, set(), {}) == PORTRAIT
    plain = "Works early.\nDecides fast."
    assert sections(plain) == [
        {"title": None, "items": [{"id": i, "text": t} for _, i, t in portrait_lines(plain)]}
    ]
    assert rebuilt(plain, set(), {portrait_lines(plain)[0][1]: "Works late."}).startswith(
        "Works late.\n"
    )


def test_a_fact_line_says_when_it_was_written_and_until_when():
    assert fact_parts("- Has a cat (2026-10-02)") == ("Has a cat", "2026-10-02", None)
    assert fact_parts("- Away (2026-12-01, until 2026-12-20)") == (
        "Away",
        "2026-12-01",
        "2026-12-20",
    )
    assert fact_parts("- Away (until 2026-12-20)") == ("Away", None, "2026-12-20")
    assert fact_parts("- Typed by hand") == ("Typed by hand", None, None)
