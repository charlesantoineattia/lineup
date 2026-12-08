/** The words of Réglages, in French and English (`shared/i18n.ts`). */

import { assistantName, thatAssistant } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

const fr = {
  title: 'Réglages',
  thisDevice: 'Cet appareil',
  machine: (machine: string) => `Ordinateur : ${machine}`,
  noMachine: 'Ordinateur : aucun',
  version: (version: string) => `Version web ${version}`,
  signOut: 'Déconnecter',
  signingOut: 'Déconnexion…',
  signOutConfirm: 'Déconnecter ce navigateur ? Le serveur oublie cet appareil : il faudra un nouveau code pour l’appairer à nouveau.',
  signOutFooter: 'Efface la clé de ce navigateur et ce qu’il garde des données. Les autres appareils restent appairés.',
  rest: 'Les autres réglages arrivent bientôt.',
  language: 'Langue',
  languageHub: (name: string) => `Celle du hub (${name})`,
  languageBrowser: (name: string) => `Celle du navigateur (${name})`,
  languageFooter: 'Gardée sur cet appareil seulement.',

  assistant: {
    get title() {
      return assistantName();
    },
    back: 'Réglages',
    followUps: 'Relances',
    get followUpsFooter() {
      return `Les mails ${thatAssistant()} surveille après un brouillon : sans réponse au bout de quelques jours, une relance t’est proposée.`;
    },
    sentinel: 'Sentinelle',
    get sentinelFooter() {
      return `Ce ${thatAssistant()} surveille à la maison : un nouvel appareil sur le Wi-Fi, un mouvement pendant ton absence, les batteries.`;
    },
    approvals: 'Autorisations',
    get approvalsFooter() {
      return `Ce ${thatAssistant()} fait sans te demander, et ce qui est compté avant de te le proposer.`;
    },
    loading: 'Chargement…',
    actions: (name: string) => `Actions pour « ${name} »`,
    error: {
      closed: 'Cette relance est terminée : il n’y a plus rien à attendre.',
      tooMany: '50 autorisations au plus : retires-en une d’abord.',
      storage: 'Le hub n’a pas pu garder le changement. Réessaie.',
      invalid: 'Le hub a refusé cette valeur.',
    },
  },

  followUps: {
    off: 'Les relances ne sont pas en place sur le hub.',
    enabled: 'Relancer les mails sans réponse',
    defaultDays: 'Attente par défaut',
    days: (n: number) => `${n} ${pluralFr(n, 'jour', 'jours')}`,
    get footer() {
      return `${assistantName()} regarde tes mails envoyés de 8 h à 21 h, et te demande dans le chat s’il faut relancer quand personne n’a répondu.`;
    },
    get footerOff() {
      return `Coupé, ${assistantName()} ne lit aucune boîte et ne demande rien. Les relances sont gardées et reprennent quand tu rallumes.`;
    },
    empty: 'Aucune relance en cours.',
    open: 'En cours',
    closed: 'Terminées',
    closedFooter: 'Une relance terminée depuis plus de 60 jours est oubliée.',
    move: 'Changer le jour',
    moveDay: 'Me demander le',
    moveWait: 'Attendre (jours)',
    get moveFooter() {
      return `${assistantName()} te demande ce jour-là s’il faut relancer, si personne n’a répondu d’ici là.`;
    },
    get moveFooterUnsent() {
      return `Le mail n’est pas encore parti : ${assistantName()} attendra ces jours-là après son envoi.`;
    },
    save: 'Enregistrer',
    drop: 'Laisser tomber',
    dropTitle: (who: string) => `Laisser tomber la relance de « ${who} » ?`,
    get dropMessage() {
      return `${assistantName()} ne te demandera plus rien pour ce mail.`;
    },
    moved: 'Jour changé',
    dropped: 'Relance laissée tomber',
    status: {
      waiting_send: (days: number) => `Attend que le mail parte, puis ${days} ${pluralFr(days, 'jour', 'jours')} sans réponse`,
      waiting_reply: (day: string) => `Attend une réponse · ${assistantName()} te demande le ${day}`,
      get asked() {
        return `Sans réponse : ${assistantName()} t’a demandé s’il faut relancer`;
      },
      answered: 'Répondu',
      get drafted() {
        return `Relance écrite par ${assistantName()}`;
      },
      dropped: 'Laissée tomber',
      unknown: 'État inconnu',
    },
  },

  sentinel: {
    off: 'La sentinelle est coupée sur le hub, ou il n’a ni routeur, ni Netatmo, ni Nuki.',
    rules: 'Règles',
    ruleFailed: 'La dernière vérification a échoué.',
    checked: (ago: string) => `Vérifié ${ago}`,
    missing: {
      router: 'Indisponible : aucun routeur n’est configuré sur le hub. Allumée, la règle tourne dès qu’il l’est.',
      netatmo: 'Indisponible : les caméras Netatmo ne sont pas configurées sur le hub. Allumée, la règle tourne dès qu’elles le sont.',
      presence: 'Indisponible : il faut le contrôle de départ allumé, avec ton téléphone suivi sur le Wi-Fi. Seul lui voit quand tu rentres.',
      nuki_or_netatmo: 'Indisponible : ni serrure Nuki ni Netatmo configurée sur le hub.',
      unknown: 'Indisponible : il manque un appareil sur le hub.',
    },
    away: 'Tu es absent, d’après le contrôle de départ.',
    home: 'Tu es à la maison, d’après le contrôle de départ.',
    awayUnknown: 'Le contrôle de départ ne sait pas si tu es là.',
    alerts: 'Dernières alertes',
    alertsEmpty: 'Aucune alerte récente.',
    devices: 'Appareils sur le réseau',
    devicesEmpty: 'La box n’a encore montré aucun appareil.',
    devicesFooter: '« Je le connais » le range parmi les connus, « Inconnu » le garde à l’œil. Pour le bloquer, passe par l’administration de ta box.',
    status: { known: 'connu', new: 'nouveau', flagged: 'inconnu' },
    connection: { wifi: 'Wi-Fi', guest_wifi: 'Wi-Fi invités', ethernet: 'Ethernet' },
    seen: (ago: string) => `vu ${ago}`,
    markKnown: 'Je le connais',
    markFlagged: 'Inconnu',
    rename: 'Renommer',
    renameField: 'Ton nom pour cet appareil',
    renameMessage: (name: string) => `La box l’appelle « ${name} ». Laisse vide pour reprendre ce nom.`,
    forget: 'Oublier',
    forgetTitle: (name: string) => `Oublier « ${name} » ?`,
    get forgetMessage() {
      return `S’il revient sur le Wi-Fi, ${assistantName()} te le signale comme un nouvel appareil.`;
    },
    forgotten: 'Appareil oublié',
  },

  features: {
    title: 'Fonctionnalités',
    linkFooter: 'Ce que l’app montre, sur tous tes appareils : repas, sport, rappels…',
    footer:
      'Coupée, une fonctionnalité disparaît de l’app sur tous tes appareils. Ses données restent sur le hub et reviennent quand tu la rallumes.',
    off: 'Ce hub ne permet pas encore de choisir ses fonctionnalités.',
    intro: 'Tout ce que Lineup sait faire, rangé comme à l’installation, et où en est chaque chose.',
    state: { on: 'Activé', off: 'Désactivé', connect: 'À connecter', device: 'Sur chaque téléphone' },
    other: 'Autres',
    toConnect: (n: number) => `${n} ${pluralFr(n, 'chose', 'choses')} à connecter`,
    toConnectFooter: 'Elles se connectent sur le serveur : relance l’assistant de configuration, il les propose en premier.',
    guide: 'Guide',
    guideFor: (label: string) => `Guide : ${label}`,
    perDevice: 'Se règle dans l’app Lineup de chaque téléphone, dans Réglages › Notifications.',
    serverOnly: 'Se change dans les réglages du serveur.',
    serverFallback: 'Elle se met en place sur le serveur, avec l’assistant de configuration.',
    restartOn: 'Allumée : elle apparaîtra au prochain démarrage du serveur.',
    get restartAssistant() {
      return `Allumée ici ; ${assistantName()} s’en servira au prochain démarrage du serveur.`;
    },
    get restartOff() {
      return `Masquée ; ${assistantName()} s’en sert jusqu’au prochain démarrage du serveur.`;
    },
    turnedOn: (label: string) => `« ${label} » allumée`,
    turnedOff: (label: string) => `« ${label} » coupée`,
    notSetUp: 'Il faut d’abord la mettre en place sur le serveur.',
    whatsappScan:
      'Sur ton téléphone : WhatsApp › Appareils connectés › Connecter un appareil, puis scanne ce code.',
    whatsappQr: 'Code QR qui lie WhatsApp',
    whatsappStarting: 'WhatsApp démarre sur le serveur…',
    get whatsappLinked() {
      return `WhatsApp est lié : ${assistantName()} t’écrit dans « Message à vous-même ».`;
    },
    whatsappFailed: 'WhatsApp ne répond pas sur le serveur. Réessaie dans un instant.',
    browserOpen: 'Ouvrir le navigateur',
    browserFooter: 'Un lien valable dix minutes, pour ce navigateur seulement.',
    browserFailed: 'Le navigateur à distance ne répond pas encore. Réessaie dans un instant.',
  },

  mainChannels: {
    title: 'Discussion principale',
    get footer() {
      return `${assistantName()} t’écrit et te pose ses questions ici. La première réponse compte.`;
    },
    lastOne: 'Il en faut au moins une.',
    notConfigured: 'Pas configuré',
    off: 'Ce hub ne permet pas encore de choisir la discussion principale.',
    refused: 'Le hub a refusé ce choix : il faut au moins une discussion, parmi celles configurées.',
  },

  featureOff: {
    title: (label: string) => `« ${label} » est coupée sur ton hub`,
    titleUnknown: 'Cette fonctionnalité est coupée sur ton hub',
    switchable: 'Tu peux la rallumer : tout ce qu’elle gardait revient.',
    turnOn: 'Rallumer',
    turningOn: 'Allumage…',
    allFeatures: 'Voir les fonctionnalités',
  },

  approvals: {
    off: 'Le hub ne garde pas d’autorisations.',
    enabled: 'Agir sans demander',
    threshold: 'Proposer après',
    thresholdValue: (n: number) => `${n} validations`,
    explainer:
      'Seulement des actions réversibles, dans tes propres comptes, et toujours sur la cible fixée par la règle : le même dossier, la même liste, le même fournisseur. Coupé, aucune ne s’applique, mais elles sont gardées.',
    grants: 'Actives',
    grantsEmpty: 'Aucune autorisation pour l’instant.',
    usesNone: 'Pas encore utilisée',
    uses: (n: number, last: string) => `Utilisée ${n} fois, la dernière ${last}`,
    revoke: 'Retirer',
    revokeTitle: 'Retirer cette autorisation ?',
    revokeMessage: (rule: string) => `« ${rule} » : ${assistantName()} te redemandera à chaque fois, et ne te proposera plus de le faire sans demander.`,
    revoked: 'Autorisation retirée',
    counting: 'En cours de décompte',
    count: (count: number, threshold: number) => `${count}/${threshold} validations`,
    asked: 'Question posée dans le chat',
    get countingFooter() {
      return `Au seuil, ${assistantName()} te demande dans le chat s’il peut le faire sans demander. Un refus remet le compte à zéro.`;
    },
    declined: 'Refusées',
    get declinedFooter() {
      return `Tu as dit non : ${assistantName()} ne repose plus la question. Tu peux quand même l’autoriser d’ici.`;
    },
    grant: 'Autoriser',
    grantTitle: 'Autoriser sans demander ?',
    grantMessage: (rule: string) => `${assistantName()} pourra ${rule} sans te demander, toujours sur cette même cible.`,
    granted: 'Autorisation donnée',
  },
};

