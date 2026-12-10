# Déclaration d'usage de l'IA — Groupe 09

| Outil | Pour quoi faire | Ce qui a été gardé | Ce qui a été corrigé |
|---|---|---|---|
| Claude (Anthropic) | analyse des défauts des CSV ; rédaction des scripts 00 à 02 ; requêtes C1 à C9 | requêtes C1 à C9, vérifiées par un calcul indépendant puis sous Oracle | cas 1 à 3 ci-dessous |
| ChatGPT (OpenAI) | conception et rédaction des scripts SQL et PL/SQL du L4 et du L5 ; commandes Docker et Git ; lecture des plans d'exécution ; documentation L4/L5 | scripts 07 à 20 après exécution dans Oracle ; les mesures et résultats rapportés sont ceux observés dans SQL*Plus, aucun n'est inventé | cas 4 à 8 ci-dessous |
| Claude (Anthropic) | mise en forme du rapport : tableau C1 à C9, ordre d'exécution du README, fusion des notes L4/L5 dans le journal et ADR-01 | tableau C1 à C9, après recalcul indépendant des neuf valeurs sur les CSV (identiques aux captures A1 à A9) | relecture des messages d'erreur reportés dans le journal par rapport aux scripts |
| Claude (Anthropic) | L6 : rédaction des scripts 21 à 25 et des scripts MongoDB `nosql/L6_*.js` ; exécution dans SQL Developer et SQL*Plus pour les captures A94 à A109, et des scripts 19 et 20 pour les captures A110 à A112 ; rédaction du rapport L6, de l'ADR-02 et de la mise au format de l'ADR-01 | scripts après exécution ; chaque chiffre du rapport L6 est relevé dans une sortie d'exécution (captures, `nosql/L6_resultats_mesures.txt`, `nosql/L6_resultats_zones.txt`) | cas 9 à 14 ci-dessous |
| Claude (Anthropic) | L7 : choix des deux besoins et des moteurs, scripts 26 à 29 et `nosql/L7_*`, exécution, captures A113 à A120, rapport L7 | résultats identiques entre chaque moteur et sa version SQL, vérifiés avant d'écrire le rapport ; chiffres relevés dans les sorties | cas 15 ci-dessous |
| Claude (Anthropic) | rapport final : synthèse des rapports L1 à L7 en tableaux, assemblage avec les ADR et les annexes (scripts `rapport/construire_rapport.*`) | chiffres repris des rapports de livrables, eux-mêmes relevés dans les sorties d'exécution | à relire par le groupe avant le dépôt |

Les résultats non observés (profils autres que Nancy non testés individuellement) ne sont pas présentés comme
validés. Les scripts 19 et 20 ont été exécutés le 09/12/2026 lors de la relance complète sur un kit neuf ; leurs
résultats figurent dans le rapport L5.

## Cas où l'IA s'est trompée, et comment nous l'avons détecté

Les cas 4 à 8 sont repris de la note de travail L4/L5 (erreurs rencontrées pendant le travail assisté par
ChatGPT).

1. **Script 00** : l'IA avait placé `ALTER SESSION SET CONTAINER = FREEPDB1` en tête du script.
   Détecté à l'exécution : SQL Developer a réinitialisé la session (« La base de données a été
   réinitialisée ») et le script s'est arrêté. Corrigé en supprimant la ligne.
2. **Script 00** : l'IA donnait les droits sur DBMS_RLS et DBMS_REDACT depuis SYSTEM.
   Détecté par l'erreur `ORA-01031: privilèges insuffisants`. Corrigé : script 00b exécuté en SYS.
3. **Analyse des données** : l'IA a annoncé un billet en double « 378260 » ; le bon identifiant est
   377260 (avec 377261). Détecté en relisant la sortie du script d'analyse.
4. **Script 13** : la première version n'était pas rejouable (`ORA-00955` à la seconde exécution, index déjà
   existant). Corrigé par un contrôle d'existence des index avant création.
5. **Script 18** : l'IA passait le paramètre `expression` à `DBMS_REDACT.ALTER_POLICY` avec l'action
   `ADD_COLUMN` (`ORA-28095`). Corrigé en supprimant ce paramètre.
6. **Script 18** : le contrôle du type de masquage attendait `FULL` au lieu de `FULL REDACTION` (`ORA-20185`,
   levée par notre propre contrôle). Détecté en interrogeant `REDACTION_COLUMNS` et `REDACTION_POLICIES`.
7. **Tests de sécurité** : les premiers tests ont été lancés sous SYS, qui n'est pas soumis à la VPD et
   ne prouve rien. Détecté par `SHOW USER` ; seuls les résultats obtenus sous le compte Nancy sont retenus.
8. **Retrait de droit** : un `REVOKE` a été tenté depuis le compte Nancy (`ORA-01749`). Corrigé : retrait
   fait par SYS.
9. **Script 22** : la première version copiait SPECTATEUR par `INSERT … SELECT`, refusé à cause du masquage du
   L5 (`ORA-28081`). Corrigé par une lecture en tableaux PL/SQL (BULK COLLECT, puis FORALL).
10. **Script 23** : `SELECT USER FROM dual@lk_nancy` devait prouver le compte du lien ; il renvoyait
    `CINE09_SIEGE`, car USER est évalué localement. Détecté en lisant le résultat ; remplacé par
    `user_users@lk_nancy`.
11. **Script 24** : SQLERRM utilisé dans un UPDATE (`ORA-00904`, il n'existe qu'en PL/SQL) ; un commentaire après
    le `;` empêchait le dernier SELECT de s'exécuter en SQL*Plus. Détectés à l'exécution.
12. **Script 24 dans SQL Developer** : la fermeture du lien échouait (`ORA-02080`) parce que d'autres feuilles
    de la même session gardaient des curseurs sur ce lien. Corrigé en relançant dans une session neuve.
13. **Mesures MongoDB** : la première série comptait plus de documents lus (553 811) que de billets (orphelins
    laissés par les migrations, absence d'index secondaires). Détecté par cette incohérence ; mesures refaites
    après suppression des orphelins et avec les mêmes index sur les quatre collections.
14. **ADR-02, première version** : rédigée sans lire le guide des ADR, elle ne suivait pas le modèle imposé (pas de
    tableau des critères, pas de contrainte imposée, RGPD incomplet), et la clé choisie violait la contrainte
    retenue ensuite. Détecté en relisant le guide ; ADR réécrit au format, avec une mesure supplémentaire
    (`nosql/L6_3_zones.js`).
15. **Elasticsearch** : la première requête (« avant premiere a metz ») ne trouvait aucune séance. L'IA avait
    supposé « a » mot vide et placé le filtre des mots vides après le retrait des accents. Détecté par le
    résultat nul, puis par `_analyze` ; ordre des filtres corrigé et saisie revue.

