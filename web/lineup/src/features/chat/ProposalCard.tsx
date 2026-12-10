/**
 * What waits for the user's go, as a poll: one checkbox per action with the whole line of
 * what it will do, then Accepter la sélection, Tout accepter, Refuser la sélection
 * (docs/hub-api.md §20.5). Only these buttons approve; each action goes by its number and
 * rev, so what runs is exactly what is shown. After a hostile read nothing is ticked, and
 * every approval (the selection, everything, Ctrl Entrée) asks a second click, as on the
 * iPhone. An email to send has its own buttons instead.
 */

import { useEffect, useId, useMemo, useRef, useState, type KeyboardEvent } from 'react';
import { emailOf, isEmailItem, type CardItem, type Chosen, type Decision } from '../../api/chat';
import { isHubError } from '../../api/errors';
import { Icon, type IconName } from '../../design/Icon';
import { errorMessage } from '../../shared/copy';
import { assistantName } from '../../shared/assistant';
import { cardRead, defaultSelection, pendingItems, statusWord } from './chatModel';
import { chatCopy } from './copy';
import { EmailProposal } from './EmailProposal';

const GLYPH: Record<CardItem['status'], IconName> = {
  pending: 'waiting',
  running: 'running',
  done: 'check',
  failed: 'attention',
  declined: 'close',
  expired: 'history',
};

export interface CardProps {
  items: CardItem[];
  /** Sends the decision; rejects with the hub's error. */
  onDecide: (decision: Decision, items: Chosen[]) => Promise<unknown>;
  /** Under the buttons: where the result goes, for another chat's actions. */
  note?: string;
  title?: string;
}

