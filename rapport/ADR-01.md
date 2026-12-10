# ADR-01 · Stocker les places confirmées dans la séance, sous verrou

**Statut** : proposé le 23/11/2026 après le chargement, accepté le 30/11/2026 après les mesures des L4 et L5 ;
mis au format imposé le 10/12/2026 (contrainte, critères, RGPD), sans changement de décision.

## 1. Contexte

Chaque vente doit refuser la sur-réservation (RG10 : places confirmées ≤ capacité), y compris l'opération groupée
multi-sites, tout ou rien. L'ancien système ne l'a pas fait : **C7 = 20 séances en sur-réservation** dans les
fichiers (25 billets, 82 places, rejetés au chargement, L2). Volumes : **7 519 séances** de 80 à 300 places,
**378 202 billets** après nettoyage, soit 50 en moyenne par séance ; pic des avant-premières **C4 = 16 042 ventes le
11/02/2026**. Depuis le L6, chaque séance et ses billets vivent dans le fragment de leur site (Nancy, Metz, Reims).

**Contrainte imposée** (retenue par le groupe, aucune n'ayant été attribuée) : *les données personnelles d'un
spectateur ne doivent jamais quitter son site de rattachement.* Le contrôle de capacité ne doit donc s'appuyer que
sur des données non personnelles, lisibles hors du site.

## 2. Options envisagées

- **A.** Oracle, calcul à la volée : `SUM(nb_places)` des billets confirmés de la séance, à chaque vente.
- **B.** Oracle, compteur dénormalisé `SEANCE.places_confirmees`, maintenu par trigger, verrou `SELECT … FOR UPDATE`
  sur la séance et `CHECK (places_confirmees <= capacite)`.
- **C.** Oracle, vue matérialisée des places par séance, rafraîchie à chaque validation (`REFRESH FAST ON COMMIT`).
- **D.** Redis, un compteur par séance (`INCRBY` atomique), Oracle ne gardant que les billets.

## 3. Critères

| Critère | A · SUM à la volée | B · compteur sous verrou | C · vue matérialisée | D · compteur Redis |
|---|---|---|---|---|
| Cohérence | − (deux ventes simultanées voient la même somme sans verrou) | ++ (B attend, puis ORA-20010) | − (vente non validée invisible ; contrôle après coup) | − (deux systèmes à réconcilier, pas de transaction commune) |
| Disponibilité | + | + (panne d'un site : seules ses séances bloquées, L6 § 3) | + | − (un serveur de plus qui peut tomber) |
| Latence de lecture | − (2 350 blocs, 65 avec index) | ++ (3 blocs) | + (non mesuré) | ++ (mémoire, non mesuré) |
| Volumétrie | − (croît avec les billets) | ++ (une ligne par séance, 7 519) | + (une ligne par séance) | + |
| Coût | ++ (rien à ajouter) | + (un trigger, une colonne) | − (journaux de vue, rafraîchissement à chaque commit) | − (serveur et synchronisation) |
| Sécurité, contrainte | + (dans le site) | ++ (nombre anonyme, dans le site de la séance) | + | − (compteur central au siège si non répliqué par site) |

## 4. Mesures

- **Lecture des places d'une séance** (142 places, scripts 12 à 14, `GATHER_PLAN_STATISTICS`) : A sans index
  **2 350 Buffers**, A avec `IX_BILLET_SEANCE` **65**, B **3** (INDEX UNIQUE SCAN PK_SEANCE), soit −99,87 % et
  −95,38 % (captures A57, A61).
- **Concurrence** (deux sessions, SID 213 et 52, séance de capacité 2) : B attend sur `enq: TX - row lock
  contention`, puis reçoit **ORA-20010** après le COMMIT de A ; seule la commande de A est conservée (A48 à A51).
- **Vente distribuée** (L6, script 24) : le rejeu après la panne de Metz verrouille la séance à travers le lien
  et rejette 3 places demandées pour 2 libres (A108).
- **Cohérence** : 0 surcapacité et 0 écart entre compteur et somme des billets, sur la base centrale (A52, A111)
  et dans chaque fragment de site (L6).

## 5. Décision

Nous choisissons **B, le compteur dans la séance sous verrou**, parce qu'il est le seul à refuser la survente en
concurrence (mesuré) tout en lisant 3 blocs au lieu de 65 à 2 350, et qu'il ne contient aucune donnée personnelle.

## 6. Conséquences et risques

- **Facile** : lire les places restantes (une ligne) ; afficher les séances de tous les sites au siège par les vues
  globales, puisque le compteur est anonyme.
- **Difficile** : toutes les ventes d'une même séance passent l'une après l'autre (verrou de ligne).
- **Effet de la contrainte** : un billet pris dans un autre site que celui de rattachement (6,0 %, ADR-02) est écrit
  dans le site de la séance avec le seul identifiant du spectateur ; nom, email et téléphone restent dans le site
  de rattachement. D, s'il est retenu un jour, sera un Redis par site, pas un compteur central au siège.
- **Risque** : un chargement qui désactive les triggers laisse le compteur faux. Parade : contrôle
  « 0 écart » (script 19), puis recalcul de la colonne si un écart apparaît.
- **Risque** : interblocage dans l'opération groupée. Parade : séances verrouillées dans l'ordre de leur identifiant (`ORDER BY id_seance`, script 09).
- **Seuil de révision** : si un test de charge mesure une attente de verrou supérieure à 500 ms au 95e centile sur
  une séance, ou plus de 20 ventes par seconde sur une même séance, nous reprendrons l'option D (un Redis par site).
  Au pic mesuré (16 042 ventes en une journée, toutes séances confondues), on en est loin.

## 7. Volet RGPD

- **Données concernées** : le compteur est un nombre anonyme ; les billets portent l'identifiant du spectateur.
- **Minimisation** : chaque site ne voit que ses séances et ses billets (VPD, L5) ; le siège lit les compteurs et
  les totaux par les vues globales, sans identité ; email et téléphone sont masqués (L5).
- **Conservation** : données d'identité 3 ans après le dernier achat, puis anonymisation ; billets anonymisés
  10 ans (pièces comptables). Purge mensuelle prévue par une tâche `DBMS_SCHEDULER`, non mise en place.
- **Effacement** : la fiche est supprimée dans le site de rattachement ; dans chaque site, ses billets sont
  rattachés à un spectateur anonyme, ce qui ne change pas le compteur ; mêmes opérations dans le journal d'audit
  du L4, dans la copie MongoDB (ADR-02) et dans les exports ; les sauvegardes expirent à 30 jours.
- **Localisation** : chaque fragment est sur un serveur de son site (L6), dans l'Union européenne ; les liens entre
  sites et siège sont chiffrés (Oracle Native Network Encryption ou TLS), non configuré dans le kit.

## 8. Liens

L2 (C7, rejet des 20 séances), L4 (trigger `TRG_PLACES_CONFIRMEES`, package de vente groupée, test de concurrence),
L5 (mesures en blocs), L6 (fragments, panne et rejeu), ADR-02.
