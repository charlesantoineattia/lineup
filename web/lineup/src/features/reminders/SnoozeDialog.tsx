/**
 * "Reporter" (the native `ReminderSnoozeSheet`): "Demain" and "Lundi prochain" at the top,
 * each applied at once, then another day and the time when the reminder has one. The new
 * moment rewrites `on`.
 */

import { useId, useState } from 'react';
import type { Reminder } from '../../api/reminders';
import { Dialog } from '../../design/Dialog';
import { Icon, type IconName } from '../../design/Icon';
import { commonCopy } from '../../shared/copy';
import { remindersCopy as copy } from './copy';
import { addDays, clockText, parseClock, parseLocalMoment, type Moment, type ReminderText } from './remindersModel';

export function SnoozeDialog({
  reminder,
  text,
  onChoose,
  onClose,
}: {
  reminder: Reminder;
  text: ReminderText;
  onChoose: (target: Moment) => void;
  onClose: () => void;
}) {
  const on = parseLocalMoment(reminder.on);
  const tomorrow = addDays(text.today, 1);
  const [day, setDay] = useState(on && on.day > tomorrow ? on.day : tomorrow);
  const [hasTime, setHasTime] = useState(on?.time != null);
  const [time, setTime] = useState(on?.time ? clockText(on.time) : '09:00');
  const dayId = useId();
  const timeId = useId();

  const target: Moment = { day, time: hasTime ? parseClock(time) : null };
  const valid = /^\d{4}-\d{2}-\d{2}$/.test(day) && day >= text.today;

  const quick = (label: string, icon: IconName, moment: Moment) => (
    <button type="button" className="snooze-choice" onClick={() => onChoose(moment)}>
      <span className="snooze-choice__label">
        <Icon name={icon} size={15} />
        {label}
      </span>
      <span className="t-secondary">
        {moment.time ? `${text.longDay(moment.day)} ${text.time(moment.time)}` : text.longDay(moment.day)}
      </span>
    </button>
  );

  return (
    <Dialog
      title={copy.snooze.title}
      onClose={onClose}
      footer={
        <>
          <button type="button" className="button" onClick={onClose}>
            {commonCopy.cancel}
          </button>
          <button type="button" className="button button--primary" disabled={!valid} onClick={() => onChoose(target)}>
            {copy.snooze.confirm}
          </button>
        </>
      }
    >
      <div className="snooze">
        <div className="form-card">
          {quick(copy.action.snoozeTomorrow, 'calendar', text.tomorrow(reminder))}
          {quick(copy.action.snoozeNextMonday, 'snooze', text.nextMonday(reminder))}
        </div>
        <h3 className="t-section-header form-section-title">{copy.snooze.other}</h3>
        <div className="form-card">
          <div className="form-row">
            <label htmlFor={dayId}>{copy.snooze.day}</label>
            <input
              id={dayId}
              type="date"
              className="field__input"
              value={day}
              min={text.today}
              onChange={(event) => setDay(event.target.value)}
            />
          </div>
          <div className="form-row">
            <label className="form-toggle">
              <input type="checkbox" checked={hasTime} onChange={(event) => setHasTime(event.target.checked)} />
              {copy.snooze.time}
            </label>
            {hasTime ? (
              <input
                id={timeId}
                aria-label={copy.snooze.time}
                type="time"
                className="field__input"
                value={time}
                onChange={(event) => setTime(event.target.value)}
              />
            ) : null}
          </div>
        </div>
        {valid ? <p className="t-subheadline form-footnote">{copy.snooze.preview(text.moment(target))}</p> : null}
      </div>
    </Dialog>
  );
}
