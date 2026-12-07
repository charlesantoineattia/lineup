"""The hub's food journal (docs/hub-api.md §9.2, §9.4), through the real app."""

import asyncio
import base64
import json
import math
import re
import struct
import threading
import time
import warnings
import zlib
from datetime import datetime, timedelta
from io import BytesIO
from zoneinfo import ZoneInfo

import pytest
from fastapi.testclient import TestClient
from PIL import Image, ImageFile, ImageOps

from intelligent_home_agent import hub_meals, main
from intelligent_home_agent.config import get_settings
from intelligent_home_agent.guides import GuideError, validate_guide
from intelligent_home_agent.hub_meals import recipe_text, scaled_quantity
from intelligent_home_agent.meals import estimate_prompt, photo_jpeg, validate_estimate
from tests.test_hub_guides import AGENT_TOKEN, BASE, WORKOUT, _pair, assert_error, tools

MEAL = {"date": "2026-11-25", "time": "12:40", "moment": "lunch", "text": "4 eggs, 40 g parmesan"}
Z_FORM = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z")
RECIPE = {
    "kind": "recipe",
    "title": "Courgette gratin",
    "servings": "4 people",
    "duration_minutes": 45,
    "ingredients": [
        {"name": "courgettes", "quantity": "800 g"},
        {"name": "feta", "quantity": "200 g", "group": "Topping"},
    ],
    "steps": [{"text": "Slice the courgettes."}, {"text": "Bake.", "timer": 1800}],
}
RECIPE_ID = "courgette-gratin"


def _jpeg(size=(800, 600)) -> bytes:
    out = BytesIO()
    Image.new("RGB", size, "orange").save(out, "JPEG")
    return out.getvalue()


def _chunk(kind: bytes, data: bytes) -> bytes:
    crc = struct.pack(">I", zlib.crc32(kind + data))
    return struct.pack(">I", len(data)) + kind + data + crc


def _png_claiming(width: int, height: int) -> bytes:
    """A PNG whose header claims a size its few bytes never hold."""
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _chunk(b"IHDR", header)
        + _chunk(b"IDAT", zlib.compress(b""))
        + _chunk(b"IEND", b"")
    )


def _png_with_a_broken_chunk() -> bytes:
    """A PNG that opens, then breaks while it decodes: its second data chunk has a type
    no PNG chunk can have."""
    width, height = 40, 30
    packed = zlib.compress(b"".join(b"\x00" + b"\x00\x00\xff" * width for _ in range(height)))
    half = len(packed) // 2
    return (
        b"\x89PNG\r\n\x1a\n"
        + _chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + _chunk(b"IDAT", packed[:half])
        + _chunk(b"ID T", packed[half:])
        + _chunk(b"IEND", b"")
    )


def _jpeg_with_a_mangled_exif() -> bytes:
    exif = Image.Exif()
    exif[0x0112] = 6
    exif[0x010F] = "Maker"
    out = BytesIO()
    Image.new("RGB", (40, 30), "orange").save(out, "JPEG", exif=exif.tobytes())
    data = bytearray(out.getvalue())
    # One byte of the orientation's entry, which Pillow then reads without an integer.
    data[data.find(b"Exif\x00\x00") + 17] = 0
    return bytes(data)


def _pillow_fails_with(data: bytes) -> type[BaseException]:
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        try:
            with Image.open(BytesIO(data)) as picture:
                ImageOps.exif_transpose(picture).convert("RGB")
        except Exception as exc:
            return type(exc)
    raise AssertionError("Pillow read the damaged picture")


def _data_url(data: bytes, media_type: str = "image/jpeg") -> str:
    return f"data:{media_type};base64," + base64.b64encode(data).decode()


def _nested(depth: int) -> str:
    return "[" * depth + "]" * depth


@pytest.fixture(autouse=True)
def strict_pillow(monkeypatch):
    """Another library may let Pillow read truncated files once it is imported: the
    damaged pictures here must fail as they do without it."""
    monkeypatch.setattr(ImageFile, "LOAD_TRUNCATED_IMAGES", False)


