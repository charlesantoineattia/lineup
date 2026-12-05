import type { RouteObject } from 'react-router';
import { PAGES } from '../../app/links';
import { SearchScreen } from './SearchScreen';

/** `/search?q=<text>`. */
export const searchRoutes: RouteObject[] = [{ path: PAGES.search, element: <SearchScreen /> }];
