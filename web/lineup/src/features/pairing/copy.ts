/** The words of the pairing screen (the native app's `Onboarding` table, adapted to a browser). */

import { assistantName, toAssistant } from '../../shared/assistant';
import { localized } from '../../shared/i18n';

const fr = {
  title: 'Appairer cet appareil',
  tagline: 'Tout ce qui t’attend, au même endroit.',
  get help() {
    return `Demande un code d’appairage ${toAssistant()} dans le chat, ou crée-le depuis un appareil déjà appairé, dans Réglages › Appareils.`;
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

const es: typeof fr = {
  title: 'Vincular este dispositivo',
  tagline: 'Todo lo que te espera, en un mismo lugar.',
  get help() {
    return `Pide un código de vinculación a ${assistantName()} en el chat, o créalo desde un dispositivo ya vinculado, en Ajustes › Dispositivos.`;
  },
  codeLabel: 'Código de vinculación',
  codePlaceholder: 'El código de 10 caracteres o el enlace hub://pair',
  nameLabel: 'Nombre de este dispositivo',
  nameHelp: 'Aparece en Ajustes › Dispositivos en tus otros dispositivos.',
  defaultName: 'Navegador',
  machineLabel: 'Este ordenador es',
  machineHelp: 'Sirve para saber qué handoffs te esperan aquí.',
  machineNone: 'ninguno',
  action: 'Vincular',
  working: 'Vinculando…',
  warning: 'Confirma solo si reconoces este servidor: tendrá acceso a tus PR, recordatorios y sesiones desde este navegador.',
  server: (host: string) => `Servidor: ${host}`,
  storage: 'La clave de este dispositivo se queda en este navegador, solo para este sitio.',

  revoked: 'Este dispositivo ya no está vinculado.',
  signedOut: 'Sesión cerrada. Vuelve a vincular este navegador con un código nuevo.',
  signedOutOffline:
    'Sesión cerrada en este navegador. No se pudo avisar al servidor: revoca este dispositivo desde otro, en Ajustes › Dispositivos.',

  errorExpired: 'Este código ha caducado o ya se ha usado. Pide uno nuevo.',
  errorUnreachable: 'No se puede acceder al servidor. Comprueba la conexión.',
  errorInvalidCode: 'Esto no es un código de vinculación: tiene 10 letras o cifras, o empieza por hub://pair.',
  errorOtherHost: (host: string) =>
    `Este enlace apunta a otro servidor (${host}). Abre Lineup en ese servidor para vincularlo.`,
  errorNameRequired: 'Ponle un nombre a este dispositivo.',
};

const zh: typeof fr = {
  title: '配对此设备',
  tagline: '所有等你处理的事，集中在一处。',
  get help() {
    return `在聊天中向${assistantName()}索取配对码，或在已配对设备的“设置 › 设备”中创建一个。`;
  },
  codeLabel: '配对码',
  codePlaceholder: '10 位配对码或 hub://pair 链接',
  nameLabel: '此设备的名称',
  nameHelp: '它会显示在你其他设备的“设置 › 设备”中。',
  defaultName: '浏览器',
  machineLabel: '这台电脑是',
  machineHelp: '用于了解哪些交接在这里等你。',
  machineNone: '无',
  action: '配对',
  working: '正在配对…',
  warning: '只有在你认得这个服务器时才确认：它将能从此浏览器访问你的 PR、提醒和会话。',
  server: (host: string) => `服务器：${host}`,
  storage: '此设备的密钥保存在此浏览器中，仅限本网站使用。',

  revoked: '此设备已取消配对。',
  signedOut: '已退出登录。请用新的配对码重新配对此浏览器。',
  signedOutOffline: '已在此浏览器上退出登录。无法通知服务器：请在另一台设备的“设置 › 设备”中撤销此设备。',

  errorExpired: '此配对码已过期或已被使用。请重新获取一个。',
  errorUnreachable: '无法连接服务器。请检查网络连接。',
  errorInvalidCode: '这不是配对码：配对码由 10 位字母或数字组成，或以 hub://pair 开头。',
  errorOtherHost: (host: string) => `此链接指向另一个服务器（${host}）。请在该服务器上打开 Lineup 进行配对。`,
  errorNameRequired: '请为此设备命名。',
};

export const pairingCopy = localized({ fr, en, es, zh });
