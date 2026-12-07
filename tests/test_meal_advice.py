import asyncio
import json
from datetime import datetime

import pytest

from intelligent_home_agent.guides import GuideError
from intelligent_home_agent.llm import LLMResponse
from intelligent_home_agent.meals import (
    MealStore,
    advice_prompt,
    day_signature,
    llm_meal_adviser,
    parse_advice,
    validate_estimate,
    validate_meal,
)
from tests.conftest import FakeLLM

DAY = "2026-11-25"
LUNCH = {"date": DAY, "time": "12:40", "moment": "lunch", "text": "4 eggs, 40 g parmesan"}
DINNER = {"date": DAY, "time": "20:00", "moment": "dinner", "text": "Pasta with pesto"}
RECIPES = [{"id": "chicken-curry", "title": "Chicken curry"}]
ADVICE = {
    "balanced": False,
    "headline": "Vegetables are missing",
    "summary": "Enough protein, but no vegetable or fruit.",
    "suggestions": [
        {"text": "A green salad with the pasta", "recipe": None},
        {"text": "Tomorrow at lunch, the chicken curry", "recipe": "chicken-curry"},
    ],
}


async def _settled(store: MealStore) -> None:
    while store._tasks:
        await asyncio.gather(*store._tasks, return_exceptions=True)
        # Lets the done callbacks of tasks that ended run.
        await asyncio.sleep(0)


def _store(tmp_path, answers: list, prompts: list) -> MealStore:
    async def estimator(meal, photo):
        return validate_estimate({"protein_g": 30, "kcal": 500, "comment": "Eggs."})

    async def adviser(prompt):
        prompts.append(prompt)
        answer = answers.pop(0)
        if isinstance(answer, Exception):
            raise answer
        return answer

    return MealStore(tmp_path, estimator=estimator, adviser=adviser, recipes=lambda: RECIPES)


def test_the_prompt_holds_the_meals_the_targets_and_the_moment():
    day = {
        "meals": [
            {**LUNCH, "id": "a", "estimate": {"protein_g": 30, "kcal": 500, "comment": "Eggs."}},
            {**DINNER, "id": "b", "estimate": None},
        ],
        "totals": {
            "protein_g": 30,
            "kcal": 500,
            "fat_g": 0,
            "carbs_g": 0,
            "meals": 2,
            "estimated": 1,
        },
    }
    targets = {"protein_g": (60, 100), "kcal": (2000, 2500)}
    today = advice_prompt(
        day, targets, datetime(2026, 11, 25, 15, 5), RECIPES, "fr", "eat more greens"
    )
    assert "It is 15:05" in today and "protein_g 60-100, kcal 2000-2500" in today
    assert "- Lunch, 12:40: 4 eggs, 40 g parmesan [30 g prot, 500 kcal" in today
    assert "(Eggs.)" in today and "Dinner, 20:00: Pasta with pesto [not estimated]" in today
    assert "- chicken-curry: Chicken curry" in today and "(1 of 2 estimated)" in today
    assert "Never mention body weight" in today and "in French" in today
    assert "eat more greens" in today
    past = advice_prompt(day, targets, None, [])
    assert "The day is over" in past and "(none)" in past
    assert "in English" in past and "The user's goal" not in past


def test_the_advice_is_read_from_the_answer_and_checked():
    answer = f"Here:\n```json\n{json.dumps(ADVICE)}\n```"
    advice = parse_advice(answer, RECIPES)
    assert advice["balanced"] is False and advice["headline"] == "Vegetables are missing"
    assert advice["suggestions"] == [
        {"text": "A green salad with the pasta", "recipe": None},
        {"text": "Tomorrow at lunch, the chicken curry", "recipe": RECIPES[0]},
    ]
    made_up = {**ADVICE, "suggestions": [{"text": "x", "recipe": "../admin"}, "y", {}] * 3}
    kept = parse_advice(json.dumps(made_up), RECIPES)["suggestions"]
    assert kept == [{"text": "x", "recipe": None}] * 3
    long = parse_advice(json.dumps({**ADVICE, "headline": "a " * 100}), [])
    assert len(long["headline"]) <= 90 and long["headline"].endswith("…")
    for bad in ("no json", json.dumps({**ADVICE, "headline": ""}), '{"balanced": "yes"}'):
        with pytest.raises(GuideError):
            parse_advice(bad, RECIPES)


async def test_the_adviser_asks_the_model_with_the_prompt():
    llm = FakeLLM([LLMResponse("end_turn", [{"type": "text", "text": json.dumps(ADVICE)}])])
    answer = await llm_meal_adviser(llm, "some-model")("The day's prompt")
    assert json.loads(answer)["headline"] == "Vegetables are missing"
    (sent,) = llm.requests
    assert sent["model"] == "some-model"
    assert sent["messages"] == [{"role": "user", "content": "The day's prompt"}]


