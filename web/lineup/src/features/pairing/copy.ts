/** The words of the pairing screen (the native app's `Onboarding` table, adapted to a browser). */

import { assistantName } from '../../shared/assistant';

export const pairingCopy = {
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
