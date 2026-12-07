"""Editing, deleting and restoring a recipe from the app (docs/hub-api.md §9.1)."""

import asyncio
import json
from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient

from intelligent_home_agent import main
from intelligent_home_agent.guides import TRASH_DAYS, GuideStore, guide_rev, validate_guide
from tests.test_hub_guides import (
    BASE,
    LOG,
    WORKOUT,
    _pair,
    _png,
    assert_error,
    saved,
    tools,
)
from tests.test_hub_guides import env as _env

env = _env


@pytest.fixture
def app(env):
    with TestClient(main.app) as client:
        client.headers["Authorization"] = f"Bearer {_pair(client)}"
        yield client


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


def _guide(app, guide_id=RECIPE_ID):
    answer = app.get(f"{BASE}/guides/{guide_id}")
    assert answer.status_code == 200, answer.text
    return answer.json()["guide"]


def _edited(guide, **changes):
    keys = ("title", "description", "servings", "duration_minutes", "ingredients", "steps")
    return {**{k: guide[k] for k in keys}, **changes}


# --- Editing -----------------------------------------------------------------------------


def test_a_recipe_carries_its_rev_and_is_replaced_whole(app):
    saved(app, RECIPE)
    guide = _guide(app)
    assert guide["rev"] == guide_rev(tools(app).guides.get(guide["id"]))
    body = _edited(
        guide,
        title="  Courgette   gratin​ ",
        ingredients=[
            {"name": "feta", "quantity": "150 g"},
            {"name": "courgettes", "quantity": "1 kg"},
            {"name": "lemon", "quantity": "1"},
        ],
        steps=[{"text": "Grate.\nThen bake.", "timer": 900, "timer_label": "Oven"}],
    )
    answer = app.put(
        f"{BASE}/guides/{guide['id']}", json=body, headers={"If-Match": f'"{guide["rev"]}"'}
    )
    assert answer.status_code == 200, answer.text
    kept = answer.json()["guide"]
    assert kept["title"] == "Courgette gratin"
    assert [i["name"] for i in kept["ingredients"]] == ["feta", "courgettes", "lemon"]
    assert kept["steps"] == [
        {
            "title": "",
            "text": "Grate.\nThen bake.",
            "timer": 900,
            "timer_label": "Oven",
            "image": "",
        }
    ]
    assert kept["created_at"] == guide["created_at"]
    assert kept["rev"] != guide["rev"] and kept["kind"] == "recipe"
    assert _guide(app)["rev"] == kept["rev"]


def test_a_change_made_on_an_older_version_answers_412_with_the_current_one(app):
    saved(app, RECIPE)
    guide = _guide(app)
    first = app.put(
        f"{BASE}/guides/{guide['id']}",
        json=_edited(guide, servings="2 people"),
        headers={"If-Match": f'"{guide["rev"]}"'},
    )
    assert first.status_code == 200
    late = app.put(
        f"{BASE}/guides/{guide['id']}",
        json=_edited(guide, servings="6 people"),
        headers={"If-Match": f'"{guide["rev"]}"'},
    )
    body = assert_error(late, 412, "changed_elsewhere")
    assert body["current"]["servings"] == "2 people"
    assert body["current"]["rev"] == first.json()["guide"]["rev"]
    assert tools(app).guides.get(guide["id"])["servings"] == "2 people"
    # Without If-Match the change is made on whatever is there.
    forced = app.put(f"{BASE}/guides/{guide['id']}", json=_edited(guide, servings="6 people"))
    assert forced.status_code == 200 and forced.json()["guide"]["servings"] == "6 people"


@pytest.mark.parametrize(
    ("change", "field"),
    [
        ({"title": ""}, "title"),
        ({"title": ["x"]}, "title"),
        ({"duration_minutes": 2000}, "duration_minutes"),
        ({"duration_minutes": "45"}, "duration_minutes"),
        ({"steps": []}, "steps"),
        ({"steps": "Bake"}, "steps"),
        ({"steps": [{"text": ""}]}, "steps[0].text"),
        ({"steps": [{"text": "Bake", "timer": -1}]}, "steps[0].timer"),
        ({"ingredients": [{"name": ""}]}, "ingredients[0].name"),
        ({"ingredients": [{"name": "x" * 201}]}, "ingredients[0].name"),
        ({"steps": [{"text": "Bake", "image": "https://example.com/a.png"}]}, "steps[0].image"),
        ({"steps": [{"text": "Bake", "image": f"images/{'0' * 64}.png"}]}, "steps[0].image"),
        ({"kind": "workout"}, "kind"),
        ({"id": "something-else"}, "id"),
    ],
)
def test_a_wrong_recipe_names_its_field(app, change, field):
    saved(app, RECIPE)
    guide = _guide(app)
    answer = app.put(f"{BASE}/guides/{guide['id']}", json={**_edited(guide), **change})
    assert_error(answer, 422, "invalid", field)
    assert tools(app).guides.get(guide["id"])["updated_at"] == guide["updated_at"].replace(
        "Z", "+00:00"
    )


def test_a_kept_image_stays_on_a_step(app):
    store = tools(app).guides
    image = store.keep_image(_png(), "image/png")
    saved(app, {**RECIPE, "steps": [{"text": "Serve.", "image": image}]})
    guide = _guide(app)
    answer = app.put(f"{BASE}/guides/{guide['id']}", json=_edited(guide))
    assert answer.status_code == 200, answer.text
    assert answer.json()["guide"]["steps"][0]["image"] == image


