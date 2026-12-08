---
source: docs/standing-approvals.md
source-sha256: 99106ad532ba2c06277365fd582d9d87e837dc2c589852fc3e87587de6ab8152
---

# Accords permanents : les écritures que vous approuvez toujours, faites sans demander

| | |
|---|---|
| **Ce que ça fait** | Après que vous avez approuvé quelques fois le même classement d'un mail, le même drapeau ou la même coche d'un rappel, il vous demande une fois dans la discussion s'il peut désormais le faire sans demander. |
| **Ce qu'il vous faut** | Les mails avec l'écriture allumée, ou Rappels d'Apple ; un canal de discussion (WhatsApp ou Telegram) où vous poser la question. |
| **Réglages** | `STANDING_APPROVALS=true`, `STANDING_APPROVALS_THRESHOLD`. Tous les réglages : [settings.md](../settings.md#tasks-and-alerts). |
| **Vérifier que ça marche** | Classez trois fois une facture reçue par mail dans le même dossier, en approuvant chaque fois : un choix vous demande s'il peut le faire sans demander. Puis « qu'est-ce que tu fais sans me demander ? ». |
| **Vérifié** | Pas encore essayé face aux vrais services : la suite de tests seulement, face à des boîtes mail simulées et une discussion simulée. |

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

## Comment une règle naît

- **Comptée par le code.** Chaque écriture de cette liste que vous approuvez telle qu'elle
  vous est montrée compte pour sa règle (le même dossier, la même liste). En refuser une, ou
  la laisser expirer, remet ce compte à zéro.
- **Demandée une fois par le code.** Au seuil (`STANDING_APPROVALS_THRESHOLD`, 3 par défaut),
  le code pose la question dans la discussion, avec ses propres mots : « Tu as validé 3 fois :
  classer un mail dans « Factures » (travail). Je le fais sans demander désormais ? » **Oui** crée la règle ; **Non** veut dire que la question n'est plus jamais
  posée pour celle-là.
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

Les règles, les compteurs et vos réponses sont gardés dans
`DATA_DIR/standing-approvals.json`.
