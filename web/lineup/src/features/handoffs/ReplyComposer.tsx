/**
 * "Répondre…" under a run that waits for an answer or failed (DESIGN §6.6). Sending adds the
 * reply to the note; the hub cannot sign it, so the run starts again only once a trusted
 * computer signs and answers it (docs/hub-api.md §6.2). Ctrl+Entrée sends; the draft is kept
 * per note while the window stays open.
 */

import { useQueryClient } from '@tanstack/react-query';
import { useId, useRef, useState, type KeyboardEvent } from 'react';
import { newIdempotencyKey } from '../../api/client';
import { isHubError } from '../../api/errors';
import { replyToHandoff, type Handoff } from '../../api/handoffs';
import { hub } from '../../api/hub';
import { Icon } from '../../design/Icon';
import { number } from '../../shared/format';
import { useToast } from '../../shared/toast';
import { handoffsCopy as copy } from './copy';
import { machineName, machineOf } from './handoffsModel';
import { putHandoff, writeFailure } from './useHandoffs';

export const REPLY_LIMIT = 6000;
const drafts = new Map<string, string>();

export function ReplyComposer({
  handoff,
  readOnly,
  inputRef,
}: {
  handoff: Handoff;
  readOnly: boolean;
  inputRef?: React.RefObject<HTMLTextAreaElement | null>;
}) {
  const queryClient = useQueryClient();
  const toast = useToast();
  const [text, setText] = useState(() => drafts.get(handoff.id) ?? '');
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const key = useRef(newIdempotencyKey());
  const hintId = useId();
  const trimmed = text.trim();
  const multiline = trimmed.includes('\n');

  const change = (value: string) => {
    const next = value.slice(0, REPLY_LIMIT);
    setText(next);
    drafts.set(handoff.id, next);
    key.current = newIdempotencyKey();
  };

  const send = async () => {
    if (!trimmed || sending || readOnly) return;
    setSending(true);
    setError(null);
    try {
      const { handoff: next } = await replyToHandoff(hub, handoff.id, trimmed, key.current);
      putHandoff(queryClient, handoff.id, next);
      drafts.delete(handoff.id);
      setText('');
      key.current = newIdempotencyKey();
      toast.show({ text: copy.toast.replied });
    } catch (caught) {
      if (!isHubError(caught)) throw caught;
      setError(writeFailure(caught, 0));
    } finally {
      setSending(false);
    }
  };

  const onKey = (event: KeyboardEvent<HTMLTextAreaElement>) => {
    if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) {
      event.preventDefault();
      void send();
    }
  };

  return (
    <section className="reply-composer" aria-label={copy.action.reply}>
      {error ? (
        <p className="field__error form-problem" role="alert">
          <Icon name="attention" size={13} />
          {error}
        </p>
      ) : null}
      <div className="reply-composer__row">
        <textarea
          ref={inputRef}
          className="reply-composer__input"
          rows={2}
          value={text}
          placeholder={copy.reply.placeholder}
          aria-label={copy.reply.label(machineName(machineOf(handoff)))}
          aria-describedby={hintId}
          disabled={sending || readOnly}
          onChange={(event) => change(event.target.value)}
          onKeyDown={onKey}
        />
        <button
          type="button"
          className="button button--primary reply-composer__send"
          aria-label={copy.reply.send}
          title={`${copy.reply.send} (${copy.reply.sendKey})`}
          disabled={!trimmed || sending || readOnly}
          onClick={() => void send()}
        >
          <Icon name={sending ? 'refresh' : 'paperplane'} size={16} className={sending ? 'is-spinning-icon' : undefined} />
        </button>
      </div>
      <div className="reply-composer__foot">
        <p id={hintId} className="t-caption t-secondary">
          {multiline ? copy.reply.oneLine : copy.reply.footnote}
        </p>
        {text.length >= REPLY_LIMIT * 0.9 ? (
          <span className={`form-counter${text.length >= REPLY_LIMIT ? ' form-counter--full' : ''}`}>
            {copy.form.counter(number(text.length), number(REPLY_LIMIT))}
          </span>
        ) : null}
      </div>
    </section>
  );
}
