/**
 * The keyboard basics of DESIGN §3.4: Ctrl/⌘ K the palette, Ctrl/⌘ 1 2 3 the scope,
 * Ctrl/⌘ R refresh, and J / K (or ↓ / ↑) to move between the rows of the list in view.
 * Single-letter keys act only when no text field has focus.
 */

import { useEffect } from 'react';
import type { Scope } from '../api/types';

export interface ShortcutHandlers {
  openPalette: () => void;
  setScope: (scope: Scope) => void;
  refresh: () => void;
}

const SCOPE_KEYS: Record<string, Scope> = { '1': 'all', '2': 'pro', '3': 'perso' };

function isTyping(target: EventTarget | null): boolean {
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

/** Moves the focus to the next (`+1`) or previous (`-1`) row of the list holding the focus. */
export function moveInList(direction: 1 | -1, root: ParentNode = document): boolean {
  const active = document.activeElement;
  const container =
    (active instanceof HTMLElement && active.closest<HTMLElement>('[data-list]')) ||
    root.querySelector<HTMLElement>('[data-list]');
  if (!container) return false;
  const rows = Array.from(container.querySelectorAll<HTMLElement>('[data-list-row]')).filter(
    (row) => !row.closest('[hidden]'),
  );
  if (rows.length === 0) return false;
  const index = active instanceof HTMLElement ? rows.indexOf(active) : -1;
  const next = index === -1 ? (direction === 1 ? 0 : rows.length - 1) : index + direction;
  const row = rows[Math.min(Math.max(next, 0), rows.length - 1)];
  row?.focus();
  row?.scrollIntoView?.({ block: 'nearest' });
  return true;
}

export function useShortcuts(handlers: ShortcutHandlers): void {
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const mod = event.metaKey || event.ctrlKey;
      if (mod && !event.altKey && !event.shiftKey) {
        const key = event.key.toLowerCase();
        if (key === 'k') {
          event.preventDefault();
          handlers.openPalette();
          return;
        }
        if (key === 'r') {
          event.preventDefault();
          handlers.refresh();
          return;
        }
        const scope = SCOPE_KEYS[event.key];
        if (scope) {
          event.preventDefault();
          handlers.setScope(scope);
        }
        return;
      }
      if (mod || event.altKey || isTyping(event.target)) return;
      // The arrows move between rows only once a row has focus, so they still scroll the page.
      const inList = event.target instanceof HTMLElement && event.target.closest('[data-list]') !== null;
      if (event.key === 'j' || (event.key === 'ArrowDown' && inList)) {
        if (moveInList(1)) event.preventDefault();
      } else if (event.key === 'k' || (event.key === 'ArrowUp' && inList)) {
        if (moveInList(-1)) event.preventDefault();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [handlers]);
}
