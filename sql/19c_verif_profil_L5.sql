-- Projet DSS - Groupe 09 - L5 securite
-- 19c : verifications pour le compte connecte. Appele par 19b apres chaque CONNECT,
-- ne pas executer seul (utilise les valeurs attendues definies par 19b).
-- Lectures : nombre de lignes vu par le compte, ou refus attendu.
-- Ecritures : instructions sans effet (WHERE 1 = 0) qui doivent etre refusees ; ROLLBACK final.
-- Vente : PKG_VENTE_GROUPEE ne doit pas etre visible (aucun EXECUTE accorde).
SET SERVEROUTPUT ON FORMAT WRAPPED
SET VERIFY OFF
DECLARE
    c_refus CONSTANT NUMBER := -1;
    v_user  VARCHAR2(128) := SYS_CONTEXT('USERENV','SESSION_USER');
    v_site  NUMBER;
    v_ok    PLS_INTEGER := 0;
    v_ko    PLS_INTEGER := 0;

    PROCEDURE verdict(p_test VARCHAR2, p_attendu VARCHAR2, p_obtenu VARCHAR2) IS
    BEGIN
        IF p_attendu = p_obtenu THEN
            v_ok := v_ok + 1;
            DBMS_OUTPUT.PUT_LINE(RPAD('  OK', 8) || RPAD(p_test, 34) || p_obtenu);
        ELSE
            v_ko := v_ko + 1;
            DBMS_OUTPUT.PUT_LINE(RPAD('  ECHEC', 8) || RPAD(p_test, 34) || p_obtenu
                || '  (attendu : ' || p_attendu || ')');
        END IF;
    END;

    FUNCTION libelle(p_nb NUMBER) RETURN VARCHAR2 IS
    BEGIN
        RETURN CASE WHEN p_nb = c_refus THEN 'refus' ELSE TO_CHAR(p_nb) END;
    END;

    -- Lecture : compte les lignes ; tout refus de droit est ramene a "refus".
    PROCEDURE lire(p_test VARCHAR2, p_sql VARCHAR2, p_attendu NUMBER) IS
        v_nb NUMBER;
    BEGIN
        EXECUTE IMMEDIATE p_sql INTO v_nb;
        verdict(p_test, libelle(p_attendu), TO_CHAR(v_nb));
    EXCEPTION WHEN OTHERS THEN
        IF SQLCODE IN (-942, -1031, -41900) THEN
            verdict(p_test, libelle(p_attendu), 'refus');
            DBMS_OUTPUT.PUT_LINE(RPAD(' ', 42) || 'ORA' || TO_CHAR(SQLCODE, 'S00000'));
        ELSE
            verdict(p_test, libelle(p_attendu), SQLERRM);
        END IF;
    END;

    -- Ecriture : doit toujours etre refusee pour les comptes metier.
    PROCEDURE ecrire(p_test VARCHAR2, p_sql VARCHAR2) IS
    BEGIN
        EXECUTE IMMEDIATE p_sql;
        verdict(p_test, 'refus', 'acceptee');
    EXCEPTION WHEN OTHERS THEN
        IF SQLCODE IN (-942, -1031, -41900) THEN
            verdict(p_test, 'refus', 'refus');
            DBMS_OUTPUT.PUT_LINE(RPAD(' ', 42) || 'ORA' || TO_CHAR(SQLCODE, 'S00000'));
        ELSE
            verdict(p_test, 'refus', SQLERRM);
        END IF;
    END;

    -- Droits de lecture attendus par compte (c_refus = aucun droit).
    FUNCTION attendu(p_objet VARCHAR2) RETURN NUMBER IS
    BEGIN
        IF v_user = 'CINE09_DIRECTION' THEN
            RETURN CASE p_objet WHEN 'CINEMA' THEN &nb_cinema WHEN 'SEANCE' THEN &nb_seance
                WHEN 'BILLET' THEN &nb_billet WHEN 'MV_CA_MENSUEL_SITE' THEN &nb_mv
                ELSE c_refus END;
        ELSIF v_user = 'CINE09_AUDITEUR' THEN
            RETURN CASE p_objet WHEN 'JOURNAL_AUDIT' THEN &nb_audit ELSE c_refus END;
        ELSIF v_user = 'CINE09_GUICHET_NANCY' THEN
            RETURN CASE p_objet WHEN 'CINEMA' THEN 1 WHEN 'SEANCE' THEN &nb_seance_2
                ELSE c_refus END;
        ELSE -- responsables de site
            RETURN CASE p_objet WHEN 'CINEMA' THEN 1
                WHEN 'SEANCE' THEN CASE v_site WHEN 2 THEN &nb_seance_2 WHEN 3 THEN &nb_seance_3 ELSE &nb_seance_4 END
                WHEN 'BILLET' THEN CASE v_site WHEN 2 THEN &nb_billet_2 WHEN 3 THEN &nb_billet_3 ELSE &nb_billet_4 END
                ELSE c_refus END;
        END IF;
    END;
