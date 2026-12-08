/**
 * What the assistant's tasks show, as pure functions of the tasks and today (the native
 * `TaskPresentation`): the three sections, the row's words, the digests and what they fold.
 */

import type { AssistantTask } from '../../api/tasks';
import type { Space } from '../../api/types';
import { compareText } from '../../shared/i18n';
import {
  parseClock,
  parseLocalMoment,
  parseRepeat,
  repeatText,
  ReminderText,
  type Clock,
  type Moment,
} from '../reminders/remindersModel';
import { tasksCopy as copy } from './copy';

export type TaskSection = 'today' | 'later' | 'past';
export const TASK_SECTIONS: TaskSection[] = ['today', 'later', 'past'];

export interface TaskLine {
  task: AssistantTask;
  /** Drawn under its digest, one step in. */
  nested: boolean;
}

/** A write shown before the server has it: skip and move at once, cancel behind its undo. */
export type TaskWrite = { kind: 'skip' } | { kind: 'cancel' } | { kind: 'move'; space: Space };

export const repeats = (task: AssistantTask) => Boolean(task.every && task.every.trim());

function momentOrder(moment: Moment | null): string | null {
  if (!moment) return null;
  const time = moment.time ? `${String(moment.time.hour).padStart(2, '0')}:${String(moment.time.minute).padStart(2, '0')}` : '';
  return `${moment.day} ${time}`;
}

export class TaskText {
  readonly text: ReminderText;
  readonly today: string;

  constructor(now: Date) {
    this.text = new ReminderText(now);
    this.today = this.text.today;
  }

  /** The moment of its next run, else its start. */
  runMoment(task: AssistantTask): Moment | null {
    return parseLocalMoment(task.next) ?? parseLocalMoment(task.on);
  }

  skippedToday(task: AssistantTask): boolean {
    return repeats(task) && task.done === this.today;
  }

  /** A one-off whose day has passed and that nothing has closed yet. */
  isOverdue(task: AssistantTask): boolean {
    if (task.state === 'past' || repeats(task)) return false;
    const on = parseLocalMoment(task.on);
    return on !== null && on.day < this.today;
  }

  section(task: AssistantTask): TaskSection {
    if (task.state === 'past') return 'past';
    if (this.skippedToday(task)) return 'today';
    if (task.state === 'due' && !repeats(task)) return 'today';
    if (this.isOverdue(task)) return 'today';
    return this.runMoment(task)?.day === this.today ? 'today' : 'later';
  }

  /** The time it runs at: its times, else the time of `on`. */
  timeText(task: AssistantTask): string | null {
    if (task.times && task.times.length > 0) {
      return task.times
        .map(parseClock)
        .filter((clock): clock is Clock => clock !== null)
        .map((clock) => this.text.time(clock))
        .join(', ');
    }
    const on = parseLocalMoment(task.on);
    return on?.time ? this.text.time(on.time) : null;
  }

  private momentText(value: string | null): string | null {
    const moment = parseLocalMoment(value);
    return moment ? this.text.moment(moment) : null;
  }

  /**
   * "chaque jour · prochaine : demain", or the day of a one-off. A task cancelled here says
   * "annulée", one the server closed "terminée".
   */
  context(task: AssistantTask, canceledHere = false): string[] {
    const words: string[] = [];
    const repetition = task.every ? (repeatText(parseRepeat(task.every)) ?? task.every) : null;
    if (task.state === 'past') {
      const closed = this.momentText(task.closed);
      if (closed) words.push(canceledHere ? copy.row.canceled(closed) : copy.row.closed(closed));
      if (repetition) words.push(repetition);
      return words;
    }
    if (repetition) {
      words.push(repetition);
      if (this.skippedToday(task)) words.push(copy.row.skippedToday);
      const next = this.nextWord(task);
      if (next) words.push(next);
    } else {
      const on = parseLocalMoment(task.on);
      if (on) words.push(this.isOverdue(task) ? copy.row.overdue(this.text.day(on.day)) : this.text.day(on.day));
    }
    const until = parseLocalMoment(task.until);
    if (until) words.push(copy.row.until(this.text.dayAndMonth(until.day)));
    return words;
  }

  /**
   * The next run without what the row already says: the trailing time gives the hour of a
   * task that runs once a day, and the section says "Aujourd’hui". A next run before today
   * only means the data is old: it is left out.
   */
  private nextWord(task: AssistantTask): string | null {
    const next = parseLocalMoment(task.next);
    if (!next || next.day < this.today) return null;
    const trailingGivesTime = this.timeText(task) !== null && (task.times?.length ?? 1) <= 1;
    if (!trailingGivesTime) return copy.row.next(this.text.moment(next));
    if (next.day === this.today) return null;
    return copy.row.next(this.text.day(next.day));
  }

  /** "Une seule fois, demain 18 h 00" or "Depuis le 1 nov.", in the unfolded row. */
  schedule(task: AssistantTask): string | null {
    if (task.state === 'past') return null;
    if (!repeats(task)) {
      const once = this.momentText(task.on);
      return once ? copy.unfold.once(once) : null;
    }
    const start = parseLocalMoment(task.on);
    return start ? copy.unfold.since(this.text.dayAndMonth(start.day)) : null;
  }

  /** A section's tasks by next run; the tasks folded into a digest of the same section follow it. */
  lines(tasks: AssistantTask[], section: TaskSection): TaskLine[] {
    const inSection = tasks
      .filter((task) => this.section(task) === section)
      .sort((a, b) => {
        if (section === 'past') return (b.closed ?? '').localeCompare(a.closed ?? '');
        const left = momentOrder(this.runMoment(a));
        const right = momentOrder(this.runMoment(b));
        if (left && right && left !== right) return left < right ? -1 : 1;
        if (!left && right) return 1;
        if (left && !right) return -1;
        return compareText(a.title, b.title);
      });
    const ids = new Set(inSection.map((task) => task.id));
    const lines: TaskLine[] = [];
    for (const task of inSection) {
      if (task.folded_into && ids.has(task.folded_into)) continue;
      lines.push({ task, nested: false });
      for (const folded of inSection) if (folded.folded_into === task.id) lines.push({ task: folded, nested: true });
    }
    return lines;
  }
}

/** The task as shown while a write waits: a cancelled one is in Faites, a skipped one done today. */
export function applyTaskWrite(task: AssistantTask, write: TaskWrite, now: Date, today: string): AssistantTask {
  switch (write.kind) {
    case 'skip':
      return { ...task, done: today };
    case 'cancel': {
      const pad = (n: number) => String(n).padStart(2, '0');
      return { ...task, state: 'past', closed: `${today} ${pad(now.getHours())}:${pad(now.getMinutes())}` };
    }
    case 'move':
      return { ...task, space: write.space };
  }
}

/** What a row offers (DESIGN §7.11): skip only a repeating task not skipped yet; nothing once done. */
export function taskOffer(task: AssistantTask, text: TaskText, readOnly: boolean) {
  const open = !readOnly && task.state !== 'past';
  return {
    skip: open && repeats(task) && !text.skippedToday(task),
    cancel: open,
    move: open,
  };
}
