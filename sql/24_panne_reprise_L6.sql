-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 24 · L6 · Panne d'un site (Metz) et reprise
-- Connexion : CINE09_SIEGE (cine09_siege / cine09_siege), service FREEPDB1.
-- Prérequis : scripts 21, 22 et 23.
-- Rejouable : la section 0 remet les fragments dans l'état du script 22.
-- SQL Developer : lancer le script dans une session neuve (déconnecter puis
--   reconnecter BDD-siege). Les grilles de résultats d'autres feuilles (script 23)
--   gardent des curseurs ouverts sur lk_metz : le lien ne peut alors pas être
--   fermé (ORA-02080) ni supprimé (ORA-02018).
--
-- Simulation de la panne : les quatre « bases » partagent la même PDB, on ne
-- peut donc pas arrêter l'instance de Metz seule. Le siège perd la route vers
-- Metz : le lien lk_metz est recréé vers un service qui n'existe pas
-- (ORA-12514), ce qu'il verrait si le serveur de Metz ou le réseau tombait.
-- La reprise recrée le lien vers le bon service.
--
-- Politique retenue pendant la panne (ADR-02) :
--   lecture  les vues globales échouent en bloc (« tout ou rien ») ; le siège
--            sert le dernier état connu de chaque site, daté (ca_site_cache)
--   écriture une vente à distance sur une séance de Metz est mise en attente
--            au siège (billet_en_attente) au lieu d'être refusée ; Nancy et
--            Reims continuent normalement
--   reprise  les ventes en attente sont rejouées dans Metz, avec le contrôle
--            de capacité qui n'a pas pu être fait pendant la panne : une vente
--            qui ne tient plus est rejetée (à rembourser)
-- =====================================================================

SET SERVEROUTPUT ON

