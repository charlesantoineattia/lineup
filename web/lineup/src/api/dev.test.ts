import { describe, expect, it } from 'vitest';
import { runStepsMove, type Build, type BuildDetail } from './dev';

function detail(build: Partial<Build>, more: Partial<BuildDetail> = {}): BuildDetail {
  return {
    build: { host: 'github', status: 'running', ...build } as Build,
    steps: [],
    ...more,
  };
}

describe('runStepsMove', () => {
  it('reads a live GitHub run again until the hub says it ended', () => {
    expect(runStepsMove(detail({}, { live: true, ended: false }))).toBe(true);
    expect(runStepsMove(detail({}, { live: true, ended: true }))).toBe(false);
  });

  it('reads a running GitHub run again while the hub has no live read yet', () => {
    expect(runStepsMove(detail({ status: 'queued' }))).toBe(true);
    expect(runStepsMove(detail({ status: 'failed' }))).toBe(false);
  });

  it('never polls an Azure DevOps run: its steps come from the PC once it ended', () => {
    expect(runStepsMove(detail({ host: 'ado' }))).toBe(false);
    expect(runStepsMove(undefined)).toBe(false);
  });
});
