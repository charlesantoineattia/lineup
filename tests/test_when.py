from datetime import date, datetime
from zoneinfo import ZoneInfo

import pytest

from lineup_agent.when import parse_moment, say_span, say_when

PARIS = ZoneInfo("Europe/Paris")
# A Friday evening in Paris.
NOW = datetime(2026, 11, 27, 18, 0, tzinfo=PARIS)


@pytest.mark.parametrize(
    ("value", "english", "french"),
    [
        ("2026-11-28T09:00+01:00", "tomorrow at 9:00", "demain à 9 h"),
        ("2026-11-27T14:30", "today at 14:30", "aujourd'hui à 14 h 30"),
        ("2026-11-26 08:05", "yesterday at 8:05", "hier à 8 h 05"),
        ("2026-12-05T09:00+01:00", "Saturday 5 Dec at 9:00", "samedi 5 déc. à 9 h"),
        ("2026-12-01", "Tuesday 1 Dec", "mardi 1er déc."),
        (
            "2027-01-01T10:15:00+01:00",
            "Friday 1 Jan 2027 at 10:15",
            "vendredi 1er janv. 2027 à 10 h 15",
        ),
        # Another zone's moment, said in the user's.
        ("2026-12-05T08:00:00Z", "Saturday 5 Dec at 9:00", "samedi 5 déc. à 9 h"),
    ],
)
def test_a_moment_reads_as_people_say_it(value, english, french):
    assert say_when(value, "Europe/Paris", "en", now=NOW) == english
    assert say_when(value, "Europe/Paris", "fr", now=NOW) == french


def test_text_kept_for_days_says_the_date_not_tomorrow():
    assert say_when("2026-11-28T09:00+01:00", PARIS, "en", now=NOW, relative=False) == (
        "Saturday 28 Nov at 9:00"
    )
    assert say_when("2026-11-28T09:00+01:00", PARIS, "fr", now=NOW, relative=False) == (
        "samedi 28 nov. à 9 h"
    )


def test_what_is_no_date_comes_back_as_it_was():
    assert say_when("next week", PARIS, "en", now=NOW) == "next week"
    assert say_when("2026-13-45", PARIS, "fr", now=NOW) == "2026-13-45"
    assert say_when(None, PARIS, "fr", now=NOW) == ""


def test_dates_and_datetimes_are_taken_as_they_come():
    assert say_when(date(2026, 11, 28), PARIS, "en", now=NOW) == "tomorrow"
    naive = datetime(2026, 11, 28, 9, 0)
    assert say_when(naive, PARIS, "fr", now=NOW, relative=False) == "samedi 28 nov. à 9 h"
    assert parse_moment("2026-11-28T09:00+0100", PARIS) == datetime(2026, 11, 28, 9, tzinfo=PARIS)


@pytest.mark.parametrize(
    ("start", "end", "english", "french"),
    [
        (
            "2026-11-28T09:00+01:00",
            "2026-11-28T10:30+01:00",
            "tomorrow from 9:00 to 10:30",
            "demain de 9 h à 10 h 30",
        ),
        (
            "2026-11-28T09:00+01:00",
            "2026-11-29T18:00+01:00",
            "from Saturday 28 Nov at 9:00 to Sunday 29 Nov at 18:00",
            "du samedi 28 nov. à 9 h au dimanche 29 nov. à 18 h",
        ),
        # Days as a calendar stores them: the end is the day after the last one.
        (
            "2026-12-01",
            "2026-12-04",
            "from Tuesday 1 Dec to Thursday 3 Dec",
            "du mardi 1er déc. au jeudi 3 déc.",
        ),
        ("2026-12-05", "2026-12-06", "Saturday 5 Dec", "samedi 5 déc."),
        ("2026-12-05T09:00+01:00", None, "Saturday 5 Dec at 9:00", "samedi 5 déc. à 9 h"),
    ],
)
def test_a_span_reads_as_one_phrase(start, end, english, french):
    assert say_span(start, end, PARIS, "en", now=NOW) == english
    assert say_span(start, end, PARIS, "fr", now=NOW) == french
