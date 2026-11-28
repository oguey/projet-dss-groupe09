
-- =========================================================
-- Projet Data Storage Systems - Groupe 09
-- Volet 3 - L4 : Fiabilite
-- 08 - Journal d'audit
-- Connexion : CINE09
-- =========================================================

SET SERVEROUTPUT ON
SET SQLBLANKLINES ON

-- =========================================================
-- 1. Creation de la table d'audit
-- Conservation de l'historique en cas de reexecution
-- =========================================================

DECLARE
    v_exists NUMBER;
BEGIN
    SELECT COUNT(*)
    INTO v_exists
    FROM user_tables
    WHERE table_name = 'JOURNAL_AUDIT';

    IF v_exists = 0 THEN
        EXECUTE IMMEDIATE '
            CREATE TABLE journal_audit (
                id_audit NUMBER GENERATED ALWAYS AS IDENTITY,
                date_operation TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
                utilisateur VARCHAR2(128) NOT NULL,
                table_concernee VARCHAR2(30) NOT NULL,
                operation VARCHAR2(10) NOT NULL,
                id_billet NUMBER,
                ancien_id_seance NUMBER,
                nouveau_id_seance NUMBER,
                ancien_statut VARCHAR2(20),
                nouveau_statut VARCHAR2(20),
                ancien_nb_places NUMBER,
                nouveau_nb_places NUMBER,
                ancienne_date_billet DATE,
                nouvelle_date_billet DATE,

                CONSTRAINT pk_journal_audit
                    PRIMARY KEY (id_audit),

                CONSTRAINT ck_journal_audit_operation
                    CHECK (operation IN (
                        ''INSERT'', ''UPDATE'', ''DELETE''
                    ))
            )
        ';

        DBMS_OUTPUT.PUT_LINE('Table JOURNAL_AUDIT creee.');
    ELSE
        DBMS_OUTPUT.PUT_LINE('Table JOURNAL_AUDIT deja existante.');
    END IF;
END;
/

-- =========================================================
-- 2. Trigger d'audit des billets
-- =========================================================

CREATE OR REPLACE TRIGGER trg_audit_billet
AFTER INSERT OR UPDATE OR DELETE ON billet
FOR EACH ROW
DECLARE
    v_operation VARCHAR2(10);
BEGIN

    IF INSERTING THEN
        v_operation := 'INSERT';

    ELSIF UPDATING THEN
        v_operation := 'UPDATE';

    ELSIF DELETING THEN
        v_operation := 'DELETE';
    END IF;

    INSERT INTO journal_audit (
        date_operation,
        utilisateur,
        table_concernee,
        operation,
        id_billet,
        ancien_id_seance,
        nouveau_id_seance,
        ancien_statut,
        nouveau_statut,
        ancien_nb_places,
        nouveau_nb_places,
        ancienne_date_billet,
        nouvelle_date_billet
    )
    VALUES (
        SYSTIMESTAMP,
        SYS_CONTEXT('USERENV', 'SESSION_USER'),
        'BILLET',
        v_operation,
        NVL(:NEW.id_billet, :OLD.id_billet),
        :OLD.id_seance,
        :NEW.id_seance,
        :OLD.statut,
        :NEW.statut,
        :OLD.nb_places,
        :NEW.nb_places,
        :OLD.date_billet,
        :NEW.date_billet
    );

END;
/

SHOW ERRORS TRIGGER trg_audit_billet

-- =========================================================
-- 3. Verification des objets crees
-- =========================================================

SELECT object_name, object_type, status
FROM user_objects
WHERE object_name IN (
    'JOURNAL_AUDIT',
    'TRG_AUDIT_BILLET'
);

SELECT COUNT(*) AS nb_operations_auditees
FROM journal_audit;
