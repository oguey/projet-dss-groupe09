-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 29 · L7 · La recherche d'Elasticsearch, écrite en SQL (comparaison)
-- Connexion : CINE09, en UTF-8 (le script contient des accents) :
--   docker exec -i -e NLS_LANG=AMERICAN_AMERICA.AL32UTF8 oracle-bdd sqlplus -s \
--     cine09/cine09@//localhost:1521/FREEPDB1 @/scripts/groupe_09/29_recherche_sql_L7.sql
--
-- L'internaute tape « avant premiere » (sans accent ni tiret) ; séances du
-- 10 au 31/12/2026 avec des places libres. Trois écritures SQL :
--   1. LIKE sur la saisie telle quelle
--   2. LIKE insensible aux accents et à la casse (COLLATE BINARY_AI)
--   3. égalité sur le libellé exact de la catégorie (ce qu'il faudrait deviner)
-- =====================================================================

SET LINESIZE 200
SET PAGESIZE 100
SET FEEDBACK OFF
ALTER SESSION SET statistics_level = ALL;

SELECT '1. LIKE' AS ecriture, COUNT(*) AS seances
FROM   seance s JOIN categorie cat ON cat.code_categorie = s.code_categorie
WHERE  LOWER(s.libelle || ' ' || cat.libelle) LIKE '%avant premiere%'
AND    s.debut >= DATE '2026-12-10' AND s.debut < DATE '2027-01-01'
AND    s.capacite > s.places_confirmees
UNION ALL
SELECT '2. BINARY_AI', COUNT(*)
FROM   seance s JOIN categorie cat ON cat.code_categorie = s.code_categorie
WHERE  (s.libelle || ' ' || cat.libelle) COLLATE BINARY_AI LIKE '%avant premiere%'
AND    s.debut >= DATE '2026-12-10' AND s.debut < DATE '2027-01-01'
AND    s.capacite > s.places_confirmees
UNION ALL
SELECT '3. libelle exact', COUNT(*)
FROM   seance s JOIN categorie cat ON cat.code_categorie = s.code_categorie
WHERE  cat.libelle = 'avant-première'
AND    s.debut >= DATE '2026-12-10' AND s.debut < DATE '2027-01-01'
AND    s.capacite > s.places_confirmees;

-- Facette par ville de l'écriture 3, avec les lectures logiques
SELECT /*+ GATHER_PLAN_STATISTICS */ c.ville, COUNT(*) AS seances
FROM   seance s JOIN categorie cat ON cat.code_categorie = s.code_categorie
JOIN   cinema c ON c.id_cinema = s.id_cinema
WHERE  cat.libelle = 'avant-première'
AND    s.debut >= DATE '2026-12-10' AND s.debut < DATE '2027-01-01'
AND    s.capacite > s.places_confirmees
GROUP  BY c.ville ORDER BY seances DESC;

SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'IOSTATS LAST'))
WHERE  plan_table_output LIKE '%Id %' OR plan_table_output LIKE '|   0 %'
   OR  plan_table_output LIKE '%TABLE ACCESS%';
EXIT
