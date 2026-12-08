/**
 * The small pieces Sport, the runner and the Bilan share (HubDesign's `Workout` components):
 * chips, effort pills and the ten-segment track, the effort sheet, `FeelingPicker`,
 * `RoundPicker`, `LogCard`, the week strip, the exercise thumbnail.
 */

import { useId, useRef, useState, type CSSProperties, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react';
import type { Exercise, Log } from '../../api/guides';
import { guideImagePath } from '../../api/images';
import { Dialog } from '../../design/Dialog';
import { HubImage } from '../../design/HubImage';
import { Icon, type IconName } from '../../design/Icon';
import { commonCopy } from '../../shared/copy';
import { locale } from '../../shared/i18n';
import { sportCopy as copy } from './copy';
import {
  addDays,
  circuitName,
  dayDate,
  effortHue,
  effortWord,
  feelingLabel,
  formatDuration,
  hasQuickNote,
  logHeadline,
  logSeconds,
  rpeForDigit,
  toggleQuickNote,
} from './model';

export function Chip({ children, icon, tone }: { children: ReactNode; icon?: IconName; tone?: 'sport' | 'running' }) {
  return (
    <span className={`chip sport-chip${tone ? ` sport-chip--${tone}` : ''}`}>
      {icon ? <Icon name={icon} size={12} /> : null}
      {children}
    </span>
  );
}

const effortStyle = (rpe: number) => ({ '--effort-h': String(effortHue(rpe)) }) as CSSProperties;

export function effortPillLabel(round: number, rpe: number | null, note: string): string {
  if (rpe) return copy.effort.pill(round, rpe);
  if (note) return copy.effort.pillNote(round);
  return copy.effort.pillUnrated(round);
}

/** "T1 7" in the effort's colour; `pencil` for a note alone; dashed when unrated. */
export function EffortPill({
  round,
  rpe,
  note = '',
  onClick,
}: {
  round: number;
  rpe: number | null;
  note?: string;
  onClick?: () => void;
}) {
  const className = `effort-pill${rpe ? ' effort-pill--rated' : note ? ' effort-pill--note' : ' effort-pill--unrated'}`;
  const content = (
    <>
      <span className="effort-pill__round">{copy.effort.roundShort(round)}</span>
      {rpe ? <span className="effort-pill__value">{rpe}</span> : note ? <Icon name="pencil" size={11} /> : null}
    </>
  );
  const label = effortPillLabel(round, rpe, note);
  if (onClick) {
    return (
      <button type="button" className={className} style={rpe ? effortStyle(rpe) : undefined} onClick={onClick} aria-label={label} title={label}>
        {content}
      </button>
    );
  }
  return (
    <span className={className} style={rpe ? effortStyle(rpe) : undefined} role="img" aria-label={label} title={label}>
      {content}
    </span>
  );
}

/**
 * The ten numbered segments, green to red. A click or a drag across sets the value; the
 * digits 1 to 9 and 0 rate from the keyboard, the arrows move it.
 */
export function EffortTrack({
  value,
  onChange,
  onCommit,
  label,
  size = 'regular',
}: {
  value: number | null;
  onChange?: (rpe: number) => void;
  /** Lifting the pointer (or a key): saves at once in the runner's bar. */
  onCommit?: (rpe: number) => void;
  label: string;
  size?: 'regular' | 'large';
}) {
  const track = useRef<HTMLDivElement>(null);
  const dragging = useRef(false);
  const moved = useRef(false);
  const start = useRef<number | null>(null);
  const suppressClick = useRef(false);
  const at = (event: PointerEvent<HTMLDivElement>) => {
    const box = track.current?.getBoundingClientRect();
    if (!box || box.width === 0) return null;
    const fraction = Math.min(Math.max((event.clientX - box.left) / box.width, 0), 1);
    return Math.min(10, Math.floor(fraction * 10) + 1);
  };
  const set = (rpe: number, commit: boolean) => {
    onChange?.(rpe);
    if (commit) onCommit?.(rpe);
  };
  const onKey = (event: KeyboardEvent<HTMLDivElement>) => {
    const digit = rpeForDigit(event.key);
    let next: number | null = digit;
    if (event.key === 'ArrowRight' || event.key === 'ArrowUp') next = Math.min(10, (value ?? 0) + 1);
    if (event.key === 'ArrowLeft' || event.key === 'ArrowDown') next = Math.max(1, (value ?? 2) - 1);
    if (next === null) return;
    event.preventDefault();
    event.stopPropagation();
    set(next, true);
  };
  return (
    <div
      ref={track}
      className={`effort-track effort-track--${size}`}
      role="slider"
      tabIndex={0}
      aria-label={label}
      aria-valuemin={1}
      aria-valuemax={10}
      aria-valuenow={value ?? undefined}
      aria-valuetext={value ? copy.effort.value(value, effortWord(value) ?? '') : copy.effort.unrated}
      onKeyDown={onKey}
      onPointerDown={(event) => {
        dragging.current = true;
        moved.current = false;
        start.current = at(event);
      }}
      onPointerMove={(event) => {
        if (!dragging.current) return;
        const rpe = at(event);
        if (rpe && rpe !== start.current) moved.current = true;
        if (moved.current && rpe && rpe !== value) set(rpe, false);
      }}
      onPointerUp={(event) => {
        if (!dragging.current) return;
        dragging.current = false;
        if (!moved.current) return;
        // A drag ends here; the click that follows it is not a second choice.
        suppressClick.current = true;
        const rpe = at(event) ?? value;
        if (rpe) set(rpe, true);
      }}
    >
      {Array.from({ length: 10 }, (_, i) => {
        const n = i + 1;
        return (
          <span
            key={n}
            className={`effort-track__segment${value !== null && n <= value ? ' is-on' : ''}${n === value ? ' is-value' : ''}`}
            style={effortStyle(n)}
            data-rpe={n}
            onClick={() => {
              if (suppressClick.current) {
                suppressClick.current = false;
                return;
              }
              set(n, true);
            }}
          >
            {n}
          </span>
        );
      })}
    </div>
  );
}

/**
 * The effort sheet: the track, the number and its word, the legend, the quick notes, a free
 * note (200 max), and "Passer" / "Effacer" and "Noter".
 */
export function EffortSheet({
  title,
  initial,
  onSave,
  onClose,
  clearable = false,
}: {
  title: string;
  initial: { rpe: number | null; note: string } | null;
  onSave: (rpe: number | null, note: string) => void;
  onClose: () => void;
  /** "Effacer" (the log form) in place of "Passer" (the runner). */
  clearable?: boolean;
}) {
  const [rpe, setRpe] = useState<number | null>(initial?.rpe ?? null);
  const [note, setNote] = useState(initial?.note ?? '');
  const noteId = useId();
  const word = rpe ? effortWord(rpe) : null;
  return (
    <Dialog
      title={title}
      onClose={onClose}
      footer={
        <>
          <button
            type="button"
            className="button"
            onClick={() => {
              if (clearable) onSave(null, '');
              onClose();
            }}
          >
            {clearable ? copy.effort.clear : copy.effort.skip}
          </button>
          <button
            type="button"
            className="button button--primary"
            disabled={rpe === null && !note.trim()}
            onClick={() => {
              onSave(rpe, note.trim());
              onClose();
            }}
          >
            {copy.effort.save}
          </button>
        </>
      }
    >
      <div className="effort-sheet">
        <p className="effort-sheet__value" style={rpe ? effortStyle(rpe) : undefined} aria-live="polite">
          {rpe ? (
            <>
              <span className="effort-sheet__number">{rpe}</span>
              <span className="effort-sheet__word">{word}</span>
            </>
          ) : (
            <span className="t-secondary">{copy.effort.unrated}</span>
          )}
        </p>
        <EffortTrack value={rpe} onChange={setRpe} label={copy.effort.track} size="large" />
        <p className="effort-sheet__legend t-caption t-secondary" aria-hidden="true">
          {copy.effort.legend.map((part) => (
            <span key={part}>{part}</span>
          ))}
        </p>
        <p className="t-footnote t-secondary">{copy.effort.hint}</p>
        <div className="effort-sheet__quick" role="group" aria-label={copy.effort.note}>
          {copy.effort.quickNotes.map((quick) => {
            const on = hasQuickNote(note, quick);
            return (
              <button
                key={quick}
                type="button"
                className={`chip chip--button sport-toggle${on ? ' is-on' : ''}`}
                aria-pressed={on}
                onClick={() => setNote((current) => toggleQuickNote(current, quick).slice(0, 200))}
              >
                {quick}
              </button>
            );
          })}
        </div>
        <label className="visually-hidden" htmlFor={noteId}>
          {copy.effort.note}
        </label>
        <textarea
          id={noteId}
          className="field__input sport-textarea"
          rows={2}
          maxLength={200}
          placeholder={copy.effort.note}
          value={note}
          onChange={(event) => setNote(event.target.value.slice(0, 200))}
        />
      </div>
    </Dialog>
  );
}

/** Five segments, "Très dur" to "Facile" (1 to 5); a second click clears. */
export function FeelingPicker({ value, onChange }: { value: number | null; onChange: (value: number | null) => void }) {
  return (
    <div className="feeling-picker segmented" role="radiogroup" aria-label={copy.feeling.label}>
      {copy.feeling.levels.map((label, i) => {
        const level = i + 1;
        const checked = value === level;
        return (
          <button
            key={label}
            type="button"
            role="radio"
            aria-checked={checked}
            className={`segmented__item${checked ? ' is-checked' : ''}`}
            onClick={() => onChange(checked ? null : level)}
          >
            {label}
          </button>
        );
      })}
    </div>
  );
}

/** "Tour 1 … N": a click on pill k sets k rounds done, on the last done one takes it back. */
export function RoundPicker({
  done,
  planned,
  onTap,
}: {
  done: number;
  planned: number;
  onTap: (round: number) => void;
}) {
  return (
    <div className="round-picker" role="group" aria-label={copy.form.roundsLabel(done, planned)}>
      {Array.from({ length: planned }, (_, i) => {
        const round = i + 1;
        const isDone = round <= done;
        return (
          <button
            key={round}
            type="button"
            className={`round-picker__pill${isDone ? ' is-done' : ''}`}
            aria-pressed={isDone}
            aria-label={`${copy.form.round(round)}, ${isDone ? copy.form.roundDone : copy.form.roundNotDone}`}
            onClick={() => onTap(round)}
          >
            {copy.form.round(round)}
          </button>
        );
      })}
    </div>
  );
}

/** One logged session: the programme, "mar. 24 · 18 h 30 · Séance A", its chips, round by round. */
export function LogCard({ log, showsProgramme = true, onOpen }: { log: Log; showsProgramme?: boolean; onOpen?: () => void }) {
  const seconds = logSeconds(log);
  const feeling = feelingLabel(log.feeling);
  const body = (
    <>
      <span className="log-card__header">
        {showsProgramme && log.guide_title ? <span className="t-kicker log-card__programme">{log.guide_title}</span> : null}
        <span className="log-card__headline t-headline t-rounded">{logHeadline(log)}</span>
        <span className="sport-chips">
          {seconds ? <Chip icon="timer">{formatDuration(Math.max(60, Math.floor((seconds + 30) / 60) * 60))}</Chip> : null}
          {feeling ? <Chip tone="sport">{feeling}</Chip> : null}
          {log.source === 'later' || log.source === 'chat' ? (
            <Chip icon={log.source === 'chat' ? 'sparkles' : 'history'}>{copy.source[log.source]}</Chip>
          ) : null}
          {!log.completed && log.circuits.length > 0 ? <Chip>{copy.log.short}</Chip> : null}
        </span>
      </span>
      {log.circuits.length > 0 ? (
        <span className="log-card__circuits">
          {log.circuits.map((circuit, c) => {
            const short = (circuit.rounds_done ?? 0) < circuit.rounds_planned;
            return (
              <span key={c} className="log-card__circuit">
                <span className="log-card__circuit-title">
                  <span className="t-subheadline log-card__circuit-name">{circuitName(circuit)}</span>
                  <span className={`t-subheadline log-card__rounds${short ? ' tone-text--pending' : ' t-secondary'}`}>
                    {copy.log.rounds(circuit.rounds_done === null ? '?' : String(circuit.rounds_done), circuit.rounds_planned)}
                  </span>
                </span>
                {circuit.exercises.map((exercise, e) => {
                  const amount = [exercise.reps, exercise.load].filter(Boolean).join(' · ');
                  return (
                    <span key={e} className="log-card__exercise">
                      <span className="log-card__exercise-line">
                        <span
                          className={`log-card__exercise-name${exercise.done ? '' : ' is-not-done'}`}
                          aria-label={exercise.done ? undefined : copy.log.notDone(exercise.name)}
                        >
                          {exercise.name}
                          {amount ? <span className="t-secondary log-card__amount"> {amount}</span> : null}
                        </span>
                        {exercise.efforts.length > 0 ? (
                          <span className="effort-pills">
                            {exercise.efforts.map((effort) => (
                              <EffortPill key={effort.round} round={effort.round} rpe={effort.rpe} note={effort.note} />
                            ))}
                          </span>
                        ) : null}
                      </span>
                      {exercise.efforts
                        .filter((effort) => effort.note)
                        .map((effort) => (
                          <span key={effort.round} className="t-footnote t-secondary log-card__note">
                            {copy.log.roundNote(effort.round, effort.note)}
                          </span>
                        ))}
                    </span>
                  );
                })}
              </span>
            );
          })}
        </span>
      ) : null}
      {log.notes ? <span className="log-card__notes t-secondary">{log.notes}</span> : null}
    </>
  );
  if (!onOpen) return <article className="log-card">{body}</article>;
  return (
    <button type="button" className="log-card log-card--button" onClick={onOpen} data-log-id={log.id}>
      {body}
    </button>
  );
}

/** L M M J V S D with day numbers, a dot on a day with a session, today tinted, the future dimmed. */
export function WeekStrip({
  start,
  today,
  sessions,
  selected,
  onSelect,
}: {
  start: string;
  today: string;
  sessions: Record<string, number>;
  selected: string | null;
  onSelect: (day: string) => void;
}) {
  const days = Array.from({ length: 7 }, (_, i) => addDays(start, i));
  return (
    <div className="week-strip" role="group">
      {days.map((day) => {
        const date = dayDate(day);
        const letter = new Intl.DateTimeFormat(locale(), { weekday: 'narrow' }).format(date).toUpperCase();
        const name = new Intl.DateTimeFormat(locale(), { weekday: 'long', day: 'numeric', month: 'long' }).format(date);
        const count = sessions[day] ?? 0;
        const future = day > today;
        return (
          <button
            key={day}
            type="button"
            className={`week-strip__day${day === today ? ' is-today' : ''}${day === selected ? ' is-selected' : ''}`}
            disabled={future}
            aria-pressed={day === selected}
            aria-label={count > 0 ? copy.history.weekDay(name, count) : copy.history.weekDayNone(name)}
            onClick={() => onSelect(day)}
          >
            <span className="week-strip__letter t-caption">{letter}</span>
            <span className="week-strip__number">{date.getDate()}</span>
            <span className={`week-strip__dot${count > 0 ? ' is-on' : ''}`} aria-hidden="true" />
          </button>
        );
      })}
    </div>
  );
}

/** The picture of an exercise, or its number on the domain tint. */
export function ExerciseThumbnail({ exercise, number }: { exercise: Exercise; number: number }) {
  const path = guideImagePath(exercise.image);
  return (
    <span className="exercise-thumb" aria-hidden="true">
      {path ? <HubImage path={path} alt="" className="exercise-thumb__image" /> : null}
      <span className={`exercise-thumb__number${path ? ' exercise-thumb__number--badge' : ''}`}>{number}</span>
    </span>
  );
}

export function SportSkeleton({ rows = 3 }: { rows?: number }) {
  return (
    <div className="sport-skeleton" aria-busy="true" aria-label={commonCopy.loading}>
      {Array.from({ length: rows }, (_, i) => (
        <span key={i} className="skeleton skeleton--line" style={{ width: `${60 + ((i * 23) % 35)}%` }} />
      ))}
    </div>
  );
}
