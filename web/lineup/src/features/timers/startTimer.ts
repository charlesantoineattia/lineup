/**
 * Starting a timer from a click (Minuteurs, a recipe step, the cooking stepper): wakes the
 * audio and asks for notifications from that gesture, then starts it, or toasts
 * "« Cuisson des pâtes » tourne déjà." when its key already runs.
 */

import { useCallback } from 'react';
import { timers, type KitchenTimer, type NewTimer } from '../../shared/timers';
import { useToast } from '../../shared/toast';
import { askNotificationPermission, primeAudio } from './alarm';
import { timersCopy as copy } from './copy';

export function startKitchenTimer(input: NewTimer): { result: 'started' | 'running'; timer: KitchenTimer } {
  primeAudio();
  askNotificationPermission();
  return timers.start(input);
}

/** The start of a timer with its "tourne déjà" toast. */
export function useStartTimer(): (input: NewTimer) => 'started' | 'running' {
  const toast = useToast();
  return useCallback(
    (input: NewTimer) => {
      const { result, timer } = startKitchenTimer(input);
      if (result === 'running') toast.show({ text: copy.alreadyRunning(timer.label) });
      return result;
    },
    [toast],
  );
}
