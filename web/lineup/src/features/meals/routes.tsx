import type { RouteObject } from 'react-router';
import { DEEP_LINKS } from '../../app/links';
import { MealsScreen } from './MealsScreen';

/** `/meals[/<YYYY-MM-DD>][?new=photo|text]` is `hub://meals/<date>?new=…`. */
export const mealsRoutes: RouteObject[] = [{ path: DEEP_LINKS.meals, element: <MealsScreen /> }];
