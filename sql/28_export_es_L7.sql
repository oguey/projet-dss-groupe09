-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 28 · L7 · Export des séances vers Elasticsearch (recherche du site web)
-- Connexion : CINE09 (cine09 / cine09), en SQL*Plus dans le conteneur, en UTF-8 :
--   docker exec -i -e NLS_LANG=AMERICAN_AMERICA.AL32UTF8 oracle-bdd sqlplus -s \
--     cine09/cine09@//localhost:1521/FREEPDB1 @/scripts/groupe_09/28_export_es_L7.sql
-- Produit /tmp/seances_es.ndjson (format _bulk : une ligne d'action, une ligne
-- de document), à recopier puis à envoyer à Elasticsearch :
--   docker cp oracle-bdd:/tmp/seances_es.ndjson C:\bdd-kit\donnees\films\groupe_09\
--
-- Un document par séance : titre, catégorie, cinéma, ville, début, durée, prix,
-- places libres (compteur de l'ADR-01). Aucune donnée personnelle.
-- =====================================================================

SET HEADING OFF FEEDBACK OFF PAGESIZE 0 LINESIZE 1000 TRIMSPOOL ON TERMOUT OFF VERIFY OFF RECSEP OFF

SPOOL /tmp/seances_es.ndjson
SELECT JSON_OBJECT('index' VALUE JSON_OBJECT('_id' VALUE TO_CHAR(s.id_seance)))
       || CHR(10) ||
       JSON_OBJECT('id_seance'     VALUE s.id_seance,
                   'titre'         VALUE s.libelle,
                   'categorie'     VALUE cat.libelle,
                   'code_categorie' VALUE s.code_categorie,
                   'cinema'        VALUE c.nom,
                   'ville'         VALUE c.ville,
                   'debut'         VALUE TO_CHAR(s.debut, 'YYYY-MM-DD"T"HH24:MI:SS'),
                   'duree_minutes' VALUE s.duree_minutes,
                   'prix'          VALUE s.prix_unitaire,
                   'capacite'      VALUE s.capacite,
                   'places_libres' VALUE s.capacite - s.places_confirmees)
FROM   seance s
JOIN   categorie cat ON cat.code_categorie = s.code_categorie
JOIN   cinema c      ON c.id_cinema = s.id_cinema
ORDER  BY s.id_seance;
SPOOL OFF

SET TERMOUT ON HEADING ON FEEDBACK ON
EXIT
