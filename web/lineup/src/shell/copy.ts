/** The words of the window around the screens (the native app's `Shell` table). */

import { ofAssistant } from '../shared/assistant';

export const shellCopy = {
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
