/**
 * Words used by more than one feature (the native app's `Common` table). French typography:
 * a typographic apostrophe (’), a narrow no-break space ( ) before ? ! : ; and a
 * no-break space ( ) between a number and its unit. `copy.test.ts` checks every copy
 * module for it.
 */

import type { HubError } from '../api/errors';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const commonCopy = {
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
      `${name}, ${n} ${plural(n, 'élément à traiter', 'éléments à traiter')}`,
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
    durationDays: (n: number) => `${n} ${plural(n, 'jour', 'jours')}`,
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
