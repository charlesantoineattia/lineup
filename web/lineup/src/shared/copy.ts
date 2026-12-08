/**
 * Words used by more than one feature (the native app's `Common` table), one table per
 * language (`i18n.ts`); English keeps the typographic apostrophe and puts no space before
 * ? ! : ;. French typography:
 * a typographic apostrophe (’), a narrow no-break space ( ) before ? ! : ; and a
 * no-break space ( ) between a number and its unit. `copy.test.ts` checks every copy
 * module for it.
 */

import type { HubError } from '../api/errors';
import { localized, pluralEn, pluralFr } from './i18n';

const fr = {
  appName: 'Lineup',
  cancel: 'Annuler',
  close: 'Fermer',
  retry: 'Réessayer',
  refresh: 'Actualiser',
  refreshed: 'Actualisé.',
  refreshedAdo: 'Actualisé. Azure DevOps se met à jour depuis l’ordinateur qui y a accès.',
  loading: 'Chargement',
  preparing: 'Préparation…',
  open: 'Ouvrir',
  soon: 'Bientôt.',
  nothingSelected: 'Rien de sélectionné.',
  seeAll: (n: number) => `Tout voir (${n})`,
  seeLess: 'Afficher moins',
  unread: 'non lu',
  unreadFeminine: 'non lue',

  scope: {
    label: 'Espace affiché',
    all: 'Tout',
    pro: 'Pro',
    perso: 'Perso',
    hiddenAttention: (n: number, name: string) =>
      `${name}, ${n} ${pluralFr(n,'élément à traiter', 'éléments à traiter')}`,
  },

  age: {
    now: 'à l’instant',
    minutes: (n: number) => `${n} min`,
    hours: (n: number) => `${n} h`,
    yesterday: 'hier',
    days: (n: number) => `${n} j`,
    agoMinutes: (n: number) => `il y a ${n} min`,
    agoHours: (n: number) => `il y a ${n} h`,
    agoDays: (n: number) => `il y a ${n} j`,
    durationHours: (n: number) => `${n} h`,
    durationDays: (n: number) => `${n} ${pluralFr(n,'jour', 'jours')}`,
  },

  day: {
    today: 'aujourd’hui',
    tomorrow: 'demain',
    yesterday: 'hier',
    todayTitle: 'Aujourd’hui',
    yesterdayTitle: 'Hier',
    on: (day: string) => `le ${day}`,
    lastNight: 'Cette nuit',
    nightBetween: (evening: string, morning: string) => `Nuit de ${evening} à ${morning}`,
    nightOf: (day: string) => `Nuit du ${day}`,
  },

  source: {
    github: 'GitHub',
    ado: 'Azure DevOps',
    notes: 'Rappels et handoffs',
    kb: 'Savoir',
    sessions: 'Sessions',
  },

  freshness: {
    chip: (source: string, age: string) => `${source} · ${age}`,
    chipBy: (source: string, computer: string, age: string) => `${source} · ${computer}, ${age}`,
    never: 'Jamais actualisé',
    lowPower: ' · actualisation ralentie (batterie)',
    errors: 'La veille des PR a rencontré une erreur',
    detail: (day: string, time: string, by: string) => `Actualisé le ${day} à ${time} par ${by}.`,
    detailNoMachine: (day: string, time: string) => `Actualisé le ${day} à ${time}.`,
    adoNote: 'Les PR Azure DevOps ne sont lues que par l’ordinateur qui y a accès. L’app montre le dernier état qu’il a envoyé.',
    bannerStale: (source: string, span: string) => `${source} n’a pas été actualisé depuis ${span}.`,
    bannerStaleNotes: (span: string) => `Rappels et handoffs n’ont pas été actualisés depuis ${span}.`,
    bannerAdo: (span: string) => `L’ordinateur qui lit Azure DevOps n’a pas synchronisé depuis ${span}. Ces PR ont pu changer.`,
    staleMany: (names: string) => `Données en retard : ${names}.`,
  },

  banner: {
    offline: (time: string) => `Hors ligne · données de ${time}`,
    offlineShort: 'Hors ligne.',
    unpaired: 'Cet appareil n’est plus appairé.',
    unpairedAction: 'Appairer à nouveau',
  },

  state: {
    offlineEmpty: 'Hors ligne, et rien en mémoire pour l’instant.',
    sendFailed: 'Échec de l’envoi',
    unavailableOffline: 'Indisponible hors ligne',
  },

  status: {
    attention: 'À traiter',
    waiting: 'En attente',
    running: 'En cours',
    ready: 'Prêt',
    quiet: 'Rien à faire',
    acknowledged: 'Acquitté',
    parked: 'De côté',
    asLastSeen: 'état vu pour la dernière fois',
  },

  space: {
    pro: 'Pro',
    perso: 'Perso',
  },

  error: {
    unauthorized: 'Cet appareil n’est plus appairé.',
    notFound: 'Introuvable : cet élément a peut-être été fermé sur un ordinateur.',
    runsByItself: 'Ce handoff s’exécute seul : il se change sur l’ordinateur.',
    hostUnreachable: 'Depuis Azure DevOps uniquement.',
    hostRefused: (detail: string) => `GitHub a refusé : ${detail}`,
    hostRefusedUnknown: 'GitHub a refusé cette action. Vois la PR sur GitHub.',
    disabled: 'Actions GitHub désactivées sur le serveur.',
    changedElsewhere: 'Modifié ailleurs entre-temps. Voici la dernière version.',
    tooLarge: 'Trop volumineux. Raccourcis le texte ou réduis la photo.',
    rateLimited: 'Trop de tentatives. Réessaie dans une minute.',
    nameTaken: 'Une note porte déjà ce nom. Change le titre et réessaie.',
    upstream: (time: string) => `GitHub ne répond pas. Tes données restent celles de ${time}.`,
    upstreamUnknown: 'GitHub ne répond pas.',
    server: (ago: string) => `Le serveur ne répond pas. Dernière synchro ${ago}.`,
    serverUnknown: 'Le serveur ne répond pas.',
    offline: 'Hors ligne.',
    unknown: 'Quelque chose n’a pas marché. Réessaie.',
  },
};

