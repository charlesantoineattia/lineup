/**
 * The grouped results of Recherche and the palette, as one listbox the field drives with the
 * keyboard (↑ ↓ move, Entrée opens): each group's header with its count, five rows, "Voir les
 * n résultats", and the Sessions group from the server with its snippets.
 */

import { useEffect, type ReactNode } from 'react';
import { isHubError } from '../../api/errors';
import type { SessionSearchResult } from '../../api/sessions';
import { SkeletonRow, SpaceMarker, StatusGlyph } from '../../design/components';
import { Icon } from '../../design/Icon';
import { commonCopy, errorMessage } from '../../shared/copy';
import { compactAge, parseInstant } from '../../shared/format';
import { transcriptPath } from '../sessions/links';
import { displayTitle, placeOf } from '../sessions/model';
import { Snippet } from '../sessions/SessionsList';
import { searchCopy } from './copy';
import { GROUP_LOOK, groupTitle, type Command, type Entry, type SearchGroup, type Section } from './engine';
import type { useSessionsGroup } from './useSearch';
import './search.css';

export type Row =
  | { type: 'header'; key: string; title: string; icon?: Parameters<typeof Icon>[0]['name']; color?: string; count?: number; action?: ReactNode }
  | { type: 'entry'; key: string; entry: Entry }
  | { type: 'session'; key: string; result: SessionSearchResult }
  | { type: 'more'; key: string; label: string; command: Command | { kind: 'expand'; group: SearchGroup } }
  | { type: 'skeleton'; key: string; seed: number }
  | { type: 'note'; key: string; text: string; retry?: () => void };

export type Option = Extract<Row, { type: 'entry' | 'session' | 'more' }>;

export function isOption(row: Row): row is Option {
  return row.type === 'entry' || row.type === 'session' || row.type === 'more';
}

export function sectionTitle(section: Section): string {
  switch (section.kind) {
    case 'inbox':
      return searchCopy.section.inbox;
    case 'recents':
      return searchCopy.section.recents;
    case 'itemActions':
      return searchCopy.section.itemActions;
    case 'fallback':
      return '';
    case 'group':
      return groupTitle(section.group!);
  }
}

/** Sections and the Sessions group as rows, the Sessions group where its order puts it. */
export function buildRows(
  sections: Section[],
  sessions: ReturnType<typeof useSessionsGroup> | null,
  options: { expanded?: ReadonlySet<SearchGroup>; inboxTitle?: string; query: string } = { query: '' },
): Row[] {
  const rows: Row[] = [];
  const pushSessions = () => {
    if (!sessions?.enabled) return;
    const look = GROUP_LOOK.sessions;
    if (sessions.loading) {
      rows.push({ type: 'header', key: 'h:sessions', title: groupTitle('sessions'), icon: look.icon, color: look.color });
      for (let i = 0; i < 3; i += 1) rows.push({ type: 'skeleton', key: `sk:${i}`, seed: i + 2 });
      return;
    }
    if (sessions.error) {
      rows.push({ type: 'header', key: 'h:sessions', title: groupTitle('sessions'), icon: look.icon, color: look.color });
      const offline = isHubError(sessions.error, 'offline');
      rows.push({
        type: 'note',
        key: 'sessions-error',
        text: offline ? searchCopy.sessionsOffline : isHubError(sessions.error) ? errorMessage(sessions.error) : commonCopy.error.unknown,
        retry: offline ? undefined : sessions.retry,
      });
      return;
    }
    const data = sessions.data;
    if (!data || data.results.length === 0) return;
    rows.push({ type: 'header', key: 'h:sessions', title: groupTitle('sessions'), icon: look.icon, color: look.color, count: data.total_sessions });
    for (const result of data.results.slice(0, 5)) rows.push({ type: 'session', key: `session:${result.session.id}`, result });
    if (data.total_sessions > 5) {
      rows.push({ type: 'more', key: 'more:sessions', label: searchCopy.seeAll(data.total_sessions), command: { kind: 'sessions', q: data.q } });
    }
  };
  let sessionsShown = false;
  for (const section of sections) {
    if (section.kind === 'fallback') {
      if (!sessionsShown) {
        pushSessions();
        sessionsShown = true;
      }
      continue;
    }
    if (section.kind === 'group' && section.group === 'sessions') {
      // The server's full-text group answers for sessions; the cached titles only when it cannot.
      if (sessions?.enabled && !sessions.error) {
        pushSessions();
        sessionsShown = true;
        continue;
      }
    }
    const group = section.group;
    const look = group ? GROUP_LOOK[group] : undefined;
    const title = section.kind === 'inbox' && options.inboxTitle ? options.inboxTitle : sectionTitle(section);
    rows.push({
      type: 'header',
      key: `h:${section.kind}:${group ?? ''}`,
      title,
      icon: look?.icon ?? (section.kind === 'inbox' ? 'today' : undefined),
      color: look?.color,
      count: section.kind === 'group' && group !== 'actions' ? section.total : undefined,
    });
    const expanded = group !== undefined && options.expanded?.has(group);
    for (const entry of section.entries) rows.push({ type: 'entry', key: `${section.kind}:${entry.id}`, entry });
    if (group && group !== 'actions' && section.total > section.entries.length && !expanded) {
      rows.push({ type: 'more', key: `more:${group}`, label: searchCopy.seeAll(section.total), command: { kind: 'expand', group } });
    }
  }
  if (!sessionsShown) pushSessions();
  for (const section of sections) {
    if (section.kind !== 'fallback') continue;
    for (const entry of section.entries) rows.push({ type: 'entry', key: `fallback:${entry.id}`, entry });
  }
  return rows;
}

