/** The words of Sport, the runner and the Bilan (the native `Sport`, `Runner`, `Workout` and `Core` tables). */

import { assistantName } from '../../shared/assistant';
import { timeOfDay } from '../../shared/format';
import { localized, pluralEn, pluralFr as plural } from '../../shared/i18n';
/** No-break space, between a number and its unit. */
const NB = ' ';
/** Narrow no-break space, before ? ! : ; */
const NN = ' ';

const fr = {
  title: 'Sport',
  runner: 'Séance',
  sessionLogged: 'Séance faite',
  historyAction: 'Historique',
  historyTitle: 'Historique',
  addLogged: 'Ajouter une séance faite',
  refresh: 'Actualiser',

  count: {
    sessions: (n: number) => `${n} ${plural(n, 'séance', 'séances')}`,
    exercises: (n: number) => `${n} ${plural(n, 'exercice', 'exercices')}`,
    rounds: (n: number) => `${n} ${plural(n, 'tour', 'tours')}`,
  },

  home: {
    get empty() {
      return `Pas encore de programme${NN}: demande-en un à ${assistantName()}.`;
    },
    historyTitle: 'Historique des séances',
    historySubtitle: 'Séances faites, ressentis, semaine par semaine',
    historyWeek: (n: number) => `${n} ${plural(n, 'séance cette semaine', 'séances cette semaine')}`,
    latest: (session: string, ago: string) => `${session} · ${ago}`,
    programmes: 'Programmes',
  },

  programme: {
    noSession: 'Ce programme n’a pas encore de séance.',
    recent: 'Dernières séances',
    recentEmpty: 'Aucune séance notée pour ce programme.',
    resume: (session: string) => `Reprendre · ${session}`,
    resumeHint: 'Reprend la séance là où elle s’est arrêtée.',
    resumeShort: 'Reprendre',
    resumeStep: (step: number, total: number) => `étape ${step} sur ${total}`,
    running: 'En cours',
    runningRestart: 'Recommencer',
    runningResume: 'Reprendre',
    runningTitle: `Une séance est en cours. La reprendre ou recommencer${NN}?`,
    start: 'Commencer la séance',
    startNamed: (session: string) => `Commencer la séance, ${session}`,
    resumeNamed: (session: string) => `Reprendre la séance, ${session}`,
    startShort: 'Commencer',
  },

  circuit: {
    untitled: 'Circuit',
    rounds: (n: number) => `× ${n} ${plural(n, 'tour', 'tours')}`,
  },

  rest: {
    exercises: (d: string) => `repos ${d} entre exercices`,
    rounds: (d: string) => `${d} entre tours`,
    roundsAlone: (d: string) => `repos ${d} entre tours`,
  },

  exercise: {
    inSession: (circuit: string, rounds: string) => `Dans cette séance${NN}: ${circuit} · ${rounds}`,
    instructions: 'Consignes',
    lastTimes: 'Dernières fois',
    lastTimesEmpty: 'Pas encore noté dans une séance.',
    number: (n: number) => `Exercice ${n}`,
    openHint: 'Ouvre la fiche de l’exercice.',
    rest: (d: string) => `repos ${d}`,
    notFound: `Introuvable${NN}: cet élément a peut-être été fermé sur un ordinateur.`,
  },

  amount: {
    reps: (n: number) => `${n} ${plural(n, 'répétition', 'répétitions')}`,
    go: 'Go',
    unitOne: 'répétition',
    unitMany: 'répétitions',
    estimate: (minutes: number) => `~${minutes}${NB}min`,
  },

  duration: {
    seconds: (n: number) => `${n}${NB}s`,
    minutes: (n: number) => `${n}${NB}min`,
    minutesSeconds: (m: number, s: number) => `${m}${NB}min${NB}${String(s).padStart(2, '0')}`,
    hours: (n: number) => `${n}${NB}h`,
    hoursMinutes: (h: number, m: number) => `${h}${NB}h${NB}${String(m).padStart(2, '0')}`,
  },

  time: (hour: number, minute: number) => `${hour}${NB}h${NB}${String(minute).padStart(2, '0')}`,

  source: {
    later: 'Ajoutée après coup',
    get chat() {
      return `Notée par ${assistantName()}`;
    },
    timer: 'Séance chronométrée',
  },

  log: {
    notDone: (name: string) => `${name}, pas fait`,
    roundNote: (round: number, note: string) => `Tour ${round}${NN}: ${note}`,
    rounds: (done: string, planned: number) => `${done}/${planned} ${plural(planned, 'tour', 'tours')}`,
    short: 'Écourtée',
  },

  feeling: {
    label: 'Ressenti global',
    levels: ['Très dur', 'Dur', 'Correct', 'Bien', 'Facile'] as readonly string[],
  },

  effort: {
    label: 'Ressenti',
    unrated: 'Pas encore noté',
    value: (rpe: number, word: string) => `${rpe} sur 10, ${word}`,
    words: { 1: 'Très facile', 3: 'Facile', 5: 'Modéré', 7: 'Dur', 9: 'Très dur', 10: 'À bloc' } as Record<number, string>,
    legend: ['Facile', 'Modéré', 'Dur', 'À bloc'] as readonly string[],
    pill: (round: number, rpe: number) => `Tour ${round}, effort ${rpe}`,
    pillNote: (round: number) => `Tour ${round}, une note`,
    pillUnrated: (round: number) => `Tour ${round}, pas noté`,
    roundShort: (round: number) => `T${round}`,
    title: (name: string, round: number) => `${name} · Tour ${round}`,
    track: 'Ressenti',
    note: 'Une note sur ce tour (facultatif)',
    hint: 'Touche un chiffre ou glisse le long de la barre.',
    clear: 'Effacer',
    save: 'Noter',
    skip: 'Passer',
    quickNotes: ['Ça tire', 'Douleur', 'Trop lourd', 'Trop léger', 'Technique à revoir'] as readonly string[],
  },

  form: {
    titleNew: 'Séance faite',
    titleEdit: 'Modifier la séance',
    programme: 'Programme',
    session: 'Séance',
    date: 'Date',
    time: 'Heure',
    duration: 'Durée en minutes',
    durationUnit: 'min',
    rounds: 'Tours faits',
    roundsLabel: (done: number, planned: number) => `Tours faits${NN}: ${done} sur ${planned}`,
    round: (n: number) => `Tour ${n}`,
    roundDone: 'fait',
    roundNotDone: 'pas fait',
    done: 'Fait',
    doneNamed: (name: string) => `Fait, ${name}`,
    reps: 'Reps',
    load: 'Charge',
    notes: 'Notes',
    delete: 'Supprimer la séance',
    save: 'Enregistrer',
    offline: `Hors ligne${NN}: les programmes ne sont pas joignables.`,
    missing: `Introuvable${NN}: cette séance a peut-être été supprimée.`,
  },

  history: {
    mode: 'Affichage',
    day: 'Jour',
    week: 'Semaine',
    emptyDay: 'Pas de séance ce jour-là.',
    emptyWeek: 'Pas de séance cette semaine.',
    offline: `Hors ligne${NN}: l’historique n’est pas joignable.`,
    previousWeeks: 'Semaines précédentes',
    previousDay: 'Jour précédent',
    nextDay: 'Jour suivant',
    previousWeek: 'Semaine précédente',
    nextWeek: 'Semaine suivante',
    thisWeek: 'Cette semaine',
    lastWeek: 'Semaine dernière',
    weekOf: (day: string) => `Semaine du ${day}`,
    today: 'Aujourd’hui',
    yesterday: 'Hier',
    weekDay: (day: string, n: number) => `${day}, ${n} ${plural(n, 'séance', 'séances')}`,
    weekDayNone: (day: string) => `${day}, aucune séance`,
  },

  toast: {
    added: 'Séance ajoutée',
    deleted: 'Séance supprimée',
    updated: 'Séance mise à jour',
    effortSaved: 'Ressenti noté',
    saved: 'Séance enregistrée',
    undo: 'Annuler',
  },

  phase: {
    prepare: `Prêt${NN}?`,
    work: 'Travail',
    rest: 'Repos',
    roundRest: 'Fin du tour',
    circuitRest: 'Circuit suivant',
  },

  run: {
    chipPosition: (n: number, total: number) => `${n}/${total}`,
    chipRound: (n: number, total: number) => `Tour ${n}/${total}`,
    addRest: `Ajouter 30${NB}s de repos`,
    done: 'Fait, exercice suivant',
    next: 'Exercice suivant',
    pause: 'Pause',
    play: 'Reprendre',
    previous: 'Exercice précédent',
    skip: 'Passer cet exercice',
    effortDismiss: 'Fermer le ressenti',
    effortMore: 'Plus',
    effortTitle: (name: string, round: number, rounds: number) =>
      rounds > 1 ? `Ressenti · ${name} · Tour ${round}/${rounds}` : `Ressenti · ${name}`,
    missingSession: 'Cette séance n’est plus dans le programme.',
    get noProgramme() {
      return `Pas encore de programme${NN}: demande-en un à ${assistantName()}.`;
    },
    end: 'Fin',
    endConfirm: 'Terminer',
    endContinue: 'Continuer',
    endTitle: `Terminer la séance et noter ce qui a été fait${NN}?`,
    exerciseHint: 'Ouvre la fiche de l’exercice',
    exerciseIn: (circuit: string) => `Dans cette séance${NN}: ${circuit}`,
    exerciseRest: (d: string) => `Repos ${d}`,
    last: 'Dernier exercice · On termine fort',
    outline: 'Déroulé',
    outlineCircuit: (n: number) => `Circuit ${n}`,
    outlineCurrent: 'En cours',
    outlineDone: 'Fait',
    paused: 'En pause',
    progress: (n: number, total: number) => `Étape ${n} sur ${total}`,
    soundMute: 'Couper le son',
    soundUnmute: 'Remettre le son',
    then: (name: string) => `Ensuite · ${name}`,
    upcoming: 'À suivre',
    speechComplete: `Séance terminée, bravo${NN}!`,
    speechWork: (name: string, amount: string) => `${name}. ${amount}`,
    speechRest: (phase: string, next: string) => `${phase}. Ensuite, ${next}`,
    speechSeconds: (n: number) => `${n} ${plural(n, 'seconde', 'secondes')}`,
    speechMinutes: (n: number) => `${n} ${plural(n, 'minute', 'minutes')}`,
    keys: `Espace${NN}: pause · Entrée${NN}: fait · ← →${NN}: étapes · Échap${NN}: fin`,
  },

  bilan: {
    discard: 'Ne pas enregistrer',
    discardConfirm: 'Abandonner',
    discardKeep: 'Continuer',
    discardTitle: `Abandonner cette séance${NN}?`,
    done: 'Fait',
    load: 'Charge',
    reps: 'Reps',
    kickerCompleted: 'Séance terminée',
    kickerStopped: 'Séance arrêtée',
    notes: 'Notes',
    notesPlaceholder: `Comment ça s’est passé${NN}?`,
    rounds: (n: number) => `Tours faits sur ${n}`,
    save: 'Enregistrer',
    titleCompleted: `Bravo${NN}!`,
    titleStopped: 'Bilan',
    toRate: 'À noter',
    toRateFooter: 'Un toucher suffit. Ce qui reste sans note part tel quel.',
    toRateRow: (name: string, round: number) => `${name} · Tour ${round}`,
    uncounted: `Le ressenti d’un tour non compté n’est pas enregistré. Augmentez «${NB}Tours faits${NB}» pour le garder.`,
    unsent: `Pas encore envoyée${NN}: la séance reste gardée dans ce navigateur jusqu’à l’envoi.`,
  },
};

