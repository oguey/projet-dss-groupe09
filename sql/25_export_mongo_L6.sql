-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 25 · L6 · Export des billets vers MongoDB (collection shardée)
-- Connexion : CINE09 (cine09 / cine09), en SQL*Plus dans le conteneur :
--   docker exec -i oracle-bdd sqlplus -s cine09/cine09@//localhost:1521/FREEPDB1 \
--     @/scripts/groupe_09/25_export_mongo_L6.sql
-- Produit /tmp/billets_mongo.csv dans le conteneur (/scripts y est en lecture
-- seule : SP2-0606), à recopier vers le dossier données du kit MongoDB :
--   docker cp oracle-bdd:/tmp/billets_mongo.csv C:\bdd-kit\donnees\groupe_09\
--
-- Un document par billet, avec la séance recopiée (modèle orienté requêtes :
-- historique d'un spectateur, activité d'un site, sans jointure).
-- Aucune donnée personnelle : seul l'identifiant du spectateur est exporté,
-- avec son site de rattachement (clé des zones de l'ADR-02).
-- L'en-tête porte les types attendus par mongoimport --columnsHaveTypes.
-- =====================================================================

SET HEADING OFF FEEDBACK OFF PAGESIZE 0 LINESIZE 400 TRIMSPOOL ON TERMOUT OFF VERIFY OFF
SET MARKUP CSV ON QUOTE ON

SPOOL /tmp/billets_mongo.csv

SELECT '_id.int64()', 'id_cinema.int32()', 'id_spectateur.int64()', 'id_seance.int64()',
       'film.string()', 'categorie.string()', 'debut.date(2006-01-02 15:04:05)',
       'date_billet.date(2006-01-02 15:04:05)', 'nb_places.int32()', 'montant.double()',
       'statut.string()', 'id_commande.string()', 'site_rattachement.int32()'
FROM   dual;

SELECT b.id_billet, s.id_cinema, b.id_spectateur, b.id_seance,
       s.libelle, s.code_categorie,
       TO_CHAR(s.debut, 'YYYY-MM-DD HH24:MI:SS'),
       TO_CHAR(b.date_billet, 'YYYY-MM-DD HH24:MI:SS'),
       b.nb_places, TO_CHAR(b.montant, 'FM99999990.00', 'NLS_NUMERIC_CHARACTERS=''.,'''),
       b.statut, b.id_commande, sp.id_cinema
FROM   billet b JOIN seance s ON s.id_seance = b.id_seance
       JOIN spectateur sp ON sp.id_spectateur = b.id_spectateur
ORDER  BY b.id_billet;

SPOOL OFF
SET MARKUP CSV OFF
SET TERMOUT ON HEADING ON FEEDBACK ON

EXIT
