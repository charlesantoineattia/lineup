/**
 * A workout programme (DESIGN §7.2): its sessions as cards with their circuits and numbered
 * exercises, the way back into a run in progress, and the latest sessions done. The
 * `/guide/<id>` route of Recettes renders it for a guide of kind `workout`.
 */

import { useState } from 'react';
import { useNavigate } from 'react-router';
import type { Circuit, Exercise, Log, WorkoutGuide, WorkoutSession } from '../../api/guides';
import { paths } from '../../app/links';
import { Dialog } from '../../design/Dialog';
import { Icon } from '../../design/Icon';
import { commonCopy } from '../../shared/copy';
import { agoAge } from '../../shared/format';
import { useNow } from '../../shared/hooks';
import { useScreenKeys } from '../../shared/keys';
import { resumableRun, savedRunStore } from '../../shared/persoState';
import { sportCopy as copy } from './copy';
import { ExerciseSheet } from './ExerciseSheet';
import { LogFormDialog, type LogFormMode } from './LogFormDialog';
import { amount, circuitName, circuitRest, cue, estimateLabel, exerciseCount, sortLogs, timeline } from './model';
import { Chip, ExerciseThumbnail, LogCard } from './parts';
import { useLogDeletes } from './useSport';
import './sport.css';

export function ProgrammeView({ guide, logs }: { guide: WorkoutGuide; logs: Log[] }) {
  const navigate = useNavigate();
  const now = useNow(30_000);
  const saved = resumableRun(savedRunStore.use(), now.getTime());
  const run = saved && saved.guideId === guide.id && guide.sessions[saved.session] ? saved : null;
  const deletes = useLogDeletes();
  const [exercise, setExercise] = useState<{ exercise: Exercise; circuit: Circuit } | null>(null);
  const [form, setForm] = useState<LogFormMode | null>(null);
  const [asked, setAsked] = useState<number | null>(null);

  const recent = deletes.visible(sortLogs(logs)).slice(0, 10);

  const start = (index: number) => {
    if (saved && !(saved.guideId === guide.id && saved.session === index)) setAsked(index);
    else void navigate(paths.workout(guide.id, index));
  };

  useScreenKeys(({ key, mod, shift }) => {
    if (mod && !shift && key === 'z') return deletes.undoLast();
    if (!mod && key === 'n') {
      setForm({ kind: 'new', guideId: guide.id });
      return true;
    }
    return false;
  });

  return (
    <div className="sport-page programme" data-list>
      <header className="sport-page__header">
        <h1 className="t-large-title t-rounded">{guide.title}</h1>
        {guide.description ? <p className="t-secondary sport-page__lead">{guide.description}</p> : null}
        <p className="sport-chips">
          <Chip icon="list" tone="sport">
            {copy.count.sessions(guide.sessions.length)}
          </Chip>
          {guide.equipment ? (
            <Chip icon="dumbbell" tone="sport">
              {guide.equipment}
            </Chip>
          ) : null}
        </p>
      </header>

      {run ? (
        <button type="button" className="resume-card" onClick={() => void navigate(paths.workout(guide.id, run.session))} title={copy.programme.resumeHint}>
          <Icon name="play" size={22} />
          <span className="resume-card__text">
            <span className="resume-card__title">{copy.programme.resume(guide.sessions[run.session]!.name)}</span>
            <span className="resume-card__detail">
              {copy.programme.resumeStep(Math.min(run.index + 1, timeline(guide.sessions[run.session]!).length), timeline(guide.sessions[run.session]!).length)}
              {' · '}
              {agoAge(new Date(run.updated), now)}
            </span>
          </span>
          <Icon name="chevronRight" size={14} />
        </button>
      ) : null}

      {guide.sessions.length === 0 ? (
        <p className="t-secondary">{copy.programme.noSession}</p>
      ) : (
        <div className="session-grid">
          {guide.sessions.map((session, index) => (
            <SessionCard
              key={`${session.name}-${index}`}
              id={`programme-session-${index}`}
              session={session}
              isRunning={run?.session === index}
              onOpen={(c, e) => setExercise({ circuit: session.circuits[c]!, exercise: session.circuits[c]!.exercises[e]! })}
              onStart={() => start(index)}
            />
          ))}
        </div>
      )}

      <section className="sport-section" aria-labelledby="programme-recent">
        <h2 className="t-section-header" id="programme-recent">
          {copy.programme.recent}
        </h2>
        <div className="sport-actions">
          <button type="button" className="button sport-capsule" onClick={() => setForm({ kind: 'new', guideId: guide.id })} title={`${copy.sessionLogged} (N)`}>
            <Icon name="plus" size={14} />
            {copy.sessionLogged}
          </button>
          <button type="button" className="button sport-capsule" onClick={() => void navigate(paths.sport())}>
            <Icon name="history" size={14} />
            {copy.historyAction}
          </button>
        </div>
        {recent.length === 0 ? (
          <p className="t-secondary">{copy.programme.recentEmpty}</p>
        ) : (
          <div className="log-grid">
            {recent.map((log) => (
              <LogCard key={log.id} log={log} showsProgramme={false} onOpen={() => setForm({ kind: 'edit', logId: log.id, log })} />
            ))}
          </div>
        )}
      </section>

      {exercise ? <ExerciseSheet guideId={guide.id} exercise={exercise.exercise} circuit={exercise.circuit} onClose={() => setExercise(null)} /> : null}
      {form ? (
        <LogFormDialog
          mode={form}
          onClose={() => setForm(null)}
          onSaved={() => setForm(null)}
          onDelete={(log) => deletes.remove(log)}
        />
      ) : null}
      {asked !== null && saved ? (
        <Dialog
          title={copy.programme.runningTitle}
          onClose={() => setAsked(null)}
          size="alert"
          role="alertdialog"
          footer={
            <>
              <button type="button" className="button" onClick={() => setAsked(null)} data-autofocus>
                {commonCopy.cancel}
              </button>
              <button
                type="button"
                className="button button--destructive"
                onClick={() => {
                  savedRunStore.clear();
                  void navigate(paths.workout(guide.id, asked));
                }}
              >
                {copy.programme.runningRestart}
              </button>
              <button type="button" className="button button--primary" onClick={() => void navigate(paths.workout(saved.guideId, saved.session))}>
                {copy.programme.runningResume}
              </button>
            </>
          }
        >
          <p className="t-secondary">{copy.programme.resume(saved.sessionName)}</p>
        </Dialog>
      ) : null}
    </div>
  );
}