@pytest.fixture
def env(monkeypatch, tmp_path):
    for name in ("GITHUB_TOKEN", "ANTHROPIC_API_KEY", "NTFY_URL", "HA_TOKEN", "NOTES_REPO"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AGENT_API_TOKEN", AGENT_TOKEN)
    monkeypatch.setenv("LLM_API_KEY", "sk-test")
    monkeypatch.setenv("DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("HUB_ENABLED", "true")
    monkeypatch.setenv("HUB_DIR", str(tmp_path / "hub"))
    monkeypatch.setenv("GUIDES_ENABLED", "true")
    monkeypatch.setenv("MEALS_ENABLED", "true")
    monkeypatch.setenv("MEALS_DIR", str(tmp_path / "meals"))
    monkeypatch.setenv("MEALS_AUTO_ESTIMATE", "false")
    monkeypatch.setenv("MEALS_PROTEIN_TARGET_G", "110,130")
    monkeypatch.setenv("TIMEZONE", "Europe/Paris")
    monkeypatch.setenv("PUBLIC_URL", "https://agent.example.com")
    get_settings.cache_clear()
    yield tmp_path
    get_settings.cache_clear()


@pytest.fixture
def app(env):
    with TestClient(main.app) as client:
        client.headers["Authorization"] = f"Bearer {_pair(client)}"
        yield client


def settled(store, meal_id):
    for _ in range(300):
        if not store.estimating():
            return store.get(meal_id)
        time.sleep(0.01)
    raise AssertionError("the estimate never ended")


def _until(check) -> None:
    """Waits for the server's loop, in its own thread, to make check() hold."""
    for _ in range(500):
        if check():
            return
        time.sleep(0.01)
    raise AssertionError("it never happened")


# --- Auth and settings -------------------------------------------------------------------

SAMPLE_IDS = {"meal_id": "0123456789ab", "name": f"{'0' * 64}.jpg"}
ROUTES = sorted(
    (method, re.sub(r"\{(\w+)\}", lambda m: SAMPLE_IDS[m.group(1)], route.path))
    for route in hub_meals.router.routes
    for method in route.methods
)


def test_the_auth_check_walks_every_route():
    assert len(ROUTES) >= 8
    assert ("GET", f"{BASE}/meal-photos/{'0' * 64}.jpg") in ROUTES


@pytest.mark.parametrize(("method", "path"), ROUTES)
def test_every_route_needs_an_app_token(env, method, path):
    with TestClient(main.app) as client:
        assert_error(client.request(method, path, json={}), 401, "unauthorized")
        uploader = _pair(client, "uploader")
        headers = {"Authorization": f"Bearer {uploader}"}
        assert_error(client.request(method, path, json={}, headers=headers), 403, "forbidden")


def test_the_about_lists_the_meals_and_a_journal_off_is_not_found(app, monkeypatch):
    assert "meals" in app.get(f"{BASE}/about").json()["features"]
    monkeypatch.setattr(tools(app), "meals", None)
    assert_error(app.get(f"{BASE}/meals?date=2026-11-25"), 404, "not_found")


def test_a_target_is_two_numbers_low_then_high(env, monkeypatch):
    from intelligent_home_agent.config import Settings

    monkeypatch.setenv("MEALS_KCAL_TARGET", "2500,2000")
    with pytest.raises(ValueError, match="low then high"):
        Settings()


# --- Meals -------------------------------------------------------------------------------


def test_a_meal_is_noted_shown_with_its_day_and_deleted(app):
    posted = app.post(f"{BASE}/meals", json={**MEAL, "photo": _data_url(_jpeg())})
    assert posted.status_code == 201, posted.text
    meal = posted.json()["meal"]
    assert meal["space"] == "perso" and meal["estimate"] is None
    assert len(meal["photo"]) == 68 and meal["photo"].endswith(".jpg")
    answer = app.get(f"{BASE}/meals?date=2026-11-25")
    assert answer.status_code == 200 and answer.headers["ETag"]
    day = answer.json()
    assert day["date"] == "2026-11-25"
    assert [m["id"] for m in day["meals"]] == [meal["id"]]
    assert day["meals"][0]["space"] == "perso"
    assert day["totals"] == {
        "protein_g": 0,
        "kcal": 0,
        "fat_g": 0,
        "carbs_g": 0,
        "meals": 1,
        "estimated": 0,
    }
    assert day["estimating"] == [] and day["advice"] is None and day["advising"] is False
    assert day["targets"] == {"protein_g": [110, 130], "kcal": [2000, 2500]}
    assert day["moments"]["lunch"] == "Lunch"
    assert list(day["moments"]) == ["breakfast", "lunch", "snack", "aperitif", "dinner"]
    assert day["days"][0]["date"] == "2026-11-25"
    assert app.get(f"{BASE}/meals?date=2026-11-24").json()["meals"] == []

    deleted = app.delete(f"{BASE}/meals/{meal['id']}")
    assert deleted.status_code == 204
    assert_error(app.delete(f"{BASE}/meals/{meal['id']}"), 404, "not_found")
    assert app.get(f"{BASE}/meals?date=2026-11-25").json()["meals"] == []


def test_a_noted_meal_is_estimated_by_itself_once(app):
    store = tools(app).meals
    seen = []

    async def estimator(meal, photo):
        seen.append(meal["text"])
        return validate_estimate({"protein_g": 32, "kcal": 410, "comment": "Eggs."})

    store.estimator = estimator
    key = {"Idempotency-Key": "meal-1"}
    first = app.post(f"{BASE}/meals", json=MEAL, headers=key)
    again = app.post(f"{BASE}/meals", json=MEAL, headers=key)
    assert first.status_code == again.status_code == 201
    assert again.json() == first.json() and again.headers["Idempotent-Replayed"] == "true"
    meal_id = first.json()["meal"]["id"]
    estimate = settled(store, meal_id)["estimate"]
    assert (estimate["protein_g"], estimate["by"]) == (32, "assistant")
    assert seen == [MEAL["text"]]
    day = app.get(f"{BASE}/meals?date=2026-11-25").json()
    assert len(day["meals"]) == 1 and day["totals"]["protein_g"] == 32
    assert day["totals"]["estimated"] == 1


def test_an_estimate_made_in_the_background_refreshes_the_apps(app, monkeypatch):
    store = tools(app).meals
    sent = []
    monkeypatch.setattr(app.app.state.hub_push, "refresh_devices", lambda *a: sent.append(a))

    async def estimator(meal, photo):
        return validate_estimate({"protein_g": 32, "kcal": 410})

    store.estimator = estimator
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    settled(store, meal["id"])
    _until(lambda: sent)
    assert sent[0] == ({"meals"}, [])


def test_an_estimate_under_way_is_listed(app):
    store = tools(app).meals
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    store._estimating[meal["id"]] = asyncio.new_event_loop().create_future()
    try:
        assert app.get(f"{BASE}/meals?date=2026-11-25").json()["estimating"] == [meal["id"]]
    finally:
        store._estimating.clear()


@pytest.mark.parametrize(
    ("change", "field"),
    [
        ({"moment": "brunch"}, "moment"),
        ({"moment": []}, "moment"),
        ({"moment": {}}, "moment"),
        ({"time": "25:00"}, "time"),
        ({"time": 1240}, "time"),
        ({"time": "12:30\n"}, "time"),
        ({"time": "1٢:4٠"}, "time"),
        ({"time": "１２:４０"}, "time"),
        ({"date": "2026-02-30"}, "date"),
        ({"date": "٢٠٢٦-11-25"}, "date"),
        ({"text": "", "photo": ""}, "text"),
        ({"text": 4}, "text"),
        ({"text": "x" * 1001}, "text"),
        ({"text": "x" * 4001}, "text"),
        ({"photo": "https://example.com/x.jpg"}, "photo"),
        ({"photo": "data:image/jpeg;base64,%%%"}, "photo"),
        (
            {"photo": "data:image/jpeg;base64," + base64.b64encode(b"not a picture").decode()},
            "photo",
        ),
        ({"photo": _data_url(_png_claiming(14000, 14000), "image/png")}, "photo"),
        ({"photo": _data_url(_png_claiming(10000, 6000), "image/png")}, "photo"),
        ({"photo": _data_url(_png_with_a_broken_chunk(), "image/png")}, "photo"),
        ({"photo": _data_url(_jpeg_with_a_mangled_exif())}, "photo"),
        ({"tz": "Nowhere/Land"}, "tz"),
        ({"tz": "europe/paris"}, "tz"),
    ],
)
def test_a_wrong_meal_names_its_field(app, change, field):
    assert_error(app.post(f"{BASE}/meals", json={**MEAL, **change}), 422, "invalid", field)
    assert app.get(f"{BASE}/meals?date=2026-11-25").json()["meals"] == []


def test_a_wrong_meal_change_names_its_field(app):
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    for change, field in (({"moment": []}, "moment"), ({"time": "13:00\n"}, "time")):
        answer = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, **change})
        assert_error(answer, 422, "invalid", field)
    assert tools(app).meals.get(meal["id"])["time"] == MEAL["time"]


