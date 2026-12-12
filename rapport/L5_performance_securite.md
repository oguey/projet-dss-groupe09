# L5 — Performance et sécurité

Projet Data Storage Systems — Groupe 09 — Cinéma indépendant multi-sites. Oracle AI Database 26ai Free, Docker, FREEPDB1, CINE09. Mesures et tests réalisés les 28–30 novembre 2026.

## 1. Performance

Les statistiques Oracle ont été calculées avec DBMS_STATS.GATHER_SCHEMA_STATS. Volumes observés : BILLET 378 202 lignes / 2 386 blocs, SEANCE 7 519 / 65, SPECTATEUR 20 732 / 244, COMMANDE 2 169 / 13, CINEMA 4 / 5. Les lectures logiques (Buffers) sont mesurées avec GATHER_PLAN_STATISTICS et DBMS_XPLAN.DISPLAY_CURSOR. Les blocs de statistiques de table ne sont pas assimilés aux Buffers d'une requête.

| Requête | Avant | Après | Réduction des lectures | Plan après |
|---|---:|---:|---:|---|
| Q1 Historique spectateur | 2350 | 4 | 99,83 % | INDEX RANGE SCAN IX_BILLET_SPECTATEUR |
| Q2 Places confirmées par SUM | 2350 | 65 | 97,23 % | INDEX RANGE SCAN IX_BILLET_SEANCE |
| R4 Division relationnelle par comptage | 2431 | 1641 | 32,50 % | INDEX FAST FULL SCAN IX_BILLET_SPECTATEUR |
| Q3 Compteur dénormalisé, comparé à Q2 sans index | 2350 | 3 | 99,87 % | INDEX UNIQUE SCAN PK_SEANCE |
| CA mensuel 2025, vue matérialisée | 2423 | 2 | 99,92 % | MAT_VIEW ACCESS FULL |

Q1 et Q2 utilisaient TABLE ACCESS FULL sur BILLET avant optimisation. Q1 retourne 17 billets ; Q2 et Q3 donnent 142 places confirmées. Q3 seule utilise 3 Buffers avant comme après indexation. Face à Q2 indexée, elle réduit les lectures de 95,38 %. Les gains ne sont pas des gains de latence garantis. Les index ajoutés sont IX_BILLET_SPECTATEUR (id_spectateur, statut, id_seance), IX_BILLET_SEANCE (id_seance), IX_SEANCE_CINEMA (id_cinema). Ils consomment de l'espace et impliquent un coût de maintenance à l'écriture.

R4 retourne 3 459 spectateurs dans les deux cas. La version sans nouveaux index a été reconstituée via NO_INDEX ; les Buffers 2431 et 1641 sont ceux de l'agrégation finale visible sur les captures (ligne racine coupée). Le double NOT EXISTS original a fait l'objet d'un plan estimé et n'a pas été réexécuté pour éviter un blocage. Cette comparaison mesure donc l'effet de l'indexation sur la version par comptage.

## 2. Vue matérialisée

MV_CA_MENSUEL_SITE : agrégation des billets confirmés par site et mois de début de séance. BUILD IMMEDIATE, REFRESH COMPLETE ON DEMAND. État observé FRESH, 72 lignes stockées dont 36 pour 2025, 0 écart avec le calcul direct. R6 est reconstituée par regroupement trimestriel et cumul analytique.

| Site | CA cumulé 2025 |
|---|---:|
| Nancy | 784 763 € |
| Metz | 1 733 784 € |
| Reims | 1 180 356 € |
| Total | 3 698 903 € |

Le rafraîchissement doit être déclenché après les changements métier lorsque la fraîcheur du reporting est requise ; le coût du rafraîchissement n'a pas été mesuré. La vue ne sert pas au contrôle transactionnel des capacités. Son accès est réservé au rôle direction.

## 3. Sécurité

Quatre rôles : CINE09_R_DIRECTION, CINE09_R_RESP_SITE, CINE09_R_GUICHET, CINE09_R_AUDITEUR. Six comptes : CINE09_DIRECTION, CINE09_RESP_NANCY, CINE09_RESP_METZ, CINE09_RESP_REIMS, CINE09_GUICHET_NANCY, CINE09_AUDITEUR.

| Profil | Droits configurés |
|---|---|
| Direction | SELECT sur CINEMA, SEANCE, BILLET, MV_CA_MENSUEL_SITE |
| Responsable site | SELECT sur CINEMA, SEANCE, BILLET ; filtrage VPD |
| Guichet Nancy | SELECT sur CINEMA, SEANCE ; filtrage VPD |
| Auditeur | SELECT sur JOURNAL_AUDIT |

La fonction CINE09.FN_VPD_SITE_L5 utilise SESSION_USER et renvoie un prédicat lié au site : Nancy 2, Metz 3, Reims 4 ; accès global pour CINE09 et direction ; refus par défaut. Les quatre politiques actives couvrent CINEMA, SEANCE, BILLET et SPECTATEUR en SELECT. Les comptes métier n'ont pas de droits DML directs accordés par les scripts L5. Les ventes via package restent réservées au propriétaire en attendant une interface locale sécurisée.

REDACT_CONTACT_L5 : FULL REDACTION sur SPECTATEUR.EMAIL et TELEPHONE, active, expression SESSION_USER différent de CINE09 (les comptes privilégiés Oracle peuvent être exemptés). Le masquage de sortie ne garantit pas la confidentialité contre toutes les inférences SQL. Aucun droit permanent de lecture de SPECTATEUR n'est accordé au responsable dans cette version ; le droit temporaire du test a été retiré avec succès.

## 4. Tests de sécurité réellement exécutés

