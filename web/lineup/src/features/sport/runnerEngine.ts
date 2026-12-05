/**
 * The runner's state machine over the timeline (the native `WorkoutEngine`), with no clock of
 * its own: every call takes `now` (epoch ms), so tests drive it step by step. A countdown step
 * keeps the instant it ends; a pause stores the time left and a resume recomputes the end.
 * Calls answer the cues to play (a step entered, 3-2-1, the end), never played here.
 */

import { effortOf, isRest, refKey, settingEffort, type Efforts, type Step } from './model';

export const PROMPT_WINDOW_MS = 8000;

export interface RunCore {
  session: number;
  index: number;
  /** The timeline indices of the work steps done. */
  done: number[];
  efforts: Efforts;
  startedAt: number;
  updated: number;
}

export interface Prompt {
  step: number;
  circuit: number;
  exercise: number;
  round: number;
  /** null while it lasts until the next work step. */
  leavesAt: number | null;
  pausedLeft: number | null;
}

export interface Finished {
  at: number;
  outcome: 'completed' | 'stopped';
}

export interface EngineState {
  run: RunCore;
  stepEndsAt: number | null;
  pausedRemaining: number | null;
  /** The current countdown's full length in ms, added rest included. */
  stepLength: number;
  stepStartedAt: number;
  prompt: Prompt | null;
  finished: Finished | null;
}

export type Cue = { kind: 'enter'; index: number } | { kind: 'countdown'; second: number } | { kind: 'complete' };

export class RunnerEngine {
  state: EngineState;
  private lastCountdown: number | null = null;

  constructor(
    readonly steps: Step[],
    state: EngineState,
  ) {
    this.state = state;
  }

  /** A new run on step 0, its cues played. */
  static start(steps: Step[], session: number, now: number): { engine: RunnerEngine; cues: Cue[] } {
    const engine = new RunnerEngine(steps, {
      run: { session, index: 0, done: [], efforts: {}, startedAt: now, updated: now },
      stepEndsAt: null,
      pausedRemaining: null,
      stepLength: 0,
      stepStartedAt: now,
      prompt: null,
      finished: null,
    });
    return { engine, cues: engine.enter(0, now, true) };
  }

  /**
   * A saved run taken up again, fitted to the programme as it is now (shortened since: the
   * step is clamped, what points past the end dropped), paused on its step; or back on its
   * Bilan when it had ended.
   */
  static resume(steps: Step[], saved: EngineState, now: number): RunnerEngine | null {
    if (steps.length === 0) return null;
    const run: RunCore = {
      ...saved.run,
      index: Math.min(Math.max(saved.run.index, 0), steps.length - 1),
      done: saved.run.done.filter((i) => steps[i]?.kind === 'work'),
    };
    const engine = new RunnerEngine(steps, { ...saved, run, prompt: null });
    if (saved.finished) return engine;
    engine.enter(run.index, now, false);
    if (engine.step?.seconds) {
      // Back where it was: the time left of the saved countdown, else the whole step.
      const left = saved.pausedRemaining ?? (saved.stepEndsAt !== null ? Math.max(0, saved.stepEndsAt - saved.run.updated) : null);
      engine.state.stepEndsAt = null;
      engine.state.pausedRemaining = left !== null && left > 0 ? left : engine.state.stepLength;
    }
    return engine;
  }

  get step(): Step | null {
    return this.steps[this.state.run.index] ?? null;
  }

  get isPaused(): boolean {
    return this.state.pausedRemaining !== null;
  }

  remaining(now: number): number | null {
    if (this.state.pausedRemaining !== null) return this.state.pausedRemaining;
    return this.state.stepEndsAt === null ? null : Math.max(0, this.state.stepEndsAt - now);
  }

  /** The elapsed share of the countdown, 0 to 1; 1 on a reps step. */
  elapsedFraction(now: number): number {
    const left = this.remaining(now);
    if (left === null || this.state.stepLength <= 0) return 1;
    return Math.min(Math.max(1 - left / this.state.stepLength, 0), 1);
  }

