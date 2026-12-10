/**
 * Where the screen on view was opened from, for its way back (WP3 of the 2026-12 audit): a PR
 * opened from Aujourd'hui goes back to Aujourd'hui, not to the PR list. The shell knows the
 * pages of this tab's history and provides the one before; null when the page was opened
 * from outside the app (a link, a reload), where the way back is the screen's own list.
 */

import { createContext, useContext } from 'react';

export interface CameFrom {
  /** The path of the page before, relative to the app. */
  to: string;
  /** Its name, for "‹ Aujourd'hui". */
  label: string;
  /** Whether it belongs to the same place as this one (its list, or another of its items). */
  samePlace: boolean;
}

const Context = createContext<CameFrom | null>(null);

export const CameFromProvider = Context.Provider;

export function useCameFrom(): CameFrom | null {
  return useContext(Context);
}
