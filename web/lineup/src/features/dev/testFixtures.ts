/** The hub's dev fixtures (`apple/Packages/HubKit/Tests/Fixtures/responses/dev*.json`), typed. */

import type { BuildDetail, CheckJob, DevActivity, Issue, PullRequest } from '../../api/dev';
import type { HandoffDraft } from '../../api/delegate';
import buildNoSteps from '../../test/responses/dev-build-no-steps.json';
import build from '../../test/responses/dev-build.json';
import checkJobPassed from '../../test/responses/dev-check-job-passed.json';
import checkJob from '../../test/responses/dev-check-job.json';
import devEmpty from '../../test/responses/dev-empty.json';
import issueRead from '../../test/responses/dev-issue-read.json';
import prAcked from '../../test/responses/dev-pr-acked.json';
import prRead from '../../test/responses/dev-pr-read.json';
import reviewTracked from '../../test/responses/dev-review-tracked.json';
import dev from '../../test/responses/dev.json';
import handoffCreated from '../../test/responses/handoff-created.json';
import handoffDraft from '../../test/responses/handoff-draft.json';
import sentToAssistant from '../../test/responses/handoff-sent-to-assistant.json';
import errorHostRefused from '../../test/responses/error-host-refused.json';

export const devFixtures = {
  dev: dev as unknown as DevActivity,
  devEmpty: devEmpty as unknown as DevActivity,
  checkJob: checkJob as unknown as CheckJob,
  checkJobPassed: checkJobPassed as unknown as CheckJob,
  build: build as unknown as BuildDetail,
  buildNoSteps: buildNoSteps as unknown as BuildDetail,
  prAcked: prAcked as unknown as { pr: PullRequest },
  prRead: prRead as unknown as { pr: PullRequest },
  reviewTracked: reviewTracked as unknown as { pr: PullRequest },
  issueRead: issueRead as unknown as { issue: Issue },
  handoffDraft: handoffDraft as unknown as HandoffDraft,
  handoffCreated: handoffCreated as unknown as { handoff: { id: string; rev: string } },
  sentToAssistant: sentToAssistant as unknown as { handoff: { id: string }; job: string; started: boolean },
  errorHostRefused: errorHostRefused as { detail: string; code: string },
};
