/**
 * The words of Recettes and Guides (the native `Recipes` table, and `Timers` for the step
 * timers). ` ` is the narrow no-break space before ? ! : ; and inside « », ` ` the
 * no-break space between a number and its unit.
 */

import type { GuideKind } from '../../api/guides';
import type { MealMoment } from '../../api/meals';
import { assistantName, ofAssistant } from '../../shared/assistant';

type StepsKind = Exclude<GuideKind, 'workout'>;

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);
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

export const recipesCopy = {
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
  steps: (n: number) => `${n} ${plural(n, 'étape', 'étapes')}`,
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
    portion: (value: string, amount: number) => `${value} ${plural(amount, 'portion', 'portions')}`,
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
    done: (n: number) => `${n} ${plural(n, `nouvelle recette ${ofAssistant()}`, `nouvelles recettes ${ofAssistant()}`)}`,
    get doneNone() {
      return `${assistantName()} a répondu dans le chat.`;
    },
    get failed() {
      return `${assistantName()} n’a pas pu répondre : regarde le chat.`;
    },
    dismiss: 'Fermer',
  },
};
