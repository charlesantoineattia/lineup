import type { RouteObject } from 'react-router';
import { DEEP_LINKS, PAGES } from '../../app/links';
import { RecipesScreen } from './RecipesScreen';

/**
 * `/recipes` and `/guides` are the lists; `/guide/<id>` is `hub://guide/<id>`: a recipe or a
 * guide beside its list, a programme as Sport's (`?cook=1` adds the cooking stepper).
 */
export const recipesRoutes: RouteObject[] = [
  { path: PAGES.recipes, element: <RecipesScreen /> },
  { path: PAGES.guides, element: <RecipesScreen /> },
  { path: DEEP_LINKS.guide, element: <RecipesScreen /> },
];
