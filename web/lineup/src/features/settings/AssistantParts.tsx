/**
 * What the three screens of Réglages › <assistant> share: the page with its way back, a failure in
 * words, a switch and a number picker in the grouped form's rows.
 */

import { useId, type ReactNode } from 'react';
import { Link, useLocation } from 'react-router';
import type { BackState } from '../chat/AssistantCard';
import { isHubError } from '../../api/errors';
import { paths } from '../../app/links';
import { Icon } from '../../design/Icon';
import { commonCopy, errorMessage } from '../../shared/copy';
import { locale } from '../../shared/i18n';
import { assistantCopy as copy } from './copy';
import '../../design/dialog.css';
import './settings.css';

export function AssistantPage({ title, children }: { title: string; children: ReactNode }) {
  const titleId = useId();
  // Opened from the assistant's card, the way back leads to the card rather than to Réglages.
  const back = (useLocation().state as Partial<BackState> | null)?.back ?? { to: paths.settings(), label: copy.back };
  return (
    <section className="settings assistant" aria-labelledby={titleId}>
      <Link className="button button--plain settings__back" to={back.to}>
        <Icon name="back" size={14} />
        {back.label}
      </Link>
      <h1 className="t-large-title" id={titleId}>
        {title}
      </h1>
      {children}
    </section>
  );
}

/**
 * A failed call in words: the feature off on the hub (`404`, `503 disabled`), a refusal the
 * hub words itself (`409 closed`, `409 too_many`, `503 storage`), else DESIGN §10's sentence.
 * The hub's own `detail` is English, for developers, so a `422` gets a short sentence too.
 */
export function assistantErrorText(error: unknown, off: string): string {
  if (!isHubError(error)) return commonCopy.error.unknown;
  const raw = error.body?.code;
  if (raw === 'closed') return copy.error.closed;
  if (raw === 'too_many') return copy.error.tooMany;
  if (raw === 'storage') return copy.error.storage;
  if (error.code === 'not_found' || error.code === 'disabled') return off;
  if (error.code === 'invalid') return copy.error.invalid;
  return errorMessage(error);
}

export function AssistantProblem({ text, onRetry }: { text: string; onRetry?: () => void }) {
  return (
    <div className="assistant__problem" role="alert">
      <Icon name="attention" size={14} />
      <span>{text}</span>
      {onRetry ? (
        <button type="button" className="button button--plain" onClick={onRetry}>
          {commonCopy.retry}
        </button>
      ) : null}
    </div>
  );
}

export function SwitchRow({ label, checked, onChange }: { label: string; checked: boolean; onChange: (on: boolean) => void }) {
  const id = useId();
  return (
    <div className="form-row form-toggle">
      <label htmlFor={id}>{label}</label>
      <input id={id} type="checkbox" role="switch" checked={checked} onChange={(event) => onChange(event.target.checked)} />
    </div>
  );
}

export function NumberRow({
  label,
  value,
  min,
  max,
  format,
  onChange,
}: {
  label: string;
  value: number;
  min: number;
  max: number;
  format: (n: number) => string;
  onChange: (n: number) => void;
}) {
  const id = useId();
  const choices = Array.from({ length: max - min + 1 }, (_, index) => min + index);
  return (
    <div className="form-row">
      <label htmlFor={id}>{label}</label>
      <select id={id} className="assistant__select" value={value} onChange={(event) => onChange(Number(event.target.value))}>
        {choices.map((n) => (
          <option key={n} value={n}>
            {format(n)}
          </option>
        ))}
      </select>
    </div>
  );
}

export function FormSection({ title, footer, children }: { title?: string; footer?: string; children: ReactNode }) {
  const titleId = useId();
  return (
    <section className="form-section" aria-labelledby={title ? titleId : undefined}>
      {title ? (
        <h2 className="form-section-title t-section-header" id={titleId}>
          {title}
        </h2>
      ) : null}
      <div className="form-card">{children}</div>
      {footer ? <p className="form-footnote t-footnote t-secondary">{footer}</p> : null}
    </section>
  );
}

/** "dim. 29 nov." / "Sun 29 Nov" for a local `YYYY-MM-DD`. */
export function shortDay(day: string): string {
  const [y, m, d] = day.split('-').map(Number);
  return new Intl.DateTimeFormat(locale(), { weekday: 'short', day: 'numeric', month: 'short' }).format(new Date(y!, m! - 1, d!));
}

/** "classer un mail…" → "Classer un mail…": a sentence of the hub's as a row title. */
export function sentenceCased(text: string): string {
  return text.charAt(0).toUpperCase() + text.slice(1);
}
