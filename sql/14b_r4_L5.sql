-- Groupe 09 - L5 - R4 : division relationnelle
-- Connexion CINE09. Index L5 conserves visibles.
-- La requete a double NOT EXISTS est seulement expliquee.
SET SQLBLANKLINES ON
SET LINESIZE 180
SET PAGESIZE 100
SET TIMING ON
COLUMN PLAN_TABLE_OUTPUT FORMAT A160

PROMPT === R4 : DOUBLE NOT EXISTS - PLAN ESTIME UNIQUEMENT ===
EXPLAIN PLAN SET STATEMENT_ID = 'L5_R4_DOUBLE' FOR
SELECT COUNT(*) AS nb_spectateurs
FROM spectateur sp
WHERE NOT EXISTS (
    SELECT 1
    FROM cinema c
    WHERE c.role = 'site'
      AND NOT EXISTS (
          SELECT 1
          FROM billet b JOIN seance s
            ON s.id_seance = b.id_seance
          WHERE b.id_spectateur = sp.id_spectateur
            AND b.statut = 'CONFIRMEE'
            AND s.id_cinema = c.id_cinema
      )
);

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(
    NULL, 'L5_R4_DOUBLE', 'TYPICAL'));

PROMPT === R4 : DIVISION PAR COMPTAGE - EXECUTION REELLE ===
SELECT /*+ GATHER_PLAN_STATISTICS */ COUNT(*) AS nb_spectateurs
FROM (
    SELECT b.id_spectateur
    FROM billet b
    JOIN seance s ON s.id_seance = b.id_seance
    JOIN cinema c ON c.id_cinema = s.id_cinema
    WHERE b.statut = 'CONFIRMEE' AND c.role = 'site'
    GROUP BY b.id_spectateur
    HAVING COUNT(DISTINCT s.id_cinema) = (
        SELECT COUNT(*) FROM cinema WHERE role = 'site'
    )
);

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(
    NULL, NULL, 'ALLSTATS LAST'));
