/**
 * The window (DESIGN §3.3): the sidebar, the toolbar (scope picker, refresh, search), the
 * offline banner, and the screen of the current route. Below 760 px it is the iPhone's
 * (§3.1): the tab bar at the bottom instead of the sidebar, list/detail screens in one pane,
 * the scope picker only where it changes what is shown (§2.2: Aujourd'hui and Recherche), and
 * Réglages behind the gear of Aujourd'hui's toolbar.
 */

import { useMutation, useQueryClient } from '@tanstack/react-query';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Link, Outlet, useLocation } from 'react-router';
import { hub } from '../api/hub';
import { refreshSources } from '../api/refresh';
import { useSession } from '../auth/session';
import { Banner, ScopePicker } from '../design/components';
import { Icon } from '../design/Icon';
import { CameFromProvider } from '../shared/cameFrom';
import { commonCopy, errorMessage } from '../shared/copy';
import { clock, parseInstant } from '../shared/format';
import { useNarrow, useOnline } from '../shared/hooks';
import { useScope } from '../shared/scope';
import { useToast } from '../shared/toast';
import { useOverview } from '../shared/useOverview';
import { isHubError } from '../api/errors';
import { FollowReposPrompt } from '../features/repos/entry';
import { TimerAlarms } from '../features/timers/TimerAlarms';
import { CommandPalette } from './CommandPalette';
import { shellCopy } from './copy';
import {
  CHAT,
  currentPlace,
  DREAMS,
  KNOWLEDGE,
  offered,
  PERSO_PLACES,
  PLACES,
  PORTRAIT,
  PRO_PLACES,
  SEARCH,
  SETTINGS,
  TODAY,
  type Place,
} from './places';
import { TabBar } from './TabBar';
import { useCameFromTrail, useTitleInView } from './titleInView';
import { useShortcuts } from './useShortcuts';
import './shell.css';
import '../design/touch.css';

