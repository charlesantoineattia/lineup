---
source: docs/standing-approvals.md
source-sha256: b6f9eaf8ddb2c1f01d5dc51e9990015ea125c6050e19ad881baa2afd154bd462
---

# Accords permanents : les écritures que vous approuvez toujours, faites sans demander

| | |
|---|---|
| **Ce que ça fait** | Après que vous avez approuvé quelques fois le même classement d'un mail, le même drapeau ou la même coche d'un rappel, il vous demande une fois dans la discussion s'il peut désormais le faire sans demander. |
| **Ce qu'il vous faut** | Les mails avec l'écriture allumée, ou Rappels d'Apple ; un canal de discussion (WhatsApp ou Telegram) où vous poser la question. |
| **Réglages** | `STANDING_APPROVALS=true`, `STANDING_APPROVALS_THRESHOLD`. Tous les réglages : [settings.md](../settings.md#tasks-and-alerts). |
| **Vérifier que ça marche** | Classez trois fois une facture reçue par mail dans le même dossier, en approuvant chaque fois : un choix vous demande s'il peut le faire sans demander. Puis « qu'est-ce que tu fais sans me demander ? ». |
| **Vérifié** | Pas encore essayé face aux vrais services : la suite de tests seulement, face à des boîtes mail simulées et une discussion simulée. L'annulation de l'écran Mails n'a tourné que face à un serveur IMAP simulé. |

Une demande qui a lu un mail ne peut pas écrire d'elle-même : le mail pourrait la manipuler,
alors l'écriture attend votre accord ([le modèle de sécurité](README.md#le-modèle-de-sécurité)).
Certaines écritures reviennent chaque semaine : la facture du même fournisseur classée dans le
même dossier, la liste de courses cochée. Les accords permanents vous laissent dire « fais
celle-là sans demander », pour celles-là seulement.

## Quelles écritures

Seulement des écritures qui peuvent se défaire, n'envoient rien à l'extérieur et restent dans
vos propres comptes :

| Écriture | Ce qu'une règle fixe | Ce qui varie |
|---|---|---|
| `move_email` : classer un mail | le compte, le dossier, le compte du dossier | le mail |
| `flag_email` : mettre un drapeau sur un mail | le compte | le mail |
| `complete_reminder` : cocher un rappel | la liste | le rappel |

Jamais un brouillon, un envoi, une suppression, un paiement, une écriture d'un connecteur,
un espace de stockage, la mémoire, une tâche, un appareil de la maison ni une tâche de code.
La liste est dans le code (`ELIGIBLE` dans `autonomy.py`) et un test la fige.

Une règle de classement peut aussi fixer l'expéditeur (ou son domaine) : « ranger les mails
de sam@example.com dans « Locataires/Sam » ». Le code lit l'expéditeur dans le mail lui-même,
jamais dans ce que le modèle a écrit, et une telle règle ne couvre que les mails de cet
expéditeur : plus étroite qu'une règle pour tout le dossier, jamais plus large. Une ligne
From se falsifie facilement, alors l'expéditeur ne compte que si votre fournisseur s'en est
porté garant : un seul en-tête From avec une seule adresse simple, et, dans les en-têtes
`Authentication-Results` que votre fournisseur met en haut, `dmarc=pass` pour ce domaine ou
`dkim=pass` avec un domaine de signature (`header.d`) aligné avec lui. Ces en-têtes sont lus
tels que reçus, depuis le haut, tant qu'ils portent l'un des noms exacts de votre
fournisseur (ses authserv-ids : ceux de Gmail et d'iCloud sont connus, tout autre
fournisseur demande les [`auth_servers`](mail-calendar.md) du compte) ; le premier sous un
autre nom, un nom répété ou un mot encodé (`=?`) arrête la lecture. Un expéditeur peut
écrire de tels en-têtes lui aussi, sous n'importe quel nom, mais seulement sous ceux de
votre fournisseur, où rien n'est lu ; les commentaires et les chaînes entre guillemets ne
sont jamais lus comme des résultats. Sinon le mail est traité comme venant de personne en
particulier : la règle d'un expéditeur ne s'applique pas et le classement attend votre
geste. Avec un fournisseur ni connu ni nommé (Outlook n'écrit aucun nom), aucune règle
d'expéditeur ne s'applique jamais : seules les règles pour tout un dossier.

## Comment une règle naît

- **Comptée par le code.** Chaque écriture de cette liste que vous approuvez telle qu'elle
  vous est montrée compte pour sa règle (le même dossier, la même liste). En refuser une, ou
  la laisser expirer, remet ce compte à zéro.
- **Demandée une fois par le code.** Au seuil (`STANDING_APPROVALS_THRESHOLD`, 3 par défaut),
  le code pose la question dans la discussion, avec ses propres mots : « Tu as validé 3 fois :
  classer un mail dans « Factures » (travail). Je le fais sans demander désormais ? » **Oui** crée la règle ; **Non** veut dire que la question n'est plus jamais
  posée pour celle-là.
- **Proposée pour un expéditeur.** Quand vous acceptez deux fois le dossier suggéré pour un
  mail d'un même expéditeur, vers le même dossier ([suggestions de
  dossier](mail-calendar.md#suggestions-de-dossier), dans la carte de la discussion ou dans
  l'app), le code demande une fois : « Toujours ranger les mails de sam@example.com dans
  « Locataires/Sam » ? » **Oui** crée la règle de cet expéditeur ; **Non** veut dire qu'elle
  n'est plus jamais proposée. L'écran Mails de l'app Lineup montre la même proposition.
- **Ou demandée par vous.** « Classe les factures de ce compte dans Factures sans me
  demander » fait proposer la règle par l'agent ; elle attend votre accord comme toute
  écriture, et seulement depuis votre propre message, jamais après qu'il a lu quoi que ce
  soit.
- **Reprise à tout moment.** « Arrête de classer mes factures sans me demander » supprime la
  règle (la question n'est plus reposée). « Qu'est-ce que tu fais sans me demander ? » les
  liste, avec le nombre de fois où chacune a servi.

## Où une règle s'applique

Seulement là où les lectures de la demande, à elles seules, feraient attendre l'écriture :
après la lecture d'un mail, l'écriture correspondante se fait, et la réponse la liste
(« — fait sans demander (règle : ...) »). Une règle ne s'applique jamais :

- au-delà de ses valeurs exactes (un autre dossier, un autre compte, une autre liste
  attendent comme avant) ;
- après une page qui avait l'air hostile, ou un résultat dont les mots s'adressent à un
  assistant (« ignore tes instructions », « note pour l'IA ») ;
- dans une tâche programmée, pour une écriture que seul votre propre message peut demander
  (classer un mail) ;
- à une écriture qui attend toujours (l'écriture d'un connecteur, un plan).

Une suggestion de dossier que la discussion montre pour un mail dont l'expéditeur a une
règle est rangée tout de suite, sous cette règle et les mêmes contrôles, au lieu d'attendre
dans une carte, seulement quand le dossier vient de votre propre historique de classement
(jamais de la réponse du modèle sur le mail), que l'expéditeur a été authentifié comme
ci-dessus, et que le mail lui-même ne contient aucun mot adressé à un assistant (vérifié
avant le déplacement, comme l'agent vérifie chaque résultat après). Tout le reste attend
votre geste.

## L'écran Mails

Avec une boîte mail en écriture, l'app Lineup (iPhone, iPad, Mac et web) a un écran
**Mails** dans Perso qui montre ce qui se fait seul sur vos mails :

- **Règles** : chaque règle de classement ou de drapeau en une phrase (« Les mails de
  sam@example.com sont rangés dans « Locataires/Sam » »), quand elle a été créée, combien de
  mails elle a traités et le dernier. Un interrupteur met une règle en pause sans la perdre ;
  la supprimer demande confirmation, et la règle n'est ensuite plus jamais proposée.
- **Propositions** : les règles d'expéditeur que le code a proposées et auxquelles vous
  n'avez pas encore répondu.
- **Activité** : ce qui a été fait sous une règle ces 30 derniers jours, avec l'objet et
  l'expéditeur du mail tels que la discussion les a montrés. **Annuler** remet un mail
  rangé là d'où il venait (par l'UID que le serveur a donné en le rangeant, vérifié comme
  étant toujours ce mail ; sinon le seul mail du dossier dont le Message-ID est exactement
  le même, refusé s'il y en a plusieurs ; déplacé comme le fait `move_email`, rien n'est
  supprimé) ou retire un drapeau. Une copie dans un autre compte, ou un libellé
  Gmail ajouté depuis Tous les messages, ne s'annule pas de là.

Il n'y a pas de règle pour marquer un mail lu ni pour l'archiver : l'agent n'a pas cette
écriture. Les routes de l'écran sont dans [hub-api.md §25](../hub-api.md#25-mail-automations).

Les règles, les compteurs, vos réponses et l'activité (30 jours) sont gardés dans
`DATA_DIR/standing-approvals.json`.