def test_a_meal_with_a_deeply_nested_extra_key_is_noted(app):
    body = json.dumps(MEAL)[:-1] + ', "extra": ' + _nested(3000) + "}"
    answer = app.post(f"{BASE}/meals", content=body, headers={"Content-Type": "application/json"})
    assert answer.status_code == 201, answer.text


def test_the_meals_of_an_unchanged_day_answer_304(app):
    app.post(f"{BASE}/meals", json=MEAL)
    first = app.get(f"{BASE}/meals?date=2026-11-25")
    etag = {"If-None-Match": first.headers["ETag"]}
    assert app.get(f"{BASE}/meals?date=2026-11-25", headers=etag).status_code == 304
    app.post(f"{BASE}/meals", json={**MEAL, "time": "19:30", "moment": "dinner"})
    assert app.get(f"{BASE}/meals?date=2026-11-25", headers=etag).status_code == 200


def test_a_photo_over_the_pixel_cap_is_not_decoded():
    for size in ((14000, 14000), (10000, 6000)):
        with pytest.raises(GuideError, match="The photo could not be read."):
            photo_jpeg(_png_claiming(*size))


def test_a_photo_that_breaks_pillow_anywhere_is_a_wrong_photo(app):
    damaged = (_png_with_a_broken_chunk(), _jpeg_with_a_mangled_exif())
    # Neither fails with the OSError or ValueError of an unreadable file.
    assert {_pillow_fails_with(data).__name__ for data in damaged} == {"SyntaxError", "error"}
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    for data in damaged:
        with pytest.raises(GuideError, match="The photo could not be read."):
            photo_jpeg(data)
        answer = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "photo": _data_url(data)})
        assert_error(answer, 422, "invalid", "photo")
    assert tools(app).meals.get(meal["id"])["photo"] == ""


def test_a_photo_in_a_format_no_phone_sends_is_not_decoded():
    out = BytesIO()
    Image.new("RGB", (40, 30), "blue").save(out, "TIFF")
    with pytest.raises(GuideError, match="The photo could not be read."):
        photo_jpeg(out.getvalue())
    for media in ("GIF", "WEBP", "PNG"):
        out = BytesIO()
        Image.new("RGB", (40, 30), "blue").save(out, media)
        assert Image.open(BytesIO(photo_jpeg(out.getvalue()))).size == (40, 30)


def test_a_big_jpeg_is_decoded_at_a_reduced_scale(monkeypatch):
    from PIL import JpegImagePlugin

    decoded = []
    draft = JpegImagePlugin.JpegImageFile.draft

    def spy(self, mode, size):
        result = draft(self, mode, size)
        decoded.append(self.size)
        return result

    monkeypatch.setattr(JpegImagePlugin.JpegImageFile, "draft", spy)
    photo = photo_jpeg(_jpeg((4800, 3600)))
    assert Image.open(BytesIO(photo)).size == (1600, 1200)
    # Half its size, still over the 1600 px it ends at.
    assert decoded == [(2400, 1800)]
    decoded.clear()
    photo_jpeg(_jpeg((1200, 900)))
    assert decoded == []