export function Shell() {
  const { scope, setScope } = useScope();
  const { device } = useSession();
  const overview = useOverview();
  const online = useOnline();
  const narrow = useNarrow();
  const toast = useToast();
  const queryClient = useQueryClient();
  const location = useLocation();
  const [paletteOpen, setPaletteOpen] = useState(false);

  const refresh = useMutation({
    mutationFn: () => refreshSources(hub),
    onSettled: () => queryClient.invalidateQueries(),
    onSuccess: (answer) =>
      toast.show({ text: answer.skipped?.ado === 'pc_only' ? commonCopy.refreshedAdo : commonCopy.refreshed }),
    onError: (error) => {
      if (isHubError(error)) toast.show({ text: errorMessage(error) });
    },
  });

  const { mutate } = refresh;
  const handlers = useMemo(
    () => ({ openPalette: () => setPaletteOpen(true), setScope, refresh: () => mutate() }),
    [setScope, mutate],
  );
  useShortcuts(handlers);

  const data = overview.data?.data;
  const dataTime = data ? clock(parseInstant(data.generated_at) ?? new Date(overview.dataUpdatedAt)) : null;
  const servedOffline = overview.data?.offline ?? false;
  const offline = !online || servedOffline || isHubError(overview.error, 'offline');

  const hidden = useMemo(() => {
    if (!data || scope === 'all') return {};
    return scope === 'pro' ? { perso: data.counts.perso_attention } : { pro: data.counts.pro_attention };
  }, [data, scope]);

  const syncLine = !device
    ? shellCopy.sync.unpaired
    : !dataTime
      ? shellCopy.sync.loading
      : offline
        ? shellCopy.sync.offline(dataTime)
        : overview.isError
          ? shellCopy.sync.failed(dataTime)
          : shellCopy.sync.fresh(dataTime);

  const params = new URLSearchParams(location.search);
  const place = currentPlace(location.pathname, params, location.state);
  const title = place?.title;
  const onToday = TODAY.matches(location.pathname, params, location.state);
  // On a phone the scope only changes Aujourd'hui and Recherche; elsewhere it takes a row for nothing.
  const scoped = !narrow || onToday || SEARCH.matches(location.pathname, params, location.state);
  // A phone has no sidebar: Aujourd'hui and Réglages say what its foot says, the failed sync
  // and the unencrypted connection, and Réglages the sync line too (#173).
  const onSettings = SETTINGS.matches(location.pathname, params, location.state);
  const phoneStatus = narrow && (onToday || onSettings);
  const syncFailed = Boolean(device && dataTime && !offline && overview.isError);
  const insecure = plainHttp(window.location);
  const content = useRef<HTMLElement>(null);
  const titleInView = useTitleInView(content, title);
  const cameFrom = useCameFromTrail(title ?? shellCopy.appName, place?.id);

  const closePalette = useCallback(() => setPaletteOpen(false), []);
  const proPlaces = PRO_PLACES.filter(offered);
  const persoPlaces = PERSO_PLACES.filter(offered);
  // The same rule as the sidebar's groups: a space the hub serves nothing of has no choice.
  const spaces = useMemo(
    () => [...(proPlaces.length > 0 ? ['pro' as const] : []), ...(persoPlaces.length > 0 ? ['perso' as const] : [])],
    [proPlaces.length, persoPlaces.length],
  );
  useEffect(() => {
    if (scope !== 'all' && !spaces.includes(scope)) setScope('all');
  }, [scope, spaces, setScope]);

  return (
    <div className={`shell${narrow ? ' shell--tabbar' : ''}`}>
      {narrow ? null : (
        <aside className="sidebar" aria-label={shellCopy.sidebar} id="sidebar">
          <div className="sidebar__brand">
            <img src={`${import.meta.env.BASE_URL}icons/favicon-32.png`} alt="" width={20} height={20} />
            <span>{shellCopy.appName}</span>
          </div>
          <nav className="sidebar__nav">
            <ul>
              <SidebarItem place={TODAY} scope={scope} />
              {offered(CHAT) ? <SidebarItem place={CHAT} scope={scope} /> : null}
              {offered(KNOWLEDGE) ? <SidebarItem place={KNOWLEDGE} scope={scope} /> : null}
              {offered(PORTRAIT) ? <SidebarItem place={PORTRAIT} scope={scope} /> : null}
              {offered(DREAMS) ? <SidebarItem place={DREAMS} scope={scope} /> : null}
              {offered(PLACES) ? <SidebarItem place={PLACES} scope={scope} /> : null}
            </ul>
            {proPlaces.length > 0 ? (
              <SidebarGroup title={shellCopy.groups.pro} places={proPlaces} scope={scope} collapsed={scope === 'perso'} />
            ) : null}
            {persoPlaces.length > 0 ? (
              <SidebarGroup title={shellCopy.groups.perso} places={persoPlaces} scope={scope} collapsed={scope === 'pro'} />
            ) : null}
            <ul>
              <SidebarItem place={SEARCH} scope={scope} />
            </ul>
          </nav>
          <div className="sidebar__foot">
            <Link to={SETTINGS.to} className={`sidebar__device${onSettings ? ' is-active' : ''}`}>
              <Icon name="settings" size={14} />
              <span className="sidebar__device-name">{shellCopy.settings}</span>
              {device ? <span className="sidebar__device-detail t-caption">{device.name}</span> : null}
            </Link>
            <p className="sidebar__sync t-caption" aria-live="polite">
              {offline ? <Icon name="offline" size={12} /> : null}
              {syncLine}
            </p>
            {insecure ? (
              <p className="sidebar__plain-http t-caption" title={shellCopy.plainHttp.detail}>
                <Icon name="warning" size={12} />
                {shellCopy.plainHttp.badge}
              </p>
            ) : null}
          </div>
        </aside>
      )}

      <div className="shell__main">
        <header className="toolbar">
          <span className={`toolbar__title t-headline${titleInView ? ' is-quiet' : ''}`}>{title ?? shellCopy.appName}</span>
          {scoped ? (
            <div className="toolbar__center">
              <ScopePicker value={scope} onChange={setScope} hidden={hidden} spaces={spaces} />
            </div>
          ) : null}
          <div className="toolbar__actions">
            <button
              type="button"
              className={`button button--icon${refresh.isPending ? ' is-spinning' : ''}`}
              onClick={() => refresh.mutate()}
              disabled={refresh.isPending || !online}
              aria-label={shellCopy.refresh}
              title={`${shellCopy.refresh} (Ctrl R)`}
            >
              <Icon name="refresh" size={17} />
            </button>
            {narrow ? null : (
              <button
                type="button"
                className="button button--icon"
                onClick={() => setPaletteOpen(true)}
                aria-label={shellCopy.search}
                title={`${shellCopy.search} (Ctrl K)`}
              >
                <Icon name="search" size={17} />
              </button>
            )}
            {narrow && onToday ? (
              <Link to={SETTINGS.to} className="button button--icon" aria-label={shellCopy.settings} title={shellCopy.settings}>
                <Icon name="settings" size={19} />
              </Link>
            ) : null}
          </div>
        </header>
        {offline || (phoneStatus && (syncFailed || insecure || onSettings)) ? (
          <div className="shell__banners">
            {offline ? (
              <Banner icon="offline">{dataTime ? commonCopy.banner.offline(dataTime) : commonCopy.banner.offlineShort}</Banner>
            ) : null}
            {phoneStatus && syncFailed ? (
              <Banner tone="amber" icon="warning" action={online ? { label: shellCopy.refresh, onClick: () => refresh.mutate() } : undefined}>
                {syncLine}
              </Banner>
            ) : null}
            {phoneStatus && insecure ? (
              <Banner tone="amber" icon="warning">
                <strong>{shellCopy.plainHttp.badge}</strong>
                {` · ${shellCopy.plainHttp.detail}`}
              </Banner>
            ) : null}
            {phoneStatus && onSettings && !offline && !syncFailed ? (
              <p className="shell__sync t-caption" aria-live="polite">
                {syncLine}
              </p>
            ) : null}
          </div>
        ) : null}
        <main className="shell__content" id="content" ref={content}>
          <CameFromProvider value={cameFrom}>
            <Outlet />
          </CameFromProvider>
        </main>
        {narrow ? <TabBar scope={scope} spaces={spaces} /> : null}
      </div>
      {paletteOpen ? <CommandPalette onClose={closePalette} /> : null}
      <TimerAlarms />
      <FollowReposPrompt />
    </div>
  );
}

