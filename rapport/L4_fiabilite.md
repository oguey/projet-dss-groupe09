# L4 — Fiabilité des transactions et des données

**Projet Data Storage Systems — Groupe 09 — Cinéma indépendant multi-sites**  
Environnement : Oracle AI Database 26ai Free, PDB `FREEPDB1`, schéma `CINE09`.

## 1. Objectif

Garantir la cohérence des séances et des billets, tracer les opérations et empêcher les surréservations lors d'une vente groupée, y compris lorsque deux clients réservent simultanément. Le siège est à Paris et les sites sont Nancy, Metz et Reims.

## 2. Implémentation

| Script | Rôle |
|---|---|
| `sql/07_triggers_L4.sql` | Contrôles RG2 et RG8, dont les modifications du rôle et de la date de début. |
| `sql/08_audit_L4.sql` | Table `JOURNAL_AUDIT` et trigger `TRG_AUDIT_BILLET`. |
| `sql/09_vente_groupee_L4.sql` | Compteur `places_confirmees`, contrôle de capacité, séquence et package PL/SQL. |
| `sql/11_tests_L4.sql` | Tests fonctionnels de vente groupée et d'atomicité. |
| `sql/10_concurrence_L4.sql` | Formalisation du protocole de concurrence réalisé manuellement ; script à rejouer pour validation. |

### 2.1. Règles de gestion

Les triggers `TRG_SEANCE_SITE` et `TRG_BILLET_DATE` refusent respectivement la programmation au siège et une date d'achat postérieure au début de la séance. Deux triggers complémentaires contrôlent les modifications du rôle d'un cinéma (`TRG_CINEMA_ROLE`) et du début d'une séance (`TRG_SEANCE_DEBUT`). Les quatre triggers ont été compilés avec le statut `VALID`.

| Test | Résultat observé |
|---|---|
| Séance au siège | ORA-20001 |
| Achat après le début | ORA-20003 |
| Séance dans un site | Une ligne modifiée, puis ROLLBACK |
| Achat exactement au début | Une ligne modifiée, puis ROLLBACK |
| Transformation d'un site ayant des séances en siège | ORA-20005 |
| Modification incompatible du début d'une séance | ORA-20006 |
| Contrôles RG2 et RG8 sur les données | 0 violation pour chaque règle |

Le cas limite (achat exactement au début) est accepté dans l'implémentation actuelle. Cette convention reste à confirmer avec l'énoncé. Les contrôles inter-tables RG2/RG8 couvrent les opérations ordinaires testées ; ils ne constituent pas une démonstration de sûreté pour tous les changements concurrents de données de référence.

### 2.2. Journal d'audit

