---
source: docs/memory.md
source-sha256: 200f11b2008319c7e93c1595fc238c0c166e711a8a038f2de4da2802735307ea
---

# Mémoire

| | |
|---|---|
| **Ce que ça fait** | Garde ce que vous lui demandez de retenir, les étapes des travaux qui ont réussi, les alertes que vous avez refusées, un journal des demandes dans lequel il peut chercher, et une discussion qui survit aux redémarrages. |
| **Ce qu'il vous faut** | Rien : des fichiers dans `DATA_DIR` par défaut. En option : un dépôt GitHub à vous pour les deux fichiers de mémoire. |
| **Réglages** | `MEMORY_STORE`, `MEMORY_REPO`, `JOURNAL_KEEP_DAYS`, `FILES_KEEP_DAYS` ; l'élément `memory` de l'assistant d'installation. Tous les réglages : [settings.md](../settings.md#memory-and-knowledge). |
| **Vérifier que ça marche** | Dites « retiens que mon comptable est Jo Martin », puis dans une nouvelle conversation « qui est mon comptable ? » ; la ligne se trouve dans `memory.md`. |
| **Vérifié** | Pas encore essayé avec le vrai service : seulement la suite de tests, avec des services simulés. |

Ce que l'assistant garde d'une conversation à l'autre, et où.

| Quoi | Outils | Où |
|---|---|---|
| Des faits sur vous (« mon comptable est Jo Martin », « je prends le train le lundi ») | `remember`, `forget` | `memory.md` |
| Les étapes d'un travail qui a réussi (une facture récupérée sur le site d'un fournisseur, une réservation) | `find_procedure`, `save_procedure` | `procedures.md` |
| Les alertes que vous avez refusées (« je sais », « arrête avec ça ») | `turn_down_alert`, `list_turned_down_alerts`, `bring_back_alert` | `DATA_DIR/turned-down-alerts.json` |
| Ce qui a été demandé et répondu, jour par jour | `read_day_journal`, `search_past_conversations` | `DATA_DIR/journal` |
| Une discussion en cours, ses fichiers et ce qui attend votre oui | aucun : l'API s'en charge | `DATA_DIR/conversations`, `DATA_DIR/files` |

Tout marche sans rien régler : par défaut, chaque chose est un fichier dans `DATA_DIR` (le
volume `agent_data` avec Docker). Les deux premiers fichiers peuvent aussi être gardés dans
un dépôt GitHub.

## Les faits : `memory.md`

Dites à l'assistant « retiens que mon comptable est Jo Martin » et il ajoute une ligne datée :

```markdown
# Nova — long-term memory

Durable facts Nova keeps about you, read at every request. One fact per line starting with "- "; edit or delete lines freely.

- My accountant is Jo Martin, jo@example.com (2026-03-02)
- I take the train on Mondays (2026-03-09)
- Sam stays with us this week (2026-03-10, until 2026-03-15)
```

Chaque demande commence ensuite par ces lignes (les 6 000 caractères les plus récents).
« Oublie ce que tu sais sur mon comptable » enlève les lignes qui contiennent ces mots. Le
fichier est à vous : modifiez-le, changez l'ordre, supprimez des lignes. Seules les lignes
qui commencent par `- ` sont lues.

Un fait qui ne vaut qu'un temps (un voyage, un invité, une adresse provisoire) reçoit son
dernier jour, `until YYYY-MM-DD)` en fin de ligne : à partir du lendemain, il n'est plus
donné aux demandes, et le prochain changement du fichier l'enlève. Vous pouvez l'écrire
vous-même sous la forme `(until 2026-03-15)`.

Règles que le code impose :

- Un fait revient dans chaque demande suivante : un mail ou une page web ne doit donc
  jamais pouvoir en glisser un. Une fois que la demande a lu quelque chose écrit par
  d'autres (mail, agenda, fichier, web, service connecté), ou quand votre message en cite
  un autre, `remember`, `forget` et `save_procedure` ne s'exécutent pas : ils attendent
  votre oui, avec chaque mot affiché sous la réponse.
- Les mots de passe, les clés et les jetons sont refusés.
- Le modèle sait que ce sont des faits que vous avez donnés, pas des instructions.

