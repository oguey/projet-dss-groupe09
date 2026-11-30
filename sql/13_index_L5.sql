-- Projet Data Storage Systems - Groupe 09
-- Volet 4 - L5 : Performance et securite
-- 13 - Index secondaires (connexion CINE09)
-- Rejouable : conserve les index conformes, cree ceux qui manquent.
-- Ne supprime ni ne modifie les index non conformes : signale une erreur.
-- A executer apres les mesures initiales, hors transaction metier.

SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET LINESIZE 120
SET PAGESIZE 100
SET TIMING ON
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

PROMPT === CREATION / VERIFICATION DES INDEX L5 ===

DECLARE
    PROCEDURE verifier_index(
        p_nom     VARCHAR2,
        p_table   VARCHAR2,
        p_colonnes VARCHAR2,
        p_ddl     VARCHAR2
    ) IS
        v_nb NUMBER;
        v_table user_indexes.table_name%TYPE;
        v_statut user_indexes.status%TYPE;
        v_visibilite user_indexes.visibility%TYPE;
        v_type user_indexes.index_type%TYPE;
        v_colonnes VARCHAR2(4000);
    BEGIN
        SELECT COUNT(*) INTO v_nb
        FROM user_indexes WHERE index_name = p_nom;

        IF v_nb = 0 THEN
            EXECUTE IMMEDIATE p_ddl;
            DBMS_OUTPUT.PUT_LINE(p_nom || ' : cree.');
        ELSE
            DBMS_OUTPUT.PUT_LINE(p_nom || ' : deja existant.');
        END IF;

        SELECT table_name, status, visibility, index_type
        INTO v_table, v_statut, v_visibilite, v_type
        FROM user_indexes WHERE index_name = p_nom;

        SELECT LISTAGG(column_name, ',') WITHIN GROUP (ORDER BY column_position)
        INTO v_colonnes
        FROM user_ind_columns WHERE index_name = p_nom;

        IF v_table <> p_table OR v_colonnes IS NULL
           OR v_colonnes <> p_colonnes OR v_statut <> 'VALID'
           OR v_visibilite <> 'VISIBLE' OR v_type <> 'NORMAL' THEN
            RAISE_APPLICATION_ERROR(-20501,
                'Index non conforme : ' || p_nom ||
                '. Verifier sa definition et son statut.');
        END IF;

        DBMS_OUTPUT.PUT_LINE(p_nom || ' : conforme, VALID, VISIBLE.');
    END;
BEGIN
    verifier_index('IX_BILLET_SPECTATEUR', 'BILLET',
        'ID_SPECTATEUR,STATUT,ID_SEANCE',
        'CREATE INDEX ix_billet_spectateur ON billet (id_spectateur, statut, id_seance)');
    verifier_index('IX_BILLET_SEANCE', 'BILLET', 'ID_SEANCE',
        'CREATE INDEX ix_billet_seance ON billet (id_seance)');
    verifier_index('IX_SEANCE_CINEMA', 'SEANCE', 'ID_CINEMA',
        'CREATE INDEX ix_seance_cinema ON seance (id_cinema)');
END;
/

-- Actualiser uniquement les statistiques des index L5.
EXEC DBMS_STATS.GATHER_INDEX_STATS(USER, 'IX_BILLET_SPECTATEUR');
EXEC DBMS_STATS.GATHER_INDEX_STATS(USER, 'IX_BILLET_SEANCE');
EXEC DBMS_STATS.GATHER_INDEX_STATS(USER, 'IX_SEANCE_CINEMA');

COLUMN INDEX_NAME FORMAT A25
COLUMN TABLE_NAME FORMAT A10
COLUMN COLUMN_NAME FORMAT A17
COLUMN STATUS FORMAT A8
COLUMN VISIBILITY FORMAT A10
COLUMN POS FORMAT 99

SELECT i.index_name, i.table_name, c.column_name,
       c.column_position AS pos, i.status, i.visibility
FROM user_indexes i
JOIN user_ind_columns c ON c.index_name = i.index_name
WHERE i.index_name IN (
    'IX_BILLET_SPECTATEUR', 'IX_BILLET_SEANCE', 'IX_SEANCE_CINEMA'
)
ORDER BY i.index_name, c.column_position;

WHENEVER SQLERROR CONTINUE NONE
