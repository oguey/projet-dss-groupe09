
-- =====================================================
-- Projet Data Storage Systems - Groupe 09
-- Volet 3 - L4 : Fiabilite
-- 09 - Vente groupee et gestion des capacites
-- Connexion : CINE09
-- =====================================================

SET SERVEROUTPUT ON
SET SQLBLANKLINES ON

-- 1. Maintien automatique des places confirmees

CREATE OR REPLACE TRIGGER trg_places_confirmees
AFTER INSERT OR DELETE OR UPDATE OF
    statut, nb_places, id_seance ON billet
FOR EACH ROW
DECLARE
    v_ancien NUMBER := 0;
    v_nouveau NUMBER := 0;

    PROCEDURE maj_places (
        p_id_seance NUMBER,
        p_delta NUMBER
    ) IS
    BEGIN
        IF p_delta = 0 THEN
            RETURN;
        END IF;

        UPDATE seance
        SET places_confirmees =
            places_confirmees + p_delta
        WHERE id_seance = p_id_seance
          AND places_confirmees + p_delta
              BETWEEN 0 AND capacite;

        IF SQL%ROWCOUNT = 0 THEN
            RAISE_APPLICATION_ERROR(
                -20010,
                'RG10 : capacite insuffisante ou compteur incoherent.'
            );
        END IF;
    END maj_places;

BEGIN

    IF UPDATING OR DELETING THEN
        IF :OLD.statut = 'CONFIRMEE' THEN
            v_ancien := :OLD.nb_places;
        END IF;
    END IF;

    IF INSERTING OR UPDATING THEN
        IF :NEW.statut = 'CONFIRMEE' THEN
            v_nouveau := :NEW.nb_places;
        END IF;
    END IF;

    IF INSERTING THEN

        maj_places(:NEW.id_seance, v_nouveau);

    ELSIF DELETING THEN

        maj_places(:OLD.id_seance, -v_ancien);

    ELSIF :OLD.id_seance = :NEW.id_seance THEN

        maj_places(
            :NEW.id_seance,
            v_nouveau - v_ancien
        );

    ELSIF :OLD.id_seance < :NEW.id_seance THEN

        maj_places(:OLD.id_seance, -v_ancien);
        maj_places(:NEW.id_seance, v_nouveau);

    ELSE

        maj_places(:NEW.id_seance, v_nouveau);
        maj_places(:OLD.id_seance, -v_ancien);

    END IF;

END;
/

SHOW ERRORS TRIGGER trg_places_confirmees

-- Protection supplementaire contre une reduction
-- de la capacite sous le nombre de places occupees.

DECLARE
    v_exists NUMBER;
BEGIN
    SELECT COUNT(*)
    INTO v_exists
    FROM user_constraints
    WHERE constraint_name = 'CK_SEANCE_PLACES_CAPACITE';

    IF v_exists = 0 THEN
        EXECUTE IMMEDIATE
            'ALTER TABLE seance ADD CONSTRAINT
             ck_seance_places_capacite
             CHECK (places_confirmees <= capacite)';
    END IF;
END;
/



-- =====================================================
-- 2. Sequence des identifiants de billets
-- =====================================================

DECLARE
    v_exists NUMBER;
    v_start NUMBER;
BEGIN
    SELECT COUNT(*)
    INTO v_exists
    FROM user_sequences
    WHERE sequence_name = 'SEQ_BILLET_L4';

    IF v_exists = 0 THEN
        SELECT NVL(MAX(id_billet), 0) + 1
        INTO v_start
        FROM billet;

        EXECUTE IMMEDIATE
            'CREATE SEQUENCE seq_billet_l4
             START WITH ' || TO_CHAR(v_start, 'FM9999999990') ||
            ' INCREMENT BY 1
              MAXVALUE 9999999999
              NOCYCLE
              CACHE 20';

        DBMS_OUTPUT.PUT_LINE(
            'Sequence SEQ_BILLET_L4 creee.'
        );
    END IF;
END;
/

-- =====================================================
-- 3. Declaration du package
-- =====================================================

CREATE OR REPLACE PACKAGE pkg_vente_groupee AS

    PROCEDURE vendre (
        p_id_commande IN VARCHAR2,
        p_payeur      IN NUMBER,
        p_seances     IN SYS.ODCINUMBERLIST,
        p_places      IN SYS.ODCINUMBERLIST
    );

END pkg_vente_groupee;
/

SHOW ERRORS PACKAGE pkg_vente_groupee

-- =====================================================
-- 4. Corps du package
-- =====================================================