BEGIN
    v_site := CASE v_user WHEN 'CINE09_RESP_NANCY' THEN 2 WHEN 'CINE09_GUICHET_NANCY' THEN 2
                          WHEN 'CINE09_RESP_METZ' THEN 3 WHEN 'CINE09_RESP_REIMS' THEN 4 END;
    DBMS_OUTPUT.PUT_LINE('--- ' || v_user || ' (proxy : '
        || NVL(SYS_CONTEXT('USERENV','PROXY_USER'), 'aucun') || ', site : '
        || NVL(TO_CHAR(v_site), 'tous / aucun') || ')');
    IF v_user NOT IN ('CINE09_DIRECTION','CINE09_RESP_NANCY','CINE09_RESP_METZ',
                      'CINE09_RESP_REIMS','CINE09_GUICHET_NANCY','CINE09_AUDITEUR') THEN
        RAISE_APPLICATION_ERROR(-20198, 'Compte inattendu : la connexion par proxy a echoue.');
    END IF;

    FOR o IN (SELECT column_value AS objet FROM TABLE(sys.odcivarchar2list(
                'CINEMA','SEANCE','BILLET','SPECTATEUR','MV_CA_MENSUEL_SITE','JOURNAL_AUDIT'))) LOOP
        lire('SELECT ' || o.objet, 'SELECT COUNT(*) FROM cine09.' || o.objet, attendu(o.objet));
    END LOOP;

    -- Etancheite : aucune ligne d'un autre site ne doit etre visible.
    IF v_site IS NOT NULL THEN
        lire('SEANCE hors site', 'SELECT COUNT(*) FROM cine09.seance WHERE id_cinema <> ' || v_site,
             CASE WHEN attendu('SEANCE') = c_refus THEN c_refus ELSE 0 END);
        lire('BILLET hors site', 'SELECT COUNT(*) FROM cine09.billet b WHERE NOT EXISTS '
             || '(SELECT 1 FROM cine09.seance s WHERE s.id_seance = b.id_seance AND s.id_cinema = '
             || v_site || ')',
             CASE WHEN attendu('BILLET') = c_refus THEN c_refus ELSE 0 END);
    END IF;

    ecrire('UPDATE SEANCE', 'UPDATE cine09.seance SET capacite = capacite WHERE 1 = 0');
    ecrire('DELETE BILLET', 'DELETE FROM cine09.billet WHERE 1 = 0');
    ecrire('UPDATE JOURNAL_AUDIT', 'UPDATE cine09.journal_audit SET utilisateur = utilisateur WHERE 1 = 0');
    -- Vente : le package ne doit meme pas etre visible (aucun EXECUTE accorde).
    lire('PKG_VENTE_GROUPEE visible', 'SELECT COUNT(*) FROM all_objects WHERE owner = ''CINE09'''
         || ' AND object_name = ''PKG_VENTE_GROUPEE''', 0);

    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('BILAN ' || v_user || ' : ' || v_ok || ' OK, ' || v_ko || ' ECHEC');
END;
/
