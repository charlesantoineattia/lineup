/**
 * A phone's tab bar (the iPhone's `RootTabView`, DESIGN §3.1): Aujourd'hui, the assistant, Pro,
 * Perso and Recherche, at the bottom within the thumb's reach. The assistant's tab is there
 * when the hub serves its chat, Pro and Perso when it serves something of that space.
 *
 * A tab keeps the light while what its root opened is on screen: a PR opened from
 * Aujourd'hui stays under Aujourd'hui, as it would in the iPhone's tab. Pressing a tab goes
 * back to its root.
 */

import { useEffect, useState } from 'react';
import { Link, useLocation } from 'react-router';
import type { Scope } from '../api/types';
import { Icon, type IconName } from '../design/Icon';
import { assistantName } from '../shared/assistant';
import { useOverview } from '../shared/useOverview';
import { shellCopy } from './copy';
import { CHAT, currentPlace, offered, PERSO_HUB, PRO_HUB, SEARCH, TODAY, type Place } from './places';

export type TabId = 'today' | 'assistant' | 'pro' | 'perso' | 'search';

const ROOTS: Record<TabId, Place> = { today: TODAY, assistant: CHAT, pro: PRO_HUB, perso: PERSO_HUB, search: SEARCH };

/** The tab a location is the root of, if any. */
export function rootTab(pathname: string, search: URLSearchParams, state: unknown): TabId | null {
  for (const [tab, place] of Object.entries(ROOTS) as [TabId, Place][]) {
    if (place.matches(pathname, search, state)) return tab;
  }
  return null;
}

/** The tab a page opened by a link from outside the app belongs to: its space's, else Aujourd'hui. */
function homeTab(pathname: string, search: URLSearchParams, state: unknown): TabId {
  const space = currentPlace(pathname, search, state)?.space;
  return space === 'pro' ? 'pro' : space === 'perso' ? 'perso' : 'today';
}

export function useTab(): TabId {
  const location = useLocation();
  const params = new URLSearchParams(location.search);
  const root = rootTab(location.pathname, params, location.state);
  const [tab, setTab] = useState<TabId>(() => root ?? homeTab(location.pathname, params, location.state));
  useEffect(() => {
    if (root) setTab(root);
  }, [root]);
  return root ?? tab;
}

export function TabBar({ scope, spaces }: { scope: Scope; spaces: readonly ('pro' | 'perso')[] }) {
  const current = useTab();
  const data = useOverview().data?.data;
  const todayCount = data && TODAY.count ? TODAY.count(data, scope) : 0;
  const tabs: { id: TabId; label: string; icon: IconName; badge?: number }[] = [
    { id: 'today', label: TODAY.title, icon: 'tray', badge: todayCount },
    ...(offered(CHAT) ? [{ id: 'assistant' as const, label: assistantName(), icon: CHAT.icon }] : []),
    ...(spaces.includes('pro') ? [{ id: 'pro' as const, label: PRO_HUB.title, icon: PRO_HUB.icon }] : []),
    ...(spaces.includes('perso') ? [{ id: 'perso' as const, label: PERSO_HUB.title, icon: PERSO_HUB.icon }] : []),
    { id: 'search', label: SEARCH.title, icon: 'search' },
  ];
  return (
    <nav className="tabbar" aria-label={shellCopy.tabs}>
      <ul style={{ gridTemplateColumns: `repeat(${tabs.length}, minmax(0, 1fr))` }}>
        {tabs.map((tab) => {
          const active = tab.id === current;
          return (
            <li key={tab.id}>
              <Link to={ROOTS[tab.id].to} className={`tabbar__item${active ? ' is-active' : ''}`} aria-current={active ? 'page' : undefined}>
                <span className="tabbar__icon">
                  <Icon name={tab.icon} size={24} />
                  {tab.badge ? (
                    <span className="tabbar__badge" aria-hidden="true">
                      {tab.badge > 99 ? '99+' : tab.badge}
                    </span>
                  ) : null}
                </span>
                <span className="tabbar__label">{tab.label}</span>
                {tab.badge ? <span className="visually-hidden">, {tab.badge}</span> : null}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
