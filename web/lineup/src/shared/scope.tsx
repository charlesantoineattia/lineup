/**
 * The Tout / Pro / Perso scope (DESIGN §2.2), remembered on this browser. It scopes
 * Aujourd'hui, search and the palette; in Pro the Perso sidebar group collapses, and the
 * reverse.
 */

import { createContext, useCallback, useContext, useMemo, useState, type ReactNode } from 'react';
import type { Scope, Space } from '../api/types';

const KEY = 'lineup.scope';

function readScope(): Scope {
  try {
    const value = window.localStorage.getItem(KEY);
    return value === 'pro' || value === 'perso' || value === 'all' ? value : 'all';
  } catch {
    return 'all';
  }
}

interface ScopeValue {
  scope: Scope;
  setScope: (scope: Scope) => void;
}

const ScopeContext = createContext<ScopeValue | null>(null);

export function ScopeProvider({ children, initial }: { children: ReactNode; initial?: Scope }) {
  const [scope, setState] = useState<Scope>(() => initial ?? readScope());
  const setScope = useCallback((next: Scope) => {
    setState(next);
    try {
      window.localStorage.setItem(KEY, next);
    } catch {
      // Not remembered: the scope still applies until the window closes.
    }
  }, []);
  const value = useMemo(() => ({ scope, setScope }), [scope, setScope]);
  return <ScopeContext.Provider value={value}>{children}</ScopeContext.Provider>;
}

export function useScope(): ScopeValue {
  const value = useContext(ScopeContext);
  if (!value) throw new Error('useScope needs a ScopeProvider.');
  return value;
}

export function inScope<T extends { space: Space }>(items: readonly T[], scope: Scope): T[] {
  return scope === 'all' ? [...items] : items.filter((item) => item.space === scope);
}
