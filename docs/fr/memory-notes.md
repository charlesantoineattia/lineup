---
source: docs/memory-notes.md
source-sha256: 17e6e7a884d38c82068fc2d6ff5da1323010f94092b9aeb6f8fbe396480557fa
---

# La mémoire sur la carte des connaissances

| | |
|---|---|
| **Ce que ça fait** | Copie chaque fait que l'assistant retient et chaque procédure qu'il a gardée dans sa propre note de la [base de connaissances](knowledge.md), avec 1 à 3 sujets, pour que la carte (l'écran Connaissances de Lineup, `kb` sur vos ordinateurs) montre ce qu'il sait de vous à côté de vos propres notes. Éteint par défaut. |
| **Ce qu'il vous faut** | La [mémoire](memory.md) allumée (`MEMORY_STORE` `local` ou `github`) ; un dépôt de notes (`NOTES_REPO`, un `GITHUB_TOKEN` autorisé à y écrire) qui chiffre le dossier des notes avec git-crypt (`NOTES_CRYPT_KEY`) ; la base de connaissances qui indexe ce dépôt (`KB_REPO`, `KB_CRYPT_KEY`), avec le dossier dans `KB_NOTES`. |
| **Réglages** | `MEMORY_NOTES`, `MEMORY_NOTES_PATH`, `MEMORY_NOTES_TOPICS_MODEL` ; `KB_NOTES` pour le conteneur `kb`. L'app Lineup peut l'allumer ou l'éteindre pour le prochain démarrage (`memory_notes`, [hub-api §2.5](../hub-api.md#25-optional-features)). |
| **Vérifier que ça marche** | Le journal de démarrage dit `memory as notes: on`, puis `the assistant's memory: N file(s) of nova/facts changed` ; le dossier apparaît dans le dépôt de notes, et après la prochaine mise à jour de kb, la carte montre un dossier `assistant`. |
| **Vérifié** | Repris d'une installation privée où il tourne avec GitHub et le conteneur kb. Depuis ce dépôt, seulement avec un GitHub et un modèle simulés. |

<img src="../images/knowledge-remembered-fact.webp" width="720" alt="La carte des connaissances de l'app web Lineup avec un fait retenu ouvert comme une note : écrit par vous, rangé dans le dossier de l'assistant, avec ses sujets.">

La mémoire de l'assistant tient dans deux fichiers que vous pouvez lire et modifier :
`memory.md` (un fait par ligne) et `procedures.md` (une section par site et par travail).
Ce sont toujours eux que l'assistant lit. Avec `MEMORY_NOTES=true`, l'assistant les
réécrit aussi sous forme de notes de la base de connaissances, une par fait et une par
procédure, pour que la carte regroupe ce qu'il sait de vous avec ce que vous avez écrit
vous-même sur les mêmes sujets.

## Ce qu'il écrit, et où

- **Où** : dans le dépôt de notes, dans `MEMORY_NOTES_PATH` (vide : `<assistant>/facts`,
  soit `nova/facts` pour `ASSISTANT_NAME=Nova`), les procédures dans son dossier
  `procedures`. Seulement là où le dépôt chiffre avec git-crypt : les notes contiennent
  ce que contient `memory.md`, donc un dossier hors de la zone chiffrée ne reçoit rien,
  et le journal de l'agent le dit.
- **Un fait, un fichier** : `assistant-<words of the fact>-<8 hex of its hash>.md`, pour
  qu'un fait garde sa note où qu'il se trouve dans `memory.md`. Un fait qui disparaît de
  `memory.md` emporte sa note avec lui ; un fichier du dossier dont le nom ne commence pas
  par `assistant-…` n'est jamais touché.
- **La note** : le format de kb, `type: user`, `trust: user` (vous lui avez donné le
  fait), `source: assistant`, `created` d'après le jour du fait et `valid_until` d'après
  son jour `until` ; une procédure est `type: howto`, `trust: agent` (l'assistant a écrit
  les étapes, vous les avez approuvées). Le titre est le fait coupé à la fin d'un mot
  (80 caractères), le corps le fait entier ou les étapes.
- **Quand** : après chaque `remember`, `forget` et `save_procedure`, en arrière-plan, et
  une fois au démarrage, le tout en un commit par dossier. Un fait ajouté ou supprimé à
  la main dans `memory.md` apparaît au prochain changement ou redémarrage. Modifiez
  `memory.md`, jamais les notes : elles sont réécrites à partir de lui.
- **Jamais** : une ligne qui semble contenir une clé, un jeton ou un mot de passe n'a
  pas de note, et n'arrive jamais au modèle. Tant que `memory.md` est illisible ou
  absent, rien n'est enlevé.

## Les sujets

Chaque note reçoit 1 à 3 sujets (`food`, `family`, `email`...), jamais sa provenance
(`assistant`, le nom de l'assistant, `memory`, `procedure`), pour que les groupes de kb
mettent les faits avec vos notes sur les mêmes sujets et les nomment d'après eux. Un
petit modèle (`MEMORY_NOTES_TOPICS_MODEL`, d'abord sur l'abonnement Claude avec
`ENGINE=subscription`) les donne en un appel par changement, pour les faits qui n'en ont
pas encore, en se voyant proposer les sujets que vos notes utilisent déjà (le `/graph` de
kb) pour les reprendre. Les faits lui arrivent comme des données entre des repères,
jamais comme des instructions.

Les sujets sont gardés dans le `topics.json` du dossier (16 caractères hexadécimaux de
l'empreinte du texte du fait, associés à ses sujets), enregistré dans le même commit que
les notes : un fait garde ses sujets jusqu'à ce que son texte change, et un fait inchangé
ne coûte aucun appel. Quand l'appel échoue, les notes sont écrites sans sujets, et la
question est reposée la fois suivante. Vous pouvez corriger les sujets d'un fait dans
`topics.json` ; ils restent jusqu'à ce que le fait change.

## Installation

1. Le dépôt de notes chiffre le dossier : dans son `.gitattributes`, une ligne comme
   `nova/** filter=git-crypt diff=git-crypt`, et `NOTES_CRYPT_KEY` réglé
   ([tasks.md](tasks.md) montre comment exporter la clé).
2. La base de connaissances indexe ce dépôt : `KB_REPO` vaut `NOTES_REPO`,
   `KB_CRYPT_KEY` sa clé, et `KB_NOTES` ajoute le dossier à ceux de kb (la copie du
   dépôt est `/data/.claude-sync`) :

   ```bash
   KB_NOTES=/data/.claude-sync/knowledge:/data/.claude-sync/memory:/data/.claude-sync/nova/facts:/data/.claude-sync/memory-repos:/data/.claude-sync/memory-folders
   ```

   L'ordre tranche quand deux dossiers portent le même nom : le premier le garde. kb
   nomme une racine d'après son dernier dossier, `facts`, que le hub présente comme
   `assistant` ([hub-api §14](../hub-api.md#14-knowledge-base)) ; gardez ce dernier dossier
   dans `MEMORY_NOTES_PATH`.
3. `MEMORY_NOTES=true`, puis `scripts/dc up -d` (le conteneur `kb` est recréé avec ses
   nouveaux dossiers ; sa prochaine mise à jour indexe les notes).

L'éteindre arrête les copies ; les notes déjà écrites restent dans le dépôt jusqu'à ce que
vous supprimiez le dossier.
