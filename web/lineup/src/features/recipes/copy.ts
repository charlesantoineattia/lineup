/**
 * The words of Recettes and Guides (the native `Recipes` table, and `Timers` for the step
 * timers). ` ` is the narrow no-break space before ? ! : ; and inside « », ` ` the
 * no-break space between a number and its unit.
 */

import type { GuideKind } from '../../api/guides';
import type { MealMoment } from '../../api/meals';
import { assistantName, ofAssistant } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

type StepsKind = Exclude<GuideKind, 'workout'>;

const byKind = (kind: StepsKind, recipe: string, guide: string) => (kind === 'guide' ? guide : recipe);

/** "45 s", "5 min", "7 min 30", "1 h", "1 h 05" (HubCore `Formatters.duration`). */
export function durationText(seconds: number): string {
  const total = Math.max(0, Math.round(seconds));
  if (total < 60) return `${total} s`;
  const minutes = Math.floor(total / 60);
  const rest = total % 60;
  if (minutes < 60) return rest > 0 ? `${minutes} min ${String(rest).padStart(2, '0')}` : `${minutes} min`;
  const hours = Math.floor(minutes / 60);
  const left = minutes % 60;
  return left > 0 ? `${hours} h ${String(left).padStart(2, '0')}` : `${hours} h`;
}

