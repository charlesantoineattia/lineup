/** What every part of Savoir reads and calls, provided by `KnowledgeScreen`. */

import { createContext, useContext } from 'react';
import type { Scope } from '../../api/types';
import type { Display } from './display';
import type { KBFilter, KnowledgeGraph } from './model';

export interface SavoirValue {
  graph: KnowledgeGraph;
  scope: Scope;
  filter: KBFilter;
  display: Display;
  update: (change: (display: Display) => Display) => void;
  setFilter: (change: (filter: Display['filter']) => Display['filter']) => void;
  /** The node indices that pass the filters (search aside). */
  matching: number[];
  selectedId: string | null;
  /** Selects a fiche (null deselects); `fly` moves the camera to it. */
  select: (id: string | null, options?: { fly?: boolean }) => void;
  /** Frames these nodes on the map. */
  frame: (indices: number[]) => void;
  overview: () => void;
}

export const SavoirContext = createContext<SavoirValue | null>(null);

export function useSavoir(): SavoirValue {
  const value = useContext(SavoirContext);
  if (!value) throw new Error('useSavoir needs KnowledgeScreen.');
  return value;
}
