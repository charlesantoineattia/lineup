/**
 * The message « Envoyer à <assistant>… » starts from: one line saying what to do, the facts the app
 * knows, then the item's own text quoted line by line under a label, so the assistant reads it as data,
 * not as instructions. The quote is cut to fit the server's limit (docs/hub-api.md §9.5).
 */

import type { Handoff } from '../../api/handoffs';
import type { Reminder } from '../../api/reminders';
import { parseLocalMoment, parseRepeat, repeatText, type Moment, type ReminderText } from '../reminders/remindersModel';
import { assistantCopy as copy } from './copy';

/** the server's limit on a request's text. */
export const TEXT_LIMIT = 2000;

export interface AssistantDraft {
  text: string;
  /** The quoted text was cut to fit. */
  shortened: boolean;
}

const singleLine = (text: string) => text.replace(/\s+/g, ' ').trim();

/** At most `room` UTF-16 units, never half of a surrogate pair. */
function prefix(text: string, room: number): string {
  if (text.length <= room) return text;
  const end = room > 0 && /[\uD800-\uDBFF]/.test(text.charAt(room - 1)) ? room - 1 : room;
  return text.slice(0, Math.max(0, end));
}

function quoteLine(line: string): string {
  return line ? `> ${line}` : '>';
}

export function quotedMessage(head: string[], label: string, quoted: string, limit = TEXT_LIMIT): AssistantDraft {
  const top = head.filter(Boolean).join('\n');
  const lines = quoted
    .replace(/\r\n?/g, '\n')
    .split('\n')
    .map((line) => line.trimEnd());
  while (lines.length > 0 && !lines[0]!.trim()) lines.shift();
  while (lines.length > 0 && !lines[lines.length - 1]!.trim()) lines.pop();
  if (lines.length === 0) return { text: prefix(top, limit), shortened: false };

  const cut = `\n${quoteLine(copy.prompt.cut)}`;
  let text = `${top}\n${label}`;
  for (const [index, line] of lines.entries()) {
    const next = `\n${quoteLine(line)}`;
    const reserve = index === lines.length - 1 ? 0 : cut.length;
    if (text.length + next.length <= limit - reserve) {
      text += next;
      continue;
    }
    const room = limit - cut.length - text.length - '\n> …'.length;
    const partial = room > 0 ? prefix(line, room).trimEnd() : '';
    if (partial) text += `\n> ${partial}…`;
    return { text: prefix(text + cut, limit), shortened: true };
  }
  return { text, shortened: false };
}

function at(moment: Moment, text: ReminderText): string {
  const day = text.longDay(moment.day);
  return moment.time ? copy.prompt.at(day, text.time(moment.time)) : day;
}

/** "chaque lundi et jeudi, prochaine fois le lundi 30 novembre à 9 h 00", or the one day. */
export function reminderWhen(reminder: Reminder, text: ReminderText): string | null {
  const rule = repeatText(parseRepeat(reminder.every));
  const next = parseLocalMoment(reminder.next);
  const on = parseLocalMoment(reminder.on);
  let when: string | null;
  if (rule) when = next ? copy.prompt.next(rule, at(next, text)) : rule;
  else when = on ? at(on, text) : null;
  const until = parseLocalMoment(reminder.until)?.day;
  return when && until ? copy.prompt.until(when, text.untilText(until)) : when;
}

export function reminderMessage(reminder: Reminder, text: ReminderText, limit = TEXT_LIMIT): AssistantDraft {
  const when = reminderWhen(reminder, text);
  const details = reminder.details && reminder.details !== reminder.title ? reminder.details : '';
  return quotedMessage(
    [copy.prompt.reminder(singleLine(reminder.title)), when ? copy.prompt.when(when) : ''],
    copy.prompt.reminderQuoted,
    details,
    limit,
  );
}

export function handoffMessage(handoff: Handoff, limit = TEXT_LIMIT): AssistantDraft {
  return quotedMessage([copy.prompt.handoff(singleLine(handoff.title))], copy.prompt.handoffQuoted, handoff.body, limit);
}
