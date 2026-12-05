/**
 * The timers' clock, mounted once by the shell: while a timer runs it checks every 250 ms
 * whether one has ended; an ended one rings (toast, tone every 2.5 s, voice, notification)
 * until it is stopped. End instants are absolute, so a reload or a tab woken from sleep
 * catches up at once.
 */

import { useEffect, useRef } from 'react';
import { useNavigate } from 'react-router';
import { paths } from '../../app/links';
import { isRunning, timers, useTimers } from '../../shared/timers';
import { useToast } from '../../shared/toast';
import { ALARM_REPEAT_MS, closeNotification, notifyExpiry, playAlarm, speakExpiry } from './alarm';
import { timersCopy as copy } from './copy';

export const TICK_MS = 250;
const EXPIRED_TOAST_MS = 6000;

export function TimerAlarms() {
  const all = useTimers();
  const toast = useToast();
  const navigate = useNavigate();
  const running = all.some(isRunning);
  const ringing = all.some((timer) => timer.done);
  const ringingKeys = all
    .filter((timer) => timer.done)
    .map((timer) => timer.key)
    .join('\n');
  const shown = useRef<Set<string>>(new Set());

  useEffect(() => {
    const check = () => {
      for (const timer of timers.expire()) {
        toast.show({
          text: copy.expired(timer.label),
          durationMs: EXPIRED_TOAST_MS,
          action: { label: copy.stop, onClick: () => timers.dismiss(timer.key) },
        });
        speakExpiry(timer.label);
        void notifyExpiry(timer.key, timer.label, () => void navigate(paths.timers()));
      }
    };
    check();
    if (!running) return;
    const id = window.setInterval(check, TICK_MS);
    // A tab coming back from the background catches up without waiting for the next tick.
    document.addEventListener('visibilitychange', check);
    return () => {
      window.clearInterval(id);
      document.removeEventListener('visibilitychange', check);
    };
  }, [running, toast, navigate]);

  useEffect(() => {
    if (!ringing) return;
    playAlarm();
    const id = window.setInterval(playAlarm, ALARM_REPEAT_MS);
    return () => window.clearInterval(id);
  }, [ringing]);

  // A timer stopped here takes its notification with it.
  useEffect(() => {
    const now = new Set(ringingKeys ? ringingKeys.split('\n') : []);
    for (const key of shown.current) if (!now.has(key)) void closeNotification(key);
    shown.current = now;
  }, [ringingKeys]);

  // A click on a notification shown by the service worker.
  useEffect(() => {
    const container = navigator.serviceWorker;
    if (!container?.addEventListener) return;
    const onMessage = (event: MessageEvent) => {
      const data = event.data as { type?: string; path?: string } | null;
      if (data?.type === 'lineup:open') void navigate(paths.timers());
    };
    container.addEventListener('message', onMessage);
    return () => container.removeEventListener('message', onMessage);
  }, [navigate]);

  return null;
}
