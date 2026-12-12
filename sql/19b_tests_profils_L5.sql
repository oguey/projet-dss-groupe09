-- Projet DSS - Groupe 09 - L5 securite
-- 19b : tests individuels des six comptes de test (VPD, droits, refus)
-- Executer dans SQL*Plus, en SYS dans FREEPDB1, apres les scripts 16 a 20.
-- Les comptes n'ont pas de mot de passe : on s'y connecte par proxy a travers CINE09
-- (SESSION_USER = compte teste, donc la VPD et le masquage s'appliquent comme en production).
-- Le droit de proxy et le deverrouillage sont temporaires : retires en fin de script.
-- Aucune donnee personnelle affichee, aucune ecriture conservee.
-- Utilise le fichier 19c_verif_profil_L5.sql, place dans le meme dossier.
-- Le retour en SYS (section 5) se fait par authentification systeme : lancer SQL*Plus dans le conteneur.
DEFINE cnx_proxy = "/cine09@//localhost:1521/FREEPDB1"
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET LINESIZE 150
SET PAGESIZE 100
SET VERIFY OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

PROMPT === 1. PREREQUIS ===
DECLARE
    v_nb NUMBER;
BEGIN
    IF SYS_CONTEXT('USERENV','SESSION_USER') <> 'SYS'
       OR SYS_CONTEXT('USERENV','CON_NAME') <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(-20195, 'Executer en SYS dans FREEPDB1.');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM dba_policies
    WHERE object_owner = 'CINE09' AND enable = 'YES' AND sel = 'YES'
      AND policy_name IN ('VPD_CINEMA_L5','VPD_SEANCE_L5','VPD_SPECTATEUR_L5','VPD_BILLET_L5');
    IF v_nb <> 4 THEN
        RAISE_APPLICATION_ERROR(-20196, 'Les quatre politiques VPD doivent etre actives (script 17).');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM dba_tab_privs
    WHERE owner = 'CINE09' AND table_name = 'SPECTATEUR' AND grantee = 'CINE09_RESP_NANCY';
    IF v_nb <> 0 THEN
        RAISE_APPLICATION_ERROR(-20197, 'Droit temporaire de Nancy sur SPECTATEUR encore present (script 19).');
    END IF;
END;
/

PROMPT === 2. VALEURS ATTENDUES (calculees en SYS, non soumis a la VPD) ===
COLUMN nb_cinema   NEW_VALUE nb_cinema
COLUMN nb_seance   NEW_VALUE nb_seance
COLUMN nb_billet   NEW_VALUE nb_billet
COLUMN nb_mv       NEW_VALUE nb_mv
COLUMN nb_audit    NEW_VALUE nb_audit
COLUMN nb_seance_2 NEW_VALUE nb_seance_2
COLUMN nb_seance_3 NEW_VALUE nb_seance_3
COLUMN nb_seance_4 NEW_VALUE nb_seance_4
COLUMN nb_billet_2 NEW_VALUE nb_billet_2
COLUMN nb_billet_3 NEW_VALUE nb_billet_3
COLUMN nb_billet_4 NEW_VALUE nb_billet_4
SELECT (SELECT COUNT(*) FROM cine09.cinema) AS nb_cinema,
       (SELECT COUNT(*) FROM cine09.seance) AS nb_seance,
       (SELECT COUNT(*) FROM cine09.billet) AS nb_billet,
       (SELECT COUNT(*) FROM cine09.mv_ca_mensuel_site) AS nb_mv,
       (SELECT COUNT(*) FROM cine09.journal_audit) AS nb_audit
FROM dual;
SELECT SUM(CASE WHEN id_cinema = 2 THEN 1 ELSE 0 END) AS nb_seance_2,
       SUM(CASE WHEN id_cinema = 3 THEN 1 ELSE 0 END) AS nb_seance_3,
       SUM(CASE WHEN id_cinema = 4 THEN 1 ELSE 0 END) AS nb_seance_4
FROM cine09.seance;
SELECT SUM(CASE WHEN s.id_cinema = 2 THEN 1 ELSE 0 END) AS nb_billet_2,
       SUM(CASE WHEN s.id_cinema = 3 THEN 1 ELSE 0 END) AS nb_billet_3,
       SUM(CASE WHEN s.id_cinema = 4 THEN 1 ELSE 0 END) AS nb_billet_4
FROM cine09.billet b JOIN cine09.seance s ON s.id_seance = b.id_seance;
COLUMN debut_tests NEW_VALUE debut_tests
SELECT TO_CHAR(SYS_EXTRACT_UTC(SYSTIMESTAMP), 'YYYY-MM-DD HH24:MI:SS') AS debut_tests FROM dual;

-- A partir d'ici, une erreur ne doit pas interrompre le script : la fermeture (section 5) doit s'executer.
WHENEVER SQLERROR CONTINUE NONE

PROMPT === 3. OUVERTURE TEMPORAIRE (proxy a travers CINE09) ===
BEGIN
    FOR c IN (SELECT username FROM dba_users
              WHERE username IN ('CINE09_DIRECTION','CINE09_RESP_NANCY','CINE09_RESP_METZ',
                  'CINE09_RESP_REIMS','CINE09_GUICHET_NANCY','CINE09_AUDITEUR')) LOOP
        EXECUTE IMMEDIATE 'ALTER USER ' || c.username || ' GRANT CONNECT THROUGH CINE09';
        EXECUTE IMMEDIATE 'ALTER USER ' || c.username || ' ACCOUNT UNLOCK';
    END LOOP;
END;
/


PROMPT === 4. TESTS PAR COMPTE ===
CONNECT cine09[CINE09_DIRECTION]&cnx_proxy
@@19c_verif_profil_L5.sql
CONNECT cine09[CINE09_RESP_NANCY]&cnx_proxy
@@19c_verif_profil_L5.sql
CONNECT cine09[CINE09_RESP_METZ]&cnx_proxy
@@19c_verif_profil_L5.sql
CONNECT cine09[CINE09_RESP_REIMS]&cnx_proxy
@@19c_verif_profil_L5.sql
CONNECT cine09[CINE09_GUICHET_NANCY]&cnx_proxy
@@19c_verif_profil_L5.sql
CONNECT cine09[CINE09_AUDITEUR]&cnx_proxy
@@19c_verif_profil_L5.sql

PROMPT === 5. FERMETURE : retrait du proxy, comptes reverrouilles ===
CONNECT / AS SYSDBA
ALTER SESSION SET CONTAINER = FREEPDB1;
SET SERVEROUTPUT ON
BEGIN
    FOR c IN (SELECT username FROM dba_users
              WHERE username IN ('CINE09_DIRECTION','CINE09_RESP_NANCY','CINE09_RESP_METZ',
                  'CINE09_RESP_REIMS','CINE09_GUICHET_NANCY','CINE09_AUDITEUR')) LOOP
        EXECUTE IMMEDIATE 'ALTER USER ' || c.username || ' REVOKE CONNECT THROUGH CINE09';
        EXECUTE IMMEDIATE 'ALTER USER ' || c.username || ' ACCOUNT LOCK';
    END LOOP;
END;
/
COLUMN username FORMAT A24
COLUMN account_status FORMAT A20
COLUMN authentication_type FORMAT A15
SELECT username, account_status, authentication_type FROM dba_users
WHERE username IN ('CINE09_DIRECTION','CINE09_RESP_NANCY','CINE09_RESP_METZ',
    'CINE09_RESP_REIMS','CINE09_GUICHET_NANCY','CINE09_AUDITEUR')
ORDER BY username;
PROMPT Droits de proxy restants (attendu 0) :
SELECT COUNT(*) AS nb_proxy FROM proxy_users WHERE proxy = 'CINE09';

PROMPT === 6. TRACES DE L'AUDIT UNIFIE PENDANT LES TESTS ===
COLUMN dbusername FORMAT A22
COLUMN dbproxy_username FORMAT A10
COLUMN action_name FORMAT A10
COLUMN object_name FORMAT A12
SELECT dbusername, dbproxy_username, action_name, object_name, return_code, COUNT(*) AS nb
FROM unified_audit_trail
WHERE unified_audit_policies LIKE '%CINE09_AUDIT_L5%'
  AND event_timestamp_utc >= TO_TIMESTAMP('&debut_tests', 'YYYY-MM-DD HH24:MI:SS')
  AND dbusername LIKE 'CINE09\_%' ESCAPE '\'
GROUP BY dbusername, dbproxy_username, action_name, object_name, return_code
ORDER BY dbusername, action_name, object_name;
PROMPT === FIN : chaque compte doit afficher BILAN ... 0 ECHEC ===
