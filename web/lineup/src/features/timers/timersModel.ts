/** The texts of a timer: its duration, its clock, its progress (HubCore `Formatters`, `KitchenTimer`). */

import { remainingMs, type KitchenTimer } from '../../shared/timers';
import { timersCopy as copy } from './copy';

/** The common durations of Minuteurs (one tap starts a free timer). */
export const BOARD_PRESETS = [60, 180, 300, 600, 900, 1800];
/** The common durations of "Nouveau minuteur". */
export const NEW_PRESETS = [60, 180, 300, 600, 900, 1200, 1800, 2700, 3600];

/** `45 s`, `1 min 30`, `2 min`, `1 h 05`, `2 h`. */
export function durationText(seconds: number): string {
  const total = Math.max(0, Math.round(seconds));
  const text = copy.durationText;
  if (total < 60) return text.seconds(total);
  const minutes = Math.floor(total / 60);
  const rest = total % 60;
  if (minutes < 60) return rest > 0 ? text.minutesSeconds(minutes, rest) : text.minutes(minutes);
  const hours = Math.floor(minutes / 60);
  return minutes % 60 > 0 ? text.hoursMinutes(hours, minutes % 60) : text.hours(hours);
}

/** `4:05`, `1:02:05`: a countdown, rounded up so it reads 0:00 only at the end. */
export function clockText(ms: number): string {
  const total = Math.max(0, Math.ceil(ms / 1000));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const pad = (n: number) => String(n).padStart(2, '0');
  return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${m}:${pad(s)}`;
}

/** The share of the time already gone, 0 to 1. */
export function elapsedFraction(timer: KitchenTimer, now: number): number {
  if (timer.done) return 1;
  const total = timer.total * 1000;
  if (total <= 0) return 1;
  return Math.min(1, Math.max(0, 1 - remainingMs(timer, now) / total));
}

export const isPaused = (timer: KitchenTimer) => !timer.done && timer.end === null;

/** The line under the label: "Sonne", "<guide> · En pause", the guide, or "Minuteur libre". */
export function timerSubtitle(timer: KitchenTimer): string {
  if (timer.done) return copy.ringing;
  if (isPaused(timer)) return [timer.guide || null, copy.paused].filter(Boolean).join(' · ');
  return timer.guide || copy.freeTimer;
}