async def test_the_advice_comes_once_the_days_estimates_landed(tmp_path):
    prompts, heard = [], []
    store = _store(tmp_path, [json.dumps(ADVICE)], prompts)
    store.on_advised.append(lambda day, advice, landed: heard.append((day, advice, landed)))
    lunch, dinner = store.add(validate_meal(LUNCH)), store.add(validate_meal(DINNER))
    store.estimate_soon(lunch["id"])
    store.estimate_soon(dinner["id"])
    await _settled(store)

    assert len(prompts) == 1 and "Pasta with pesto [30 g prot" in prompts[0]
    advice = store.advice(DAY)
    assert advice["fresh"] is True and advice["headline"] == "Vegetables are missing"
    assert advice["suggestions"][1]["recipe"] == RECIPES[0] and "signature" not in advice
    [(day, told, landed)] = heard
    assert (day, told["headline"], landed) == (DAY, "Vegetables are missing", True)
    assert not store.advising(DAY)


async def test_a_change_makes_the_advice_stale_and_asks_for_a_new_one(tmp_path):
    prompts = []
    again = {**ADVICE, "balanced": True, "headline": "A balanced day", "suggestions": []}
    store = _store(tmp_path, [json.dumps(ADVICE), json.dumps(again)], prompts)
    lunch = store.add(validate_meal(LUNCH))
    store.estimate_soon(lunch["id"])
    await _settled(store)
    store.update(lunch["id"], validate_meal({**LUNCH, "time": "13:00"}), keep_photo=True)
    assert store.advice(DAY)["fresh"] is False
    assert store.advise_soon(DAY) is True
    await _settled(store)
    assert len(prompts) == 2 and store.advice(DAY)["headline"] == "A balanced day"
    # Nothing changed since: no third call.
    assert store.advise_soon(DAY) is True
    await _settled(store)
    assert len(prompts) == 2
    # Asked again, it runs even so; when it fails, the advice it had stays.
    assert store.advise_soon(DAY, again=True) is True
    await _settled(store)
    assert len(prompts) == 3 and store.advice(DAY)["headline"] == "A balanced day"


async def test_a_failed_advice_is_told_and_keeps_nothing(tmp_path):
    heard = []
    store = _store(tmp_path, [RuntimeError("model down")], [])
    store.on_advised.append(lambda day, advice, landed: heard.append((advice, landed)))
    store.estimate_soon(store.add(validate_meal(LUNCH))["id"])
    await _settled(store)
    assert heard == [(None, True)] and store.advice(DAY) is None


async def test_an_advice_made_on_meals_changed_meanwhile_is_dropped(tmp_path):
    release = asyncio.Event()
    store = MealStore(tmp_path)
    lunch = store.add(validate_meal(LUNCH))
    store.estimate(lunch["id"], validate_estimate({"protein_g": 30, "kcal": 500}))

    async def slow(prompt):
        await release.wait()
        return json.dumps(ADVICE)

    store.adviser = slow
    assert store.advise_soon(DAY) is True
    await asyncio.sleep(0)
    assert store.advising(DAY)
    store.delete(lunch["id"])
    store.add(validate_meal(DINNER))
    release.set()
    await _settled(store)
    assert store.advice(DAY) is None


async def test_no_advice_without_an_adviser_a_meal_or_while_one_is_estimated(tmp_path):
    store = MealStore(tmp_path)
    assert store.advise_soon(DAY) is False
    store.adviser = lambda prompt: asyncio.sleep(0, json.dumps(ADVICE))
    assert store.advise_soon(DAY) is False
    meal = store.add(validate_meal(LUNCH))
    release = asyncio.Event()

    async def held(meal, photo):
        await release.wait()
        return validate_estimate({"protein_g": 1, "kcal": 1})

    store.estimator = held
    store.estimate_soon(meal["id"])
    assert store.advise_soon(DAY) is False
    release.set()
    await _settled(store)
    assert store.advice(DAY)["headline"] == "Vegetables are missing"


def test_the_signature_follows_the_words_and_figures_not_the_estimate_time():
    meal = {**LUNCH, "id": "a", "photo": "", "estimate": {"protein_g": 30, "kcal": 500}}
    same = {**meal, "estimate": {"protein_g": 30, "kcal": 500, "at": "later", "by": "user"}}
    assert day_signature([meal]) == day_signature([same])
    assert day_signature([meal]) != day_signature([{**meal, "text": "other"}])
