import json

import pytest
from test_guides import WORKOUT

from intelligent_home_agent.guides import GuideStore, validate_guide, validate_log
from intelligent_home_agent.tools import ToolError, ToolRegistry, build_guide_tools

PARIS = "Europe/Paris"

UPPER_BODY = {
    "kind": "workout",
    "id": "upper-body-and-abs",
    "title": "Upper body and abs",
    "sessions": [
        {
            "name": "Session",
            "circuits": [
                {
                    "name": "Circuit A - upper body",
                    "rounds": 3,
                    "exercises": [
                        {"name": "Dumbbell bench press", "reps": "12", "load": "5 kg"},
                        {"name": "Dumbbell row", "reps": "10 per side", "load": "5 kg"},
                    ],
                },
                {
                    "name": "Circuit B - abs",
                    "rounds": 2,
                    "exercises": [
                        {"name": "Crunches", "reps": "15"},
                        {"name": "Plank", "duration": 40},
                    ],
                },
            ],
        }
    ],
}

TONIGHT = {
    "guide": "upper-body-and-abs",
    "date": "2026-11-25",
    "time": "21:00",
    "duration_minutes": 30,
    "circuits": [
        {"circuit": "circuit A", "rounds_done": 1},
        {"circuit": "Circuit B", "rounds_done": 2},
    ],
    "notes": "Circuit A very hard; abs: tough but fine.",
}


def test_sessions_get_an_id_and_the_day_they_were_done_in_the_users_zone(tmp_path):
    guide = validate_guide(WORKOUT)
    # A log kept before ids existed.
    (tmp_path / "logs.json").write_text(
        json.dumps([{"guide_id": guide["id"], "started_at": "2026-11-24T23:30:00.000Z"}])
    )
    store = GuideStore(tmp_path, timezone=PARIS)
    old = store.logs()[0]
    assert len(old["id"]) == 12 and store.logs()[0]["id"] == old["id"]
    # 23:30 UTC is already the next day in Paris.
    assert (old["day"], old["time"]) == ("2026-11-25", "00:30")

    later = store.add_log(
        validate_log({"started_at": "2026-11-20T18:00:00+01:00", "source": "later"}, guide)
    )
    assert later["source"] == "later" and later["day"] == "2026-11-20"
    # Latest done first, whatever the order they were logged in.
    assert [log["id"] for log in store.logs()] == [old["id"], later["id"]]
    assert [log["id"] for log in store.logs_between("2026-11-16", "2026-11-22")] == [later["id"]]
    assert store.recent_weeks("2026-11-30") == [
        {"start": "2026-11-23", "sessions": 1},
        {"start": "2026-11-16", "sessions": 1},
    ]
    assert validate_log({"source": "elsewhere"}, guide)["source"] == "timer"


def test_a_session_is_changed_or_deleted_but_keeps_its_guide_and_origin(tmp_path):
    store = GuideStore(tmp_path)
    guide = validate_guide(WORKOUT)
    log = store.add_log(validate_log({"session": "Session A", "source": "chat"}, guide))
    changed = validate_log(
        {
            "session": "Session A",
            "feeling": 2,
            "circuits": [{"name": "Circuit A", "exercises": [{"name": "Push-ups", "efforts": [
                {"round": 1, "rpe": 8, "note": "Tough"}
            ]}]}],
        },
        {"id": "other", "title": "Other"},
    )  # fmt: skip
    updated = store.update_log(log["id"], changed)
    assert updated["guide_id"] == guide["id"] and updated["source"] == "chat"
    assert updated["feeling"] == 2 and updated["logged_at"] == log["logged_at"]
    assert updated["circuits"][0]["exercises"][0]["efforts"][0]["note"] == "Tough"
    assert store.update_log("0" * 12, changed) is None
    assert store.get_log("../logs") is None
    assert store.delete_log(log["id"]) and not store.delete_log(log["id"])
    assert store.logs() == []


