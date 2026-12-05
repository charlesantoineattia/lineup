/**
 * A value kept in `localStorage` for this device, shared by every screen that reads it and
 * by the other tabs of the app (the `storage` event). What the native app keeps "on the
 * device": a saved workout run, a cooking step, the timers, a checklist.
 */

import { useSyncExternalStore } from 'react';

export interface LocalValue<T> {
  get: () => T;
  set: (next: T | ((current: T) => T)) => void;
  clear: () => void;
  subscribe: (listener: () => void) => () => void;
  /** The value, re-rendering when it changes. */
  use: () => T;
}

export function localValue<T>(key: string, fallback: T, read: (raw: unknown) => T | null = (raw) => raw as T): LocalValue<T> {
  const listeners = new Set<() => void>();
  let cachedRaw: string | null | undefined;
  let cached: T = fallback;

  const get = (): T => {
    let raw: string | null = null;
    try {
      raw = window.localStorage.getItem(key);
    } catch {
      raw = null;
    }
    if (raw === cachedRaw) return cached;
    cachedRaw = raw;
    if (raw === null) {
      cached = fallback;
    } else {
      try {
        cached = read(JSON.parse(raw)) ?? fallback;
      } catch {
        cached = fallback;
      }
    }
    return cached;
  };

  const notify = () => {
    for (const listener of [...listeners]) listener();
  };

  const write = (value: T | null) => {
    try {
      if (value === null) window.localStorage.removeItem(key);
      else window.localStorage.setItem(key, JSON.stringify(value));
    } catch {
      // A full or blocked storage keeps the value for this page only.
      cachedRaw = value === null ? null : JSON.stringify(value);
      cached = value ?? fallback;
    }
    notify();
  };

  const subscribe = (listener: () => void) => {
    listeners.add(listener);
    const onStorage = (event: StorageEvent) => {
      if (event.key === key || event.key === null) listener();
    };
    window.addEventListener('storage', onStorage);
    return () => {
      listeners.delete(listener);
      window.removeEventListener('storage', onStorage);
    };
  };

  return {
    get,
    set: (next) => write(typeof next === 'function' ? (next as (current: T) => T)(get()) : next),
    clear: () => write(null),
    subscribe,
    use: () => useSyncExternalStore(subscribe, get, () => fallback),
  };
}
