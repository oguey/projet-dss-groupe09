# ADR-02 · Ranger l'historique des billets dans MongoDB par zone de site de rattachement

**Statut** : proposé le 09/12/2026 (clé `{id_spectateur: "hashed"}`), **révisé et accepté le 10/12/2026** après
l'ajout de la contrainte imposée : clé `{site_rattachement: 1, id_spectateur: 1}`, une zone par site.

## 1. Contexte

L'espace client (site web, application) affiche l'historique d'achat d'un spectateur. On le sert depuis une
collection MongoDB shardée : un document par billet, avec sa séance recopiée (film, catégorie, début) pour éviter
les jointures. Volumes (export de la base nettoyée, script 25) : **378 202 billets, 77 Mo**, 20 732 spectateurs,
18,2 billets en moyenne et 41 au plus. Par site de rattachement du spectateur : **Nancy 84 493 (22,3 %), Metz
171 813 (45,4 %), Reims 121 896 (32,2 %)** ; 6,0 % des billets (22 881) sont pris dans un autre cinéma que celui
de rattachement. Pic : les avant-premières (16 042 ventes le 11/02/2026).

**Contrainte imposée** (retenue par le groupe, aucune n'ayant été attribuée) : *les données personnelles d'un
spectateur ne doivent jamais quitter son site de rattachement.* L'historique d'achat complet d'un spectateur,
rattaché à son identifiant, est une donnée personnelle : il ne doit être rassemblé que dans ce site. Le billet
isolé pris dans un autre cinéma reste dans le site de la séance, qui en a besoin pour sa capacité (ADR-01).

## 2. Options envisagées

- **A.** MongoDB, clé `{id_spectateur: "hashed"}` : la meilleure répartition mesurée sans contrainte (décision du 09/12).
- **B.** MongoDB, clé `{site_rattachement: 1, id_spectateur: 1}`, une zone par site épinglée sur un shard du site.
- **C.** MongoDB, clé `{id_cinema: 1}` : le site **de la séance**, comme la fragmentation Oracle du L6.
- **D.** Pas de MongoDB : l'historique est lu dans le fragment Oracle du site (schémas `CINE09_NANCY`… du L6).

## 3. Critères

| Critère | A · haché | B · zones par site | C · site de la séance | D · Oracle fragmenté |
|---|---|---|---|---|
| Contrainte de localisation | −− (spectateurs dispersés sur les 3 shards) | ++ (0 billet hors de sa zone) | + (comme Oracle : 6 % des billets rangés dans le site de la séance) | + (identité dans le site de rattachement ; 6 % des billets rangés dans le site de la séance, avec le seul identifiant) |
| Cohérence | + (`w: majority`, un document par billet) | + (idem) | + (idem) | ++ (transactions, compteur ADR-01) |
| Disponibilité | + (panne d'un shard : un tiers des spectateurs) | + (panne d'un shard : les spectateurs d'un seul site) | − (tout sur un shard, chunks *jumbo*) | + (panne de site isolée, L6 § 3) |
| Latence (historique) | ++ (1 shard, 41 lus) | ++ (1 shard, 41 lus, si le site est connu) | + (1 shard par site visité) | − (jointure BILLET–SEANCE, multi-sites par liens) |
| Volumétrie | ++ (écart max/min 1,06) | − (écart 2,03 : Metz pèse 45 %) | −− (100 % sur un shard) | + (fragments de 82 à 174 milliers de billets) |
| Coût | + (3 shards) | + (3 shards, 1 par site) | − (shards inutilisés) | ++ (rien à ajouter) |
| Sécurité (repos, transit) | + (TLS ; chiffrement disque) | + (idem, et un routeur par site) | + (idem) | ++ (VPD, masquage, audit du L5) |

## 4. Mesures

Cluster du kit (3 shards d'un nœud, chunks de 1 Mo), mêmes 378 202 documents et mêmes index dans chaque
collection ; mesures prises balanceur conforme, 0 orphelin. Sorties : `nosql/L6_resultats_mesures.txt` (L6_2) et
`nosql/L6_resultats_zones.txt` (L6_3).

- **B respecte la contrainte** : lecture directe de chaque shard, hors routeur : shard1 ne contient que Nancy
  (84 493), shard2 que Metz (171 813), shard3 que Reims (121 896) ; **0 billet hors de sa zone**.
- **Prix de B** : écart max/min **2,03** contre **1,06** pour A ; ventes des 30 derniers jours 26,8 / 45,9 / 27,3 %
  contre 33,6 / 32,3 / 34,1 %.
- **Ciblage** (`explain("executionStats")`, spectateur 1195, rattaché à Metz) : historique **1 shard, 41
  documents lus** pour A et pour B si le site est donné dans le filtre ; **3 shards** pour B sans le site.
  Activité de Metz sur un mois : 3 shards et 1 880 lus pour A comme pour B.
- **C échoue** : 3 valeurs de clé, chaque site forme un chunk *jumbo* indivisible ; 100 % des documents sont
  restés sur un shard (un premier essai : 78 / 22 / 0 %).

## 5. Décision

Nous choisissons **B, une zone par site de rattachement**, parce que c'est la seule option MongoDB qui respecte
la contrainte (0 billet hors de sa zone) tout en gardant l'historique sur un seul shard (41 documents lus).
A était meilleure sans contrainte ; D reste la source de vérité, mais impose des jointures à chaque affichage.

## 6. Conséquences et risques

- **Facile** : l'historique d'un spectateur (1 shard) ; l'effacement d'un spectateur (1 shard) ; la preuve de
  localisation (un shard = un site).
- **Difficile** : l'équilibre. Le shard de Metz porte 45 % des données et des ventes, celui de Nancy 22 %.
  L'application doit connaître le site de rattachement (dans la session du spectateur) ; sinon la requête
  interroge les trois shards.
- **Risque** : le routeur `mongos` installé au siège ferait transiter les historiques par Paris. Parade : un
  `mongos` dans chaque site ; les serveurs de configuration ne gardent que les bornes des zones.
- **Risque** : un spectateur qui change de site de rattachement. Parade : mise à jour de `site_rattachement`
  (modifier la clé est permis depuis MongoDB 4.2), le document migre vers la nouvelle zone.
- **Seuil de révision** : si le shard de Metz dépasse 60 % des billets ou 2,5 fois le plus petit, nous ajouterons
  un second shard, situé à Metz, à la zone METZ ; si la contrainte est levée, nous reprendrons l'option A.

## 7. Volet RGPD

- **Données concernées** : identifiant du spectateur, site de rattachement, film, catégorie, date, nombre de
  places, montant. Ni nom, ni email, ni téléphone : ils restent dans Oracle, masqués (L5).
- **Minimisation** : l'espace client ne lit que les billets du spectateur connecté ; chaque site n'administre que
  sa zone ; le siège consulte les volumes par les vues globales Oracle (L6 § 2), sans accès à MongoDB.
- **Conservation** : 3 ans. Index TTL `{date_billet: 1}` avec `expireAfterSeconds: 94 608 000` (non posé dans le
  kit : aucun billet n'a encore 3 ans) ; le billet anonymisé reste 10 ans dans Oracle pour la comptabilité.
- **Effacement** : `deleteMany({site_rattachement, id_spectateur})` ciblé sur un shard, écrit en `w: majority`, donc
  sur toutes les répliques du site ; les sauvegardes du shard expirent à 30 jours ; le CSV d'export
  (`billets_mongo.csv`) est supprimé après import.
- **Localisation** : chaque zone sur des serveurs de son site (Nancy, Metz, Reims), tous dans l'Union européenne ;
  échanges chiffrés (TLS) ; aucun service managé hors UE. Dans le kit, les trois shards sont sur une seule machine :
  la localisation est simulée par l'épinglage des zones.

## 8. Liens

L6 § 4 (`nosql/L6_1_preparer.js`, `L6_2_mesurer.js`, `L6_3_zones.js`), script 25, ADR-01 (compteur de places).
