/** The words of the chat (docs/hub-api.md §20). */

import { assistantName, before } from '../../shared/assistant';

const plural = (count: number, one: string, many: string) => (count === 1 ? one : many);
const counted = (count: number, one: string, many: string) => `${count} ${plural(count, one, many)}`;

export const chatCopy = {
  get title() {
    return `Discussion avec ${assistantName()}`;
  },
  place: 'Discussion',
  empty: {
    get title() {
      return `Écris à ${assistantName()}`;
    },
    body: 'Une question, une photo, un message vocal. Ce qui doit agir t’est d’abord proposé ici, et ne part qu’avec ton accord.',
  },
  older: 'Messages précédents',
  loadingOlder: 'Chargement…',
  newMessages: 'Nouveaux messages',
  you: 'Toi',
  get assistant() {
    return assistantName();
  },
  /** The assistant's card, opened from the chat's title, as a contact's in a messaging app. */
  profile: {
    /** « Fiche de Sam », « Fiche d’Alma »: the card's title and the label of the chat's title. */
    get title() {
      return `Fiche ${before('de', assistantName())}`;
    },
    waits: 'quelque chose t’attend',
    back: 'Discussion',
    rows: {
      portrait: 'Ce qu’il sait de toi',
      dreams: 'Ses nuits',
      followUps: 'Relances',
      sentinel: 'Ce qu’il surveille',
      approvals: 'Ce qu’il fait seul',
    },
    portraitWaiting: (n: number) => counted(n, 'ligne à valider', 'lignes à valider'),
    portraitFacts: (n: number) => counted(n, 'fait retenu', 'faits retenus'),
    portraitNone: 'Rien de retenu pour l’instant',
    dreamsDream: 'Un rêve cette nuit',
    dreamsIdea: 'Une idée ce matin',
    dreamsFacts: (n: number) => counted(n, 'chose apprise cette nuit', 'choses apprises cette nuit'),
    dreamsNone: 'Rien de neuf',
    followUpsAsked: (n: number) => counted(n, 'relance à décider', 'relances à décider'),
    followUpsOpen: (n: number) => counted(n, 'mail suivi', 'mails suivis'),
    followUpsNone: 'Aucun mail suivi',
    sentinelNew: (n: number) => counted(n, 'nouvel appareil', 'nouveaux appareils'),
    sentinelRules: (n: number) => counted(n, 'règle active', 'règles actives'),
    sentinelNone: 'Aucune règle active',
    approvalsGrants: (n: number) => counted(n, 'autorisation', 'autorisations'),
    approvalsNone: 'Aucune autorisation pour l’instant',
    approvalsOff: 'Coupé',
  },
  working: {
    get label() {
      return `${assistantName()} travaille`;
    },
    stop: 'Arrêter',
    stopHint: 'Échap',
    queued: 'En attente',
  },
  steps: (count: number) => `${count} ${plural(count, 'étape', 'étapes')}`,
  composer: {
    get placeholder() {
      return `Message à ${assistantName()}`;
    },
    label: 'Message',
    send: 'Envoyer',
    attach: 'Joindre un fichier',
    photo: 'Prendre une photo',
    remove: (name: string) => `Retirer ${name}`,
    hint: 'Entrée pour envoyer, Maj + Entrée pour aller à la ligne',
    tooMany: 'Quatre fichiers au plus par message.',
    tooBig: (name: string) => `${name} dépasse 10 Mo.`,
    tooMuch: 'Les fichiers dépassent 15 Mo ensemble.',
    dropHere: 'Dépose les fichiers pour les joindre',
    failed: 'Le message n’est pas parti. Réessaie.',
  },
  voice: {
    record: 'Message vocal',
    recordHint: 'Touche pour enregistrer, ou maintiens et relâche pour envoyer',
    recording: 'Enregistrement',
    send: 'Envoyer le message vocal',
    cancel: 'Annuler l’enregistrement',
    unavailable: 'Les messages vocaux demandent la transcription sur le hub (WHISPER_MODEL).',
    unsupported: 'Ce navigateur ne sait pas enregistrer le micro.',
    denied: 'Le micro est refusé : autorise-le dans les réglages du site, puis réessaie.',
    noDevice: 'Aucun micro trouvé.',
    failed: 'L’enregistrement a échoué.',
    transcribing: 'Transcription…',
    transcript: 'Transcription',
    play: 'Écouter',
    pause: 'Pause',
    tooShort: 'Trop court : maintiens un peu plus longtemps.',
  },
  card: {
    title: (count: number) =>
      count === 0
        ? 'Actions proposées'
        : `${count} ${plural(count, 'action attend', 'actions attendent')} ton accord`,
    others:
      'Ces actions viennent d’une demande qui a lu un contenu écrit par d’autres (un e-mail, une page, un fichier). Vérifie chaque ligne avant d’accepter.',
    hostile:
      'Le contenu lu contenait des instructions adressées à un assistant. Ces actions peuvent venir de son auteur, pas de toi : vérifie chaque ligne, rien n’est coché d’office.',
    plan: 'Plan en plusieurs étapes',
    approveSelected: (count: number) => (count > 0 ? `Accepter la sélection (${count})` : 'Accepter la sélection'),
    approveAll: 'Tout accepter',
    confirmAll: 'Confirmer : tout accepter',
    decline: 'Refuser la sélection',
    shortcut: 'Ctrl Entrée accepte la sélection',
    status: {
      pending: 'En attente',
      running: 'En cours',
      done: 'Fait',
      failed: 'Échec',
      declined: 'Refusée',
      expired: 'Expirée',
    },
    changed: 'Ces actions ont changé depuis : voici la liste à jour, choisis à nouveau.',
    busy: (name: string) => `${name} travaille encore dans cette discussion : réessaie dans un instant.`,
    done: (count: number) => `${count} ${plural(count, 'action faite', 'actions faites')}`,
    declined: (count: number) => `${count} ${plural(count, 'action refusée', 'actions refusées')}`,
    expires: (when: string) => `Expire ${when}`,
  },
  other: {
    title: 'Ailleurs',
    waiting: (count: number, label: string) =>
      `${count} ${plural(count, 'action attend', 'actions attendent')} dans ${label}`,
    note: (label: string) => `Le résultat est envoyé dans ${label}, comme si tu avais coché son sondage.`,
  },
  choice: {
    send: 'Répondre',
    answered: 'Ta réponse',
  },
  result: 'Résultat',
  link: {
    leads: 'Ce lien mène à',
    elsewhere: 'Ce lien mène ailleurs',
    check: 'Vérifie avant de l’ouvrir.',
    open: 'Ouvrir quand même',
    cancel: 'Annuler',
    reasons: {
      scheme: 'Ce n’est pas un lien web ordinaire.',
      userinfo: 'L’adresse cache un autre nom avant « @ ».',
      ip: 'Il mène à une adresse en chiffres, pas à un nom de site.',
      homograph: 'Le nom du site contient des caractères qui imitent d’autres lettres.',
      shortener: 'C’est un lien raccourci : sa vraie destination n’apparaît qu’à l’ouverture.',
      mismatch: 'Son texte affiche un autre site que celui où il mène.',
      unfamiliar: 'L’assistant l’a écrit après avoir lu des contenus d’autres personnes, et tu n’as jamais ouvert ce site ici.',
      deeplink: 'Il déclenche une action dans Lineup, et l’assistant l’a écrit après avoir lu des contenus d’autres personnes.',
    },
  },
  file: (name: string, size: string) => `${name}, ${size}`,
  sizes: { kb: 'Ko', mb: 'Mo' },
  offline: 'Hors ligne : la discussion reprend dès le retour du réseau.',
  polling: 'Connexion en direct indisponible : actualisation toutes les quelques secondes.',
  loadFailed: 'La discussion n’a pas pu être chargée.',
  retry: 'Réessayer',
};
