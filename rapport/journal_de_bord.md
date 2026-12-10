# Journal de bord — Groupe 09

## 20/11/2026
**Ce qui s'est fait :**
- Réception du sujet et des CSV. Analyse rapide : plein de défauts dedans (doublons e-mail, e-mails vides, billets inexistants, montants négatifs, etc.)
- Décision : laisser les données brutes pour C1-C9, pas de nettoyage
- Installation de Docker + Oracle 26ai Free + SQL Developer
- Création utilisateur CINE09

**Problèmes rencontrés :**
- ALTER SESSION SET CONTAINER avec reconnexion pop-up → supprimé du script
- Droits insuffisants pour DBMS_RLS et DBMS_REDACT en SYSTEM → créé script 00b en SYSDBA

## 22/11/2026
**Ce qui s'est fait :**
- CSV chargés en tables externes (script 01) : OK
- C1-C9 calculés (script 02)
- Format de date fixé à DD/MM/YYYY pour C4

**Problèmes rencontrés :**
- Oups, j'ai tapé la commande docker dans sqlplus au lieu du terminal
- CSV introuvables → les chercher dans le bon dossier
- Captures A1-A9 faites

## 23/11/2026
**Ce qui s'est fait :**
- Script 03 : 10 tables du modèle créées (OK)
- Schéma entité-association avec Mocodo
- Script 04 : vérification des dépendances
- Script 05 : chargement avec fusion/validation
- Script 06 : requêtes R4-R6

**Problèmes rencontrés :**
- R4 (division par double NOT EXISTS) bloque SQL Developer → réécrite avec comptage, 0,5s au lieu de bloquer
- Captures à refaire plusieurs fois (output pas vidé, mauvais onglet)

## 28/11/2026
**Ce qui s'est fait :**
- Environnement Oracle restauré, modèle rechargé.
- Triggers RG2 et RG8 (scripts 07), journal d'audit transactionnel (08), package de vente groupée et contrôle des
  capacités (09), tests fonctionnels (11) et test de concurrence à deux sessions.
- Branche `volet-3-fiabilite` poussée et PR ouverte.

**Constats :**
- Concurrence : la session B (SID 52) attend sur `enq: TX - row lock contention`, bloquée par A (SID 213) ; après le
  COMMIT de A, B reçoit ORA-20010 (capacité insuffisante) et sa commande n'est pas conservée.
- Les traces d'audit relevées après les tests de concurrence comprennent 6 INSERT et 6 DELETE sur les séances
  fictives : ce nombre cumule plusieurs essais. Les traces des transactions annulées disparaissent avec le ROLLBACK.

## 28–29/11/2026
**Ce qui s'est fait :**
- Mesures avant/après indexation (scripts 12 à 14), R4 par comptage (14b), vue matérialisée du CA (15) : 0 écart
  avec le calcul direct.

**Problèmes rencontrés :**
- `ORA-00955` à la réexécution du script 13 (index déjà existant) → contrôle d'existence des index avant création,
  le script est désormais rejouable.

## 29–30/11/2026
**Ce qui s'est fait :**
- Rôles et comptes (16), quatre politiques VPD (17), Data Redaction (18).
- Tests avec le compte responsable Nancy : filtrage par site, masquage des contacts, retrait du SELECT temporaire.
  Les autres profils restent à tester individuellement.

**Problèmes rencontrés :**
- `ORA-28095` : paramètre `expression` refusé par `DBMS_REDACT.ALTER_POLICY` avec l'action `ADD_COLUMN` (la
  colonne ajoutée reprend l'expression de la politique) → paramètre supprimé de cet appel.
- `ORA-20185` (contrôle du script 18) : le type de masquage attendu était écrit `FULL` au lieu de `FULL REDACTION` →
  corrigé après lecture des vues `REDACTION_COLUMNS` et `REDACTION_POLICIES`.