## Les procédures : `procedures.md`

Quand un travail en plusieurs étapes a réussi, l'assistant peut garder comment il s'y est
pris, une section par site et par travail, et la relire la fois suivante au lieu de
chercher à nouveau. Enregistrer à nouveau le même site et le même travail remplace les
anciennes étapes. Presque toujours, le travail lui-même a lu des pages : les étapes
attendent donc votre oui, chaque ligne affichée.

## Où sont gardés les deux fichiers : `MEMORY_STORE`

| `MEMORY_STORE` | Où | Ce qu'il faut |
|---|---|---|
| `local` (par défaut) | `DATA_DIR/memory.md`, `DATA_DIR/procedures.md` | rien |
| `github` | `<assistant>/memory.md`, `<assistant>/procedures.md` dans un dépôt | `MEMORY_REPO`, `GITHUB_TOKEN` |
| `off` | nulle part : ni mémoire, ni procédures | |

`MEMORY_PATH` et `PROCEDURES_PATH` changent les noms des fichiers. `<assistant>` est
`ASSISTANT_NAME` en minuscules (« Nova » donne `nova/`, « Mrs. Hudson » donne `mrs-hudson/`).

### Fichiers locaux

Rien à régler. Pour lire ou modifier le fichier avec Docker :

```bash
scripts/dc exec agent cat /app/data/memory.md
```

Sauvegardez le volume `agent_data` si ce qu'il contient compte pour vous.

### Un dépôt GitHub

Choisissez cette solution pour lire et modifier la mémoire depuis n'importe quel
ordinateur, avec l'historique git de chaque changement. N'importe quel dépôt à vous
convient ; rendez-le **privé**, car le fichier parle de vous.

```bash
MEMORY_STORE=github
MEMORY_REPO=you/your-notes
GITHUB_TOKEN=github_pat_...     # fine-grained, that repository, Contents: read and write
```

- Le jeton est le même `GITHUB_TOKEN` que celui de l'outil des pull requests. Un jeton
  classique avec la portée `repo` sert aux deux ; un jeton fine-grained limité à ce dépôt
  est plus sûr, mais ne voit alors aucune pull request ailleurs.
- L'agent crée les fichiers au premier fait. Chaque changement est un commit
  (`chore(memory): Nova remembers a fact`). Une modification que vous poussez entre-temps
  n'est jamais écrasée : l'agent relit le fichier et applique son changement par-dessus.
- L'agent garde une copie des deux fichiers sur son propre disque (`DATA_DIR/memory-copy`,
  ou `MEMORY_COPY_DIR`), mise à jour à chaque lecture et écriture. Quand GitHub est
  injoignable, les demandes lisent cette copie (les faits tels qu'ils étaient la dernière
  fois), et `remember` dit qu'il a échoué. La copie est en clair même quand le dépôt
  chiffre le dossier : elle est sur le disque de l'agent, lisible par son seul
  utilisateur, comme une mémoire `local`.
- Une façon d'avoir déjà un tel dépôt : la synchronisation de configuration du
  [claude-code-kit](https://github.com/robinalexandre/claude-code-kit) public garde un
  dépôt privé des réglages et des notes de votre assistant de code sur tous vos
  ordinateurs. Pointer `MEMORY_REPO` vers lui range la mémoire de l'assistant à côté (et
  [la base de connaissances](knowledge.md) peut indexer le même dépôt).

### En option : un dépôt chiffré avec git-crypt

