-- Projet DSS - Groupe 09 - L5 securite
-- 17 : VPD, filtrage des lectures par site
-- Connexion SYS AS SYSDBA, dans FREEPDB1 uniquement.
-- Comptes de test verrouilles jusqu'aux protections et tests suivants.
-- Aucun droit DML ni EXECUTE sur le package de vente accorde ici.
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET LINESIZE 130
SET PAGESIZE 100
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
    v_nb NUMBER;
BEGIN
    IF SYS_CONTEXT('USERENV','SESSION_USER') <> 'SYS'
       OR SYS_CONTEXT('USERENV','CON_NAME') <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(-20170, 'Executer en SYS dans FREEPDB1.');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM dba_users
    WHERE username IN ('CINE09_DIRECTION','CINE09_RESP_NANCY',
        'CINE09_RESP_METZ','CINE09_RESP_REIMS','CINE09_GUICHET_NANCY',
        'CINE09_AUDITEUR') AND account_status LIKE '%LOCKED%';
    IF v_nb <> 6 THEN
        RAISE_APPLICATION_ERROR(-20171, 'Les six comptes de test doivent etre verrouilles.');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM cine09.cinema
    WHERE role = 'site' AND ((id_cinema = 2 AND ville = 'Nancy')
       OR (id_cinema = 3 AND ville = 'Metz')
       OR (id_cinema = 4 AND ville = 'Reims'));
    IF v_nb <> 3 THEN
        RAISE_APPLICATION_ERROR(-20172, 'Correspondance site/identifiant inattendue.');
    END IF;
END;
/

PROMPT === 1. FONCTION DE FILTRAGE ===
CREATE OR REPLACE FUNCTION cine09.fn_vpd_site_l5 (
    p_schema IN VARCHAR2,
    p_objet  IN VARCHAR2
) RETURN VARCHAR2 AUTHID DEFINER
IS
    v_user VARCHAR2(128) := SYS_CONTEXT('USERENV','SESSION_USER');
    v_site VARCHAR2(1);
BEGIN
    IF UPPER(p_schema) <> 'CINE09' THEN
        RETURN '1=0';
    END IF;

    CASE v_user
        WHEN 'CINE09' THEN RETURN '1=1';
        WHEN 'CINE09_DIRECTION' THEN RETURN '1=1';
        WHEN 'CINE09_RESP_NANCY' THEN v_site := '2';
        WHEN 'CINE09_GUICHET_NANCY' THEN v_site := '2';
        WHEN 'CINE09_RESP_METZ' THEN v_site := '3';
        WHEN 'CINE09_RESP_REIMS' THEN v_site := '4';
        ELSE RETURN '1=0';
    END CASE;

    CASE UPPER(p_objet)
        WHEN 'CINEMA' THEN RETURN 'id_cinema = ' || v_site;
        WHEN 'SEANCE' THEN RETURN 'id_cinema = ' || v_site;
        WHEN 'SPECTATEUR' THEN RETURN 'id_cinema = ' || v_site;
        WHEN 'BILLET' THEN
            RETURN 'id_seance IN (SELECT s.id_seance FROM CINE09.SEANCE s WHERE s.id_cinema = ' || v_site || ')';
        ELSE RETURN '1=0';
    END CASE;
END;
/
SHOW ERRORS FUNCTION cine09.fn_vpd_site_l5

DECLARE
    v_nb NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_nb FROM dba_objects
    WHERE owner = 'CINE09' AND object_name = 'FN_VPD_SITE_L5'
      AND object_type = 'FUNCTION' AND status = 'VALID';
    IF v_nb <> 1 THEN
        RAISE_APPLICATION_ERROR(-20173, 'Fonction VPD invalide.');
    END IF;
END;
/

PROMPT === 2. POLITIQUES VPD SELECT ===
DECLARE
    PROCEDURE installer(p_table VARCHAR2, p_politique VARCHAR2) IS
        v_nb NUMBER;
        v_ok NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_nb FROM dba_policies
        WHERE object_owner = 'CINE09' AND object_name = p_table
          AND policy_name = p_politique;
        IF v_nb = 0 THEN
            SYS.DBMS_RLS.ADD_POLICY(
                object_schema   => 'CINE09',
                object_name     => p_table,
                policy_name     => p_politique,
                function_schema => 'CINE09',
                policy_function => 'FN_VPD_SITE_L5',
                statement_types => 'SELECT',
                policy_type     => SYS.DBMS_RLS.DYNAMIC,
                enable          => TRUE
            );
            DBMS_OUTPUT.PUT_LINE(p_politique || ' : creee.');
        END IF;
        SELECT COUNT(*) INTO v_ok FROM dba_policies
        WHERE object_owner = 'CINE09' AND object_name = p_table
          AND policy_name = p_politique AND pf_owner = 'CINE09'
          AND package IS NULL AND function = 'FN_VPD_SITE_L5'
          AND sel = 'YES' AND enable = 'YES' AND policy_type = 'DYNAMIC';
        IF v_ok <> 1 THEN
            RAISE_APPLICATION_ERROR(-20174, 'Politique non conforme : ' || p_politique);
        END IF;
        DBMS_OUTPUT.PUT_LINE(p_politique || ' : active, conforme.');
    END;
BEGIN
    installer('CINEMA', 'VPD_CINEMA_L5');
    installer('SEANCE', 'VPD_SEANCE_L5');
    installer('SPECTATEUR', 'VPD_SPECTATEUR_L5');
    installer('BILLET', 'VPD_BILLET_L5');
END;
/

PROMPT === 3. DROITS DE LECTURE LOCAUX ===
GRANT SELECT ON cine09.seance TO cine09_r_resp_site, cine09_r_guichet;
GRANT SELECT ON cine09.billet TO cine09_r_resp_site;
-- SPECTATEUR : aucun nouveau GRANT avant Data Redaction.
-- MV_CA_MENSUEL_SITE : reste reservee a la direction.
-- Ventes : wrapper de site a traiter separement, pas de DML direct.

PROMPT === 4. VERIFICATIONS ===
COLUMN OBJECT_NAME FORMAT A15
COLUMN POLICY_NAME FORMAT A24
COLUMN PF_OWNER FORMAT A10
COLUMN FUNCTION FORMAT A20
COLUMN ENABLE FORMAT A6
COLUMN SEL FORMAT A4
SELECT object_name, policy_name, pf_owner, function, sel, enable
FROM dba_policies
WHERE object_owner = 'CINE09'
AND policy_name IN ('VPD_CINEMA_L5','VPD_SEANCE_L5',
    'VPD_SPECTATEUR_L5','VPD_BILLET_L5')
ORDER BY object_name;

COLUMN GRANTEE FORMAT A22
COLUMN TABLE_NAME FORMAT A25
COLUMN PRIVILEGE FORMAT A12
SELECT grantee, table_name, privilege FROM dba_tab_privs
WHERE owner = 'CINE09'
AND grantee IN ('CINE09_R_RESP_SITE','CINE09_R_GUICHET')
ORDER BY grantee, table_name, privilege;

COLUMN USERNAME FORMAT A24
COLUMN ACCOUNT_STATUS FORMAT A20
SELECT username, account_status FROM dba_users
WHERE username IN ('CINE09_DIRECTION','CINE09_RESP_NANCY',
    'CINE09_RESP_METZ','CINE09_RESP_REIMS','CINE09_GUICHET_NANCY','CINE09_AUDITEUR')
ORDER BY username;

PROMPT === FIN : comptes toujours verrouilles ; tests utilisateurs apres L5-18 ===
WHENEVER SQLERROR CONTINUE NONE