const fr = {
  recipes: 'Recettes',
  guides: 'Guides',
  listTitle: (kind: StepsKind) => byKind(kind, 'Recettes', 'Guides'),
  kicker: (kind: StepsKind) => byKind(kind, 'Recette', 'Guide'),
  checklistTitle: (kind: StepsKind) => byKind(kind, 'Ingrédients', 'Matériel'),

  get empty() {
    return `Rien ici pour l’instant : demande à ${assistantName()}.`;
  },
  start: 'Commencer pas à pas',
  startShort: 'Commencer',
  resume: 'Reprendre pas à pas',
  resumeShort: 'Reprendre',
  restart: 'Recommencer au début',
  stopStepper: 'Arrêter le pas à pas',
  stepsTitle: 'Étapes',
  timersTitle: 'Minuteurs en cours',
  steps: (n: number) => `${n} ${pluralFr(n,'étape', 'étapes')}`,
  stepPosition: (n: number, total: number) => `Étape ${n} sur ${total}`,
  stepNumber: (n: number) => `Étape ${n}`,
  inProgress: (n: number) => `En cours · étape ${n}`,
  duration: (minutes: number) => durationText(minutes * 60),

  checklist: {
    uncheckAll: 'Tout décocher',
    empty: 'Rien à préparer.',
    count: (n: number, total: number) => `${n} sur ${total}`,
  },

  /** Web only: the overview's quantities for another number of servings. */
  scale: {
    label: 'Quantités pour',
    less: 'Une portion de moins',
    more: 'Une portion de plus',
    recipeMakes: (servings: string) => `La recette est écrite pour ${servings}.`,
    reset: 'Revenir aux quantités de la recette',
  },

  stepper: {
    previous: 'Précédent',
    next: 'Suivant',
    finish: 'Terminé',
    get noSteps() {
      return `Pas encore d’étapes : demande à ${assistantName()} de les écrire.`;
    },
    progress: 'Progression',
    close: 'Fermer',
    done: (kind: StepsKind) => byKind(kind, 'Bon appétit !', 'C’est fait !'),
    goTo: (n: number) => `Aller à l’étape ${n}`,
  },

  timer: {
    button: (duration: string, label: string) => `${duration} · ${label}`,
    spoken: (label: string, duration: string) => `Lancer le minuteur ${label}, ${duration}`,
    alreadyRunning: (label: string) => `« ${label} » tourne déjà.`,
    expired: (label: string) => `${label} : c’est l’heure !`,
    stop: 'Arrêter',
    pause: 'Pause',
    resume: 'Reprendre',
    addMinute: '+1 min',
    addMinuteSpoken: 'Ajouter une minute',
    cancel: 'Annuler le minuteur',
    stepLabel: (n: number) => `Étape ${n}`,
  },

  action: {
    more: 'Plus',
    addMeal: 'Ajouter comme repas',
    edit: 'Modifier',
    get askAssistant() {
      return `Demander à ${assistantName()}`;
    },
    see: 'Voir',
    delete: (kind: StepsKind) => byKind(kind, 'Supprimer la recette', 'Supprimer le guide'),
    deleteConfirm: 'Supprimer',
  },

  delete: {
    title: (kind: StepsKind) => byKind(kind, 'Supprimer cette recette ?', 'Supprimer ce guide ?'),
    message: (kind: StepsKind) =>
      byKind(
        kind,
        `Elle reste 30 jours dans la corbeille : ${assistantName()} peut la remettre si tu le lui demandes.`,
        `Il reste 30 jours dans la corbeille : ${assistantName()} peut le remettre si tu le lui demandes.`,
      ),
  },

  toast: {
    deleted: (kind: StepsKind) => byKind(kind, 'Recette supprimée', 'Guide supprimé'),
    saved: (kind: StepsKind) => byKind(kind, 'Recette enregistrée', 'Guide enregistré'),
    mealAdded: (title: string) => `Ajouté au journal : ${title}`,
    get asked() {
      return `Demande envoyée : ${assistantName()} répond dans le chat.`;
    },
    undo: 'Annuler',
  },

  meal: {
    title: 'Ajouter comme repas',
    portions: 'Portions mangées',
    portion: (value: string, amount: number) => `${value} ${pluralFr(amount,'portion', 'portions')}`,
    makes: (servings: string) => `La recette fait : ${servings}`,
    when: 'Quand',
    date: 'Jour',
    time: 'Heure',
    moment: 'Moment',
    get footnote() {
      return `${assistantName()} estime la part mangée d’après les ingrédients de la recette.`;
    },
    save: 'Ajouter',
    less: 'Une demi-portion de moins',
    more: 'Une demi-portion de plus',
  },

  moments: {
    breakfast: 'Petit-déjeuner',
    lunch: 'Déjeuner',
    snack: 'Collation',
    aperitif: 'Apéro',
    dinner: 'Dîner',
  } satisfies Record<MealMoment, string>,

  edit: {
    title: (kind: StepsKind) => byKind(kind, 'Modifier la recette', 'Modifier le guide'),
    name: 'Titre',
    servings: 'Portions',
    servingsPlaceholder: '4 personnes',
    duration: 'Durée totale',
    durationNone: 'Non précisée',
    durationLess: 'Cinq minutes de moins',
    durationMore: 'Cinq minutes de plus',
    description: 'Description',
    addIngredient: 'Ajouter un ingrédient',
    addStep: 'Ajouter une étape',
    ingredient: (n: number) => `Ingrédient ${n}`,
    ingredientName: 'Ingrédient',
    quantity: 'Quantité',
    group: 'Groupe (facultatif)',
    stepTitle: 'Titre (facultatif)',
    stepText: 'Ce qu’il faut faire',
    timer: 'Minuteur',
    timerMinutes: 'Minutes',
    timerSeconds: 'Secondes',
    timerLabel: 'Nom du minuteur',
    moveUp: 'Monter',
    moveDown: 'Descendre',
    remove: 'Retirer',
    currentVersion: 'Version enregistrée ailleurs',
    useCurrent: 'Reprendre cette version',
    save: 'Enregistrer',
    cancel: 'Annuler',
    error: {
      title: 'Un titre, au moins.',
      steps: 'Une étape, au moins.',
      step: 'Chaque étape dit ce qu’il faut faire.',
      ingredient: 'Chaque ingrédient a un nom.',
    },
    discardTitle: 'Abandonner les modifications ?',
    discardConfirm: 'Abandonner',
    discardKeep: 'Continuer la saisie',
  },

  ask: {
    get title() {
      return `Demander à ${assistantName()}`;
    },
    ingredients: 'Ingrédients',
    ingredientPlaceholder: 'Courgette, feta…',
    add: 'Ajouter',
    remove: (name: string) => `Retirer ${name}`,
    options: 'Options',
    count: 'Nombre de recettes',
    fewer: 'Une recette de moins',
    more: 'Une recette de plus',
    maxTime: 'Temps maximum',
    servings: 'Personnes',
    any: 'Peu importe',
    get message() {
      return `Message à ${assistantName()}`;
    },
    rewrite: 'Réécrire d’après les options',
    get footnote() {
      return `${assistantName()} répond dans le chat ; les recettes enregistrées arrivent ici.`;
    },
    send: 'Envoyer',
    counter: (n: string, limit: string) => `${n} sur ${limit}`,
    /** Web only: the server has no chat to answer in (`503 disabled`). */
    get disabled() {
      return `Aucun chat n’est branché sur le serveur : ${assistantName()} ne peut pas répondre.`;
    },
    prompt: {
      oneFree: 'Propose-moi une recette.',
      manyFree: (n: number) => `Propose-moi ${n} recettes.`,
      one: (list: string) => `Propose-moi une recette avec : ${list}.`,
      many: (n: number, list: string) => `Propose-moi ${n} recettes avec : ${list}.`,
      time: (minutes: number) => `${minutes} minutes maximum.`,
      servings: (n: number) => `Pour ${n} personnes.`,
      saveOne: 'Enregistre-la dans mes recettes.',
      saveMany: 'Enregistre-les dans mes recettes.',
      and: ' et ',
    },
  },

  assistant: {
    get running() {
      return `${assistantName()} cherche des recettes…`;
    },
    done: (n: number) => `${n} ${pluralFr(n,`nouvelle recette ${ofAssistant()}`, `nouvelles recettes ${ofAssistant()}`)}`,
    get doneNone() {
      return `${assistantName()} a répondu dans le chat.`;
    },
    get failed() {
      return `${assistantName()} n’a pas pu répondre : regarde le chat.`;
    },
    dismiss: 'Fermer',
  },
};

