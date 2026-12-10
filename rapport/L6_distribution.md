# L6 — Distribution

Projet Data Storage Systems — Groupe 09 — Cinéma indépendant multi-sites (siège à Paris, sites de Nancy, Metz et
Reims). Oracle AI Database 26ai Free (Docker, FREEPDB1) et cluster MongoDB 8.0 du kit. Mesures du 09/12/2026, sur
la base nettoyée du L2 (378 202 billets). Scripts 21 à 25 (`sql/`) et `nosql/L6_*.js` ; captures A94 à A109.

## 1. Fragmentation et allocation

Chaque site gère ses séances et vend ses billets ; le siège porte le référentiel, les commandes groupées
multi-sites et les cartes d'abonnement valables dans tous les sites. Un schéma Oracle joue le rôle de la base de
chaque serveur (script 21) : `CINE09_SIEGE`, `CINE09_NANCY`, `CINE09_METZ`, `CINE09_REIMS`.

| Table | Allocation | Prédicat / règle |
|---|---|---|
| SEANCE | fragmentation horizontale primaire | `id_cinema = 2` (Nancy), `3` (Metz), `4` (Reims) |
| BILLET | fragmentation horizontale dérivée de SEANCE | billet rangé dans le site de sa séance |
| SPECTATEUR | fragmentation horizontale primaire | site de rattachement du spectateur |
| CINEMA, CATEGORIE | réplication dans les quatre bases | copie maître au siège |
| COMMANDE, CARTE_ABONNEMENT (et sous-types), ACCES | siège uniquement | opérations multi-sites |

Chaque fragment porte une contrainte `CHECK (id_cinema = n)` : une ligne d'un autre site est refusée à
l'insertion. Les données personnelles (nom, e-mail, téléphone) ne sont stockées que dans le site de rattachement :
un billet pris dans un autre site ne porte que l'identifiant du spectateur, sans clé étrangère (RGPD,
minimisation).

Contrôles (script 22, captures A94 à A97) :

| Site | Spectateurs | Séances | Billets | Billets d'un spectateur du site |
|---|---:|---:|---:|---:|
| Nancy | 4 637 | 1 621 | 81 956 | 76 309 (93,1 %) |
| Metz | 9 576 | 3 467 | 174 439 | 164 767 (94,5 %) |
| Reims | 6 519 | 2 431 | 121 807 | 114 245 (93,8 %) |
| Total = base centrale | 20 732 | 7 519 | 378 202 | |

- **Complétude** : la somme des fragments est égale à la table centrale pour les trois tables (A95).
- **Disjonction** : 0 identifiant présent dans deux fragments (A95).
- **Reconstruction** : `central MINUS réunion des fragments` et l'inverse donnent 0 ligne, sur toutes les
  colonnes (A96).
- **Localité** : 93 à 95 % des billets concernent un spectateur rattaché au site de la séance (A97). La
  fragmentation par site garde donc presque toutes les opérations locales. Les 5 647 + 9 672 + 7 562 autres
  billets sont ceux de spectateurs venus d'un autre site.
- Le compteur dénormalisé `places_confirmees` (ADR-01) est cohérent dans chaque site : 0 séance en écart.

Le remplissage lit SPECTATEUR en tableaux PL/SQL : le masquage du L5 interdit `INSERT … SELECT` depuis une table
masquée (`ORA-28081`), même pour son propriétaire.

## 2. Liens et vues globales

Le siège n'a aucune séance ni aucun billet : il les lit à travers trois liens (`lk_nancy`, `lk_metz`, `lk_reims`).
Chaque lien ouvre une vraie session distante par le listener (A98), même si les quatre bases partagent la PDB du
kit. Trois vues globales réunissent les fragments (script 23) :
- `v_seance_globale` ;
- `v_billet_global`, qui ajoute `id_cinema` sans jointure, puisque chaque fragment correspond à un site ;
- `v_spectateur_global`, réduite à l'identifiant, au site et à la date d'inscription : aucune donnée personnelle
  ne quitte le site.

