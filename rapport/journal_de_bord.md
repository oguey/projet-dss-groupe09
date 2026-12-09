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
