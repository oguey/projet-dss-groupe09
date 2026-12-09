-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 23 · L6 · Liens entre bases et vues globales du siège
-- Connexion : CINE09_SIEGE (cine09_siege / cine09_siege), service FREEPDB1.
-- Prérequis : scripts 21 et 22.
-- Rejouable : supprime et recrée les liens et les vues.
--
-- Le siège (Paris) n'a aucune séance ni aucun billet : il les lit dans les
-- sites à travers trois liens de base de données (DB links). Dans le kit, les
-- quatre « bases » sont des schémas d'une même PDB : chaque lien ouvre pourtant
-- une vraie session distante, par le réseau (listener, port 1521), comme
-- entre deux serveurs.
--
-- Minimisation (RGPD) : la vue globale des spectateurs ne reprend aucune
-- donnée personnelle (ni nom, ni e-mail, ni téléphone) ; elles restent dans
-- le site de rattachement.
-- =====================================================================

SET SERVEROUTPUT ON

-- ------------------------------------------------------ 1. Les trois liens
BEGIN
  FOR l IN (SELECT db_link FROM user_db_links
            WHERE  db_link LIKE 'LK_NANCY%' OR db_link LIKE 'LK_METZ%' OR db_link LIKE 'LK_REIMS%') LOOP
    EXECUTE IMMEDIATE 'DROP DATABASE LINK ' || l.db_link;
  END LOOP;
END;
/

CREATE DATABASE LINK lk_nancy CONNECT TO cine09_nancy IDENTIFIED BY "cine09_nancy"
  USING '//localhost:1521/FREEPDB1';
CREATE DATABASE LINK lk_metz  CONNECT TO cine09_metz  IDENTIFIED BY "cine09_metz"
  USING '//localhost:1521/FREEPDB1';
CREATE DATABASE LINK lk_reims CONNECT TO cine09_reims IDENTIFIED BY "cine09_reims"
  USING '//localhost:1521/FREEPDB1';

-- Chaque lien ouvre bien une session sur le compte du site (capture A98).
-- USER_USERS est lue dans le site ; USER seul serait évalué au siège.
COLUMN lien      FORMAT A8
COLUMN compte    FORMAT A14
COLUMN cinema_du_site FORMAT A14
SELECT 'lk_nancy' AS lien, u AS compte, v AS cinema_du_site
FROM  (SELECT username AS u FROM user_users@lk_nancy),
      (SELECT ville AS v FROM cinema@lk_nancy WHERE id_cinema = 2)
UNION ALL
SELECT 'lk_metz', u, v
FROM  (SELECT username AS u FROM user_users@lk_metz),
      (SELECT ville AS v FROM cinema@lk_metz WHERE id_cinema = 3)
UNION ALL
SELECT 'lk_reims', u, v
FROM  (SELECT username AS u FROM user_users@lk_reims),
      (SELECT ville AS v FROM cinema@lk_reims WHERE id_cinema = 4);

-- -------------------------------------------------- 2. Les vues globales
-- Séances de tous les sites
CREATE OR REPLACE VIEW v_seance_globale AS
SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes,
       capacite, prix_unitaire, places_confirmees FROM seance@lk_nancy
UNION ALL
SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes,
       capacite, prix_unitaire, places_confirmees FROM seance@lk_metz
UNION ALL
SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes,
       capacite, prix_unitaire, places_confirmees FROM seance@lk_reims;

-- Billets de tous les sites ; id_cinema (site de l'opération) est ajouté :
-- il est connu sans jointure puisque chaque fragment correspond à un site.
CREATE OR REPLACE VIEW v_billet_global AS
SELECT 2 AS id_cinema, id_billet, id_spectateur, id_seance, id_commande, id_carte,
       date_billet, nb_places, montant, statut FROM billet@lk_nancy
UNION ALL
SELECT 3, id_billet, id_spectateur, id_seance, id_commande, id_carte,
       date_billet, nb_places, montant, statut FROM billet@lk_metz
UNION ALL
SELECT 4, id_billet, id_spectateur, id_seance, id_commande, id_carte,
       date_billet, nb_places, montant, statut FROM billet@lk_reims;

-- Spectateurs de tous les sites, sans donnée personnelle (minimisation)
CREATE OR REPLACE VIEW v_spectateur_global AS
SELECT id_spectateur, id_cinema, date_inscription FROM spectateur@lk_nancy
UNION ALL
SELECT id_spectateur, id_cinema, date_inscription FROM spectateur@lk_metz
UNION ALL
SELECT id_spectateur, id_cinema, date_inscription FROM spectateur@lk_reims;

-- ======================================================= 3. Contrôles
-- 3.1 La vue globale redonne les volumes de la base centrale (capture A99)
--     attendu : 20 732 spectateurs, 7 519 séances, 378 202 billets
SELECT (SELECT COUNT(*) FROM v_spectateur_global) AS spectateurs,
       (SELECT COUNT(*) FROM v_seance_globale)    AS seances,
       (SELECT COUNT(*) FROM v_billet_global)     AS billets
FROM dual;

-- 3.2 Chiffre d'affaires par site, à travers les liens (capture A100)
--     attendu (base centrale nettoyée) : Nancy 1 593 624 · Metz 3 376 484 · Reims 2 341 185
--     (C5, calculée sur les fichiers, est un peu plus élevée : billets rejetés au chargement)
COLUMN ville FORMAT A8
SELECT c.ville, COUNT(*) AS billets_confirmes, SUM(b.montant) AS chiffre_affaires
FROM   v_billet_global b
JOIN   cinema c ON c.id_cinema = b.id_cinema
WHERE  b.statut = 'CONFIRMEE'
GROUP  BY c.ville
ORDER  BY c.ville;

-- 3.3 Requête répartie : commandes groupées (table du siège) dont les billets
--     engagent au moins deux sites (billets lus dans les sites).
--     Attendu : 1 521, comme la requête R8 sur la base centrale (capture A101)
SELECT COUNT(*) AS commandes_multisites,
       ROUND(AVG(nb_billets), 2) AS billets_par_commande
FROM  (SELECT b.id_commande, COUNT(*) AS nb_billets
       FROM   commande c
       JOIN   v_billet_global b ON b.id_commande = c.id_commande
       GROUP  BY b.id_commande
       HAVING COUNT(DISTINCT b.id_cinema) >= 2);

-- 3.4 Plan d'exécution : la requête 3.2 interroge chaque site par son lien
--     (opérations REMOTE, une par site) puis agrège au siège (capture A102)
EXPLAIN PLAN SET STATEMENT_ID = 'L6_CA_GLOBAL' FOR
SELECT c.ville, COUNT(*), SUM(b.montant)
FROM   v_billet_global b JOIN cinema c ON c.id_cinema = b.id_cinema
WHERE  b.statut = 'CONFIRMEE'
GROUP  BY c.ville;

SET LINESIZE 200
COLUMN plan_table_output FORMAT A190
SELECT plan_table_output
FROM   TABLE(DBMS_XPLAN.DISPLAY('PLAN_TABLE', 'L6_CA_GLOBAL', 'BASIC +REMOTE'));
