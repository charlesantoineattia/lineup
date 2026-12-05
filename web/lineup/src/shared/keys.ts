/**
 * The row keys of a list screen (DESIGN §3.4: E, S, ⌘⌫, ⌘Z…), with Ctrl in place of ⌘ on
 * Windows. A screen registers its own; they act only when no text field, dialog or the
 * palette has the focus. The shell keeps J / K, Ctrl K, Ctrl R and Ctrl 1 2 3.
 */

import { useEffect, useRef } from 'react';
import { BASE_PATH } from '../app/links';

export function isTyping(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  if (target.isContentEditable) return true;
  const tag = target.tagName;
  if (tag === 'TEXTAREA' || tag === 'SELECT') return true;
  if (tag === 'INPUT') {
    const type = (target as HTMLInputElement).type;
    return !['button', 'checkbox', 'radio', 'submit', 'reset'].includes(type);
  }
  return false;
}

/**
 * The id of the list row that has the focus: its `data-row-id`, else read from its link
 * (`/lineup/<kind>/<id>`).
 */
export function focusedRowId(kind: string): string | null {
  const active = document.activeElement;
  if (!(active instanceof HTMLElement)) return null;
  const own = active.closest<HTMLElement>('[data-row-id]')?.dataset.rowId;
  if (own) return own;
  const href = active.closest<HTMLElement>('[data-list-row]')?.getAttribute('href') ?? '';
  const prefix = `${BASE_PATH}/${kind}/`;
  if (!href.startsWith(prefix)) return null;
  const rest = href.slice(prefix.length).split(/[?#]/)[0] ?? '';
  return rest ? decodeURIComponent(rest) : null;
}

export interface KeyEvent {
  key: string;
  /** Ctrl, or ⌘ on a Mac. */
  mod: boolean;
  shift: boolean;
  event: KeyboardEvent;
}

/** Calls `handler` for keys pressed outside fields and dialogs; true from it stops the key. */
export function useScreenKeys(handler: (key: KeyEvent) => boolean | void): void {
  const current = useRef(handler);
  current.current = handler;
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.defaultPrevented || event.altKey) return;
      if (isTyping(event.target)) return;
      if (document.querySelector('[aria-modal="true"]')) return;
      const handled = current.current({
        key: event.key.length === 1 ? event.key.toLowerCase() : event.key,
        mod: event.ctrlKey || event.metaKey,
        shift: event.shiftKey,
        event,
      });
      if (handled) event.preventDefault();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);
}
