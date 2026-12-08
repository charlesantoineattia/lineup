"""Dates and times as people say them, in the user's language and time zone.

Machine fields stay ISO 8601 (tool results' ``start``, the hub's JSON); what a person
reads goes through here: "Saturday 28 Nov at 9:00", "tomorrow at 9:00", "aujourd'hui à
14 h 30". The year only shows when it is not the current one.

``relative`` words (today, tomorrow, yesterday) suit text read right away (a reply, a
push); text kept for days, such as a write waiting for the user's go, says the date.
"""

from __future__ import annotations

import re
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

from lineup_agent.i18n import strings

_ISO = re.compile(
    r"\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}(?::?\d{2})?)?)?"
)


def parse_moment(value: object, tz: ZoneInfo) -> datetime | date | None:
    """A datetime in ``tz`` (a naive one is taken as local), a day, or None when ``value``
    is neither (an ISO 8601 string counts)."""
    if isinstance(value, datetime):
        return value.astimezone(tz) if value.tzinfo else value.replace(tzinfo=tz)
    if isinstance(value, date):
        return value
    if not isinstance(value, str) or not _ISO.fullmatch(text := value.strip()):
        return None
    try:
        if len(text) == 10:
            return date.fromisoformat(text)
        return parse_moment(datetime.fromisoformat(text), tz)
    except ValueError:
        return None


def _now(tz: ZoneInfo) -> datetime:
    return datetime.now(tz)


def _today(tz: ZoneInfo, now: datetime | None) -> date:
    return (now.astimezone(tz) if now and now.tzinfo else now or _now(tz)).date()


def say_time(moment: datetime, language: str) -> str:
    s = strings(language)
    if moment.minute == 0:
        return s.when_hour.format(hour=moment.hour)
    return s.when_time.format(hour=moment.hour, minute=f"{moment.minute:02d}")


def say_day(day: date, language: str, today: date, *, relative: bool = True) -> str:
    s = strings(language)
    if relative:
        near = {0: s.when_today, 1: s.when_tomorrow, -1: s.when_yesterday}
        if (word := near.get((day - today).days)) is not None:
            return word
    template = s.when_date if day.year == today.year else s.when_date_year
    return template.format(
        weekday=s.when_weekdays[day.weekday()],
        day=s.when_first if day.day == 1 else day.day,
        month=s.when_months[day.month - 1],
        year=day.year,
    )


def say_when(
    value: object,
    timezone: str | ZoneInfo,
    language: str,
    *,
    now: datetime | None = None,
    relative: bool = True,
) -> str:
    """One moment as people say it; a value that is no date comes back as it was."""
    tz = ZoneInfo(timezone) if isinstance(timezone, str) else timezone
    moment = parse_moment(value, tz)
    if moment is None:
        return "" if value is None else str(value)
    today = _today(tz, now)
    if not isinstance(moment, datetime):
        return say_day(moment, language, today, relative=relative)
    day = say_day(moment.date(), language, today, relative=relative)
    return strings(language).when_at.format(day=day, time=say_time(moment, language))


def say_span(
    start: object,
    end: object,
    timezone: str | ZoneInfo,
    language: str,
    *,
    now: datetime | None = None,
    relative: bool = True,
) -> str:
    """From ``start`` to ``end``: one day with its two times, or two moments. Between two
    days, ``end`` is the day after the last one, as calendars store it."""
    tz = ZoneInfo(timezone) if isinstance(timezone, str) else timezone
    first, last = parse_moment(start, tz), parse_moment(end, tz)
    if first is None or last is None:
        return say_when(start, tz, language, now=now, relative=relative)
    s = strings(language)
    today = _today(tz, now)
    if not isinstance(first, datetime) and not isinstance(last, datetime):
        last = last - timedelta(days=1) if last > first else last
        if last <= first:
            return say_day(first, language, today, relative=relative)
        return s.when_span.format(
            start=say_day(first, language, today, relative=False),
            end=say_day(last, language, today, relative=False),
        )
    if isinstance(first, datetime) and isinstance(last, datetime):
        if first.date() == last.date():
            return s.when_same_day.format(
                day=say_day(first.date(), language, today, relative=relative),
                start=say_time(first, language),
                end=say_time(last, language),
            )
        return s.when_span.format(
            start=say_when(first, tz, language, now=now, relative=False),
            end=say_when(last, tz, language, now=now, relative=False),
        )
    return say_when(first, tz, language, now=now, relative=relative)
