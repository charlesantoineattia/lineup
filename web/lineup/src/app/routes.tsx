/**
 * The route tree. Paths come from `links.ts` (the deep link table); each feature lists its
 * routes in `features/<name>/routes.tsx`, so a feature is built without touching this file.
 */

import type { ReactNode } from 'react';
import { Link, Navigate, useLocation, type RouteObject } from 'react-router';
import { useSession } from '../auth/session';
import { devRoutes } from '../features/dev/routes';
import { handoffsRoutes } from '../features/handoffs/routes';
import { knowledgeRoutes } from '../features/knowledge/routes';
import { mealsRoutes } from '../features/meals/routes';
import { pairingRoutes } from '../features/pairing/routes';
import { recipesRoutes } from '../features/recipes/routes';
import { remindersRoutes } from '../features/reminders/routes';
import { searchRoutes } from '../features/search/routes';
import { sessionsRoutes } from '../features/sessions/routes';
import { settingsRoutes } from '../features/settings/routes';
import { sportRoutes } from '../features/sport/routes';
import { tasksRoutes } from '../features/tasks/routes';
import { timersRoutes } from '../features/timers/routes';
import { todayRoutes } from '../features/today/routes';
import { shellCopy } from '../shell/copy';
import { Shell } from '../shell/Shell';
import { paths } from './links';

/** Every screen of the shell needs a paired device; otherwise pairing, then back here. */
function RequireSession({ children }: { children: ReactNode }) {
  const { session } = useSession();
  const location = useLocation();
  if (!session) return <Navigate to={paths.pair()} replace state={{ from: location.pathname + location.search }} />;
  return children;
}

function NotFound() {
  return (
    <section className="placeholder">
      <h1 className="t-title2">{shellCopy.notFound}</h1>
      <Link className="button button--plain" to={paths.today()}>
        {shellCopy.backToToday}
      </Link>
    </section>
  );
}

export const shellRoutes: RouteObject[] = [
  ...todayRoutes,
  ...devRoutes,
  ...remindersRoutes,
  ...handoffsRoutes,
  ...sessionsRoutes,
  ...sportRoutes,
  ...mealsRoutes,
  ...recipesRoutes,
  ...tasksRoutes,
  ...knowledgeRoutes,
  ...timersRoutes,
  ...searchRoutes,
  ...settingsRoutes,
];

export const appRoutes: RouteObject[] = [
  ...pairingRoutes,
  {
    element: (
      <RequireSession>
        <Shell />
      </RequireSession>
    ),
    children: [
      { index: true, element: <Navigate to={paths.today()} replace /> },
      ...shellRoutes,
      { path: '*', element: <NotFound /> },
    ],
  },
];
