/**
 * Everything about one exercise (DESIGN §7.2): its picture (click to zoom), amount, load and
 * rest, the whole cue, where it sits in the session, and the last three times it was logged.
 */

import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { exerciseHistoryQuery, type Circuit, type Exercise } from '../../api/guides';
import { hub } from '../../api/hub';
import { guideImagePath } from '../../api/images';
import { Dialog } from '../../design/Dialog';
import { HubImage } from '../../design/HubImage';
import { Icon } from '../../design/Icon';
import { commonCopy } from '../../shared/copy';
import { sportCopy as copy } from './copy';
import { amount, circuitName, formatDuration, shortDay } from './model';
import { Chip, EffortPill, SportSkeleton } from './parts';

export function ExerciseSheet({
  guideId,
  exercise,
  circuit,
  onClose,
}: {
  guideId: string;
  exercise: Exercise;
  circuit: Circuit;
  onClose: () => void;
}) {
  const history = useQuery({ ...exerciseHistoryQuery(hub, exercise.name, guideId), retry: false });
  const [zoomed, setZoomed] = useState(false);
  const image = guideImagePath(exercise.image);
  const rest = exercise.rest ?? (circuit.rest_between_exercises > 0 ? circuit.rest_between_exercises : null);
  const entries = (history.data?.entries ?? []).slice(0, 3);
  return (
    <Dialog
      title={exercise.name}
      onClose={onClose}
      footer={
        <button type="button" className="button" onClick={onClose}>
          {commonCopy.close}
        </button>
      }
    >
      <div className="exercise-sheet">
        {image ? (
          <button
            type="button"
            className={`exercise-sheet__image${zoomed ? ' is-zoomed' : ''}`}
            onClick={() => setZoomed((value) => !value)}
            aria-pressed={zoomed}
            aria-label={exercise.name}
          >
            <HubImage path={image} alt={exercise.name} />
          </button>
        ) : null}
        {amount(exercise) ? <p className="exercise-sheet__amount t-title3">{amount(exercise)}</p> : null}
        {exercise.load || (rest && rest > 0) ? (
          <p className="sport-chips">
            {exercise.load ? <Chip icon="dumbbell">{exercise.load}</Chip> : null}
            {rest && rest > 0 ? <Chip icon="pause">{copy.exercise.rest(formatDuration(rest))}</Chip> : null}
          </p>
        ) : null}
        {exercise.instructions ? (
          <section className="form-section">
            <h3 className="t-section-header">{copy.exercise.instructions}</h3>
            <p className="exercise-sheet__instructions">{exercise.instructions}</p>
          </section>
        ) : null}
        <p className="t-subheadline t-secondary exercise-sheet__in">
          <Icon name="repeat" size={13} />
          {copy.exercise.inSession(circuitName(circuit), copy.count.rounds(circuit.rounds))}
        </p>
        <section className="form-section">
          <h3 className="t-section-header">{copy.exercise.lastTimes}</h3>
          <div className="form-card">
            {entries.length === 0 ? (
              history.isPending ? (
                <SportSkeleton rows={2} />
              ) : (
                <p className="form-field t-secondary">{copy.exercise.lastTimesEmpty}</p>
              )
            ) : (
              entries.map((entry, index) => {
                const done = [entry.reps, entry.load].filter(Boolean).join(' · ');
                return (
                  <div key={`${entry.log_id}-${index}`} className="form-row last-time">
                    <span className="last-time__text">
                      <span>{entry.day ? shortDay(entry.day, true) : entry.session}</span>
                      {done ? <span className={`t-secondary${entry.done ? '' : ' is-not-done'}`}>{done}</span> : null}
                    </span>
                    <span className="effort-pills">
                      {entry.efforts.map((effort) => (
                        <EffortPill key={effort.round} round={effort.round} rpe={effort.rpe} note={effort.note} />
                      ))}
                    </span>
                  </div>
                );
              })
            )}
          </div>
        </section>
      </div>
    </Dialog>
  );
}
