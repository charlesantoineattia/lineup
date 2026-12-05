import type { RouteObject } from 'react-router';
import { DEEP_LINKS, PAGES } from '../../app/links';
import { RunnerScreen } from './RunnerScreen';
import { SportScreen } from './SportScreen';

/**
 * `/sport` is the home and the history (`?day=<YYYY-MM-DD>` a day, `?week=<YYYY-MM-DD>` the
 * week holding it); `/workout/<guide>/<session>` is the runner; `/log/<id>` a logged session
 * in its form. A programme itself is `/guide/<id>` (Recettes' route, by the guide's kind).
 */
export const sportRoutes: RouteObject[] = [
  { path: PAGES.sport, element: <SportScreen /> },
  { path: DEEP_LINKS.workout, element: <RunnerScreen /> },
  { path: DEEP_LINKS.log, element: <SportScreen /> },
];
