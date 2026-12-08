/** The words of Aujourd'hui (the native `Today` and `TodayCore` tables). */

import type { AttentionReason } from '../../api/overview';
import { assistantName } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

export type TodaySectionId = 'running' | 'attention' | 'news' | 'sinceYesterday' | 'today' | 'resume' | 'ready';

const fr = {
  title: 'Aujourd’hui',

  sentence: {
    none: 'Rien ne t’attend.',
    count: (n: number) => (n === 1 ? 'Une chose t’attend.' : `${n} choses t’attendent.`),
    checked: (time: string) => `Dernière vérification à ${time}.`,
    nextReminder: (when: string) => `Prochain rappel ${when}.`,
    whenDay: (day: string, time: string) => `${day} à ${time}`,
    whenDate: (date: string, time: string) => `le ${date} à ${time}`,
  },

  section: {
    running: 'En cours',
    attention: 'À traiter',
    news: 'Nouveautés',
    sinceYesterday: 'Depuis hier',
    today: 'Aujourd’hui',
    resume: 'Reprendre',
    ready: 'Prêt',
  } satisfies Record<TodaySectionId, string>,

  /** What an item waits for (DESIGN §5, §6.2). An unknown reason shows no phrase. */
  reason: {
    conflict_fix: 'Conflit à résoudre',
    ci_requeue: 'CI à relancer',
    ci_fix: 'CI à réparer',
    changes_from_us: 'Modifications demandées',
    unread_comment: 'Nouveau commentaire',
    run_failed: 'Échec',
    review_requested: 'Revue demandée',
    due: 'À faire',
    needs_you: 'Attend ta réponse',
    failed: 'En échec',
    open_elsewhere: 'Ouvert sur un autre ordinateur',
    running: 'En cours',
    voted: 'Nouveau vote',
    ci_green: 'CI au vert',
    commented: 'Nouveau commentaire',
    run_done: 'Terminé',
    merged: 'Fusionnée',
    closed: 'Fermée',
    updated: 'Mise à jour',
    get estimated() {
      return `${assistantName()} a estimé tes repas`;
    },
    merge: 'Prête à fusionner',
  } satisfies Partial<Record<AttentionReason, string>>,

  failure: {
    github: 'Pull requests indisponibles',
    ado: 'PR Azure DevOps indisponibles',
    notes: 'Rappels et handoffs indisponibles',
  },

  meals: {
    none: 'Rien de noté aujourd’hui',
    summary: (meals: number, protein: number) => `${meals} repas · ${protein} g prot`,
    protein: 'Protéines',
    energy: 'Énergie',
    photo: 'Photo du repas',
    gauge: (label: string, value: string, unit: string, low: string, high: string, band: string) =>
      `${label}, ${value} ${unit}, ${band} de ${low} à ${high}.`,
    under: 'sous la cible',
    within: 'dans la cible',
    over: 'au-dessus de la cible',
  },

  workout: {
    last: (day: string, session: string) => `Dernière séance : ${day} · ${session}`,
    lastUndated: (session: string) => `Dernière séance : ${session}`,
  },

  ready: {
    prs: (n: number) => `${n} ${pluralFr(n, 'PR prête à fusionner', 'PR prêtes à fusionner')}`,
    issues: (n: number) => `${n} ${pluralFr(n, 'issue mise à jour', 'issues mises à jour')}`,
    other: (n: number) => `${n} ${pluralFr(n, 'autre élément prêt', 'autres éléments prêts')}`,
    show: 'Afficher',
    hide: 'Masquer',
  },

  task: {
    by: (agent: string) => `Par ${agent}`,
    now: 'maintenant',
  },

  session: {
    when: (age: string, machine: string) => `${age} · ${machine}`,
  },

  running: {
    since: (elapsed: string) => `depuis ${elapsed}`,
  },

  empty: 'Rien ici pour l’instant.',

  /** « Nouveautés »: a row read, or the whole section (DESIGN §5). */
  read: {
    action: 'Marquer comme lu',
    all: 'Tout marquer lu',
    toast: 'Marqué comme lu',
    allToast: 'Nouveautés marquées comme lues',
  },

  /** The Perso hero card (DESIGN §7.1). */
  hero: {
    label: 'À la une en Perso',
    resume: 'Reprendre',
    start: 'Commencer',
    step: (step: number, steps: number) => `étape ${step} sur ${steps}`,
    run: {
      kicker: 'Séance en cours',
      title: (session: string) => `Reprendre · ${session}`,
    },
    timer: {
      kicker: 'Minuteur',
      ringing: 'Minuteur terminé',
      done: 'C’est prêt.',
      stop: 'Arrêter',
      all: 'Voir les minuteurs',
      others: (n: number) => `et ${n} ${pluralFr(n, 'autre', 'autres')}`,
    },
    cooking: {
      kicker: 'Reprendre pas à pas',
    },
    meal: {
      kicker: 'Journal alimentaire',
      title: (moment: string) => `${moment} ?`,
      subtitle: 'Rien de noté pour ce repas.',
      text: 'Noter un repas',
    },
    next: {
      kicker: 'Prochaine séance',
      title: (session: string, estimate: string) => `${session} · ${estimate}`,
    },
    moment: {
      breakfast: 'Petit-déjeuner',
      lunch: 'Déjeuner',
      dinner: 'Dîner',
    },
  },
};

