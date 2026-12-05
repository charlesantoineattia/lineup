/**
 * One reminder in the list (DESIGN §6.5): a round checkbox, the title, the context line
 * ("ven. · 9 h 00 · jusqu’au 5 déc.") and the folder and computer badges. The row is the
 * shared `ItemRow` grammar (its classes, J/K through `data-list-row`) with the checkbox in
 * front, outside the link.
 */

import { Link } from 'react-router';
import type { Reminder } from '../../api/reminders';
import { paths } from '../../app/links';
import { SpaceMarker } from '../../design/components';
import { Icon } from '../../design/Icon';
import { remindersCopy as copy } from './copy';
import { folderName, repeats, type ReminderText } from './remindersModel';

export function ReminderRow({
  reminder,
  text,
  showsSpace,
  groupHeader,
  selected,
  readOnly,
  onToggle,
}: {
  reminder: Reminder;
  text: ReminderText;
  showsSpace: boolean;
  /** The group shown just above (`folder:shop-api`, `machine:mac`): its badge would repeat it. */
  groupHeader: string | null;
  selected: boolean;
  readOnly: boolean;
  onToggle: () => void;
}) {
  const doneToday = text.isDoneToday(reminder);
  const past = reminder.state === 'past';
  const checked = past || doneToday;
  const dimmed = past || reminder.state === 'expired';
  const context = text.context(reminder);
  const folder = folderName(reminder);
  const badges: { icon: 'folder' | 'laptop'; text: string; label: string }[] = [];
  if (folder && groupHeader !== `folder:${folder}`) badges.push({ icon: 'folder', text: folder, label: copy.folder(folder) });
  if (reminder.machine && groupHeader !== `machine:${reminder.machine}`) {
    badges.push({ icon: 'laptop', text: reminder.machine, label: copy.machine(reminder.machine) });
  }
  const checkLabel = past ? copy.action.restore : repeats(reminder) ? copy.action.doneToday : copy.action.done;

  return (
    <li className="row reminder-row" data-row-id={reminder.id}>
      <button
        type="button"
        role="checkbox"
        aria-checked={checked}
        aria-label={copy.checkbox(checkLabel, reminder.title)}
        className={`reminder-check${checked ? ' is-checked' : ''}`}
        disabled={readOnly || doneToday}
        onClick={onToggle}
      >
        {checked ? <Icon name="check" size={12} /> : null}
      </button>
      <Link
        to={paths.reminder(reminder.id)}
        state={{ space: reminder.space }}
        className={`row__link reminder-row__link${selected ? ' is-selected' : ''}`}
        data-list-row
        aria-current={selected ? 'true' : undefined}
      >
        <span className="row__main">
          <span className="row__title-line">
            <span className={`row__title${dimmed ? ' t-secondary' : ''}`}>{reminder.title}</span>
          </span>
          {context.length > 0 ? (
            <span className="row__context">
              {context.map((part, index) => (
                <span key={index} className="row__part">
                  {index > 0 ? (
                    <span className="row__sep" aria-hidden="true">
                      ·
                    </span>
                  ) : null}
                  <span className={index === 0 && reminder.state === 'due' ? 'tone-text--attention' : undefined}>{part}</span>
                </span>
              ))}
            </span>
          ) : null}
          {badges.length > 0 ? (
            <span className="reminder-row__badges">
              {badges.map((badge) => (
                <span key={badge.icon} className="chip reminder-badge" aria-label={badge.label}>
                  <Icon name={badge.icon} size={11} />
                  <span className="t-mono">{badge.text}</span>
                </span>
              ))}
            </span>
          ) : null}
        </span>
        <span className="row__meta">{showsSpace ? <SpaceMarker space={reminder.space} /> : null}</span>
      </Link>
    </li>
  );
}
