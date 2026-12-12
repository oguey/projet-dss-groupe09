# Projet Data Storage Systems — Groupe 09 · Cinéma indépendant (Nancy, Metz, Reims)

Plateforme de données d'un cinéma indépendant multi-sites : un siège (Paris) et trois sites.
Opération groupée multi-sites : carte d'abonnement et séances spéciales communes.
Pic de trafic : avant-premières.

## Prérequis

1. Kit du cours `bdd-kit` installé (Oracle AI Database 26ai Free, service `FREEPDB1`), Oracle démarré :
   ```
   cd bdd-kit\1-oracle-mysql
   docker compose up -d oracle
   ```
2. **Copier les 4 CSV** de `donnees_groupe_09.zip` (cinemas, spectateurs, seances, billets) dans
   `bdd-kit\1-oracle-mysql\scripts\groupe_09\` : Oracle les lit dans le conteneur sous `/scripts/groupe_09`.
   Les CSV ne sont jamais modifiés ; ils ne sont pas versionnés dans ce dépôt.
3. Copier aussi `sql\00b_droits_sys.sql` dans ce même dossier (il est exécuté depuis sqlplus).

## Ordre d'exécution des scripts

| # | Script | Connexion | Rôle | Livrable |
|---|---|---|---|---|
| 00 | `sql/00_utilisateur.sql` | system / oracle (FREEPDB1) | crée l'utilisateur CINE09 et le répertoire des CSV | — |
| 00b | `sql/00b_droits_sys.sql` | sys as sysdba (voir ci-dessous) | droits que seul SYS peut donner (DBMS_RLS, DBMS_REDACT, AUDIT_ADMIN) | — |
| 01 | `sql/01_staging.sql` | cine09 / cine09 | chargement brut des CSV (tables externes → tables STG_*) | L2 |
| 02 | `sql/02_controle_C1_C9.sql` | cine09 / cine09 | valeurs de contrôle C1 à C9, calculées sur les fichiers | L2 |
| 03 | `sql/03_creation_modele.sql` | cine09 / cine09 | 10 tables du modèle, contraintes nommées, CINEMA et CATEGORIE | L1 |
| 04 | `sql/04_normalisation_L3.sql` | cine09 / cine09 | table à plat, vérification des DF, dénormalisation `places_confirmees` | L3 |
| 05 | `sql/05_chargement_L2.sql` | cine09 / cine09 | chargement propre, défauts tracés dans JOURNAL_CHARGEMENT | L2 |
| 06 | `sql/06_requetes_metier_L2.sql` | cine09 / cine09 | 10 requêtes métier | L2 |
| 07 | `sql/07_triggers_L4.sql` | cine09 / cine09 | triggers RG2, RG8, rôle d'un cinéma, début d'une séance | L4 |
| 08 | `sql/08_audit_L4.sql` | cine09 / cine09 | table `JOURNAL_AUDIT` et trigger `TRG_AUDIT_BILLET` | L4 |
| 09 | `sql/09_vente_groupee_L4.sql` | cine09 / cine09 | trigger `TRG_PLACES_CONFIRMEES`, séquence, package `PKG_VENTE_GROUPEE` | L4 |
| 11 | `sql/11_tests_L4.sql` | cine09 / cine09 | tests de la vente groupée (tout ou rien), terminés par un ROLLBACK global | L4 |
| 10 | `sql/10_concurrence_L4.sql` | cine09, **deux sessions SQL*Plus** | test de concurrence, en plusieurs étapes manuelles (voir ci-dessous) | L4 |
| 12 | `sql/12_performance_avant_L5.sql` | cine09 / cine09 | plans et lectures (Buffers) avant indexation | L5 |
| 13 | `sql/13_index_L5.sql` | cine09 / cine09 | index secondaires sur BILLET et SEANCE | L5 |
| 14 | `sql/14_performance_apres_L5.sql` | cine09, SQL*Plus | rejoue le script 12 après indexation (appel `@@`, même dossier) | L5 |
| 14b | `sql/14b_r4_L5.sql` | cine09 / cine09 | R4 (division) : plan du double NOT EXISTS, mesure de la version par comptage | L5 |
| 15 | `sql/15_vue_materialisee_L5.sql` | cine09 / cine09 | vue matérialisée `MV_CA_MENSUEL_SITE` et comparaison avec le calcul direct | L5 |
| 16 | `sql/16_roles_utilisateurs_L5.sql` | sys as sysdba (FREEPDB1) | quatre rôles et six comptes de test, verrouillés | L5 |
| 17 | `sql/17_vpd_L5.sql` | sys as sysdba (FREEPDB1) | quatre politiques VPD (filtrage par site) | L5 |
| 18 | `sql/18_data_redaction_L5.sql` | sys as sysdba (FREEPDB1) | masquage de l'e-mail et du téléphone des spectateurs | L5 |
| 19 | `sql/19_tests_securite_L5.sql` | sys as sysdba (FREEPDB1) | contrôle final : comptes, droits, politiques ; reverrouille le compte Nancy | L5 |
| 19b | `sql/19b_tests_profils_L5.sql` | sys as sysdba, **SQL*Plus** | tests des six comptes par proxy (lecture filtrée, refus, écritures interdites) ; appelle `19c_verif_profil_L5.sql` | L5 |
| 20 | `sql/20_audit_L5.sql` | sys as sysdba (FREEPDB1) | politique d'audit unifié `CINE09_AUDIT_L5` | L5 |
| 21 | `sql/21_sites_L6.sql` | system / oracle (FREEPDB1) | comptes et tables du siège et des trois sites (`CINE09_SIEGE`, `_NANCY`, `_METZ`, `_REIMS`) | L6 |
| 22 | `sql/22_fragmentation_L6.sql` | cine09 / cine09 | remplissage des fragments ; contrôles de complétude, disjonction, reconstruction | L6 |
| 23 | `sql/23_liens_vues_globales_L6.sql` | cine09_siege / cine09_siege | liens vers les trois sites, vues globales du siège, requête répartie | L6 |
| 24 | `sql/24_panne_reprise_L6.sql` | cine09_siege / cine09_siege | panne du site de Metz : lecture dégradée, ventes mises en attente, reprise et rejeu | L6 |
| 25 | `sql/25_export_mongo_L6.sql` | cine09, SQL*Plus | export des billets (avec leur séance) en CSV typé pour MongoDB | L6 |
| 26 | `sql/26_export_neo4j_L7.sql` | cine09, SQL*Plus | export des séances, des spectateurs de Metz et de leurs billets pour Neo4j | L7 |
| 27 | `sql/27_recommandation_sql_L7.sql` | cine09 / cine09 | la recommandation de Neo4j écrite en SQL, avec les Buffers | L7 |
| 28 | `sql/28_export_es_L7.sql` | cine09, SQL*Plus en UTF-8 | export des séances au format `_bulk` d'Elasticsearch | L7 |
| 29 | `sql/29_recherche_sql_L7.sql` | cine09, SQL*Plus en UTF-8 | la recherche d'Elasticsearch écrite en SQL (LIKE, BINARY_AI, libellé exact) | L7 |

Les scripts 00 à 09, 11 à 15, 21 à 24 s'exécutent en entier (F5 dans SQL Developer, ou `@` dans SQL*Plus).
Le script 11 est placé avant le 10 : il annule ses ventes de test (ROLLBACK global), alors que le 10 demande des
`COMMIT` manuels entre deux sessions.

Scripts exécutés en SYS (00b, 16 à 20) : copier les scripts dans `bdd-kit\1-oracle-mysql\scripts\groupe_09\`, puis
```
docker exec -it oracle-bdd sqlplus sys/oracle@localhost:1521/FREEPDB1 as sysdba
SQL> @/scripts/groupe_09/00b_droits_sys.sql
```
(même commande avec `16_roles_utilisateurs_L5.sql`, etc. ; pour `19b`, copier aussi `19c_verif_profil_L5.sql`). Aucun mot de passe de compte de test n'est versionné :
les tests avec le compte `CINE09_RESP_NANCY`, faits entre les scripts 18 et 19, sont décrits dans
`rapport/L5_performance_securite.md` (§ 4).

MongoDB shardé (L6), cluster du kit (`bdd-kit\2-mongodb-cluster`, 3 shards + routeur `mongos`) :
```powershell
cd C:\bdd-kit\2-mongodb-cluster
docker compose up -d
docker compose run --rm init
docker exec -i oracle-bdd sqlplus -s cine09/cine09@//localhost:1521/FREEPDB1 "@/scripts/groupe_09/25_export_mongo_L6.sql"
New-Item -ItemType Directory -Force C:\bdd-kit\donnees\groupe_09
docker cp oracle-bdd:/tmp/billets_mongo.csv C:\bdd-kit\donnees\groupe_09\
Copy-Item <dépôt>\nosql\L6_*.js C:\bdd-kit\donnees\groupe_09\
docker exec mongos mongosh --quiet /donnees/groupe_09/L6_1_preparer.js
foreach ($c in 'billets_brut','billets_site','billets_spect_hash','billets_site_spect','billets_date','billets_zone') {
  docker exec mongos mongoimport --quiet --db cinema09 --collection $c --type csv --headerline `
    --columnsHaveTypes --ignoreBlanks --file /donnees/groupe_09/billets_mongo.csv }
docker exec mongos mongosh --quiet /donnees/groupe_09/L6_2_mesurer.js
docker exec mongos mongosh --quiet /donnees/groupe_09/L6_3_zones.js
```
Le dernier script attend la fin du travail du balanceur (quelques minutes) avant de mesurer.

NoSQL (L7), kit `bdd-kit\3-nosql`, un moteur à la fois (arrêter le cluster MongoDB pour libérer la mémoire) :
```powershell
cd C:\bdd-kit\2-mongodb-cluster; docker compose stop
cd C:\bdd-kit\3-nosql; docker compose --profile neo4j up -d
docker exec -i oracle-bdd sqlplus -s cine09/cine09@//localhost:1521/FREEPDB1 "@/scripts/groupe_09/26_export_neo4j_L7.sql"
New-Item -ItemType Directory -Force C:\bdd-kit\donnees\aeroports\groupe_09
foreach ($f in 'seances','spectateurs','billets') { docker cp "oracle-bdd:/tmp/neo4j_$f.csv" C:\bdd-kit\donnees\aeroports\groupe_09\ }
Copy-Item <dépôt>\nosql\L7_neo4j_*.cypher C:\bdd-kit\donnees\aeroports\groupe_09\
docker exec neo4j cypher-shell -f /donnees/groupe_09/L7_neo4j_1_charger.cypher
docker exec neo4j cypher-shell -f /donnees/groupe_09/L7_neo4j_2_recommander.cypher
docker exec -i oracle-bdd sqlplus -s cine09/cine09@//localhost:1521/FREEPDB1 "@/scripts/groupe_09/27_recommandation_sql_L7.sql"
docker compose --profile neo4j stop; docker compose --profile elasticsearch up -d
docker exec -i -e NLS_LANG=AMERICAN_AMERICA.AL32UTF8 oracle-bdd sqlplus -s cine09/cine09@//localhost:1521/FREEPDB1 "@/scripts/groupe_09/28_export_es_L7.sql"
New-Item -ItemType Directory -Force C:\bdd-kit\donnees\films\groupe_09
docker cp oracle-bdd:/tmp/seances_es.ndjson C:\bdd-kit\donnees\films\groupe_09\
Copy-Item <dépôt>\nosql\L7_es_* C:\bdd-kit\donnees\films\groupe_09\
powershell -ExecutionPolicy Bypass -File C:\bdd-kit\donnees\films\groupe_09\L7_es_1_indexer.ps1
powershell -ExecutionPolicy Bypass -File C:\bdd-kit\donnees\films\groupe_09\L7_es_2_rechercher.ps1
docker exec -i -e NLS_LANG=AMERICAN_AMERICA.AL32UTF8 oracle-bdd sqlplus -s cine09/cine09@//localhost:1521/FREEPDB1 "@/scripts/groupe_09/29_recherche_sql_L7.sql"
```

Script 10 (concurrence) : ouvrir deux sessions SQL*Plus en CINE09 et suivre les étapes `PREP`, `A`, `B`, `CHECK`,
`CLEAN`, `FINAL` données en tête du script.

Résultats attendus : valeurs C1 à C9 dans [rapport/00_valeurs_controle.md](rapport/00_valeurs_controle.md) ;
comptages de chargement et résultats des requêtes dans les rapports L2 à L7 (`rapport/`).

## Organisation du dépôt

```
sql/        scripts Oracle, numérotés dans l'ordre d'exécution
nosql/      scripts MongoDB (L6), Neo4j et Elasticsearch (L7)
captures/   captures d'écran de l'annexe (A1, A2…)
rapport/    textes des livrables, ADR, journal de bord, déclaration d'usage de l'IA
  modele/   source Mocodo du schéma entité-association
donnees/    emplacement prévu des CSV (non versionnés)
```

## Avancement

- [x] Volet 0 : chargement brut et valeurs de contrôle C1 à C9
- [x] Volet 1 : L1 modèle + L3 normalisation
- [x] Volet 2 : L2 chargement propre et 10 requêtes métier
- [x] Volet 3 : L4 fiabilité, triggers, audit, vente groupée et concurrence
- [x] Volet 4 : L5 performance et sécurité (limites des tests documentées)
- [x] Volet 5 : L6 distribution (fragmentation, liens, panne et reprise, MongoDB shardé, CAP/PACELC)
- [x] Volet 6 : L7 NoSQL (Neo4j pour la recommandation, Elasticsearch pour la recherche)
- [x] Volet 7 : L8 ADR et rapport final (`rapport/livrable/rapport_final_groupe09.pdf`)

### Documentation

- [Valeurs de contrôle C1 à C9](rapport/00_valeurs_controle.md)
- [L2 - Chargement et requêtes](rapport/L2_chargement_requetes.md)
- [L3 - Normalisation](rapport/L3_normalisation.md)
- [L4 - Fiabilité](rapport/L4_fiabilite.md)
- [L5 - Performance et sécurité](rapport/L5_performance_securite.md)
- [L6 - Distribution](rapport/L6_distribution.md)
- [L7 - NoSQL](rapport/L7_nosql.md)
- [Rapport final](rapport/rapport_final.md) : source ; PDF dans `rapport/livrable/`, produit par `python rapport/construire_rapport.py` puis `rapport/construire_rapport.ps1` (impression par Edge)
- [ADR-01](rapport/ADR-01.md) · [ADR-02](rapport/ADR-02.md) · [Journal de bord](rapport/journal_de_bord.md) · [Déclaration d'usage de l'IA](rapport/declaration_IA.md)
