/**
 * The words of the web's passkeys (docs/hub-api.md §2.7): the step after pairing, the lock
 * on « Mes positions » in Lieux, and the list in Réglages, in French and English.
 */

import { localized } from '../../shared/i18n';

/** French typography: a narrow no-break space before : ; ? ! and inside « », a no-break one before a unit. */
const NNBSP = ' ';
const NBSP = ' ';

const fr = {
  enroll: {
    title: 'Une clé d’accès pour tes positions',
    body: `L’historique de tes positions ne s’ouvre dans ce navigateur qu’avec une clé d’accès${NNBSP}: Face ID, Touch ID, Windows Hello ou une clé de sécurité. Elle se crée maintenant, juste après l’appairage, ou jamais sur ce navigateur.`,
    create: 'Créer une clé d’accès',
    creating: 'Création…',
    skip: 'Plus tard',
    skipNote: 'Sans clé d’accès, l’historique des positions reste dans l’app.',
    created: `Clé d’accès créée${NNBSP}: l’historique de tes positions s’ouvre ici avec elle.`,
    next: 'Continuer',
    cancelled: 'La clé d’accès n’a pas été créée. Réessaie, ou continue sans.',
    closed: `Le temps pour créer une clé d’accès est passé${NNBSP}: appaire à nouveau ce navigateur avec un code de ton iPhone ou de ton Mac pour en créer une.`,
    refused: 'Le hub n’a pas accepté cette clé d’accès. Réessaie.',
  },

  positions: {
    locked: 'Elles s’ouvrent ici avec la clé d’accès de ce navigateur, et se referment au bout de quelques minutes.',
    unlock: 'Déverrouiller avec une clé d’accès',
    unlocking: 'Vérification…',
    lock: 'Verrouiller',
    noPasskey: `Sans clé d’accès, l’historique des positions reste dans l’app. Pour en créer une, appaire à nouveau ce navigateur avec un code de ton iPhone ou de ton Mac${NNBSP}: elle se propose juste après.`,
    untrusted: `Ce navigateur a été appairé avec un code d’un autre navigateur${NNBSP}: l’historique des positions reste dans l’app.`,
    needsDomain: `L’historique des positions demande d’ouvrir Lineup par un nom de domaine ou un nom Tailscale${NNBSP}: par une adresse IP, il reste verrouillé ici, et s’ouvre dans l’app.`,
    unavailable: `Ce hub ne gère pas les clés d’accès${NNBSP}: l’historique des positions reste dans l’app.`,
    unsupported: `Ce navigateur ne gère pas les clés d’accès${NNBSP}: l’historique des positions reste dans l’app.`,
    cancelled: 'Clé d’accès non vérifiée.',
    refused: 'Le hub n’a pas reconnu la clé d’accès. Réessaie.',
    empty: 'Aucune position sur cette période.',
    loading: 'Chargement…',
    more: 'Afficher plus',
    span: (start: string, end: string) => (start === end ? start : `${start} – ${end}`),
    count: (n: number) => (n < 2 ? `${n}${NBSP}position` : `${n}${NBSP}positions`),
    accuracy: (m: number) => `à ${m}${NBSP}m près`,
    unnamed: 'Lieu pas encore nommé',
    pending: `Le hub nomme encore certains lieux${NNBSP}: rouvre la liste dans un moment.`,
    kept: (days: number) => (days === 1 ? 'Le hub garde 1 jour de positions.' : `Le hub garde ${days} jours de positions.`),
  },

  list: {
    title: 'Clés d’accès',
    footer: 'Une clé d’accès par navigateur, créée juste après son appairage, pour ouvrir l’historique des positions. Supprimer un appareil supprime ses clés.',
    none: 'Aucune clé d’accès.',
    loading: 'Chargement…',
    thisBrowser: 'Ce navigateur',
    created: (date: string) => `Créée le ${date}`,
    used: (date: string) => `utilisée le ${date}`,
    neverUsed: 'jamais utilisée',
    remove: 'Supprimer',
    removeLabel: (device: string) => `Supprimer la clé d’accès de ${device}`,
    removeConfirm: `Supprimer cette clé d’accès${NNBSP}? Ce navigateur n’ouvrira plus l’historique des positions.`,
    failed: 'Le hub n’a pas pu supprimer la clé d’accès. Réessaie.',
  },
};

const en: typeof fr = {
  enroll: {
    title: 'A passkey for your positions',
    body: 'In this browser, your position history opens only with a passkey: Face ID, Touch ID, Windows Hello or a security key. It is made now, right after pairing, or never on this browser.',
    create: 'Create a passkey',
    creating: 'Creating…',
    skip: 'Later',
    skipNote: 'Without a passkey, the position history stays in the app.',
    created: 'Passkey created: your position history opens here with it.',
    next: 'Continue',
    cancelled: 'The passkey was not created. Try again, or go on without it.',
    closed: 'The time to create a passkey is over: pair this browser again with a code from your iPhone or Mac to create one.',
    refused: 'The hub did not accept this passkey. Try again.',
  },
  positions: {
    locked: 'They open here with this browser’s passkey, and close again after a few minutes.',
    unlock: 'Unlock with a passkey',
    unlocking: 'Checking…',
    lock: 'Lock',
    noPasskey: 'Without a passkey, the position history stays in the app. To create one, pair this browser again with a code from your iPhone or Mac: it is offered right after.',
    untrusted: 'This browser was paired with a code from another browser: the position history stays in the app.',
    needsDomain: 'The position history needs Lineup opened at a domain name or a Tailscale name: at an IP address it stays locked here, and opens in the app.',
    unavailable: 'This hub does not handle passkeys: the position history stays in the app.',
    unsupported: 'This browser does not handle passkeys: the position history stays in the app.',
    cancelled: 'Passkey not checked.',
    refused: 'The hub did not recognise the passkey. Try again.',
    empty: 'No position in this period.',
    loading: 'Loading…',
    more: 'Show more',
    span: (start: string, end: string) => (start === end ? start : `${start} – ${end}`),
    count: (n: number) => (n === 1 ? '1 position' : `${n} positions`),
    accuracy: (m: number) => `within ${m}${NBSP}m`,
    unnamed: 'Place not named yet',
    pending: 'The hub is still naming some places: open the list again in a moment.',
    kept: (days: number) => (days === 1 ? 'The hub keeps 1 day of positions.' : `The hub keeps ${days} days of positions.`),
  },
  list: {
    title: 'Passkeys',
    footer: 'One passkey per browser, made right after its pairing, to open the position history. Removing a device removes its passkeys.',
    none: 'No passkey.',
    loading: 'Loading…',
    thisBrowser: 'This browser',
    created: (date: string) => `Created on ${date}`,
    used: (date: string) => `used on ${date}`,
    neverUsed: 'never used',
    remove: 'Remove',
    removeLabel: (device: string) => `Remove the passkey of ${device}`,
    removeConfirm: 'Remove this passkey? This browser will no longer open the position history.',
    failed: 'The hub could not remove the passkey. Try again.',
  },
};

export const passkeyCopy = localized({ fr, en });
// Each part on its own, so a screen may name it at the top of its module and still read the
// current language.
export const enrollCopy = localized({ fr: fr.enroll, en: en.enroll });
export const positionsCopy = localized({ fr: fr.positions, en: en.positions });
export const passkeyListCopy = localized({ fr: fr.list, en: en.list });
