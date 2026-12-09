# Déclaration d'usage de l'IA — Groupe 09

| Outil | Pour quoi faire | Ce qui a été gardé | Ce qui a été corrigé |
|---|---|---|---|
| Claude (Anthropic) | analyse des défauts des CSV ; rédaction des scripts 00 à 02 ; requêtes C1 à C9 | requêtes C1 à C9, vérifiées par un calcul indépendant puis sous Oracle | cas 1 à 3 ci-dessous |
| ChatGPT (OpenAI) | conception et rédaction des scripts SQL et PL/SQL du L4 et du L5 ; commandes Docker et Git ; lecture des plans d'exécution ; documentation L4/L5 | scripts 07 à 20 après exécution dans Oracle ; les mesures et résultats rapportés sont ceux observés dans SQL*Plus, aucun n'est inventé | cas 4 à 8 ci-dessous |
| Claude (Anthropic) | mise en forme du rapport : tableau C1 à C9, ordre d'exécution du README, fusion des notes L4/L5 dans le journal et ADR-01 | tableau C1 à C9, après recalcul indépendant des neuf valeurs sur les CSV (identiques aux captures A1 à A9) | relecture des messages d'erreur reportés dans le journal par rapport aux scripts |

Les résultats non observés (scripts 19 et 20 non encore exécutés, profils autres que Nancy non testés) ne sont
pas présentés comme validés.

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