  /** How much of the effort bar's stay is left, 1 to 0. */
  promptLeft(now: number): number {
    const prompt = this.state.prompt;
    if (!prompt) return 0;
    if (prompt.pausedLeft !== null) return prompt.pausedLeft / PROMPT_WINDOW_MS;
    if (prompt.leavesAt !== null) return Math.min(Math.max((prompt.leavesAt - now) / PROMPT_WINDOW_MS, 0), 1);
    return 1 - this.elapsedFraction(now);
  }

  pause(now: number): void {
    const { stepEndsAt, prompt } = this.state;
    if (stepEndsAt === null) return;
    this.state.pausedRemaining = Math.max(0, stepEndsAt - now);
    this.state.stepEndsAt = null;
    if (prompt && prompt.leavesAt !== null) {
      this.state.prompt = { ...prompt, pausedLeft: Math.max(0, prompt.leavesAt - now), leavesAt: null };
    }
  }

  resumeClock(now: number): void {
    const { pausedRemaining, prompt } = this.state;
    if (pausedRemaining === null) return;
    this.state.stepEndsAt = now + pausedRemaining;
    this.state.pausedRemaining = null;
    if (prompt && prompt.pausedLeft !== null) {
      this.state.prompt = { ...prompt, leavesAt: now + prompt.pausedLeft, pausedLeft: null };
    }
  }

  togglePause(now: number): void {
    if (this.isPaused) this.resumeClock(now);
    else this.pause(now);
  }

  /** "Exercice suivant", or "Fait, exercice suivant": a work step counts as done. */
  next(now: number): Cue[] {
    return this.advance(true, now, true);
  }

  /** "Passer cet exercice": on, this one not done. */
  skip(now: number): Cue[] {
    return this.advance(false, now, true);
  }

  previous(now: number): Cue[] {
    if (this.state.finished || this.state.run.index <= 0) return [];
    return this.move(this.state.run.index - 1, now, true);
  }

  jump(index: number, now: number): Cue[] {
    if (this.state.finished || !this.steps[index] || index === this.state.run.index) return [];
    return this.move(index, now, true);
  }

  /** "Ajouter 30 s de repos", during a rest only. */
  addRest(now: number, ms = 30_000): void {
    const step = this.step;
    if (!step || !isRest(step.kind)) return;
    if (this.state.stepEndsAt !== null) this.state.stepEndsAt += ms;
    else if (this.state.pausedRemaining !== null) this.state.pausedRemaining += ms;
    else return;
    this.state.stepLength += ms;
    this.lastCountdown = null;
    this.touch(now);
  }

  /** "Fin", then "Terminer": stopped early, on to the Bilan. */
  finish(now: number): void {
    this.end('stopped', now);
  }

  /** The effort bar's rating of the round it shows. */
  ratePrompt(rpe: number | null, note: string, now: number): void {
    const prompt = this.state.prompt;
    if (!prompt) return;
    this.rate(prompt.circuit, prompt.exercise, prompt.round, rpe, note, now);
  }

  dismissPrompt(): void {
    this.state.prompt = null;
  }

  rate(circuit: number, exercise: number, round: number, rpe: number | null, note: string, now: number): void {
    const key = refKey(circuit, exercise);
    const list = settingEffort(this.state.run.efforts[key] ?? [], round, rpe, note);
    const efforts = { ...this.state.run.efforts };
    if (list.length === 0) delete efforts[key];
    else efforts[key] = list;
    this.state.run = { ...this.state.run, efforts };
    // A finished run keeps its end as `updated`.
    if (!this.state.finished) this.touch(now);
  }

  effort(circuit: number, exercise: number, round: number) {
    return effortOf(this.state.run.efforts[refKey(circuit, exercise)] ?? [], round);
  }

  /** The rounds done but not rated, in timeline order. */
  unrated(): { step: number; circuit: number; exercise: number; round: number }[] {
    const done = new Set(this.state.run.done);
    return this.steps.flatMap((step, i) =>
      step.kind === 'work' && done.has(i) && !this.effort(step.circuit, step.exercise, step.round)
        ? [{ step: i, circuit: step.circuit, exercise: step.exercise, round: step.round }]
        : [],
    );
  }

