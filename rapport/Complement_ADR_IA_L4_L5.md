# Complément aux documents communs — L4 et L5

À intégrer dans ADR-01.md, journal_de_bord.md et declaration_IA.md sans écraser les contributions existantes du groupe.

## ADR-01 : mesures et décision

Le calcul SUM sur BILLET a donné 142 places pour la séance de test, avec 2350 Buffers sans index L5 et 65 après indexation. La lecture du compteur SEANCE donne également 142 places avec 3 Buffers dans les deux cas : réduction de 99,87 % par rapport au calcul initial et de 95,38 % par rapport au calcul indexé. Le compteur est maintenu transactionnellement par TRG_PLACES_CONFIRMEES. Deux sessions distinctes 213 et 52 ont démontré une attente sur verrou (`enq: TX - row lock contention`) ; après COMMIT du client A, le client B reçoit ORA-20010 et sa commande n'est pas conservée. Après nettoyage : 378202 billets, 2169 commandes, 7519 séances, zéro surcapacité et zéro écart de compteur. La latence au pic n'a pas été mesurée ; aucun seuil Redis n'est établi.

## Journal de bord

- 28/11/2026 : environnement Oracle restauré, chargement du modèle ; triggers RG2/RG8, audit transactionnel, package de vente groupée, contrôle des capacités, tests fonctionnels et concurrence. Branche volet-3-fiabilite poussée et PR ouverte. Les traces d'audit observées après les tests de concurrence comprennent 6 INSERT et 6 DELETE sur les séances fictives ; ce nombre cumule plusieurs essais. Les traces transactionnelles annulées disparaissent avec le ROLLBACK.
- 28–29/11/2026 : mesures avant/après indexation, R4 par comptage, vue matérialisée CA ; zéro écart.
- 29–30/11/2026 : rôles et comptes, quatre politiques VPD, Data Redaction. Tests avec le responsable Nancy, masquage des contacts et retrait du SELECT temporaire. Les autres profils restent à tester individuellement.

## Déclaration d'usage de l'IA

ChatGPT (OpenAI) a assisté la conception, la rédaction des scripts PL/SQL et SQL, les commandes Docker/Git, l'analyse des plans et la documentation L4/L5. Les scripts exécutés et les résultats affichés ont été vérifiés dans Oracle par l'étudiante. Les mesures ne sont pas inventées. Les scripts finaux 19/20 sont proposés et nécessitent une validation locale.

Erreurs et corrections :
- ORA-00955 : script 13 initial non rejouable, correction par contrôle d'existence des index.
- ORA-28095 : paramètre expression incompatible avec DBMS_REDACT.ADD_COLUMN ; suppression de ce paramètre dans ALTER_POLICY.
- ORA-20185 : contrôle du type de masquage erroné (`FULL` au lieu de `FULL REDACTION`) ; correction après interrogation des vues REDACTION_COLUMNS et REDACTION_POLICIES.
- Confusion entre PowerShell, SQL*Plus SYS et compte Nancy : identification via SHOW USER et SHOW CON_NAME, séparation des sessions. Les premiers tests sous SYS ont été écartés au profit des résultats réellement obtenus sous Nancy.
- ORA-01749 : tentative de REVOKE depuis le compte Nancy ; retrait effectué correctement par SYS.

Les limites restantes sont listées dans le rapport L5 ; les résultats non observés ne sont pas présentés comme validés.
