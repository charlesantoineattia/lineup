import type { RouteObject } from 'react-router';
import { DEEP_LINKS } from '../../app/links';
import { TodayScreen } from './TodayScreen';

export const todayRoutes: RouteObject[] = [{ path: DEEP_LINKS.today, element: <TodayScreen /> }];