-- ------------------------------------------- 0. Remise en état (rejouable)
-- Le lien lk_metz doit être le bon (si un essai précédent s'est arrêté pendant la panne).
-- Il est d'abord fermé : un lien ouvert dans la session ne peut pas être supprimé.
COMMIT;
BEGIN
  EXECUTE IMMEDIATE 'ALTER SESSION CLOSE DATABASE LINK lk_metz';
EXCEPTION WHEN OTHERS THEN
  IF SQLCODE NOT IN (-2081, -2024) THEN RAISE; END IF;   -- lien non ouvert / inexistant
END;
/
BEGIN
  EXECUTE IMMEDIATE 'DROP DATABASE LINK lk_metz';
EXCEPTION WHEN OTHERS THEN
  IF SQLCODE <> -2024 THEN RAISE; END IF;   -- ORA-02024 : lien inexistant
END;
/
CREATE DATABASE LINK lk_metz CONNECT TO cine09_metz IDENTIFIED BY "cine09_metz"
  USING '//localhost:1521/FREEPDB1';

-- Objets du scénario
BEGIN
  FOR o IN (SELECT object_name, object_type FROM user_objects
            WHERE  object_name IN ('ETAT_SITE','CA_SITE_CACHE','BILLET_EN_ATTENTE',
                                   'SCENARIO_PANNE','SEQ_BILLET_SIEGE','PK_PANNE_L6')
            AND    object_type <> 'PACKAGE BODY') LOOP
    EXECUTE IMMEDIATE 'DROP ' || o.object_type || ' ' || o.object_name
                   || CASE o.object_type WHEN 'TABLE' THEN ' PURGE' END;
  END LOOP;
END;
/

-- Billets créés par un essai précédent (identifiants >= 900 000 000) : on les
-- retire et on recalcule le compteur des séances touchées.
DECLARE
  PROCEDURE nettoyer (p_lien VARCHAR2) IS
  BEGIN
    EXECUTE IMMEDIATE
      'UPDATE seance@' || p_lien || ' s
       SET    places_confirmees = (SELECT NVL(SUM(b.nb_places), 0) FROM billet@' || p_lien || ' b
                                   WHERE  b.id_seance = s.id_seance AND b.statut = ''CONFIRMEE''
                                   AND    b.id_billet < 900000000)
       WHERE  s.id_seance IN (SELECT id_seance FROM billet@' || p_lien || ' WHERE id_billet >= 900000000)';
    EXECUTE IMMEDIATE 'DELETE FROM billet@' || p_lien || ' WHERE id_billet >= 900000000';
    COMMIT;
  END;
BEGIN
  nettoyer('lk_nancy');
  nettoyer('lk_metz');
  nettoyer('lk_reims');
END;
/
DELETE FROM commande WHERE id_commande LIKE 'PANNE%';
COMMIT;

-- ----------------------------------------------- 1. Objets du mode dégradé
-- Disponibilité de chaque site, vue du siège
CREATE TABLE etat_site (
  id_cinema   NUMBER(3)     CONSTRAINT pk_etat_site PRIMARY KEY,
  lien        VARCHAR2(10)  CONSTRAINT nn_etat_site_lien NOT NULL,
  disponible  CHAR(1)       CONSTRAINT ck_etat_site_dispo CHECK (disponible IN ('O','N')),
  verifie_le  DATE,
  erreur      VARCHAR2(120));
INSERT INTO etat_site (id_cinema, lien) VALUES (2, 'lk_nancy');
INSERT INTO etat_site (id_cinema, lien) VALUES (3, 'lk_metz');
INSERT INTO etat_site (id_cinema, lien) VALUES (4, 'lk_reims');

-- Dernier état connu du chiffre d'affaires de chaque site (lecture dégradée)
CREATE TABLE ca_site_cache (
  id_cinema       NUMBER(3)    CONSTRAINT pk_ca_site_cache PRIMARY KEY,
  billets         NUMBER(10),
  chiffre_affaires NUMBER(12,2),
  calcule_le      DATE);

-- Ventes reçues au siège pour un site injoignable (écriture différée)
CREATE SEQUENCE seq_billet_siege START WITH 900000001;
CREATE TABLE billet_en_attente (
  id_billet     NUMBER(10)   CONSTRAINT pk_billet_en_attente PRIMARY KEY,
  id_cinema     NUMBER(3)    CONSTRAINT nn_attente_cinema    NOT NULL,
  id_seance     NUMBER(8)    CONSTRAINT nn_attente_seance    NOT NULL,
  id_spectateur NUMBER(8)    CONSTRAINT nn_attente_spect     NOT NULL,
  id_commande   VARCHAR2(10),
  nb_places     NUMBER(2)    CONSTRAINT nn_attente_places    NOT NULL,
  montant       NUMBER(8,2)  CONSTRAINT nn_attente_montant   NOT NULL,
  recu_le       DATE         CONSTRAINT nn_attente_recu      NOT NULL,
  etat          VARCHAR2(10) DEFAULT 'EN_ATTENTE'
                CONSTRAINT ck_attente_etat CHECK (etat IN ('EN_ATTENTE','REJOUE','REJETE')),
  traite_le     DATE,
  motif         VARCHAR2(80));

-- Séances utilisées par le scénario, choisies avant la panne
CREATE TABLE scenario_panne (
  cas        VARCHAR2(20) CONSTRAINT pk_scenario_panne PRIMARY KEY,
  id_cinema  NUMBER(3),
  id_seance  NUMBER(8),
  places_libres NUMBER(5),
  nb_places  NUMBER(2),
  montant    NUMBER(8,2));

CREATE OR REPLACE PACKAGE pk_panne_l6 AS
  -- vrai si l'erreur signifie « site injoignable » (et non une erreur de données)
  FUNCTION erreur_de_lien (p_code NUMBER) RETURN BOOLEAN;
  PROCEDURE sonder_sites;
  PROCEDURE rafraichir_ca;
  PROCEDURE vendre_billet (p_commande VARCHAR2, p_id_cinema NUMBER, p_id_seance NUMBER,
                           p_id_spectateur NUMBER, p_nb NUMBER, p_montant NUMBER);
  PROCEDURE rejouer_attente (p_id_cinema NUMBER);
END pk_panne_l6;
/

CREATE OR REPLACE PACKAGE BODY pk_panne_l6 AS

  FUNCTION erreur_de_lien (p_code NUMBER) RETURN BOOLEAN IS
  BEGIN
    -- 12514/12541/12543/12545/12170 : service ou serveur injoignable
    -- 2063/2068 : erreur remontée par le lien ; 3113/3114 : liaison coupée
    RETURN p_code IN (-12514, -12541, -12543, -12545, -12170, -2063, -2068, -3113, -3114, -28000);
  END;

  FUNCTION lien (p_id_cinema NUMBER) RETURN VARCHAR2 IS
    v VARCHAR2(10);
  BEGIN
    SELECT lien INTO v FROM etat_site WHERE id_cinema = p_id_cinema;
    RETURN v;
  END;

  PROCEDURE noter (p_id_cinema NUMBER, p_dispo CHAR, p_erreur VARCHAR2) IS
  BEGIN
    UPDATE etat_site SET disponible = p_dispo, verifie_le = SYSDATE, erreur = p_erreur
    WHERE  id_cinema = p_id_cinema;
  END;

  PROCEDURE sonder_sites IS
    n NUMBER;
  BEGIN
    FOR s IN (SELECT id_cinema, lien FROM etat_site ORDER BY id_cinema) LOOP
      BEGIN
        EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM cinema@' || s.lien INTO n;
        noter(s.id_cinema, 'O', NULL);
      EXCEPTION WHEN OTHERS THEN
        IF NOT erreur_de_lien(SQLCODE) THEN RAISE; END IF;
        noter(s.id_cinema, 'N', SUBSTR(SQLERRM, 1, 120));
      END;
    END LOOP;
    COMMIT;
  END;

  -- Recalcule le CA de chaque site joignable ; un site injoignable garde sa
  -- dernière valeur et sa date (le lecteur sait qu'elle est périmée).
  PROCEDURE rafraichir_ca IS
    v_n NUMBER; v_ca NUMBER;
  BEGIN
    FOR s IN (SELECT id_cinema, lien FROM etat_site ORDER BY id_cinema) LOOP
      BEGIN
        EXECUTE IMMEDIATE 'SELECT COUNT(*), NVL(SUM(montant), 0) FROM billet@' || s.lien
                       || ' WHERE statut = ''CONFIRMEE''' INTO v_n, v_ca;
        MERGE INTO ca_site_cache c
        USING (SELECT s.id_cinema AS id_cinema FROM dual) x ON (c.id_cinema = x.id_cinema)
        WHEN MATCHED THEN UPDATE SET billets = v_n, chiffre_affaires = v_ca, calcule_le = SYSDATE
        WHEN NOT MATCHED THEN INSERT VALUES (s.id_cinema, v_n, v_ca, SYSDATE);
        noter(s.id_cinema, 'O', NULL);
      EXCEPTION WHEN OTHERS THEN
        IF NOT erreur_de_lien(SQLCODE) THEN RAISE; END IF;
        noter(s.id_cinema, 'N', SUBSTR(SQLERRM, 1, 120));
      END;
    END LOOP;
    COMMIT;
  END;

  -- Écrit le billet dans le site et met à jour son compteur, en une seule
  -- transaction répartie (validation à deux phases entre siège et site).
  PROCEDURE ecrire_dans_site (p_lien VARCHAR2, p_id_billet NUMBER, p_id_seance NUMBER,
                              p_id_spectateur NUMBER, p_commande VARCHAR2,
                              p_nb NUMBER, p_montant NUMBER, p_date DATE) IS
    v_cap NUMBER; v_conf NUMBER;
  BEGIN
    EXECUTE IMMEDIATE 'SELECT capacite, places_confirmees FROM seance@' || p_lien
                   || ' WHERE id_seance = :1 FOR UPDATE' INTO v_cap, v_conf USING p_id_seance;
    IF v_conf + p_nb > v_cap THEN
      RAISE_APPLICATION_ERROR(-20241, 'Seance ' || p_id_seance || ' complete : '
                              || (v_cap - v_conf) || ' place(s) libre(s), ' || p_nb || ' demandee(s)');
    END IF;
    EXECUTE IMMEDIATE 'INSERT INTO billet@' || p_lien
                   || ' (id_billet, id_spectateur, id_seance, id_commande, id_carte, date_billet,'
                   || '  nb_places, montant, statut)'
                   || ' VALUES (:1, :2, :3, :4, NULL, :5, :6, :7, ''CONFIRMEE'')'
      USING p_id_billet, p_id_spectateur, p_id_seance, p_commande, p_date, p_nb, p_montant;
    EXECUTE IMMEDIATE 'UPDATE seance@' || p_lien
                   || ' SET places_confirmees = places_confirmees + :1 WHERE id_seance = :2'
      USING p_nb, p_id_seance;
  END;

  PROCEDURE vendre_billet (p_commande VARCHAR2, p_id_cinema NUMBER, p_id_seance NUMBER,
                           p_id_spectateur NUMBER, p_nb NUMBER, p_montant NUMBER) IS
    v_id NUMBER := seq_billet_siege.NEXTVAL;
  BEGIN
    BEGIN
      ecrire_dans_site(lien(p_id_cinema), v_id, p_id_seance, p_id_spectateur,
                       p_commande, p_nb, p_montant, SYSDATE);
      COMMIT;
      DBMS_OUTPUT.PUT_LINE('billet ' || v_id || ' (site ' || p_id_cinema || ') : ecrit dans le site');
    EXCEPTION WHEN OTHERS THEN
      IF NOT erreur_de_lien(SQLCODE) THEN RAISE; END IF;
      ROLLBACK;
      INSERT INTO billet_en_attente (id_billet, id_cinema, id_seance, id_spectateur,
                                     id_commande, nb_places, montant, recu_le)
      VALUES (v_id, p_id_cinema, p_id_seance, p_id_spectateur, p_commande, p_nb, p_montant, SYSDATE);
      noter(p_id_cinema, 'N', SUBSTR(SQLERRM, 1, 120));
      COMMIT;
      DBMS_OUTPUT.PUT_LINE('billet ' || v_id || ' (site ' || p_id_cinema
                           || ') : site injoignable, vente mise en attente au siege');
    END;
  END;

  -- Rejoue, dans l'ordre d'arrivée, les ventes en attente d'un site redevenu
  -- joignable. Chaque vente est une transaction répartie ; une vente qui ne
  -- tient plus dans la séance est rejetée et reste tracée.
  PROCEDURE rejouer_attente (p_id_cinema NUMBER) IS
    v_motif billet_en_attente.motif%TYPE;
  BEGIN
    FOR a IN (SELECT * FROM billet_en_attente
              WHERE  id_cinema = p_id_cinema AND etat = 'EN_ATTENTE'
              ORDER  BY recu_le, id_billet) LOOP
      BEGIN
        ecrire_dans_site(lien(p_id_cinema), a.id_billet, a.id_seance, a.id_spectateur,
                         a.id_commande, a.nb_places, a.montant, a.recu_le);
        UPDATE billet_en_attente SET etat = 'REJOUE', traite_le = SYSDATE
        WHERE  id_billet = a.id_billet;
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('billet ' || a.id_billet || ' : rejoue');
      EXCEPTION WHEN OTHERS THEN
        ROLLBACK;
        IF SQLCODE = -20241 THEN
          v_motif := SUBSTR(SQLERRM, 12, 80);   -- sans le préfixe « ORA-20241: »
          UPDATE billet_en_attente SET etat = 'REJETE', traite_le = SYSDATE, motif = v_motif
          WHERE  id_billet = a.id_billet;
          COMMIT;
          DBMS_OUTPUT.PUT_LINE('billet ' || a.id_billet || ' : rejete (seance complete)');
        ELSIF erreur_de_lien(SQLCODE) THEN
          DBMS_OUTPUT.PUT_LINE('site toujours injoignable : reprise interrompue');
          RETURN;
        ELSE
          RAISE;
        END IF;
      END;
    END LOOP;
    noter(p_id_cinema, 'O', NULL);
    COMMIT;
  END;

END pk_panne_l6;
/
SHOW ERRORS PACKAGE BODY pk_panne_l6

-- ------------------------------------------------------ 2. Avant la panne
-- Séances du scénario (lues pendant que tout répond) :
--   NANCY        une séance avec de la place : vente directe pendant la panne de Metz
--   METZ_OK      une séance avec de la place : vente différée puis rejouée
--   METZ_PLEINE  une séance presque complète, vente d'une place de trop : rejetée à la reprise
INSERT INTO scenario_panne (cas, id_cinema, id_seance, places_libres)
SELECT 'NANCY', 2, MIN(id_seance) KEEP (DENSE_RANK FIRST ORDER BY id_seance),
       MIN(capacite - places_confirmees) KEEP (DENSE_RANK FIRST ORDER BY id_seance)
FROM   seance@lk_nancy WHERE capacite - places_confirmees >= 10;
INSERT INTO scenario_panne (cas, id_cinema, id_seance, places_libres)
SELECT 'METZ_OK', 3, MIN(id_seance) KEEP (DENSE_RANK FIRST ORDER BY id_seance),
       MIN(capacite - places_confirmees) KEEP (DENSE_RANK FIRST ORDER BY id_seance)
FROM   seance@lk_metz WHERE capacite - places_confirmees >= 10;
INSERT INTO scenario_panne (cas, id_cinema, id_seance, places_libres)
SELECT 'METZ_PLEINE', 3, MIN(id_seance) KEEP (DENSE_RANK FIRST ORDER BY id_seance),
       MIN(capacite - places_confirmees) KEEP (DENSE_RANK FIRST ORDER BY id_seance)
FROM   seance@lk_metz WHERE capacite - places_confirmees BETWEEN 1 AND 2;
UPDATE scenario_panne s
SET    nb_places = CASE cas WHEN 'METZ_PLEINE' THEN places_libres + 1 ELSE 2 END;
UPDATE scenario_panne s
SET    montant = s.nb_places * (SELECT prix_unitaire FROM v_seance_globale g
                                WHERE  g.id_seance = s.id_seance);
COMMIT;

EXEC pk_panne_l6.rafraichir_ca

-- État de référence (capture A103) : les trois sites répondent
COLUMN lien   FORMAT A9
COLUMN erreur FORMAT A40
COLUMN cas    FORMAT A12
SELECT e.id_cinema, e.lien, e.disponible, c.billets, c.chiffre_affaires,
       TO_CHAR(c.calcule_le, 'HH24:MI:SS') AS calcule_a
FROM   etat_site e LEFT JOIN ca_site_cache c ON c.id_cinema = e.id_cinema
ORDER  BY e.id_cinema;
SELECT * FROM scenario_panne ORDER BY cas;

-- ------------------------------------------------------- 3. La panne
-- Le siège perd la route vers Metz.
COMMIT;
BEGIN
  EXECUTE IMMEDIATE 'ALTER SESSION CLOSE DATABASE LINK lk_metz';
EXCEPTION WHEN OTHERS THEN
  IF SQLCODE <> -2081 THEN RAISE; END IF;   -- ORA-02081 : lien non ouvert
END;
/
DROP DATABASE LINK lk_metz;
CREATE DATABASE LINK lk_metz CONNECT TO cine09_metz IDENTIFIED BY "cine09_metz"
  USING '//localhost:1521/METZ_HORS_SERVICE';

-- 3.1 La vue globale échoue en bloc : une seule branche injoignable suffit
--     (erreur ORA-12514 attendue, capture A104)
SELECT COUNT(*) AS billets_tous_sites FROM v_billet_global;

-- 3.2 Les autres sites répondent toujours à travers leur lien (capture A105)
SELECT 'Nancy' AS site, COUNT(*) AS billets FROM billet@lk_nancy
UNION ALL
SELECT 'Reims', COUNT(*) FROM billet@lk_reims;

-- 3.3 Lecture dégradée : Metz garde son dernier état connu, daté (capture A106)
EXEC DBMS_SESSION.SLEEP(2)
EXEC pk_panne_l6.rafraichir_ca
SELECT e.id_cinema, e.lien, e.disponible, c.billets, c.chiffre_affaires,
       TO_CHAR(c.calcule_le, 'HH24:MI:SS') AS calcule_a, SUBSTR(e.erreur, 1, 40) AS erreur
FROM   etat_site e LEFT JOIN ca_site_cache c ON c.id_cinema = e.id_cinema
ORDER  BY e.id_cinema;

-- 3.4 Une commande en ligne pendant la panne : un billet à Nancy, deux à Metz.
--     La commande (siège) et le billet de Nancy sont enregistrés ; les billets
--     de Metz sont mis en attente au siège (capture A107).
INSERT INTO commande (id_commande, id_spectateur_payeur, date_commande)
SELECT 'PANNE01', MIN(id_spectateur), SYSDATE FROM spectateur@lk_nancy;
COMMIT;
DECLARE
  v_payeur NUMBER;
BEGIN
  SELECT id_spectateur_payeur INTO v_payeur FROM commande WHERE id_commande = 'PANNE01';
  FOR s IN (SELECT * FROM scenario_panne ORDER BY cas DESC) LOOP   -- NANCY, METZ_PLEINE, METZ_OK
    pk_panne_l6.vendre_billet('PANNE01', s.id_cinema, s.id_seance, v_payeur, s.nb_places, s.montant);
  END LOOP;
END;
/
COLUMN motif FORMAT A60
SELECT id_billet, id_cinema, id_seance, nb_places, montant, etat FROM billet_en_attente
ORDER  BY id_billet;

-- ------------------------------------------------------- 4. La reprise
-- Metz redevient joignable.
COMMIT;
BEGIN
  EXECUTE IMMEDIATE 'ALTER SESSION CLOSE DATABASE LINK lk_metz';
EXCEPTION WHEN OTHERS THEN
  IF SQLCODE <> -2081 THEN RAISE; END IF;
END;
/
DROP DATABASE LINK lk_metz;
CREATE DATABASE LINK lk_metz CONNECT TO cine09_metz IDENTIFIED BY "cine09_metz"
  USING '//localhost:1521/FREEPDB1';

-- 4.1 Le siège constate le retour du site, puis rejoue les ventes en attente
EXEC pk_panne_l6.sonder_sites
EXEC pk_panne_l6.rejouer_attente(3)
EXEC pk_panne_l6.rafraichir_ca

-- 4.2 Résultat du rejeu : une vente rejouée, une rejetée (capture A108)
SELECT id_billet, id_cinema, id_seance, nb_places, montant, etat, motif
FROM   billet_en_attente ORDER BY id_billet;

-- 4.3 Retour à la cohérence (capture A109)
--   la vue globale répond de nouveau : 378 202 + 2 billets (Nancy, Metz rejoué)
--   le dernier état connu est de nouveau égal au calcul en direct
--   le compteur des séances touchées est égal à la somme de leurs billets
SELECT COUNT(*) AS billets_tous_sites,
       COUNT(CASE WHEN id_billet >= 900000000 THEN 1 END) AS billets_du_scenario
FROM   v_billet_global;

SELECT e.id_cinema, e.disponible, c.billets AS billets_cache,
       (SELECT COUNT(*) FROM v_billet_global g
        WHERE  g.id_cinema = e.id_cinema AND g.statut = 'CONFIRMEE') AS billets_direct
FROM   etat_site e JOIN ca_site_cache c ON c.id_cinema = e.id_cinema
ORDER  BY e.id_cinema;

SELECT s.cas, s.id_seance, g.capacite, g.places_confirmees,
       (SELECT NVL(SUM(b.nb_places), 0) FROM v_billet_global b
        WHERE  b.id_seance = s.id_seance AND b.statut = 'CONFIRMEE') AS somme_billets
FROM   scenario_panne s JOIN v_seance_globale g ON g.id_seance = s.id_seance
ORDER  BY s.cas;

-- ------------------------------------------------ 5. Remise en état finale
-- Les fragments reviennent à l'état du script 22 (ses contrôles de
-- reconstruction restent justes). Le journal billet_en_attente est conservé.
DECLARE
  PROCEDURE nettoyer (p_lien VARCHAR2) IS
  BEGIN
    EXECUTE IMMEDIATE
      'UPDATE seance@' || p_lien || ' s
       SET    places_confirmees = (SELECT NVL(SUM(b.nb_places), 0) FROM billet@' || p_lien || ' b
                                   WHERE  b.id_seance = s.id_seance AND b.statut = ''CONFIRMEE''
                                   AND    b.id_billet < 900000000)
       WHERE  s.id_seance IN (SELECT id_seance FROM billet@' || p_lien || ' WHERE id_billet >= 900000000)';
    EXECUTE IMMEDIATE 'DELETE FROM billet@' || p_lien || ' WHERE id_billet >= 900000000';
    COMMIT;
  END;
BEGIN
  nettoyer('lk_nancy');
  nettoyer('lk_metz');
  nettoyer('lk_reims');
END;
/
DELETE FROM commande WHERE id_commande LIKE 'PANNE%';
COMMIT;
-- attendu : 378 202
SELECT COUNT(*) AS billets_tous_sites FROM v_billet_global;
