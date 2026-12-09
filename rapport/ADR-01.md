# ADR-01 · Stocker les places confirmées dans la séance

**Statut** : 23/11/2026 — Proposé et décidé après le chargement


## Le problème

La base doit refuser la sur-réservation (RG10 : places confirmées ≤ capacité). Problème : les données contiennent déjà **20 séances en sur-réservation** — l'ancien système n'a pas contrôlé ça.

**Chiffres** :
- 7 519 séances de 80 à 300 places
- 378 708 billets = ~50 billets par séance en moyenne
- Pic : 16 042 ventes le 11/02/2026 (avant-premières)

## Solutions envisagées

| Option | Description | Avantages | Problèmes |
|--------|-------------|-----------|----------|
| **A** | Calculer à la volée (`SUM(nb_places)` depuis BILLET) | Pas de redondance | Lent au pic, risque de doublon |
| **B** | Colonne `SEANCE.places_confirmees` + trigger | Rapide, une ligne verrouillée, simple | Trigger obligatoire à chaque écriture |
| **C** | Vue matérialisée rafraîchie au commit | Pas mal | Deux ventes simultanées pas visibles |
| **D** | Compteur Redis | Ultra-rapide | Deux systèmes à réconcilier, sécurité |

## Décision : Option B

**Pourquoi** : verrouille une seule ligne (la séance), règle la concurrence et ne ralentit pas le pic.

**Ce qu'on fait** :
- Une colonne `places_confirmees` dans SEANCE
- Un trigger sur BILLET pour mettre à jour la colonne
- Un verrou `SELECT … FOR UPDATE` lors de chaque vente
- Contrainte CHECK : `places_confirmees <= capacite`

**Risques** :
- Si un chargement désactive les triggers, il faut recalculer la colonne après
- Au pic, tous les achats d'une même séance attendent le verrou

## Mesures (L4 et L5, 28–30/11/2026)

- **Lecture du nombre de places d'une séance** (séance de test, 142 places confirmées) :
  - option A, `SUM` sur BILLET sans index : **2 350 Buffers** ; avec l'index `IX_BILLET_SEANCE` (L5) : **65 Buffers** ;
  - option B, lecture du compteur `SEANCE.places_confirmees` : **3 Buffers**, avec ou sans index
    (−99,87 % face à A sans index, −95,38 % face à A indexée). Captures A57 (avant index) et A61 (après index).
- **Concurrence** (deux sessions SQL*Plus, SID 213 et 52) : la session B attend sur
  `enq: TX - row lock contention` ; après le COMMIT de A, B reçoit ORA-20010 et sa commande n'est pas conservée
  (captures A48 à A51).
- **Cohérence après nettoyage** : 378 202 billets, 2 169 commandes, 7 519 séances, 0 séance en surcapacité,
  0 écart entre le compteur et la somme des billets confirmés (capture A52).
- Le compteur est maintenu dans la même transaction que le billet par `TRG_PLACES_CONFIRMEES` (script 09).

**Non mesuré** : la latence au pic (A contre B) et la contention du verrou au pic. Aucun seuil de passage à Redis
n'est encore établi : [seuil à fixer].

## RGPD

- La colonne = nombre anonyme (pas de données perso)
- Supprimer/anonymiser les billets d'un spectateur met la colonne à jour automatiquement (trigger)
- Conservation : [À DÉFINIR, ex: billets 3 ans après la séance]