  /** Ends what ran out and plays the 3-2-1; the caller wakes it at `nextWake`. */
  tick(now: number): Cue[] {
    const cues: Cue[] = [];
    const prompt = this.state.prompt;
    if (prompt?.leavesAt !== null && prompt?.leavesAt !== undefined && prompt.leavesAt <= now) this.state.prompt = null;
    let caughtUp = false;
    while (!this.state.finished && this.state.stepEndsAt !== null && this.state.stepEndsAt - now <= 20) {
      const ends = this.state.stepEndsAt;
      const catchingUp = now - ends > 1000;
      cues.push(...this.advance(true, catchingUp ? ends : now, !catchingUp));
      caughtUp ||= catchingUp;
    }
    if (caughtUp && !this.state.finished) cues.push({ kind: 'enter', index: this.state.run.index });
    const left = this.remaining(now);
    if (left !== null && this.state.stepEndsAt !== null) {
      const second = Math.ceil(left / 1000);
      if (second >= 1 && second <= 3 && this.state.stepLength > 3000 && this.lastCountdown !== second && left > (second - 0.5) * 1000) {
        this.lastCountdown = second;
        cues.push({ kind: 'countdown', second });
      }
    }
    return cues;
  }

  /** Ms until the next tick is needed, or null when nothing moves by itself. */
  nextWake(now: number): number | null {
    const wakes: number[] = [];
    if (this.state.stepEndsAt !== null) {
      const left = Math.max(0, this.state.stepEndsAt - now);
      const toSecond = left % 1000;
      wakes.push(toSecond > 10 ? toSecond : Math.min(1000, left));
    }
    if (this.state.prompt?.leavesAt !== null && this.state.prompt?.leavesAt !== undefined) wakes.push(Math.max(0, this.state.prompt.leavesAt - now));
    return wakes.length ? Math.max(Math.min(...wakes), 10) : null;
  }

  // --- Stepping

  private touch(now: number) {
    this.state.run = { ...this.state.run, updated: now };
  }

  private advance(markingDone: boolean, now: number, cue: boolean): Cue[] {
    if (this.state.finished) return [];
    const index = this.state.run.index;
    const current = this.steps[index];
    if (!current) return [];
    if (markingDone && current.kind === 'work') {
      if (!this.state.run.done.includes(index)) this.state.run = { ...this.state.run, done: [...this.state.run.done, index] };
      const following = this.steps[index + 1];
      this.state.prompt = {
        step: index,
        circuit: current.circuit,
        exercise: current.exercise,
        round: current.round,
        leavesAt: following && isRest(following.kind) ? null : now + PROMPT_WINDOW_MS,
        pausedLeft: null,
      };
      this.touch(now);
    }
    if (index >= this.steps.length - 1) return this.end('completed', now);
    return this.move(index + 1, now, cue);
  }

  private move(index: number, now: number, cue: boolean): Cue[] {
    this.state.run = { ...this.state.run, index, updated: now };
    return this.enter(index, now, cue);
  }

  private enter(index: number, now: number, cue: boolean): Cue[] {
    const step = this.steps[index];
    if (!step) return [];
    this.state.pausedRemaining = null;
    if (step.seconds > 0) {
      this.state.stepLength = step.seconds * 1000;
      this.state.stepEndsAt = now + this.state.stepLength;
    } else {
      this.state.stepLength = 0;
      this.state.stepEndsAt = null;
    }
    this.state.stepStartedAt = now;
    this.lastCountdown = null;
    const prompt = this.state.prompt;
    if (prompt && prompt.pausedLeft !== null) {
      this.state.prompt = { ...prompt, leavesAt: now + prompt.pausedLeft, pausedLeft: null };
    }
    if (step.kind === 'work' && this.state.prompt?.leavesAt === null) this.state.prompt = null;
    return cue ? [{ kind: 'enter', index }] : [];
  }

  private end(outcome: Finished['outcome'], now: number): Cue[] {
    this.state.finished = { at: now, outcome };
    this.state.prompt = null;
    this.state.stepEndsAt = null;
    this.state.pausedRemaining = null;
    this.touch(now);
    return outcome === 'completed' ? [{ kind: 'complete' }] : [];
  }
}
