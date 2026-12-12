# Déclaration d'usage de l'IA — Groupe 09

| Outil | Pour quoi faire | Ce que nous avons gardé | Ce que nous avons corrigé ou vérifié |
|---|---|---|---|
| ChatGPT (OpenAI) | aide à l'écriture des scripts SQL et PL/SQL du L4 et du L5, commandes Docker et Git, lecture des plans d'exécution | les scripts, une fois exécutés et testés dans Oracle | erreurs d'exécution corrigées (cas 2) ; seuls les résultats observés dans SQL*Plus sont rapportés |
| Claude (Anthropic) | aide à l'écriture des scripts (chargement, contrôles C1 à C9, distribution, MongoDB, Neo4j, Elasticsearch, tests individuels des comptes L5 en 19b et 19c), aide à la mise en forme des rapports et des ADR | les scripts après exécution ; les textes après relecture | valeurs C1 à C9 recalculées indépendamment sur les CSV ; chaque chiffre des rapports relevé dans une sortie d'exécution ou une capture |

Les choix de conception (modèle, traitement des défauts, contrainte de localisation, clé de sharding, moteurs
NoSQL) ont été discutés et validés par le groupe. Aucun résultat n'est présenté sans avoir été exécuté ; ce qui
n'a pas été testé est signalé comme tel dans les rapports.

## Cas où l'IA s'est trompée, et comment nous l'avons détecté

1. **Analyse des données** : l'IA a annoncé un billet en double « 378260 » ; le bon identifiant est 377260.
   Détecté en relisant la sortie du script d'analyse.
2. **Tests de sécurité (L5)** : les premiers tests de la VPD ont été lancés sous SYS, qui n'y est pas soumis et
   ne prouve donc rien. Détecté par `SHOW USER` ; seuls les résultats obtenus avec le compte de Nancy sont
   retenus.
3. **Mesures MongoDB (L6)** : la première série comptait plus de documents lus (553 811) que de billets
   (378 202). Détecté par cette incohérence : des documents orphelins restaient après les migrations de
   chunks. Mesures refaites après leur suppression.
4. **Elasticsearch (L7)** : la recherche « avant premiere a metz » ne trouvait aucune séance, l'IA ayant mal
   ordonné les filtres de l'analyseur. Détecté par le résultat nul, puis avec `_analyze` ; ordre corrigé.
