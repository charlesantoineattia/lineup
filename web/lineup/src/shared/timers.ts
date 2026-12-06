/**
 * The kitchen timers (DESIGN §7.8): kept on this device, several at once, surviving a reload,
 * running while a tab of the app is open. A step's timer has the key `<guideId>:<stepIndex>`,
 * a free one `free:<uuid>`. The ringing (sound, notification, toast) is the timers feature's
 * `TimerAlarms`, mounted once by the shell; this module only keeps the state and the clock.
 */

import { useSyncExternalStore } from 'react';
import { localValue } from './localValue';

export interface KitchenTimer {
  key: string;
  label: string;
  /** The guide's title, for a step's timer. */
  guide: string | null;
  guideId: string | null;
  /** Seconds. */
  total: number;
  /** Epoch ms of the end while it runs; null while paused. */
  end: number | null;
  /** Ms left while paused. */
  remaining: number | null;
  /** Expired and ringing until it is dismissed. */
  done: boolean;
  /** Epoch ms; orders the board. */
  created: number;
}

export interface NewTimer {
  key?: string;
  label: string;
  guide?: string | null;
  guideId?: string | null;
  total: number;
}

function readTimers(raw: unknown): KitchenTimer[] | null {
  if (!Array.isArray(raw)) return null;
  return raw.filter(
    (timer): timer is KitchenTimer =>
      Boolean(timer) && typeof timer.key === 'string' && typeof timer.total === 'number' && typeof timer.label === 'string',
  );
}

const store = localValue<KitchenTimer[]>('lineup.timers.v1', [], readTimers);

export const timersStore = store;

function newKey(): string {
  const id =
    typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
      ? crypto.randomUUID()
      : Math.random().toString(16).slice(2);
  return `free:${id}`;
}

/** Ms left on a timer at `now` (0 once expired). */
export function remainingMs(timer: KitchenTimer, now: number = Date.now()): number {
  if (timer.done) return 0;
  if (timer.end === null) return Math.max(timer.remaining ?? timer.total * 1000, 0);
  return Math.max(timer.end - now, 0);
}

export function isRunning(timer: KitchenTimer): boolean {
  return !timer.done && timer.end !== null;
}

/** Ringing first, then the soonest to ring, then the paused ones. */
export function sortedTimers(timers: KitchenTimer[], now: number = Date.now()): KitchenTimer[] {
  const rank = (timer: KitchenTimer) => (timer.done ? 0 : isRunning(timer) ? 1 : 2);
  return [...timers].sort(
    (a, b) => rank(a) - rank(b) || remainingMs(a, now) - remainingMs(b, now) || a.created - b.created,
  );
}

function update(key: string, change: (timer: KitchenTimer) => KitchenTimer | null): void {
  store.set((timers) =>
    timers.flatMap((timer) => {
      if (timer.key !== key) return [timer];
      const next = change(timer);
      return next ? [next] : [];
    }),
  );
}

export const timers = {
  list: () => store.get(),

  find: (key: string) => store.get().find((timer) => timer.key === key),

  /**
   * Starts a timer. A key already running (or paused) is left alone and answers
   * `'running'`: the caller toasts "« Cuisson des pâtes » tourne déjà."
   */
  start(input: NewTimer, now: number = Date.now()): { result: 'started' | 'running'; timer: KitchenTimer } {
    const key = input.key ?? newKey();
    const existing = store.get().find((timer) => timer.key === key);
    if (existing && !existing.done) return { result: 'running', timer: existing };
    const timer: KitchenTimer = {
      key,
      label: input.label,
      guide: input.guide ?? null,
      guideId: input.guideId ?? null,
      total: Math.max(1, Math.round(input.total)),
      end: now + Math.max(1, Math.round(input.total)) * 1000,
      remaining: null,
      done: false,
      created: now,
    };
    store.set((all) => [...all.filter((other) => other.key !== key), timer]);
    return { result: 'started', timer };
  },

  pause(key: string, now: number = Date.now()): void {
    update(key, (timer) => (isRunning(timer) ? { ...timer, remaining: remainingMs(timer, now), end: null } : timer));
  },

  resume(key: string, now: number = Date.now()): void {
    update(key, (timer) =>
      !timer.done && timer.end === null ? { ...timer, end: now + remainingMs(timer, now), remaining: null } : timer,
    );
  },

  /** Adds time to a timer, ringing or not ("+1 min"). */
  add(key: string, seconds: number, now: number = Date.now()): void {
    update(key, (timer) => {
      if (timer.done) return { ...timer, done: false, end: now + seconds * 1000, remaining: null };
      if (timer.end === null) return { ...timer, remaining: remainingMs(timer, now) + seconds * 1000 };
      return { ...timer, end: timer.end + seconds * 1000 };
    });
  },

  cancel(key: string): void {
    update(key, () => null);
  },

  /** Puts back a timer just cancelled ("Minuteur annulé · Annuler"), as it was. */
  reinstate(timer: KitchenTimer): void {
    store.set((all) => [...all.filter((other) => other.key !== timer.key), timer]);
  },

  /** Stops a ringing timer (the `checkmark`): it leaves the board. */
  dismiss(key: string): void {
    update(key, () => null);
  },

  /** Marks the timers whose end has passed as ringing; returns the ones that just expired. */
  expire(now: number = Date.now()): KitchenTimer[] {
    const expired = store.get().filter((timer) => isRunning(timer) && timer.end! <= now);
    if (expired.length === 0) return [];
    const keys = new Set(expired.map((timer) => timer.key));
    store.set((all) => all.map((timer) => (keys.has(timer.key) ? { ...timer, done: true, end: null, remaining: 0 } : timer)));
    return expired;
  },
};

/** Every timer, re-rendering on each change (the countdowns tick with `useNow`). */
export function useTimers(): KitchenTimer[] {
  return useSyncExternalStore(store.subscribe, store.get, () => []);
}
