-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 22 · L6 · Remplissage des fragments et contrôles de la fragmentation
-- Connexion : CINE09 (cine09 / cine09).
-- Prérequis : scripts 01 à 09 (base nettoyée) et 21 (schémas des sites).
-- Rejouable : vide les fragments puis les remplit à nouveau.
--
-- La copie est faite par CINE09 : c'est le seul compte qui lit ses tables
-- sans filtre VPD (L5, script 17) et sans masquage des e-mails (script 18).
--
-- Contrôles (section 3), les trois propriétés d'une fragmentation correcte :
--   complétude      chaque ligne centrale est dans un fragment
--   disjonction     aucune ligne n'est dans deux fragments
--   reconstruction  la réunion des fragments redonne exactement la table centrale
-- =====================================================================

SET SERVEROUTPUT ON

-- ------------------------------------------------------- 0. Prérequis
DECLARE
  n NUMBER;
BEGIN
  SELECT COUNT(*) INTO n FROM billet;
  IF n = 0 THEN
    RAISE_APPLICATION_ERROR(-20220, 'Base nettoyee vide : executer les scripts 01 a 09.');
  END IF;
  SELECT COUNT(*) INTO n FROM all_tables
  WHERE  owner IN ('CINE09_SIEGE','CINE09_NANCY','CINE09_METZ','CINE09_REIMS');
  IF n <> 22 THEN
    RAISE_APPLICATION_ERROR(-20221, 'Schemas des sites incomplets (' || n || ' tables sur 22) : executer le script 21.');
  END IF;
END;
/

-- ----------------------------------------------------- 1. Les trois sites
DECLARE
  TYPE t_num  IS TABLE OF NUMBER;
  TYPE t_txt  IS TABLE OF VARCHAR2(120);
  TYPE t_date IS TABLE OF DATE;
  t_id t_num; t_cine t_num;
  t_nom t_txt; t_prenom t_txt; t_email t_txt; t_tel t_txt; t_ville t_txt;
  t_inscr t_date;

  PROCEDURE remplir_site (p_schema VARCHAR2, p_site NUMBER) IS
    n NUMBER;
  BEGIN
    -- vidage, enfants d'abord
    EXECUTE IMMEDIATE 'DELETE FROM ' || p_schema || '.billet';
    EXECUTE IMMEDIATE 'DELETE FROM ' || p_schema || '.seance';
    EXECUTE IMMEDIATE 'DELETE FROM ' || p_schema || '.spectateur';
    EXECUTE IMMEDIATE 'DELETE FROM ' || p_schema || '.categorie';
    EXECUTE IMMEDIATE 'DELETE FROM ' || p_schema || '.cinema';

    -- réplicas du référentiel
    EXECUTE IMMEDIATE 'INSERT INTO ' || p_schema || '.cinema (id_cinema, nom, ville, role)
                       SELECT id_cinema, nom, ville, role FROM cinema';
    EXECUTE IMMEDIATE 'INSERT INTO ' || p_schema || '.categorie (code_categorie, libelle)
                       SELECT code_categorie, libelle FROM categorie';

    -- fragment SPECTATEUR : rattachés au site.
    -- SPECTATEUR est sous masquage (L5, script 18) : Oracle refuse tout
    -- INSERT ... SELECT depuis une table masquée, même pour CINE09
    -- (ORA-28081, constaté le 09/12/2026). Les lignes sont donc lues dans des
    -- tableaux PL/SQL (CINE09 les lit en clair), puis insérées par FORALL.
    SELECT id_spectateur, nom, prenom, email, telephone, ville, date_inscription, id_cinema
    BULK COLLECT INTO t_id, t_nom, t_prenom, t_email, t_tel, t_ville, t_inscr, t_cine
    FROM   spectateur WHERE id_cinema = p_site;
    FORALL i IN 1 .. t_id.COUNT
      EXECUTE IMMEDIATE 'INSERT INTO ' || p_schema || '.spectateur
                           (id_spectateur, nom, prenom, email, telephone, ville, date_inscription, id_cinema)
                         VALUES (:1, :2, :3, :4, :5, :6, :7, :8)'
      USING t_id(i), t_nom(i), t_prenom(i), t_email(i), t_tel(i), t_ville(i), t_inscr(i), t_cine(i);

    -- fragment SEANCE : séances du site
    EXECUTE IMMEDIATE 'INSERT INTO ' || p_schema || '.seance
                         (id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes,
                          capacite, prix_unitaire, places_confirmees)
                       SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes,
                              capacite, prix_unitaire, places_confirmees
                       FROM   seance WHERE id_cinema = :s' USING p_site;

    -- fragment BILLET : billets des séances du site (fragmentation dérivée de SEANCE)
    EXECUTE IMMEDIATE 'INSERT INTO ' || p_schema || '.billet
                         (id_billet, id_spectateur, id_seance, id_commande, id_carte,
                          date_billet, nb_places, montant, statut)
                       SELECT b.id_billet, b.id_spectateur, b.id_seance, b.id_commande, b.id_carte,
                              b.date_billet, b.nb_places, b.montant, b.statut
                       FROM   billet b JOIN seance s ON s.id_seance = b.id_seance
                       WHERE  s.id_cinema = :s' USING p_site;
    n := SQL%ROWCOUNT;
    DBMS_OUTPUT.PUT_LINE(RPAD(p_schema, 14) || ' : ' || n || ' billets');
  END;
