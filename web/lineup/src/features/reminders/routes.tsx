import type { RouteObject } from 'react-router';
import { DEEP_LINKS, PAGES } from '../../app/links';
import { RemindersScreen } from './RemindersScreen';

/** `/reminder?space=pro|perso` lists a space's reminders; `/reminder/<id>` is `hub://reminder/<id>`. */
export const remindersRoutes: RouteObject[] = [
  { path: PAGES.reminders, element: <RemindersScreen /> },
  { path: DEEP_LINKS.reminder, element: <RemindersScreen /> },
];
