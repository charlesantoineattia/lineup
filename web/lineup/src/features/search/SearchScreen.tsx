/**
 * Recherche (DESIGN §8), on the palette's engine: one field over everything, scope-aware.
 * Empty: recent searches, "Suggestions" (the top inbox rows), the recents, the quick filters
 * "PR", "Sessions", "Rappels", "Recettes". Typed: the groups in the design's order; local
 * types answer at once from the cache, sessions come from the server (250 ms after the last
 * key) and only their group shows skeleton rows. ↑ ↓ and Entrée work from the field.
 */

import { useMemo, useState, type KeyboardEvent } from 'react';
import { useSearchParams } from 'react-router';
import { EmptyState, SkeletonRow } from '../../design/components';
import { Icon } from '../../design/Icon';
import { commonCopy } from '../../shared/copy';
import { useNow, useOnline } from '../../shared/hooks';
import { useScope } from '../../shared/scope';
import { searchCopy } from './copy';
import {
  entriesIn,
  GROUP_LOOK,
  itemEntry,
  QUICK_FILTERS,
  recents as recentStore,
  sections,
  type SearchGroup,
  type Section,
} from './engine';
import { buildRows, isOption, ResultsList, sessionCommand, type Option, type Row } from './SearchResults';
import { asksSessions, useRunCommand, useSearchIndex, useSessionsGroup } from './useSearch';
import './search.css';