function EntryRow({ entry, showsSpace, now }: { entry: Entry; showsSpace: boolean; now: Date }) {
  const look = GROUP_LOOK[entry.group];
  const lead = entry.status ? (
    <StatusGlyph status={entry.status} />
  ) : (
    <span className="row__symbol" style={{ color: look.color }}>
      <Icon name={entry.icon ?? look.icon} size={16} />
    </span>
  );
  return (
    <>
      <span className="row__lead">{lead}</span>
      <span className="row__main">
        <span className="row__title-line">
          {entry.unread ? <span className="row__unread" aria-hidden="true" /> : null}
          <span className={`row__title${entry.unread ? ' row__title--unread' : ''}`} lang={entry.english ? 'en' : undefined}>
            {entry.title}
          </span>
        </span>
        {entry.ref || entry.context.length > 0 ? (
          <span className="row__context">
            {[entry.ref ? { text: entry.ref, mono: true } : null, ...entry.context.map((text) => ({ text, mono: false }))]
              .filter((part): part is { text: string; mono: boolean } => part !== null)
              .map((part, index) => (
                <span key={index} className="row__part">
                  {index > 0 ? (
                    <span className="row__sep" aria-hidden="true">
                      ·
                    </span>
                  ) : null}
                  <span className={part.mono ? 't-mono' : undefined}>{part.text}</span>
                </span>
              ))}
          </span>
        ) : null}
      </span>
      <span className="row__meta">
        {entry.date ? <span className="row__trailing t-caption">{compactAge(entry.date, now)}</span> : null}
        {showsSpace && entry.space && entry.item ? <SpaceMarker space={entry.space} /> : null}
      </span>
    </>
  );
}