| Contrôle | Résultat |
|---|---|
| Volumes à travers les vues (A99) | 20 732 spectateurs, 7 519 séances, 378 202 billets |
| CA confirmé par site (A100) | Nancy 1 593 624 €, Metz 3 376 484 €, Reims 2 341 185 € (égal à la base centrale) |
| Requête répartie : commandes du siège × billets des sites (A101) | 1 521 commandes multi-sites, 3,01 billets par commande (= R8 du L2) |
| Plan d'exécution (A102) | une opération `REMOTE` par site ; le filtre `statut = 'CONFIRMEE'` est exécuté dans chaque site |

## 3. Panne d'un site et reprise

**Scénario** (script 24, captures A103 à A109). Les quatre bases partagent une PDB, on ne peut donc pas arrêter
Metz seule. Le siège perd la route vers Metz : le lien `lk_metz` est recréé vers un service inexistant
(`ORA-12514`), ce que le siège verrait si le serveur de Metz ou le réseau tombait.

**Politique retenue :**

| Pendant la panne | Comportement |
|---|---|
| Lecture globale | `v_billet_global` échoue en entier, une branche injoignable suffit (A104) ; Nancy et Reims répondent à travers leur lien (A105) |
| Lecture dégradée | le siège sert le dernier état connu de chaque site, daté. Metz est marqué « N » avec l'erreur et garde son CA de 21:23:11 ; Nancy et Reims sont recalculés (A106) |
| Vente à distance | une commande en ligne avec un billet à Nancy et deux à Metz : la commande et le billet de Nancy sont écrits ; les deux billets de Metz sont mis en attente au siège (`billet_en_attente`) au lieu d'être refusés (A107) |
| Reprise | le siège constate le retour de Metz et rejoue les ventes dans l'ordre d'arrivée, chacune en transaction répartie (billet + compteur de la séance), avec le contrôle de capacité impossible pendant la panne (A108) |

**Résultat du rejeu (A108) :**
- La vente de 2 places sur la séance 2 (97 places libres) est rejouée.
- La vente de 3 places sur la séance 1052 (2 places libres) est rejetée et reste tracée avec son motif : elle est
  à rembourser.

**Retour à la cohérence (A109) :**
- La vue globale répond de nouveau : 378 204 billets, dont les 2 billets du scénario.
- Le dernier état connu de chaque site est égal au calcul en direct (75 615 / 160 671 / 112 229 billets
  confirmés).
- Le compteur de chaque séance touchée est égal à la somme de ses billets (144, 189, 163).
- Le script retire ensuite ses billets de test : retour à 378 202.

Les ventes guichet d'un site ne dépendent pas du siège : chaque site reste autonome sur son fragment pendant une
coupure du réseau. Seules les opérations du siège qui touchent le site en panne sont dégradées.

## 4. Collection MongoDB shardée

**Le besoin.** Historique d'achat d'un spectateur pour l'espace client (site web, application). Un document par
billet, avec sa séance recopiée (film, catégorie, début), pour lire l'historique sans jointure. Seul l'identifiant
du spectateur est copié, sans donnée personnelle. Source : export de la base nettoyée (script 25), 378 202
documents.

