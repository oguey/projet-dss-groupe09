# Cinéma indépendant multi-sites — rapport du projet Data Storage Systems

**Groupe 09** : AMAMOU Ahmed, BOUCENNA Yacine, FEZEU BOUODA Sabrina Audrey, GUEYE Oumou Khairy.
Cas n° 9 : un siège à Paris (cinéma 1) et trois sites, Nancy (2), Metz (3) et Reims (4).
Environnement : Oracle AI Database 26ai Free (Docker, PDB `FREEPDB1`, schéma `CINE09`), cluster MongoDB 8.0,
Neo4j 5.26 et Elasticsearch 9.5 du kit. Dépôt : scripts `sql/` numérotés 00 à 29, `nosql/`, captures `captures/`.

## Valeurs de contrôle

Calculées sur les fichiers tels quels (tables `STG_*`, script 02), avant tout nettoyage. Une opération est
valide si sa séance existe, si son montant est positif ou nul et si elle est achetée au plus tard au début de la
séance. Requêtes et captures : annexe A, A1 à A9.

| Valeur | Ce qu'elle mesure | Résultat |
|---|---|---|
| C1 | personnes distinctes | **20 732** (20 820 fiches) |
| C2 | opérations non valides, par motif | **480** : 301 séance inexistante, 77 montant négatif, 102 achat après le début |
| C3 | opérations valides confirmées | **348 539** |
| C4 | jour du plus grand nombre d'opérations valides | **11/02/2026 : 16 042** |
| C5 | chiffre d'affaires par site | **Nancy 1 593 780 €, Metz 3 376 836 €, Reims 2 341 345 €** |
| C6 | personnes ayant des opérations valides sur au moins deux sites | **12 469** |
| C7 | séances en sur-réservation | **20** |
| C8 | opérations groupées engageant au moins deux sites | **1 522** |
| C9 | places confirmées par catégorie | **avant-première 169 497, ciné-club 173 336, jeune public 175 205, VF 170 508, VO 170 063** |

Un billet qui cumule plusieurs défauts est compté une seule fois en C2 (séance inexistante, puis montant, puis
date). Les neuf valeurs ont été recalculées hors d'Oracle par un script Python lisant les CSV : mêmes résultats.

## L1 — Modèle conceptuel et logique

| Décision | Traduction dans le modèle (script 03) |
|---|---|
| Un siège et des sites dans une même entité | `CINEMA.role` (SIEGE / SITE) ; une séance n'est programmée que dans un site (RG2, trigger) |
| Catégorie de séance en table | `CATEGORIE`, 5 codes, clé étrangère depuis `SEANCE` |
| Opération groupée = commande avec un payeur | `COMMANDE (id_commande, payeur, date)` ; le billet garde sa propre date |
| Cartes d'abonnement en héritage exclusif | `CARTE_ABONNEMENT` → `CARTE_ILLIMITEE` / `CARTE_PLACES` ; `ACCES` porte l'usage par site |
| Règles de plusieurs tables | RG2, RG8 par trigger ; RG10 (capacité) et RG12 (tout ou rien) par le package de vente (L4) |

Toutes les contraintes sont nommées (`pk_`, `fk_`, `uq_`, `ck_`). Le MCD (source Mocodo dans
`rapport/modele/`) est en annexe A11. Une commande n'est pas une dépendance de `id_groupe` : dans les fichiers,
9 groupes ont plusieurs spectateurs et 1 281 plusieurs dates (L3), d'où un payeur unique et une date par billet.

## L2 — Chargement propre et requêtes métier

| Défaut | Volume | Traitement |
|---|---:|---|
| Même personne sur plusieurs fiches (e-mail normalisé) | 88 fiches | fusion dans la plus petite fiche, 823 billets réattribués |
| Séance inexistante / montant négatif / achat après le début | 301 / 77 / 102 | rejet, tracé dans `JOURNAL_CHARGEMENT` |
| Billet en double exact | 1 | rejet du second |
| Sur-réservation (20 séances = C7) | 25 billets, 82 places | rejet des derniers vendus |
| Aucune carte d'abonnement dans les fichiers | — | ajout de 703 cartes aux spectateurs d'au moins 15 billets en 2025 |

Bilan : 20 820 fiches = 20 732 chargées + 88 fusionnées ; 378 708 billets = 378 202 chargés + 506 rejetés.
Aucune ligne n'est perdue sans trace (A15 à A18). Le chargement passe par des tables `STG_*` jamais modifiées.
Les billets rejetés pour sur-réservation permettent d'imposer `ck_seance_capacite_respectee`.