BEGIN
  remplir_site('CINE09_NANCY', 2);
  remplir_site('CINE09_METZ',  3);
  remplir_site('CINE09_REIMS', 4);
END;
/

-- ----------------------------------------------------------- 2. Le siège
DELETE FROM cine09_siege.acces;
DELETE FROM cine09_siege.carte_places;
DELETE FROM cine09_siege.carte_illimitee;
DELETE FROM cine09_siege.carte_abonnement;
DELETE FROM cine09_siege.commande;
DELETE FROM cine09_siege.categorie;
DELETE FROM cine09_siege.cinema;

INSERT INTO cine09_siege.cinema    SELECT id_cinema, nom, ville, role FROM cinema;
INSERT INTO cine09_siege.categorie SELECT code_categorie, libelle FROM categorie;
INSERT INTO cine09_siege.commande (id_commande, id_spectateur_payeur, date_commande)
  SELECT id_commande, id_spectateur_payeur, date_commande FROM commande;
INSERT INTO cine09_siege.carte_abonnement (id_carte, id_spectateur, type_carte, date_debut, date_fin)
  SELECT id_carte, id_spectateur, type_carte, date_debut, date_fin FROM carte_abonnement;
INSERT INTO cine09_siege.carte_illimitee (id_carte, type_carte, tarif_mensuel)
  SELECT id_carte, type_carte, tarif_mensuel FROM carte_illimitee;
INSERT INTO cine09_siege.carte_places (id_carte, type_carte, nb_places_achetees, nb_places_restantes)
  SELECT id_carte, type_carte, nb_places_achetees, nb_places_restantes FROM carte_places;
INSERT INTO cine09_siege.acces (id_carte, id_cinema, date_premier_acces, nb_entrees)
  SELECT id_carte, id_cinema, date_premier_acces, nb_entrees FROM acces;

COMMIT;

-- ====================================================== 3. Contrôles
-- 3.1 Volume de chaque fragment (capture A94)
COLUMN site FORMAT A8
SELECT 'Nancy' AS site,
       (SELECT COUNT(*) FROM cine09_nancy.spectateur) AS spectateurs,
       (SELECT COUNT(*) FROM cine09_nancy.seance)     AS seances,
       (SELECT COUNT(*) FROM cine09_nancy.billet)     AS billets FROM dual
UNION ALL
SELECT 'Metz',
       (SELECT COUNT(*) FROM cine09_metz.spectateur),
       (SELECT COUNT(*) FROM cine09_metz.seance),
       (SELECT COUNT(*) FROM cine09_metz.billet) FROM dual
UNION ALL
SELECT 'Reims',
       (SELECT COUNT(*) FROM cine09_reims.spectateur),
       (SELECT COUNT(*) FROM cine09_reims.seance),
       (SELECT COUNT(*) FROM cine09_reims.billet) FROM dual
