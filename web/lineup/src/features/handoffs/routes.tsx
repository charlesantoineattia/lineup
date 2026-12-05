import type { RouteObject } from 'react-router';
import { DEEP_LINKS, PAGES } from '../../app/links';
import { HandoffsScreen } from './HandoffsScreen';

/** `/handoff` lists the notes; `/handoff/<id>` is `hub://handoff/<id>`. */
export const handoffsRoutes: RouteObject[] = [
  { path: PAGES.handoffs, element: <HandoffsScreen /> },
  { path: DEEP_LINKS.handoff, element: <HandoffsScreen /> },
];
