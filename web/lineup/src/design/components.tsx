/**
 * The shared components of DESIGN §12.4 that every screen uses: `ItemRow`, `StatusGlyph`,
 * `SpaceMarker`, `ScopePicker`, `FreshnessChip`, `Banner`, `EmptyState`, `SkeletonRow`,
 * `ListSection`, `ListDetail`. Styles in `components.css`.
 */

import type { KeyboardEvent, ReactNode } from 'react';
import { Link, useNavigate } from 'react-router';
import type { Scope, Space } from '../api/types';
import { useCameFrom } from '../shared/cameFrom';
import { commonCopy } from '../shared/copy';
import { chipText, detailText, level, type Freshness } from '../shared/freshness';
import { Icon, type IconName } from './Icon';

// --- Status -------------------------------------------------------------------------------

/** DESIGN §4.2. */
export type ItemStatus = 'attention' | 'waiting' | 'running' | 'ready' | 'acknowledged' | 'quiet' | 'parked';

export function statusWord(status: ItemStatus): string {
  return commonCopy.status[status];
}

/** The status colour family of a state: what tints its glyph and its context words. */
export function statusTone(status: ItemStatus): 'attention' | 'pending' | 'ok' | 'quiet' {
  switch (status) {
    case 'attention':
      return 'attention';
    case 'waiting':
    case 'running':
      return 'pending';
    case 'ready':
      return 'ok';
    default:
      return 'quiet';
  }
}

export function StatusGlyph({ status, asLastSeen = false }: { status: ItemStatus; asLastSeen?: boolean }) {
  const label = asLastSeen ? `${statusWord(status)}, ${commonCopy.status.asLastSeen}` : statusWord(status);
  return (
    <span className={`glyph glyph--${statusTone(status)}${asLastSeen ? ' glyph--last-seen' : ''}`}>
      <Icon name={status} size={16} outline={asLastSeen} label={label} />
    </span>
  );
}

/** A 6 px square (Pro) or circle (Perso), shown in the Tout scope (DESIGN §2.2). */
export function SpaceMarker({ space }: { space: Space }) {
  const name = space === 'pro' ? commonCopy.space.pro : commonCopy.space.perso;
  return <span className={`space-marker space-marker--${space}`} role="img" aria-label={name} title={name} />;
}

// --- ItemRow -------------------------------------------------------------------------------

export interface ContextPart {
  text: string;
  /** A ref (repo, `#412`, branch): monospaced. */
  mono?: boolean;
  /** Coloured as a state's words; quiet parts stay secondary. */
  tone?: 'attention' | 'pending' | 'ok';
}

export interface ItemRowProps {
  title: string;
  /** Where the row leads (a path of `app/links.ts`); a row without one is not a link. */
  to?: string | null;
  /** Router state the link carries (the space of a reminder, for the sidebar). */
  linkState?: unknown;
  status?: ItemStatus;
  asLastSeen?: boolean;
  /** A domain symbol in place of the status glyph. */
  symbol?: { icon: IconName; color: string };
  context?: ContextPart[];
  trailing?: ReactNode;
  space?: Space | null;
  unread?: boolean;
  unreadFeminine?: boolean;
  capsules?: string[];
  /** The language of the title when it is not French (PR titles are English). */
  titleLang?: string;
  selected?: boolean;
  /** Placed after the link, so a click on it never follows the row (a camera button). */
  accessory?: ReactNode;
  /** Shown under the context line (gauges). */
  children?: ReactNode;
}

/**
 * One row of the grammar of DESIGN §4.1: glyph, title (semibold when unread, with the tint
 * dot), "context · what it waits for", age, space marker, capsules. Rows carry
 * `data-list-row`, which the shell's J/K keys move between.
 */