const en: typeof fr = {
  recipes: 'Recipes',
  guides: 'Guides',
  listTitle: (kind: StepsKind) => byKind(kind, 'Recipes', 'Guides'),
  kicker: (kind: StepsKind) => byKind(kind, 'Recipe', 'Guide'),
  checklistTitle: (kind: StepsKind) => byKind(kind, 'Ingredients', 'Equipment'),

  get empty() {
    return `Nothing here yet: ask ${assistantName()}.`;
  },
  start: 'Start step by step',
  startShort: 'Start',
  resume: 'Resume step by step',
  resumeShort: 'Resume',
  restart: 'Start over',
  stopStepper: 'Stop step by step',
  stepsTitle: 'Steps',
  timersTitle: 'Running timers',
  steps: (n: number) => `${n} ${pluralEn(n, 'step', 'steps')}`,
  stepPosition: (n: number, total: number) => `Step ${n} of ${total}`,
  stepNumber: (n: number) => `Step ${n}`,
  inProgress: (n: number) => `In progress · step ${n}`,
  duration: (minutes: number) => durationText(minutes * 60),

  checklist: {
    uncheckAll: 'Uncheck all',
    empty: 'Nothing to prepare.',
    count: (n: number, total: number) => `${n} of ${total}`,
  },

  scale: {
    label: 'Quantities for',
    less: 'One serving less',
    more: 'One serving more',
    recipeMakes: (servings: string) => `The recipe is written for ${servings}.`,
    reset: 'Back to the recipe’s quantities',
  },

  stepper: {
    previous: 'Previous',
    next: 'Next',
    finish: 'Done',
    get noSteps() {
      return `No steps yet: ask ${assistantName()} to write them.`;
    },
    progress: 'Progress',
    close: 'Close',
    done: (kind: StepsKind) => byKind(kind, 'Enjoy your meal!', 'All done!'),
    goTo: (n: number) => `Go to step ${n}`,
  },

  timer: {
    button: (duration: string, label: string) => `${duration} · ${label}`,
    spoken: (label: string, duration: string) => `Start the ${label} timer, ${duration}`,
    alreadyRunning: (label: string) => `“${label}” is already running.`,
    expired: (label: string) => `${label}: time’s up!`,
    stop: 'Stop',
    pause: 'Pause',
    resume: 'Resume',
    addMinute: '+1 min',
    addMinuteSpoken: 'Add one minute',
    cancel: 'Cancel the timer',
    stepLabel: (n: number) => `Step ${n}`,
  },

  action: {
    more: 'More',
    addMeal: 'Add as a meal',
    edit: 'Edit',
    get askAssistant() {
      return `Ask ${assistantName()}`;
    },
    see: 'View',
    delete: (kind: StepsKind) => byKind(kind, 'Delete the recipe', 'Delete the guide'),
    deleteConfirm: 'Delete',
  },

  delete: {
    title: (kind: StepsKind) => byKind(kind, 'Delete this recipe?', 'Delete this guide?'),
    message: (_kind: StepsKind) =>
      `It stays in the bin for 30 days: ${assistantName()} can bring it back if you ask.`,
  },

  toast: {
    deleted: (kind: StepsKind) => byKind(kind, 'Recipe deleted', 'Guide deleted'),
    saved: (kind: StepsKind) => byKind(kind, 'Recipe saved', 'Guide saved'),
    mealAdded: (title: string) => `Added to the journal: ${title}`,
    get asked() {
      return `Request sent: ${assistantName()} answers in the chat.`;
    },
    undo: 'Undo',
  },

  meal: {
    title: 'Add as a meal',
    portions: 'Servings eaten',
    portion: (value: string, amount: number) => `${value} ${pluralEn(amount, 'serving', 'servings')}`,
    makes: (servings: string) => `The recipe makes: ${servings}`,
    when: 'When',
    date: 'Day',
    time: 'Time',
    moment: 'Meal',
    get footnote() {
      return `${assistantName()} estimates the share eaten from the recipe’s ingredients.`;
    },
    save: 'Add',
    less: 'Half a serving less',
    more: 'Half a serving more',
  },

  moments: {
    breakfast: 'Breakfast',
    lunch: 'Lunch',
    snack: 'Snack',
    aperitif: 'Aperitif',
    dinner: 'Dinner',
  },

  edit: {
    title: (kind: StepsKind) => byKind(kind, 'Edit the recipe', 'Edit the guide'),
    name: 'Title',
    servings: 'Servings',
    servingsPlaceholder: '4 people',
    duration: 'Total time',
    durationNone: 'Not set',
    durationLess: 'Five minutes less',
    durationMore: 'Five minutes more',
    description: 'Description',
    addIngredient: 'Add an ingredient',
    addStep: 'Add a step',
    ingredient: (n: number) => `Ingredient ${n}`,
    ingredientName: 'Ingredient',
    quantity: 'Quantity',
    group: 'Group (optional)',
    stepTitle: 'Title (optional)',
    stepText: 'What to do',
    timer: 'Timer',
    timerMinutes: 'Minutes',
    timerSeconds: 'Seconds',
    timerLabel: 'Timer name',
    moveUp: 'Move up',
    moveDown: 'Move down',
    remove: 'Remove',
    currentVersion: 'Version saved elsewhere',
    useCurrent: 'Use this version',
    save: 'Save',
    cancel: 'Cancel',
    error: {
      title: 'A title, at least.',
      steps: 'One step, at least.',
      step: 'Each step says what to do.',
      ingredient: 'Each ingredient has a name.',
    },
    discardTitle: 'Discard the changes?',
    discardConfirm: 'Discard',
    discardKeep: 'Keep editing',
  },

  ask: {
    get title() {
      return `Ask ${assistantName()}`;
    },
    ingredients: 'Ingredients',
    ingredientPlaceholder: 'Courgette, feta…',
    add: 'Add',
    remove: (name: string) => `Remove ${name}`,
    options: 'Options',
    count: 'Number of recipes',
    fewer: 'One recipe fewer',
    more: 'One recipe more',
    maxTime: 'Maximum time',
    servings: 'People',
    any: 'Any',
    get message() {
      return `Message to ${assistantName()}`;
    },
    rewrite: 'Rewrite from the options',
    get footnote() {
      return `${assistantName()} answers in the chat; the saved recipes show up here.`;
    },
    send: 'Send',
    counter: (n: string, limit: string) => `${n} of ${limit}`,
    get disabled() {
      return `No chat is connected to the server: ${assistantName()} can’t answer.`;
    },
    prompt: {
      oneFree: 'Suggest a recipe.',
      manyFree: (n: number) => `Suggest ${n} recipes.`,
      one: (list: string) => `Suggest a recipe with ${list}.`,
      many: (n: number, list: string) => `Suggest ${n} recipes with ${list}.`,
      time: (minutes: number) => `${minutes} minutes maximum.`,
      servings: (n: number) => `For ${n} people.`,
      saveOne: 'Save it to my recipes.',
      saveMany: 'Save them to my recipes.',
      and: ' and ',
    },
  },

  assistant: {
    get running() {
      return `${assistantName()} is looking for recipes…`;
    },
    done: (n: number) => `${n} new ${pluralEn(n, 'recipe', 'recipes')} from ${assistantName()}`,
    get doneNone() {
      return `${assistantName()} answered in the chat.`;
    },
    get failed() {
      return `${assistantName()} couldn’t answer: check the chat.`;
    },
    dismiss: 'Close',
  },
};

export const recipesCopy = localized({ fr, en });