const en: typeof fr = {
  title: 'Sport',
  runner: 'Session',
  sessionLogged: 'Session done',
  historyAction: 'History',
  historyTitle: 'History',
  addLogged: 'Add a session you did',
  refresh: 'Refresh',

  count: {
    sessions: (n: number) => `${n} ${pluralEn(n, 'session', 'sessions')}`,
    exercises: (n: number) => `${n} ${pluralEn(n, 'exercise', 'exercises')}`,
    rounds: (n: number) => `${n} ${pluralEn(n, 'round', 'rounds')}`,
  },

  home: {
    get empty() {
      return `No programme yet: ask ${assistantName()} for one.`;
    },
    historyTitle: 'Session history',
    historySubtitle: 'Sessions done and how they felt, week by week',
    historyWeek: (n: number) => `${n} ${pluralEn(n, 'session this week', 'sessions this week')}`,
    latest: (session: string, ago: string) => `${session} · ${ago}`,
    programmes: 'Programmes',
  },

  programme: {
    noSession: 'This programme has no session yet.',
    recent: 'Latest sessions',
    recentEmpty: 'No session logged for this programme.',
    resume: (session: string) => `Resume · ${session}`,
    resumeHint: 'Picks the session up where it stopped.',
    resumeShort: 'Resume',
    resumeStep: (step: number, total: number) => `step ${step} of ${total}`,
    running: 'Running',
    runningRestart: 'Start over',
    runningResume: 'Resume',
    runningTitle: 'A session is running. Resume it or start over?',
    start: 'Start the session',
    startNamed: (session: string) => `Start the session, ${session}`,
    resumeNamed: (session: string) => `Resume the session, ${session}`,
    startShort: 'Start',
  },

  circuit: {
    untitled: 'Circuit',
    rounds: (n: number) => `× ${n} ${pluralEn(n, 'round', 'rounds')}`,
  },

  rest: {
    exercises: (d: string) => `${d} rest between exercises`,
    rounds: (d: string) => `${d} between rounds`,
    roundsAlone: (d: string) => `${d} rest between rounds`,
  },

  exercise: {
    inSession: (circuit: string, rounds: string) => `In this session: ${circuit} · ${rounds}`,
    instructions: 'Instructions',
    lastTimes: 'Last times',
    lastTimesEmpty: 'Not logged in a session yet.',
    number: (n: number) => `Exercise ${n}`,
    openHint: 'Opens the exercise sheet.',
    rest: (d: string) => `${d} rest`,
    notFound: 'Not found: it may have been closed on a computer.',
  },

  amount: {
    reps: (n: number) => `${n} ${pluralEn(n, 'rep', 'reps')}`,
    go: 'Go',
    unitOne: 'rep',
    unitMany: 'reps',
    estimate: (minutes: number) => `~${minutes}${NB}min`,
  },

  duration: {
    seconds: (n: number) => `${n}${NB}s`,
    minutes: (n: number) => `${n}${NB}min`,
    minutesSeconds: (m: number, s: number) => `${m}${NB}min${NB}${String(s).padStart(2, '0')}`,
    hours: (n: number) => `${n}${NB}h`,
    hoursMinutes: (h: number, m: number) => `${h}${NB}h${NB}${String(m).padStart(2, '0')}`,
  },

  time: (hour: number, minute: number) => timeOfDay(hour, minute),

  source: {
    later: 'Added afterwards',
    get chat() {
      return `Logged by ${assistantName()}`;
    },
    timer: 'Timed session',
  },

  log: {
    notDone: (name: string) => `${name}, not done`,
    roundNote: (round: number, note: string) => `Round ${round}: ${note}`,
    rounds: (done: string, planned: number) => `${done}/${planned} ${pluralEn(planned, 'round', 'rounds')}`,
    short: 'Cut short',
  },

  feeling: {
    label: 'Overall feeling',
    levels: ['Very hard', 'Hard', 'OK', 'Good', 'Easy'],
  },

  effort: {
    label: 'Effort',
    unrated: 'Not rated yet',
    value: (rpe: number, word: string) => `${rpe} out of 10, ${word}`,
    words: { 1: 'Very easy', 3: 'Easy', 5: 'Moderate', 7: 'Hard', 9: 'Very hard', 10: 'All out' },
    legend: ['Easy', 'Moderate', 'Hard', 'All out'],
    pill: (round: number, rpe: number) => `Round ${round}, effort ${rpe}`,
    pillNote: (round: number) => `Round ${round}, a note`,
    pillUnrated: (round: number) => `Round ${round}, not rated`,
    roundShort: (round: number) => `R${round}`,
    title: (name: string, round: number) => `${name} · Round ${round}`,
    track: 'Effort',
    note: 'A note on this round (optional)',
    hint: 'Tap a number or slide along the bar.',
    clear: 'Clear',
    save: 'Rate',
    skip: 'Skip',
    quickNotes: ['Feels tight', 'Pain', 'Too heavy', 'Too light', 'Check form'],
  },

  form: {
    titleNew: 'Session done',
    titleEdit: 'Edit the session',
    programme: 'Programme',
    session: 'Session',
    date: 'Date',
    time: 'Time',
    duration: 'Duration in minutes',
    durationUnit: 'min',
    rounds: 'Rounds done',
    roundsLabel: (done: number, planned: number) => `Rounds done: ${done} of ${planned}`,
    round: (n: number) => `Round ${n}`,
    roundDone: 'done',
    roundNotDone: 'not done',
    done: 'Done',
    doneNamed: (name: string) => `Done, ${name}`,
    reps: 'Reps',
    load: 'Load',
    notes: 'Notes',
    delete: 'Delete the session',
    save: 'Save',
    offline: 'Offline: programmes can’t be reached.',
    missing: 'Not found: this session may have been deleted.',
  },

  history: {
    mode: 'View',
    day: 'Day',
    week: 'Week',
    emptyDay: 'No session that day.',
    emptyWeek: 'No session this week.',
    offline: 'Offline: the history can’t be reached.',
    previousWeeks: 'Previous weeks',
    previousDay: 'Previous day',
    nextDay: 'Next day',
    previousWeek: 'Previous week',
    nextWeek: 'Next week',
    thisWeek: 'This week',
    lastWeek: 'Last week',
    weekOf: (day: string) => `Week of ${day}`,
    today: 'Today',
    yesterday: 'Yesterday',
    weekDay: (day: string, n: number) => `${day}, ${n} ${pluralEn(n, 'session', 'sessions')}`,
    weekDayNone: (day: string) => `${day}, no session`,
  },

  toast: {
    added: 'Session added',
    deleted: 'Session deleted',
    updated: 'Session updated',
    effortSaved: 'Effort rated',
    saved: 'Session saved',
    undo: 'Undo',
  },

  phase: {
    prepare: 'Ready?',
    work: 'Work',
    rest: 'Rest',
    roundRest: 'End of round',
    circuitRest: 'Next circuit',
  },

  run: {
    chipPosition: (n: number, total: number) => `${n}/${total}`,
    chipRound: (n: number, total: number) => `Round ${n}/${total}`,
    addRest: `Add 30${NB}s of rest`,
    done: 'Done, next exercise',
    next: 'Next exercise',
    pause: 'Pause',
    play: 'Resume',
    previous: 'Previous exercise',
    skip: 'Skip this exercise',
    effortDismiss: 'Close the effort rating',
    effortMore: 'More',
    effortTitle: (name: string, round: number, rounds: number) =>
      rounds > 1 ? `Effort · ${name} · Round ${round}/${rounds}` : `Effort · ${name}`,
    missingSession: 'This session is no longer in the programme.',
    get noProgramme() {
      return `No programme yet: ask ${assistantName()} for one.`;
    },
    end: 'End',
    endConfirm: 'Finish',
    endContinue: 'Keep going',
    endTitle: 'Finish the session and log what you did?',
    exerciseHint: 'Opens the exercise sheet',
    exerciseIn: (circuit: string) => `In this session: ${circuit}`,
    exerciseRest: (d: string) => `${d} rest`,
    last: 'Last exercise · Finish strong',
    outline: 'Outline',
    outlineCircuit: (n: number) => `Circuit ${n}`,
    outlineCurrent: 'Now',
    outlineDone: 'Done',
    paused: 'Paused',
    progress: (n: number, total: number) => `Step ${n} of ${total}`,
    soundMute: 'Mute',
    soundUnmute: 'Unmute',
    then: (name: string) => `Then · ${name}`,
    upcoming: 'Up next',
    speechComplete: 'Session done, well done!',
    speechWork: (name: string, amount: string) => `${name}. ${amount}`,
    speechRest: (phase: string, next: string) => `${phase}. Then, ${next}`,
    speechSeconds: (n: number) => `${n} ${pluralEn(n, 'second', 'seconds')}`,
    speechMinutes: (n: number) => `${n} ${pluralEn(n, 'minute', 'minutes')}`,
    keys: 'Space: pause · Enter: done · ← →: steps · Esc: end',
  },

  bilan: {
    discard: 'Don’t save',
    discardConfirm: 'Discard',
    discardKeep: 'Keep going',
    discardTitle: 'Discard this session?',
    done: 'Done',
    load: 'Load',
    reps: 'Reps',
    kickerCompleted: 'Session done',
    kickerStopped: 'Session stopped',
    notes: 'Notes',
    notesPlaceholder: 'How did it go?',
    rounds: (n: number) => `Rounds done out of ${n}`,
    save: 'Save',
    titleCompleted: 'Well done!',
    titleStopped: 'Summary',
    toRate: 'To rate',
    toRateFooter: 'One tap is enough. Anything left unrated is sent as it is.',
    toRateRow: (name: string, round: number) => `${name} · Round ${round}`,
    uncounted: 'The effort of a round not counted isn’t saved. Raise “Rounds done” to keep it.',
    unsent: 'Not sent yet: the session stays saved in this browser until it’s sent.',
  },
};

export const sportCopy = localized({ fr, en });