const en: typeof fr = {
  title: 'Settings',
  thisDevice: 'This device',
  machine: (machine: string) => `Computer: ${machine}`,
  noMachine: 'Computer: none',
  version: (version: string) => `Web version ${version}`,
  signOut: 'Sign out',
  signingOut: 'Signing out…',
  signOutConfirm: 'Sign out this browser? The server forgets this device: you’ll need a new code to pair it again.',
  signOutFooter: 'Erases this browser’s key and the data it keeps. Your other devices stay paired.',
  rest: 'More settings are coming soon.',
  language: 'Language',
  languageHub: (name: string) => `Same as the hub (${name})`,
  languageBrowser: (name: string) => `Same as the browser (${name})`,
  languageFooter: 'Kept on this device only.',

  assistant: {
    get title() {
      return assistantName();
    },
    back: 'Settings',
    followUps: 'Follow-ups',
    get followUpsFooter() {
      return `The emails ${assistantName()} watches after a draft: with no reply after a few days, you’re offered a follow-up.`;
    },
    sentinel: 'Sentinel',
    get sentinelFooter() {
      return `What ${assistantName()} watches at home: a new device on the Wi-Fi, movement while you’re away, the batteries.`;
    },
    approvals: 'Approvals',
    get approvalsFooter() {
      return `What ${assistantName()} does without asking you, and what is counted before it’s offered to you.`;
    },
    loading: 'Loading…',
    actions: (name: string) => `Actions for “${name}”`,
    error: {
      closed: 'This follow-up is over: there’s nothing left to wait for.',
      tooMany: '50 approvals at most: remove one first.',
      storage: 'The hub couldn’t keep the change. Try again.',
      invalid: 'The hub refused this value.',
    },
  },

  followUps: {
    off: 'Follow-ups aren’t set up on the hub.',
    enabled: 'Follow up unanswered emails',
    defaultDays: 'Default wait',
    days: (n: number) => `${n} ${pluralEn(n, 'day', 'days')}`,
    get footer() {
      return `${assistantName()} checks your sent emails from 8 am to 9 pm, and asks you in the chat whether to follow up when nobody has replied.`;
    },
    get footerOff() {
      return `Off, ${assistantName()} reads no mailbox and asks nothing. Follow-ups are kept and resume when you turn them back on.`;
    },
    empty: 'No follow-ups running.',
    open: 'Running',
    closed: 'Finished',
    closedFooter: 'A follow-up finished more than 60 days ago is forgotten.',
    move: 'Change the day',
    moveDay: 'Ask me on',
    moveWait: 'Wait (days)',
    get moveFooter() {
      return `${assistantName()} asks you that day whether to follow up, if nobody has replied by then.`;
    },
    get moveFooterUnsent() {
      return `The email hasn’t gone yet: ${assistantName()} will wait that many days after it’s sent.`;
    },
    save: 'Save',
    drop: 'Drop',
    dropTitle: (who: string) => `Drop the follow-up to “${who}”?`,
    get dropMessage() {
      return `${assistantName()} won’t ask you anything more about this email.`;
    },
    moved: 'Day changed',
    dropped: 'Follow-up dropped',
    status: {
      waiting_send: (days: number) => `Waiting for the email to go, then ${days} ${pluralEn(days, 'day', 'days')} without a reply`,
      waiting_reply: (day: string) => `Waiting for a reply · ${assistantName()} asks you on ${day}`,
      get asked() {
        return `No reply: ${assistantName()} asked you whether to follow up`;
      },
      answered: 'Replied',
      get drafted() {
        return `Follow-up written by ${assistantName()}`;
      },
      dropped: 'Dropped',
      unknown: 'Unknown state',
    },
  },

  sentinel: {
    off: 'The sentinel is off on the hub, or it has no router, Netatmo or Nuki.',
    rules: 'Rules',
    ruleFailed: 'The last check failed.',
    checked: (ago: string) => `Checked ${ago}`,
    missing: {
      router: 'Unavailable: no router is set up on the hub. Turned on, the rule runs as soon as one is.',
      netatmo: 'Unavailable: the Netatmo cameras aren’t set up on the hub. Turned on, the rule runs as soon as they are.',
      presence: 'Unavailable: it needs the departure check on, with your phone tracked on the Wi-Fi. Only that check sees when you come home.',
      nuki_or_netatmo: 'Unavailable: no Nuki lock or Netatmo set up on the hub.',
      unknown: 'Unavailable: a device is missing on the hub.',
    },
    away: 'You’re away, according to the departure check.',
    home: 'You’re at home, according to the departure check.',
    awayUnknown: 'The departure check doesn’t know whether you’re here.',
    alerts: 'Latest alerts',
    alertsEmpty: 'No recent alerts.',
    devices: 'Devices on the network',
    devicesEmpty: 'The router hasn’t shown any devices yet.',
    devicesFooter: '“I know it” files it with the known ones, “Unknown” keeps an eye on it. To block it, use your router’s admin page.',
    status: { known: 'known', new: 'new', flagged: 'unknown' },
    connection: { wifi: 'Wi-Fi', guest_wifi: 'Guest Wi-Fi', ethernet: 'Ethernet' },
    seen: (ago: string) => `seen ${ago}`,
    markKnown: 'I know it',
    markFlagged: 'Unknown',
    rename: 'Rename',
    renameField: 'Your name for this device',
    renameMessage: (name: string) => `The router calls it “${name}”. Leave empty to go back to that name.`,
    forget: 'Forget',
    forgetTitle: (name: string) => `Forget “${name}”?`,
    get forgetMessage() {
      return `If it comes back on the Wi-Fi, ${assistantName()} reports it as a new device.`;
    },
    forgotten: 'Device forgotten',
  },

  features: {
    title: 'Features',
    linkFooter: 'What the app shows, on all your devices: meals, sport, reminders…',
    footer:
      'Turned off, a feature disappears from the app on all your devices. Its data stays on the hub and comes back when you turn it on again.',
    off: 'This hub doesn’t let you choose its features yet.',
    intro: 'Everything Lineup can do, grouped as in the setup, and where each one stands.',
    state: { on: 'On', off: 'Off', connect: 'To connect', device: 'On each phone' },
    other: 'Other',
    toConnect: (n: number) => `${n} ${pluralEn(n, 'thing', 'things')} to connect`,
    toConnectFooter: 'They connect on the server: run the setup assistant again, it offers them first.',
    guide: 'Guide',
    guideFor: (label: string) => `Guide: ${label}`,
    perDevice: 'Set in the Lineup app on each phone, in Settings › Notifications.',
    serverOnly: 'Changed in the server’s settings.',
    serverFallback: 'It’s set up on the server, with the setup assistant.',
    restartOn: 'On: it will appear when the server next starts.',
    get restartAssistant() {
      return `On here; ${assistantName()} will use it when the server next starts.`;
    },
    get restartOff() {
      return `Hidden; ${assistantName()} uses it until the server next starts.`;
    },
    turnedOn: (label: string) => `“${label}” turned on`,
    turnedOff: (label: string) => `“${label}” turned off`,
    notSetUp: 'It needs setting up on the server first.',
    whatsappScan: 'On your phone: WhatsApp › Linked devices › Link a device, then scan this code.',
    whatsappQr: 'QR code that links WhatsApp',
    whatsappStarting: 'WhatsApp is starting on the server…',
    get whatsappLinked() {
      return `WhatsApp is linked: ${assistantName()} writes to you in “Message yourself”.`;
    },
    whatsappFailed: 'WhatsApp doesn’t answer on the server. Try again in a moment.',
    browserOpen: 'Open the browser',
    browserFooter: 'A link valid ten minutes, for this browser only.',
    browserFailed: 'The remote browser doesn’t answer yet. Try again in a moment.',
  },

  mainChannels: {
    title: 'Main chat',
    get footer() {
      return `${assistantName()} writes to you and asks its questions here. The first answer counts.`;
    },
    lastOne: 'At least one is needed.',
    notConfigured: 'Not set up',
    off: 'This hub doesn’t let you choose the main chat yet.',
    refused: 'The hub refused this choice: at least one chat is needed, among those set up.',
  },

  featureOff: {
    title: (label: string) => `“${label}” is off on your hub`,
    titleUnknown: 'This feature is off on your hub',
    switchable: 'You can turn it back on: everything it kept comes back.',
    turnOn: 'Turn back on',
    turningOn: 'Turning on…',
    allFeatures: 'See the features',
  },

  approvals: {
    off: 'The hub keeps no approvals.',
    enabled: 'Act without asking',
    threshold: 'Offer after',
    thresholdValue: (n: number) => `${n} ${pluralEn(n, 'approval', 'approvals')}`,
    explainer:
      'Only reversible actions, in your own accounts, and always on the target the rule sets: the same folder, the same list, the same supplier. Turned off, none applies, but they are kept.',
    grants: 'Active',
    grantsEmpty: 'No approvals yet.',
    usesNone: 'Not used yet',
    uses: (n: number, last: string) => `Used ${n} ${pluralEn(n, 'time', 'times')}, last ${last}`,
    revoke: 'Remove',
    revokeTitle: 'Remove this approval?',
    revokeMessage: (rule: string) => `“${rule}”: ${assistantName()} will ask you every time, and won’t offer to do it without asking any more.`,
    revoked: 'Approval removed',
    counting: 'Being counted',
    count: (count: number, threshold: number) => `${count}/${threshold} approvals`,
    asked: 'Question asked in the chat',
    get countingFooter() {
      return `At the threshold, ${assistantName()} asks you in the chat whether it may do it without asking. A no resets the count.`;
    },
    declined: 'Declined',
    get declinedFooter() {
      return `You said no: ${assistantName()} won’t ask again. You can still allow it from here.`;
    },
    grant: 'Allow',
    grantTitle: 'Allow without asking?',
    grantMessage: (rule: string) => `${assistantName()} will be able to ${rule} without asking you, always on this same target.`,
    granted: 'Approval given',
  },
};

export const settingsCopy = localized({ fr, en });

// One part each, for the screens that only read it: a module-level `settingsCopy.x` would keep
// the language of the first read.
export const assistantCopy = localized({ fr: fr.assistant, en: en.assistant });
export const followUpsCopy = localized({ fr: fr.followUps, en: en.followUps });
export const sentinelCopy = localized({ fr: fr.sentinel, en: en.sentinel });
export const featuresCopy = localized({ fr: fr.features, en: en.features });
export const featureOffCopy = localized({ fr: fr.featureOff, en: en.featureOff });
export const approvalsCopy = localized({ fr: fr.approvals, en: en.approvals });
export const mainChannelsCopy = localized({ fr: fr.mainChannels, en: en.mainChannels });