const en: typeof fr = {
  appName: 'Lineup',
  cancel: 'Cancel',
  close: 'Close',
  retry: 'Try again',
  refresh: 'Refresh',
  refreshed: 'Refreshed.',
  refreshedAdo: 'Refreshed. Azure DevOps updates from the computer that can reach it.',
  loading: 'Loading',
  preparing: 'Preparing…',
  open: 'Open',
  soon: 'Coming soon.',
  nothingSelected: 'Nothing selected.',
  seeAll: (n: number) => `See all (${n})`,
  seeLess: 'Show less',
  unread: 'unread',
  unreadFeminine: 'unread',

  scope: {
    label: 'Space shown',
    all: 'All',
    pro: 'Pro',
    perso: 'Perso',
    hiddenAttention: (n: number, name: string) =>
      `${name}, ${n} ${pluralEn(n, 'item to handle', 'items to handle')}`,
  },

  age: {
    now: 'just now',
    minutes: (n: number) => `${n} min`,
    hours: (n: number) => `${n} h`,
    yesterday: 'yesterday',
    days: (n: number) => `${n} d`,
    agoMinutes: (n: number) => `${n} min ago`,
    agoHours: (n: number) => `${n} h ago`,
    agoDays: (n: number) => `${n} d ago`,
    durationHours: (n: number) => `${n} h`,
    durationDays: (n: number) => `${n} ${pluralEn(n, 'day', 'days')}`,
  },

  day: {
    today: 'today',
    tomorrow: 'tomorrow',
    yesterday: 'yesterday',
    todayTitle: 'Today',
    yesterdayTitle: 'Yesterday',
    on: (day: string) => `on ${day}`,
    lastNight: 'Last night',
    nightBetween: (evening: string, _morning: string) => `${evening} night`,
    nightOf: (day: string) => `Night of ${day}`,
  },

  source: {
    github: 'GitHub',
    ado: 'Azure DevOps',
    notes: 'Reminders and handoffs',
    kb: 'Knowledge',
    sessions: 'Sessions',
  },

  freshness: {
    chip: (source: string, age: string) => `${source} · ${age}`,
    chipBy: (source: string, computer: string, age: string) => `${source} · ${computer}, ${age}`,
    never: 'Never refreshed',
    lowPower: ' · refreshing less often (battery)',
    errors: 'The PR watch ran into an error',
    detail: (day: string, time: string, by: string) => `Refreshed on ${day} at ${time} by ${by}.`,
    detailNoMachine: (day: string, time: string) => `Refreshed on ${day} at ${time}.`,
    adoNote: 'Azure DevOps pull requests are read only by the computer that can reach it. The app shows the last state it sent.',
    bannerStale: (source: string, span: string) => `${source} hasn’t been refreshed for ${span}.`,
    bannerStaleNotes: (span: string) => `Reminders and handoffs haven’t been refreshed for ${span}.`,
    bannerAdo: (span: string) => `The computer that reads Azure DevOps hasn’t synced for ${span}. These PRs may have changed.`,
    staleMany: (names: string) => `Data behind: ${names}.`,
  },

  banner: {
    offline: (time: string) => `Offline · data from ${time}`,
    offlineShort: 'Offline.',
    unpaired: 'This device is no longer paired.',
    unpairedAction: 'Pair again',
  },

  state: {
    offlineEmpty: 'Offline, and nothing saved yet.',
    sendFailed: 'Couldn’t send',
    unavailableOffline: 'Unavailable offline',
  },

  status: {
    attention: 'To handle',
    waiting: 'Waiting',
    running: 'Running',
    ready: 'Ready',
    quiet: 'Nothing to do',
    acknowledged: 'Acknowledged',
    parked: 'Set aside',
    asLastSeen: 'state last seen',
  },

  space: {
    pro: 'Pro',
    perso: 'Perso',
  },

  error: {
    unauthorized: 'This device is no longer paired.',
    notFound: 'Not found: it may have been closed on a computer.',
    runsByItself: 'This handoff runs by itself: change it on the computer.',
    hostUnreachable: 'From Azure DevOps only.',
    hostRefused: (detail: string) => `GitHub refused: ${detail}`,
    hostRefusedUnknown: 'GitHub refused this action. See the PR on GitHub.',
    disabled: 'GitHub actions are turned off on the server.',
    changedElsewhere: 'Changed elsewhere in the meantime. Here is the latest version.',
    tooLarge: 'Too large. Shorten the text or shrink the photo.',
    rateLimited: 'Too many tries. Try again in a minute.',
    nameTaken: 'A note already has this name. Change the title and try again.',
    upstream: (time: string) => `GitHub isn’t answering. Your data stays as of ${time}.`,
    upstreamUnknown: 'GitHub isn’t answering.',
    server: (ago: string) => `The server isn’t answering. Last sync ${ago}.`,
    serverUnknown: 'The server isn’t answering.',
    offline: 'Offline.',
    unknown: 'Something went wrong. Try again.',
  },
};

