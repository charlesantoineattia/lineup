/**
 * The runner engine in React: started or taken up again from the saved run, woken when a
 * countdown ends, its cues played, every step saved on the device (`savedRunStore`).
 */

import { useCallback, useEffect, useReducer, useRef } from 'react';
import type { WorkoutGuide } from '../../api/guides';
import { resumableRun, savedRunStore } from '../../shared/persoState';
import { sportCopy as copy } from './copy';
import { hush, playTone, say } from './cues';
import { amount, exerciseAt, formatDuration, nextWork, phaseLabel, timeline, type Step } from './model';
import { RunnerEngine, type Cue, type EngineState } from './runnerEngine';

function isEngineState(value: unknown): value is EngineState {
  return Boolean(value && typeof value === 'object' && 'run' in value && (value as EngineState).run?.done !== undefined);
}

function spokenDuration(seconds: number): string {
  if (seconds < 60) return copy.run.speechSeconds(seconds);
  const minutes = copy.run.speechMinutes(Math.floor(seconds / 60));
  return seconds % 60 === 0 ? minutes : `${minutes} ${seconds % 60}`;
}

export function useRunner(guide: WorkoutGuide | null, sessionIndex: number) {
  const engine = useRef<RunnerEngine | null>(null);
  const [, redraw] = useReducer((n: number) => n + 1, 0);
  const session = guide?.sessions[sessionIndex] ?? null;

  const play = useCallback(
    (cues: Cue[], steps: Step[]) => {
      if (!session) return;
      for (const cue of cues) {
        if (cue.kind === 'countdown') playTone('countdown');
        else if (cue.kind === 'complete') {
          playTone('complete');
          say(copy.run.speechComplete);
        } else {
          const step = steps[cue.index];
          if (!step) continue;
          if (step.kind === 'work') {
            playTone('work');
            const exercise = exerciseAt(session, step.circuit, step.exercise);
            if (exercise) {
              const parts = [exercise.reps ? amount({ reps: exercise.reps, duration: 0 }) : '', exercise.duration > 0 ? spokenDuration(exercise.duration) : '']
                .filter(Boolean)
                .join(', ');
              say(copy.run.speechWork(exercise.name, parts));
            }
          } else {
            playTone('rest');
            const upcoming = nextWork(steps, cue.index);
            const next = upcoming === null ? null : exerciseAt(session, steps[upcoming]!.circuit, steps[upcoming]!.exercise);
            say(next ? copy.run.speechRest(phaseLabel(step.kind), next.name) : phaseLabel(step.kind));
          }
        }
      }
    },
    [session],
  );

  const save = useCallback(() => {
    const current = engine.current;
    if (!current || !guide || !session) return;
    savedRunStore.set({
      guideId: guide.id,
      session: sessionIndex,
      sessionName: session.name,
      guideTitle: guide.title,
      index: current.state.run.index,
      total: current.steps.length,
      startedAt: current.state.run.startedAt,
      updated: current.state.run.updated,
      state: current.state,
    });
  }, [guide, session, sessionIndex]);

  // Start, or take up the saved run of this session (paused on its step).
  useEffect(() => {
    if (!guide || !session || engine.current) return;
    const steps = timeline(session);
    if (steps.length === 0) return;
    const now = Date.now();
    const saved = resumableRun(savedRunStore.get(), now);
    const resumed =
      saved && saved.guideId === guide.id && saved.session === sessionIndex && isEngineState(saved.state)
        ? RunnerEngine.resume(steps, saved.state, now)
        : null;
    if (resumed) {
      engine.current = resumed;
    } else {
      const started = RunnerEngine.start(steps, sessionIndex, now);
      engine.current = started.engine;
      play(started.cues, steps);
    }
    save();
    redraw();
  }, [guide, session, sessionIndex, play, save]);

  // Wake at the next whole second of the countdown or when the effort bar's stay ends; every
  // render schedules it again from the current time.
  useEffect(() => {
    const current = engine.current;
    if (!current) return;
    const delay = current.nextWake(Date.now());
    if (delay === null) return;
    const timer = window.setTimeout(() => {
      const cues = current.tick(Date.now());
      play(cues, current.steps);
      save();
      redraw();
    }, delay);
    return () => window.clearTimeout(timer);
  });

  useEffect(() => () => hush(), []);

  /** Runs an action on the engine at the current time, then plays, saves and redraws. */
  const act = useCallback(
    (action: (engine: RunnerEngine, now: number) => Cue[] | void) => {
      const current = engine.current;
      if (!current) return;
      const cues = action(current, Date.now()) ?? [];
      play(cues, current.steps);
      save();
      redraw();
    },
    [play, save],
  );

  return { engine: engine.current, session, act, formatDuration };
}
