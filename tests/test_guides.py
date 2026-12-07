import json
from io import BytesIO

import pytest
from PIL import Image

from intelligent_home_agent.conversations import Attachment, Conversation
from intelligent_home_agent.guides import GuideError, GuideStore, validate_guide, validate_log
from intelligent_home_agent.lineup_web import lineup_link
from intelligent_home_agent.tools import ToolContext, ToolError, ToolRegistry, build_guide_tools

WORKOUT = {
    "kind": "workout",
    "title": "Upper body and abs programme",
    "equipment": "5 kg dumbbells, a mat",
    "sessions": [
        {
            "name": "Session A",
            "circuits": [
                {
                    "name": "Circuit A",
                    "rounds": 3,
                    "rest_between_exercises": 20,
                    "rest_between_rounds": 90,
                    "exercises": [
                        {"name": "Push-ups", "reps": 12, "load": "body weight"},
                        {"name": "Dumbbell row", "reps": "10 per side", "load": "5 kg"},
                        {"name": "Plank", "duration": 40, "instructions": "Flat back."},
                    ],
                },
                {
                    "name": "Circuit B",
                    "rounds": 2,
                    "exercises": [{"name": "Crunches", "reps": "15"}],
                },
            ],
        }
    ],
}
WORKOUT_ID = "upper-body-and-abs-programme"

RECIPE = {
    "kind": "recipe",
    "title": "Sunday batch cooking",
    "servings": "4 servings",
    "duration_minutes": 60,
    "ingredients": [
        "Basmati rice",
        {"name": "Chicken", "quantity": "600 g", "group": "Roast chicken"},
    ],
    "steps": [
        {"text": "Preheat the oven to 200 °C."},
        {"text": "Cook the rice.", "timer": 660, "timer_label": "Rice"},
        "Let it cool.",
    ],
}


def _png() -> bytes:
    out = BytesIO()
    Image.new("RGB", (40, 30), "blue").save(out, "PNG")
    return out.getvalue()


def test_a_workout_is_checked_and_defaulted():
    guide = validate_guide(WORKOUT)
    assert guide["id"] == WORKOUT_ID
    circuit = guide["sessions"][0]["circuits"][0]
    assert circuit["rounds"] == 3 and circuit["rest_between_rounds"] == 90
    assert circuit["exercises"][0]["reps"] == "12"
    assert circuit["exercises"][2]["duration"] == 40
    assert guide["sessions"][0]["circuits"][1]["rest_between_exercises"] == 0


def test_an_unnamed_session_or_circuit_is_named_in_the_users_language():
    raw = json.loads(json.dumps(WORKOUT))
    raw["sessions"][0]["name"] = ""
    raw["sessions"][0]["circuits"][1]["name"] = ""
    english = validate_guide(raw)
    assert english["sessions"][0]["name"] == "Session 1"
    assert english["sessions"][0]["circuits"][1]["name"] == "Circuit 2"
    assert validate_guide(raw, "fr")["sessions"][0]["name"] == "Séance 1"


def test_a_recipe_takes_plain_strings_for_ingredients_and_steps():
    guide = validate_guide(RECIPE)
    assert guide["ingredients"][0] == {"name": "Basmati rice", "quantity": "", "group": ""}
    assert guide["steps"][1]["timer"] == 660
    assert guide["steps"][2]["text"] == "Let it cool."


@pytest.mark.parametrize(
    ("change", "message"),
    [
        ({"kind": "pdf"}, "kind"),
        ({"title": ""}, "title is required"),
        ({"id": "Not Good"}, "id may only"),
        ({"sessions": []}, "sessions must be a non-empty list"),
    ],
)
def test_a_wrong_guide_is_refused_with_what_to_fix(change, message):
    with pytest.raises(GuideError, match=message):
        validate_guide({**WORKOUT, **change})


def test_an_exercise_needs_reps_or_a_duration():
    bad = json.loads(json.dumps(WORKOUT))
    bad["sessions"][0]["circuits"][0]["exercises"][0] = {"name": "Push-ups"}
    with pytest.raises(GuideError, match=r"exercises\[0\] needs reps or a duration"):
        validate_guide(bad)


def test_rests_and_rounds_stay_in_bounds():
    bad = json.loads(json.dumps(WORKOUT))
    bad["sessions"][0]["circuits"][0]["rounds"] = 0
    with pytest.raises(GuideError, match="rounds must be between 1"):
        validate_guide(bad)
    bad["sessions"][0]["circuits"][0]["rounds"] = 3
    bad["sessions"][0]["circuits"][0]["rest_between_rounds"] = "long"
    with pytest.raises(GuideError, match="number of seconds"):
        validate_guide(bad)


