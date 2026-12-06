import type { RouteObject } from 'react-router';
import { DEEP_LINKS, PAGES } from '../../app/links';
import { KnowledgeScreen } from './KnowledgeScreen';

/**
 * `/note` is Savoir; `/note/<id>` is `hub://note/<id>` (a fiche). The fiche is a child of the
 * screen, so moving from fiche to fiche keeps the map, its camera and the search.
 */
export const knowledgeRoutes: RouteObject[] = [
  {
    path: PAGES.knowledge,
    element: <KnowledgeScreen />,
    children: [{ path: DEEP_LINKS.note.slice(PAGES.knowledge.length + 1), element: null }],
  },
];
