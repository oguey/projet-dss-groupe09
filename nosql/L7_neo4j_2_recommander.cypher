// =====================================================================
// Projet Data Storage Systems · groupe 09 · Cinéma indépendant
// L7 · Neo4j · 2/2 : « des séances à venir pour vous »
//
//   docker exec neo4j cypher-shell -f /donnees/groupe_09/L7_neo4j_2_recommander.cypher
//
// Besoin : sur l'espace client, proposer à un spectateur des séances à venir
// (encore des places libres) choisies par les spectateurs qui ont fréquenté les
// mêmes séances que lui (filtrage collaboratif).
//   1. les 50 spectateurs les plus proches : le plus de séances passées en commun ;
//   2. les séances à venir qu'ils ont réservées, que lui n'a pas réservées ;
//   3. score = somme des séances en commun des proches qui les ont choisies.
// Même requête en SQL : sql/27_recommandation_sql_L7.sql (comparaison mesurée).
// =====================================================================

:param spect => 1195;
:param ref => localdatetime('2026-12-10T00:00:00');

// Profil du spectateur : séances passées par catégorie
MATCH (s:Spectateur {id: $spect})-[:A_VU]->(v:Seance)-[:DE_CATEGORIE]->(c:Categorie)
WHERE v.debut < $ref
RETURN c.code AS categorie, count(*) AS seances_passees ORDER BY seances_passees DESC;

// Recommandation, avec le plan exécuté et les accès (db hits)
PROFILE
MATCH (s:Spectateur {id: $spect})-[:A_VU]->(vue:Seance)<-[:A_VU]-(proche:Spectateur)
WHERE vue.debut < $ref
WITH s, proche, count(vue) AS communes
ORDER BY communes DESC, proche.id LIMIT 50
MATCH (proche)-[:A_VU]->(rec:Seance)-[:DANS]->(ci:Cinema)
WHERE rec.debut >= $ref AND rec.places_libres > 0 AND NOT (s)-[:A_VU]->(rec)
MATCH (rec)-[:DE_CATEGORIE]->(cat:Categorie)
RETURN rec.id AS seance, cat.code AS categorie, ci.nom AS cinema, rec.debut AS debut,
       rec.places_libres AS libres, count(proche) AS proches, sum(communes) AS score
ORDER BY score DESC, seance LIMIT 10;