def test_a_log_keeps_only_checked_fields():
    guide = validate_guide(WORKOUT)
    log = validate_log(
        {
            "session": "Session A",
            "feeling": 9,
            "duration_seconds": 1500,
            "completed": True,
            "extra": "dropped",
            "circuits": [
                {
                    "name": "Circuit A",
                    "rounds_done": 2,
                    "rounds_planned": 3,
                    "exercises": [{"name": "Push-ups", "reps": "10", "load": "", "done": True}],
                }
            ],
        },
        guide,
    )
    assert "extra" not in log
    assert log["feeling"] is None
    assert log["guide_id"] == guide["id"]
    assert log["circuits"][0]["rounds_done"] == 2


async def test_the_assistant_saves_lists_reads_and_updates_a_guide(tmp_path, ctx):
    store = GuideStore(tmp_path)
    tools = {t.name: t for t in build_guide_tools(store, "https://agent.example.com")}
    saved = await tools["save_guide"].handler({"guide": WORKOUT}, ctx)
    assert saved["result"] == "created"
    assert saved["url"] == f"https://agent.example.com/lineup/guide/{WORKOUT_ID}"
    await tools["save_guide"].handler({"guide": RECIPE}, ctx)

    listed = await tools["list_guides"].handler({}, ctx)
    assert listed["app_url"] == "https://agent.example.com/lineup/"
    assert {g["kind"] for g in listed["guides"]} == {"workout", "recipe"}
    assert {g["url"] for g in listed["guides"]} == {
        f"https://agent.example.com/lineup/guide/{g['id']}" for g in listed["guides"]
    }

    got = await tools["get_guide"].handler({"id": saved["id"]}, ctx)
    assert got["url"] == saved["url"]
    got["guide"]["sessions"][0]["circuits"][0]["rounds"] = 4
    again = await tools["save_guide"].handler({"guide": got["guide"]}, ctx)
    assert again["result"] == "updated"
    kept = store.get(saved["id"])
    assert kept["sessions"][0]["circuits"][0]["rounds"] == 4
    assert kept["created_at"] <= kept["updated_at"]

    with pytest.raises(ToolError, match="list_guides"):
        await tools["get_guide"].handler({"id": "nope"}, ctx)


async def test_with_a_shared_link_host_the_guide_links_open_the_published_app(tmp_path, ctx):
    store = GuideStore(tmp_path)
    tools = {
        t.name: t
        for t in build_guide_tools(
            store, "https://agent.example.com", link_host="lineup-agent.tech"
        )
    }
    saved = await tools["save_guide"].handler({"guide": WORKOUT}, ctx)
    shared = "https://lineup-agent.tech/h/agent.example.com"
    assert saved["url"] == f"{shared}/guide/{WORKOUT_ID}"
    listed = await tools["list_guides"].handler({}, ctx)
    assert listed["app_url"] == f"{shared}/"


def test_a_lineup_link_escapes_each_segment():
    assert lineup_link(None) == "/lineup/"
    assert lineup_link("https://agent.example.com/", "log", "a b/c") == (
        "https://agent.example.com/lineup/log/a%20b%2Fc"
    )


async def test_an_image_is_a_kept_file_copied_for_the_app(tmp_path, ctx):
    store = GuideStore(tmp_path)
    tools = {t.name: t for t in build_guide_tools(store, None)}
    ctx.conversation.files["push-ups.png"] = Attachment(
        "push-ups.png", "image/png", _png(), "agent"
    )
    guide = json.loads(json.dumps(WORKOUT))
    guide["sessions"][0]["circuits"][0]["exercises"][0]["image"] = "push-ups.png"
    await tools["save_guide"].handler({"guide": guide}, ctx)
    exercise = store.get(WORKOUT_ID)["sessions"][0]["circuits"][0]["exercises"][0]
    image = exercise["image"]
    assert image.startswith("images/") and image.endswith(".png")
    assert store.image(image.removeprefix("images/")).read_bytes() == _png()

    guide["sessions"][0]["circuits"][0]["exercises"][0]["image"] = "https://evil.example/x.png"
    with pytest.raises(ToolError, match="No kept image"):
        await tools["save_guide"].handler({"guide": guide}, ctx)


async def test_saving_a_guide_after_a_read_waits_for_the_users_go(tmp_path):
    store = GuideStore(tmp_path)
    registry = ToolRegistry()
    registry.extend(build_guide_tools(store, None, "en"))
    ctx = ToolContext(conversation=Conversation(id="t", turn=1))
    ctx.read_page("recipes.example.com")
    answer = await registry.run("save_guide", {"guide": RECIPE}, ctx)
    assert answer["status"] == "waiting_for_the_user"
    assert store.guides() == {}
    (proposal,) = ctx.conversation.proposals
    assert proposal.summary == "Save “Sunday batch cooking” (recipe) in Lineup"


async def test_the_history_reads_what_the_app_logged(tmp_path, ctx):
    store = GuideStore(tmp_path)
    tools = {t.name: t for t in build_guide_tools(store, None)}
    empty = await tools["get_guide_history"].handler({}, ctx)
    assert empty["sessions"] == []
    guide = validate_guide(WORKOUT)
    store.save(guide)
    for feeling in (2, 4):
        store.add_log(validate_log({"session": "Session A", "feeling": feeling}, guide))
    history = await tools["get_guide_history"].handler({"id": guide["id"], "limit": 1}, ctx)
    assert [s["feeling"] for s in history["sessions"]] == [4]
    with pytest.raises(ToolError):
        await tools["get_guide_history"].handler({"id": "nope"}, ctx)


