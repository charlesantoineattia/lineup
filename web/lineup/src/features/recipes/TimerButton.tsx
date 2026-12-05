/**
 * A step's timer (DESIGN §7.7, native `TimerButton`): "5 min · Riz" until it starts, then its
 * countdown (a click pauses or resumes it, "+1 min" and cancel beside it), then orange with
 * "Arrêter" when it rings.
 */

import { Icon } from '../../design/Icon';
import { elapsed } from '../../shared/format';
import { useNow } from '../../shared/hooks';
import { remainingMs, timers, useTimers } from '../../shared/timers';
import { useToast } from '../../shared/toast';
import { startKitchenTimer } from '../timers/startTimer';
import { durationText, recipesCopy as copy } from './copy';
import { stepTimerKey } from './model';

export function TimerButton({
  guideId,
  guideTitle,
  step,
  seconds,
  label,
  large = false,
}: {
  guideId: string;
  guideTitle: string;
  step: number;
  seconds: number;
  label: string;
  large?: boolean;
}) {
  const key = stepTimerKey(guideId, step);
  const timer = useTimers().find((item) => item.key === key);
  const toast = useToast();
  const size = large ? ' timer-button--large' : '';

  if (!timer) {
    const duration = durationText(seconds);
    return (
      <button
        type="button"
        className={`timer-button${size}`}
        aria-label={copy.timer.spoken(label, duration)}
        onClick={() => {
          // From the click itself, so the alarm may sound and notify later.
          const { result } = startKitchenTimer({ key, label, guide: guideTitle, guideId, total: seconds });
          if (result === 'running') toast.show({ text: copy.timer.alreadyRunning(label) });
        }}
      >
        <Icon name="timer" size={large ? 18 : 14} />
        {copy.timer.button(duration, label)}
      </button>
    );
  }
  return <LiveTimer timerKey={key} large={large} />;
}

function LiveTimer({ timerKey, large }: { timerKey: string; large: boolean }) {
  const now = useNow(250);
  const timer = useTimers().find((item) => item.key === timerKey);
  if (!timer) return null;
  const left = remainingMs(timer, now.getTime());
  const paused = !timer.done && timer.end === null;
  const progress = timer.done ? 1 : 1 - left / Math.max(timer.total * 1000, 1);
  const size = large ? ' timer-button--large' : '';
  return (
    <span className={`timer-live${size}${timer.done ? ' is-ringing' : ''}`}>
      <button
        type="button"
        className="timer-live__main"
        aria-label={
          timer.done
            ? `${copy.timer.expired(timer.label)} ${copy.timer.stop}`
            : `${timer.label}, ${elapsed(left)}, ${paused ? copy.timer.resume : copy.timer.pause}`
        }
        onClick={() => {
          if (timer.done) timers.dismiss(timer.key);
          else if (paused) timers.resume(timer.key);
          else timers.pause(timer.key);
        }}
      >
        <span
          className="timer-ring"
          aria-hidden="true"
          style={{ background: `conic-gradient(var(--timer-ring) ${Math.round(progress * 360)}deg, var(--fill-tertiary) 0)` }}
        />
        <span className="timer-live__label">{timer.done ? copy.timer.expired(timer.label) : timer.label}</span>
        {timer.done ? (
          <span className="timer-live__action">
            <Icon name="check" size={14} />
            {copy.timer.stop}
          </span>
        ) : (
          <>
            <time className="timer-live__clock">{elapsed(left + 999)}</time>
            <Icon name={paused ? 'play' : 'pause'} size={14} />
          </>
        )}
      </button>
      {!timer.done ? (
        <>
          <button type="button" className="button button--plain timer-live__extra" aria-label={copy.timer.addMinuteSpoken} onClick={() => timers.add(timer.key, 60)}>
            {copy.timer.addMinute}
          </button>
          <button type="button" className="button button--icon timer-live__extra" aria-label={copy.timer.cancel} title={copy.timer.cancel} onClick={() => timers.cancel(timer.key)}>
            <Icon name="close" size={14} />
          </button>
        </>
      ) : null}
    </span>
  );
}
