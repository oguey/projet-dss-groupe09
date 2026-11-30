-- Projet DSS - Groupe 09 - L5
-- 15 - Vue materialisee du CA mensuel par site
-- Connexion CINE09, apres les scripts L5 d'indexation.
-- Le mois correspond au debut de la seance, comme R6.
-- Executer sur la base de travail, sans transaction metier en cours (DDL).
SET SQLBLANKLINES ON
SET SERVEROUTPUT OFF
SET LINESIZE 170
SET PAGESIZE 100
SET TIMING ON
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
COLUMN ville FORMAT A18
COLUMN mois FORMAT A12
COLUMN plan_table_output FORMAT A160
COLUMN mview_name FORMAT A24
COLUMN refresh_mode FORMAT A12
COLUMN refresh_method FORMAT A12
COLUMN staleness FORMAT A12

PROMPT === 1. CA MENSUEL 2025 : CALCUL DIRECT ===
SELECT /*+ GATHER_PLAN_STATISTICS NO_REWRITE */
       s.id_cinema, c.ville, TRUNC(s.debut,'MM') AS mois,
       SUM(b.montant) AS ca_mensuel
FROM billet b
JOIN seance s ON s.id_seance = b.id_seance
JOIN cinema c ON c.id_cinema = s.id_cinema
WHERE b.statut = 'CONFIRMEE' AND c.role = 'site'
  AND s.debut >= DATE '2025-01-01'
  AND s.debut < DATE '2026-01-01'
GROUP BY s.id_cinema, c.ville, TRUNC(s.debut,'MM')
ORDER BY c.ville, mois;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL,NULL,
    'ALLSTATS LAST -MEMSTATS -PREDICATE -NOTE'));

PROMPT === 2. CREATION OU RAFRAICHISSEMENT DE LA VUE ===
SET SERVEROUTPUT ON
DECLARE
    v_nb NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM user_mviews
    WHERE mview_name = 'MV_CA_MENSUEL_SITE';
    IF v_nb = 0 THEN
        EXECUTE IMMEDIATE q'~
            CREATE MATERIALIZED VIEW mv_ca_mensuel_site
            BUILD IMMEDIATE
            REFRESH COMPLETE ON DEMAND
            DISABLE QUERY REWRITE
            AS
            SELECT s.id_cinema, c.ville, TRUNC(s.debut,'MM') AS mois,
                   SUM(b.montant) AS ca_mensuel
            FROM billet b
            JOIN seance s ON s.id_seance = b.id_seance
            JOIN cinema c ON c.id_cinema = s.id_cinema
            WHERE b.statut = 'CONFIRMEE' AND c.role = 'site'
            GROUP BY s.id_cinema, c.ville, TRUNC(s.debut,'MM')~';
        DBMS_OUTPUT.PUT_LINE('Vue materialisee creee.');
    ELSE
        DBMS_MVIEW.REFRESH('MV_CA_MENSUEL_SITE', 'C');
        DBMS_OUTPUT.PUT_LINE('Vue existante rafraichie.');
    END IF;
END;
/
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER,'MV_CA_MENSUEL_SITE');
SELECT mview_name, refresh_mode, refresh_method, staleness
FROM user_mviews WHERE mview_name = 'MV_CA_MENSUEL_SITE';
SELECT COUNT(*) AS nb_lignes_materialisees FROM mv_ca_mensuel_site;

PROMPT === 3. CA MENSUEL 2025 : LECTURE DE LA VUE ===
SET SERVEROUTPUT OFF
SELECT /*+ GATHER_PLAN_STATISTICS */
       id_cinema, ville, mois, ca_mensuel
FROM mv_ca_mensuel_site
WHERE mois >= DATE '2025-01-01' AND mois < DATE '2026-01-01'
ORDER BY ville, mois;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL,NULL,
    'ALLSTATS LAST -MEMSTATS -PREDICATE -NOTE'));

PROMPT === 4. CONTROLE D'EGALITE SUR TOUS LES MOIS ===
WITH direct_ca AS (
    SELECT s.id_cinema, c.ville, TRUNC(s.debut,'MM') AS mois,
           SUM(b.montant) AS ca_mensuel
    FROM billet b
    JOIN seance s ON s.id_seance = b.id_seance
    JOIN cinema c ON c.id_cinema = s.id_cinema
    WHERE b.statut = 'CONFIRMEE' AND c.role = 'site'
    GROUP BY s.id_cinema, c.ville, TRUNC(s.debut,'MM')
), manquantes AS (
    SELECT id_cinema, ville, mois, ca_mensuel FROM direct_ca
    MINUS
    SELECT id_cinema, ville, mois, ca_mensuel FROM mv_ca_mensuel_site
), en_trop AS (
    SELECT id_cinema, ville, mois, ca_mensuel FROM mv_ca_mensuel_site
    MINUS
    SELECT id_cinema, ville, mois, ca_mensuel FROM direct_ca
)
SELECT (SELECT COUNT(*) FROM manquantes) +
       (SELECT COUNT(*) FROM en_trop) AS nb_ecarts
FROM dual;

PROMPT === 5. RECONSTITUTION DE R6 : TRIMESTRES ET CUMUL 2025 ===
WITH trimestriel AS (
    SELECT ville, TRUNC(mois,'Q') AS trimestre, SUM(ca_mensuel) AS ca_trimestre
    FROM mv_ca_mensuel_site
    WHERE mois >= DATE '2025-01-01' AND mois < DATE '2026-01-01'
    GROUP BY ville, TRUNC(mois,'Q')
)
SELECT ville, TO_CHAR(trimestre,'YYYY-"T"Q') AS trimestre,
       ca_trimestre,
       SUM(ca_trimestre) OVER (PARTITION BY ville ORDER BY trimestre
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS ca_cumule
FROM trimestriel
ORDER BY ville, trimestriel.trimestre;

-- Rafraichissement apres de nouvelles ventes (hors transaction metier) :
-- EXEC DBMS_MVIEW.REFRESH('MV_CA_MENSUEL_SITE','C');
-- Le script ne modifie pas les billets ou les seances.
WHENEVER SQLERROR CONTINUE