export const commonCopy = localized({ fr, en });

/**
 * The sentence for a failed call (DESIGN §10). `dataFrom` is the time of what stays shown
 * ("14:32"), `lastSync` how long ago the last good answer came ("il y a 12 min").
 */
export function errorMessage(error: HubError, context: { dataFrom?: string; lastSync?: string } = {}): string {
  const copy = commonCopy.error;
  switch (error.code) {
    case 'unauthorized':
      return copy.unauthorized;
    case 'not_found':
      return copy.notFound;
    case 'runs_by_itself':
      return copy.runsByItself;
    case 'host_unreachable':
      return copy.hostUnreachable;
    case 'host_refused':
      return error.detail ? copy.hostRefused(error.detail) : copy.hostRefusedUnknown;
    case 'disabled':
      return copy.disabled;
    case 'changed_elsewhere':
      return copy.changedElsewhere;
    case 'too_large':
      return copy.tooLarge;
    case 'rate_limited':
      return copy.rateLimited;
    case 'name_taken':
      return copy.nameTaken;
    case 'invalid':
      return error.detail;
    case 'upstream':
      return context.dataFrom ? copy.upstream(context.dataFrom) : copy.upstreamUnknown;
    case 'internal':
    case 'timeout':
      return context.lastSync ? copy.server(context.lastSync) : copy.serverUnknown;
    case 'offline':
      return copy.offline;
    default:
      return copy.unknown;
  }
}
