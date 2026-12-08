/**
 * The runner's sounds and voice (DESIGN §7.3 "Cues"): a bell at 1046 Hz when work starts, a
 * double tone at 587 Hz for a rest, a short 784 Hz tone at 3, 2, 1 s, three bells at the end;
 * the words in the app's language through the browser's speech. The sound toggle gates both; it is kept
 * for this device. Browsers start audio only after a click or a key, which opening the
 * runner always is.
 */

import { locale } from '../../shared/i18n';
import { localValue } from '../../shared/localValue';

export const soundStore = localValue<boolean>('lineup.runner.sound.v1', true, (raw) => (typeof raw === 'boolean' ? raw : null));

type Tone = 'work' | 'rest' | 'countdown' | 'complete';

let context: AudioContext | null = null;

function audio(): AudioContext | null {
  const Context =
    typeof window === 'undefined'
      ? undefined
      : (window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext);
  if (!Context) return null;
  try {
    context ??= new Context();
    if (context.state === 'suspended') void context.resume();
    return context;
  } catch {
    return null;
  }
}

function beep(ctx: AudioContext, frequency: number, at: number, length: number, volume: number, bell: boolean) {
  const osc = ctx.createOscillator();
  const gain = ctx.createGain();
  osc.type = 'sine';
  osc.frequency.value = frequency;
  gain.gain.setValueAtTime(0.0001, at);
  gain.gain.exponentialRampToValueAtTime(volume, at + 0.01);
  gain.gain.exponentialRampToValueAtTime(0.0001, at + (bell ? length * 1.6 : length));
  osc.connect(gain).connect(ctx.destination);
  osc.start(at);
  osc.stop(at + (bell ? length * 1.6 : length) + 0.05);
}

export function playTone(tone: Tone): void {
  if (!soundStore.get()) return;
  const ctx = audio();
  if (!ctx) return;
  const t = ctx.currentTime + 0.01;
  switch (tone) {
    case 'work':
      beep(ctx, 1046, t, 0.45, 0.35, true);
      break;
    case 'rest':
      beep(ctx, 587, t, 0.18, 0.3, false);
      beep(ctx, 587, t + 0.24, 0.18, 0.3, false);
      break;
    case 'countdown':
      beep(ctx, 784, t, 0.09, 0.25, false);
      break;
    case 'complete':
      for (let i = 0; i < 3; i += 1) beep(ctx, 1046, t + i * 0.32, 0.4, 0.35, true);
      break;
  }
}

export function say(text: string): void {
  if (!soundStore.get() || typeof window === 'undefined' || !('speechSynthesis' in window)) return;
  try {
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = locale();
    utterance.rate = 1.05;
    window.speechSynthesis.cancel();
    window.speechSynthesis.speak(utterance);
  } catch {
    // No voice: the tones still play.
  }
}

export function hush(): void {
  if (typeof window !== 'undefined' && 'speechSynthesis' in window) window.speechSynthesis.cancel();
}