def test_the_effort_felt_on_each_round_is_kept_and_a_skipped_one_dropped():
    guide = validate_guide(WORKOUT)
    efforts = [
        {"round": 1, "rpe": 6, "note": ""},
        {"round": 2, "rpe": 9, "note": "elbow pain"},
        {"round": 3, "rpe": None, "note": "  "},
        {"round": 3, "rpe": 14, "note": ""},
    ]
    log = validate_log(
        {
            "circuits": [
                {"name": "Circuit A", "exercises": [{"name": "Push-ups", "efforts": efforts}]}
            ]
        },
        guide,
    )
    assert log["circuits"][0]["exercises"][0]["efforts"] == [
        {"round": 1, "rpe": 6, "note": ""},
        {"round": 2, "rpe": 9, "note": "elbow pain"},
    ]
    too_long = [{"round": 1, "rpe": 5, "note": "x" * 201}]
    with pytest.raises(GuideError, match="too long"):
        validate_log(
            {"circuits": [{"exercises": [{"name": "Push-ups", "efforts": too_long}]}]}, guide
        )


async def test_the_assistant_reads_the_efforts_of_each_exercise(tmp_path, ctx):
    store = GuideStore(tmp_path)
    guide = validate_guide(WORKOUT)
    store.save(guide)
    exercise = {"name": "Dumbbell row", "load": "5 kg", "efforts": [{"round": 1, "rpe": 4}]}
    store.add_log(validate_log({"circuits": [{"exercises": [exercise]}]}, guide))
    tools = {t.name: t for t in build_guide_tools(store, None)}
    history = await tools["get_guide_history"].handler({"id": guide["id"]}, ctx)
    kept = history["sessions"][0]["circuits"][0]["exercises"][0]
    assert kept["efforts"] == [{"round": 1, "rpe": 4, "note": ""}]
    assert "rpe" in tools["get_guide_history"].description


async def test_a_session_noted_from_the_chat_links_to_its_log_in_lineup(tmp_path, ctx):
    store = GuideStore(tmp_path)
    guide = validate_guide(WORKOUT)
    store.save(guide)
    tools = {t.name: t for t in build_guide_tools(store, "https://agent.example.com")}
    args = {"guide": guide["id"], "session": "Session A", "date": "2026-11-24", "time": "18:30"}
    added = await tools["add_workout_session"].handler(args, ctx)
    log_id = added["session"]["id"]
    assert added["url"] == f"https://agent.example.com/lineup/log/{log_id}"
    again = await tools["add_workout_session"].handler(args, ctx)
    assert again["status"] == "already_in_history"
    assert again["url"] == added["url"]
    assert len(store.logs()) == 1
    another = await tools["add_workout_session"].handler({**args, "even_if_logged": True}, ctx)
    assert another["result"] == "added" and len(store.logs()) == 2


async def test_a_session_told_in_the_chat_takes_the_rounds_said(tmp_path, ctx):
    store = GuideStore(tmp_path, timezone="Europe/Paris")
    guide = validate_guide(WORKOUT)
    store.save(guide)
    tools = {t.name: t for t in build_guide_tools(store, None)}
    args = {
        "guide": guide["id"],
        "date": "2026-11-24",
        "time": "7h05",
        "duration_minutes": 30,
        "circuits": [
            {
                "circuit": "A",
                "rounds_done": 2,
                "exercises": [{"name": "push", "load": "vest 5 kg"}],
            }
        ],
    }
    added = await tools["add_workout_session"].handler(args, ctx)
    log = store.get_log(added["session"]["id"])
    assert (log["day"], log["time"], log["source"]) == ("2026-11-24", "07:05", "chat")
    assert log["completed"] is False and log["duration_seconds"] == 1800
    first, second = log["circuits"]
    assert (first["rounds_done"], second["rounds_done"]) == (2, 0)
    assert first["exercises"][0]["load"] == "vest 5 kg"
    assert first["exercises"][2]["reps"] == "40 s"
    with pytest.raises(ToolError, match="rounds planned"):
        await tools["add_workout_session"].handler(
            {**args, "circuits": [{"circuit": 1, "rounds_done": 4}], "even_if_logged": True},
            ctx,
        )


def test_save_guide_tells_the_model_to_send_the_guide_as_an_object(tmp_path):
    store = GuideStore(tmp_path)
    tools = {t.name: t for t in build_guide_tools(store, None)}
    guide = tools["save_guide"].input_schema["properties"]["guide"]
    assert guide["type"] == "object"
    assert "never a string" in guide["description"]


def test_no_tool_without_the_store():
    assert build_guide_tools(None, "https://agent.example.com") == []
