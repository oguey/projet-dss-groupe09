-- DSS Groupe 09 - L5 - controle final de configuration et fermeture Nancy
-- Executer en SYS dans FREEPDB1, apres fermeture de la session Nancy.
SET SQLBLANKLINES ON
SET LINESIZE 150
SET PAGESIZE 100
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
BEGIN
 IF SYS_CONTEXT('USERENV','SESSION_USER') <> 'SYS' OR SYS_CONTEXT('USERENV','CON_NAME') <> 'FREEPDB1' THEN
   RAISE_APPLICATION_ERROR(-20190,'Executer en SYS dans FREEPDB1');
 END IF;
END;
/
ALTER USER CINE09_RESP_NANCY ACCOUNT LOCK;
ALTER USER CINE09_RESP_NANCY NO AUTHENTICATION;
COLUMN username FORMAT A24
COLUMN account_status FORMAT A20
COLUMN authentication_type FORMAT A15
PROMPT === Comptes de test ===
SELECT username, account_status, authentication_type FROM dba_users
WHERE username IN ('CINE09_RESP_NANCY','CINE09_RESP_METZ','CINE09_RESP_REIMS','CINE09_DIRECTION','CINE09_GUICHET_NANCY','CINE09_AUDITEUR') ORDER BY username;
PROMPT === Privilege temporaire Nancy : attendu 0 ===
SELECT COUNT(*) AS nb_grants_temporaires FROM dba_tab_privs WHERE owner='CINE09' AND table_name='SPECTATEUR' AND grantee='CINE09_RESP_NANCY' AND privilege='SELECT';
COLUMN object_name FORMAT A20
COLUMN policy_name FORMAT A25
PROMPT === Quatre politiques VPD ===
SELECT object_name, policy_name, sel, enable FROM dba_policies WHERE object_owner='CINE09' AND policy_name IN ('VPD_BILLET_L5','VPD_CINEMA_L5','VPD_SEANCE_L5','VPD_SPECTATEUR_L5') ORDER BY object_name;
COLUMN column_name FORMAT A20
COLUMN function_type FORMAT A25
PROMPT === Deux colonnes masquees ===
SELECT object_name, column_name, function_type FROM sys.redaction_columns WHERE object_owner='CINE09' AND object_name='SPECTATEUR' ORDER BY column_name;
PROMPT === Donnees metier et integrite ===
SELECT 'BILLET' AS objet, COUNT(*) AS total FROM cine09.billet UNION ALL SELECT 'COMMANDE', COUNT(*) FROM cine09.commande UNION ALL SELECT 'SEANCE', COUNT(*) FROM cine09.seance;
SELECT COUNT(*) AS nb_surcapacites FROM cine09.seance WHERE places_confirmees > capacite;
SELECT COUNT(*) AS ecarts_places FROM cine09.seance s LEFT JOIN (SELECT id_seance,SUM(nb_places) AS places FROM cine09.billet WHERE statut='CONFIRMEE' GROUP BY id_seance) b ON b.id_seance=s.id_seance WHERE s.places_confirmees <> NVL(b.places,0) OR s.places_confirmees IS NULL;
PROMPT === FIN : verifier les valeurs affichees ===
WHENEVER SQLERROR CONTINUE NONE