async def test_only_a_few_photos_are_decoded_at_once(monkeypatch):
    monkeypatch.setattr(hub_meals, "_photo_slots", asyncio.Semaphore(2))
    running, most = 0, 0
    lock = threading.Lock()

    def keep():
        nonlocal running, most
        with lock:
            running += 1
            most = max(most, running)
        time.sleep(0.05)
        with lock:
            running -= 1
        return "kept"

    photos = [hub_meals._keeping({"photo_data": b"x"}, keep) for _ in range(6)]
    assert await asyncio.gather(*photos) == ["kept"] * 6
    assert most == 2
    words = [hub_meals._keeping({"photo_data": None}, keep) for _ in range(4)]
    await asyncio.gather(*words)
    assert most > 2


def test_a_meals_instants_are_read_in_the_z_form(app):
    store = tools(app).meals
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    assert Z_FORM.fullmatch(meal["created_at"])
    assert store.get(meal["id"])["created_at"].endswith("+00:00")
    store.estimate(meal["id"], validate_estimate({"protein_g": 30, "kcal": 400}))
    shown = app.get(f"{BASE}/meals?date=2026-11-25").json()["meals"][0]
    assert Z_FORM.fullmatch(shown["created_at"]) and Z_FORM.fullmatch(shown["estimate"]["at"])
    assert shown["estimate"]["protein_g"] == 30
    changed = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "time": "13:00"}).json()["meal"]
    assert Z_FORM.fullmatch(changed["updated_at"]) and Z_FORM.fullmatch(changed["estimate"]["at"])


def test_a_meal_keeps_the_zone_it_was_noted_in(app):
    meal = app.post(f"{BASE}/meals", json={**MEAL, "tz": "Europe/London"}).json()["meal"]
    assert meal["tz"] == "Europe/London"
    moved = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "time": "13:00"}).json()["meal"]
    assert moved["tz"] == "Europe/London"


def test_the_meals_of_a_day_need_a_date(app):
    assert_error(app.get(f"{BASE}/meals"), 422, "invalid", "date")
    assert_error(app.get(f"{BASE}/meals?date=yesterday"), 422, "invalid", "date")


def test_a_meal_body_may_hold_a_photo_up_to_9_mib(app):
    huge = {**MEAL, "photo": "data:image/jpeg;base64," + "A" * (10 * 1024 * 1024)}
    assert_error(app.post(f"{BASE}/meals", json=huge), 413, "too_large")
    big = {**MEAL, "photo": _data_url(_jpeg((3000, 2000))), "pad": "a" * (40 * 1024)}
    assert app.post(f"{BASE}/meals", json=big).status_code == 201


def test_changing_a_meal_keeps_or_replaces_its_photo_and_estimate(app):
    store = tools(app).meals
    estimates = []

    async def estimator(meal, photo):
        estimates.append((meal["text"], photo is not None))
        return validate_estimate({"protein_g": 40, "kcal": 600})

    store.estimator = estimator
    meal = app.post(f"{BASE}/meals", json={**MEAL, "photo": _data_url(_jpeg())}).json()["meal"]
    settled(store, meal["id"])

    moved = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "time": "13:05"})
    assert moved.status_code == 200, moved.text
    assert moved.json()["meal"]["photo"] == meal["photo"]
    assert moved.json()["meal"]["estimate"]["kcal"] == 600
    assert moved.json()["meal"]["space"] == "perso"
    assert len(estimates) == 1

    reworded = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "text": "6 eggs"})
    assert reworded.json()["meal"]["estimate"] is None
    assert settled(store, meal["id"])["estimate"]["protein_g"] == 40
    assert estimates[-1] == ("6 eggs", True)

    bare = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "photo": None}).json()["meal"]
    assert bare["photo"] == "" and store.photo(meal["photo"]) is None
    settled(store, meal["id"])
    assert_error(
        app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "text": ""}), 422, "invalid", "text"
    )
    assert_error(app.put(f"{BASE}/meals/{'0' * 12}", json=MEAL), 404, "not_found")
    assert_error(app.put(f"{BASE}/meals/{meal['id']}", content=b"{"), 400, "bad_request")


# --- Meal estimates ----------------------------------------------------------------------


def _held_estimator(calls: list, release: threading.Event, answer: dict | Exception):
    """An estimator that waits until the test, in its own thread, releases it."""

    async def estimator(meal, photo):
        calls.append(meal["text"])
        await asyncio.to_thread(release.wait, 5)
        if isinstance(answer, Exception):
            raise answer
        return validate_estimate(answer)

    return estimator


def _estimated(app, figures=None) -> dict:
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    tools(app).meals.estimate(
        meal["id"], validate_estimate(figures or {"protein_g": 30, "kcal": 400})
    )
    return meal


def test_asking_again_estimates_the_meal_anew_and_lists_it_meanwhile(app):
    store = tools(app).meals
    meal = _estimated(app)
    calls, release = [], threading.Event()
    store.estimator = _held_estimator(
        calls, release, {"protein_g": 36, "kcal": 455, "comment": "Eggs and parmesan."}
    )

    answer = app.post(f"{BASE}/meals/{meal['id']}/estimate")
    assert answer.status_code == 202, answer.text
    body = answer.json()
    assert body["estimating"] is True and body["meal"]["id"] == meal["id"]
    assert body["meal"]["space"] == "perso"
    # The old figures stay shown until the new ones land.
    assert body["meal"]["estimate"]["kcal"] == 400
    assert answer.headers["Cache-Control"] == "no-store" and "ETag" not in answer.headers
    assert app.get(f"{BASE}/meals?date=2026-11-25").json()["estimating"] == [meal["id"]]

    release.set()
    estimate = settled(store, meal["id"])["estimate"]
    assert (estimate["protein_g"], estimate["kcal"], estimate["by"]) == (36, 455, "assistant")
    assert "failed" not in estimate and calls == [MEAL["text"]]
    day = app.get(f"{BASE}/meals?date=2026-11-25").json()
    assert day["estimating"] == [] and day["totals"]["protein_g"] == 36
    assert Z_FORM.fullmatch(day["meals"][0]["estimate"]["at"])