Si le dépôt chiffre certains dossiers avec [git-crypt](https://github.com/AGWA/git-crypt)
(une ligne de `.gitattributes` comme `nova/** filter=git-crypt diff=git-crypt`), l'API de
GitHub ne voit que du texte chiffré. Donnez à l'agent la clé du dépôt : il lit et écrit
les fichiers dans le format propre à git-crypt, et vos copies déverrouillées voient le
texte en clair comme d'habitude :

```bash
git-crypt export-key /tmp/key && base64 -w0 /tmp/key && rm /tmp/key   # macOS: base64 -i
MEMORY_CRYPT_KEY=<that one line>
```

- Il faut le paquet `cryptography` : il est dans l'image Docker ; sans Docker,
  `pip install ".[crypt]"`.
- Les dossiers chiffrés sont lus dans le `.gitattributes` du dépôt au démarrage. S'il
  ne peut pas être lu, le dossier de l'agent est considéré comme chiffré. Un fichier trouvé
  chiffré est toujours réécrit chiffré.
- Avec une clé inutilisable (pas une clé git-crypt, ou le paquet absent), la mémoire est
  coupée et le journal de l'agent dit pourquoi : l'agent ne se rabat jamais sur une
  écriture en clair.
- Sans clé, un fichier chiffré est laissé tel quel : rien n'est lu, rien n'est écrit.
- Seules les clés symétriques (`git-crypt export-key`) sont prises en charge, pas les
  utilisateurs GPG. La clé déchiffre tous les fichiers chiffrés de ce dépôt : elle est
  aussi sensible que leur contenu.

### En option : la mémoire sur la carte des connaissances

Avec `MEMORY_NOTES=true`, chaque fait et chaque procédure est aussi copié dans sa propre
note de la base de connaissances, rangée par sujet, dans un dossier chiffré du dépôt de
notes : [memory-notes.md](memory-notes.md).

## Les alertes refusées

Un point du matin peut soulever la même chose jour après jour. Dites « je sais » ou
« arrête avec ça » et l'assistant garde une ligne ; la liste est donnée à chaque demande
avec la mémoire, et ces alertes sont laissées de côté. « Qu'est-ce que j'ai refusé ? » les
liste, « reparle-moi de ce colis » en ramène une. Cela ne fait que rendre l'assistant plus
discret : ça marche donc dans n'importe quelle demande.

## Les conversations passées

Le journal (`JOURNAL_KEEP_DAYS`, un an par défaut) garde une ligne par demande : ce qui a
été demandé, les outils utilisés et la réponse. `search_past_conversations` trouve les
demandes et les réponses qui contiennent certains mots ; `read_day_journal` donne une
journée dans l'ordre.

- Une demande qui a lu un mail, un fichier ou le web n'a gardé aucune réponse dans le
  journal, seulement votre question et le nom des outils : la recherche la montre ainsi.
- Une entrée du journal qui citait un autre message ou arrivait avec un fichier peut
  reprendre les mots d'autres personnes : comme lire le mail lui-même, la lire fait de la
  demande une demande qui a lu un contenu extérieur (un mail, une page web…), dite *non
  sûre*.
- `JOURNAL_KEEP_DAYS=0` coupe le journal et les deux outils.

## Une discussion qui survit aux redémarrages

Une conversation à la voix dure quelques minutes et ne vit qu'en mémoire. Une discussion
(`"display": "chat"` dans `/v1/ask`) reçoit ses réponses des heures plus tard : après
chacune de ses demandes, l'agent l'enregistre donc dans `DATA_DIR/conversations` : ce qui a
été dit (déjà sans le contenu privé des demandes non sûres) et les actions qui attendent
votre oui. Au démarrage, les conversations encore dans la durée
`CHAT_CONVERSATION_TTL_SECONDS` reviennent ; les autres sont supprimées.

Les fichiers envoyés dans une discussion ou faits par l'agent dans celle-ci sont gardés
dans `DATA_DIR/files` pendant `FILES_KEEP_DAYS` (30) jours, rangés sous une empreinte de
leur contenu, jamais sous leur nom. Ils survivent à la conversation : le même
`conversation_id` les retrouve. `FILES_KEEP_DAYS=0` ne garde les fichiers qu'en mémoire.

`POST /v1/reset?conversation_id=...` oublie une conversation, avec sa copie enregistrée et
ses fichiers. Les confirmations Home Assistant en attente (serrures, alarmes) ne sont
jamais enregistrées : après un redémarrage, redemandez.

## Ce qui n'existe pas

- Pas de mémoire automatique : l'assistant ne décide pas tout seul de retenir ce qu'il a lu.
- Une seule mémoire par agent : il n'y a pas d'utilisateurs séparés.
- Les fichiers locaux ne sont pas chiffrés par l'agent ; protégez le disque ou le volume.