**Méthode.**
- Cluster du kit : 3 shards (replica sets d'un nœud) et un routeur `mongos`.
- Les mêmes billets sont chargés dans quatre collections, une par clé candidate (une cinquième, par zones,
  ensuite pour l'ADR-02).
- Mêmes index secondaires partout (`id_spectateur` ; `id_cinema, date_billet`).
- Chunks de 1 Mo : la collection fait 77 Mo de données et tiendrait dans un seul chunk à la taille par
  défaut.
- Les mesures attendent la fin du balanceur et la suppression des documents orphelins
  (`nosql/L6_2_mesurer.js`, sortie complète dans `nosql/L6_resultats_mesures.txt`).

**Répartition mesurée des valeurs :**
- `id_cinema` : Nancy 21,7 %, Metz 46,1 %, Reims 32,2 %. Trois valeurs seulement ; Metz pèse plus de deux fois
  Nancy.
- `id_spectateur` : 20 732 valeurs, 18,2 billets en moyenne et 41 au plus (0,01 % du total) ; aucune valeur
  dominante.
- `date_billet` : valeur croissante ; 1,1 % des billets sur les 30 derniers jours.

| Clé | Documents par shard | Écart max/min | Ventes des 30 derniers jours | Historique d'un spectateur | Activité d'un site sur un mois |
|---|---|---:|---|---|---|
| `{id_cinema: 1}` | 100 % sur un shard, 3 chunks *jumbo* | — | 100 % sur un shard | 1 shard | 1 shard |
| `{date_billet: 1}` | 32,3 / 33,2 / 34,5 % | 1,07 | 100 % sur un shard (chunk `MaxKey`) | 3 shards | 1 shard |
| `{id_cinema: 1, id_spectateur: 1}` | 31,9 / 32,6 / 35,5 % | 1,11 | 33 / 37 / 30 % | 3 shards | 3 shards |
| **`{id_spectateur: "hashed"}`** | **33,6 / 32,3 / 34,2 %** | **1,06** | **34 / 34 / 32 %** | **1 shard (41 documents lus)** | 3 shards (1 880 documents lus) |

**Sans contrainte de localisation, la meilleure clé mesurée est `{id_spectateur: "hashed"}`.**
- **`{id_cinema}` est écartée par la mesure.** Chaque site ne forme qu'un chunk, impossible à découper puisque
  toutes ses lignes ont la même valeur de clé. Le balanceur marque ces chunks *jumbo* et ne les déplace pas :
  toute la collection est restée sur un shard. Un premier essai donnait 78 / 22 / 0 %.
- **`{date_billet}` est écartée.** La clé est croissante : toutes les ventes du moment vont dans le dernier chunk,
  donc sur un seul shard.
- **`{id_cinema, id_spectateur}` équilibre les données,** mais le balanceur découpe Metz sur les trois shards :
  l'activité d'un site n'est plus ciblée. Le billet est rangé sous le site de la séance, pas sous le site de
  rattachement du spectateur, donc l'historique d'un spectateur interroge aussi les trois shards.
- **Le hachage de `id_spectateur`** répartit à la fois les données (écart 1,06) et les écritures. L'historique
  d'un spectateur ne touche qu'un shard.

**Clé retenue : `{site_rattachement: 1, id_spectateur: 1}`, une zone par site** (ADR-02). La contrainte retenue
par le groupe interdit que les données personnelles d'un spectateur quittent son site de rattachement : le
hachage, qui disperse les spectateurs, est donc écarté. Une cinquième collection, `billets_zone`, a été mesurée
(`nosql/L6_3_zones.js`, sortie dans `nosql/L6_resultats_zones.txt`) :

| Mesure | `billets_zone` (zones) | `billets_spect_hash` |
|---|---|---|
| Billets hors du shard de leur site de rattachement (lecture directe des shards) | **0** | sans objet |
| Documents par shard | 22,3 / 45,4 / 32,2 % (Nancy, Metz, Reims) | 33,6 / 32,3 / 34,2 % |
| Écart max/min | 2,03 | 1,06 |
| Ventes des 30 derniers jours | 26,8 / 45,9 / 27,3 % | 33,6 / 32,3 / 34,1 % |
| Historique du spectateur 1195, site donné | 1 shard, 41 lus | 1 shard, 41 lus |
| Historique sans le site | 3 shards, 41 lus | 1 shard, 41 lus |

Le déséquilibre (Metz porte 45 % des billets) est le prix de la contrainte. L'activité d'un site interroge les
trois shards dans les deux cas : elle reste servie par Oracle, fragmenté par site (§ 1).

## 5. Classement CAP / PACELC

PACELC : en cas de **P**artition, choisir la **D**isponibilité ou la **C**ohérence ; **E**lse (sans partition),
choisir la **L**atence ou la **C**ohérence.

| Composant | En partition (P) | Sinon (E) | Classe | Justification |
|---|---|---|---|---|
| Fragment d'un site (séances, billets, spectateurs) | le site reste disponible pour ses opérations locales | cohérence locale (transactions Oracle, compteur verrouillé, ADR-01) | PA / EC | un seul exemplaire de chaque ligne : aucune copie à réconcilier, une coupure ne crée pas de divergence |
| Vues globales du siège | erreur plutôt qu'un résultat partiel (A104) | lecture en direct des sites | PC / EC | un total faux est pire qu'une erreur pour le pilotage |
| Lecture dégradée du siège (`ca_site_cache`) | dernier état connu, daté (A106) | égal au calcul en direct après rafraîchissement (A109) | PA / EL | le pilotage tolère un chiffre en retard s'il est daté |
| Vente à distance depuis le siège | acceptée et mise en attente, contrôle de capacité à la reprise (A107–A108) | transaction répartie synchrone (validation à deux phases) avec contrôle de capacité | PA / EC | ne pas perdre la vente ; le risque assumé est un rejet à la reprise, à rembourser |
| Tables répliquées (CINEMA, CATEGORIE) | chaque site lit sa copie | copies mises à jour par le siège | PA / EL | données de référence quasi figées ; un retard de copie est sans conséquence |
| MongoDB (cluster du kit) | les données d'un shard injoignable sont indisponibles ; écritures sur le primaire seulement | `w: "majority"` et lectures sur le primaire par défaut (MongoDB 8.0) | PC / EC | chaque shard n'a qu'un nœud. Avec des replica sets de 3 nœuds, une élection rétablit un primaire ; lire sur les secondaires (`readPreference`) ferait passer en EL |

En résumé : le système est disponible là où une donnée n'a qu'un propriétaire, le site. Il choisit la cohérence
pour les vues consolidées et pour les capacités des séances, que la reprise revérifie.

## 6. Limites

- Les quatre bases Oracle sont des schémas d'une même PDB. Les liens passent bien par le listener, mais la
  latence réseau entre villes n'est pas représentée. La panne est simulée en coupant la route du siège vers Metz,
  pas en arrêtant un serveur.
- La mise à jour des copies de CINEMA et CATEGORIE dans les sites n'est pas automatisée (vue matérialisée ou
  réplication non mises en place).
- Les billets en attente sont rejoués par une procédure lancée à la main (`pk_panne_l6.rejouer_attente`), pas par
  une tâche planifiée.
- Le cluster MongoDB du kit n'a pas de réplication (un nœud par shard) et la taille de chunk est réduite à 1 Mo
  pour l'échelle du TP. Les répartitions mesurées varient légèrement d'un chargement à l'autre (premier essai sur
  `id_cinema` : 78 / 22 / 0 % ; second : 100 % sur un shard).
- SQL Developer : le script 24 doit être lancé dans une session neuve, sans autre feuille ouverte qui utilise
  `lk_metz` (sinon `ORA-02080`, voir le journal de bord).

## Captures

| Capture | Contenu |
|---|---|
| A94 à A97 | volumes des fragments, complétude et disjonction, reconstruction, localité |
| A98 à A102 | liens, volumes par les vues globales, CA par site, requête répartie, plan `REMOTE` |
| A103 à A109 | panne de Metz : état de référence, échec de la vue globale, autres sites, lecture dégradée, vente en attente, rejeu, cohérence après reprise |

Les mesures MongoDB sont les sorties texte de `L6_2_mesurer.js` (`nosql/L6_resultats_mesures.txt`) et de
`L6_3_zones.js` (`nosql/L6_resultats_zones.txt`).