export function ItemRow(props: ItemRowProps) {
  const {
    title,
    to,
    linkState,
    status,
    asLastSeen,
    symbol,
    context = [],
    trailing,
    space,
    unread,
    unreadFeminine,
    capsules = [],
    titleLang,
    selected,
    accessory,
    children,
  } = props;

  const body = (
    <>
      <span className="row__lead">
        {symbol ? (
          <span className="row__symbol" style={{ color: symbol.color }}>
            <Icon name={symbol.icon} size={16} />
          </span>
        ) : status ? (
          <StatusGlyph status={status} asLastSeen={asLastSeen ?? false} />
        ) : null}
      </span>
      <span className="row__main">
        <span className="row__title-line">
          {unread ? (
            <span className="row__unread" role="img" aria-label={unreadFeminine ? commonCopy.unreadFeminine : commonCopy.unread} />
          ) : null}
          <span className={`row__title${unread ? ' row__title--unread' : ''}`} lang={titleLang}>
            {title}
          </span>
        </span>
        {context.length > 0 || capsules.length > 0 ? (
          <span className="row__context">
            {context.map((part, index) => (
              <span key={index} className="row__part">
                {index > 0 ? (
                  <span className="row__sep" aria-hidden="true">
                    ·
                  </span>
                ) : null}
                <span
                  className={[part.mono ? 't-mono' : '', part.tone ? `tone-text--${part.tone}` : '']
                    .filter(Boolean)
                    .join(' ')}
                >
                  {part.text}
                </span>
              </span>
            ))}
            {capsules.map((capsule) => (
              <span key={capsule} className="capsule">
                {capsule}
              </span>
            ))}
          </span>
        ) : null}
        {children}
      </span>
      <span className="row__meta">
        {trailing !== undefined && trailing !== null ? <span className="row__trailing t-caption">{trailing}</span> : null}
        {space ? <SpaceMarker space={space} /> : null}
      </span>
    </>
  );

  const className = `row__link${selected ? ' is-selected' : ''}`;
  return (
    <li className="row">
      {to ? (
        <Link to={to} state={linkState} className={className} data-list-row aria-current={selected ? 'true' : undefined}>
          {body}
        </Link>
      ) : (
        <div className={className} data-list-row tabIndex={-1}>
          {body}
        </div>
      )}
      {accessory ? <span className="row__accessory">{accessory}</span> : null}
    </li>
  );
}

/** A list section with its uppercase header (DESIGN §12.2), and a button at its end if any. */
export function ListSection({
  title,
  children,
  id,
  footer,
  action,
}: {
  title?: string;
  children: ReactNode;
  id?: string;
  footer?: ReactNode;
  /** A plain button at the end of the header (« Tout marquer lu »). */
  action?: { label: string; onClick: () => void };
}) {
  const headingId = id ? `${id}-title` : undefined;
  const heading = title ? (
    <h2 className="list-section__title t-section-header" id={headingId}>
      {title}
    </h2>
  ) : null;
  return (
    <section className="list-section" aria-labelledby={headingId} id={id}>
      {heading && action ? (
        <div className="list-section__header">
          {heading}
          <button type="button" className="button button--plain list-section__action" onClick={action.onClick}>
            {action.label}
          </button>
        </div>
      ) : (
        heading
      )}
      <ul className="list-section__rows">{children}</ul>
      {footer}
    </section>
  );
}

export function SkeletonRow({ seed = 0 }: { seed?: number }) {
  const width = 45 + ((seed * 37) % 40);
  return (
    <li className="row row--skeleton" aria-hidden="true">
      <span className="row__link">
        <span className="row__lead">
          <span className="skeleton skeleton--dot" />
        </span>
        <span className="row__main">
          <span className="skeleton skeleton--line" style={{ width: `${width}%` }} />
          <span className="skeleton skeleton--line skeleton--short" style={{ width: `${width / 2}%` }} />
        </span>
      </span>
    </li>
  );
}

// --- Scope ---------------------------------------------------------------------------------

export interface ScopePickerProps {
  value: Scope;
  onChange: (scope: Scope) => void;
  /** The "À traiter" count hidden by the scope, per space: shows the cross-space dot. */
  hidden?: Partial<Record<Space, number>>;
  /** The spaces the hub serves something of; a space left out has no choice. */
  spaces?: readonly Space[];
}

const SPACES: Space[] = ['pro', 'perso'];

