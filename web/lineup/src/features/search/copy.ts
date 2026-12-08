/**
 * The words of Recherche and the palette (the native `Search.xcstrings`, DESIGN §3.5, §8), one
 * table per language.
 */

import { assistantPossessive, ofAssistant } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

const NB = ' ';
const NNB = ' ';
const fr = {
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
  hits: (n: number) => `${n} ${pluralFr(n,'passage', 'passages')}`,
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
    sessions: (n: number) => `${n} ${pluralFr(n,'séance', 'séances')}`,
    steps: (n: number) => `${n} ${pluralFr(n,'étape', 'étapes')}`,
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

const en: typeof fr = {
  title: 'Search',
  field: 'PRs, reminders, recipes, sessions…',
  paletteField: 'Search or run an action',
  paletteHint: 'Type > for actions, #412 for a PR, @repo for a repo.',
  paletteTitle: 'Command palette',
  results: 'Results',

  group: {
    actions: 'Actions',
    reminders: 'Reminders',
    handoffs: 'Handoffs',
    get tasks() {
      return `${assistantPossessive()} tasks`;
    },
    pullRequests: 'Pull requests',
    pipelines: 'Pipelines',
    issues: 'Issues',
    programmes: 'Programmes',
    recipes: 'Recipes',
    guides: 'Guides',
    notes: 'Notes',
    meals: 'Meals',
    sessions: 'Sessions',
  },

  filter: {
    label: 'Filter by type',
    pullRequests: 'PR',
    sessions: 'Sessions',
    reminders: 'Reminders',
    recipes: 'Recipes',
    empty: (name: string) => `Nothing in “${name}” yet.`,
  },

  section: {
    inbox: 'To handle',
    suggestions: 'Suggestions',
    recents: 'Recent',
    recentQueries: 'Recent searches',
    itemActions: 'Actions',
  },

  recent: {
    clear: 'Clear',
    hint: 'Runs this search again',
  },

  seeAll: (n: number) => (n < 2 ? 'See the result' : `See the ${n} results`),
  empty: (q: string) => `Nothing for “${q}”.`,
  emptyFiltered: (q: string, filter: string) => `Nothing for “${q}” in ${filter}.`,
  emptyEverywhere: 'Search everywhere',
  emptyAutomations: 'Search the automations too',
  sessionsOffline: 'Search in sessions is unavailable offline.',
  hits: (n: number) => `${n} ${pluralEn(n, 'match', 'matches')}`,
  untitled: 'Untitled session',

  action: {
    open: 'Open',
    browser: 'Open in the browser',
    copyLink: 'Copy the link',
    copyResume: 'Copy the resume command',
    delegate: 'Hand off to Claude…',
    linkCopied: 'Link copied',
    resumeCopied: 'Resume command copied',
    copyFailed: 'The clipboard isn’t available.',
  },

  verb: {
    go: (place: string) => `Go to ${place}`,
    sessionsSearch: 'Search the sessions…',
    sessionsQuery: (q: string) => `Search “${q}” in the sessions`,
    refresh: 'Refresh',
    scopeAll: 'Show all',
    scopePro: 'Switch to Pro',
    scopePerso: 'Switch to Perso',
  },

  hint: {
    move: 'Choose',
    open: 'Open',
    actions: 'Actions',
    back: 'Back',
  },

  context: {
    review: (author: string) => `Review requested by ${author}`,
    for: (target: string) => `for ${target}`,
    repeats: 'repeats',
    sessions: (n: number) => `${n} ${pluralEn(n, 'session', 'sessions')}`,
    steps: (n: number) => `${n} ${pluralEn(n, 'step', 'steps')}`,
    meal: (time: string) => `Meal at ${time}`,
  },

  day: {
    today: 'today',
    tomorrow: 'tomorrow',
    yesterday: 'yesterday',
  },

  issue: {
    open: 'Open',
    closed: 'Closed',
  },

  build: {
    canceled: 'Cancelled',
    failed: 'Failed',
    partially_succeeded: 'Partly succeeded',
    queued: 'Queued',
    running: 'Running',
    succeeded: 'Succeeded',
    unknown: 'Unknown state',
  },

  waiting: {
    abandoned: 'Abandoned',
    changes_from_us: 'Changes requested',
    ci: 'CI running',
    ci_fix: 'CI to fix',
    ci_requeue: 'CI to rerun',
    closed: 'Closed',
    conflict_fix: 'Conflict',
    merge: 'Ready to merge',
    merged: 'Merged',
    review: 'Waiting for review',
    review_then_ci_requeue: 'Review, then CI to rerun',
  },
  mergeFirst: (n: number) => `After #${n}`,

  scopeLabel: (name: string) => `Space shown: ${name}`,
};

export const searchCopy = localized({ fr, en });
