/**
 * The guides deleted behind their « Annuler » toast (DESIGN §7.7): kept outside the screen,
 * since deleting from the overview goes back to the list (another route, another mount) and the
 * undo must still hold there. The delete is sent once the window is over, when the page is
 * left, or at once for the next one; Ctrl+Z takes back the latest.
 */

import { useSyncExternalStore } from 'react';
import { undoWindow } from '../../shared/staging';

interface Pending {
  timer: number;
  send: () => void;
}

const pending = new Map<string, Pending>();
/** Sent, the answer not back yet: still hidden. */
const sending = new Set<string>();
const listeners = new Set<() => void>();
let snapshot: ReadonlySet<string> = new Set();

function emit() {
  snapshot = new Set([...pending.keys(), ...sending]);
  for (const listener of [...listeners]) listener();
}

function fire(id: string) {
  const entry = pending.get(id);
  if (!entry) return;
  window.clearTimeout(entry.timer);
  pending.delete(id);
  sending.add(id);
  emit();
  entry.send();
}

function flush() {
  for (const id of [...pending.keys()]) fire(id);
}

if (typeof window !== 'undefined') {
  window.addEventListener('pagehide', flush);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') flush();
  });
}

export const deletions = {
  /** Hides `id` at once and calls `send` after the undo window. */
  stage(id: string, send: () => void) {
    flush();
    pending.set(id, { timer: window.setTimeout(() => fire(id), undoWindow.ms), send });
    emit();
  },
  undo(id: string): boolean {
    const entry = pending.get(id);
    if (!entry) return false;
    window.clearTimeout(entry.timer);
    pending.delete(id);
    emit();
    return true;
  },
  undoLast(): boolean {
    const last = [...pending.keys()].pop();
    return last === undefined ? false : deletions.undo(last);
  },
  /** The send is over: shown again unless the list dropped it meanwhile. */
  settle(id: string) {
    if (sending.delete(id)) emit();
  },
  subscribe(listener: () => void) {
    listeners.add(listener);
    return () => listeners.delete(listener);
  },
};

export function useDeletions(): ReadonlySet<string> {
  return useSyncExternalStore(deletions.subscribe, () => snapshot, () => snapshot);
}