/** "Tout | Pro | Perso", a segmented control (DESIGN §2.2). Arrow keys move the choice. */
export function ScopePicker({ value, onChange, hidden = {}, spaces = SPACES }: ScopePickerProps) {
  const scopes: Scope[] = ['all', ...SPACES.filter((space) => spaces.includes(space))];
  const onKey = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
    event.preventDefault();
    const index = Math.max(scopes.indexOf(value), 0);
    const next = scopes[(index + (event.key === 'ArrowRight' ? 1 : scopes.length - 1)) % scopes.length]!;
    onChange(next);
    event.currentTarget.querySelector<HTMLButtonElement>(`[data-scope="${next}"]`)?.focus();
  };
  return (
    <div className="segmented" role="radiogroup" aria-label={commonCopy.scope.label} onKeyDown={onKey}>
      {scopes.map((scope) => {
        const name = commonCopy.scope[scope];
        const count = scope === 'all' ? 0 : (hidden[scope] ?? 0);
        const checked = scope === value;
        return (
          <button
            key={scope}
            type="button"
            role="radio"
            aria-checked={checked}
            tabIndex={checked ? 0 : -1}
            data-scope={scope}
            className={`segmented__item${checked ? ' is-checked' : ''}`}
            onClick={() => onChange(scope)}
            aria-label={count > 0 ? commonCopy.scope.hiddenAttention(count, name) : name}
          >
            {name}
            {count > 0 ? <span className="segmented__dot" aria-hidden="true" /> : null}
          </button>
        );
      })}
    </div>
  );
}

// --- Freshness, banners, empty states ------------------------------------------------------

export function FreshnessChip({ freshness, now }: { freshness: Freshness; now?: Date }) {
  const state = level(freshness, now);
  const amber = state !== 'fresh';
  const adoNote = freshness.source === 'ado' ? `\n${commonCopy.freshness.adoNote}` : '';
  return (
    <span
      className={`chip${amber ? ' chip--amber' : ''}`}
      title={`${detailText(freshness, now)}${adoNote}`}
      data-source={freshness.source}
    >
      {amber ? <Icon name="warning" size={12} /> : null}
      {chipText(freshness, now)}
    </span>
  );
}

/** The yellow "La veille des PR a rencontré une erreur" chip, with every error in its title. */
export function ErrorChip({ errors }: { errors: string[] }) {
  return (
    <span className="chip chip--amber" title={errors.join('\n')}>
      <Icon name="warning" size={12} />
      {commonCopy.freshness.errors}
    </span>
  );
}

export function Banner({
  tone = 'neutral',
  icon,
  children,
  action,
}: {
  tone?: 'neutral' | 'amber' | 'red';
  icon?: IconName;
  children: ReactNode;
  action?: { label: string; onClick: () => void };
}) {
  return (
    <div className={`banner banner--${tone}`} role="status">
      {icon ? <Icon name={icon} size={16} /> : null}
      <span className="banner__text">{children}</span>
      {action ? (
        <button type="button" className="button button--plain" onClick={action.onClick}>
          {action.label}
        </button>
      ) : null}
    </div>
  );
}

/** One sentence, secondary, top-aligned, at most one action (DESIGN §10). */
export function EmptyState({ children, action }: { children: ReactNode; action?: { label: string; onClick: () => void } }) {
  return (
    <div className="empty-state">
      <p>{children}</p>
      {action ? (
        <button type="button" className="button button--plain" onClick={action.onClick}>
          {action.label}
        </button>
      ) : null}
    </div>
  );
}

// --- Layout --------------------------------------------------------------------------------

/**
 * The list and detail panes of the Mac layout (DESIGN §3.3). Side by side in a wide window;
 * in a narrow one, a single pane: the detail when something is selected (with a back link
 * to the list), else the list.
 */
export function ListDetail({
  list,
  detail,
  hasSelection,
  backTo,
  backLabel,
}: {
  list: ReactNode;
  detail: ReactNode;
  hasSelection: boolean;
  backTo: string;
  backLabel: string;
}) {
  // Back goes where the item was opened from (Aujourd'hui, a hub, another place's item), else
  // to the list. From another item of this same place it goes to the list, named as such: the
  // link always says where it leads, and "‹ Pull requests" never lands on the PR before.
  const came = useCameFrom();
  const cameFrom = came && (!came.samePlace || came.to === backTo) ? { ...came, label: came.samePlace ? backLabel : came.label } : null;
  const navigate = useNavigate();
  return (
    <div className={`list-detail${hasSelection ? ' has-selection' : ''}`}>
      <div className="list-detail__list" aria-label={backLabel}>
        {list}
      </div>
      <div className="list-detail__detail">
        {hasSelection ? (
          <Link
            to={cameFrom?.to ?? backTo}
            className="list-detail__back button button--plain"
            onClick={(event) => {
              if (!cameFrom || event.metaKey || event.ctrlKey || event.shiftKey) return;
              event.preventDefault();
              void navigate(-1);
            }}
          >
            <Icon name="back" size={14} />
            {cameFrom?.label ?? backLabel}
          </Link>
        ) : null}
        {detail}
      </div>
    </div>
  );
}
