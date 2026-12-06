import type { RouteObject } from 'react-router';
import { DEEP_LINKS } from '../../app/links';
import { PairingScreen } from './PairingScreen';

/** `/pair?host=…&code=…` is `hub://pair?host=…&code=…`; it sits outside the shell. */
export const pairingRoutes: RouteObject[] = [{ path: DEEP_LINKS.pair, element: <PairingScreen /> }];
