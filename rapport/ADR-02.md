# ADR-02 · Clé de sharding de l'historique des billets dans MongoDB

**Statut** : 09/12/2026 — Décidé après mesure (L6)


## Le problème

L'espace client (site web, application) doit afficher l'historique d'achat d'un spectateur. On le sert depuis
une collection MongoDB shardée : un document par billet, avec sa séance recopiée (film, catégorie, début) pour
éviter les jointures, et l'identifiant du spectateur sans aucune donnée personnelle. Il faut choisir la clé de
sharding, qui ne se change pas facilement une fois la collection en production.

**Chiffres** (export de la base nettoyée, script 25 ; mesure sur la collection non shardée) :
- 378 202 billets, 77 Mo de données
- `id_cinema` : 3 valeurs ; Nancy 21,7 %, Metz 46,1 %, Reims 32,2 %
- `id_spectateur` : 20 732 valeurs, 18,2 billets en moyenne, 41 au plus (0,01 % du total)
- `date_billet` : croissante ; 4 019 billets (1,1 %) sur les 30 derniers jours

**Ce que la clé doit permettre** :
1. lire l'historique d'un spectateur sur un seul shard (la requête du besoin) ;
2. répartir les données entre les shards ;
3. répartir les nouvelles ventes, pas seulement le stock.

## Solutions envisagées

| Option | Clé | Avantages attendus | Problèmes attendus |
|--------|-----|--------------------|--------------------|
| **A** | `{id_cinema: 1}` | reprend la fragmentation Oracle (L6 § 1) ; activité d'un site sur un shard | 3 valeurs seulement ; Metz pèse deux fois Nancy |
| **B** | `{date_billet: 1}` | requêtes par période ciblées | clé croissante : toutes les ventes du moment au même endroit |
| **C** | `{id_cinema: 1, id_spectateur: 1}` | découpable à l'intérieur d'un site | l'historique d'un spectateur couvre plusieurs sites |
| **D** | `{id_spectateur: "hashed"}` | valeurs nombreuses et sans pic ; historique ciblé | l'activité d'un site interroge tous les shards |

Les quatre options ont été mesurées plutôt que tranchées sur le papier.

## Mesures (L6, 09/12/2026)

Protocole (`nosql/L6_1_preparer.js`, `nosql/L6_2_mesurer.js`) :
- cluster du kit : 3 shards (replica sets d'un nœud) et un routeur `mongos` ;
- les mêmes billets chargés dans quatre collections, une par option, avec les mêmes index secondaires ;
- chunks de 1 Mo, sinon la collection tiendrait dans un seul chunk de 128 Mo et rien ne serait réparti ;
- mesures prises après la fin du balanceur (26 s) et la suppression des documents orphelins (0 restant).

Sortie complète : `nosql/L6_resultats_mesures.txt`.

| Option | Documents par shard | Écart max/min | Ventes des 30 derniers jours | Historique du spectateur 1195 | Activité de Metz en décembre |
|---|---|---:|---|---|---|
| A `{id_cinema}` | 100 % sur un shard, 3 chunks *jumbo* | — | 100 % sur un shard | 1 shard | 1 shard |
| B `{date_billet}` | 32,3 / 33,2 / 34,5 % | 1,07 | 100 % sur un shard | 3 shards | 1 shard |
| C `{id_cinema, id_spectateur}` | 31,9 / 32,6 / 35,5 % | 1,11 | 33 / 37 / 30 % | 3 shards | 3 shards |
| **D `{id_spectateur: "hashed"}`** | **33,6 / 32,3 / 34,2 %** | **1,06** | **34 / 34 / 32 %** | **1 shard, 41 documents lus** | 3 shards, 1 880 documents lus |

Ce que les mesures montrent :
- **A échoue sur les données.** Toutes les lignes d'un site ont la même clé : chaque site forme un chunk
  impossible à découper, marqué *jumbo*, que le balanceur ne déplace pas. Toute la collection est restée sur un
  shard (un premier essai donnait 78 / 22 / 0 %). Au mieux, un site par shard, on retrouverait 46 / 32 / 22 %.
- **B équilibre le stock mais pas les écritures.** Toute vente postérieure au 30/12/2026 tombe dans le chunk
  `[…, MaxKey)`, sur un seul shard.
- **C équilibre tout, mais ne cible plus rien.** Le balanceur découpe Metz sur les trois shards ; et comme un
  billet est rangé sous le site de la séance, l'historique d'un spectateur qui va dans plusieurs cinémas est
  lui aussi éclaté.
- **D est la seule option qui satisfait les trois exigences.**

## Décision : Option D, `{id_spectateur: "hashed"}`

**Pourquoi** : c'est la seule clé mesurée qui équilibre à la fois les données (écart 1,06) et les ventes
récentes (34 / 34 / 32 %), tout en lisant l'historique d'un spectateur sur un seul shard (41 documents lus pour
41 billets).

**Ce qu'on fait** :
- `sh.shardCollection("cinema09.billets", {id_spectateur: "hashed"})`
- un index secondaire `{id_cinema: 1, date_billet: 1}` pour les requêtes par site, qui restent possibles mais
  diffusées sur les trois shards ;
- l'activité d'un site reste servie par Oracle, déjà fragmenté par site (L6 § 1) : MongoDB ne sert que
  l'espace client.

**Conséquences acceptées** :
- Une requête par site ou par période interroge les trois shards (ici 1 880 documents lus par index, sans
  parcours complet).
- Le hachage fait perdre l'ordre : une plage de spectateurs (`id_spectateur` entre 1 000 et 2 000) n'est pas
  ciblée. Aucune requête du besoin n'en a l'usage.
- La répartition ne suit pas la géographie : un shard ne correspond pas à un site. Le placement par site, si
  l'énoncé l'exigeait, demanderait des zones (*zone sharding*) sur une clé préfixée par `id_cinema`, avec le
  déséquilibre mesuré pour A.

**Risques** :
- Un spectateur très actif (abonné) concentre ses billets sur un chunk ; avec 41 billets au plus, le risque est
  négligeable aujourd'hui.
- La clé doit être présente dans chaque document. C'est garanti à la source : `BILLET.id_spectateur` est
  `NOT NULL` dans Oracle (contrainte `nn_billet_spectateur`), et l'export (script 25) le type en `int64`.

## Non mesuré

- Le comportement sous charge réelle (ventes simultanées sur les trois shards) : les mesures portent sur la
  répartition et le ciblage, pas sur le débit.
- La tolérance aux pannes : chaque shard n'a qu'un nœud dans le kit. En production, chaque shard serait un
  replica set de trois nœuds ; le classement PACELC de la collection (PC / EC, L6 § 5) suppose ces écritures
  `w: majority`.
- Le coût d'un éventuel *resharding* si le besoin change (`reshardCollection` existe depuis MongoDB 5.0, non
  testé).

## RGPD

- Les documents ne contiennent que `id_spectateur`, sans nom, email ni téléphone : ces données restent dans
  Oracle, masquées (L5).
- L'effacement d'un spectateur se fait sur un seul shard (`deleteMany({id_spectateur: …})` ciblé par la clé).
- Conservation : la même que pour les billets dans Oracle (voir ADR-01, [À DÉFINIR]).
