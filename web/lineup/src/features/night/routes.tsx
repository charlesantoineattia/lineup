import type { RouteObject } from 'react-router';
import { DEEP_LINKS, PAGES } from '../../app/links';
import { DreamsScreen } from './DreamsScreen';
import { PortraitScreen } from './PortraitScreen';

export const portraitRoutes: RouteObject[] = [
  { path: DEEP_LINKS.portrait, element: <PortraitScreen /> },
  { path: PAGES.portraitFacts, element: <PortraitScreen scope="facts" /> },
  { path: PAGES.portraitGuesses, element: <PortraitScreen scope="guesses" /> },
];

export const dreamsRoutes: RouteObject[] = [{ path: DEEP_LINKS.dreams, element: <DreamsScreen /> }];