| Requête | Technique | Résultat (annexes A19 à A28) |
|---|---|---|
| R1 taux d'équipement en carte par site | jointure externe | Reims 4,07 %, Metz 3,13 %, Nancy 2,98 % |
| R2 spectateurs d'au moins 33 billets | HAVING | 12 |
| R3 avant-premières plus remplies que la moyenne de leur site | sous-requête corrélée | Metz 325, Reims 266, Nancy 158 |
| R4 spectateurs venus dans les trois sites | division | 3 459 |
| R5 trois avant-premières les plus remplies par site | RANK | 9 séances, 91,4 à 99,3 % |
| R6 CA trimestriel 2025 cumulé | SUM fenêtré | Metz 1 733 784 €, Reims 1 180 356 €, Nancy 784 763 € |
| R7 taux d'annulation par catégorie | agrégat conditionnel | 7,75 % (avant-première) à 7,98 % (VO) |
| R8 commandes multi-sites | HAVING | 1 521 (C8 = 1 522 sur les fichiers : un billet rejeté) |
| R9 meilleurs jours de vente d'avant-premières | LAG | 11/02/2026 : 3 173 billets, 61 la veille |
| R10 cartes utilisées dans 1, 2 ou 3 sites | jointure | 219 dans les trois sites |

R9 mesure le pic du sujet : une journée d'ouverture des avant-premières concentre 3 173 billets contre 150 au plus
les autres jours. R4, d'abord écrite en double `NOT EXISTS`, bloquait la session : réécrite par comptage.

## L3 — Normalisation

| Analyse de la relation à plat (378 407 billets, 24 colonnes) | Résultat (A12 à A14) |
|---|---|
| DF vérifiées sur les données | billet → tout ; spectateur → identité ; séance → programmation ; cinéma → ville : 0 violation |
| Forme normale | 2NF, pas 3NF : dépendances transitives par la séance, le spectateur et le cinéma |
| Redondance mesurée | spectateur répété 18,2 fois, séance 50,3 fois, site 126 136 fois |
| Décomposition | CINEMA, SPECTATEUR, CATEGORIE, SEANCE, COMMANDE, BILLET : sans perte, DF préservées, BCNF |

- **ville → site de rattachement** n'est pas décomposée : vraie dans les fichiers, ce n'est pas une règle. Un
  habitant de Metz peut se rattacher à Nancy.
- **Le montant est conservé** bien que calculable : il fige le prix payé (réduction de carte, prix modifié ensuite).
- **Dénormalisation assumée** : `SEANCE.places_confirmees`, pour contrôler la capacité en lisant et verrouillant
  une ligne au lieu de sommer les billets. Décision détaillée dans l'ADR-01.

## L4 — Fiabilité : règles, audit, vente groupée, concurrence

| Mécanisme (scripts 07 à 11) | Résultat mesuré |
|---|---|
| Triggers RG2 (séance au siège) et RG8 (achat après le début), plus contrôles des changements de rôle et de début | refus ORA-20001, -20003, -20005, -20006 ; 0 violation dans les données (A29 à A39) |
| Journal `JOURNAL_AUDIT` (trigger sur BILLET) | ancienne et nouvelle valeur tracées ; annulées avec la transaction par `ROLLBACK` (A40 à A43, A53) |
| `PKG_VENTE_GROUPEE.VENDRE` | verrouille les séances par identifiant croissant, contrôle chaque capacité, tout ou rien : demande (1,4) sur capacités (5,3) entièrement annulée (A45 à A47) |
| Deux ventes simultanées de la dernière place | B attend (`enq: TX - row lock contention`), puis est refusée après le COMMIT de A (ORA-20010) (A48 à A51) |
| Contrôle final | 378 202 billets, 0 surcapacité, 0 écart compteur/billets (A52) |

Le verrou pessimiste sur la ligne de la séance a été préféré à un contrôle optimiste : au pic (C4), les ventes
d'une même avant-première se concurrencent, et un échec tardif ferait recommencer toute la commande (ADR-01).
L'ordre des verrous réduit le risque d'interblocage entre deux ventes groupées.

## L5 — Performance et sécurité

| Requête (Buffers mesurés par `GATHER_PLAN_STATISTICS`) | Avant | Après | Moyen |
|---|---:|---:|---|
| Historique d'un spectateur | 2 350 | 4 | index `IX_BILLET_SPECTATEUR` (A56, A60) |
| Places confirmées d'une séance par somme | 2 350 | 65 | index `IX_BILLET_SEANCE` (A57, A61) |
| Même valeur par le compteur dénormalisé | — | 3 | `PK_SEANCE` |
| R4 division par comptage | 2 431 | 1 641 | index couvrant (A65, A66) |
| CA mensuel par site | 2 423 | 2 | vue matérialisée `MV_CA_MENSUEL_SITE`, 0 écart avec le calcul direct (A67 à A70) |

Les clés étrangères n'étaient volontairement pas indexées au L1 pour mesurer l'effet des index. Les gains sont
des lectures logiques, pas des temps garantis ; chaque index coûte à l'écriture.

