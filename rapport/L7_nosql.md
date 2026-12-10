# L7 — NoSQL : recommandation (Neo4j) et recherche (Elasticsearch)

Deux besoins du sujet que la base relationnelle sert mal : proposer des séances à un spectateur
(recommandation) et retrouver des séances à partir de ce qu'un internaute tape (recherche). Chaque moteur est
alimenté par un export de la base Oracle nettoyée, qui reste la source de vérité ; chaque requête est comparée à
son équivalent SQL, mesuré sur les mêmes données. MongoDB, troisième moteur du projet, est traité au L6
(historique d'achat shardé, ADR-02).

| Besoin | Moteur | Pourquoi ce moteur | Scripts | Captures |
|---|---|---|---|---|
| « Des séances à venir pour vous » (espace client) | Neo4j 5.26 | parcours de voisinage : spectateurs proches, puis leurs séances | 26, `nosql/L7_neo4j_*.cypher`, 27 (SQL) | A113 à A116 |
| Recherche de séances sur le site web | Elasticsearch 9.5 | analyse du texte (accents, tirets, pluriels), filtres et facettes | 28, `nosql/L7_es_*`, 29 (SQL) | A117 à A120 |

Les moteurs du kit tournent un par un (mémoire de Docker limitée à 3,8 Go, dont 2 Go pour Oracle). Le cluster
MongoDB du L6 a été arrêté pendant ces mesures, ses données conservées.

## 1. Neo4j : recommandation de séances

**Contrainte retenue** (ADR-01, ADR-02) : les données personnelles d'un spectateur ne quittent pas son site de
rattachement. Le graphe est donc celui d'**un site**, Metz : ses spectateurs (identifiant seul) et leurs billets
confirmés, où qu'ils aient été pris. Les séances, non personnelles, sont celles des trois sites. En production,
chaque site aurait son graphe.

**Modèle** : `(:Spectateur)-[:A_VU {places}]->(:Seance {debut, places_libres})-[:DANS]->(:Cinema)` et
`(:Seance)-[:DE_CATEGORIE]->(:Categorie)` ; contraintes d'unicité sur les identifiants, index sur `debut`.

| Chargement (script 26, `L7_neo4j_1_charger.cypher`, A113) | Nombre |
|---|---:|
| Séances / cinémas / catégories | 7 519 / 3 / 5 |
| Spectateurs rattachés à Metz | 9 576 |
| Relations `A_VU` | 157 895 |
| Billets confirmés exportés | 158 289 |

Les 394 billets de différence sont des seconds billets d'un même spectateur pour une même séance : `MERGE` les
réunit en une relation dont les places s'additionnent. Chargement : 50 s.

**Règle** (`L7_neo4j_2_recommander.cypher`) : pour le spectateur 1195, rattaché à Metz, au 10/12/2026 :
1. les 50 spectateurs ayant le plus de séances passées en commun avec lui ;
2. les séances à venir, avec des places libres, qu'ils ont réservées et que lui n'a pas réservées ;
3. score = somme des séances en commun des proches qui les ont choisies.

**Résultat** (A114) : profil passé VO 10, avant-première 9, VF 7, jeune public 5, ciné-club 4 ; dix séances
proposées, toutes à Metz, en tête la séance 3157 (VF, 10/12 à 20 h 45, 40 places libres, 2 proches, score 5).

| Mesure (même résultat, mêmes 10 séances) | Neo4j (`PROFILE`, A114) | Oracle SQL (script 27, A115 et A116) |
|---|---|---|
| Accès | 10 159 db hits | 2 063 Buffers |
| Temps, cache chaud | 76 à 288 ms | 0,19 à 0,22 s |
| Temps, premier passage | 2,4 s | 2,07 s |
| Écriture de la requête | deux motifs de parcours | sous-requête `IN`, `FETCH FIRST 50`, `DISTINCT`, `NOT EXISTS` |

**Lecture.** Les deux bases donnent le même classement : la comparaison est juste. Sur ce volume, Neo4j n'est
pas spectaculairement plus rapide. Les 2 063 Buffers d'Oracle sont presque la taille de la table BILLET (2 386
blocs, L5) : la requête SQL parcourt les billets, son coût croît avec la base. Les 10 159 db hits de Neo4j
viennent du voisinage du spectateur (ses 35 séances, leurs spectateurs, les séances de ses 50 proches) : ils
dépendent de son activité, pas du nombre total de billets. La requête Cypher se lit aussi comme la règle métier.

