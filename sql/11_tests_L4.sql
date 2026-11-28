
-- =====================================================
-- Projet Data Storage Systems - Groupe 09
-- Volet 3 - L4 : Fiabilite
-- 11 - Tests fonctionnels de vente groupee
-- =====================================================

SET SERVEROUTPUT ON
SET SQLBLANKLINES ON

DECLARE
    v_site1 NUMBER;
    v_site2 NUMBER;
    v_seance1 NUMBER;
    v_seance2 NUMBER;
    v_payeur NUMBER;
    v_nb NUMBER;
    v_places1 NUMBER;
    v_places2 NUMBER;
    v_audit_initial NUMBER;
    v_audit_final NUMBER;

    PROCEDURE verifier (
        p_condition BOOLEAN,
        p_message VARCHAR2
    ) IS
    BEGIN
        IF p_condition IS NULL OR NOT p_condition THEN
            RAISE_APPLICATION_ERROR(-20999, p_message);
        END IF;
    END;

BEGIN

    SAVEPOINT test_l4_global;

    -- =============================================
    -- 1. Preparation des donnees de test
    -- =============================================

    SELECT MIN(id_cinema), MAX(id_cinema)
    INTO v_site1, v_site2
    FROM cinema
    WHERE role = 'site';

    verifier(
        v_site1 <> v_site2,
        'Deux sites distincts sont necessaires.'
    );

    SELECT MAX(id_seance) + 1
    INTO v_seance1
    FROM seance;

    v_seance2 := v_seance1 + 1;

    SELECT MIN(id_spectateur)
    INTO v_payeur
    FROM spectateur;

    SELECT COUNT(*)
    INTO v_nb
    FROM commande
    WHERE id_commande IN ('L4TESTOK', 'L4TESTKO');

    verifier(
        v_nb = 0,
        'Identifiants de test deja utilises.'
    );

    INSERT INTO seance (
        id_seance,
        libelle,
        code_categorie,
        id_cinema,
        debut,
        duree_minutes,
        capacite,
        prix_unitaire,
        places_confirmees
    )
    VALUES (
        v_seance1,
        'TEST L4 - Seance A',
        'AVP',
        v_site1,
        SYSDATE + 7,
        120,
        5,
        10,
        0
    );

    INSERT INTO seance (
        id_seance,
        libelle,
        code_categorie,
        id_cinema,
        debut,
        duree_minutes,
        capacite,
        prix_unitaire,
        places_confirmees
    )
    VALUES (
        v_seance2,
        'TEST L4 - Seance B',
        'AVP',
        v_site2,
        SYSDATE + 7,
        120,
        3,
        10,
        0
    );

    SELECT COUNT(*)
    INTO v_audit_initial
    FROM journal_audit;

    DBMS_OUTPUT.PUT_LINE(
        'Seance A : ' || v_seance1 || ' - Capacite : 5'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Seance B : ' || v_seance2 || ' - Capacite : 3'
    );

    -- =============================================
    -- 2. Test negatif : capacite insuffisante
    -- =============================================

    DBMS_OUTPUT.PUT_LINE(' ');
    DBMS_OUTPUT.PUT_LINE('=== TEST 1 : VENTE REFUSEE ===');

    BEGIN

        pkg_vente_groupee.vendre(
            'L4TESTKO',
            v_payeur,
            SYS.ODCINUMBERLIST(v_seance1, v_seance2),
            SYS.ODCINUMBERLIST(1, 4)
        );

        RAISE_APPLICATION_ERROR(
            -20998,
            'ECHEC : la vente aurait du etre refusee.'
        );

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20010 THEN
                DBMS_OUTPUT.PUT_LINE(
                    'Refus attendu : ' || SQLERRM
                );
            ELSE
                RAISE;
            END IF;
    END;

    -- Verification de l'atomicite

    SELECT COUNT(*)
    INTO v_nb
    FROM commande
    WHERE id_commande = 'L4TESTKO';

    verifier(v_nb = 0, 'Commande non annulee.');

    DBMS_OUTPUT.PUT_LINE(
        'Commandes conservees : ' || v_nb
    );

    SELECT COUNT(*)
    INTO v_nb
    FROM billet
    WHERE id_seance IN (v_seance1, v_seance2);

    verifier(v_nb = 0, 'Billets non annules.');

    DBMS_OUTPUT.PUT_LINE(
        'Billets conserves : ' || v_nb
    );

    SELECT places_confirmees
    INTO v_places1
    FROM seance
    WHERE id_seance = v_seance1;

    SELECT places_confirmees
    INTO v_places2
    FROM seance
    WHERE id_seance = v_seance2;

    verifier(
        v_places1 = 0 AND v_places2 = 0,
        'Compteurs non restaures.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Places confirmees A : ' || v_places1
    );

    DBMS_OUTPUT.PUT_LINE(
        'Places confirmees B : ' || v_places2
    );

    SELECT COUNT(*)
    INTO v_audit_final
    FROM journal_audit;

    verifier(
        v_audit_final = v_audit_initial,
        'Audit non annule.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'TEST 1 REUSSI : atomicite respectee.'
    );

    -- =============================================
    -- 3. Test positif : vente groupee valide
    -- =============================================

    DBMS_OUTPUT.PUT_LINE(' ');
    DBMS_OUTPUT.PUT_LINE('=== TEST 2 : VENTE AUTORISEE ===');

    pkg_vente_groupee.vendre(
        'L4TESTOK',
        v_payeur,
        SYS.ODCINUMBERLIST(v_seance1, v_seance2),
        SYS.ODCINUMBERLIST(2, 1)
    );

    SELECT COUNT(*)
    INTO v_nb
    FROM commande
    WHERE id_commande = 'L4TESTOK';

    verifier(v_nb = 1, 'Commande absente.');

    DBMS_OUTPUT.PUT_LINE(
        'Commandes creees : ' || v_nb
    );

    SELECT COUNT(*)
    INTO v_nb
    FROM billet
    WHERE id_commande = 'L4TESTOK';

    verifier(v_nb = 2, 'Nombre de billets incorrect.');

    DBMS_OUTPUT.PUT_LINE(
        'Billets crees : ' || v_nb
    );

    SELECT places_confirmees
    INTO v_places1
    FROM seance
    WHERE id_seance = v_seance1;

    SELECT places_confirmees
    INTO v_places2
    FROM seance
    WHERE id_seance = v_seance2;

    verifier(
        v_places1 = 2 AND v_places2 = 1,
        'Compteurs de places incorrects.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Places confirmees A : ' || v_places1 || '/5'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Places confirmees B : ' || v_places2 || '/3'
    );

    SELECT COUNT(*)
    INTO v_audit_final
    FROM journal_audit;

    verifier(
        v_audit_final - v_audit_initial = 2,
        'Nombre de traces incorrect.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Audits crees : ' ||
        (v_audit_final - v_audit_initial)
    );

    DBMS_OUTPUT.PUT_LINE(
        'TEST 2 REUSSI : vente groupee valide.'
    );

    -- =============================================
    -- 4. Nettoyage des donnees temporaires
    -- =============================================

    ROLLBACK TO test_l4_global;

    DBMS_OUTPUT.PUT_LINE(' ');
    DBMS_OUTPUT.PUT_LINE(
        'ROLLBACK GLOBAL EFFECTUE.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Donnees metier de test annulees.'
    );

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO test_l4_global;
        RAISE;
END;
/

-- =============================================
-- 5. Verification finale de la base
-- =============================================

SELECT COUNT(*) AS nb_billets
FROM billet;

SELECT COUNT(*) AS nb_commandes
FROM commande;

SELECT COUNT(*) AS nb_seances
FROM seance;

SELECT COUNT(*) AS nb_surcapacites
FROM seance
WHERE places_confirmees > capacite;

SELECT COUNT(*) AS ecarts_places
FROM seance s
LEFT JOIN (
    SELECT id_seance, SUM(nb_places) AS places
    FROM billet
    WHERE statut = 'CONFIRMEE'
    GROUP BY id_seance
) b ON b.id_seance = s.id_seance
WHERE s.places_confirmees <> NVL(b.places, 0)
   OR s.places_confirmees IS NULL;
