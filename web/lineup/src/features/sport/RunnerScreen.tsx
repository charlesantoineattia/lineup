/**
 * The workout runner (DESIGN §7.3) at `/workout/<guide>/<session>`, adapted to a computer: a
 * dark layer over the window (not a modal: the keys work), the ring on the left, the exercise,
 * "Ensuite", the effort bar and the controls on the right. Space pauses, Enter marks a reps
 * step done, ← → move, Escape asks to end, 1 to 9 and 0 rate the round just done.
 */

import { useQuery } from '@tanstack/react-query';
import { useState, type CSSProperties } from 'react';
import { Link, useNavigate, useParams } from 'react-router';
import { guideQuery, isWorkout, type Circuit, type Exercise, type WorkoutGuide, type WorkoutSession } from '../../api/guides';
import { guideImagePath } from '../../api/images';
import { hub } from '../../api/hub';
import { paths } from '../../app/links';
import { ConfirmDialog, Dialog } from '../../design/Dialog';
import { HubImage } from '../../design/HubImage';
import { Icon } from '../../design/Icon';
import { commonCopy } from '../../shared/copy';
import { elapsed } from '../../shared/format';
import { useNow } from '../../shared/hooks';
import { useScreenKeys } from '../../shared/keys';
import { useToast } from '../../shared/toast';
import { Bilan } from './Bilan';
import { sportCopy as copy } from './copy';
import { soundStore } from './cues';
import { ExerciseSheet } from './ExerciseSheet';
import {
  amount,
  amountAndLoad,
  circuitName,
  cue,
  exerciseAt,
  focus,
  formatDuration,
  isRest,
  phaseLabel,
  repsDisplay,
  rpeForDigit,
  type Step,
} from './model';
import { EffortSheet, EffortTrack, SportSkeleton } from './parts';
import type { RunnerEngine } from './runnerEngine';
import { useRunner } from './useRunner';
import './runner.css';

export function RunnerScreen() {
  const { guideId = '', session: sessionParam = '' } = useParams();
  const sessionIndex = /^\d+$/.test(sessionParam) ? Number(sessionParam) : -1;
  const query = useQuery({ ...guideQuery(hub, guideId), enabled: Boolean(guideId) });
  const guide = query.data && isWorkout(query.data.guide) ? query.data.guide : null;
  const session = guide?.sessions[sessionIndex] ?? null;

  if (!query.data) {
    return (
      <div className="runner runner--empty" data-phase="prepare">
        {query.error ? (
          <RunnerEmpty text={copy.run.missingSession} guideId={null} />
        ) : (
          <div className="runner__loading">
            <SportSkeleton rows={4} />
          </div>
        )}
      </div>
    );
  }
  if (!guide || !session || session.circuits.every((circuit) => circuit.exercises.length === 0)) {
    return (
      <div className="runner runner--empty" data-phase="prepare">
        <RunnerEmpty text={copy.run.missingSession} guideId={guide?.id ?? null} />
      </div>
    );
  }
  return <Runner guide={guide} sessionIndex={sessionIndex} />;
}

function RunnerEmpty({ text, guideId }: { text: string; guideId: string | null }) {
  return (
    <div className="runner__empty">
      <p>{text}</p>
      <Link className="button" to={guideId ? paths.guide(guideId) : paths.sport()}>
        {copy.run.end}
      </Link>
    </div>
  );
}

type Sheet = { kind: 'end' } | { kind: 'outline' } | { kind: 'effort' } | { kind: 'exercise'; exercise: Exercise; circuit: Circuit };

