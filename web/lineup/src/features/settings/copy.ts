/** The words of Réglages. */

import { assistantName, thatAssistant } from '../../shared/assistant';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const settingsCopy = {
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
    days: (n: number) => `${n} ${plural(n, 'jour', 'jours')}`,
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
      waiting_send: (days: number) => `Attend que le mail parte, puis ${days} ${plural(days, 'jour', 'jours')} sans réponse`,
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
    switchable: 'Sur ce hub',
    serverSide: 'À mettre en place sur le serveur',
    perDevice: 'Se règle sur chaque appareil, dans ses notifications.',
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