UNION ALL
SELECT 'Central',
       (SELECT COUNT(*) FROM spectateur),
       (SELECT COUNT(*) FROM seance),
       (SELECT COUNT(*) FROM billet) FROM dual;

-- 3.2 Complétude et disjonction (capture A95)
--     attendu : somme des fragments = central ; 0 identifiant dans deux fragments
COLUMN table_fragmentee FORMAT A12
WITH f_spect AS (SELECT id_spectateur AS id FROM cine09_nancy.spectateur UNION ALL
                 SELECT id_spectateur FROM cine09_metz.spectateur  UNION ALL
                 SELECT id_spectateur FROM cine09_reims.spectateur),
     f_seance AS (SELECT id_seance AS id FROM cine09_nancy.seance UNION ALL
                  SELECT id_seance FROM cine09_metz.seance  UNION ALL
                  SELECT id_seance FROM cine09_reims.seance),
     f_billet AS (SELECT id_billet AS id FROM cine09_nancy.billet UNION ALL
                  SELECT id_billet FROM cine09_metz.billet  UNION ALL
                  SELECT id_billet FROM cine09_reims.billet)
SELECT 'SPECTATEUR' AS table_fragmentee,
       (SELECT COUNT(*) FROM f_spect) AS somme_fragments,
       (SELECT COUNT(*) FROM spectateur) AS central,
       (SELECT COUNT(*) FROM (SELECT id FROM f_spect GROUP BY id HAVING COUNT(*) > 1)) AS en_double
FROM dual
UNION ALL
SELECT 'SEANCE',
       (SELECT COUNT(*) FROM f_seance), (SELECT COUNT(*) FROM seance),
       (SELECT COUNT(*) FROM (SELECT id FROM f_seance GROUP BY id HAVING COUNT(*) > 1))
FROM dual
UNION ALL
SELECT 'BILLET',
       (SELECT COUNT(*) FROM f_billet), (SELECT COUNT(*) FROM billet),
       (SELECT COUNT(*) FROM (SELECT id FROM f_billet GROUP BY id HAVING COUNT(*) > 1))
FROM dual;

-- 3.3 Reconstruction (capture A96) : central MOINS réunion des fragments, et
--     l'inverse, sur toutes les colonnes. Attendu : 0 partout.
WITH r_billet AS (
  SELECT id_billet, id_spectateur, id_seance, id_commande, id_carte, date_billet, nb_places, montant, statut FROM cine09_nancy.billet UNION ALL
  SELECT id_billet, id_spectateur, id_seance, id_commande, id_carte, date_billet, nb_places, montant, statut FROM cine09_metz.billet  UNION ALL
  SELECT id_billet, id_spectateur, id_seance, id_commande, id_carte, date_billet, nb_places, montant, statut FROM cine09_reims.billet),
     r_seance AS (
  SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire, places_confirmees FROM cine09_nancy.seance UNION ALL
  SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire, places_confirmees FROM cine09_metz.seance  UNION ALL
  SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire, places_confirmees FROM cine09_reims.seance),
     r_spect AS (
  SELECT id_spectateur, nom, prenom, email, telephone, ville, date_inscription, id_cinema FROM cine09_nancy.spectateur UNION ALL
  SELECT id_spectateur, nom, prenom, email, telephone, ville, date_inscription, id_cinema FROM cine09_metz.spectateur  UNION ALL
  SELECT id_spectateur, nom, prenom, email, telephone, ville, date_inscription, id_cinema FROM cine09_reims.spectateur)
SELECT 'BILLET' AS table_reconstruite,
  (SELECT COUNT(*) FROM (SELECT id_billet, id_spectateur, id_seance, id_commande, id_carte, date_billet, nb_places, montant, statut FROM billet
                         MINUS SELECT * FROM r_billet)) AS central_moins_fragments,
  (SELECT COUNT(*) FROM (SELECT * FROM r_billet
                         MINUS SELECT id_billet, id_spectateur, id_seance, id_commande, id_carte, date_billet, nb_places, montant, statut FROM billet)) AS fragments_moins_central
