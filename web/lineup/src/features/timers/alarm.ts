/**
 * How a timer rings in a browser (DESIGN §7.8, §13.3): the triple 988 Hz tone, repeated every
 * 2.5 s until it is stopped, the spoken "<label>, c’est l’heure", and a system notification.
 *
 * Browsers play sound only after a gesture on the page, so `primeAudio()` runs from the click
 * that starts a timer and keeps the audio context for later; the notification permission is
 * asked from that same click, once.
 */

import { locale } from '../../shared/i18n';
import { timersCopy as copy } from './copy';

/** How often the alarm repeats while a timer rings. */
export const ALARM_REPEAT_MS = 2500;
const TONE_HZ = 988;
const NOTES = [0, 0.22, 0.44];
const NOTE_LENGTH = 0.14;

type AudioContextClass = typeof AudioContext;

let audio: AudioContext | null = null;

function audioClass(): AudioContextClass | null {
  const scope = window as unknown as { AudioContext?: AudioContextClass; webkitAudioContext?: AudioContextClass };
  return scope.AudioContext ?? scope.webkitAudioContext ?? null;
}

/** Creates or wakes the audio context: call it from a click. */
export function primeAudio(): void {
  try {
    const Context = audioClass();
    if (!Context) return;
    audio ??= new Context();
    if (audio.state === 'suspended') void audio.resume();
  } catch {
    audio = null;
  }
}

/** One triple tone, as the native alarm. Silent when the page never had a gesture. */
export function playAlarm(): void {
  try {
    if (!audio) primeAudio();
    if (!audio) return;
    if (audio.state === 'suspended') void audio.resume();
    const start = audio.currentTime + 0.02;
    for (const offset of NOTES) {
      const oscillator = audio.createOscillator();
      const gain = audio.createGain();
      oscillator.type = 'sine';
      oscillator.frequency.value = TONE_HZ;
      const at = start + offset;
      gain.gain.setValueAtTime(0.0001, at);
      gain.gain.exponentialRampToValueAtTime(0.35, at + 0.01);
      gain.gain.exponentialRampToValueAtTime(0.0001, at + NOTE_LENGTH);
      oscillator.connect(gain).connect(audio.destination);
      oscillator.start(at);
      oscillator.stop(at + NOTE_LENGTH + 0.02);
    }
  } catch {
    // No sound device: the toast and the notification still say it.
  }
}

/** "Cuisson des pâtes, c’est l’heure", in the app's language, when the browser can speak. */
export function speakExpiry(label: string): void {
  try {
    if (typeof window.speechSynthesis === 'undefined' || typeof SpeechSynthesisUtterance === 'undefined') return;
    const utterance = new SpeechSynthesisUtterance(copy.spokenExpiry(label));
    utterance.lang = locale();
    utterance.rate = 1.05;
    window.speechSynthesis.speak(utterance);
  } catch {
    // Speech is a bonus.
  }
}

function notificationApi(): typeof Notification | null {
  return typeof window.Notification === 'function' ? window.Notification : null;
}

/** Asks once for notifications, from the click that starts the first timer. */
export function askNotificationPermission(): void {
  const api = notificationApi();
  if (!api || api.permission !== 'default') return;
  try {
    const answer = api.requestPermission();
    if (answer && typeof (answer as Promise<NotificationPermission>).catch === 'function') {
      void (answer as Promise<NotificationPermission>).catch(() => undefined);
    }
  } catch {
    // Old browsers take a callback: no answer is fine, the toast still rings.
  }
}

/**
 * The system notification of a timer that rang. Through the service worker when there is
 * one (it shows with the tab in the background, its click comes back through `sw.js`);
 * else a page notification whose click calls `onOpen`.
 */
export async function notifyExpiry(key: string, label: string, onOpen: () => void): Promise<void> {
  const api = notificationApi();
  if (!api || api.permission !== 'granted') return;
  const title = copy.notification.title;
  const options: NotificationOptions = {
    body: copy.expired(label),
    tag: key,
    requireInteraction: true,
    data: { path: 'timers' },
  };
  try {
    const registration = await navigator.serviceWorker?.getRegistration?.();
    if (registration?.showNotification) {
      await registration.showNotification(title, options);
      return;
    }
  } catch {
    // Falls back to a page notification.
  }
  try {
    const notification = new api(title, options);
    notification.onclick = () => {
      window.focus();
      onOpen();
      notification.close();
    };
  } catch {
    // Some browsers allow only the service worker's notifications.
  }
}

/** Closes the notification of a timer once it is stopped here. */
export async function closeNotification(key: string): Promise<void> {
  try {
    const registration = await navigator.serviceWorker?.getRegistration?.();
    const shown = (await registration?.getNotifications?.({ tag: key })) ?? [];
    for (const notification of shown) notification.close();
  } catch {
    // Nothing to close.
  }
}
