/**
 * The Sessions paths, built on `paths.session` / `paths.sessions` (app/links.ts). The list's
 * state rides in the query (`kind`, `repo`, `machine`, `period`, `q`, `in`) so opening a
 * transcript keeps the list as it was; a transcript adds `m` (the message it opens at, the
 * deep link's own) and `agent` (a sub-agent's stream).
 */

import { paths } from '../../app/links';

export const LIST_KEYS = ['kind', 'repo', 'machine', 'period', 'q', 'in'] as const;

function merge(base: string, extra: Record<string, string | null | undefined>, keep?: URLSearchParams): string {
  const [path, query = ''] = base.split('?');
  const params = new URLSearchParams(query);
  if (keep) {
    for (const key of LIST_KEYS) {
      const value = keep.get(key);
      if (value) params.set(key, value);
    }
  }
  for (const [key, value] of Object.entries(extra)) {
    if (value) params.set(key, value);
    else params.delete(key);
  }
  const text = params.toString();
  return text ? `${path}?${text}` : path!;
}

export function transcriptPath(
  id: string,
  options: { message?: number | null; agent?: string | null } = {},
  keep?: URLSearchParams,
): string {
  const agent = options.agent && options.agent !== 'main' ? options.agent : null;
  return merge(paths.session(id, options.message ?? null), { agent }, keep);
}

export function listPath(keep?: URLSearchParams, extra: Record<string, string | null | undefined> = {}): string {
  return merge(paths.sessions(), extra, keep);
}
