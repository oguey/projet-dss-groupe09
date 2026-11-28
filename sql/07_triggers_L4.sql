
-- =========================================================
-- Projet Data Storage Systems - Groupe 09
-- Volet 3 - L4 : Fiabilite
-- 07 - Triggers et regles de gestion
-- Connexion : CINE09
-- =========================================================

SET SERVEROUTPUT ON
SET SQLBLANKLINES ON

-- =========================================================
-- RG2 : Une seance doit etre programmee dans un site
-- et non au siege.
-- =========================================================

CREATE OR REPLACE TRIGGER trg_seance_site
BEFORE INSERT OR UPDATE OF id_cinema ON seance
FOR EACH ROW
DECLARE
    v_role cinema.role%TYPE;
BEGIN
    SELECT role
    INTO v_role
    FROM cinema
    WHERE id_cinema = :NEW.id_cinema;

    IF v_role <> 'site' THEN
        RAISE_APPLICATION_ERROR(
            -20001,
            'RG2 : une seance ne peut pas etre programmee au siege.'
        );
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(
            -20002,
            'RG2 : cinema inexistant.'
        );
END;
/

SHOW ERRORS TRIGGER trg_seance_site

-- =========================================================
-- RG8 : Un billet doit etre achete au plus tard
-- au debut de la seance.
-- =========================================================

CREATE OR REPLACE TRIGGER trg_billet_date
BEFORE INSERT OR UPDATE OF date_billet, id_seance ON billet
FOR EACH ROW
DECLARE
    v_debut seance.debut%TYPE;
BEGIN
    SELECT debut
    INTO v_debut
    FROM seance
    WHERE id_seance = :NEW.id_seance;

    IF :NEW.date_billet > v_debut THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'RG8 : achat interdit apres le debut de la seance.'
        );
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(
            -20004,
            'RG8 : seance inexistante.'
        );
END;
/

SHOW ERRORS TRIGGER trg_billet_date

-- =========================================================
-- Verification des triggers
-- =========================================================

SELECT trigger_name,
       table_name,
       status
FROM user_triggers
WHERE trigger_name IN (
    'TRG_SEANCE_SITE',
    'TRG_BILLET_DATE'
)
ORDER BY trigger_name;

SELECT object_name, status
FROM user_objects
WHERE object_type = 'TRIGGER'
AND object_name IN (
    'TRG_SEANCE_SITE',
    'TRG_BILLET_DATE'
);