FROM dual
UNION ALL
SELECT 'SEANCE',
  (SELECT COUNT(*) FROM (SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire, places_confirmees FROM seance
                         MINUS SELECT * FROM r_seance)),
  (SELECT COUNT(*) FROM (SELECT * FROM r_seance
                         MINUS SELECT id_seance, libelle, code_categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire, places_confirmees FROM seance))
FROM dual
UNION ALL
SELECT 'SPECTATEUR',
  (SELECT COUNT(*) FROM (SELECT id_spectateur, nom, prenom, email, telephone, ville, date_inscription, id_cinema FROM spectateur
                         MINUS SELECT * FROM r_spect)),
  (SELECT COUNT(*) FROM (SELECT * FROM r_spect
                         MINUS SELECT id_spectateur, nom, prenom, email, telephone, ville, date_inscription, id_cinema FROM spectateur))
FROM dual;

-- 3.4 Localité des opérations (capture A97) : billets dont le spectateur est
--     rattaché au site de la séance (spectateur local) ou à un autre site
--     (pour ceux-là, le site ne connaît que l'identifiant du spectateur).
SELECT 'Nancy' AS site, COUNT(*) AS billets,
       COUNT(sp.id_spectateur) AS spectateur_local,
       COUNT(*) - COUNT(sp.id_spectateur) AS spectateur_d_un_autre_site,
       ROUND(100 * COUNT(sp.id_spectateur) / NULLIF(COUNT(*), 0), 1) AS pct_local
FROM   cine09_nancy.billet b LEFT JOIN cine09_nancy.spectateur sp ON sp.id_spectateur = b.id_spectateur
UNION ALL
SELECT 'Metz', COUNT(*), COUNT(sp.id_spectateur), COUNT(*) - COUNT(sp.id_spectateur),
       ROUND(100 * COUNT(sp.id_spectateur) / NULLIF(COUNT(*), 0), 1)
FROM   cine09_metz.billet b LEFT JOIN cine09_metz.spectateur sp ON sp.id_spectateur = b.id_spectateur
UNION ALL
SELECT 'Reims', COUNT(*), COUNT(sp.id_spectateur), COUNT(*) - COUNT(sp.id_spectateur),
       ROUND(100 * COUNT(sp.id_spectateur) / NULLIF(COUNT(*), 0), 1)
FROM   cine09_reims.billet b LEFT JOIN cine09_reims.spectateur sp ON sp.id_spectateur = b.id_spectateur;

-- 3.5 Cohérence du compteur dénormalisé dans chaque site (ADR-01) : attendu 0
SELECT 'Nancy' AS site, COUNT(*) AS seances_en_ecart FROM cine09_nancy.seance s
WHERE  s.places_confirmees <> (SELECT NVL(SUM(b.nb_places), 0) FROM cine09_nancy.billet b
                               WHERE b.id_seance = s.id_seance AND b.statut = 'CONFIRMEE')
UNION ALL
SELECT 'Metz', COUNT(*) FROM cine09_metz.seance s
WHERE  s.places_confirmees <> (SELECT NVL(SUM(b.nb_places), 0) FROM cine09_metz.billet b
                               WHERE b.id_seance = s.id_seance AND b.statut = 'CONFIRMEE')
UNION ALL
SELECT 'Reims', COUNT(*) FROM cine09_reims.seance s
WHERE  s.places_confirmees <> (SELECT NVL(SUM(b.nb_places), 0) FROM cine09_reims.billet b
                               WHERE b.id_seance = s.id_seance AND b.statut = 'CONFIRMEE');

-- 3.6 Siège (attendu : mêmes volumes que la base centrale)
SELECT (SELECT COUNT(*) FROM cine09_siege.commande)         AS commandes,
       (SELECT COUNT(*) FROM commande)                      AS commandes_central,
       (SELECT COUNT(*) FROM cine09_siege.carte_abonnement) AS cartes,
       (SELECT COUNT(*) FROM carte_abonnement)              AS cartes_central,
       (SELECT COUNT(*) FROM cine09_siege.acces)            AS acces,
       (SELECT COUNT(*) FROM acces)                         AS acces_central
FROM dual;