const en: typeof fr = {
  title: 'Today',

  sentence: {
    none: 'Nothing is waiting for you.',
    count: (n: number) => (n === 1 ? 'One thing is waiting for you.' : `${n} things are waiting for you.`),
    checked: (time: string) => `Last checked at ${time}.`,
    nextReminder: (when: string) => `Next reminder ${when}.`,
    whenDay: (day: string, time: string) => `${day} at ${time}`,
    whenDate: (date: string, time: string) => `on ${date} at ${time}`,
  },

  section: {
    running: 'Running',
    attention: 'To handle',
    news: 'New',
    sinceYesterday: 'Since yesterday',
    today: 'Today',
    resume: 'Resume',
    ready: 'Ready',
  },

  reason: {
    conflict_fix: 'Conflict to resolve',
    ci_requeue: 'CI to rerun',
    ci_fix: 'CI to fix',
    changes_from_us: 'Changes requested',
    unread_comment: 'New comment',
    run_failed: 'Failed',
    review_requested: 'Review requested',
    due: 'To do',
    needs_you: 'Waiting for your answer',
    failed: 'Failing',
    open_elsewhere: 'Open on another computer',
    running: 'Running',
    voted: 'New vote',
    ci_green: 'CI green',
    commented: 'New comment',
    run_done: 'Done',
    merged: 'Merged',
    closed: 'Closed',
    updated: 'Updated',
    get estimated() {
      return `${assistantName()} estimated your meals`;
    },
    merge: 'Ready to merge',
  },

  failure: {
    github: 'Pull requests unavailable',
    ado: 'Azure DevOps PRs unavailable',
    notes: 'Reminders and handoffs unavailable',
  },

  meals: {
    none: 'Nothing logged today',
    summary: (meals: number, protein: number) =>
      `${meals} ${pluralEn(meals, 'meal', 'meals')} · ${protein} g protein`,
    protein: 'Protein',
    energy: 'Energy',
    photo: 'Meal photo',
    gauge: (label: string, value: string, unit: string, low: string, high: string, band: string) =>
      `${label}, ${value} ${unit}, ${band} of ${low} to ${high}.`,
    under: 'under the target',
    within: 'within the target',
    over: 'over the target',
  },

  workout: {
    last: (day: string, session: string) => `Last session: ${day} · ${session}`,
    lastUndated: (session: string) => `Last session: ${session}`,
  },

  ready: {
    prs: (n: number) => `${n} ${pluralEn(n, 'PR ready to merge', 'PRs ready to merge')}`,
    issues: (n: number) => `${n} ${pluralEn(n, 'issue updated', 'issues updated')}`,
    other: (n: number) => `${n} ${pluralEn(n, 'other item ready', 'other items ready')}`,
    show: 'Show',
    hide: 'Hide',
  },

  task: {
    by: (agent: string) => `By ${agent}`,
    now: 'now',
  },

  session: {
    when: (age: string, machine: string) => `${age} · ${machine}`,
  },

  running: {
    since: (elapsed: string) => `for ${elapsed}`,
  },

  read: {
    action: 'Mark as read',
    all: 'Mark all as read',
    toast: 'Marked as read',
    allToast: 'News marked as read',
  },

  empty: 'Nothing here yet.',

  hero: {
    label: 'Featured in Perso',
    resume: 'Resume',
    start: 'Start',
    step: (step: number, steps: number) => `step ${step} of ${steps}`,
    run: {
      kicker: 'Session in progress',
      title: (session: string) => `Resume · ${session}`,
    },
    timer: {
      kicker: 'Timer',
      ringing: 'Timer done',
      done: 'It’s ready.',
      stop: 'Stop',
      all: 'See timers',
      others: (n: number) => `and ${n} ${pluralEn(n, 'other', 'others')}`,
    },
    cooking: {
      kicker: 'Resume step by step',
    },
    meal: {
      kicker: 'Food journal',
      title: (moment: string) => `${moment}?`,
      subtitle: 'Nothing logged for this meal.',
      text: 'Log a meal',
    },
    next: {
      kicker: 'Next session',
      title: (session: string, estimate: string) => `${session} · ${estimate}`,
    },
    moment: {
      breakfast: 'Breakfast',
      lunch: 'Lunch',
      dinner: 'Dinner',
    },
  },
};

export const todayCopy = localized({ fr, en });