`TRG_AUDIT_BILLET` enregistre les opérations INSERT, UPDATE et DELETE, l'utilisateur de session Oracle, la date de l'opération et les anciennes/nouvelles valeurs de certains champs du billet (séance, statut, nombre de places, date d'achat). Le journal ne référence pas le billet par une clé étrangère afin de conserver les traces des suppressions.

Lors du test UPDATE, le billet 1 a été modifié par `CINE09`. La date d'achat est passée du 06/07/2025 à 11:24:05 au 06/07/2025 à 11:23:05. Une ligne d'audit a été créée. Après `ROLLBACK TO test_audit`, le journal est revenu à zéro ligne. L'audit et les modifications métier appartiennent donc à la même transaction. Les tentatives refusées ne sont pas conservées par ce mécanisme. Les opérations INSERT ont aussi été contrôlées dans le test de vente groupée ; les traces DELETE et le test d'annulation restent à documenter par une capture spécifique.

### 2.3. Capacité et atomicité

`TRG_PLACES_CONFIRMEES` maintient le nombre de places confirmées par différence entre l'ancien et le nouveau billet. Il applique une mise à jour conditionnelle de la séance : le compteur doit rester entre zéro et la capacité. La contrainte `CK_SEANCE_PLACES_CAPACITE` protège également contre une capacité inférieure au compteur. La séquence `SEQ_BILLET_L4` génère les identifiants des billets.

`PKG_VENTE_GROUPEE.VENDRE` reçoit un identifiant de commande, un payeur, des identifiants de séances et des quantités. Il verrouille les séances par identifiant croissant (`SELECT FOR UPDATE`), vérifie les disponibilités et dates, crée la commande et les billets, puis laisse la validation à l'appelant. En cas d'erreur, `ROLLBACK TO debut_vente_groupee` annule les écritures de cette vente, y compris les mises à jour des compteurs et les traces transactionnelles d'audit.

Le test fonctionnel utilise deux séances de capacités 5 et 3. La demande (1,4) doit être entièrement annulée et la demande (2,1) doit réussir. Le script se termine avec `TEST 2 REUSSI`, `ROLLBACK GLOBAL EFFECTUE` et les comptages initiaux. Le test 1 est contrôlé par des assertions dans le même bloc ; une capture explicite de sa sortie reste à joindre.

## 3. Test réel de concurrence

Deux séances fictives `99000001` (capacité 2) et `99000002` (capacité 10) sont créées dans deux sites distincts. A demande (2,1) et B demande (1,1). A exécute la vente sans COMMIT ; B lance sa vente dans une autre session.

| Preuve observée | Valeur |
|---|---|
| Session A (VS Code) | 213 |
| Session B (PowerShell) | 52 |
| Session bloquante | 213 |
| Événement de B | `enq: TX - row lock contention` |
| État de B | `WAITING` |
| Validation de A | `Commit complete.` |
| Résultat de B après libération du verrou | ORA-20010, capacité insuffisante pour la séance 99000001 |
| Commande conservée | `L4CONCA` uniquement |

Ce test démontre qu'une transaction concurrente attend le verrou, puis réévalue la disponibilité après la validation de la première vente. Le verrouillage pessimiste empêche la survente dans ce scénario. L'ordre des verrous réduit le risque d'interblocage entre appels au package, sans prétendre éliminer tous les interblocages possibles dans l'ensemble du système.

## 4. Nettoyage et intégrité finale

Les billets, commandes et séances fictives ont été supprimés. Les contrôles finaux observés sont :

| Indicateur | Avant les tests | Après nettoyage |
|---|---:|---:|
| Billets | 378 202 | 378 202 |
| Commandes | 2 169 | 2 169 |
| Séances | 7 519 | 7 519 |
| Surcapacités | 0 | 0 |
| Écarts entre compteur et somme des billets confirmés | 0 | 0 |

Les compteurs et le nombre de lignes métier sont rétablis. Les séquences peuvent avoir avancé malgré les annulations, et les traces d'audit des tests validés peuvent rester présentes : il ne s'agit pas d'une restauration bit à bit de la base.

## 5. Annexes et preuves à joindre

Les noms ci-dessous sont proposés : les adapter aux fichiers effectivement présents dans `captures/` et à la numérotation commune du groupe.

| Capture | Preuve |
|---|---|
| A31 / A32 | Refus RG2 et RG8 |
| A37 / A38 / A39 | Compilation des quatre triggers et refus complémentaires |
| A40 à A43 | Création du journal, UPDATE, anciennes/nouvelles valeurs, ROLLBACK |
| A45 | Compilation du package et du trigger de capacité |
| A46 / A47 | Tests fonctionnels, atomicité et ROLLBACK global |
| A48 / A49 / A50 / A51 | Attente, preuve V$SESSION, COMMIT et refus du client B |
| A52 (proposé) | Contrôles finaux après nettoyage |

## 6. Limites et suites

- Vente sans carte d'abonnement, au moins deux sites, payeur unique également utilisé comme spectateur sur les billets : choix de la première version à confronter à l'énoncé complet.
- L'accès direct aux tables doit être encadré par les droits et les interfaces autorisées (L5), notamment pour éviter une modification directe du compteur ou un contournement du package.
- Le journal applicatif actuel n'est pas un dispositif inviolable d'audit de sécurité ; les protections et l'audit Oracle sont à traiter séparément.
- Le protocole manuel de concurrence est validé. Le nouveau fichier de formalisation doit encore être exécuté sur Oracle avant d'être déclaré testé.
- Les captures manquantes, l'intégralité des consignes du professeur et la déclaration d'usage de l'IA sont à vérifier avant de clôturer définitivement le livrable.