## 2. Elasticsearch : recherche de séances

**Données** : un document par séance (script 28, 7 519 documents) : titre, catégorie, cinéma, ville, début,
durée, prix, places libres. Aucune donnée personnelle : l'index peut servir les trois sites.

**Analyse du texte** (`L7_es_1_index.json`) : élision, minuscules, mots vides français, retrait des accents,
racinisation légère. Mesuré par `_analyze` (A117) : « avant-première » et « avant premiere » donnent les mêmes
termes `avant, premier` ; « Ciné-club » donne `cine, club`. Chargement `_bulk` : 7 519 documents, 0 erreur,
2,2 s.

**Recherche** (`L7_es_2_recherche.json`, A118) : l'internaute tape « avant premiere » (sans accent ni tiret) ;
séances du 10 au 31/12/2026 avec des places libres, triées par date, facettes par ville et par catégorie.

| Écriture | Séances trouvées | Coût |
|---|---:|---|
| Elasticsearch, saisie telle quelle (A118) | **38** (facette : Nancy 17, Metz 15, Reims 6) | 57 à 206 ms (`took`) |
| SQL, `LIKE '%avant premiere%'` (A119) | 0 | |
| SQL, `COLLATE BINARY_AI LIKE` (insensible aux accents) (A119) | 0 | le tiret reste |
| SQL, libellé exact `'avant-première'` (A119, A120) | 38 (Nancy 17, Metz 15, Reims 6) | 75 Buffers, 0,01 s |

**Lecture.** Oracle répond plus vite (0,01 s), mais seulement si l'on connaît l'orthographe exacte du libellé ;
avec ce que tape l'internaute, il ne trouve rien. Elasticsearch trouve les 38 séances et calcule les facettes
dans la même requête. Son apport est la tolérance de la saisie et les facettes, pas la vitesse brute. Oracle Text
(index `CONTEXT`) aurait été une option relationnelle ; elle n'a pas été testée.

## 3. Cohérence, CAP et RGPD

| Copie | Source | Mise à jour | Retard accepté | CAP / PACELC |
|---|---|---|---|---|
| Graphe Neo4j (un site) | Oracle, script 26 | export complet, nuit | un jour : une recommandation un peu ancienne reste utile | instance unique : PC / EC |
| Index Elasticsearch | Oracle, script 28 | export complet ; en production, réindexation des séances modifiées | quelques minutes pour `places_libres` : la vente relit le compteur Oracle (ADR-01) | un nœud, 0 réplica : PC / EC ; avec réplicas, PA / EL |

- **Places libres** : l'index et le graphe en gardent une copie datée de l'export. Elle sert à trier et à filtrer,
  jamais à vendre : la vente vérifie le compteur Oracle sous verrou (ADR-01).
- **RGPD** : Elasticsearch ne contient aucune donnée personnelle. Le graphe ne contient que des identifiants de
  spectateurs du site, sans nom ni coordonnées ; il est reconstruit à chaque export, donc un spectateur effacé
  dans Oracle disparaît au rechargement suivant (`DETACH DELETE` en tête du script).

## 4. Limites

- Une seule instance par moteur (kit) ; Elasticsearch sans réplica : la perte du nœud rend la recherche
  indisponible (la vente, servie par Oracle, continue).
- Le graphe ne couvre que Metz : les recommandations de Nancy et Reims demanderaient leur propre graphe.
- Les temps varient d'un passage à l'autre (cache, machine partagée avec Oracle) : la comparaison s'appuie
  d'abord sur les accès (db hits, Buffers) et sur l'identité des résultats.
- Redis et Cassandra n'ont pas été retenus : le compteur de places reste dans Oracle (ADR-01, seuil de révision
  non atteint) et l'historique d'achat est servi par MongoDB (ADR-02).

## Captures

| Capture | Contenu |
|---|---|
| A113 | Neo4j : script de chargement et comptages |
| A114 | Neo4j : requête de recommandation, résultat et `PROFILE` |
| A115, A116 | Oracle : la même recommandation en SQL, résultat et Buffers |
| A117 | Elasticsearch : mapping, chargement `_bulk`, `_analyze` |
| A118 | Elasticsearch : recherche « avant premiere », résultat et facettes |
| A119, A120 | Oracle : la même recherche en SQL (0, 0, 38), facette et Buffers |
