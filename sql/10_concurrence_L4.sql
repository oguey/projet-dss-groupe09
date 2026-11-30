-- Projet DSS - Groupe 09 - L4 : test reproductible de concurrence
-- Connexion CINE09, Oracle 26ai, base locale uniquement.
-- Prerequis : scripts 01 a 09 executes ; aucune autre vente sur les fixtures.
-- Utilisation depuis SQL*Plus (deux sessions distinctes A et B) :
-- A : @/scripts/groupe_09/10_concurrence_L4.sql PREP
-- A : COMMIT; (uniquement si PREP a reussi)
-- A : @/scripts/groupe_09/10_concurrence_L4.sql A
-- B : @/scripts/groupe_09/10_concurrence_L4.sql B (doit attendre)
-- A : SELECT sid, blocking_session, event, state FROM v$session
--     WHERE sid IN (<SID_A>, <SID_B>); -- remplacer les SID
-- A : COMMIT;
-- B : doit recevoir ORA-20010 ; puis ROLLBACK;
-- A : @/scripts/groupe_09/10_concurrence_L4.sql CHECK
-- A : @/scripts/groupe_09/10_concurrence_L4.sql CLEAN
-- A : COMMIT; (uniquement si CLEAN a reussi)
-- A : @/scripts/groupe_09/10_concurrence_L4.sql FINAL
-- En cas d'erreur inattendue, ne pas valider ; verifier et ROLLBACK.
-- Le script ne fait aucun COMMIT. Les traces d'audit valides sont conservees.

SET AUTOCOMMIT OFF
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET VERIFY OFF

DECLARE
    v_mode VARCHAR2(20) := UPPER('&1');
    v_site1 NUMBER;
    v_site2 NUMBER;
    v_payeur NUMBER;
    v_nb NUMBER;
    v_p1 NUMBER;
    v_p2 NUMBER;
    PROCEDURE verifier(p_ok BOOLEAN, p_message VARCHAR2) IS
    BEGIN
        IF p_ok IS NULL OR NOT p_ok THEN
            RAISE_APPLICATION_ERROR(-20990, p_message);
        END IF;
    END;
