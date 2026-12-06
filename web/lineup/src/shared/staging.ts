/**
 * Undo for reversible writes (DESIGN §4.4): the write waits behind its toast ("Rappel terminé ·
 * Annuler") and is sent once the toast expires, when the page is hidden or left, or at once
 * when another write needs the server to be up to date. Ctrl+Z (⌘Z) takes back the last one.
 */

import { useCallback, useEffect, useRef, useState } from 'react';

/** How long a write waits behind its toast; tests shorten it. */
export const undoWindow = { ms: 5000 };

interface Pending<W> {
  id: string;
  write: W;
  timer: number;
  send: () => void;
}

export interface Staging<W> {
  /** The writes shown but not sent yet, by item id. */
  staged: ReadonlyMap<string, W>;
  /** Shows `write` at once and sends it after the undo window. */
  stage: (id: string, write: W, send: () => void) => void;
  /** Takes a write back before it is sent. False when it is gone already. */
  undo: (id: string) => boolean;
  /** Takes back the latest write still waiting. */
  undoLast: () => boolean;
  /** Marks a write as shown while it is being sent (no undo): the row keeps its new look. */
  hold: (id: string, write: W) => void;
  release: (id: string) => void;
}

export function useStaging<W>(): Staging<W> {
  const pending = useRef(new Map<string, Pending<W>>());
  const [staged, setStaged] = useState<ReadonlyMap<string, W>>(new Map());

  const set = useCallback((id: string, write: W | null) => {
    setStaged((current) => {
      const next = new Map(current);
      if (write === null) next.delete(id);
      else next.set(id, write);
      return next;
    });
  }, []);

  const fire = useCallback((id: string) => {
    const entry = pending.current.get(id);
    if (!entry) return;
    window.clearTimeout(entry.timer);
    pending.current.delete(id);
    entry.send();
  }, []);

  const stage = useCallback(
    (id: string, write: W, send: () => void) => {
      fire(id);
      const timer = window.setTimeout(() => fire(id), undoWindow.ms);
      pending.current.set(id, { id, write, timer, send });
      set(id, write);
    },
    [fire, set],
  );

  const undo = useCallback(
    (id: string) => {
      const entry = pending.current.get(id);
      if (!entry) return false;
      window.clearTimeout(entry.timer);
      pending.current.delete(id);
      set(id, null);
      return true;
    },
    [set],
  );

  const undoLast = useCallback(() => {
    const last = [...pending.current.keys()].pop();
    return last === undefined ? false : undo(last);
  }, [undo]);

  const hold = useCallback((id: string, write: W) => set(id, write), [set]);
  const release = useCallback((id: string) => set(id, null), [set]);

  useEffect(() => {
    const flush = () => {
      for (const id of [...pending.current.keys()]) fire(id);
    };
    const onHide = () => {
      if (document.visibilityState === 'hidden') flush();
    };
    window.addEventListener('pagehide', flush);
    document.addEventListener('visibilitychange', onHide);
    return () => {
      window.removeEventListener('pagehide', flush);
      document.removeEventListener('visibilitychange', onHide);
      // Leaving the screen sends what waits: the undo was not taken.
      flush();
    };
  }, [fire]);

  return { staged, stage, undo, undoLast, hold, release };
}
