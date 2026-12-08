/** The words of the chat (docs/hub-api.md §20). */

import { assistantName, assistantPossessive, before } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

const counted = (count: number, one: string, many: string) => `${count} ${pluralFr(count, one, many)}`;
const countedEn = (count: number, one: string, many: string) => `${count} ${pluralEn(count, one, many)}`;

const fr = {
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
  steps: (count: number) => `${count} ${pluralFr(count,'étape', 'étapes')}`,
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
        : `${count} ${pluralFr(count,'action attend', 'actions attendent')} ton accord`,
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
    done: (count: number) => `${count} ${pluralFr(count,'action faite', 'actions faites')}`,
    declined: (count: number) => `${count} ${pluralFr(count,'action refusée', 'actions refusées')}`,
    expires: (when: string) => `Expire ${when}`,
  },
  other: {
    title: 'Ailleurs',
    waiting: (count: number, label: string) =>
      `${count} ${pluralFr(count,'action attend', 'actions attendent')} dans ${label}`,
    note: (label: string) => `Le résultat est envoyé dans ${label}, comme si tu avais coché son sondage.`,
  },
  choice: {
    send: 'Répondre',
    answered: (answers: string) => `Ta réponse : ${answers}`,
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

const en: typeof fr = {
  get title() {
    return `Chat with ${assistantName()}`;
  },
  place: 'Chat',
  empty: {
    get title() {
      return `Write to ${assistantName()}`;
    },
    body: 'A question, a photo, a voice message. Anything that would act is offered to you here first, and only goes ahead once you agree.',
  },
  older: 'Earlier messages',
  loadingOlder: 'Loading…',
  newMessages: 'New messages',
  you: 'You',
  get assistant() {
    return assistantName();
  },
  profile: {
    get title() {
      return `${assistantPossessive()} profile`;
    },
    waits: 'something is waiting for you',
    back: 'Chat',
    rows: {
      get portrait() {
        return `What ${assistantName()} knows about you`;
      },
      get dreams() {
        return `${assistantPossessive()} nights`;
      },
      followUps: 'Follow-ups',
      get sentinel() {
        return `What ${assistantName()} watches`;
      },
      get approvals() {
        return `What ${assistantName()} does on its own`;
      },
    },
    portraitWaiting: (n: number) => countedEn(n, 'line to confirm', 'lines to confirm'),
    portraitFacts: (n: number) => countedEn(n, 'fact remembered', 'facts remembered'),
    portraitNone: 'Nothing remembered yet',
    dreamsDream: 'A dream last night',
    dreamsIdea: 'An idea this morning',
    dreamsFacts: (n: number) => countedEn(n, 'thing learned last night', 'things learned last night'),
    dreamsNone: 'Nothing new',
    followUpsAsked: (n: number) => countedEn(n, 'follow-up to decide', 'follow-ups to decide'),
    followUpsOpen: (n: number) => countedEn(n, 'email tracked', 'emails tracked'),
    followUpsNone: 'No email tracked',
    sentinelNew: (n: number) => countedEn(n, 'new device', 'new devices'),
    sentinelRules: (n: number) => countedEn(n, 'active rule', 'active rules'),
    sentinelNone: 'No active rule',
    approvalsGrants: (n: number) => countedEn(n, 'approval', 'approvals'),
    approvalsNone: 'No approvals yet',
    approvalsOff: 'Off',
  },
  working: {
    get label() {
      return `${assistantName()} is working`;
    },
    stop: 'Stop',
    stopHint: 'Esc',
    queued: 'Waiting',
  },
  steps: (count: number) => `${count} ${pluralEn(count, 'step', 'steps')}`,
  composer: {
    get placeholder() {
      return `Message ${assistantName()}`;
    },
    label: 'Message',
    send: 'Send',
    attach: 'Attach a file',
    photo: 'Take a photo',
    remove: (name: string) => `Remove ${name}`,
    hint: 'Enter to send, Shift + Enter for a new line',
    tooMany: 'Four files at most per message.',
    tooBig: (name: string) => `${name} is over 10 MB.`,
    tooMuch: 'The files are over 15 MB together.',
    dropHere: 'Drop the files to attach them',
    failed: 'The message didn’t go out. Try again.',
  },
  voice: {
    record: 'Voice message',
    recordHint: 'Tap to record, or hold and release to send',
    recording: 'Recording',
    send: 'Send the voice message',
    cancel: 'Cancel the recording',
    unavailable: 'Voice messages need transcription on the hub (WHISPER_MODEL).',
    unsupported: 'This browser can’t record from the microphone.',
    denied: 'The microphone is blocked: allow it in the site settings, then try again.',
    noDevice: 'No microphone found.',
    failed: 'The recording failed.',
    transcribing: 'Transcribing…',
    transcript: 'Transcript',
    play: 'Play',
    pause: 'Pause',
    tooShort: 'Too short: hold a little longer.',
  },
  card: {
    title: (count: number) =>
      count === 0
        ? 'Proposed actions'
        : `${count} ${pluralEn(count, 'action waits', 'actions wait')} for your approval`,
    others:
      'These actions come from a request that read content written by others (an email, a page, a file). Check each line before you accept.',
    hostile:
      'The content read held instructions meant for an assistant. These actions may come from its author, not from you: check each line, nothing is ticked for you.',
    plan: 'Multi-step plan',
    approveSelected: (count: number) => (count > 0 ? `Accept selected (${count})` : 'Accept selected'),
    approveAll: 'Accept all',
    confirmAll: 'Confirm: accept all',
    decline: 'Decline selected',
    shortcut: 'Ctrl Enter accepts the selection',
    status: {
      pending: 'Waiting',
      running: 'Running',
      done: 'Done',
      failed: 'Failed',
      declined: 'Declined',
      expired: 'Expired',
    },
    changed: 'These actions have changed since: here is the updated list, choose again.',
    busy: (name: string) => `${name} is still working in this chat: try again in a moment.`,
    done: (count: number) => `${count} ${pluralEn(count, 'action done', 'actions done')}`,
    declined: (count: number) => `${count} ${pluralEn(count, 'action declined', 'actions declined')}`,
    expires: (when: string) => `Expires ${when}`,
  },
  other: {
    title: 'Elsewhere',
    waiting: (count: number, label: string) =>
      `${count} ${pluralEn(count, 'action waits', 'actions wait')} in ${label}`,
    note: (label: string) => `The result is sent to ${label}, as if you had ticked its poll.`,
  },
  choice: {
    send: 'Reply',
    answered: (answers: string) => `Your answer: ${answers}`,
  },
  result: 'Result',
  link: {
    leads: 'This link leads to',
    elsewhere: 'This link leads elsewhere',
    check: 'Check before you open it.',
    open: 'Open anyway',
    cancel: 'Cancel',
    reasons: {
      scheme: 'It isn’t an ordinary web link.',
      userinfo: 'The address hides another name before “@”.',
      ip: 'It leads to an address in digits, not to a site name.',
      homograph: 'The site name has characters that imitate other letters.',
      shortener: 'It’s a shortened link: its real destination only shows once opened.',
      mismatch: 'Its text shows a different site from the one it leads to.',
      unfamiliar: 'The assistant wrote it after reading other people’s content, and you have never opened this site here.',
      deeplink: 'It triggers an action in Lineup, and the assistant wrote it after reading other people’s content.',
    },
  },
  file: (name: string, size: string) => `${name}, ${size}`,
  sizes: { kb: 'KB', mb: 'MB' },
  offline: 'Offline: the chat resumes as soon as the network is back.',
  polling: 'Live connection unavailable: refreshing every few seconds.',
  loadFailed: 'The chat couldn’t be loaded.',
  retry: 'Try again',
};

export const chatCopy = localized({ fr, en });