export function SearchScreen() {
  const [params, setParams] = useSearchParams();
  const { scope } = useScope();
  const now = useNow(60_000);
  const online = useOnline();
  const text = params.get('q') ?? '';
  const [filter, setFilter] = useState<SearchGroup | null>(null);
  const [expanded, setExpanded] = useState<ReadonlySet<SearchGroup>>(new Set());
  const [active, setActive] = useState(0);
  const [automationsFor, setAutomationsFor] = useState<string | null>(null);
  const [recentQueries, setRecentQueries] = useState(recentStore.queries);
  const index = useSearchIndex(true);
  const query = text.trim();
  const includeAutomations = automationsFor === query && query !== '';
  const sessions = useSessionsGroup(filter === null || filter === 'sessions' ? text : '', includeAutomations);
  const run = useRunCommand();

  const setText = (value: string) => {
    setParams(
      (previous) => {
        const next = new URLSearchParams(previous);
        if (value) next.set('q', value);
        else next.delete('q');
        return next;
      },
      { replace: true },
    );
    setActive(0);
    setExpanded(new Set());
  };

  const rows: Row[] = useMemo(() => {
    if (!query) {
      if (filter) {
        const entries = index.items
          .filter((item) => item.group === filter && (scope === 'all' || item.space === scope))
          .sort((a, b) => (b.date?.getTime() ?? 0) - (a.date?.getTime() ?? 0))
          .map((item) => itemEntry(item));
        return entries.length === 0 ? [] : buildRows([{ kind: 'group', group: filter, entries, total: entries.length }], null, { query });
      }
      const recentRows: Row[] = recentQueries.slice(0, 5).map((recent) => ({
        type: 'more',
        key: `recent:${recent}`,
        label: recent,
        command: { kind: 'sessions', q: recent },
      }));
      const head: Row[] =
        recentRows.length > 0
          ? [
              {
                type: 'header',
                key: 'h:recent-queries',
                title: searchCopy.section.recentQueries,
                action: (
                  <button
                    type="button"
                    className="button button--plain search-results__clear"
                    onClick={() => {
                      recentStore.clearQueries();
                      setRecentQueries([]);
                    }}
                  >
                    {searchCopy.recent.clear}
                  </button>
                ),
              },
              ...recentRows,
            ]
          : [];
      const found = sections('', { items: index.items, inbox: index.inbox, recents: recentStore.items(), scope });
      return [...head, ...buildRows(found, null, { query, inboxTitle: searchCopy.section.suggestions })];
    }
    let found: Section[] = sections(text, { items: index.items, inbox: index.inbox, recents: [], scope }).filter(
      (section) => section.kind !== 'fallback',
    );
    if (filter) found = found.filter((section) => section.kind === 'group' && section.group === filter);
    found = found.map((section) =>
      section.group && expanded.has(section.group) ? { ...section, entries: entriesIn(section.group, text, index.items, scope) } : section,
    );
    return buildRows(found, filter === null || filter === 'sessions' ? sessions : null, { expanded, query });
  }, [query, text, filter, index.items, index.inbox, scope, sessions, expanded, recentQueries]);

  const options = rows.filter(isOption);

  const choose = (option: Option) => {
    if (option.type === 'more') {
      if (option.command.kind === 'expand') {
        const group = option.command.group;
        setExpanded((set) => new Set([...set, group]));
        return;
      }
      if (option.key.startsWith('recent:')) {
        setText(option.label);
        return;
      }
      run(option.command, { query });
      return;
    }
    recentStore.searched(query);
    if (option.type === 'session') run(sessionCommand(option.result), { itemId: `session:${option.result.session.id}`, query });
    else run(option.entry.command, { itemId: option.entry.item?.id, query });
  };

  const onKey = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'ArrowDown') {
      event.preventDefault();
      setActive((i) => Math.min(i + 1, options.length - 1));
    } else if (event.key === 'ArrowUp') {
      event.preventDefault();
      setActive((i) => Math.max(i - 1, 0));
    } else if (event.key === 'Enter') {
      const option = options[active];
      if (option) {
        event.preventDefault();
        choose(option);
      } else {
        recentStore.searched(query);
        setRecentQueries(recentStore.queries());
      }
    } else if (event.key === 'Escape' && text) {
      event.preventDefault();
      setText('');
    }
  };

  const sessionsSettledEmpty = !sessions.enabled || (!sessions.loading && !sessions.error && (sessions.data?.results.length ?? 0) === 0);
  const nothing = query !== '' && options.length === 0 && sessionsSettledEmpty && !rows.some((row) => row.type === 'note');

  let body;
  if (!index.anyData && index.loading) {
    body = (
      <div aria-busy="true">
        <p className="search-results__header t-section-header">{commonCopy.preparing}</p>
        <ul>
          {Array.from({ length: 5 }, (_, i) => (
            <SkeletonRow key={i} seed={i} />
          ))}
        </ul>
      </div>
    );
  } else if (!index.anyData && !online && !query) {
    body = <EmptyState action={{ label: commonCopy.retry, onClick: () => window.location.reload() }}>{commonCopy.state.offlineEmpty}</EmptyState>;
  } else if (nothing) {
    body = filter ? (
      <EmptyState action={{ label: searchCopy.emptyEverywhere, onClick: () => setFilter(null) }}>
        {searchCopy.emptyFiltered(query, searchCopy.filter[filter as 'pullRequests'])}
      </EmptyState>
    ) : (
      <EmptyState
        action={
          includeAutomations || !asksSessions(query)
            ? undefined
            : { label: searchCopy.emptyAutomations, onClick: () => setAutomationsFor(query) }
        }
      >
        {searchCopy.empty(query)}
      </EmptyState>
    );
  } else if (!query && filter && rows.length === 0) {
    body = <EmptyState>{searchCopy.filter.empty(searchCopy.filter[filter as 'pullRequests'])}</EmptyState>;
  } else {
    body = (
      <ResultsList
        id="search-results"
        rows={rows}
        active={active}
        onActive={setActive}
        onChoose={choose}
        showsSpace={scope === 'all'}
        now={now}
        label={searchCopy.results}
      />
    );
  }

  return (
    <div className="search-screen">
      <h1 className="visually-hidden">{searchCopy.title}</h1>
      <div className="search-screen__field">
        <Icon name="search" size={16} />
        <input
          type="search"
          value={text}
          onChange={(event) => setText(event.target.value)}
          onKeyDown={onKey}
          placeholder={searchCopy.field}
          aria-label={searchCopy.field}
          aria-controls="search-results"
          aria-activedescendant={options[active] ? `search-results-option-${active}` : undefined}
          autoFocus
          autoComplete="off"
          spellCheck={false}
        />
      </div>
      <div className="search-screen__filters" role="group" aria-label={searchCopy.filter.label}>
        {QUICK_FILTERS.map((group) => {
          const on = filter === group;
          return (
            <button
              key={group}
              type="button"
              className={`chip-toggle${on ? ' is-active' : ''}`}
              aria-pressed={on}
              onClick={() => {
                setFilter(on ? null : group);
                setActive(0);
              }}
            >
              <span style={{ color: on ? undefined : GROUP_LOOK[group].color }}>
                <Icon name={GROUP_LOOK[group].icon} size={13} />
              </span>
              {searchCopy.filter[group as 'pullRequests']}
            </button>
          );
        })}
      </div>
      {body}
    </div>
  );
}