- Confusion entre les sessions PowerShell, SQL*Plus SYS et compte Nancy → vérification systématique par
  `SHOW USER` et `SHOW CON_NAME` ; les premiers tests faits sous SYS ont été écartés (SYS n'est pas soumis à la VPD).
- `ORA-01749` : tentative de REVOKE depuis le compte Nancy → retrait fait par SYS.

## 09/12/2026
**Ce qui s'est fait :**
- Tableau des valeurs de contrôle C1 à C9 rédigé (`rapport/00_valeurs_controle.md`), recoupé par un recalcul
  indépendant en Python sur les CSV : les neuf valeurs sont identiques aux captures A1 à A9.
- README : ordre d'exécution complété avec les scripts 07 à 20.
- Le fichier `Complement_ADR_IA_L4_L5.md` a été fusionné dans ce journal, dans ADR-01 et dans la déclaration
  d'usage de l'IA, puis supprimé.

## 09/12/2026 (soir) — relance complète sur un kit neuf, début du L6
**Ce qui s'est fait :**
- Base Oracle de Yacine vierge (seul le compte CLUB du kit) : relance de tous les scripts dans
  l'ordre du README, en SQL*Plus dans le conteneur (00, 00b, 01 à 09, 11, 12 à 15, 16 à 20 ; le 10 se joue à la
  main). Résultats identiques aux rapports : C1 à C9, 378 202 billets chargés, R4 = 3 459, R8 = 1 521,
  TEST 1 et TEST 2 réussis, Buffers Q1 2 351 → 4, Q2 2 351 → 65, Q3 3.
- Scripts 19 et 20 exécutés pour la première fois : 0 surcapacité, 0 écart de compteur ; politique d'audit
  `CINE09_AUDIT_L5` active, trace SELECT de SYS sur BILLET avec le code retour 0.
- L6 : scripts 21 (schémas du siège et des trois sites) et 22 (remplissage et contrôles). Complétude,
  disjonction et reconstruction vérifiées : 0 écart. 93,1 % (Nancy), 94,5 % (Metz) et 93,8 % (Reims) des
  billets concernent un spectateur rattaché au site de la séance. Les deux scripts ont été rejoués deux fois.

**Problèmes rencontrés :**
- `ORA-01017: invalid credential or not authorized; logon denied` à la connexion `cine09` dans SQL Developer :
  le compte n'existait pas sur cette machine (les scripts n'y avaient jamais été lancés).
- Script 00b lancé en SQL*Plus : aucun des trois GRANT n'est exécuté, sans message d'erreur (l'invite affiche
  `5` : instruction non terminée). Cause : un commentaire `-- …` après le `;` empêche SQL*Plus de reconnaître
  la fin de l'instruction. Corrigé en plaçant les commentaires sur leur propre ligne. SQL Developer ne
  présentait pas le défaut, d'où sa découverte tardive.
- Script 22, première version : `ORA-28081: Insufficient privileges. The command references a redacted object.`
  Le masquage du L5 interdit `INSERT … SELECT` depuis SPECTATEUR, même au propriétaire. Corrigé sans ajouter de
  privilège : lecture en tableaux PL/SQL (BULK COLLECT) puis insertion (FORALL). La même exécution a donné
  `ORA-01476: divisor is equal to zero` sur le pourcentage de localité (fragments vides) → `NULLIF` ajouté.
- Script 23 (liens et vues globales du siège) : à travers les trois liens, 20 732 spectateurs, 7 519 séances,
  378 202 billets ; chiffre d'affaires identique à la base centrale ; requête répartie commandes × billets :
  1 521 commandes multi-sites, comme R8. Le plan montre une opération REMOTE par site, le filtre
  `statut = 'CONFIRMEE'` étant exécuté dans chaque site.
- Erreur de méthode : `SELECT USER FROM dual@lk_nancy` renvoyait `CINE09_SIEGE` (la fonction USER est évaluée
  localement) → remplacé par `SELECT username FROM user_users@lk_nancy`, qui renvoie bien `CINE09_NANCY`.