def test_a_workout_is_not_edited_here_and_an_unknown_guide_is_not_found(app):
    workout = saved(app, WORKOUT)
    answer = app.put(f"{BASE}/guides/{workout['id']}", json={"title": "Other", "steps": ["x"]})
    assert_error(answer, 422, "invalid", "kind")
    assert_error(app.put(f"{BASE}/guides/nope", json=RECIPE), 404, "not_found")


def test_a_malformed_if_match_is_a_bad_request(app):
    saved(app, RECIPE)
    guide = _guide(app)
    headers = {"If-Match": '""'}
    answer = app.put(f"{BASE}/guides/{guide['id']}", json=_edited(guide), headers=headers)
    assert_error(answer, 400, "bad_request")


def test_a_recipe_body_may_be_large_but_bounded(app):
    saved(app, RECIPE)
    guide = _guide(app)
    steps = [{"text": "x" * 2000} for _ in range(100)]
    answer = app.put(f"{BASE}/guides/{guide['id']}", json=_edited(guide, steps=steps))
    assert answer.status_code == 200, answer.text
    huge = _edited(guide, description="x" * 600_000)
    assert_error(app.put(f"{BASE}/guides/{guide['id']}", json=huge), 413, "too_large")


# --- Deleting and restoring --------------------------------------------------------------


def test_a_deleted_recipe_goes_to_the_trash_and_its_logs_still_read(app):
    saved(app, RECIPE)
    store = tools(app).guides
    log = store.add_log({**LOG, "guide_id": RECIPE_ID, "guide_title": "Gratin"})
    answer = app.delete(f"{BASE}/guides/{RECIPE_ID}")
    assert answer.status_code == 204
    assert_error(app.get(f"{BASE}/guides/{RECIPE_ID}"), 404, "not_found")
    assert app.get(f"{BASE}/guides").json()["guides"] == []
    shown = app.get(f"{BASE}/logs/{log['id']}").json()
    assert shown["guide"] is None and shown["log"]["guide_title"] == "Gratin"
    assert [g["id"] for g in store.trash()] == [RECIPE_ID]
    assert_error(app.delete(f"{BASE}/guides/{RECIPE_ID}"), 404, "not_found")

    restored = app.post(f"{BASE}/guides/{RECIPE_ID}/restore")
    assert restored.status_code == 200, restored.text
    assert restored.json()["guide"]["title"] == "Courgette gratin"
    assert store.trash() == []
    assert _guide(app)["ingredients"][0]["name"] == "courgettes"
    assert_error(app.post(f"{BASE}/guides/{RECIPE_ID}/restore"), 404, "not_found")


def test_a_delete_on_an_older_version_answers_412(app):
    saved(app, RECIPE)
    guide = _guide(app)
    app.put(f"{BASE}/guides/{guide['id']}", json=_edited(guide, servings="2"))
    answer = app.delete(f"{BASE}/guides/{guide['id']}", headers={"If-Match": f'"{guide["rev"]}"'})
    assert assert_error(answer, 412, "changed_elsewhere")["current"]["servings"] == "2"
    current = _guide(app)["rev"]
    answer = app.delete(f"{BASE}/guides/{guide['id']}", headers={"If-Match": f'"{current}"'})
    assert answer.status_code == 204


def test_a_restore_never_overwrites_a_guide_saved_since(app):
    saved(app, RECIPE)
    app.delete(f"{BASE}/guides/{RECIPE_ID}")
    saved(app, {**RECIPE, "servings": "2 people"})
    assert_error(app.post(f"{BASE}/guides/{RECIPE_ID}/restore"), 409, "exists")
    assert tools(app).guides.get(RECIPE_ID)["servings"] == "2 people"


def test_the_trash_forgets_after_its_days(tmp_path):
    store = GuideStore(tmp_path)
    store.save(validate_guide(RECIPE))
    store.delete(RECIPE_ID)
    trash = json.loads((tmp_path / "trash.json").read_text())
    old = datetime.now(UTC) - timedelta(days=TRASH_DAYS, minutes=1)
    trash[RECIPE_ID]["deleted_at"] = old.isoformat(timespec="seconds")
    (tmp_path / "trash.json").write_text(json.dumps(trash))
    assert store.trash() == []
    assert store.restore(RECIPE_ID) is None


def test_every_change_of_the_guides_is_told(tmp_path):
    store = GuideStore(tmp_path)
    told = []
    store.on_changed.append(lambda: told.append(1))
    guide = validate_guide(RECIPE)
    store.save(guide)
    store.replace({**guide, "servings": "2"})
    store.delete(guide["id"])
    store.restore(guide["id"])
    assert len(told) == 4


def test_the_tool_lists_the_trash_and_restores(app):
    saved(app, RECIPE)
    app.delete(f"{BASE}/guides/{RECIPE_ID}")
    restore = app.app.state.agent.tools.get("restore_guide")
    listed = asyncio.run(restore.handler({}, None))
    assert [g["id"] for g in listed["trash"]] == [RECIPE_ID]
    done = asyncio.run(restore.handler({"id": RECIPE_ID}, None))
    assert done["result"] == "restored"
    assert done["url"] == f"https://agent.example.com/lineup/guide/{RECIPE_ID}"
    assert tools(app).guides.get(RECIPE_ID) is not None
