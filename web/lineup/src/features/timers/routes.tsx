import type { RouteObject } from 'react-router';
import { DEEP_LINKS } from '../../app/links';
import { TimersScreen } from './TimersScreen';

/** `/timers` is `hub://timers`. */
export const timersRoutes: RouteObject[] = [{ path: DEEP_LINKS.timers, element: <TimersScreen /> }];