- Script 24 (panne de Metz et reprise). La panne est simulée en redirigeant le lien `lk_metz` vers un service
  inexistant (`ORA-12514`) : les quatre « bases » partagent la même PDB, on ne peut pas arrêter Metz seule.
  Pendant la panne, `v_billet_global` échoue en bloc (une branche injoignable suffit) alors que Nancy et Reims
  répondent à travers leur lien. Le siège sert le dernier chiffre d'affaires connu de Metz, daté. Une commande
  en ligne passée pendant la panne : le billet de Nancy est écrit dans le site, les deux billets de Metz sont mis
  en attente au siège. À la reprise, le rejeu écrit l'un (378 204 billets au total, compteur de la séance
  189 = somme des billets) et rejette l'autre : 3 places demandées, 2 libres. Le contrôle de capacité n'a pu
  être fait qu'à la reprise. Fin du script : les billets du scénario sont retirés, retour à 378 202.
  Rejoué trois fois.
- Première version du script 24 : `PL/SQL: ORA-00904: "SQLERRM": invalid identifier` — SQLERRM n'est pas
  utilisable dans une instruction SQL (UPDATE), seulement en PL/SQL → passé par une variable. Le dernier SELECT
  du script ne s'exécutait pas : encore un commentaire après le `;` (même piège que le 00b).
