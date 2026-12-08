/**
 * The words of Portrait and Rêves (docs/hub-api.md §21, §22), as the native app says them, in
 * French and English (`shared/i18n.ts`).
 */

import { assistantName, thatAssistant } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

/** The narrow no-break space French puts before ? ! : ; */
const NB = ' ';

const fr = {
  loading: 'Chargement…',
  cancel: 'Annuler',
  save: 'Enregistrer',
  keep: 'Garder',
  drop: 'Écarter',
  reword: 'Reformuler',
  forget: 'Oublier',
  undo: 'Annuler',
  changedElsewhere: `Ça a changé entre-temps${NB}: voici la version à jour.`,
  refused: `Ce texte n’a pas été accepté${NB}: une seule ligne, sans lien, adresse, mot de passe ni clé.`,
  answered: 'Tu as déjà répondu, peut-être depuis un autre appareil.',
  memoryOff: `La mémoire est coupée sur ton hub${NB}: rien ne peut être retenu.`,

  portrait: {
    title: 'Portrait',
    get intro() {
      return `Ce ${thatAssistant()} sait de toi aujourd’hui. Corrige ou fais oublier ce qui ne te ressemble pas.`;
    },
    off: 'Le portrait est coupé sur ton hub.',

    waiting: 'Nouveau portrait à relire',
    written: (when: string) => `Écrit ${when}, d’après tes derniers échanges.`,
    lastNight: 'cette nuit',
    waitingFooter: `Décoche ce qui ne te ressemble pas, reformule une ligne si besoin, puis adopte-le. Tant que tu ne l’as pas adopté, il ne sert à rien.`,
    whatMoved: 'Ce qui change',
    adopt: 'Adopter',
    adoptCount: (kept: number, total: number) => `Adopter ${kept} ${pluralFr(kept, 'ligne', 'lignes')} sur ${total}`,
    refuse: 'Refuser',
    refuseTitle: `Refuser ce portrait${NB}?`,
    refuseMessage: 'Il ne servira pas. Un autre sera proposé la semaine prochaine.',
    adopted: 'Portrait adopté',
    refused: 'Portrait refusé',
    allDropped: `Toutes les lignes sont écartées${NB}: refuse le portrait plutôt.`,

    mine: 'Ton portrait',
    since: (when: string) => `Adopté ${when}`,
    get mineFooter() {
      return `${assistantName()} le relit avant chaque réponse pour mieux te comprendre. Ce que tu dis sur le moment passe toujours avant.`;
    },
    get noPortrait() {
      return `Pas encore de portrait. Une fois par semaine, ${assistantName()} en écrit un d’après vos échanges, et tu le relis avant qu’il serve.`;
    },
    forgetLineTitle: `Oublier cette ligne${NB}?`,
    forgetLineMessage: (text: string) => `« ${text} » sortira de ton portrait.`,
    lineForgotten: 'Ligne oubliée',
    lineReworded: 'Ligne reformulée',
    forgetAll: 'Oublier tout le portrait',
    forgetAllTitle: `Oublier ton portrait${NB}?`,
    forgetAllMessage: 'Il ne servira plus à aucune réponse. Un nouveau portrait à relire, s’il y en a un, reste là.',
    forgotten: 'Portrait oublié',

    memory: 'Retenu sur toi',
    memoryFooter: `Ce que tu as demandé de retenir, dans la discussion ou dans Rêves. Relu avant chaque réponse${NB}; une phrase reformulée compte d’aujourd’hui.`,
    memoryEmpty: 'Rien de retenu pour l’instant. Dis « retiens que… » dans la discussion.',
    memoryUnavailable: 'Ce qui est retenu n’a pas pu être lu pour l’instant. Réessaie dans un moment.',
    factSince: (when: string) => `Retenu ${when}`,
    factUntil: (day: string) => `jusqu’au ${day}`,
    forgetFactTitle: `Oublier cette phrase${NB}?`,
    forgetFactMessage: `Elle ne sera plus retenue${NB}: aucune réponse ne s’en servira.`,
    factForgotten: 'Phrase oubliée',
    factReworded: 'Phrase reformulée',
    searchFacts: 'Chercher dans ce qui est retenu',
    noMatch: 'Rien ne correspond.',
    toKeepLink: (count: number) =>
      count < 2 ? `${count} chose apprise la nuit, à retenir si tu veux` : `${count} choses apprises la nuit, à retenir si tu veux`,

    habits: 'Tes habitudes',
    record: (hits: number, checked: number, days: number) => `Vu juste ${hits} fois sur ${checked} ces ${days} derniers jours`,
    noRecord: `Rien de vérifié pour l’instant${NB}: il faut quelques jours d’échanges.`,
    sure: (hits: number, checked: number) => `Les plus probables${NB}: ${hits} fois sur ${checked}`,
    told: `Ça tombe juste assez souvent${NB}: le briefing du matin s’en sert pour te préparer une réponse.`,
    notTold: 'Le briefing du matin n’en parle pas tant que ça ne tombe pas juste assez souvent.',
    habitsFooter: `Chaque nuit, ce que tu vas sans doute demander le lendemain est noté, puis vérifié la nuit d’après. Ça ne déclenche jamais rien${NB}: ça sert seulement à mieux te répondre.`,
    today: 'Attendu aujourd’hui',
    todayEmpty: 'Rien d’attendu pour aujourd’hui.',
    recent: 'Vérifié les jours d’avant',
    likelihood: (confidence: number): string => (confidence >= 0.7 ? 'Très probable' : confidence >= 0.4 ? 'Probable' : 'Possible'),
    cameTrue: 'C’est arrivé',
    missed: 'Pas arrivé',
    unchecked: 'Pas encore vérifié',
  },

  dreams: {
    title: 'Rêves',
    get intro() {
      return `Ce à quoi ${assistantName()} a repensé pendant la nuit, à partir de ta journée, et ce que tu peux en faire. Tu peux ne rien répondre.`;
    },
    off: 'Les rêves sont coupés sur ton hub.',
    lastNightEmpty: 'Rien cette nuit qui valait d’être raconté.',
    get empty() {
      return `Pas encore de rêve. Chaque nuit, ${assistantName()} repense à ta journée${NB}; quand il en ressort quelque chose d’utile, ça arrive ici et dans le briefing du matin.`;
    },
    get footer() {
      return `Rien ne se fait tout seul. Ce que tu retiens apparaît dans Portrait, sous « Retenu sur toi ».`;
    },
    useful: 'Utile',
    notUseful: 'Pas utile',
    notedUseful: 'Noté utile',
    notedNotUseful: 'Noté pas utile',
    usefulNote: 'Sert seulement à orienter ses prochaines nuits.',
    dream: 'Le rêve',
    told: (when: string, time: string) => `Raconté ${when} à ${time}`,
    notTold: 'Pas encore raconté',
    proposal: 'Une proposition',
    toReminder: 'En faire un rappel',
    facts: 'Appris sur toi',
    retain: 'Retenir',
    noNeed: 'Pas besoin',
    get retainNote() {
      return `${assistantName()} s’en souviendra à chaque demande.`;
    },
    idea: 'Une idée pour toi',
    ideaTaken: 'Tu l’as reprise dans la journée.',
    ideaNotTaken: 'Tu ne l’as pas reprise dans la journée.',
    dreamKept: 'Rêve noté utile',
    dreamDropped: 'Rêve noté pas utile',
    ideaKept: 'Idée notée utile',
    ideaDropped: 'Idée notée pas utile',
    factKept: 'Retenu',
    factDropped: 'Pas retenu',
  },
};