async def test_the_assistant_notes_tonights_session_once_and_reads_it_back(tmp_path, ctx):
    store = GuideStore(tmp_path, timezone=PARIS)
    store.save(validate_guide(UPPER_BODY))
    registry = ToolRegistry(build_guide_tools(store, "https://agent.example.com"))

    added = await registry.run("add_workout_session", TONIGHT, ctx)
    assert added["result"] == "added"
    session = added["session"]
    assert session["rounds"] == {"Circuit A - upper body": "1/3", "Circuit B - abs": "2/2"}
    assert (session["day"], session["time"]) == ("2026-11-25", "21:00")
    assert added["url"] == f"https://agent.example.com/lineup/log/{session['id']}"
    log = store.get_log(session["id"])
    assert log["source"] == "chat" and log["duration_seconds"] == 1800
    assert log["started_at"] == "2026-11-25T21:00:00+01:00"
    assert not log["completed"] and log["feeling"] is None
    circuit_a = log["circuits"][0]["exercises"][0]
    assert (circuit_a["reps"], circuit_a["load"], circuit_a["efforts"]) == ("12", "5 kg", [])
    assert log["circuits"][1]["exercises"][1]["reps"] == "40 s"

    # Told again an hour later in the chat, or logged in the app meanwhile: the same one.
    again = await registry.run("add_workout_session", {**TONIGHT, "time": "22:15"}, ctx)
    assert again["status"] == "already_in_history"
    assert again["session"]["id"] == session["id"]
    morning = await registry.run("add_workout_session", {**TONIGHT, "time": "07:30"}, ctx)
    assert morning["result"] == "added"

    tools = {t.name: t for t in build_guide_tools(store, None)}
    history = await tools["get_guide_history"].handler({"id": "upper-body-and-abs"}, ctx)
    assert [s["time"] for s in history["sessions"]] == ["21:00", "07:30"]
    assert history["sessions"][0]["source"] == "chat"


async def test_a_told_session_takes_what_was_said_and_refuses_what_does_not_fit(tmp_path, ctx):
    store = GuideStore(tmp_path)
    store.save(validate_guide(UPPER_BODY))
    store.save(validate_guide(WORKOUT))
    tools = {t.name: t for t in build_guide_tools(store, None)}
    add = tools["add_workout_session"].handler

    told = {
        **TONIGHT,
        "feeling": 2,
        "circuits": [
            {
                "circuit": 2,
                "rounds_done": 2,
                "exercises": [
                    {"name": "crunches", "reps": "12", "efforts": [{"round": 1, "rpe": 7}]}
                ],
            }
        ],
    }
    log = store.get_log((await add(told, ctx))["session"]["id"])
    assert [c["rounds_done"] for c in log["circuits"]] == [0, 2]
    assert log["circuits"][0]["exercises"][0]["done"] is False
    crunches = log["circuits"][1]["exercises"][0]
    assert crunches["reps"] == "12" and crunches["efforts"] == [{"round": 1, "rpe": 7, "note": ""}]
    whole = store.get_log((await add({"guide": "upper-body-and-abs", "time": "8h05"}, ctx))[
        "session"
    ]["id"])  # fmt: skip
    assert whole["completed"] and whole["time"] == "08:05"

    for wrong, message in (
        ({"guide": "nope"}, "upper-body-and-abs"),
        ({"time": "evening"}, "HH:MM"),
        ({"date": "25/11"}, "YYYY-MM-DD"),
        ({"circuits": [{"circuit": "C", "rounds_done": 1}]}, "No circuit"),
        ({"circuits": [{"circuit": "A", "rounds_done": 4}]}, "3 rounds planned"),
        ({"circuits": [{"circuit": "A", "rounds_done": 1, "exercises": [{"name": "Squat"}]}]},
         "No exercise"),
        ({"duration_minutes": -5}, "duration_minutes"),
    ):  # fmt: skip
        with pytest.raises(ToolError, match=message):
            await add({**TONIGHT, **wrong}, ctx)
    programme = validate_guide(WORKOUT)["id"]
    with pytest.raises(ToolError, match="Which session"):
        store.save(validate_guide({**WORKOUT, "sessions": WORKOUT["sessions"] * 2}))
        await add({"guide": programme, "time": "10:00"}, ctx)
    assert (await add({"guide": programme, "session": "2", "time": "10:00"}, ctx))["result"]
