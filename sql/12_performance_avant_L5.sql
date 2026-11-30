-- Projet Data Storage Systems - Groupe 09
-- Volet 4 - L5 : Performance et securite
-- 12 - Mesures avant indexation (connexion CINE09)
SET SERVEROUTPUT OFF
SET SQLBLANKLINES ON
SET LINESIZE 160
SET PAGESIZE 100
SET TIMING ON
SET AUTOTRACE OFF
COLUMN PLAN_TABLE_OUTPUT FORMAT A155

VARIABLE id_spectateur NUMBER
VARIABLE id_seance NUMBER
BEGIN
    SELECT MIN(id_spectateur) INTO :id_spectateur FROM billet;
    SELECT MIN(id_seance) INTO :id_seance
    FROM billet WHERE statut = 'CONFIRMEE';
END;
/
PRINT id_spectateur
PRINT id_seance

PROMPT === Q1 : HISTORIQUE SPECTATEUR ===
SELECT /*+ GATHER_PLAN_STATISTICS */
       id_billet, id_seance, date_billet, nb_places, montant, statut
FROM billet
WHERE id_spectateur = :id_spectateur
ORDER BY date_billet, id_billet;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

PROMPT === Q2 : CALCUL DYNAMIQUE DES PLACES ===
SELECT /*+ GATHER_PLAN_STATISTICS */
       NVL(SUM(nb_places), 0) AS places_calculees
FROM billet
WHERE id_seance = :id_seance AND statut = 'CONFIRMEE';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

PROMPT === Q3 : LECTURE DU COMPTEUR DENORMALISE ===
SELECT /*+ GATHER_PLAN_STATISTICS */ places_confirmees
FROM seance WHERE id_seance = :id_seance;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));
