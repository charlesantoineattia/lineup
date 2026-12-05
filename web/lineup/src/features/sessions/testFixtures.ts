/**
 * The hub's Sessions fixtures (`apple/Packages/HubKit/Tests/Fixtures/responses/`), and a
 * synthetic long stream for paging. Tests only.
 */

import type { HandoffDraft } from '../../api/handoffDraft';
import type { Message, MessagesPage, SessionDetail, SessionFacets, SessionSearch, SessionsPage } from '../../api/sessions';
import draft from '../../test/responses/handoff-draft.json';
import agentMessages from '../../test/responses/session-messages-agent.json';
import messages from '../../test/responses/session-messages.json';
import session from '../../test/responses/session.json';
import automation from '../../test/responses/sessions-automation.json';
import empty from '../../test/responses/sessions-empty.json';
import facets from '../../test/responses/sessions-facets.json';
import searchEmpty from '../../test/responses/sessions-search-empty.json';
import search from '../../test/responses/sessions-search.json';
import sessions from '../../test/responses/sessions.json';

export const SESSION_ID = '3f2a9c1e-7b4d-4c2a-9e51-0a8b6c1d2e3f';

export const sessionFixtures = {
  sessions: sessions as unknown as SessionsPage,
  automation: automation as unknown as SessionsPage,
  empty: empty as unknown as SessionsPage,
  facets: facets as unknown as SessionFacets,
  session: session as unknown as SessionDetail,
  messages: messages as unknown as MessagesPage,
  agentMessages: agentMessages as unknown as MessagesPage,
  search: search as unknown as SessionSearch,
  searchEmpty: searchEmpty as unknown as SessionSearch,
  draft: draft as unknown as HandoffDraft,
};

/** A stream of `total` messages, a prompt every tenth, the rest replies. */
export function syntheticMessage(index: number): Message {
  const prompt = index % 10 === 0;
  return {
    index,
    ts: new Date(Date.UTC(2026, 10, 26, 8, 0, index % 60)).toISOString(),
    role: prompt ? 'user' : 'assistant',
    kind: prompt ? 'prompt' : 'text',
    text: prompt ? `Demande numéro ${index}` : `Réponse ${index}`,
    origin: prompt ? 'human' : null,
    images: 0,
    tools: null,
    agent: null,
    duration_ms: null,
  };
}

/** What `GET /sessions/{id}/messages` answers for a synthetic stream of `total` messages. */
export function syntheticPage(url: URL, total: number): MessagesPage {
  const limit = Number(url.searchParams.get('limit') ?? 100);
  const after = url.searchParams.get('after');
  const before = url.searchParams.get('before');
  let first = 0;
  if (after !== null) first = Number(after) + 1;
  if (before !== null) first = Math.max(0, Number(before) - limit);
  const last = Math.min(total - 1, before !== null ? Number(before) - 1 : first + limit - 1);
  const list: Message[] = [];
  for (let index = first; index <= last; index += 1) list.push(syntheticMessage(index));
  return { messages: list, first_index: list[0]?.index ?? null, last_index: list[list.length - 1]?.index ?? null, total };
}
