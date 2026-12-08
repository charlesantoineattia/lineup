/** The words of Minuteurs and the timer alarm (the native `Timers` table). */

import { localized } from '../../shared/i18n';

const NBSP = ' ';

const fr = {
  title: 'Minuteurs',
  newTimer: 'Nouveau minuteur',
  empty: 'Aucun minuteur en cours.',
  emptyDetail: 'Lance celui d’une étape de recette, ou un minuteur libre ci-dessous.',
  section: {
    ringing: 'C’est l’heure',
    running: 'En cours',
    quick: 'Lancer un minuteur',
  },
  otherDuration: 'Autre durée…',
  stop: 'Arrêter',
  pause: 'Pause',
  resume: 'Reprendre',
  cancelTimer: 'Annuler le minuteur',
  addMinute: `+1${NBSP}min`,
  addMinuteSpoken: 'Ajouter une minute',
  cancelled: 'Minuteur annulé',
  undo: 'Annuler',
  paused: 'En pause',
  ringing: 'Sonne',
  freeTimer: 'Minuteur libre',
  duration: 'Durée',
  name: 'Nom',
  namePlaceholder: 'Facultatif : « Œufs », « Thé »…',
  start: 'Lancer',
  presets: 'Durées courantes',
  unit: { hours: 'h', minutes: 'min', seconds: 's' },
  /** « Cuisson des pâtes » tourne déjà. */
  alreadyRunning: (label: string) => `« ${label} » tourne déjà.`,
  /** Cuisson des pâtes : c’est l’heure ! */
  expired: (label: string) => `${label} : c’est l’heure !`,
  /** Cuisson des pâtes, c’est l’heure */
  spokenExpiry: (label: string) => `${label}, c’est l’heure`,
  /** "Minuteur 5 min", a free timer left unnamed. */
  defaultLabel: (duration: string) => `Minuteur ${duration}`,
  /** "5 min · Riz", the timer button of a step. */
  button: (duration: string, label: string) => `${duration} · ${label}`,
  buttonSpoken: (label: string, duration: string) => `Lancer le minuteur ${label}, ${duration}`,
  /** "7 min 42 restantes". */
  remaining: (duration: string) => `${duration} restantes`,
  durationInvalid: 'Choisis une durée.',

  durationText: {
    seconds: (n: number) => `${n}${NBSP}s`,
    minutes: (n: number) => `${n}${NBSP}min`,
    minutesSeconds: (m: number, s: number) => `${m}${NBSP}min${NBSP}${String(s).padStart(2, '0')}`,
    hours: (n: number) => `${n}${NBSP}h`,
    hoursMinutes: (h: number, m: number) => `${h}${NBSP}h${NBSP}${String(m).padStart(2, '0')}`,
  },

  notification: {
    title: 'Minuteurs',
  },
};

const en: typeof fr = {
  title: 'Timers',
  newTimer: 'New timer',
  empty: 'No timer running.',
  emptyDetail: 'Start one from a recipe step, or a free timer below.',
  section: {
    ringing: 'Time’s up',
    running: 'Running',
    quick: 'Start a timer',
  },
  otherDuration: 'Other duration…',
  stop: 'Stop',
  pause: 'Pause',
  resume: 'Resume',
  cancelTimer: 'Cancel the timer',
  addMinute: `+1${NBSP}min`,
  addMinuteSpoken: 'Add a minute',
  cancelled: 'Timer cancelled',
  undo: 'Undo',
  paused: 'Paused',
  ringing: 'Ringing',
  freeTimer: 'Free timer',
  duration: 'Duration',
  name: 'Name',
  namePlaceholder: 'Optional: “Eggs”, “Tea”…',
  start: 'Start',
  presets: 'Common durations',
  unit: { hours: 'h', minutes: 'min', seconds: 's' },
  alreadyRunning: (label: string) => `“${label}” is already running.`,
  expired: (label: string) => `${label}: time’s up!`,
  spokenExpiry: (label: string) => `${label}, time’s up`,
  defaultLabel: (duration: string) => `Timer ${duration}`,
  button: (duration: string, label: string) => `${duration} · ${label}`,
  buttonSpoken: (label: string, duration: string) => `Start the timer ${label}, ${duration}`,
  remaining: (duration: string) => `${duration} left`,
  durationInvalid: 'Choose a duration.',

  durationText: {
    seconds: (n: number) => `${n}${NBSP}s`,
    minutes: (n: number) => `${n}${NBSP}min`,
    minutesSeconds: (m: number, s: number) => `${m}${NBSP}min${NBSP}${String(s).padStart(2, '0')}`,
    hours: (n: number) => `${n}${NBSP}h`,
    hoursMinutes: (h: number, m: number) => `${h}${NBSP}h${NBSP}${String(m).padStart(2, '0')}`,
  },

  notification: {
    title: 'Timers',
  },
};

export const timersCopy = localized({ fr, en });