def test_asking_again_retries_a_meal_whose_estimate_never_came(app):
    store = tools(app).meals
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]

    async def estimator(meal, photo):
        return validate_estimate({"protein_g": 20, "kcal": 300})

    store.estimator = estimator
    answer = app.post(f"{BASE}/meals/{meal['id']}/estimate")
    assert answer.status_code == 202 and answer.json()["meal"]["estimate"] is None
    assert settled(store, meal["id"])["estimate"]["protein_g"] == 20


def test_asking_again_while_an_estimate_runs_starts_no_second_one(app):
    store = tools(app).meals
    meal = _estimated(app)
    calls, release = [], threading.Event()
    store.estimator = _held_estimator(calls, release, {"protein_g": 50, "kcal": 700})
    try:
        for _ in range(3):
            assert app.post(f"{BASE}/meals/{meal['id']}/estimate").status_code == 202
        _until(lambda: calls)
    finally:
        release.set()
    assert settled(store, meal["id"])["estimate"]["kcal"] == 700
    assert calls == [MEAL["text"]]


def test_a_new_estimate_that_fails_keeps_the_old_one_marked_failed(app):
    store = tools(app).meals
    meal = _estimated(app)
    release = threading.Event()
    release.set()
    store.estimator = _held_estimator([], release, RuntimeError("model down"))
    assert app.post(f"{BASE}/meals/{meal['id']}/estimate").status_code == 202
    kept = settled(store, meal["id"])["estimate"]
    assert (kept["kcal"], kept["failed"]) == (400, True)
    shown = app.get(f"{BASE}/meals?date=2026-11-25").json()
    assert shown["meals"][0]["estimate"]["failed"] is True and shown["estimating"] == []
    assert shown["totals"]["kcal"] == 400

    store.estimator = _held_estimator([], release, {"protein_g": 31, "kcal": 410})
    assert app.post(f"{BASE}/meals/{meal['id']}/estimate").status_code == 202
    again = settled(store, meal["id"])["estimate"]
    assert again["kcal"] == 410 and "failed" not in again


ADVICE_ANSWER = json.dumps(
    {
        "balanced": False,
        "headline": "Vegetables are missing",
        "summary": "No vegetable or fruit.",
        "suggestions": [{"text": "A salad tonight", "recipe": None}],
    }
)


def _advised(store, prompts: list) -> None:
    async def adviser(prompt):
        prompts.append(prompt)
        return ADVICE_ANSWER

    store.adviser = adviser


def _advice_settled(app, day: str) -> dict:
    for _ in range(300):
        shown = app.get(f"{BASE}/meals?date={day}").json()
        if not shown["advising"] and shown["advice"]:
            return shown
        time.sleep(0.01)
    raise AssertionError("the advice never came")


def test_the_day_shows_its_advice_and_asks_for_one_when_it_has_none(app):
    store = tools(app).meals
    prompts: list[str] = []
    _advised(store, prompts)
    today = datetime.now(ZoneInfo(store.timezone)).date().isoformat()
    meal = app.post(f"{BASE}/meals", json={**MEAL, "date": today}).json()["meal"]
    store.estimate(meal["id"], validate_estimate({"protein_g": 30, "kcal": 400}))
    first = app.get(f"{BASE}/meals?date={today}").json()
    assert first["advice"] is None
    shown = _advice_settled(app, today)
    advice = shown["advice"]
    assert Z_FORM.fullmatch(advice["at"])
    assert advice["headline"] == "Vegetables are missing" and advice["fresh"] is True
    assert advice["suggestions"] == [{"text": "A salad tonight", "recipe": None}]
    assert len(prompts) == 1 and "protein_g 110-130" in prompts[0]
    # Shown again: nothing new to ask.
    app.get(f"{BASE}/meals?date={today}")
    assert len(prompts) == 1

    moved = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "date": today, "time": "13:30"})
    assert moved.status_code == 200
    _advice_settled(app, today)
    assert len(prompts) == 2


def test_an_old_day_gets_no_advice_by_itself(app):
    store = tools(app).meals
    prompts: list[str] = []
    _advised(store, prompts)
    today = datetime.now(ZoneInfo(store.timezone)).date()
    old = (today - timedelta(days=30)).isoformat()
    meal = app.post(f"{BASE}/meals", json={**MEAL, "date": old}).json()["meal"]
    store.estimate(meal["id"], validate_estimate({"protein_g": 30, "kcal": 400}))
    shown = app.get(f"{BASE}/meals?date={old}").json()
    assert shown["advice"] is None and shown["advising"] is False and prompts == []


