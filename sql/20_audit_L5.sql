-- DSS Groupe 09 - L5 - Audit Oracle unifie (distinct du journal L4)
-- SYS dans FREEPDB1. Ne donne aucun droit aux comptes metier.
SET SQLBLANKLINES ON
SET LINESIZE 150
SET PAGESIZE 100
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
DECLARE
 v_nb NUMBER;
BEGIN
 IF SYS_CONTEXT('USERENV','SESSION_USER') <> 'SYS' OR SYS_CONTEXT('USERENV','CON_NAME') <> 'FREEPDB1' THEN
   RAISE_APPLICATION_ERROR(-20200,'Executer en SYS dans FREEPDB1');
 END IF;
 SELECT COUNT(*) INTO v_nb FROM audit_unified_policies WHERE policy_name='CINE09_AUDIT_L5';
 IF v_nb=0 THEN
   EXECUTE IMMEDIATE 'CREATE AUDIT POLICY CINE09_AUDIT_L5 ACTIONS SELECT ON CINE09.BILLET, SELECT ON CINE09.SPECTATEUR, UPDATE ON CINE09.SEANCE, INSERT ON CINE09.BILLET, UPDATE ON CINE09.BILLET, DELETE ON CINE09.BILLET';
 END IF;
END;
/
AUDIT POLICY CINE09_AUDIT_L5;
COLUMN policy_name FORMAT A25
COLUMN entity_name FORMAT A25
SELECT policy_name, enabled_option, entity_name, success, failure FROM audit_unified_enabled_policies WHERE policy_name='CINE09_AUDIT_L5';
PROMPT === Test de lecture autorisee SYS, sans affichage de donnees personnelles ===
SELECT COUNT(*) AS nb_billets FROM cine09.billet;
COLUMN dbusername FORMAT A20
COLUMN action_name FORMAT A15
COLUMN object_name FORMAT A20
SELECT dbusername, action_name, object_name, return_code FROM unified_audit_trail WHERE object_schema='CINE09' AND unified_audit_policies LIKE '%CINE09_AUDIT_L5%' ORDER BY event_timestamp DESC FETCH FIRST 15 ROWS ONLY;
PROMPT === Verifier la presence de la trace SELECT et le code 0 ===
WHENEVER SQLERROR CONTINUE NONE