/** Served without HTTPS: a home server its owner chose to reach in plain HTTP on the home
 * network (docs/install.md). A development server on this computer is not one. */
export function plainHttp(location: Pick<Location, 'protocol' | 'hostname'>): boolean {
  return location.protocol === 'http:' && !['localhost', '127.0.0.1', '[::1]', '::1'].includes(location.hostname);
}

function SidebarGroup({
  title,
  places,
  scope,
  collapsed,
}: {
  title: string;
  places: Place[];
  scope: ReturnType<typeof useScope>['scope'];
  collapsed: boolean;
}) {
  const [open, setOpen] = useState(!collapsed);
  useEffect(() => setOpen(!collapsed), [collapsed]);
  return (
    <div className="sidebar__group">
      <button type="button" className="sidebar__group-title" aria-expanded={open} onClick={() => setOpen((v) => !v)}>
        <span className="t-section-header">{title}</span>
        <Icon name={open ? 'chevronDown' : 'chevronRight'} size={11} />
      </button>
      <ul hidden={!open}>
        {places.map((place) => (
          <SidebarItem key={place.id} place={place} scope={scope} />
        ))}
      </ul>
    </div>
  );
}

function SidebarItem({ place, scope }: { place: Place; scope: ReturnType<typeof useScope>['scope'] }) {
  const location = useLocation();
  const overview = useOverview();
  const data = overview.data?.data;
  const count = data && place.count ? place.count(data, place.space ?? scope) : 0;
  const active = place.matches(location.pathname, new URLSearchParams(location.search), location.state);
  return (
    <li>
      <Link to={place.to} className={`sidebar__item${active ? ' is-active' : ''}`} aria-current={active ? 'page' : undefined}>
        <span className="sidebar__icon" style={{ color: place.color }}>
          <Icon name={place.icon} size={16} />
        </span>
        <span className="sidebar__label">{place.title}</span>
        {count > 0 ? <span className="sidebar__count">{count}</span> : null}
      </Link>
    </li>
  );
}