function SessionResultRow({ result, showsSpace, now }: { result: SessionSearchResult; showsSpace: boolean; now: Date }) {
  const session = result.session;
  const at = parseInstant(session.last_at);
  const place = placeOf(session);
  const parts = [place ? { text: place, mono: true } : null, { text: session.machine, mono: false }];
  if (result.hits.length > 1) parts.push({ text: searchCopy.hits(result.hits.length), mono: false });
  const hit = result.hits[0];
  return (
    <>
      <span className="row__lead">
        <span className="row__symbol" style={{ color: GROUP_LOOK.sessions.color }}>
          <Icon name="sessions" size={16} />
        </span>
      </span>
      <span className="row__main">
        <span className="row__title-line">
          <span className="row__title">{displayTitle(session) ?? searchCopy.untitled}</span>
        </span>
        <span className="row__context">
          {parts
            .filter((part): part is { text: string; mono: boolean } => part !== null)
            .map((part, index) => (
              <span key={index} className="row__part">
                {index > 0 ? (
                  <span className="row__sep" aria-hidden="true">
                    ·
                  </span>
                ) : null}
                <span className={part.mono ? 't-mono' : undefined}>{part.text}</span>
              </span>
            ))}
        </span>
        {hit ? (
          <span className="search-snippet" data-hub-content>
            <Snippet text={hit.snippet} />
          </span>
        ) : null}
      </span>
      <span className="row__meta">
        {at ? <span className="row__trailing t-caption">{compactAge(at, now)}</span> : null}
        {showsSpace ? <SpaceMarker space={session.space} /> : null}
      </span>
    </>
  );
}

/** The command a session hit runs: its transcript, at the first hit. */
export function sessionCommand(result: SessionSearchResult): Command {
  const hit = result.hits[0];
  return { kind: 'open', to: transcriptPath(result.session.id, { message: hit?.index ?? null, agent: hit?.stream ?? null }) };
}

export function ResultsList({
  id,
  rows,
  active,
  onActive,
  onChoose,
  showsSpace,
  now,
  label,
}: {
  id: string;
  rows: Row[];
  active: number;
  onActive: (index: number) => void;
  onChoose: (row: Option) => void;
  showsSpace: boolean;
  now: Date;
  label: string;
}) {
  let optionIndex = -1;
  useEffect(() => {
    document.getElementById(`${id}-option-${active}`)?.scrollIntoView?.({ block: 'nearest' });
  }, [id, active]);
  return (
    <div className="search-results" id={id} role="listbox" aria-label={label}>
      {rows.map((row) => {
        if (row.type === 'header') {
          return (
            <div key={row.key} className="search-results__header" role="presentation">
              {row.icon ? (
                <span style={{ color: row.color ?? 'var(--label-secondary)' }}>
                  <Icon name={row.icon} size={12} />
                </span>
              ) : null}
              <span className="t-section-header">{row.title}</span>
              {row.count !== undefined ? <span className="search-results__count">{row.count}</span> : null}
              {row.action}
            </div>
          );
        }
        if (row.type === 'skeleton') {
          return (
            <ul key={row.key} aria-hidden="true">
              <SkeletonRow seed={row.seed} />
            </ul>
          );
        }
        if (row.type === 'note') {
          return (
            <div key={row.key} className="search-results__note t-subheadline" role="presentation">
              <Icon name="warning" size={13} />
              <span>{row.text}</span>
              {row.retry ? (
                <button type="button" className="button button--plain" onClick={row.retry}>
                  {commonCopy.retry}
                </button>
              ) : null}
            </div>
          );
        }
        optionIndex += 1;
        const index = optionIndex;
        const selected = index === active;
        return (
          <div
            key={row.key}
            id={`${id}-option-${index}`}
            role="option"
            aria-selected={selected}
            className={`row__link search-option${selected ? ' is-active' : ''}${row.type === 'more' ? ' search-option--more' : ''}`}
            onMouseMove={() => {
              if (!selected) onActive(index);
            }}
            onClick={() => onChoose(row)}
          >
            {row.type === 'entry' ? (
              <EntryRow entry={row.entry} showsSpace={showsSpace} now={now} />
            ) : row.type === 'session' ? (
              <SessionResultRow result={row.result} showsSpace={showsSpace} now={now} />
            ) : (
              <>
                <span className="row__lead" />
                <span className="row__main">
                  <span className="row__title search-option__more">{row.label}</span>
                </span>
                <span className="row__meta">
                  <Icon name="chevronRight" size={12} />
                </span>
              </>
            )}
          </div>
        );
      })}
    </div>
  );
}
