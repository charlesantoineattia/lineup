import type { RouteObject } from 'react-router';
import { PAGES } from '../../app/links';
import { ChatScreen } from './ChatScreen';

/** `/chat`: the conversation with the assistant. */
export const chatRoutes: RouteObject[] = [{ path: PAGES.chat, element: <ChatScreen /> }];