function Runner({ guide, sessionIndex }: { guide: WorkoutGuide; sessionIndex: number }) {
  const navigate = useNavigate();
  const toast = useToast();
  const { engine, session, act } = useRunner(guide, sessionIndex);
  const now = useNow(250).getTime();
  const sound = soundStore.use();
  const [sheet, setSheet] = useState<Sheet | null>(null);

  const step = engine?.step ?? null;
  const finished = engine?.state.finished ?? null;
  const reps = step?.kind === 'work' && step.seconds === 0;

  const rate = (rpe: number) => {
    act((e, at) => e.ratePrompt(rpe, '', at));
    toast.show({ text: copy.toast.effortSaved });
  };

  useScreenKeys(({ key, mod, event }) => {
    if (!engine || finished || mod) return false;
    const onButton = event.target instanceof HTMLButtonElement;
    if ((key === ' ' || key === 'Enter') && onButton) return false;
    if (key === ' ') {
      if (reps) act((e, at) => e.next(at));
      else act((e, at) => e.togglePause(at));
      return true;
    }
    if (key === 'Enter') {
      if (reps) act((e, at) => e.next(at));
      return reps;
    }
    if (key === 'ArrowRight') {
      act((e, at) => e.next(at));
      return true;
    }
    if (key === 'ArrowLeft') {
      act((e, at) => e.previous(at));
      return true;
    }
    if (key === 'Escape') {
      setSheet({ kind: 'end' });
      return true;
    }
    const digit = rpeForDigit(key);
    if (digit !== null && engine.state.prompt) {
      rate(digit);
      return true;
    }
    return false;
  });

  if (!engine || !session) {
    return (
      <div className="runner" data-phase="prepare">
        <div className="runner__loading">
          <SportSkeleton rows={4} />
        </div>
      </div>
    );
  }

  if (finished) {
    return (
      <div className="runner runner--bilan" data-phase={finished.outcome === 'completed' ? 'work' : 'prepare'}>
        <Bilan guide={guide} session={session} engine={engine} onDone={() => void navigate(paths.guide(guide.id))} />
      </div>
    );
  }

  const steps = engine.steps;
  const index = engine.state.run.index;
  const current = steps[index]!;
  const circuit = session.circuits[current.circuit]!;
  const shown = focus(steps, index);
  const shownStep = shown.shown === null ? null : steps[shown.shown]!;
  const shownExercise = shownStep ? exerciseAt(session, shownStep.circuit, shownStep.exercise) : null;
  const thenStep = shown.then === null ? null : steps[shown.then]!;
  const thenExercise = thenStep ? exerciseAt(session, thenStep.circuit, thenStep.exercise) : null;
  const prompt = engine.state.prompt;
  const promptExercise = prompt ? exerciseAt(session, prompt.circuit, prompt.exercise) : null;
  const paused = engine.isPaused;

  return (
    <div className="runner" data-phase={current.kind === 'work' ? 'work' : isRest(current.kind) ? 'rest' : 'prepare'}>
      <h1 className="visually-hidden">{`${guide.title} · ${session.name}`}</h1>
      <header className="runner__top">
        <button type="button" className="runner__text-button" onClick={() => setSheet({ kind: 'end' })}>
          {copy.run.end}
        </button>
        <div
          className="runner__progress"
          role="progressbar"
          aria-label={copy.run.progress(index + 1, steps.length)}
          aria-valuemin={0}
          aria-valuemax={steps.length}
          aria-valuenow={index}
        >
          <span style={{ '--progress': `${(index / steps.length) * 100}%` } as CSSProperties} />
        </div>
        <button type="button" className="runner__icon-button" aria-label={copy.run.outline} title={copy.run.outline} onClick={() => setSheet({ kind: 'outline' })}>
          <Icon name="list" size={20} />
        </button>
        <button
          type="button"
          className="runner__icon-button"
          aria-label={sound ? copy.run.soundMute : copy.run.soundUnmute}
          title={sound ? copy.run.soundMute : copy.run.soundUnmute}
          aria-pressed={!sound}
          onClick={() => soundStore.set(!sound)}
        >
          <Icon name={sound ? 'speaker' : 'speakerOff'} size={20} />
        </button>
      </header>

      <div className="runner__body">
        <div className="runner__ring-column">
          <p className="runner__chips">
            {circuit.name ? (
              <span className="runner-chip">
                <Icon name="repeat" size={12} />
                {circuit.name}
              </span>
            ) : null}
            {circuit.rounds > 1 ? <span className="runner-chip">{copy.run.chipRound(current.round, circuit.rounds)}</span> : null}
            <span className="runner-chip">{copy.run.chipPosition(position(session, current), countExercises(session))}</span>
          </p>
          <PhaseRing engine={engine} step={current} session={session} now={now} paused={paused} />
        </div>

        <div className="runner__info-column">
          {shownExercise && shownStep ? (
            <button
              type="button"
              className="runner-exercise"
              onClick={() => setSheet({ kind: 'exercise', exercise: shownExercise, circuit: session.circuits[shownStep.circuit]! })}
              title={copy.run.exerciseHint}
            >
              {shown.upcoming ? <span className="runner-chip runner-chip--tint">{copy.run.upcoming}</span> : null}
              <span className="runner-exercise__name">{shownExercise.name}</span>
              {amountAndLoad(shownExercise) ? <span className="runner-exercise__amount">{amountAndLoad(shownExercise)}</span> : null}
              {cue(shownExercise) ? <span className="runner-exercise__cue">{cue(shownExercise)}</span> : null}
              {guideImagePath(shownExercise.image) ? (
                <HubImage path={guideImagePath(shownExercise.image)} alt={shownExercise.name} className="runner-exercise__image" />
              ) : null}
            </button>
          ) : null}
          <p className="runner__then">
            {thenExercise ? (
              copy.run.then([thenExercise.name, amount(thenExercise)].filter(Boolean).join(' · '))
            ) : shownExercise ? (
              copy.run.last
            ) : null}
          </p>

          {prompt && promptExercise ? (
            <div className="effort-bar" role="group" aria-label={copy.run.effortTitle(promptExercise.name, prompt.round, session.circuits[prompt.circuit]!.rounds)}>
              <div className="effort-bar__head">
                <span className="effort-bar__title">
                  {copy.run.effortTitle(promptExercise.name, prompt.round, session.circuits[prompt.circuit]!.rounds)}
                </span>
                <button type="button" className="runner__text-button" onClick={() => setSheet({ kind: 'effort' })}>
                  {copy.run.effortMore}
                </button>
                <button
                  type="button"
                  className="runner__icon-button"
                  aria-label={copy.run.effortDismiss}
                  onClick={() => act((e) => e.dismissPrompt())}
                >
                  <Icon name="close" size={14} />
                </button>
              </div>
              <EffortTrack
                value={engine.effort(prompt.circuit, prompt.exercise, prompt.round)?.rpe ?? null}
                onCommit={rate}
                label={copy.effort.track}
              />
              <span className="effort-bar__drain" style={{ '--left': engine.promptLeft(now) } as CSSProperties} aria-hidden="true" />
            </div>
          ) : null}

          <div className="runner__controls">
            <button
              type="button"
              className="runner-control"
              aria-label={copy.run.previous}
              title={copy.run.previous}
              disabled={index === 0}
              onClick={() => act((e, at) => e.previous(at))}
            >
              <Icon name="previous" size={22} />
            </button>
            {reps ? (
              <button type="button" className="runner-control runner-control--main" aria-label={copy.run.done} title={copy.run.done} onClick={() => act((e, at) => e.next(at))}>
                <Icon name="check" size={34} />
              </button>
            ) : (
              <button
                type="button"
                className="runner-control runner-control--main"
                aria-label={paused ? copy.run.play : copy.run.pause}
                title={paused ? copy.run.play : copy.run.pause}
                onClick={() => act((e, at) => e.togglePause(at))}
              >
                <Icon name={paused ? 'play' : 'pause'} size={32} />
              </button>
            )}
            <button type="button" className="runner-control" aria-label={copy.run.next} title={copy.run.next} onClick={() => act((e, at) => e.next(at))}>
              <Icon name="next" size={22} />
            </button>
          </div>
          <div className="runner__secondary">
            {current.kind === 'work' ? (
              <button type="button" className="runner__text-button" onClick={() => act((e, at) => e.skip(at))}>
                {copy.run.skip}
              </button>
            ) : null}
            {isRest(current.kind) ? (
              <button type="button" className="runner__text-button" onClick={() => act((e, at) => e.addRest(at))}>
                {copy.run.addRest}
              </button>
            ) : null}
          </div>
          <p className="runner__keys">{copy.run.keys}</p>
        </div>
      </div>

      {sheet?.kind === 'end' ? (
        <ConfirmDialog
          title={copy.run.endTitle}
          confirm={copy.run.endConfirm}
          cancel={copy.run.endContinue}
          destructive={false}
          onCancel={() => setSheet(null)}
          onConfirm={() => {
            setSheet(null);
            act((e, at) => e.finish(at));
          }}
        />
      ) : null}
      {sheet?.kind === 'outline' ? (
        <Outline
          session={session}
          steps={steps}
          index={index}
          done={engine.state.run.done}
          onClose={() => setSheet(null)}
          onJump={(target) => {
            setSheet(null);
            act((e, at) => e.jump(target, at));
          }}
        />
      ) : null}
      {sheet?.kind === 'effort' && prompt && promptExercise ? (
        <EffortSheet
          title={copy.run.effortTitle(promptExercise.name, prompt.round, session.circuits[prompt.circuit]!.rounds)}
          initial={(() => {
            const value = engine.effort(prompt.circuit, prompt.exercise, prompt.round);
            return value ? { rpe: value.rpe, note: value.note } : null;
          })()}
          onClose={() => setSheet(null)}
          onSave={(rpe, note) => {
            act((e, at) => e.ratePrompt(rpe, note, at));
            toast.show({ text: copy.toast.effortSaved });
          }}
        />
      ) : null}
      {sheet?.kind === 'exercise' ? (
        <ExerciseSheet guideId={guide.id} exercise={sheet.exercise} circuit={sheet.circuit} onClose={() => setSheet(null)} />
      ) : null}
    </div>
  );
}

