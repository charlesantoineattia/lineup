import type { RouteObject } from 'react-router';
import { DEEP_LINKS } from '../../app/links';
import { DreamsScreen } from './DreamsScreen';
import { PortraitScreen } from './PortraitScreen';

export const portraitRoutes: RouteObject[] = [{ path: DEEP_LINKS.portrait, element: <PortraitScreen /> }];

export const dreamsRoutes: RouteObject[] = [{ path: DEEP_LINKS.dreams, element: <DreamsScreen /> }];
