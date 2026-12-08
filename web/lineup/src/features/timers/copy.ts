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

const es: typeof fr = {
  title: 'Temporizadores',
  newTimer: 'Nuevo temporizador',
  empty: 'Ningún temporizador en marcha.',
  emptyDetail: 'Inicia el de un paso de una receta, o un temporizador libre aquí abajo.',
  section: {
    ringing: 'Es la hora',
    running: 'En marcha',
    quick: 'Iniciar un temporizador',
  },
  otherDuration: 'Otra duración…',
  stop: 'Detener',
  pause: 'Pausar',
  resume: 'Reanudar',
  cancelTimer: 'Cancelar el temporizador',
  addMinute: `+1${NBSP}min`,
  addMinuteSpoken: 'Añadir un minuto',
  cancelled: 'Temporizador cancelado',
  undo: 'Deshacer',
  paused: 'En pausa',
  ringing: 'Sonando',
  freeTimer: 'Temporizador libre',
  duration: 'Duración',
  name: 'Nombre',
  namePlaceholder: 'Opcional: «Huevos», «Té»…',
  start: 'Iniciar',
  presets: 'Duraciones habituales',
  unit: { hours: 'h', minutes: 'min', seconds: 's' },
  alreadyRunning: (label: string) => `«${label}» ya está en marcha.`,
  expired: (label: string) => `${label}: ¡es la hora!`,
  spokenExpiry: (label: string) => `${label}, es la hora`,
  defaultLabel: (duration: string) => `Temporizador de ${duration}`,
  button: (duration: string, label: string) => `${duration} · ${label}`,
  buttonSpoken: (label: string, duration: string) => `Iniciar el temporizador ${label}, ${duration}`,
  remaining: (duration: string) => `Quedan ${duration}`,
  durationInvalid: 'Elige una duración.',

  durationText: {
    seconds: (n: number) => `${n}${NBSP}s`,
    minutes: (n: number) => `${n}${NBSP}min`,
    minutesSeconds: (m: number, s: number) => `${m}${NBSP}min${NBSP}${String(s).padStart(2, '0')}${NBSP}s`,
    hours: (n: number) => `${n}${NBSP}h`,
    hoursMinutes: (h: number, m: number) => `${h}${NBSP}h${NBSP}${String(m).padStart(2, '0')}${NBSP}min`,
  },

  notification: {
    title: 'Temporizadores',
  },
};

const zh: typeof fr = {
  title: '计时器',
  newTimer: '新建计时器',
  empty: '没有正在运行的计时器。',
  emptyDetail: '从食谱步骤启动计时器，或在下方启动一个自由计时器。',
  section: {
    ringing: '时间到',
    running: '运行中',
    quick: '启动计时器',
  },
  otherDuration: '其他时长…',
  stop: '停止',
  pause: '暂停',
  resume: '继续',
  cancelTimer: '取消计时器',
  addMinute: `+1${NBSP}分钟`,
  addMinuteSpoken: '加一分钟',
  cancelled: '计时器已取消',
  undo: '撤销',
  paused: '已暂停',
  ringing: '正在响铃',
  freeTimer: '自由计时器',
  duration: '时长',
  name: '名称',
  namePlaceholder: '可选：“鸡蛋”“茶”…',
  start: '开始',
  presets: '常用时长',
  unit: { hours: '小时', minutes: '分钟', seconds: '秒' },
  alreadyRunning: (label: string) => `“${label}”已在运行。`,
  expired: (label: string) => `${label}：时间到了！`,
  spokenExpiry: (label: string) => `${label}，时间到了`,
  defaultLabel: (duration: string) => `${duration} 计时器`,
  button: (duration: string, label: string) => `${duration} · ${label}`,
  buttonSpoken: (label: string, duration: string) => `启动计时器 ${label}，${duration}`,
  remaining: (duration: string) => `剩余 ${duration}`,
  durationInvalid: '请选择时长。',

  durationText: {
    seconds: (n: number) => `${n}${NBSP}秒`,
    minutes: (n: number) => `${n}${NBSP}分钟`,
    minutesSeconds: (m: number, s: number) => `${m}${NBSP}分${NBSP}${String(s).padStart(2, '0')}${NBSP}秒`,
    hours: (n: number) => `${n}${NBSP}小时`,
    hoursMinutes: (h: number, m: number) => `${h}${NBSP}小时${NBSP}${String(m).padStart(2, '0')}${NBSP}分`,
  },

  notification: {
    title: '计时器',
  },
};

export const timersCopy = localized({ fr, en, es, zh });