export function ProposalCard({ items, onDecide, note, title }: CardProps) {
  // An email to send is approved on its own (EmailProposal): never ticked, never in Accept all,
  // and one this app can't draw is only ever declined.
  const plain = items.filter((item) => !isEmailItem(item));
  const waiting = pendingItems(items).length;
  const pending = pendingItems(plain);
  const read = cardRead(plain);
  const warning = cardRead(items);
  const pendingKey = pending.map((i) => `${i.number}:${i.rev}`).join(',');
  const [selected, setSelected] = useState<Set<number>>(() => defaultSelection(plain));
  const [busy, setBusy] = useState<Decision | 'all' | 'declineAll' | null>(null);
  // The approval waiting for its second click after a hostile read.
  const [confirm, setConfirm] = useState<'all' | 'selected' | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const headingId = useId();
  const seen = useRef(pendingKey);

  useEffect(() => {
    if (seen.current === pendingKey) return;
    seen.current = pendingKey;
    // The list changed under the card (a 409, an expiry): keep only what still waits.
    setSelected((current) => new Set(pending.filter((i) => current.has(i.number)).map((i) => i.number)));
    setConfirm(null);
  }, [pendingKey, pending]);

  const chosen = useMemo(() => pending.filter((i) => selected.has(i.number)), [pending, selected]);

  async function run(decision: Decision, which: CardItem[], label: Decision | 'all' | 'declineAll') {
    if (!which.length || busy) return;
    setBusy(label);
    setProblem(null);
    try {
      await onDecide(
        decision,
        which.map((i) => ({ number: i.number, rev: i.rev })),
      );
      setConfirm(null);
    } catch (error) {
      if (isHubError(error, 'proposal_changed')) setProblem(chatCopy.card.changed);
      else if (isHubError(error, 'busy')) setProblem(chatCopy.card.busy(assistantName()));
      else if (isHubError(error)) setProblem(errorMessage(error));
      else setProblem(chatCopy.composer.failed);
    } finally {
      setBusy(null);
    }
  }

  function approveAll() {
    if (read === 'hostile' && confirm !== 'all') {
      setConfirm('all');
      return;
    }
    void run('approve', pending, 'all');
  }

  function approveSelected() {
    if (!chosen.length) return;
    if (read === 'hostile' && confirm !== 'selected') {
      setConfirm('selected');
      return;
    }
    void run('approve', chosen, 'approve');
  }

  function onKeyDown(event: KeyboardEvent<HTMLElement>) {
    if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) {
      event.preventDefault();
      approveSelected();
    }
  }

  const toggle = (number: number) => {
    // What a second click would confirm changed: ask again.
    if (confirm === 'selected') setConfirm(null);
    setSelected((current) => {
      const next = new Set(current);
      if (next.has(number)) next.delete(number);
      else next.add(number);
      return next;
    });
  };

  return (
    <section
      className={`proposal-card proposal-card--${warning}`}
      aria-labelledby={headingId}
      onKeyDown={onKeyDown}
      data-pending={waiting}
    >
      <header className="proposal-card__head">
        <span className="proposal-card__glyph" aria-hidden="true">
          <Icon name={waiting ? 'waiting' : 'check'} size={16} />
        </span>
        <h2 id={headingId} className="proposal-card__title t-headline">
          {title ?? chatCopy.card.title(waiting)}
        </h2>
      </header>
      {waiting && warning !== 'none' ? (
        <p className={`proposal-card__warning proposal-card__warning--${warning}`} role="note">
          <Icon name="warning" size={15} />
          <span>{warning === 'hostile' ? chatCopy.card.hostile : chatCopy.card.others}</span>
        </p>
      ) : null}
      <ul className="proposal-card__items">
        {items.map((item) => {
          const email = emailOf(item);
          if (email) {
            return (
              <li key={item.number} className={`proposal-item proposal-item--email proposal-item--${item.status}`}>
                <EmailProposal item={item} email={email} onDecide={onDecide} />
              </li>
            );
          }
          if (isEmailItem(item)) {
            const open = item.status === 'pending';
            return (
              <li key={item.number} className={`proposal-item proposal-item--email proposal-item--${item.status}`}>
                <span className="proposal-item__status" aria-hidden="true">
                  <Icon name={GLYPH[item.status]} size={14} />
                </span>
                <div className="proposal-item__text">
                  <span className="proposal-item__number t-caption">{item.number}</span>
                  <span className="proposal-item__summary">{item.summary}</span>
                  {open ? (
                    <>
                      <span className="proposal-item__state t-footnote">{chatCopy.email.unshown}</span>
                      <button
                        type="button"
                        className="button button--plain email-proposal__decline"
                        onClick={() => void run('decline', [item], 'decline')}
                        disabled={busy !== null}
                      >
                        {chatCopy.email.dontSend}
                      </button>
                    </>
                  ) : (
                    <span className="proposal-item__state t-footnote">
                      {statusWord(item.status)}
                      {item.note ? ` · ${item.note}` : ''}
                    </span>
                  )}
                </div>
              </li>
            );
          }
          const id = `${headingId}-${item.number}`;
          const open = item.status === 'pending';
          return (
            <li key={item.number} className={`proposal-item proposal-item--${item.status}`}>
              {open ? (
                <input
                  id={id}
                  type="checkbox"
                  className="proposal-item__check"
                  checked={selected.has(item.number)}
                  onChange={() => toggle(item.number)}
                  disabled={busy !== null}
                />
              ) : (
                <span className="proposal-item__status" aria-hidden="true">
                  <Icon name={GLYPH[item.status]} size={14} />
                </span>
              )}
              <label htmlFor={open ? id : undefined} className="proposal-item__text">
                <span className="proposal-item__number t-caption">{item.number}</span>
                <span className="proposal-item__summary">{item.summary}</span>
                {open ? null : (
                  <span className="proposal-item__state t-footnote">
                    {statusWord(item.status)}
                    {item.note ? ` · ${item.note}` : ''}
                  </span>
                )}
              </label>
            </li>
          );
        })}
      </ul>
      {pending.length && read === 'hostile' ? (
        // After a hostile read, refusing is the easy path (#173, U39): "Tout refuser" is the
        // one solid button, "Refuser la sélection" is there once something is ticked, and
        // each approval stays possible, plain, behind a second click (the iPhone's
        // confirmation).
        <div className="proposal-card__actions">
          <button
            type="button"
            className="button button--primary"
            onClick={() => void run('decline', pending, 'declineAll')}
            disabled={busy !== null}
          >
            {busy === 'declineAll' ? <Icon name="running" size={14} /> : null}
            {chatCopy.card.declineAll}
          </button>
          {chosen.length ? (
            <button
              type="button"
              className="button"
              onClick={() => void run('decline', chosen, 'decline')}
              disabled={busy !== null}
            >
              {chatCopy.card.decline}
            </button>
          ) : null}
          <button
            type="button"
            className={`button button--plain${confirm === 'selected' ? ' button--confirm' : ''}`}
            onClick={approveSelected}
            disabled={!chosen.length || busy !== null}
            aria-keyshortcuts="Control+Enter Meta+Enter"
          >
            {busy === 'approve' ? <Icon name="running" size={14} /> : null}
            {confirm === 'selected' ? chatCopy.card.confirmSelected(chosen.length) : chatCopy.card.approveSelected(chosen.length)}
          </button>
          <button
            type="button"
            className={`button button--plain proposal-card__approve-all${confirm === 'all' ? ' button--confirm' : ''}`}
            onClick={approveAll}
            disabled={busy !== null}
          >
            {busy === 'all' ? <Icon name="running" size={14} /> : null}
            {confirm === 'all' ? chatCopy.card.confirmAll : chatCopy.card.approveAll}
          </button>
        </div>
      ) : pending.length ? (
        <div className="proposal-card__actions">
          <button
            type="button"
            className="button button--primary"
            onClick={() => void run('approve', chosen, 'approve')}
            disabled={!chosen.length || busy !== null}
            aria-keyshortcuts="Control+Enter Meta+Enter"
          >
            {busy === 'approve' ? <Icon name="running" size={14} /> : null}
            {chatCopy.card.approveSelected(chosen.length)}
          </button>
          <button
            type="button"
            className="button"
            onClick={approveAll}
            disabled={busy !== null}
          >
            {busy === 'all' ? <Icon name="running" size={14} /> : null}
            {chatCopy.card.approveAll}
          </button>
          <button
            type="button"
            className="button button--plain proposal-card__decline"
            onClick={() => void run('decline', chosen, 'decline')}
            disabled={!chosen.length || busy !== null}
          >
            {chatCopy.card.decline}
          </button>
        </div>
      ) : null}
      {pending.length ? <p className="proposal-card__hint t-caption">{note ?? chatCopy.card.shortcut}</p> : null}
      {problem ? (
        <p className="proposal-card__problem t-footnote" role="alert">
          {problem}
        </p>
      ) : null}
    </section>
  );
}
