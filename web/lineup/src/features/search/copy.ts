/** The words of Recherche and the palette (the native `Search.xcstrings`, DESIGN §3.5, §8). */

import { ofAssistant } from '../../shared/assistant';

const NB = ' ';
const NNB = ' ';
const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const searchCopy = {
  title: 'Recherche',
  field: 'PR, rappels, recettes, sessions…',
  paletteField: 'Chercher ou lancer une action',
  paletteHint: 'Tape > pour les actions, #412 pour une PR, @repo pour un dépôt.',
  paletteTitle: 'Palette de commandes',
  results: 'Résultats',

  group: {
    actions: 'Actions',
    reminders: 'Rappels',
    handoffs: 'Handoffs',
    get tasks() {
      return `Tâches ${ofAssistant()}`;
    },
    pullRequests: 'Pull requests',
    pipelines: 'Pipelines',
    issues: 'Issues',
    programmes: 'Programmes',
    recipes: 'Recettes',
    guides: 'Guides',
    notes: 'Fiches',
    meals: 'Repas',
    sessions: 'Sessions',
  },

  filter: {
    label: 'Filtrer par type',
    pullRequests: 'PR',
    sessions: 'Sessions',
    reminders: 'Rappels',
    recipes: 'Recettes',
    empty: (name: string) => `Aucun élément dans «${NB}${name}${NB}» pour l’instant.`,
  },

  section: {
    inbox: 'À traiter',
    suggestions: 'Suggestions',
    recents: 'Récents',
    recentQueries: 'Recherches récentes',
    itemActions: 'Actions',
  },

  recent: {
    clear: 'Effacer',
    hint: 'Relance cette recherche',
  },

  seeAll: (n: number) => (n < 2 ? 'Voir le résultat' : `Voir les ${n} résultats`),
  empty: (q: string) => `Rien pour «${NB}${q}${NB}».`,
  emptyFiltered: (q: string, filter: string) => `Rien pour «${NB}${q}${NB}» dans ${filter}.`,
  emptyEverywhere: 'Chercher partout',
  emptyAutomations: 'Chercher aussi dans les automatisations',
  sessionsOffline: 'Recherche dans les sessions indisponible hors ligne.',
  hits: (n: number) => `${n} ${plural(n, 'passage', 'passages')}`,
  untitled: 'Session sans titre',

  action: {
    open: 'Ouvrir',
    browser: 'Ouvrir dans le navigateur',
    copyLink: 'Copier le lien',
    copyResume: 'Copier la commande de reprise',
    delegate: 'Confier à Claude…',
    linkCopied: 'Lien copié',
    resumeCopied: 'Commande de reprise copiée',
    copyFailed: 'Le presse-papiers n’est pas accessible.',
  },

  verb: {
    go: (place: string) => `Aller à ${place}`,
    sessionsSearch: 'Chercher dans les sessions…',
    sessionsQuery: (q: string) => `Chercher «${NB}${q}${NB}» dans les sessions`,
    refresh: 'Actualiser',
    scopeAll: 'Tout afficher',
    scopePro: 'Passer en Pro',
    scopePerso: 'Passer en Perso',
  },

  hint: {
    move: 'Choisir',
    open: 'Ouvrir',
    actions: 'Actions',
    back: 'Retour',
  },

  context: {
    review: (author: string) => `Revue demandée par ${author}`,
    for: (target: string) => `pour ${target}`,
    repeats: 'se répète',
    sessions: (n: number) => `${n} ${plural(n, 'séance', 'séances')}`,
    steps: (n: number) => `${n} ${plural(n, 'étape', 'étapes')}`,
    meal: (time: string) => `Repas de ${time}`,
  },

  day: {
    today: 'aujourd’hui',
    tomorrow: 'demain',
    yesterday: 'hier',
  },

  issue: {
    open: 'Ouverte',
    closed: 'Fermée',
  },

  build: {
    canceled: 'Annulé',
    failed: 'Échoué',
    partially_succeeded: 'Réussi en partie',
    queued: 'En file d’attente',
    running: 'En cours',
    succeeded: 'Réussi',
    unknown: 'État inconnu',
  } as Record<string, string>,

  waiting: {
    abandoned: 'Abandonnée',
    changes_from_us: 'Changements demandés',
    ci: 'CI en cours',
    ci_fix: 'CI à réparer',
    ci_requeue: 'CI à relancer',
    closed: 'Fermée',
    conflict_fix: 'Conflit',
    merge: 'Prête à fusionner',
    merged: 'Fusionnée',
    review: 'En attente de revue',
    review_then_ci_requeue: 'Revue, puis CI à relancer',
  } as Record<string, string>,
  mergeFirst: (n: number) => `Après #${n}`,

  scopeLabel: (name: string) => `Espace affiché${NNB}: ${name}`,
};
