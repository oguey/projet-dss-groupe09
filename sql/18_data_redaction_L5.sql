-- Projet DSS - Groupe 09 - L5 securite
-- 18 : masquage dynamique des coordonnees
-- Executer en SYS AS SYSDBA dans FREEPDB1.
-- Aucun mot de passe, aucune modification des donnees, aucun nouveau GRANT.
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET LINESIZE 150
SET PAGESIZE 100
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

PROMPT === 1. PREREQUIS ===
DECLARE
    v_nb NUMBER;
BEGIN
    IF SYS_CONTEXT('USERENV','SESSION_USER') <> 'SYS'
       OR SYS_CONTEXT('USERENV','CON_NAME') <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(-20180, 'Executer en SYS dans FREEPDB1.');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM dba_users
    WHERE username IN ('CINE09_DIRECTION','CINE09_RESP_NANCY',
        'CINE09_RESP_METZ','CINE09_RESP_REIMS','CINE09_GUICHET_NANCY',
        'CINE09_AUDITEUR') AND account_status LIKE '%LOCKED%';
    IF v_nb <> 6 THEN
        RAISE_APPLICATION_ERROR(-20181, 'Les six comptes doivent rester verrouilles.');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM dba_policies
    WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR'
      AND policy_name = 'VPD_SPECTATEUR_L5' AND sel = 'YES' AND enable = 'YES';
    IF v_nb <> 1 THEN
        RAISE_APPLICATION_ERROR(-20182, 'VPD SPECTATEUR absente ou inactive.');
    END IF;
END;
/

PROMPT === 2. POLITIQUE DE MASQUAGE ===
DECLARE
    v_nb NUMBER;
    v_nom VARCHAR2(128);
    v_expr CONSTANT VARCHAR2(4000) :=
        'SYS_CONTEXT(''USERENV'',''SESSION_USER'') <> ''CINE09''';
    -- ADD_COLUMN reutilise l expression existante de la politique.
    -- Ne pas fournir expression ici (ORA-28095).
    PROCEDURE ajouter_colonne(p_col VARCHAR2) IS
        v_count NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_count FROM sys.redaction_columns
        WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR'
          AND column_name = p_col;
        IF v_count = 0 THEN
            SYS.DBMS_REDACT.ALTER_POLICY(
                object_schema => 'CINE09', object_name => 'SPECTATEUR',
                policy_name => 'REDACT_CONTACT_L5',
                action => SYS.DBMS_REDACT.ADD_COLUMN,
                column_name => p_col, function_type => SYS.DBMS_REDACT.FULL);
            DBMS_OUTPUT.PUT_LINE(p_col || ' : ajoutee.');
        ELSE
            DBMS_OUTPUT.PUT_LINE(p_col || ' : deja protegee.');
        END IF;
    END;
BEGIN
    SELECT COUNT(*), MAX(policy_name) INTO v_nb, v_nom
    FROM sys.redaction_policies
    WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR';
    IF v_nb = 0 THEN
        SYS.DBMS_REDACT.ADD_POLICY(
            object_schema => 'CINE09', object_name => 'SPECTATEUR',
            column_name => 'EMAIL', policy_name => 'REDACT_CONTACT_L5',
            function_type => SYS.DBMS_REDACT.FULL, expression => v_expr,
            enable => TRUE);
        DBMS_OUTPUT.PUT_LINE('REDACT_CONTACT_L5 : creee.');
    ELSIF v_nb <> 1 OR v_nom <> 'REDACT_CONTACT_L5' THEN
        RAISE_APPLICATION_ERROR(-20183, 'Autre politique existante : controle manuel necessaire.');
    ELSE
        DBMS_OUTPUT.PUT_LINE('REDACT_CONTACT_L5 : deja existante.');
    END IF;
    ajouter_colonne('EMAIL');
    ajouter_colonne('TELEPHONE');
    SELECT COUNT(*) INTO v_nb FROM sys.redaction_policies
    WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR'
      AND policy_name = 'REDACT_CONTACT_L5' AND enable = 'YES'
      AND expression = v_expr;
    IF v_nb <> 1 THEN
        RAISE_APPLICATION_ERROR(-20184, 'Expression ou activation non conforme.');
    END IF;
    -- Le dictionnaire Oracle 26ai affiche FULL REDACTION, pas FULL.
    SELECT COUNT(*) INTO v_nb FROM sys.redaction_columns
    WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR'
      AND column_name IN ('EMAIL','TELEPHONE') AND UPPER(TRIM(function_type)) = 'FULL REDACTION';
    IF v_nb <> 2 THEN
        RAISE_APPLICATION_ERROR(-20185, 'Masquage FULL non conforme : verifier les colonnes.');
    END IF;
    SELECT COUNT(*) INTO v_nb FROM sys.redaction_expressions
    WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR'
      AND column_name IN ('EMAIL','TELEPHONE');
    IF v_nb <> 0 THEN
        RAISE_APPLICATION_ERROR(-20186, 'Expression nommee concurrente : verifier manuellement.');
    END IF;
    DBMS_OUTPUT.PUT_LINE('EMAIL et TELEPHONE : FULL, politique active.');
END;
/

PROMPT === 3. VERIFICATIONS ===
COLUMN OBJECT_NAME FORMAT A15
COLUMN POLICY_NAME FORMAT A24
COLUMN ENABLE FORMAT A6
COLUMN EXPRESSION FORMAT A65
SELECT object_name, policy_name, enable, expression
FROM sys.redaction_policies
WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR';

COLUMN COLUMN_NAME FORMAT A20
COLUMN FUNCTION_TYPE FORMAT A15
SELECT object_name, column_name, function_type
FROM sys.redaction_columns
WHERE object_owner = 'CINE09' AND object_name = 'SPECTATEUR'
ORDER BY column_name;

COLUMN USERNAME FORMAT A25
COLUMN ACCOUNT_STATUS FORMAT A20
SELECT username, account_status FROM dba_users
WHERE username IN ('CINE09_DIRECTION','CINE09_RESP_NANCY',
    'CINE09_RESP_METZ','CINE09_RESP_REIMS','CINE09_GUICHET_NANCY','CINE09_AUDITEUR')
ORDER BY username;

PROMPT === FIN : aucun droit direct sur SPECTATEUR ajoute ; tests a suivre ===
WHENEVER SQLERROR CONTINUE NONE