const en: typeof fr = {
  loading: 'Loading…',
  cancel: 'Cancel',
  save: 'Save',
  keep: 'Keep',
  drop: 'Leave out',
  reword: 'Reword',
  forget: 'Forget',
  undo: 'Undo',
  changedElsewhere: 'This changed in the meantime: here is the latest version.',
  refused: 'This text wasn’t accepted: one line only, with no link, address, password or key.',
  answered: 'You already answered, perhaps from another device.',
  memoryOff: 'Memory is off on your hub: nothing can be kept.',

  portrait: {
    title: 'Portrait',
    get intro() {
      return `What ${assistantName()} knows about you today. Correct or have it forget what doesn’t sound like you.`;
    },
    off: 'The portrait is off on your hub.',

    waiting: 'New portrait to read',
    written: (when: string) => `Written ${when}, from your latest conversations.`,
    lastNight: 'last night',
    waitingFooter: 'Untick what doesn’t sound like you, reword a line if needed, then adopt it. Until you adopt it, it isn’t used.',
    whatMoved: 'What changes',
    adopt: 'Adopt',
    adoptCount: (kept: number, total: number) => `Adopt ${kept} of ${total} ${pluralEn(total, 'line', 'lines')}`,
    refuse: 'Refuse',
    refuseTitle: 'Refuse this portrait?',
    refuseMessage: 'It won’t be used. Another one will be offered next week.',
    adopted: 'Portrait adopted',
    refused: 'Portrait refused',
    allDropped: 'Every line is left out: refuse the portrait instead.',

    mine: 'Your portrait',
    since: (when: string) => `Adopted ${when}`,
    get mineFooter() {
      return `${assistantName()} reads it before every answer to understand you better. What you say in the moment always comes first.`;
    },
    get noPortrait() {
      return `No portrait yet. Once a week, ${assistantName()} writes one from your conversations, and you read it before it’s used.`;
    },
    forgetLineTitle: 'Forget this line?',
    forgetLineMessage: (text: string) => `“${text}” will leave your portrait.`,
    lineForgotten: 'Line forgotten',
    lineReworded: 'Line reworded',
    forgetAll: 'Forget the whole portrait',
    forgetAllTitle: 'Forget your portrait?',
    forgetAllMessage: 'It won’t be used for any answer again. A new portrait to read, if there is one, stays.',
    forgotten: 'Portrait forgotten',

    memory: 'Kept about you',
    memoryFooter: 'What you asked to keep, in the chat or in Dreams. Read before every answer; a reworded sentence counts from today.',
    memoryEmpty: 'Nothing kept yet. Say “remember that…” in the chat.',
    memoryUnavailable: 'What is kept couldn’t be read for now. Try again in a moment.',
    factSince: (when: string) => `Kept ${when}`,
    factUntil: (day: string) => `until ${day}`,
    forgetFactTitle: 'Forget this sentence?',
    forgetFactMessage: 'It will no longer be kept: no answer will use it.',
    factForgotten: 'Sentence forgotten',
    factReworded: 'Sentence reworded',
    searchFacts: 'Search what is kept',
    noMatch: 'Nothing matches.',
    toKeepLink: (count: number) => `${count} ${pluralEn(count, 'thing', 'things')} learned at night, to keep if you like`,

    habits: 'Your habits',
    record: (hits: number, checked: number, days: number) =>
      `Right ${hits} ${pluralEn(hits, 'time', 'times')} out of ${checked} over the last ${days} days`,
    noRecord: 'Nothing checked yet: it takes a few days of conversations.',
    sure: (hits: number, checked: number) => `The most likely: ${hits} out of ${checked}`,
    told: 'Right often enough: the morning briefing uses it to prepare an answer for you.',
    notTold: 'The morning briefing doesn’t mention it until it’s right often enough.',
    habitsFooter:
      'Every night, what you’ll probably ask the next day is noted, then checked the night after. It never triggers anything: it only helps answer you better.',
    today: 'Expected today',
    todayEmpty: 'Nothing expected for today.',
    recent: 'Checked on the days before',
    likelihood: (confidence: number) => (confidence >= 0.7 ? 'Very likely' : confidence >= 0.4 ? 'Likely' : 'Possible'),
    cameTrue: 'It happened',
    missed: 'Didn’t happen',
    unchecked: 'Not checked yet',
  },

  dreams: {
    title: 'Dreams',
    get intro() {
      return `What ${assistantName()} thought about during the night, from your day, and what you can do with it. You don’t have to answer.`;
    },
    off: 'Dreams are off on your hub.',
    lastNightEmpty: 'Nothing last night worth telling.',
    get empty() {
      return `No dreams yet. Every night, ${assistantName()} thinks back over your day; when something useful comes out of it, it shows up here and in the morning briefing.`;
    },
    get footer() {
      return 'Nothing happens on its own. What you keep shows up in Portrait, under “Kept about you”.';
    },
    useful: 'Useful',
    notUseful: 'Not useful',
    notedUseful: 'Marked useful',
    notedNotUseful: 'Marked not useful',
    usefulNote: 'Only used to steer its next nights.',
    dream: 'The dream',
    told: (when: string, time: string) => `Told ${when} at ${time}`,
    notTold: 'Not told yet',
    proposal: 'A suggestion',
    toReminder: 'Make it a reminder',
    facts: 'Learned about you',
    retain: 'Keep',
    noNeed: 'No need',
    get retainNote() {
      return `${assistantName()} will remember it with every request.`;
    },
    idea: 'An idea for you',
    ideaTaken: 'You took it up during the day.',
    ideaNotTaken: 'You didn’t take it up during the day.',
    dreamKept: 'Dream marked useful',
    dreamDropped: 'Dream marked not useful',
    ideaKept: 'Idea marked useful',
    ideaDropped: 'Idea marked not useful',
    factKept: 'Kept',
    factDropped: 'Not kept',
  },
};

export const nightCopy = localized({ fr, en });

// One part each, for the screens that only read it: a module-level `nightCopy.x` would keep the
// language of the first read.
export const portraitCopy = localized({ fr: fr.portrait, en: en.portrait });
export const dreamsCopy = localized({ fr: fr.dreams, en: en.dreams });
