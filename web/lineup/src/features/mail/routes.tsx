import type { RouteObject } from 'react-router';
import { DEEP_LINKS } from '../../app/links';
import { MailScreen } from './MailScreen';

/** `/mails` (`hub://mails`): what the assistant does to the user's emails by itself. */
export const mailRoutes: RouteObject[] = [{ path: DEEP_LINKS.mails, element: <MailScreen /> }];