BEGIN
    SAVEPOINT concurrence_l4;
    DBMS_OUTPUT.PUT_LINE('Mode ' || v_mode || ' - SID ' ||
        SYS_CONTEXT('USERENV', 'SID'));

    IF v_mode = 'PREP' THEN
        SELECT COUNT(*) INTO v_nb FROM seance
        WHERE id_seance IN (99000001, 99000002);
        verifier(v_nb = 0, 'Identifiants de seance deja utilises.');
        SELECT COUNT(*) INTO v_nb FROM commande
        WHERE id_commande IN ('L4CONCA', 'L4CONCB');
        verifier(v_nb = 0, 'Identifiants de commande deja utilises.');
        SELECT MIN(id_cinema), MAX(id_cinema) INTO v_site1, v_site2
        FROM cinema WHERE role = 'site';
        verifier(v_site1 <> v_site2, 'Deux sites distincts requis.');
        INSERT INTO seance (id_seance, libelle, code_categorie, id_cinema,
            debut, duree_minutes, capacite, prix_unitaire, places_confirmees)
        VALUES (99000001, 'TEST CONCURRENCE A', 'AVP', v_site1,
            SYSDATE+7, 120, 2, 10, 0);
        INSERT INTO seance (id_seance, libelle, code_categorie, id_cinema,
            debut, duree_minutes, capacite, prix_unitaire, places_confirmees)
        VALUES (99000002, 'TEST CONCURRENCE B', 'AVP', v_site2,
            SYSDATE+7, 120, 10, 10, 0);
        DBMS_OUTPUT.PUT_LINE('Preparation reussie. Executer COMMIT.');

    ELSIF v_mode = 'A' THEN
        SELECT MIN(id_spectateur) INTO v_payeur FROM spectateur;
        pkg_vente_groupee.vendre('L4CONCA', v_payeur,
            SYS.ODCINUMBERLIST(99000001,99000002),
            SYS.ODCINUMBERLIST(2,1));
        DBMS_OUTPUT.PUT_LINE('A : vente en cours. NE PAS COMMIT avant B.');

    ELSIF v_mode = 'B' THEN
        SELECT MAX(id_spectateur) INTO v_payeur FROM spectateur;
        pkg_vente_groupee.vendre('L4CONCB', v_payeur,
            SYS.ODCINUMBERLIST(99000001,99000002),
            SYS.ODCINUMBERLIST(1,1));
        RAISE_APPLICATION_ERROR(-20991, 'B aurait du etre refuse apres COMMIT de A.');

    ELSIF v_mode = 'CHECK' THEN
        SELECT COUNT(*) INTO v_nb FROM commande
        WHERE id_commande = 'L4CONCA';
        verifier(v_nb = 1, 'Commande A absente.');
        SELECT COUNT(*) INTO v_nb FROM commande
        WHERE id_commande = 'L4CONCB';
        verifier(v_nb = 0, 'Commande B presente.');
        SELECT COUNT(*) INTO v_nb FROM billet
        WHERE id_commande = 'L4CONCA' AND statut = 'CONFIRMEE'
          AND id_seance IN (99000001,99000002);
        verifier(v_nb = 2, 'Nombre de billets A incorrect.');
        SELECT places_confirmees INTO v_p1 FROM seance WHERE id_seance=99000001;
        SELECT places_confirmees INTO v_p2 FROM seance WHERE id_seance=99000002;
        verifier(v_p1=2 AND v_p2=1, 'Compteurs incorrects.');
        DBMS_OUTPUT.PUT_LINE('CHECK OK : A seule, 2 billets, occupation 2/2 et 1/10.');

    ELSIF v_mode = 'CLEAN' THEN
        SELECT COUNT(*) INTO v_nb FROM seance WHERE
            (id_seance=99000001 AND libelle='TEST CONCURRENCE A') OR
            (id_seance=99000002 AND libelle='TEST CONCURRENCE B');
        verifier(v_nb = 2, 'Fixtures non identifiees ; nettoyage refuse.');
        SELECT COUNT(*) INTO v_nb FROM billet
        WHERE (id_seance IN (99000001,99000002) AND
               (id_commande IS NULL OR id_commande NOT IN ('L4CONCA','L4CONCB')))
           OR (id_commande IN ('L4CONCA','L4CONCB') AND
               id_seance NOT IN (99000001,99000002));
        verifier(v_nb=0, 'Billets hors perimetre ; nettoyage refuse.');
        DELETE FROM billet WHERE id_commande IN ('L4CONCA','L4CONCB')
            AND id_seance IN (99000001,99000002);
        DBMS_OUTPUT.PUT_LINE('Billets supprimes : ' || SQL%ROWCOUNT);
        DELETE FROM commande WHERE id_commande IN ('L4CONCA','L4CONCB');
        DBMS_OUTPUT.PUT_LINE('Commandes supprimees : ' || SQL%ROWCOUNT);
        DELETE FROM seance WHERE
            (id_seance=99000001 AND libelle='TEST CONCURRENCE A') OR
            (id_seance=99000002 AND libelle='TEST CONCURRENCE B');
        verifier(SQL%ROWCOUNT=2, 'Nettoyage des seances incomplet.');
        DBMS_OUTPUT.PUT_LINE('Nettoyage reussi. Executer COMMIT.');

    ELSIF v_mode = 'FINAL' THEN
        SELECT COUNT(*) INTO v_nb FROM billet;
        DBMS_OUTPUT.PUT_LINE('Billets : ' || v_nb);
        SELECT COUNT(*) INTO v_nb FROM commande;
        DBMS_OUTPUT.PUT_LINE('Commandes : ' || v_nb);
        SELECT COUNT(*) INTO v_nb FROM seance;
        DBMS_OUTPUT.PUT_LINE('Seances : ' || v_nb);
        SELECT COUNT(*) INTO v_nb FROM seance WHERE places_confirmees > capacite;
        verifier(v_nb=0, 'Surcapacite detectee.');
        DBMS_OUTPUT.PUT_LINE('Surcapacites : ' || v_nb);
        SELECT COUNT(*) INTO v_nb FROM seance s LEFT JOIN
            (SELECT id_seance, SUM(nb_places) AS places FROM billet
             WHERE statut='CONFIRMEE' GROUP BY id_seance) b
             ON b.id_seance=s.id_seance
        WHERE s.places_confirmees IS NULL OR s.places_confirmees <> NVL(b.places,0);
        verifier(v_nb=0, 'Ecart de compteur detecte.');
        DBMS_OUTPUT.PUT_LINE('Ecarts de places : ' || v_nb);
    ELSE
        RAISE_APPLICATION_ERROR(-20992, 'Mode inconnu : PREP/A/B/CHECK/CLEAN/FINAL.');
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO concurrence_l4;
        RAISE;
END;
/
