import type { RouteObject } from 'react-router';
import { DEEP_LINKS, PAGES } from '../../app/links';
import { SessionsScreen } from './SessionsScreen';

/** `/session/<id>?m=<index>` is `hub://session/<id>?m=<index>` (a transcript at a message). */
export const sessionsRoutes: RouteObject[] = [
  { path: PAGES.sessions, element: <SessionsScreen /> },
  { path: DEEP_LINKS.session, element: <SessionsScreen /> },
];
