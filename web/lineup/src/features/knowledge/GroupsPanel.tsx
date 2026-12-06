/**
 * « Groupes » (DESIGN §7.12.8): « Par sujet », the kb groups, each framing its fiches; or
 * « Par source », one section per source (the assistant and Connaissances first, then the largest)
 * whose row keeps only that source on the map, with the groups its fiches fall in. Counts
 * follow the space and the other filters, never the Dossier filter.
 */

import { useState } from 'react';
import { knowledgeCopy } from './copy';
import { useSavoir } from './context';
import { folderWord, matchesFilter, parseFolderKey, type SourceGroups } from './model';
import { Segmented } from './parts';

const PREVIEW = 3;

export function GroupsPanel() {
  const { graph, display, update } = useSavoir();
  const copy = knowledgeCopy.groups;
  const bySource = display.groupsMode === 'bySource';
  return (
    <section className="kpanel__section" aria-labelledby="kgroups-title">
      <h2 className="kpanel__title t-section-header" id="kgroups-title">
        {copy.title}
      </h2>
      {graph.groups.length === 0 ? (
        <p className="kpanel__note">{copy.empty}</p>
      ) : (
        <>
          <Segmented
            label={copy.mode}
            value={display.groupsMode}
            options={[
              { value: 'byTopic', label: copy.byTopic },
              { value: 'bySource', label: copy.bySource },
            ]}
            onChange={(groupsMode) => update((d) => ({ ...d, groupsMode }))}
          />
          {bySource ? <BySource /> : <ByTopic />}
        </>
      )}
      <p className="kpanel__note t-caption">{knowledgeCopy.summary(graph.count, graph.groups.length)}</p>
    </section>
  );
}

function ByTopic() {
  const { graph, filter, frame } = useSavoir();
  const rows = graph.groups
    .map((group) => ({ group, members: group.members.filter((i) => matchesFilter(graph.nodes[i]!, filter)) }))
    .filter((row) => row.members.length > 0);
  if (rows.length === 0) return <p className="kpanel__note">{knowledgeCopy.state.noMatch}</p>;
  return (
    <ul className="kgroups">
      {rows.map(({ group, members }) => (
        <li key={group.id}>
          <button
            type="button"
            className="kgroups__row"
            onClick={() => frame(members)}
            aria-label={knowledgeCopy.groups.groupA11y(group.cluster.label, members.length)}
            title={knowledgeCopy.groups.hint}
          >
            <span className="kgroups__label">{group.cluster.label}</span>
            <span className="kgroups__count t-caption">{members.length}</span>
            {group.topTopics.length > 0 ? <span className="kgroups__topics t-caption">{group.topTopics.join(', ')}</span> : null}
          </button>
        </li>
      ))}
    </ul>
  );
}

function BySource() {
  const { graph, filter } = useSavoir();
  const sources = graph.sourceGroups(filter);
  if (sources.length === 0) return <p className="kpanel__note">{knowledgeCopy.state.noMatch}</p>;
  return (
    <div className="ksources">
      {sources.map((source) => (
        <SourceSection key={source.source} source={source} />
      ))}
    </div>
  );
}

const ROOT_GLYPH: Record<string, string> = {
  assistant: 'M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8z',
  knowledge: 'M5 4h3v16H5zM10 4h3v16h-3zM15.5 4.5l2.8-.7 3.2 15.5-2.8.7z',
  memory: 'M12 4a5 5 0 0 0-5 5c-2 .5-3 2-3 3.5S5 16 7 16.5V19h10v-2.5c2-.5 3-2 3-3.5s-1-3-3-3.5a5 5 0 0 0-5-5z',
  'memory-repos': 'M7 4v10M7 14a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM17 4a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM17 10c0 4-10 2-10 4',
  'memory-folders': 'M3 7.5A1.5 1.5 0 0 1 4.5 6h4l2 2h9A1.5 1.5 0 0 1 21 9.5v8a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z',
};

function SourceSection({ source }: { source: SourceGroups }) {
  const { filter, setFilter, frame, overview } = useSavoir();
  const [showAll, setShowAll] = useState(false);
  const copy = knowledgeCopy.groups;
  const isOn = filter.folders.length === 1 && filter.folders[0] === source.source;
  const isLong = source.subGroups.length > PREVIEW + 1;
  const shown = isLong && !showAll ? source.subGroups.slice(0, PREVIEW) : source.subGroups;
  const name = folderWord(source.source);
  const groups = source.subGroups.filter((sub) => sub.group !== null).length;
  const { root } = parseFolderKey(source.source);

  const toggleSource = () => {
    if (isOn) {
      setFilter((f) => ({ ...f, folders: [] }));
      overview();
    } else {
      setFilter((f) => ({ ...f, folders: [source.source] }));
      frame(source.members);
    }
  };

  return (
    <section className="ksource">
      <button
        type="button"
        className={`ksource__row${isOn ? ' is-on' : ''}`}
        onClick={toggleSource}
        aria-pressed={isOn}
        aria-label={copy.sourceA11y(name, source.members.length, groups)}
        title={isOn ? copy.sourceHintSelected : copy.sourceHint}
      >
        <svg className="ksource__glyph" viewBox="0 0 24 24" width={16} height={16} aria-hidden="true" focusable="false">
          {isOn ? (
            <>
              <circle cx="12" cy="12" r="9" fill="currentColor" stroke="none" />
              <path d="m8 12.5 2.8 2.8L16.5 9.5" fill="none" stroke="var(--tint-contrast)" strokeWidth="2" />
            </>
          ) : (
            <path d={ROOT_GLYPH[root] ?? 'M4 6h16v12H4z'} fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinejoin="round" />
          )}
        </svg>
        <span className="ksource__name">{name}</span>
        <span className="ksource__count">{source.members.length}</span>
      </button>
      <ul className="ksource__groups">
        {shown.map((sub) => {
          const label = sub.group?.cluster.label ?? knowledgeCopy.section.ungrouped;
          return (
            <li key={sub.group?.id ?? '-'}>
              <button
                type="button"
                className={`ksource__group${sub.group ? '' : ' is-loose'}`}
                onClick={() => {
                  setFilter((f) => ({ ...f, folders: [source.source] }));
                  frame(sub.members);
                }}
                aria-label={copy.groupA11y(label, sub.members.length)}
                title={copy.subgroupHint}
              >
                <span>{label}</span>
                <span className="t-caption">{sub.members.length}</span>
              </button>
            </li>
          );
        })}
      </ul>
      {isLong ? (
        <button type="button" className="button button--plain ksource__more" onClick={() => setShowAll((v) => !v)}>
          {showAll ? copy.showLess : copy.showAll(source.subGroups.length)}
        </button>
      ) : null}
    </section>
  );
}
