import { describe, expect, it } from 'vitest';
import { fixtures } from '../../test/fixtures';
import {
  amount,
  circuitRest,
  draftFromRun,
  effortHue,
  effortWord,
  estimateLabel,
  finalized,
  focus,
  formatDuration,
  isCompleted,
  nextSessionIndex,
  plannedCircuits,
  repsDisplay,
  roundsDone,
  settingEffort,
  tapRound,
  timeline,
  toggleQuickNote,
  weekStart,
  weekTitle,
} from './model';
import { RunnerEngine } from './runnerEngine';

const NB = ' ';
const guide = fixtures.guideWorkout.guide;
const seanceA = guide.sessions[0]!;

describe('the ported timeline', () => {
  it('lays out Séance A as the native Timeline does', () => {
    const steps = timeline(seanceA);
    expect(steps.map((s) => `${s.kind}:${s.seconds}`)).toEqual([
      'prepare:10',
      'work:45',
      'rest:10',
      'work:45',
      'circuit-rest:30',
      // Circuit principal, round 1 (Développé épaules' own rest is not used after the last exercise)
      'work:0',
      'rest:20',
      'work:0',
      'rest:20',
      'work:40',
      'rest:20',
      'work:0',
      'round-rest:90',
      'work:0',
      'rest:20',
      'work:0',
      'rest:20',
      'work:40',
      'rest:20',
      'work:0',
      'round-rest:90',
      'work:0',
      'rest:20',
      'work:0',
      'rest:20',
      'work:40',
      'rest:20',
      'work:0',
    ]);
    expect(steps[13]).toMatchObject({ circuit: 1, round: 2, exercise: 0 });
  });

  it('shows the upcoming exercise during a rest, and nothing after the last', () => {
    const steps = timeline(seanceA);
    expect(focus(steps, 2)).toEqual({ shown: 3, then: 5, upcoming: true });
    expect(focus(steps, 5)).toEqual({ shown: 5, then: 7, upcoming: false });
    expect(focus(steps, steps.length - 1).then).toBeNull();
  });

  it('estimates and words a session', () => {
    expect(estimateLabel(seanceA)).toBe(`~${Math.round((10 + 45 + 10 + 45 + 30 + 3 * (45 + 20 + 45 + 20 + 40 + 20 + 45) + 180) / 60)}${NB}min`);
    expect(formatDuration(90)).toBe(`1${NB}min${NB}30`);
    expect(formatDuration(40)).toBe(`40${NB}s`);
    expect(amount({ reps: '12', duration: 0 })).toBe('12 répétitions');
    expect(amount({ reps: '', duration: 40 })).toBe(`40${NB}s`);
    expect(circuitRest(seanceA.circuits[1]!)).toBe(`repos 20${NB}s entre exercices · 1${NB}min${NB}30 entre tours`);
    expect(repsDisplay('10 par bras')).toEqual({ value: '10', unit: 'par bras', isCount: true });
    expect(repsDisplay('8 à 10')).toEqual({ value: '8 à 10', unit: '', isCount: false });
    expect(repsDisplay('')).toEqual({ value: 'Go', unit: '', isCount: false });
  });

  it('picks the session after the latest one done', () => {
    expect(nextSessionIndex(guide, null)).toBe(0);
    expect(nextSessionIndex(guide, 'Séance A')).toBe(1);
    expect(nextSessionIndex(guide, 'Séance B')).toBe(0);
    expect(nextSessionIndex(guide, 'Ancienne')).toBe(0);
  });
});

