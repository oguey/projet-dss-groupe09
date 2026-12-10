-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 26 · L7 · Export vers Neo4j (recommandation de séances)
-- Connexion : CINE09 (cine09 / cine09), en SQL*Plus dans le conteneur :
--   docker exec -i oracle-bdd sqlplus -s cine09/cine09@//localhost:1521/FREEPDB1 \
--     @/scripts/groupe_09/26_export_neo4j_L7.sql
-- Produit trois CSV dans /tmp du conteneur, à recopier vers le dossier monté
-- en /donnees dans le conteneur neo4j (kit : C:\bdd-kit\donnees\aeroports) :
--   docker cp oracle-bdd:/tmp/neo4j_seances.csv     C:\bdd-kit\donnees\aeroports\groupe_09\
--   docker cp oracle-bdd:/tmp/neo4j_spectateurs.csv C:\bdd-kit\donnees\aeroports\groupe_09\
--   docker cp oracle-bdd:/tmp/neo4j_billets.csv     C:\bdd-kit\donnees\aeroports\groupe_09\
--
-- Contrainte retenue (ADR-01, ADR-02) : les données personnelles d'un spectateur
-- ne quittent pas son site de rattachement. Le graphe est donc celui d'UN site,
-- Metz (id 3), le plus gros : spectateurs rattachés à Metz (identifiant seul,
-- sans nom ni coordonnées) et leurs billets confirmés. Les séances, données non
-- personnelles, sont exportées pour les trois sites.
-- =====================================================================

SET HEADING OFF FEEDBACK OFF PAGESIZE 0 LINESIZE 300 TRIMSPOOL ON TERMOUT OFF VERIFY OFF
SET MARKUP CSV ON QUOTE OFF

-- Séances, avec les places encore libres (compteur de l'ADR-01)
SPOOL /tmp/neo4j_seances.csv
SELECT 'id_seance', 'categorie', 'id_cinema', 'debut', 'places_libres' FROM dual;
SELECT id_seance, code_categorie, id_cinema, TO_CHAR(debut, 'YYYY-MM-DD"T"HH24:MI:SS'),
       capacite - places_confirmees
FROM   seance ORDER BY id_seance;
SPOOL OFF

-- Spectateurs rattachés à Metz : identifiant seulement
SPOOL /tmp/neo4j_spectateurs.csv
SELECT 'id_spectateur' FROM dual;
SELECT id_spectateur FROM spectateur WHERE id_cinema = 3 ORDER BY id_spectateur;
SPOOL OFF

-- Leurs billets confirmés, toutes séances (y compris dans les autres sites)
SPOOL /tmp/neo4j_billets.csv
SELECT 'id_spectateur', 'id_seance', 'nb_places' FROM dual;
SELECT b.id_spectateur, b.id_seance, b.nb_places
FROM   billet b JOIN spectateur sp ON sp.id_spectateur = b.id_spectateur
WHERE  sp.id_cinema = 3 AND b.statut = 'CONFIRMEE'
ORDER  BY b.id_spectateur, b.id_seance;
SPOOL OFF

SET MARKUP CSV OFF
SET TERMOUT ON HEADING ON FEEDBACK ON
EXIT
