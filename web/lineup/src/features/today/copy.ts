/** The words of Aujourd'hui (the native `Today` and `TodayCore` tables). */

import type { AttentionReason } from '../../api/overview';
import { assistantName } from '../../shared/assistant';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export type TodaySectionId = 'running' | 'attention' | 'news' | 'sinceYesterday' | 'today' | 'resume' | 'ready';

export const todayCopy = {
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
    prs: (n: number) => `${n} ${plural(n, 'PR prête à fusionner', 'PR prêtes à fusionner')}`,
    issues: (n: number) => `${n} ${plural(n, 'issue mise à jour', 'issues mises à jour')}`,
    other: (n: number) => `${n} ${plural(n, 'autre élément prêt', 'autres éléments prêts')}`,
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
      others: (n: number) => `et ${n} ${plural(n, 'autre', 'autres')}`,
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
