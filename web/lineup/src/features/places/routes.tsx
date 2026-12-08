import type { RouteObject } from 'react-router';
import { DEEP_LINKS } from '../../app/links';
import { PlacesScreen } from './PlacesScreen';

export const placesRoutes: RouteObject[] = [{ path: DEEP_LINKS.places, element: <PlacesScreen /> }];
