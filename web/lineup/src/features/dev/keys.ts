/**
 * The item keys of the Mac app (DESIGN §3.4, `LineupCommands.swift`), with Ctrl for ⌘: E lu,
 * A acquitter, P mettre de côté / reprendre, S reporter, O or Ctrl Entrée ouvrir dans le
 * navigateur, Ctrl Alt C copier le prompt, Ctrl ⌫ ne plus suivre. They act on the focused row,
 * else on the item in the detail; never while a field, a menu or a dialog has the keys.
 */

import { useEffect, useRef } from 'react';
import type { Build, DevActivity, Issue, PullRequest, ReviewRequest } from '../../api/dev';
import { BASE_PATH } from '../../app/links';
import type { DevCommands } from './commands';
import type { ListKind } from './DevLists';
import { isFinal } from './model';

export type KeyTarget =
  | { kind: 'pr'; item: PullRequest; inDetail: boolean }
  | { kind: 'review'; item: ReviewRequest; inDetail: boolean }
  | { kind: 'run'; item: Build; inDetail: boolean }
  | { kind: 'issue'; item: Issue; inDetail: boolean };

function isTyping(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  if (target.isContentEditable) return true;
  if (target.tagName === 'TEXTAREA' || target.tagName === 'SELECT') return true;
  if (target.tagName === 'INPUT') {
    return !['button', 'checkbox', 'radio', 'submit', 'reset'].includes((target as HTMLInputElement).type);
  }
  return false;
}

export function find(data: DevActivity, kind: ListKind, id: string, inDetail: boolean): KeyTarget | null {
  switch (kind) {
    case 'pr': {
      const item = data.prs.find((pr) => pr.id === id);
      return item ? { kind, item, inDetail } : null;
    }
    case 'review': {
      const item = data.reviews.find((review) => review.id === id);
      return item ? { kind, item, inDetail } : null;
    }
    case 'run': {
      const item = data.builds.find((run) => run.id === id);
      return item ? { kind, item, inDetail } : null;
    }
    case 'issue': {
      const item = data.issues.find((issue) => issue.id === id);
      return item ? { kind, item, inDetail } : null;
    }
  }
}

/** The item of the row link that has focus, from its path (`/lineup/pr/<id>`). */
export function focusedRow(data: DevActivity, detail: { kind: ListKind; id: string } | null): KeyTarget | null {
  const active = document.activeElement;
  if (!(active instanceof HTMLAnchorElement) || !active.hasAttribute('data-list-row')) return null;
  const path = new URL(active.href, window.location.href).pathname;
  const match = new RegExp(`^${BASE_PATH}/(pr|review|run|issue)/([^/]+)$`).exec(path);
  if (!match) return null;
  const kind = match[1] as ListKind;
  const id = decodeURIComponent(match[2]!);
  return find(data, kind, id, detail?.kind === kind && detail.id === id);
}

export function useDevKeys(
  data: DevActivity | undefined,
  detail: { kind: ListKind; id: string } | null,
  commands: DevCommands,
): void {
  const state = useRef({ data, detail, commands });
  state.current = { data, detail, commands };

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      const { data: current, detail: shown, commands: run } = state.current;
      if (!current || event.defaultPrevented || isTyping(event.target)) return;
      if (run.ui.isOpen || document.querySelector('[aria-modal="true"], [role="menu"]')) return;
      const target = focusedRow(current, shown) ?? (shown ? find(current, shown.kind, shown.id, true) : null);
      if (!target) return;
      const mod = event.ctrlKey || event.metaKey;
      const key = event.key.toLowerCase();
      const act = (action: (() => void) | null | undefined | false) => {
        if (!action) return;
        event.preventDefault();
        action();
      };

      if (mod && !event.altKey && key === 'enter') return act(() => open(target, run));
      if (mod && event.altKey && (key === 'c' || event.code === 'KeyC')) {
        return act(target.kind === 'pr' && (() => void run.pr(target.item).copyPrompt()));
      }
      if (mod && !event.altKey && (key === 'backspace' || key === 'delete')) {
        if (target.kind === 'pr') return act(() => run.pr(target.item).stopWatching(target.inDetail));
        if (target.kind === 'issue') return act(() => run.issue(target.item).stopWatching(target.inDetail));
        return;
      }
      if (mod || event.altKey || event.shiftKey) return;

      switch (key) {
        case 'o':
          return act(() => open(target, run));
        case 'e':
          if (target.kind === 'pr') return act(target.item.unread > 0 && (() => run.pr(target.item).markRead()));
          if (target.kind === 'issue') return act(target.item.unread > 0 && (() => run.issue(target.item).markRead()));
          return;
        case 'a':
          if (target.kind === 'pr') return act(target.item.attention && run.pr(target.item).acknowledge);
          if (target.kind === 'run') return act(target.item.status === 'failed' && !target.item.ack && run.run(target.item).acknowledge);
          return;
        case 'p':
          if (target.kind !== 'pr' || isFinal(target.item.status)) return;
          return act(target.item.parked ? run.pr(target.item).resume : run.pr(target.item).park);
        case 's':
          if (target.kind !== 'pr') return;
          return act(target.item.attention && (() => run.pr(target.item).acknowledgeOptions(true)));
        default:
          return;
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);
}

function open(target: KeyTarget, run: DevCommands): void {
  switch (target.kind) {
    case 'pr':
      return run.pr(target.item).open();
    case 'review':
      return run.review(target.item).open();
    case 'run':
      return run.run(target.item).open();
    case 'issue':
      return run.issue(target.item).open();
  }
}
