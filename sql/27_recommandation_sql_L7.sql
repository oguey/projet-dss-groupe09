-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 27 · L7 · La recommandation de Neo4j, écrite en SQL (comparaison mesurée)
-- Connexion : CINE09 (cine09 / cine09)
--
-- Même règle que nosql/L7_neo4j_2_recommander.cypher : spectateur 1195,
-- date de référence 10/12/2026, proches choisis parmi les spectateurs
-- rattachés à Metz (le graphe Neo4j ne contient que ce site).
-- Mesure : lectures logiques (Buffers) et temps, par GATHER_PLAN_STATISTICS.
-- =====================================================================

SET LINESIZE 200
SET PAGESIZE 100
SET TIMING ON
ALTER SESSION SET statistics_level = ALL;

VARIABLE sp NUMBER
EXEC :sp := 1195

COLUMN debut FORMAT A16
SELECT /*+ GATHER_PLAN_STATISTICS */ r.id_seance AS seance, s.code_categorie AS categorie,
       c.nom AS cinema, TO_CHAR(s.debut, 'YYYY-MM-DD HH24:MI') AS debut,
       s.capacite - s.places_confirmees AS libres, r.proches, r.score
FROM (
  SELECT v.id_seance, COUNT(*) AS proches, SUM(p.communes) AS score
  FROM (
    -- 1. les 50 spectateurs de Metz ayant le plus de séances passées en commun
    SELECT b2.id_spectateur, COUNT(DISTINCT b2.id_seance) AS communes
    FROM   billet b2
    JOIN   spectateur pr ON pr.id_spectateur = b2.id_spectateur AND pr.id_cinema = 3
    WHERE  b2.statut = 'CONFIRMEE' AND b2.id_spectateur <> :sp
    AND    b2.id_seance IN (SELECT b.id_seance FROM billet b JOIN seance sv ON sv.id_seance = b.id_seance
                            WHERE b.id_spectateur = :sp AND b.statut = 'CONFIRMEE'
                            AND sv.debut < TIMESTAMP '2026-12-10 00:00:00')
    GROUP  BY b2.id_spectateur
    ORDER  BY communes DESC, b2.id_spectateur
    FETCH FIRST 50 ROWS ONLY
  ) p
  -- 2. les séances à venir qu'ils ont réservées
  JOIN (SELECT DISTINCT id_spectateur, id_seance FROM billet WHERE statut = 'CONFIRMEE') v
    ON v.id_spectateur = p.id_spectateur
  GROUP BY v.id_seance
) r
JOIN seance s ON s.id_seance = r.id_seance
JOIN cinema c ON c.id_cinema = s.id_cinema
WHERE s.debut >= TIMESTAMP '2026-12-10 00:00:00'
AND   s.capacite - s.places_confirmees > 0
AND   NOT EXISTS (SELECT 1 FROM billet bx WHERE bx.id_spectateur = :sp
                  AND bx.id_seance = r.id_seance AND bx.statut = 'CONFIRMEE')
ORDER BY r.score DESC, r.id_seance
FETCH FIRST 10 ROWS ONLY;

-- Lectures logiques de la requête précédente (ligne Id 0 : total)
SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'IOSTATS LAST'))
WHERE  plan_table_output LIKE '%Id %' OR plan_table_output LIKE '|   0 %'
   OR  plan_table_output LIKE '%SQL_ID%';
EXIT
