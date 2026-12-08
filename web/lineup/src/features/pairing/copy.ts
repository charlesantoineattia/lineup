/** The words of the pairing screen (the native app's `Onboarding` table, adapted to a browser). */

import { assistantName } from '../../shared/assistant';
import { localized } from '../../shared/i18n';

const fr = {
  title: 'Appairer cet appareil',
  tagline: 'Tout ce qui t’attend, au même endroit.',
  get help() {
    return `Demande un code d’appairage à ${assistantName()} dans le chat, ou crée-le depuis un appareil déjà appairé, dans Réglages › Appareils.`;
  },
  codeLabel: 'Code d’appairage',
  codePlaceholder: 'Le code à 10 caractères ou le lien hub://pair',
  nameLabel: 'Nom de cet appareil',
  nameHelp: 'Il apparaît dans Réglages › Appareils sur tes autres appareils.',
  defaultName: 'Navigateur',
  machineLabel: 'Cet ordinateur est',
  machineHelp: 'Sert à savoir quels handoffs t’attendent ici.',
  machineNone: 'aucun',
  action: 'Appairer',
  working: 'Appairage…',
  warning: 'Ne confirme que si tu reconnais ce serveur : il aura accès à tes PR, rappels et sessions depuis ce navigateur.',
  server: (host: string) => `Serveur : ${host}`,
  storage: 'La clé de cet appareil reste dans ce navigateur, pour ce site seulement.',

  revoked: 'Cet appareil n’est plus appairé.',
  signedOut: 'Déconnecté. Appaire à nouveau ce navigateur avec un nouveau code.',
  signedOutOffline:
    'Déconnecté de ce navigateur. Le serveur n’a pas pu être prévenu : révoque cet appareil depuis un autre, dans Réglages › Appareils.',

  errorExpired: 'Ce code a expiré ou a déjà servi. Demande-en un nouveau.',
  errorUnreachable: 'Serveur injoignable. Vérifie la connexion.',
  errorInvalidCode: 'Ce n’est pas un code d’appairage : il a 10 lettres ou chiffres, ou commence par hub://pair.',
  errorOtherHost: (host: string) =>
    `Ce lien vise un autre serveur (${host}). Ouvre Lineup sur ce serveur pour l’appairer.`,
  errorNameRequired: 'Donne un nom à cet appareil.',
};

const en: typeof fr = {
  title: 'Pair this device',
  tagline: 'Everything waiting for you, in one place.',
  get help() {
    return `Ask ${assistantName()} for a pairing code in the chat, or create one from a device that is already paired, in Settings › Devices.`;
  },
  codeLabel: 'Pairing code',
  codePlaceholder: 'The 10-character code or the hub://pair link',
  nameLabel: 'Name of this device',
  nameHelp: 'It shows in Settings › Devices on your other devices.',
  defaultName: 'Browser',
  machineLabel: 'This computer is',
  machineHelp: 'Used to know which handoffs are waiting for you here.',
  machineNone: 'none',
  action: 'Pair',
  working: 'Pairing…',
  warning: 'Only confirm if you recognise this server: it will have access to your PRs, reminders and sessions from this browser.',
  server: (host: string) => `Server: ${host}`,
  storage: 'This device’s key stays in this browser, for this site only.',

  revoked: 'This device is no longer paired.',
  signedOut: 'Signed out. Pair this browser again with a new code.',
  signedOutOffline:
    'Signed out of this browser. The server couldn’t be told: revoke this device from another one, in Settings › Devices.',

  errorExpired: 'This code has expired or was already used. Ask for a new one.',
  errorUnreachable: 'Server unreachable. Check the connection.',
  errorInvalidCode: 'This isn’t a pairing code: it has 10 letters or digits, or starts with hub://pair.',
  errorOtherHost: (host: string) =>
    `This link is for another server (${host}). Open Lineup on that server to pair it.`,
  errorNameRequired: 'Give this device a name.',
};

export const pairingCopy = localized({ fr, en });
