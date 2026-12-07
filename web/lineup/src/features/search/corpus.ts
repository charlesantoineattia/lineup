/**
 * What Recherche and the palette search locally (DESIGN §8: "local types answer at once from
 * the cache"): the lists of every resource, read once and kept by the query cache. Only the
 * fields the rows and the matcher use are typed here; each feature's own API file has the
 * full shapes.
 */

import { useQueries } from '@tanstack/react-query';
import type { HubClient } from '../../api/client';
import type { Feature } from '../../api/about';
import { hub } from '../../api/hub';
import type { AssistantTask, Reminder, SessionSummary } from '../../api/overview';
import type { Host, Instant, LocalDay, Space } from '../../api/types';
import { useSession } from '../../auth/session';
import { offers } from '../../shared/assistant';
import { localDay } from '../sessions/model';

export interface CorpusPR {
  id: string;
  space: Space;
  host: Host;
  url: string | null;
  repo: string;
  number: number;
  title: string;
  source: string | null;
  target: string | null;
  waiting: string | null;
  waiting_code: string | null;
  after: number | null;
  attention: boolean;
  tone: string;
  parked: unknown;
  ack: unknown;
  unread: number;
  updated: Instant | null;
}

export interface CorpusReview {
  id: string;
  space: Space;
  url: string | null;
  repo: string;
  number: number;
  title: string;
  author: string;
  updated: Instant | null;
}

export interface CorpusBuild {
  id: string;
  space: Space;
  url: string | null;
  repo: string;
  pipeline: string;
  number: string;
  branch: string;
  status: string;
  commit: string | null;
  requested_by: string | null;
  queued: Instant | null;
  started: Instant | null;
  ended: Instant | null;
  attention: boolean;
  tone: string;
  ack: unknown;
}

export interface CorpusIssue {
  id: string;
  space: Space;
  url: string | null;
  owner: string;
  repo: string;
  number: number;
  title: string;
  author: string;
  state: string;
  labels: string[];
  unread: number;
  updated: Instant | null;
}

export interface CorpusHandoff {
  id: string;
  space: Space;
  state: string;
  title: string;
  from: string | null;
  date: string | null;
  repo: string | null;
  branch: string | null;
  for: string | null;
  status: string | null;
  waits_for_you: boolean;
}

export interface CorpusGuide {
  id: string;
  kind: string;
  title: string;
  description: string | null;
  updated_at: Instant | null;
  sessions?: string[] | null;
  steps?: number | null;
  duration_minutes?: number | null;
  space: Space;
}

export interface CorpusNote {
  id: string;
  title: string;
  type: string;
  space: Space;
  folder: string;
  project: string | null;
  topics: string[];
  expired: boolean;
}

export interface CorpusMeal {
  id: string;
  date: LocalDay;
  time: string;
  text: string;
  space: Space;
}

export interface Corpus {
  prs: CorpusPR[];
  reviews: CorpusReview[];
  builds: CorpusBuild[];
  issues: CorpusIssue[];
  reminders: Reminder[];
  handoffs: CorpusHandoff[];
  tasks: AssistantTask[];
  guides: CorpusGuide[];
  notes: CorpusNote[];
  meals: CorpusMeal[];
  sessions: SessionSummary[];
}

export const EMPTY_CORPUS: Corpus = {
  prs: [],
  reviews: [],
  builds: [],
  issues: [],
  reminders: [],
  handoffs: [],
  tasks: [],
  guides: [],
  notes: [],
  meals: [],
  sessions: [],
};

type Source = keyof Pick<Corpus, 'reminders' | 'handoffs' | 'tasks' | 'guides' | 'sessions'> | 'dev' | 'kb' | 'meals';

const SOURCE_FEATURE: Record<Source, Feature> = {
  dev: 'dev',
  reminders: 'reminders',
  handoffs: 'handoffs',
  tasks: 'tasks',
  guides: 'guides',
  kb: 'knowledge',
  meals: 'meals',
  sessions: 'sessions',
};

interface SourceSpec {
  name: Source;
  path: string;
  query?: Record<string, string | number>;
  pick: (body: unknown) => Partial<Corpus>;
}

function list<T>(body: unknown, key: string): T[] {
  const value = (body as Record<string, unknown> | null)?.[key];
  return Array.isArray(value) ? (value as T[]) : [];
}

function sources(today: string): SourceSpec[] {
  return [
    {
      name: 'dev',
      path: '/dev',
      pick: (body) => ({
        prs: list<CorpusPR>(body, 'prs'),
        reviews: list<CorpusReview>(body, 'reviews'),
        builds: list<CorpusBuild>(body, 'builds'),
        issues: list<CorpusIssue>(body, 'issues'),
      }),
    },
    { name: 'reminders', path: '/reminders', pick: (body) => ({ reminders: list<Reminder>(body, 'reminders') }) },
    { name: 'handoffs', path: '/handoffs', pick: (body) => ({ handoffs: list<CorpusHandoff>(body, 'handoffs') }) },
    { name: 'tasks', path: '/tasks', pick: (body) => ({ tasks: list<AssistantTask>(body, 'tasks') }) },
    { name: 'guides', path: '/guides', pick: (body) => ({ guides: list<CorpusGuide>(body, 'guides') }) },
    {
      name: 'kb',
      path: '/kb/graph',
      pick: (body) => ({ notes: list<CorpusNote>((body as { graph?: unknown } | null)?.graph, 'nodes') }),
    },
    { name: 'meals', path: '/meals', query: { date: today }, pick: (body) => ({ meals: list<CorpusMeal>(body, 'meals') }) },
    {
      name: 'sessions',
      path: '/sessions',
      query: { limit: 50 },
      pick: (body) => ({ sessions: list<SessionSummary>(body, 'sessions') }),
    },
  ];
}

function fetchSource(client: HubClient, spec: SourceSpec, signal: AbortSignal): Promise<Partial<Corpus>> {
  return client.request<unknown>(spec.path, { query: spec.query, signal }).then(spec.pick);
}

/**
 * Every list, each in its own query (`['search-corpus', name]`), so one that fails or is slow
 * leaves the others searchable. `enabled` waits for the palette or Recherche to open.
 */
export function useCorpus(enabled = true): { corpus: Corpus; loading: boolean; anyData: boolean } {
  const { session } = useSession();
  const today = localDay(new Date());
  // A feature turned off on the hub is neither asked for nor searched.
  const specs = sources(today).filter((spec) => offers(SOURCE_FEATURE[spec.name]));
  return useQueries({
    queries: specs.map((spec) => ({
      queryKey: ['search-corpus', spec.name, spec.query ?? null],
      queryFn: ({ signal }: { signal: AbortSignal }) => fetchSource(hub, spec, signal),
      staleTime: 60_000,
      retry: false,
      enabled: enabled && session !== null,
    })),
    combine: combineCorpus,
  });
}

/** Outside the hook, so the query client re-runs it only when a result changes. */
function combineCorpus(results: { data?: Partial<Corpus>; isPending: boolean; fetchStatus: string }[]) {
  const corpus: Corpus = { ...EMPTY_CORPUS };
  let anyData = false;
  for (const result of results) {
    if (result.data) {
      Object.assign(corpus, result.data);
      anyData = true;
    }
  }
  return { corpus, loading: results.some((result) => result.isPending && result.fetchStatus !== 'idle'), anyData };
}