| Sécurité (scripts 16 à 20, 19b) | Vérifié avec le compte de Nancy (A77 à A93, A110 à A112), puis les six comptes (19b) |
|---|---|
| 4 rôles, 6 comptes, moindre privilège | aucune écriture directe : `UPDATE SEANCE` refusé ; journal d'audit invisible (ORA-00942) |
| VPD par site sur CINEMA, SEANCE, BILLET, SPECTATEUR | Nancy 1 621 séances / 81 956 billets, Metz 3 467 / 174 439, Reims 2 431 / 121 807 ; 0 hors site |
| Data Redaction | e-mail et téléphone masqués pour tout compte autre que le propriétaire |
| Audit unifié `CINE09_AUDIT_L5` | lecture de BILLET par SYS tracée |

La VPD filtre par `SESSION_USER` et refuse par défaut : un compte inconnu ne voit rien. Les tests faits en SYS ne
prouvent rien (compte exempté) ; les six comptes ont été testés individuellement par proxy (script 19b : 68 contrôles,
0 échec, comptes reverrouillés).

## L6 — Distribution

| Décision (scripts 21 à 25) | Mesure |
|---|---|
| SEANCE fragmentée par site ; BILLET fragmenté par dérivation (site de la séance) ; SPECTATEUR par site de rattachement ; CINEMA et CATEGORIE répliquées ; commandes et cartes au siège | complétude, disjonction (0 doublon) et reconstruction (0 ligne de différence) vérifiées (A94 à A96) |
| Localité | 93,1 à 94,5 % des billets d'un site concernent un spectateur de ce site (A97) |
| Liens et vues globales au siège | CA par site égal à la base centrale ; 1 521 commandes multi-sites = R8 ; une opération `REMOTE` par site (A98 à A102) |
| Panne de Metz | vue globale en erreur ; lecture dégradée datée ; vente mise en attente puis rejouée : 1 acceptée, 1 rejetée (capacité), tracée pour remboursement (A103 à A109) |
| Historique d'achat dans MongoDB shardé | clé `{site_rattachement, id_spectateur}` par zones : 0 billet hors de son site ; historique sur 1 shard (ADR-02) |

| Composant | PACELC | Raison |
|---|---|---|
| Fragment d'un site | PA / EC | une seule copie de chaque ligne ; le site vend pendant une coupure |
| Vues globales du siège | PC / EC | un total faux est pire qu'une erreur |
| Lecture dégradée du siège | PA / EL | un chiffre en retard est accepté s'il est daté |
| Vente à distance | PA / EC | la vente est gardée, la capacité revérifiée à la reprise |
| MongoDB (un nœud par shard) | PC / EC | écritures `majority`, lecture sur le primaire |

Les données personnelles ne quittent pas le site de rattachement : un billet pris ailleurs (6 %) ne porte que
l'identifiant du spectateur, et la vue globale du siège ne montre que l'identifiant et le site.

## L7 — NoSQL

| Besoin | Moteur | Résultat | Même requête en SQL |
|---|---|---|---|
| Recommander des séances (spectateur 1195, Metz) | Neo4j : graphe du seul site de Metz, 9 576 spectateurs, 157 895 relations | 10 séances identiques, 10 159 db hits, 76 à 288 ms (A113, A114) | mêmes 10 séances, 2 063 Buffers, 0,19 à 0,22 s (A115, A116) |
| Rechercher « avant premiere » (sans accent ni tiret), décembre, places libres | Elasticsearch : analyse française sans accents, 7 519 séances, aucune donnée personnelle | 38 séances, facettes Nancy 17, Metz 15, Reims 6, en 57 à 206 ms (A117, A118) | `LIKE` : 0 ; insensible aux accents : 0 ; libellé exact : 38 en 75 Buffers (A119, A120) |

Neo4j lit le voisinage du spectateur, quand la requête SQL parcourt presque toute la table des billets (2 063
Buffers pour 2 386 blocs) : à résultat égal, son coût ne croît pas avec la base. Elasticsearch n'est pas plus
rapide qu'Oracle, mais il trouve ce que tape l'internaute et calcule les facettes dans la même requête. Les deux
moteurs sont alimentés par un export d'Oracle, qui reste la source de vérité : leurs places libres servent à
trier, jamais à vendre. Redis n'a pas été retenu : le seuil de révision de l'ADR-01 n'est pas atteint.

## Décisions d'architecture

Les deux décisions structurantes suivent, au format imposé. La contrainte de localisation (« les données
personnelles d'un spectateur ne quittent pas son site de rattachement ») n'a pas été trouvée dans les documents
du cours : elle a été retenue par le groupe et appliquée du L6 au L7.

@@ADR-01@@

@@ADR-02@@