def test_asking_for_the_advice_again(app):
    store = tools(app).meals
    assert_error(app.post(f"{BASE}/meals/advice?date=2026-11-25"), 503, "disabled")
    prompts: list[str] = []
    _advised(store, prompts)
    assert_error(app.post(f"{BASE}/meals/advice?date=2026-11-24"), 409, "no_meals")
    assert_error(app.post(f"{BASE}/meals/advice?date=24-11-2026"), 422, "invalid", "date")
    _estimated(app)
    answer = app.post(f"{BASE}/meals/advice?date=2026-11-25")
    assert answer.status_code == 202, answer.text
    assert answer.json()["advising"] is True
    _advice_settled(app, "2026-11-25")
    assert app.post(f"{BASE}/meals/advice?date=2026-11-25").status_code == 202
    _advice_settled(app, "2026-11-25")
    assert len(prompts) == 2


def test_asking_again_needs_an_estimator_and_a_meal(app):
    meal = _estimated(app)
    tools(app).meals.estimator = None
    assert_error(app.post(f"{BASE}/meals/{meal['id']}/estimate"), 503, "disabled")
    assert tools(app).meals.estimating() == set()

    async def estimator(meal, photo):
        return validate_estimate({"protein_g": 1, "kcal": 1})

    tools(app).meals.estimator = estimator
    for missing in ("0" * 12, "not-an-id"):
        assert_error(app.post(f"{BASE}/meals/{missing}/estimate"), 404, "not_found")


def test_the_user_corrects_an_estimate(app):
    meal = _estimated(app)
    answer = app.put(
        f"{BASE}/meals/{meal['id']}/estimate",
        json={
            "protein_g": 42.26,
            "kcal": 612.6,
            "fat_g": 30,
            "carbs_g": 12.04,
            "comment": "  Weighed:\n 4 eggs​, 40 g parmesan ",
        },
    )
    assert answer.status_code == 200, answer.text
    estimate = answer.json()["meal"]["estimate"]
    assert estimate == {
        "protein_g": 42.3,
        "kcal": 613,
        "fat_g": 30.0,
        "carbs_g": 12.0,
        "comment": "Weighed: 4 eggs, 40 g parmesan",
        "at": estimate["at"],
        "by": "user",
    }
    assert Z_FORM.fullmatch(estimate["at"])
    assert answer.json()["meal"]["space"] == "perso"
    assert answer.headers["Cache-Control"] == "no-store" and "ETag" not in answer.headers
    totals = app.get(f"{BASE}/meals?date=2026-11-25").json()["totals"]
    assert (totals["protein_g"], totals["kcal"], totals["estimated"]) == (42.3, 613, 1)

    bare = app.put(f"{BASE}/meals/{meal['id']}/estimate", json={"protein_g": 0, "kcal": 0})
    assert bare.json()["meal"]["estimate"]["comment"] == ""
    assert "fat_g" not in bare.json()["meal"]["estimate"]

    unsigned = app.put(
        f"{BASE}/meals/{meal['id']}/estimate",
        content=b'{"protein_g": -0.0, "kcal": -0.0, "fat_g": -0.0, "carbs_g": null}',
        headers={"Content-Type": "application/json"},
    )
    assert unsigned.status_code == 200, unsigned.text
    figures = {k: v for k, v in unsigned.json()["meal"]["estimate"].items() if k != "comment"}
    signs = {k: math.copysign(1, v) for k, v in figures.items() if isinstance(v, int | float)}
    assert signs == {"protein_g": 1, "kcal": 1, "fat_g": 1}
    assert "carbs_g" not in unsigned.json()["meal"]["estimate"]


def test_a_correction_gives_a_meal_never_estimated_its_figures(app):
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    answer = app.put(f"{BASE}/meals/{meal['id']}/estimate", json={"protein_g": 25, "kcal": 380})
    assert answer.json()["meal"]["estimate"]["by"] == "user"


def test_a_correction_drops_the_estimate_under_way(app):
    store = tools(app).meals
    meal = app.post(f"{BASE}/meals", json=MEAL).json()["meal"]
    calls, release = [], threading.Event()
    store.estimator = _held_estimator(calls, release, {"protein_g": 99, "kcal": 999})
    assert app.post(f"{BASE}/meals/{meal['id']}/estimate").status_code == 202
    _until(lambda: calls)

    corrected = app.put(f"{BASE}/meals/{meal['id']}/estimate", json={"protein_g": 28, "kcal": 350})
    assert corrected.status_code == 200
    assert app.get(f"{BASE}/meals?date=2026-11-25").json()["estimating"] == []
    release.set()
    _until(lambda: not store._tasks)
    kept = store.get(meal["id"])["estimate"]
    assert (kept["kcal"], kept["by"]) == (350, "user")


@pytest.mark.parametrize(
    ("body", "field"),
    [
        ({"kcal": 500}, "protein_g"),
        ({"protein_g": 30}, "kcal"),
        ({"protein_g": None, "kcal": 500}, "protein_g"),
        ({"protein_g": 301, "kcal": 500}, "protein_g"),
        ({"protein_g": -1, "kcal": 500}, "protein_g"),
        ({"protein_g": "30", "kcal": 500}, "protein_g"),
        ({"protein_g": True, "kcal": 500}, "protein_g"),
        ({"protein_g": 30, "kcal": 5001}, "kcal"),
        ({"protein_g": 30, "kcal": 500, "fat_g": 301}, "fat_g"),
        ({"protein_g": 30, "kcal": 500, "carbs_g": 601}, "carbs_g"),
        ({"protein_g": 30, "kcal": 500, "carbs_g": [1]}, "carbs_g"),
        ({"protein_g": "", "kcal": 500}, "protein_g"),
        ({"protein_g": 30, "kcal": ""}, "kcal"),
        ({"protein_g": 30, "kcal": 500, "fat_g": ""}, "fat_g"),
        ({"protein_g": 30, "kcal": 500, "carbs_g": ""}, "carbs_g"),
        ({"protein_g": 30, "kcal": 500, "comment": "x" * 301}, "comment"),
        ({"protein_g": 30, "kcal": 500, "comment": "x" * 5000}, "comment"),
        ({"protein_g": 30, "kcal": 500, "comment": 3}, "comment"),
    ],
)
def test_a_wrong_correction_names_its_field(app, body, field):
    meal = _estimated(app)
    answer = app.put(f"{BASE}/meals/{meal['id']}/estimate", json=body)
    assert_error(answer, 422, "invalid", field)
    assert tools(app).meals.get(meal["id"])["estimate"]["kcal"] == 400


