// =====================================================================
// Projet Data Storage Systems · groupe 09 · Cinéma indépendant
// L7 · Neo4j · 1/2 : chargement du graphe de recommandation (site de Metz)
//
//   docker exec neo4j cypher-shell -f /donnees/groupe_09/L7_neo4j_1_charger.cypher
//
// Fichiers : export Oracle du script 26, copiés dans C:\bdd-kit\donnees\aeroports\
// groupe_09 (monté en /donnees dans le conteneur neo4j du kit).
// Modèle :
//   (:Spectateur {id})-[:A_VU {places}]->(:Seance {id, debut, places_libres})
//   (:Seance)-[:DANS]->(:Cinema {id, nom})   (:Seance)-[:DE_CATEGORIE]->(:Categorie {code})
// Rejouable : le graphe est vidé au début.
// =====================================================================

MATCH (n) CALL (n) { DETACH DELETE n } IN TRANSACTIONS OF 10000 ROWS;

CREATE CONSTRAINT seance_id IF NOT EXISTS FOR (s:Seance) REQUIRE s.id IS UNIQUE;
CREATE CONSTRAINT spectateur_id IF NOT EXISTS FOR (s:Spectateur) REQUIRE s.id IS UNIQUE;
CREATE CONSTRAINT cinema_id IF NOT EXISTS FOR (c:Cinema) REQUIRE c.id IS UNIQUE;
CREATE CONSTRAINT categorie_code IF NOT EXISTS FOR (c:Categorie) REQUIRE c.code IS UNIQUE;
CREATE INDEX seance_debut IF NOT EXISTS FOR (s:Seance) ON (s.debut);

UNWIND [{id: 2, nom: 'Nancy'}, {id: 3, nom: 'Metz'}, {id: 4, nom: 'Reims'}] AS c
MERGE (:Cinema {id: c.id, nom: c.nom});

LOAD CSV WITH HEADERS FROM 'file:///groupe_09/neo4j_seances.csv' AS l
MATCH (c:Cinema {id: toInteger(l.id_cinema)})
MERGE (cat:Categorie {code: l.categorie})
CREATE (s:Seance {id: toInteger(l.id_seance), debut: localdatetime(l.debut),
                  places_libres: toInteger(l.places_libres)})
CREATE (s)-[:DANS]->(c)
CREATE (s)-[:DE_CATEGORIE]->(cat);

LOAD CSV WITH HEADERS FROM 'file:///groupe_09/neo4j_spectateurs.csv' AS l
CREATE (:Spectateur {id: toInteger(l.id_spectateur)});

LOAD CSV WITH HEADERS FROM 'file:///groupe_09/neo4j_billets.csv' AS l
CALL (l) {
  MATCH (sp:Spectateur {id: toInteger(l.id_spectateur)})
  MATCH (s:Seance {id: toInteger(l.id_seance)})
  MERGE (sp)-[v:A_VU]->(s)
  ON CREATE SET v.places = toInteger(l.nb_places)
  ON MATCH SET v.places = v.places + toInteger(l.nb_places)
} IN TRANSACTIONS OF 20000 ROWS;

// Contrôle du chargement
MATCH (n) RETURN labels(n)[0] AS noeud, count(*) AS nombre ORDER BY noeud;
MATCH ()-[r]->() RETURN type(r) AS relation, count(*) AS nombre ORDER BY relation;