function countExercises(session: WorkoutSession): number {
  return session.circuits.reduce((n, circuit) => n + circuit.exercises.length, 0);
}

/** The exercise's number across the session. */
function position(session: WorkoutSession, step: Step): number {
  return session.circuits.slice(0, step.circuit).reduce((n, circuit) => n + circuit.exercises.length, 0) + step.exercise + 1;
}

const RING = 92;
const CIRCUMFERENCE = 2 * Math.PI * RING;

function PhaseRing({
  engine,
  step,
  session,
  now,
  paused,
}: {
  engine: RunnerEngine;
  step: Step;
  session: WorkoutSession;
  now: number;
  paused: boolean;
}) {
  const isReps = step.kind === 'work' && step.seconds === 0;
  const fraction = isReps ? 1 : engine.elapsedFraction(now);
  const left = engine.remaining(now) ?? 0;
  const seconds = Math.ceil(left / 1000 - 0.001);
  const clock = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
  const exercise = exerciseAt(session, step.circuit, step.exercise);
  const display = isReps && exercise ? repsDisplay(exercise.reps) : null;
  const phase = step.kind === 'work' ? 'work' : isRest(step.kind) ? 'rest' : 'prepare';
  return (
    <div className={`phase-ring${isReps ? ' phase-ring--reps' : ''}${seconds <= 3 && !isReps && !paused ? ' phase-ring--beat' : ''}`}>
      <svg viewBox="0 0 200 200" aria-hidden="true">
        <defs>
          <linearGradient id={`ring-${phase}`} x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" className={`phase-stop phase-stop--${phase}-a`} />
            <stop offset="100%" className={`phase-stop phase-stop--${phase}-b`} />
          </linearGradient>
        </defs>
        <circle className="phase-ring__track" cx="100" cy="100" r={RING} />
        <circle
          className="phase-ring__fill"
          cx="100"
          cy="100"
          r={RING}
          stroke={`url(#ring-${phase})`}
          strokeDasharray={CIRCUMFERENCE}
          strokeDashoffset={CIRCUMFERENCE * (1 - fraction)}
          transform="rotate(-90 100 100)"
        />
      </svg>
      <div className="phase-ring__centre" role="timer" aria-label={phaseLabel(step.kind)}>
        <span className="phase-ring__label">{phaseLabel(step.kind)}</span>
        {display ? (
          <>
            <span className={`phase-ring__value${display.isCount ? '' : ' phase-ring__value--words'}`}>{display.value}</span>
            {display.unit ? <span className="phase-ring__unit">{display.unit}</span> : null}
            <span className="phase-ring__chrono">{elapsed(now - engine.state.stepStartedAt)}</span>
          </>
        ) : (
          <span className="phase-ring__value">{clock}</span>
        )}
        {paused ? (
          <span className="phase-ring__paused">
            <Icon name="pause" size={12} />
            {copy.run.paused}
          </span>
        ) : null}
      </div>
    </div>
  );
}