function SessionCard({
  id,
  session,
  isRunning,
  onOpen,
  onStart,
}: {
  id: string;
  session: WorkoutSession;
  isRunning: boolean;
  onOpen: (circuit: number, exercise: number) => void;
  onStart: () => void;
}) {
  let number = 0;
  return (
    <article className="session-card" aria-labelledby={id}>
      <header className="session-card__header">
        <h2 className="t-title2 t-rounded session-card__title" id={id}>
          {session.name}
        </h2>
        {isRunning ? <Chip tone="running">{copy.programme.running}</Chip> : null}
      </header>
      <p className="sport-chips">
        <Chip icon="timer">{estimateLabel(session)}</Chip>
        <Chip icon="list">{copy.count.exercises(exerciseCount(session))}</Chip>
      </p>
      {session.notes ? <p className="t-subheadline t-secondary">{session.notes}</p> : null}
      {session.circuits.map((circuit, c) => {
        const rest = circuitRest(circuit);
        return (
          <section key={c} className="circuit-block">
            <h3 className="circuit-block__title">
              <span className="t-headline">{circuitName(circuit)}</span>
              <span className="t-subheadline t-secondary">{copy.circuit.rounds(circuit.rounds)}</span>
            </h3>
            {rest ? (
              <p className="t-footnote t-secondary circuit-block__rest">
                <Icon name="pause" size={11} />
                {rest}
              </p>
            ) : null}
            {circuit.notes ? <p className="t-footnote t-secondary">{circuit.notes}</p> : null}
            <ul className="exercise-list">
              {circuit.exercises.map((exercise, e) => {
                number += 1;
                const line = cue(exercise);
                return (
                  <li key={e}>
                    <button type="button" className="exercise-row" onClick={() => onOpen(c, e)} title={copy.exercise.openHint}>
                      <ExerciseThumbnail exercise={exercise} number={number} />
                      <span className="exercise-row__main">
                        <span className="exercise-row__name">{exercise.name}</span>
                        <span className="exercise-row__amount t-subheadline t-secondary">
                          {amount(exercise)}
                          {exercise.load ? <span className="capsule">{exercise.load}</span> : null}
                        </span>
                        {line ? <span className="t-footnote t-secondary exercise-row__cue">{line}</span> : null}
                      </span>
                      <Icon name="info" size={16} className="exercise-row__info" />
                    </button>
                  </li>
                );
              })}
            </ul>
          </section>
        );
      })}
      <button
        type="button"
        className="button button--primary session-card__start"
        onClick={onStart}
        aria-label={isRunning ? copy.programme.resumeNamed(session.name) : copy.programme.startNamed(session.name)}
      >
        <Icon name="play" size={14} />
        {isRunning ? copy.programme.resumeShort : copy.programme.start}
      </button>
    </article>
  );
}
