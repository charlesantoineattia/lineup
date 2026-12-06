/** The failure sentences of Rappels and Handoffs (DESIGN §10), from the shared copy. */

import type { HubError } from '../api/errors';
import { errorMessage } from './copy';
import { agoAge, clock } from './format';

/** The sentence for a failed call, with the time of what stays shown (`fetchedAt`, ms). */
export function notesErrorMessage(error: HubError, fetchedAt: number): string {
  if (!fetchedAt) return errorMessage(error);
  const at = new Date(fetchedAt);
  return errorMessage(error, { dataFrom: clock(at), lastSync: agoAge(at) });
}