def test_a_correction_needs_a_meal_and_a_json_object(app):
    figures = {"protein_g": 30, "kcal": 500}
    assert_error(app.put(f"{BASE}/meals/{'0' * 12}/estimate", json=figures), 404, "not_found")
    meal = _estimated(app)
    url = f"{BASE}/meals/{meal['id']}/estimate"
    assert_error(app.put(url, content=b"{"), 400, "bad_request")
    assert_error(app.put(url, content=b'{"protein_g": NaN, "kcal": 1}'), 400, "bad_request")
    assert_error(app.put(url, json=[figures]), 400, "bad_request")
    assert_error(app.put(url, json={**figures, "comment": "x" * 40_000}), 413, "too_large")


def test_the_estimate_routes_need_the_food_journal(app, monkeypatch):
    meal = _estimated(app)
    monkeypatch.setattr(tools(app), "meals", None)
    url = f"{BASE}/meals/{meal['id']}/estimate"
    assert_error(app.post(url), 404, "not_found")
    assert_error(app.put(url, json={"protein_g": 30, "kcal": 500}), 404, "not_found")


def test_a_correction_while_a_failing_estimate_runs_is_not_marked_failed(app):
    store = tools(app).meals
    meal = _estimated(app)
    calls, release = [], threading.Event()
    store.estimator = _held_estimator(calls, release, RuntimeError("model down"))
    try:
        assert app.post(f"{BASE}/meals/{meal['id']}/estimate").status_code == 202
        _until(lambda: calls)
        corrected = app.put(
            f"{BASE}/meals/{meal['id']}/estimate", json={"protein_g": 28, "kcal": 350}
        )
        assert corrected.status_code == 200
    finally:
        release.set()
    _until(lambda: not store._tasks)
    kept = store.get(meal["id"])["estimate"]
    assert (kept["kcal"], kept["by"]) == (350, "user") and "failed" not in kept


def test_a_new_time_while_an_estimate_runs_keeps_the_new_estimate(app):
    store = tools(app).meals
    meal = _estimated(app)
    calls, release = [], threading.Event()
    store.estimator = _held_estimator(calls, release, {"protein_g": 50, "kcal": 700})
    try:
        assert app.post(f"{BASE}/meals/{meal['id']}/estimate").status_code == 202
        _until(lambda: calls)
        moved = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "time": "13:30"})
        assert moved.status_code == 200 and moved.json()["meal"]["estimate"]["kcal"] == 400
        assert app.get(f"{BASE}/meals?date=2026-11-25").json()["estimating"] == [meal["id"]]
    finally:
        release.set()
    shown = settled(store, meal["id"])
    assert (shown["time"], shown["estimate"]["kcal"]) == ("13:30", 700)
    assert calls == [MEAL["text"]]


def test_a_correction_then_a_retry_runs_one_estimate(app):
    store = tools(app).meals
    meal = _estimated(app)
    calls, release = [], threading.Event()
    store.estimator = _held_estimator(calls, release, {"protein_g": 50, "kcal": 700})
    url = f"{BASE}/meals/{meal['id']}/estimate"
    try:
        assert app.post(url).status_code == 202
        _until(lambda: len(calls) == 1)
        assert app.put(url, json={"protein_g": 28, "kcal": 350}).status_code == 200
        assert app.post(url).status_code == 202
        _until(lambda: len(calls) == 2 and len(store._tasks) == 1)
    finally:
        release.set()
    assert settled(store, meal["id"])["estimate"]["kcal"] == 700


# --- A meal of a recipe's portions -------------------------------------------------------


def test_a_meal_made_of_a_recipe_keeps_it_and_is_estimated_with_it(app):
    tools(app).guides.save(validate_guide(RECIPE))
    store = tools(app).meals
    prompts = []

    async def estimator(meal, photo):
        prompts.append(estimate_prompt(meal, photo is not None))
        return validate_estimate({"protein_g": 25, "kcal": 380, "comment": "One share."})

    store.estimator = estimator
    body = {**MEAL, "text": "", "recipe": {"id": RECIPE_ID, "portions": 1.5}}
    answer = app.post(f"{BASE}/meals", json=body)
    assert answer.status_code == 201, answer.text
    meal = answer.json()["meal"]
    # What was eaten reads in the journal: the ingredients for the share, not a title.
    assert meal["text"] == "Courgette gratin (1.5 servings of 4)\n- 300 g courgettes\n- 75 g feta"
    assert meal["recipe"] == {
        "id": RECIPE_ID,
        "title": "Courgette gratin",
        "servings": "4 people",
        "portions": 1.5,
        "ingredients": [
            {"name": "courgettes", "quantity": "800 g", "group": ""},
            {"name": "feta", "quantity": "200 g", "group": "Topping"},
        ],
    }
    assert settled(store, meal["id"])["estimate"]["protein_g"] == 25
    assert "1.5 portion(s)" in prompts[0] and "4 people" in prompts[0]
    assert "- 200 g feta (Topping)" in prompts[0]

    # The meal still reads whole once the recipe is gone, and a change keeps it.
    app.delete(f"{BASE}/guides/{RECIPE_ID}")
    changed = app.put(f"{BASE}/meals/{meal['id']}", json={**MEAL, "text": "Gratin, one share"})
    assert changed.status_code == 200, changed.text
    assert changed.json()["meal"]["recipe"]["title"] == "Courgette gratin"