function Outline({
  session,
  steps,
  index,
  done,
  onClose,
  onJump,
}: {
  session: WorkoutSession;
  steps: Step[];
  index: number;
  done: number[];
  onClose: () => void;
  onJump: (index: number) => void;
}) {
  const doneSet = new Set(done);
  const circuits = session.circuits.map((_, c) => steps.map((step, i) => ({ step, i })).filter(({ step }) => step.circuit === c));
  return (
    <Dialog
      title={copy.run.outline}
      onClose={onClose}
      footer={
        <button type="button" className="button" onClick={onClose}>
          {commonCopy.close}
        </button>
      }
    >
      <div className="runner-outline">
        {circuits.map((items, c) => (
          <section key={c} className="form-section">
            <h3 className="t-section-header">{session.circuits[c]!.name ? circuitName(session.circuits[c]!) : copy.run.outlineCircuit(c + 1)}</h3>
            <ol className="form-card runner-outline__steps">
              {items.map(({ step, i }) => {
                const exercise = exerciseAt(session, step.circuit, step.exercise);
                const name = step.kind === 'work' ? (exercise?.name ?? '') : phaseLabel(step.kind);
                const detail = step.seconds > 0 ? formatDuration(step.seconds) : exercise ? amount(exercise) : '';
                return (
                  <li key={i}>
                    <button
                      type="button"
                      className={`form-row runner-outline__step${i === index ? ' is-current' : ''}${step.kind === 'work' ? '' : ' is-rest'}`}
                      aria-current={i === index ? 'step' : undefined}
                      onClick={() => onJump(i)}
                    >
                      <span>{name}</span>
                      <span className="form-row__end t-secondary">
                        {i === index ? copy.run.outlineCurrent : doneSet.has(i) ? copy.run.outlineDone : detail}
                        {doneSet.has(i) && i !== index ? <Icon name="check" size={12} /> : null}
                      </span>
                    </button>
                  </li>
                );
              })}
            </ol>
          </section>
        ))}
      </div>
    </Dialog>
  );
}
