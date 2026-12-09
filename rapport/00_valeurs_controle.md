# Valeurs de contrôle C1 à C9 — Groupe 09

Tableau à placer en tête du rapport. Valeurs calculées sous Oracle (schéma CINE09, service FREEPDB1) sur les
tables de chargement brut `STG_*`, c'est-à-dire sur les CSV tels quels, avant tout nettoyage
(script `sql/02_controle_C1_C9.sql`, après `sql/01_staging.sql`).

Définitions appliquées (sujet) : une opération (billet) est **valide** si sa séance existe, si son montant est
≥ 0 et si sa date est ≤ au début de la séance ; le site d'un billet est celui de sa séance ; deux fiches
spectateur désignent la même personne si leurs e-mails sont identiques après mise en minuscules et suppression
des espaces ; une fiche sans e-mail compte pour une personne.

| Valeur | Ce qu'elle mesure | Résultat | Annexe |
|---|---|---|---|
| **C1** | nombre de personnes distinctes | **20 732** (pour 20 820 fiches) | A1 |
| **C2** | opérations non valides, par motif | **480** : 301 séance inexistante · 77 montant négatif · 102 date après le début | A2 |
| **C3** | opérations valides confirmées | **348 539** | A3 |
| **C4** | jour où le plus d'opérations valides ont été passées | **11/02/2026 : 16 042 opérations** | A4 |
| **C5** | chiffre d'affaires de chaque site (valides confirmées) | **Nancy 1 593 780 € · Metz 3 376 836 € · Reims 2 341 345 €** (total 7 311 961 €) | A5 |
| **C6** | personnes ayant des opérations valides sur au moins deux sites | **12 469** | A6 |
| **C7** | séances en sur-réservation | **20** | A7 |
| **C8** | opérations groupées dont les opérations valides engagent au moins deux sites | **1 522** | A8 |
| **C9** | places confirmées par catégorie de séance | **avant-première 169 497 · ciné-club 173 336 · jeune public 175 205 · VF 170 508 · VO 170 063** | A9 |

## Points de méthode

- **Motif unique par billet (C2)** : un billet qui cumule plusieurs défauts n'est compté qu'une fois, dans
  l'ordre séance inexistante, puis montant négatif, puis date après le début (`CASE` de la vue
  `v_billets_qualifies`). Le total 480 est donc un nombre de billets, pas un nombre de défauts.
- **Achat exactement au début de la séance** : considéré comme valide (« antérieure ou égale »).
- **C4** compte toutes les opérations valides du jour, quel que soit leur statut (confirmées et annulées).
- **C5, C7, C9** ne retiennent que les billets valides au statut `CONFIRMEE`.
- **C6** regroupe les fiches par personne (même clé qu'en C1) avant de compter les sites.

## Vérification indépendante

Les neuf valeurs ont été recalculées hors d'Oracle, par un script Python lisant directement les quatre CSV avec
les mêmes définitions : les résultats sont identiques à ceux des captures A1 à A9 (vérification du 09/12/2026).

## Écarts attendus avec la base nettoyée

Les valeurs C1 à C9 portent sur les fichiers ; les requêtes métier (L2) portent sur la base nettoyée. D'où, par
exemple, R8 = 1 521 commandes multi-sites contre C8 = 1 522 (un billet rejeté retire son second site à une
commande), et 0 séance en sur-réservation dans la base contre C7 = 20 dans les fichiers (25 billets rejetés,
voir `L2_chargement_requetes.md`).
