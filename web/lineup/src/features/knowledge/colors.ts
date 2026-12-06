/**
 * What colour a node takes (DESIGN §7.12.5, §7.12.12): by type (the native default), by space,
 * by group or by age. The colours are the `--map-*` and `--kb-*` tokens of `knowledge.css`,
 * read from the map's element so they follow light, dark and high contrast.
 */

import type { KBNode } from '../../api/kb';
import { commonCopy } from '../../shared/copy';
import { knowledgeCopy } from './copy';
import { ageInDays, CATEGORIES, categoryOf, categoryWord, type KBCategory, type KnowledgeGraph } from './model';

export type ColorMode = 'type' | 'space' | 'group' | 'age';
export const COLOR_MODES: ColorMode[] = ['type', 'space', 'group', 'age'];

export type LinkMode = 'links' | 'linksAndSimilar';

export const GROUP_COLORS = 12;
export type AgeBucket = 0 | 1 | 2 | 3 | 4;
const AGE_LIMITS = [30, 180, 365];

export interface MapTheme {
  bg: string;
  edge: string;
  edgeSimilar: string;
  halo: string;
  tint: string;
  perso: string;
  label: string;
  labelSecondary: string;
  labelBg: string;
  type: Record<KBCategory, string>;
  groups: string[];
  ages: string[];
  highContrast: boolean;
}

/** Colours a jsdom test (or a browser that cannot resolve the tokens) still draws with. */
export const FALLBACK_THEME: MapTheme = {
  bg: '#f4f4f6',
  edge: 'rgba(0, 0, 0, 0.22)',
  edgeSimilar: 'rgba(0, 0, 0, 0.12)',
  halo: 'rgba(0, 0, 0, 0.05)',
  tint: '#5856d6',
  perso: '#e8590c',
  label: '#000000',
  labelSecondary: 'rgba(60, 60, 67, 0.6)',
  labelBg: 'rgba(255, 255, 255, 0.86)',
  type: { project: '#2f6fde', feedback: '#d9730d', fact: '#0e8f86', reference: '#b8418f', decision: '#8a7a00', other: '#6e6e73' },
  groups: Array.from({ length: GROUP_COLORS }, () => '#6e6e73'),
  ages: ['#5856d6', '#7d7be0', '#a3a2ea', '#c4c3f2', '#9a9aa0'],
  highContrast: false,
};

export function readTheme(element: Element): MapTheme {
  const style = getComputedStyle(element);
  const read = (name: string, fallback: string) => style.getPropertyValue(name).trim() || fallback;
  const f = FALLBACK_THEME;
  return {
    bg: read('--map-bg', f.bg),
    edge: read('--map-edge', f.edge),
    edgeSimilar: read('--map-edge-similar', f.edgeSimilar),
    halo: read('--map-halo', f.halo),
    tint: read('--tint', f.tint),
    perso: read('--map-perso', f.perso),
    label: read('--label', f.label),
    labelSecondary: read('--label-secondary', f.labelSecondary),
    labelBg: read('--map-label-bg', f.labelBg),
    type: Object.fromEntries(CATEGORIES.map((c) => [c, read(`--kb-${c}`, f.type[c])])) as Record<KBCategory, string>,
    groups: Array.from({ length: GROUP_COLORS }, (_, i) => read(`--kb-group-${i}`, f.groups[i]!)),
    ages: f.ages.map((fallback, i) => read(`--kb-age-${i}`, fallback)),
    highContrast: read('--map-high-contrast', '0') === '1',
  };
}

export function ageBucket(node: Pick<KBNode, 'created'>, now: Date): AgeBucket {
  const days = ageInDays(node.created, now);
  if (days === null) return 4;
  const index = AGE_LIMITS.findIndex((limit) => days < limit);
  return (index === -1 ? 3 : index) as AgeBucket;
}

/** The group colour: the group's rank, largest first; ungrouped fiches take the neutral grey. */
function groupColor(graph: KnowledgeGraph, node: KBNode, theme: MapTheme): string {
  const rank = graph.groupRank(node.cluster);
  return rank === -1 ? theme.type.other : theme.groups[Math.min(rank, GROUP_COLORS - 1)]!;
}

/** One colour per node for the mode. */
export function nodeColors(graph: KnowledgeGraph, mode: ColorMode, theme: MapTheme, now: Date = new Date()): string[] {
  return graph.nodes.map((node) => {
    switch (mode) {
      case 'type':
        return theme.type[categoryOf(node.type)];
      case 'space':
        return node.space === 'pro' ? theme.tint : theme.perso;
      case 'group':
        return groupColor(graph, node, theme);
      case 'age':
        return theme.ages[ageBucket(node, now)]!;
    }
  });
}

export interface LegendEntry {
  key: string;
  label: string;
  color: string;
  count: number;
}

/** The legend of the colour menu: colour, word and count, over the fiches in `indices`. */
export function legend(
  graph: KnowledgeGraph,
  mode: ColorMode,
  theme: MapTheme,
  indices: number[],
  now: Date = new Date(),
): LegendEntry[] {
  const counts = new Map<string, number>();
  const bump = (key: string) => counts.set(key, (counts.get(key) ?? 0) + 1);
  for (const i of indices) {
    const node = graph.nodes[i]!;
    if (mode === 'type') bump(categoryOf(node.type));
    else if (mode === 'space') bump(node.space);
    else if (mode === 'age') bump(String(ageBucket(node, now)));
    else {
      const rank = graph.groupRank(node.cluster);
      bump(rank === -1 ? '-' : rank < GROUP_COLORS - 1 ? node.cluster! : '+');
    }
  }
  const entry = (key: string, label: string, color: string): LegendEntry => ({ key, label, color, count: counts.get(key) ?? 0 });
  switch (mode) {
    case 'type':
      return CATEGORIES.map((c) => entry(c, categoryWord(c), theme.type[c])).filter((e) => e.count > 0);
    case 'space':
      return [entry('pro', commonCopy.space.pro, theme.tint), entry('perso', commonCopy.space.perso, theme.perso)].filter(
        (e) => e.count > 0,
      );
    case 'age': {
      const words = knowledgeCopy.color;
      const labels = [words.age30, words.age180, words.age365, words.ageOlder, words.ageUnknown];
      return labels.map((label, i) => entry(String(i), label, theme.ages[i]!)).filter((e) => e.count > 0);
    }
    case 'group': {
      const entries = graph.groups
        .slice(0, GROUP_COLORS - 1)
        .map((group, rank) => entry(group.id, group.cluster.label, theme.groups[rank]!));
      if (graph.groups.length >= GROUP_COLORS) entries.push(entry('+', knowledgeCopy.color.otherGroups, theme.groups[GROUP_COLORS - 1]!));
      entries.push(entry('-', knowledgeCopy.color.ungrouped, theme.type.other));
      return entries.filter((e) => e.count > 0);
    }
  }
}