describe('efforts, rounds and drafts', () => {
  it('rates, words and colours an effort', () => {
    expect(effortWord(1)).toBe('Très facile');
    expect(effortWord(8)).toBe('Dur');
    expect(effortWord(10)).toBe('À bloc');
    expect(effortHue(1)).toBe(140);
    expect(effortHue(10)).toBe(0);
    expect(settingEffort([{ round: 2, rpe: 5, note: '' }], 1, 7, ' ')).toEqual([
      { round: 1, rpe: 7, note: '' },
      { round: 2, rpe: 5, note: '' },
    ]);
    expect(settingEffort([{ round: 1, rpe: 7, note: '' }], 1, null, '')).toEqual([]);
    expect(toggleQuickNote('Ça tire', 'Douleur')).toBe('Ça tire, Douleur');
    expect(toggleQuickNote('Ça tire, douleur', 'Douleur')).toBe('Ça tire');
  });

  it('counts a round once its last exercise is done', () => {
    const steps = timeline(seanceA);
    // Warm-up both done, main round 1 fully done, round 2 up to Gainage.
    const done = new Set([1, 3, 5, 7, 9, 11, 13, 15, 17]);
    expect(roundsDone(seanceA, steps, done)).toEqual([1, 1]);
    const draft = draftFromRun(seanceA, steps, done, { '1:0': [{ round: 1, rpe: 6, note: '' }] });
    expect(draft[1]).toMatchObject({ rounds_done: 1, rounds_planned: 3 });
    expect(draft[0]!.exercises[0]).toMatchObject({ reps: '45 s', done: true });
    expect(draft[1]!.exercises[0]!.efforts).toEqual([{ round: 1, rpe: 6, note: '' }]);
    expect(isCompleted(draft)).toBe(false);
    expect(isCompleted(plannedCircuits(seanceA))).toBe(true);
  });

  it('drops the efforts of rounds no longer done, and taps rounds like the native pills', () => {
    const circuits = plannedCircuits(seanceA);
    circuits[1]!.rounds_done = 1;
    circuits[1]!.exercises[0]!.efforts = [
      { round: 1, rpe: 6, note: '' },
      { round: 2, rpe: 7, note: '' },
    ];
    expect(finalized(circuits)[1]!.exercises[0]!.efforts).toEqual([{ round: 1, rpe: 6, note: '' }]);
    expect(tapRound(2, 2, 3)).toBe(1);
    expect(tapRound(2, 3, 3)).toBe(3);
    expect(tapRound(2, 4, 3)).toBe(2);
  });

  it('names weeks from Monday', () => {
    expect(weekStart('2026-11-26')).toBe('2026-11-23');
    expect(weekTitle('2026-11-23', '2026-11-26')).toBe('Cette semaine');
    expect(weekTitle('2026-11-16', '2026-11-26')).toBe('Semaine dernière');
    expect(weekTitle('2026-11-09', '2026-11-26')).toBe('Semaine du 9 nov.');
  });
});

describe('the runner engine', () => {
  const steps = timeline(seanceA);
  const t0 = 1_000_000;

  it('counts down, ends a countdown by itself and plays the 3-2-1', () => {
    const { engine, cues } = RunnerEngine.start(steps, 0, t0);
    expect(cues).toEqual([{ kind: 'enter', index: 0 }]);
    expect(engine.remaining(t0 + 4000)).toBe(6000);
    expect(engine.tick(t0 + 7100)).toEqual([{ kind: 'countdown', second: 3 }]);
    expect(engine.tick(t0 + 10_000)).toEqual([{ kind: 'enter', index: 1 }]);
    expect(engine.state.run.index).toBe(1);
  });

  it('pauses and resumes the clock', () => {
    const { engine } = RunnerEngine.start(steps, 0, t0);
    engine.pause(t0 + 3000);
    expect(engine.isPaused).toBe(true);
    expect(engine.tick(t0 + 60_000)).toEqual([]);
    engine.resumeClock(t0 + 60_000);
    expect(engine.remaining(t0 + 61_000)).toBe(6000);
  });

  it('marks a reps step done, shows the effort bar through the rest, and rates it', () => {
    const { engine } = RunnerEngine.start(steps, 0, t0);
    engine.jump(5, t0);
    expect(engine.step).toMatchObject({ kind: 'work', seconds: 0 });
    engine.next(t0 + 30_000);
    expect(engine.state.run.done).toEqual([5]);
    expect(engine.state.prompt).toMatchObject({ circuit: 1, exercise: 0, round: 1, leavesAt: null });
    engine.ratePrompt(7, '', t0 + 31_000);
    expect(engine.effort(1, 0, 1)).toEqual({ round: 1, rpe: 7, note: '' });
    // The next work step clears the bar.
    engine.next(t0 + 32_000);
    expect(engine.state.prompt).toBeNull();
  });

  it('finishes past the last step as completed, or stopped with Fin', () => {
    const { engine } = RunnerEngine.start(steps, 0, t0);
    engine.jump(steps.length - 1, t0);
    expect(engine.next(t0 + 1000)).toEqual([{ kind: 'complete' }]);
    expect(engine.state.finished).toEqual({ at: t0 + 1000, outcome: 'completed' });
    const other = RunnerEngine.start(steps, 0, t0).engine;
    other.finish(t0 + 5000);
    expect(other.state.finished?.outcome).toBe('stopped');
  });

  it('takes a saved run up again, paused on its step', () => {
    const { engine } = RunnerEngine.start(steps, 0, t0);
    engine.tick(t0 + 10_000);
    const saved = JSON.parse(JSON.stringify(engine.state));
    const resumed = RunnerEngine.resume(steps, saved, t0 + 3_600_000)!;
    expect(resumed.state.run.index).toBe(1);
    expect(resumed.isPaused).toBe(true);
    expect(resumed.remaining(t0 + 3_600_000)).toBe(45_000);
  });
});
