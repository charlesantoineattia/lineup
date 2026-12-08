import type { RouteObject } from 'react-router';
import { PAGES } from '../../app/links';
import { AssistantCardScreen } from './AssistantCard';
import { ChatScreen } from './ChatScreen';

/** `/chat`: the conversation with the assistant; `/assistant`: its card, opened from the chat's title. */
export const chatRoutes: RouteObject[] = [
  { path: PAGES.chat, element: <ChatScreen /> },
  { path: PAGES.assistantCard, element: <AssistantCardScreen /> },
];
