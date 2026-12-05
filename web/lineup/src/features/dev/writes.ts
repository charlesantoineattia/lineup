/**
 * The Dev writes as the native `DevStore` makes them: each changes the cached `GET /dev` at once
 * (`apply`), is sent later (`send`, with one Idempotency-Key for every try) and folds the
 * server's answer back in (`settle`).
 */

import type { HubClient } from '../../api/client';
import {
  acknowledgeBuild,
  acknowledgePullRequest,
  acknowledgeRepo,
  dismissIssue,
  dismissIssuesOfRepo,
  markIssueRead,
  markPullRequestRead,
  parkPullRequest,
  stopWatchingPullRequest,
  trackReview,
  unacknowledgeBuild,
  unacknowledgePullRequest,
  unparkPullRequest,
  type AckBody,
  type Build,
  type DevActivity,
  type Issue,
  type PullRequest,
} from '../../api/dev';
import type { Host } from '../../api/types';

export interface DevWrite<T = unknown> {
  apply: (data: DevActivity) => DevActivity;
  send: (key: string) => Promise<T>;
  settle?: (data: DevActivity, answer: T) => DevActivity;
}

const nowStamp = () => new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');

export function updatePr(data: DevActivity, id: string, change: (pr: PullRequest) => PullRequest): DevActivity {
  return { ...data, prs: data.prs.map((pr) => (pr.id === id ? change(pr) : pr)) };
}

/** Puts the server's copy of a PR in place, or adds it (a review request just tracked). */
export function putPr(data: DevActivity, pr: PullRequest): DevActivity {
  const known = data.prs.some((item) => item.id === pr.id);
  return { ...data, prs: known ? data.prs.map((item) => (item.id === pr.id ? pr : item)) : [...data.prs, pr] };
}

export function putBuild(data: DevActivity, build: Build): DevActivity {
  return { ...data, builds: data.builds.map((item) => (item.id === build.id ? build : item)) };
}

function putIssue(data: DevActivity, issue: Issue): DevActivity {
  return { ...data, issues: data.issues.map((item) => (item.id === issue.id ? issue : item)) };
}

const settlePr = (data: DevActivity, answer: { pr: PullRequest }) => putPr(data, answer.pr);

export const devWrites = {
  markRead: (client: HubClient, id: string): DevWrite<{ pr: PullRequest }> => ({
    apply: (data) => updatePr(data, id, (pr) => ({ ...pr, unread: 0, changes: [] })),
    send: (key) => markPullRequestRead(client, id, key),
    settle: settlePr,
  }),

  acknowledge: (client: HubClient, id: string, body: AckBody = {}): DevWrite<{ pr: PullRequest }> => ({
    apply: (data) =>
      updatePr(data, id, (pr) => ({
        ...pr,
        ack: { until: body.until ?? null, note: body.note ?? '', at: nowStamp() },
        attention: false,
        tone: 'quiet',
      })),
    send: (key) => acknowledgePullRequest(client, id, body, key),
    settle: settlePr,
  }),

  unacknowledge: (client: HubClient, id: string): DevWrite<{ pr: PullRequest }> => ({
    apply: (data) => updatePr(data, id, (pr) => ({ ...pr, ack: null })),
    send: (key) => unacknowledgePullRequest(client, id, key),
    settle: settlePr,
  }),

  acknowledgeRepo: (client: HubClient, repo: string, host: Host): DevWrite<{ prs: PullRequest[] }> => ({
    apply: (data) => ({
      ...data,
      prs: data.prs.map((pr) =>
        pr.repo === repo && pr.host === host && pr.attention
          ? { ...pr, ack: { until: null, note: '', at: nowStamp() }, attention: false, tone: 'quiet' }
          : pr,
      ),
    }),
    send: (key) => acknowledgeRepo(client, repo, host, key),
    settle: (data, answer) => answer.prs.reduce(putPr, data),
  }),

  park: (client: HubClient, id: string, why: string | null): DevWrite<{ pr: PullRequest }> => ({
    apply: (data) => updatePr(data, id, (pr) => ({ ...pr, parked: { at: nowStamp(), why } })),
    send: (key) => parkPullRequest(client, id, why, key),
    settle: settlePr,
  }),

  unpark: (client: HubClient, id: string): DevWrite<{ pr: PullRequest }> => ({
    apply: (data) => updatePr(data, id, (pr) => ({ ...pr, parked: null })),
    send: (key) => unparkPullRequest(client, id, key),
    settle: settlePr,
  }),

  stopWatching: (client: HubClient, id: string): DevWrite<void> => ({
    apply: (data) => ({ ...data, prs: data.prs.filter((pr) => pr.id !== id) }),
    send: (key) => stopWatchingPullRequest(client, id, key),
  }),

  track: (client: HubClient, id: string): DevWrite<{ pr: PullRequest }> => ({
    apply: (data) => ({ ...data, reviews: data.reviews.filter((review) => review.id !== id) }),
    send: (key) => trackReview(client, id, key),
    settle: settlePr,
  }),

  acknowledgeRun: (client: HubClient, id: string, note: string | null): DevWrite<{ build: Build }> => ({
    apply: (data) => ({
      ...data,
      builds: data.builds.map((run) =>
        run.id === id
          ? { ...run, ack: { until: null, note: note ?? '', at: nowStamp() }, attention: false, tone: 'quiet' }
          : run,
      ),
    }),
    send: (key) => acknowledgeBuild(client, id, note, key),
    settle: (data, answer) => putBuild(data, answer.build),
  }),

  unacknowledgeRun: (client: HubClient, id: string): DevWrite<{ build: Build }> => ({
    apply: (data) => ({ ...data, builds: data.builds.map((run) => (run.id === id ? { ...run, ack: null } : run)) }),
    send: (key) => unacknowledgeBuild(client, id, key),
    settle: (data, answer) => putBuild(data, answer.build),
  }),

  markIssueRead: (client: HubClient, id: string): DevWrite<{ issue: Issue }> => ({
    apply: (data) => ({
      ...data,
      issues: data.issues.map((issue) => (issue.id === id ? { ...issue, unread: 0, changes: [] } : issue)),
    }),
    send: (key) => markIssueRead(client, id, key),
    settle: (data, answer) => putIssue(data, answer.issue),
  }),

  dismissIssue: (client: HubClient, id: string): DevWrite<void> => ({
    apply: (data) => ({ ...data, issues: data.issues.filter((issue) => issue.id !== id) }),
    send: (key) => dismissIssue(client, id, key),
  }),

  /** `repo` is `owner/name`. */
  dismissIssuesOfRepo: (client: HubClient, repo: string): DevWrite<void> => ({
    apply: (data) => ({ ...data, issues: data.issues.filter((issue) => `${issue.owner}/${issue.repo}` !== repo) }),
    send: (key) => dismissIssuesOfRepo(client, repo, key),
  }),
};