def test_the_title_the_app_sends_becomes_the_ingredients_eaten(app):
    tools(app).guides.save(validate_guide(RECIPE))
    body = {**MEAL, "text": "Courgette gratin", "recipe": {"id": RECIPE_ID}}
    answer = app.post(f"{BASE}/meals", json=body)
    assert answer.status_code == 201, answer.text
    assert answer.json()["meal"]["text"] == (
        "Courgette gratin (1 serving of 4)\n- 200 g courgettes\n- 50 g feta"
    )


@pytest.mark.parametrize(
    ("quantity", "share", "language", "expected"),
    [
        ("800 g", 0.25, "en", "200 g"),
        ("1,5 kg", 0.5, "en", "0.8 kg"),
        ("1,5 kg", 0.5, "fr", "0,8 kg"),
        ("1/2 lemon", 2, "en", "1 lemon"),
        ("3 eggs", 1 / 3, "en", "1 eggs"),
        ("2 tbsp", 0.5, "en", "1 tbsp"),
        ("a pinch", 0.5, "en", "a pinch"),
        ("200 g", None, "en", "200 g"),
    ],
)
def test_a_quantity_is_scaled_to_the_share_eaten(quantity, share, language, expected):
    assert scaled_quantity(quantity, share, language) == expected


def test_a_recipe_without_a_number_of_servings_keeps_the_whole_quantities():
    recipe = {"portions": 1, "servings": "", "ingredients": [{"name": "rice", "quantity": "300 g"}]}
    assert recipe_text(recipe, "Rice") == (
        "Rice (1 serving, the whole recipe's quantities)\n- 300 g rice"
    )
    french = {**recipe, "portions": 2, "servings": "4"}
    assert recipe_text(french, "Riz", "fr") == "Riz (2 portions sur 4)\n- 150 g rice"


def test_a_meal_without_a_recipe_has_no_recipe_part():
    prompt = estimate_prompt({**MEAL}, False)
    assert "portion(s) of a recipe" not in prompt


@pytest.mark.parametrize(
    ("recipe", "field"),
    [
        ("gratin", "recipe"),
        ({"id": "Gratin!"}, "recipe.id"),
        ({"id": "unknown"}, "recipe.id"),
        ({"id": "upper-body-programme"}, "recipe.id"),
        ({"id": RECIPE_ID, "portions": 0}, "recipe.portions"),
        ({"id": RECIPE_ID, "portions": 51}, "recipe.portions"),
        ({"id": RECIPE_ID, "portions": "1"}, "recipe.portions"),
    ],
)
def test_a_wrong_recipe_of_a_meal_names_its_field(app, recipe, field):
    tools(app).guides.save(validate_guide(RECIPE))
    tools(app).guides.save(validate_guide(WORKOUT))
    answer = app.post(f"{BASE}/meals", json={**MEAL, "recipe": recipe})
    assert_error(answer, 422, "invalid", field)


def test_a_meal_of_a_recipe_defaults_to_one_portion(app):
    tools(app).guides.save(validate_guide(RECIPE))
    answer = app.post(f"{BASE}/meals", json={**MEAL, "recipe": {"id": RECIPE_ID}})
    assert answer.status_code == 201, answer.text
    assert answer.json()["meal"]["recipe"]["portions"] == 1
    assert answer.json()["meal"]["text"] == MEAL["text"]


# --- Photos ------------------------------------------------------------------------------


def test_a_meal_photo_is_served_to_the_app(app):
    meal = app.post(f"{BASE}/meals", json={**MEAL, "photo": _data_url(_jpeg())}).json()["meal"]
    answer = app.get(f"{BASE}/meal-photos/{meal['photo']}")
    assert answer.status_code == 200 and answer.headers["Content-Type"] == "image/jpeg"
    assert Image.open(BytesIO(answer.content)).size == (800, 600)
    assert answer.headers["Cache-Control"] == "private, max-age=31536000, immutable"
    assert answer.headers["Referrer-Policy"] == "no-referrer"
    assert answer.headers["ETag"] == f'"{meal["photo"].removesuffix(".jpg")}"'
    again = app.get(
        f"{BASE}/meal-photos/{meal['photo']}", headers={"If-None-Match": answer.headers["ETag"]}
    )
    assert again.status_code == 304 and again.content == b""
    assert_error(app.get(f"{BASE}/meal-photos/{'0' * 64}.jpg"), 404, "not_found")
    assert app.get(f"{BASE}/meal-photos/..%2Fmeals.json").status_code == 404
    store = tools(app).meals
    for wrong in ("../meals.json", f"../photos/{meal['photo']}", meal["photo"][:-4] + ".png"):
        assert store.photo(wrong) is None