- Captures A103 à A109 du script 24 dans SQL Developer : la panne échouait d'abord avec
  `ORA-02080: lien de base de données en cours d'utilisation` puis `ORA-02018`. Les grilles de résultats du
  script 23, ouvertes dans la même session BDD-siege, gardaient des curseurs sur `lk_metz`. Corrigé en
  déconnectant puis reconnectant BDD-siege avant de lancer le script (consigne ajoutée dans l'en-tête).
  Section 0 : le lien est maintenant fermé avant d'être supprimé. Résultats identiques à SQL*Plus.
- MongoDB shardé (cluster du kit, 3 shards, lancé pour la première fois). Export des 378 202 billets nettoyés
  (script 25, un document par billet avec sa séance, sans donnée personnelle), chargés dans quatre collections
  identiques, une par clé candidate, chunks de 1 Mo. Mesures (`nosql/L6_resultats_mesures.txt`) :
  - répartition des valeurs : Nancy 21,7 %, Metz 46,1 %, Reims 32,2 % ; 20 732 spectateurs, 41 billets au plus
    pour un même spectateur ; 1,1 % des billets sur les 30 derniers jours ;
  - `{id_cinema}` : 3 valeurs seulement, chaque site tient dans un chunk indivisible (jumbo) que le balanceur ne
    déplace pas : 100 % des billets sur un shard (premier essai : 78 % / 22 % / 0 %) ;
  - `{date_billet}` : réparti (écart 1,07) mais 100 % des ventes récentes sur un seul shard (chunk `MaxKey`) ;
  - `{id_cinema, id_spectateur}` : réparti (1,11), mais Metz est découpé sur les trois shards (le tableau de bord
    d'un site interroge 3 shards) et l'historique d'un spectateur aussi ;
  - `{id_spectateur: hashed}` : réparti (1,06), ventes récentes 34 / 34 / 32 %, historique d'un spectateur sur
    un seul shard ; seul le tableau de bord d'un site interroge les 3 shards (1 880 documents lus par index).
  Clé retenue : `{id_spectateur: "hashed"}`.
- Premier passage des mesures faussé : plus de documents lus (553 811) que de billets. Cause : les copies
  laissées par les migrations (orphelins, supprimées après 15 min par défaut) et l'absence d'index secondaires.
  Corrigé : `orphanCleanupDelaySecs` à 0 sur les shards, attente de 0 orphelin, mêmes index sur les quatre
  collections.
- Export SQL*Plus : `SP2-0606` en écrivant dans `/scripts` (lecture seule dans le conteneur) → export dans
  `/tmp` puis `docker cp`.

## 10/12/2026 — ADR-02 : contrainte imposée et zones

- Le format imposé des ADR (guide « Projet — Rédiger vos ADR ») exige une contrainte imposée dans chaque ADR.
  Aucune n'est attribuée au groupe : rien dans le sujet, le guide, le dossier `projet` du Teams du cours
  (`Groupes_projet.xlsx` ne donne que les membres) ni les publications du canal. Contrainte retenue par le
  groupe : les données personnelles d'un spectateur ne quittent jamais son site de rattachement.
- Cette contrainte écarte la clé hachée choisie la veille (elle disperse les spectateurs sur les trois shards).
  L'ADR-02 est révisé en gardant la trace de la première décision.
- Script 25 : ajout du site de rattachement du spectateur (`spectateur.id_cinema`) à l'export. L'export lancé
  depuis Git Bash restait bloqué : sans `EXIT` final, SQL*Plus attendait la suite sur l'entrée standard
  (`docker exec -i`). `EXIT` ajouté en fin de script.
- Collection `billets_zone`, clé `{site_rattachement, id_spectateur}`, zones NANCY, METZ, REIMS épinglées sur
  shard1, shard2, shard3, plages posées avant `shardCollection`. Mesures (`nosql/L6_resultats_zones.txt`) :
  0 billet hors du shard de son site (lecture directe de chaque shard) ; 84 493 / 171 813 / 121 896 billets,
  écart 2,03 (1,06 pour la clé hachée) ; historique d'un spectateur sur 1 shard si le site est donné,
  3 sinon ; 22 881 billets (6,0 %) pris dans un autre site que le site de rattachement.
- Une requête « spectateurs de Metz sur un mois » lisait 171 813 documents (aucun index
  `{site_rattachement, date_billet}`) : retirée des mesures, elle ne correspond à aucun besoin.
- ADR-01 mis au format imposé (contrainte, tableau des critères, seuil de révision, RGPD en cinq points), sans
  changer la décision : les mesures des L4, L5 et L6 la confirment. La durée de conservation est fixée
  (identité 3 ans après le dernier achat, billets anonymisés 10 ans) et le seuil de passage à Redis aussi
  (attente de verrou > 500 ms au 95e centile, ou > 20 ventes par seconde sur une séance).
- En écrivant l'effet de la contrainte, constat : 6 % des billets sont stockés dans le site de la séance et non
  dans celui du spectateur (fragmentation dérivée du L6). Précisé dans les deux ADR : seul l'identifiant part
  avec le billet, l'identité et l'historique complet restent dans le site de rattachement.

## 10/12/2026 — L7 NoSQL : Neo4j et Elasticsearch

- Mémoire de Docker limitée à 3,8 Go (Oracle en prend 2) : cluster MongoDB arrêté (`docker compose stop`,
  volumes conservés), puis un moteur du kit à la fois.
- Neo4j : graphe du seul site de Metz (contrainte de localisation). 157 895 relations `A_VU` pour 158 289
  billets confirmés : les doublons spectateur/séance sont réunis par `MERGE`. Recommandation du spectateur 1195 :
  10 séances, 10 159 db hits, 76 à 288 ms à chaud, 2,4 s au premier passage.
- La même règle en SQL (script 27) donne exactement les mêmes 10 séances : 2 063 Buffers, 0,19 à 0,22 s à chaud,
  2,07 s juste après le chargement Neo4j (cache vidé).
- Export SQL*Plus lancé depuis Git Bash : bloqué sans `EXIT` final (même cause que le script 25) ; `EXIT` mis dans
  les scripts 26 à 29.
- Elasticsearch : premier export `_bulk` avec une ligne vide entre chaque enregistrement (séparateur de SQL*Plus)
  → `SET RECSEP OFF`. Accents illisibles dans `_analyze` (« premiÃ¨re ») : les scripts PowerShell 5.1 sans BOM
  sont lus en ANSI → enregistrés en UTF-8 avec BOM.
- La saisie « avant premiere a metz » ne trouvait rien : « a » n'est pas un mot vide français (« à » l'est) et
  le filtre des mots vides passait après le retrait des accents. Ordre corrigé ; saisie finale « avant
  premiere » : 38 séances (Nancy 17, Metz 15, Reims 6), 57 à 206 ms.
- La même recherche en SQL : 0 avec `LIKE`, 0 avec `COLLATE BINARY_AI` (le tiret reste), 38 avec le libellé
  exact, en 75 Buffers et 0,01 s.
- Captures A113 à A120 prises dans une console PowerShell (fichier de requête affiché, commande, résultat).