CREATE OR REPLACE PACKAGE BODY pkg_vente_groupee AS

    PROCEDURE vendre (
        p_id_commande IN VARCHAR2,
        p_payeur      IN NUMBER,
        p_seances     IN SYS.ODCINUMBERLIST,
        p_places      IN SYS.ODCINUMBERLIST
    ) IS

        v_prix        seance.prix_unitaire%TYPE;
        v_disponibles NUMBER;
        v_debut       DATE;
        v_date_achat  DATE;
        v_verrou      NUMBER;
        v_nb_sites    NUMBER;

    BEGIN

        SAVEPOINT debut_vente_groupee;

        -- Validation des parametres

        IF p_id_commande IS NULL
           OR LENGTHB(p_id_commande) > 10 THEN
            RAISE_APPLICATION_ERROR(
                -20011,
                'Identifiant de commande invalide.'
            );
        END IF;

        IF p_seances.COUNT < 2
           OR p_seances.COUNT <> p_places.COUNT THEN
            RAISE_APPLICATION_ERROR(
                -20012,
                'Listes de reservation invalides.'
            );
        END IF;

        FOR i IN 1 .. p_seances.COUNT LOOP

            IF p_seances(i) IS NULL
               OR p_places(i) IS NULL
               OR p_places(i) NOT BETWEEN 1 AND 10
               OR p_places(i) <> TRUNC(p_places(i)) THEN

                RAISE_APPLICATION_ERROR(
                    -20013,
                    'Nombre de places invalide.'
                );

            END IF;

        END LOOP;

        -- Verrouillage des seances

        FOR r IN (
            SELECT DISTINCT column_value AS id_seance
            FROM TABLE(p_seances)
            ORDER BY id_seance
        ) LOOP

            SELECT id_seance
            INTO v_verrou
            FROM seance
            WHERE id_seance = r.id_seance
            FOR UPDATE;

        END LOOP;

        -- Verification du caractere multi-sites

        SELECT COUNT(DISTINCT id_cinema)
        INTO v_nb_sites
        FROM seance
        WHERE id_seance IN (
            SELECT column_value
            FROM TABLE(p_seances)
        );

        IF v_nb_sites < 2 THEN
            RAISE_APPLICATION_ERROR(
                -20014,
                'La commande doit concerner plusieurs sites.'
            );
        END IF;

        v_date_achat := SYSDATE;

        -- Creation de la commande

        INSERT INTO commande (
            id_commande,
            id_spectateur_payeur,
            date_commande
        )
        VALUES (
            p_id_commande,
            p_payeur,
            v_date_achat
        );

        -- Creation des billets

        FOR i IN 1 .. p_seances.COUNT LOOP

            SELECT prix_unitaire,
                   capacite - places_confirmees,
                   debut
            INTO v_prix,
                 v_disponibles,
                 v_debut
            FROM seance
            WHERE id_seance = p_seances(i);

            IF v_date_achat > v_debut THEN
                RAISE_APPLICATION_ERROR(
                    -20003,
                    'RG8 : la seance a deja commence.'
                );
            END IF;

            IF p_places(i) > v_disponibles THEN
                RAISE_APPLICATION_ERROR(
                    -20010,
                    'RG10 : places insuffisantes pour la seance '
                    || p_seances(i)
                );
            END IF;

            INSERT INTO billet (
                id_billet,
                id_spectateur,
                id_seance,
                id_commande,
                id_carte,
                date_billet,
                nb_places,
                montant,
                statut
            )
            VALUES (
                seq_billet_l4.NEXTVAL,
                p_payeur,
                p_seances(i),
                p_id_commande,
                NULL,
                v_date_achat,
                p_places(i),
                v_prix * p_places(i),
                'CONFIRMEE'
            );

        END LOOP;

        DBMS_OUTPUT.PUT_LINE(
            'Commande ' || p_id_commande ||
            ' creee avec succes.'
        );

        -- Le COMMIT est laisse a l'appelant.

    EXCEPTION
        WHEN OTHERS THEN

            ROLLBACK TO debut_vente_groupee;

            DBMS_OUTPUT.PUT_LINE(
                'Vente groupee annulee : ' || SQLERRM
            );

            RAISE;

    END vendre;

END pkg_vente_groupee;
/

SHOW ERRORS PACKAGE BODY pkg_vente_groupee

-- =====================================================
-- 5. Verification finale
-- =====================================================

SET LINESIZE 150

COLUMN OBJECT_NAME FORMAT A28
COLUMN OBJECT_TYPE FORMAT A18
COLUMN STATUS FORMAT A10

SELECT object_name, object_type, status
FROM user_objects
WHERE object_name IN (
    'TRG_PLACES_CONFIRMEES',
    'SEQ_BILLET_L4',
    'PKG_VENTE_GROUPEE'
)
ORDER BY object_name, object_type;
