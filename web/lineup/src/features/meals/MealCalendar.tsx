/** The calendar popover (DESIGN §7.10): a month, Monday first, a dot on days with meals. */

import { useEffect, useRef, useState } from 'react';
import type { LocalDay } from '../../api/types';
import { Icon } from '../../design/Icon';
import { locale } from '../../shared/i18n';
import { mealsCopy as copy } from './copy';
import { dateOf, localDay } from './mealsModel';

/** One letter per weekday, Monday first ("L M M J V S D", "M T W T F S S"). */
function weekdayLetters(): string[] {
  const format = new Intl.DateTimeFormat(locale(), { weekday: 'narrow' });
  // 2024-01-01 is a Monday.
  return Array.from({ length: 7 }, (_, index) => format.format(new Date(2024, 0, 1 + index, 12)).toLocaleUpperCase(locale()));
}

function monthOf(day: LocalDay): { year: number; month: number } {
  const date = dateOf(day);
  return { year: date.getFullYear(), month: date.getMonth() };
}

export function MealCalendar({
  selected,
  today,
  daysWithMeals,
  onChoose,
  onClose,
}: {
  selected: LocalDay;
  today: LocalDay;
  daysWithMeals: ReadonlySet<LocalDay>;
  onChoose: (day: LocalDay) => void;
  onClose: () => void;
}) {
  const [shown, setShown] = useState(() => monthOf(selected));
  const root = useRef<HTMLDivElement>(null);

  useEffect(() => {
    root.current?.querySelector<HTMLElement>('[aria-current="date"], [data-today]')?.focus();
    const onDown = (event: MouseEvent) => {
      if (!root.current?.parentElement?.contains(event.target as Node)) onClose();
    };
    document.addEventListener('mousedown', onDown);
    return () => document.removeEventListener('mousedown', onDown);
  }, [onClose]);

  const first = new Date(shown.year, shown.month, 1, 12);
  const lead = (first.getDay() + 6) % 7;
  const length = new Date(shown.year, shown.month + 1, 0, 12).getDate();
  const cells: (LocalDay | null)[] = [
    ...Array.from({ length: lead }, () => null),
    ...Array.from({ length }, (_, index) => localDay(new Date(shown.year, shown.month, index + 1, 12))),
  ];
  const title = new Intl.DateTimeFormat(locale(), { month: 'long', year: 'numeric' }).format(first);
  const dayLabel = new Intl.DateTimeFormat(locale(), { weekday: 'long', day: 'numeric', month: 'long' });
  const atToday = shown.year === monthOf(today).year && shown.month === monthOf(today).month;
  const step = (delta: number) =>
    setShown((current) => {
      const date = new Date(current.year, current.month + delta, 1, 12);
      return { year: date.getFullYear(), month: date.getMonth() };
    });

  return (
    <div
      ref={root}
      className="meal-calendar"
      role="dialog"
      aria-label={copy.day.calendar}
      onKeyDown={(event) => {
        if (event.key === 'Escape') {
          event.stopPropagation();
          onClose();
        }
      }}
    >
      <div className="meal-calendar__head">
        <button type="button" className="button button--icon" aria-label={copy.calendar.previousMonth} onClick={() => step(-1)}>
          <Icon name="back" size={14} />
        </button>
        <span className="t-headline meal-calendar__title">{title.charAt(0).toUpperCase() + title.slice(1)}</span>
        <button
          type="button"
          className="button button--icon"
          aria-label={copy.calendar.nextMonth}
          disabled={atToday}
          onClick={() => step(1)}
        >
          <Icon name="chevronRight" size={14} />
        </button>
      </div>
      <div className="meal-calendar__grid">
        {weekdayLetters().map((letter, index) => (
          <span key={index} className="meal-calendar__weekday t-caption t-secondary" aria-hidden="true">
            {letter}
          </span>
        ))}
        {cells.map((day, index) =>
          day === null ? (
            <span key={`lead-${index}`} />
          ) : (
            <button
              key={day}
              type="button"
              className={`meal-calendar__day${day === selected ? ' is-selected' : ''}${day === today ? ' is-today' : ''}`}
              disabled={day > today}
              aria-current={day === selected ? 'date' : undefined}
              data-today={day === today ? true : undefined}
              aria-label={`${dayLabel.format(dateOf(day))}${
                daysWithMeals.has(day) ? `, ${copy.calendar.hasMeals}` : ''
              }`}
              onClick={() => onChoose(day)}
            >
              {Number(day.slice(8))}
              {daysWithMeals.has(day) ? <span className="meal-calendar__dot" aria-hidden="true" /> : null}
            </button>
          ),
        )}
      </div>
    </div>
  );
}