| Test avec CINE09_RESP_NANCY | Résultat observé |
|---|---|
| SHOW USER | CINE09_RESP_NANCY |
| CINEMA | Nancy uniquement |
| SEANCE | 1621 |
| BILLET | 81956 |
| SPECTATEUR (GRANT temporaire) | 4637 |
| Séances / billets hors Nancy | 0 / 0 |
| UPDATE SEANCE | Refus ORA-41900 |
| SELECT JOURNAL_AUDIT | Refus ORA-00942 |
| Spectateur 3 (coordonnées renseignées vérifiées en SYS sans les afficher) | EMAIL et TELEPHONE masqués |
| REVOKE du droit temporaire en SYS | Revoke succeeded |

Les tests avec SYS ne constituent pas une preuve de VPD ou de masquage, car ce compte est privilégié.

Les six comptes ont ensuite été testés individuellement par le script 19b (12/12/2026, schéma reconstruit par les
scripts 00 à 05, 07 à 09, 13, 15 à 20 ; sortie complète dans `L5_sortie_19b.txt`). Les comptes n'ayant pas de mot
de passe, la connexion se fait par proxy à travers CINE09 : SESSION_USER est le compte testé, donc la VPD et le
masquage s'appliquent. Le droit de proxy et le déverrouillage sont retirés en fin de script.

| Compte | CINEMA | SEANCE | BILLET | MV CA | JOURNAL_AUDIT | Hors site | Écritures | Bilan |
|---|---|---|---|---|---|---|---|---|
| DIRECTION | 4 | 7 519 | 378 202 | 72 | refus | — | refus | 10 OK |
| RESP_NANCY | 1 | 1 621 | 81 956 | refus | refus | 0 / 0 | refus | 12 OK |
| RESP_METZ | 1 | 3 467 | 174 439 | refus | refus | 0 / 0 | refus | 12 OK |
| RESP_REIMS | 1 | 2 431 | 121 807 | refus | refus | 0 / 0 | refus | 12 OK |
| GUICHET_NANCY | 1 | 1 621 | refus | refus | refus | 0 / refus | refus | 12 OK |
| AUDITEUR | refus | refus | refus | refus | 0 (= SYS) | — | refus | 10 OK |

Les comptes attendus sont calculés en SYS avant les tests. SPECTATEUR est refusé à tous les comptes (ORA-00942) : la
lecture de Nancy après le REVOKE est donc rejouée. Écritures testées : UPDATE SEANCE, DELETE BILLET, UPDATE
JOURNAL_AUDIT (ORA-41900 ou ORA-00942) ; PKG_VENTE_GROUPEE n'est visible d'aucun compte. Après le script : six
comptes LOCKED, 0 droit de proxy restant. L'audit unifié a tracé chaque accès avec DBPROXY_USERNAME = CINE09
(lectures de BILLET autorisées : code 0, refus : code 2004). Le journal L4 étant vide sur ce schéma reconstruit,
la lecture de l'auditeur est prouvée par l'accès, pas par un volume. Le journal applicatif L4 est déjà testé ; le script 20 ajoute l'audit unifié Oracle.

Les scripts 19 et 20 ont été exécutés le 09/12/2026, lors de la relance complète de tous les scripts sur un kit neuf (SQL*Plus, SYS dans FREEPDB1) :

| Contrôle | Résultat observé | Capture |
|---|---|---|
| Script 19 : six comptes de test | LOCKED, authentification NONE | A110 |
| Script 19 : droit temporaire de Nancy sur SPECTATEUR | 0 | A110 |
| Script 19 : politiques VPD sur BILLET, CINEMA, SEANCE, SPECTATEUR | 4, actives en SELECT | A110 |
| Script 19 : colonnes masquées | EMAIL et TELEPHONE, FULL REDACTION | A111 |
| Script 19 : intégrité | 378 202 billets, 2 169 commandes, 7 519 séances ; 0 surcapacité ; 0 écart de compteur | A111 |
| Script 20 : politique d'audit unifié | `CINE09_AUDIT_L5` activée pour tous les utilisateurs, succès et échecs | A112 |
| Script 20 : trace | `SYS`, `SELECT` sur `BILLET`, code retour 0 | A112 |

Les captures A110 à A112 ont été prises dans SQL Developer (connexion SYS en SYSDBA sur FREEPDB1), lors d'une nouvelle exécution des deux scripts. La trace d'audit contient aussi les lectures antérieures de CINE09 sur BILLET et SPECTATEUR, enregistrées par la même politique.

## 5. Scripts et reproduction

- 12–15 : mesures avant/après, index, R4, vue matérialisée (CINE09).
- 16–18 : comptes/rôles, VPD, masquage (SYS dans FREEPDB1).
- 19 : verrouillage du compte Nancy et contrôles finaux (SYS dans FREEPDB1 ; fermer Nancy auparavant).
- 20 : audit unifié et test de lecture SYS (SYS dans FREEPDB1).
- 19b (avec 19c) : tests des six comptes par proxy (SYS dans SQL*Plus, dans le conteneur).
- Les scripts d'administration sont réservés à l'environnement pédagogique. Ne jamais versionner de mots de passe ni de coordonnées non masquées. Les DDL Oracle peuvent valider implicitement les transactions : ne pas exécuter les scripts dans une session de travail non validée.

## 6. Limites et conclusion

Les trois requêtes mesurées, la vue matérialisée, le filtrage par site et le masquage ont été démontrés sur le volume réel chargé. L'audit unifié a été vérifié par le script 20 (section 4). Les six profils ont été testés individuellement (script 19b). Restent à vérifier : accès de vente local sécurisé et conformité à l'intégralité de l'énoncé du professeur, non disponible dans ce bilan. Les résultats rapportés proviennent des captures réelles de SQL*Plus ; les choix non testés sont identifiés comme tels.
