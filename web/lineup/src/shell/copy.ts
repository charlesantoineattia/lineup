/** The words of the window around the screens (the native app's `Shell` table). */

import { assistantPossessive, ofAssistant } from '../shared/assistant';
import { localized } from '../shared/i18n';

/** The narrow no-break space before a French colon. */
const NNBSP = ' ';

const fr = {
  appName: 'Lineup',
  groups: {
    pro: 'Pro',
    perso: 'Perso',
  },
  place: {
    today: 'Aujourd’hui',
    chat: 'Discussion',
    knowledge: 'Savoir',
    portrait: 'Portrait',
    dreams: 'Rêves',
    places: 'Lieux',
    pullRequests: 'Pull requests',
    reviews: 'Revues demandées',
    pipelines: 'Pipelines',
    issues: 'Issues',
    proReminders: 'Rappels',
    handoffs: 'Handoffs',
    sessions: 'Sessions',
    sport: 'Sport',
    meals: 'Journal alimentaire',
    recipes: 'Recettes',
    guides: 'Guides',
    persoReminders: 'Rappels',
    get tasks() {
      return `Tâches ${ofAssistant()}`;
    },
    timers: 'Minuteurs',
    search: 'Recherche',
    settings: 'Réglages',
  },
  sidebar: 'Barre latérale',
  showSidebar: 'Afficher la barre latérale',
  hideSidebar: 'Masquer la barre latérale',
  refresh: 'Actualiser',
  search: 'Rechercher dans Lineup',
  settings: 'Réglages',
  sync: {
    fresh: (time: string) => `À jour · ${time}`,
    offline: (time: string) => `Hors ligne · données de ${time}`,
    failed: (time: string) => `Synchro en échec · ${time}`,
    unpaired: 'Non appairé',
    loading: 'Préparation…',
  },
  plainHttp: {
    badge: 'Non chiffré',
    detail: `Connexion sans HTTPS sur le réseau local${NNBSP}: quelqu’un sur le même Wi-Fi pourrait voir tes échanges. À éviter sur un Wi-Fi partagé.`,
  },
  palette: {
    title: 'Palette de commandes',
    placeholder: 'Chercher une PR, un rappel, une action…',
    soon: 'Bientôt : la recherche et les actions arrivent ici.',
    goTo: (place: string) => `Aller à ${place}`,
  },
  shortcuts: {
    hint: 'Raccourcis : Ctrl K palette, Ctrl 1 2 3 espace, Ctrl R actualiser, J K se déplacer.',
  },
  placeholder: {
    soon: 'Bientôt.',
    item: (id: string) => `Élément : ${id}`,
  },
  notFound: 'Cette page n’existe pas.',
  backToToday: 'Revenir à Aujourd’hui',
};

const en: typeof fr = {
  appName: 'Lineup',
  groups: {
    pro: 'Pro',
    perso: 'Perso',
  },
  place: {
    today: 'Today',
    chat: 'Chat',
    knowledge: 'Knowledge',
    portrait: 'Portrait',
    dreams: 'Dreams',
    places: 'Places',
    pullRequests: 'Pull requests',
    reviews: 'Review requests',
    pipelines: 'Pipelines',
    issues: 'Issues',
    proReminders: 'Reminders',
    handoffs: 'Handoffs',
    sessions: 'Sessions',
    sport: 'Sport',
    meals: 'Food journal',
    recipes: 'Recipes',
    guides: 'Guides',
    persoReminders: 'Reminders',
    get tasks() {
      return `${assistantPossessive()} tasks`;
    },
    timers: 'Timers',
    search: 'Search',
    settings: 'Settings',
  },
  sidebar: 'Sidebar',
  showSidebar: 'Show the sidebar',
  hideSidebar: 'Hide the sidebar',
  refresh: 'Refresh',
  search: 'Search Lineup',
  settings: 'Settings',
  sync: {
    fresh: (time: string) => `Up to date · ${time}`,
    offline: (time: string) => `Offline · data from ${time}`,
    failed: (time: string) => `Sync failed · ${time}`,
    unpaired: 'Not paired',
    loading: 'Preparing…',
  },
  plainHttp: {
    badge: 'Not encrypted',
    detail:
      'Connected without HTTPS on the home network: someone on the same Wi-Fi could see what you exchange. Avoid a shared Wi-Fi.',
  },
  palette: {
    title: 'Command palette',
    placeholder: 'Find a PR, a reminder, an action…',
    soon: 'Coming soon: search and actions will show here.',
    goTo: (place: string) => `Go to ${place}`,
  },
  shortcuts: {
    hint: 'Shortcuts: Ctrl K palette, Ctrl 1 2 3 space, Ctrl R refresh, J K move.',
  },
  placeholder: {
    soon: 'Coming soon.',
    item: (id: string) => `Item: ${id}`,
  },
  notFound: 'This page doesn’t exist.',
  backToToday: 'Back to Today',
};

export const shellCopy = localized({ fr, en });
