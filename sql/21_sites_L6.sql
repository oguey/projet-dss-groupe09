-- =====================================================================
-- Projet Data Storage Systems · groupe 09 · Cinéma indépendant
-- 21 · L6 · Distribution : un schéma par site et un schéma pour le siège
-- Connexion : SYSTEM (connexion BDD-system, PDB FREEPDB1), comme le script 00.
-- Rejouable : supprime et recrée les quatre comptes et leurs tables.
--   (si un des comptes a une session ouverte : ORA-01940, la fermer d'abord)
--
-- Chaque schéma joue le rôle de la base d'un serveur :
--   CINE09_SIEGE  Paris   référentiel maître, commandes groupées, cartes d'abonnement
--   CINE09_NANCY  site 2  ses séances, ses billets, ses spectateurs rattachés
--   CINE09_METZ   site 3  idem
--   CINE09_REIMS  site 4  idem
--
-- Fragmentation horizontale :
--   SEANCE      selon le site de la séance           (id_cinema = n)
--   BILLET      selon le site de sa séance (dérivée)  (définition du sujet)
--   SPECTATEUR  selon le site de rattachement         (id_cinema = n)
-- Réplication : CINEMA et CATEGORIE (petites tables de référence) sont
--   copiées dans chaque site ; le siège en détient la copie maître.
-- Données personnelles : nom, e-mail, téléphone d'un spectateur ne sont
--   stockés que dans son site de rattachement ; un billet pris dans un autre
--   site ne porte que l'identifiant du spectateur (pas de clé étrangère).
--
-- Les tables sont créées ici, vides. Le script 22 (connexion CINE09) les remplit
-- depuis la base nettoyée : seul CINE09 lit ses tables sans filtre VPD ni
-- masquage (L5), d'où les droits INSERT / DELETE / SELECT donnés à CINE09.
-- Mots de passe : identiques au nom du compte, comme cine09 / cine09
-- (environnement de TP local uniquement).
-- =====================================================================

SET SERVEROUTPUT ON

-- --------------------------------------------- 1. Suppression (rejouable)
BEGIN
  FOR u IN (SELECT username FROM dba_users
            WHERE  username IN ('CINE09_SIEGE','CINE09_NANCY','CINE09_METZ','CINE09_REIMS')) LOOP
    EXECUTE IMMEDIATE 'DROP USER ' || u.username || ' CASCADE';
    DBMS_OUTPUT.PUT_LINE('supprime : ' || u.username);
  END LOOP;
END;
/

-- ------------------------------------------------- 2. Comptes et droits
BEGIN
  FOR u IN (SELECT 'CINE09_SIEGE' AS nom FROM dual UNION ALL
            SELECT 'CINE09_NANCY' FROM dual UNION ALL
            SELECT 'CINE09_METZ'  FROM dual UNION ALL
            SELECT 'CINE09_REIMS' FROM dual) LOOP
    EXECUTE IMMEDIATE 'CREATE USER ' || u.nom || ' IDENTIFIED BY "' || LOWER(u.nom) || '"'
                   || ' DEFAULT TABLESPACE USERS QUOTA UNLIMITED ON USERS';
    EXECUTE IMMEDIATE 'GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW, CREATE SEQUENCE, '
                   || 'CREATE PROCEDURE, CREATE TRIGGER, CREATE SYNONYM, '
                   || 'CREATE DATABASE LINK TO ' || u.nom;
    DBMS_OUTPUT.PUT_LINE('cree : ' || u.nom);
  END LOOP;
END;
/

-- ------------------------------------------------ 3. Tables des trois sites
-- #S# = schéma du site, #N# = identifiant du cinéma (prédicat de fragmentation)
DECLARE
  PROCEDURE ddl (p_sql VARCHAR2, p_schema VARCHAR2, p_site NUMBER) IS
  BEGIN
    EXECUTE IMMEDIATE REPLACE(REPLACE(p_sql, '#S#', p_schema), '#N#', TO_CHAR(p_site));
  END;

  PROCEDURE creer_site (p_schema VARCHAR2, p_site NUMBER) IS
  BEGIN
    -- Réplicas du référentiel
    ddl('CREATE TABLE #S#.cinema (
           id_cinema NUMBER(3)    CONSTRAINT pk_cinema PRIMARY KEY,
           nom       VARCHAR2(50) CONSTRAINT nn_cinema_nom   NOT NULL,
           ville     VARCHAR2(50) CONSTRAINT nn_cinema_ville NOT NULL,
           role      VARCHAR2(10) CONSTRAINT nn_cinema_role  NOT NULL)', p_schema, p_site);
    ddl('CREATE TABLE #S#.categorie (
           code_categorie VARCHAR2(5)  CONSTRAINT pk_categorie PRIMARY KEY,
           libelle        VARCHAR2(30) CONSTRAINT nn_categorie_libelle NOT NULL)', p_schema, p_site);

    -- Fragment SPECTATEUR : les rattachés au site, avec leurs données personnelles
    ddl('CREATE TABLE #S#.spectateur (
           id_spectateur    NUMBER(8)    CONSTRAINT pk_spectateur PRIMARY KEY,
           nom              VARCHAR2(60) CONSTRAINT nn_spectateur_nom    NOT NULL,
           prenom           VARCHAR2(60) CONSTRAINT nn_spectateur_prenom NOT NULL,
           email            VARCHAR2(120),
           telephone        VARCHAR2(10),
           ville            VARCHAR2(50),
           date_inscription DATE         CONSTRAINT nn_spectateur_inscription NOT NULL,
           id_cinema        NUMBER(3)    CONSTRAINT nn_spectateur_cinema NOT NULL,
           CONSTRAINT fk_spectateur_cinema   FOREIGN KEY (id_cinema) REFERENCES #S#.cinema (id_cinema),
           CONSTRAINT uq_spectateur_email    UNIQUE (email),
           CONSTRAINT ck_spectateur_fragment CHECK (id_cinema = #N#))', p_schema, p_site);

    -- Fragment SEANCE : les séances du site
    ddl('CREATE TABLE #S#.seance (
           id_seance         NUMBER(8)     CONSTRAINT pk_seance PRIMARY KEY,
           libelle           VARCHAR2(100) CONSTRAINT nn_seance_libelle   NOT NULL,
           code_categorie    VARCHAR2(5)   CONSTRAINT nn_seance_categorie NOT NULL,
           id_cinema         NUMBER(3)     CONSTRAINT nn_seance_cinema    NOT NULL,
           debut             DATE          CONSTRAINT nn_seance_debut     NOT NULL,
           duree_minutes     NUMBER(4)     CONSTRAINT nn_seance_duree     NOT NULL,
           capacite          NUMBER(5)     CONSTRAINT nn_seance_capacite  NOT NULL,
           prix_unitaire     NUMBER(6,2)   CONSTRAINT nn_seance_prix      NOT NULL,
           places_confirmees NUMBER(6)     DEFAULT 0 CONSTRAINT nn_seance_places_conf NOT NULL,
           CONSTRAINT fk_seance_categorie    FOREIGN KEY (code_categorie) REFERENCES #S#.categorie (code_categorie),
           CONSTRAINT fk_seance_cinema       FOREIGN KEY (id_cinema)      REFERENCES #S#.cinema (id_cinema),
           CONSTRAINT ck_seance_capacite     CHECK (capacite > 0),
           CONSTRAINT ck_seance_prix         CHECK (prix_unitaire > 0),
           CONSTRAINT ck_seance_places_cap   CHECK (places_confirmees BETWEEN 0 AND capacite),
           CONSTRAINT ck_seance_fragment     CHECK (id_cinema = #N#))', p_schema, p_site);

    -- Fragment BILLET : les billets des séances du site (fragmentation dérivée)
    -- id_spectateur sans clé étrangère : le spectateur peut être rattaché à un autre site.
    -- id_commande, id_carte sans clé étrangère : commandes et cartes sont au siège.
    ddl('CREATE TABLE #S#.billet (
           id_billet     NUMBER(10)   CONSTRAINT pk_billet PRIMARY KEY,
           id_spectateur NUMBER(8)    CONSTRAINT nn_billet_spectateur NOT NULL,
           id_seance     NUMBER(8)    CONSTRAINT nn_billet_seance     NOT NULL,
           id_commande   VARCHAR2(10),
           id_carte      NUMBER(8),
           date_billet   DATE         CONSTRAINT nn_billet_date    NOT NULL,
           nb_places     NUMBER(2)    CONSTRAINT nn_billet_places  NOT NULL,
           montant       NUMBER(8,2)  CONSTRAINT nn_billet_montant NOT NULL,
           statut        VARCHAR2(10) CONSTRAINT nn_billet_statut  NOT NULL,
           CONSTRAINT fk_billet_seance  FOREIGN KEY (id_seance) REFERENCES #S#.seance (id_seance),
           CONSTRAINT ck_billet_places  CHECK (nb_places BETWEEN 1 AND 10),
           CONSTRAINT ck_billet_montant CHECK (montant >= 0),
           CONSTRAINT ck_billet_statut  CHECK (statut IN (''CONFIRMEE'', ''ANNULEE'')))', p_schema, p_site);
    ddl('CREATE INDEX #S#.ix_billet_seance     ON #S#.billet (id_seance)',     p_schema, p_site);
    ddl('CREATE INDEX #S#.ix_billet_spectateur ON #S#.billet (id_spectateur)', p_schema, p_site);

    -- Chargement initial par CINE09 (script 22)
    FOR t IN (SELECT 'CINEMA' AS nom FROM dual UNION ALL SELECT 'CATEGORIE' FROM dual UNION ALL
              SELECT 'SPECTATEUR' FROM dual UNION ALL SELECT 'SEANCE' FROM dual UNION ALL
              SELECT 'BILLET' FROM dual) LOOP
      EXECUTE IMMEDIATE 'GRANT SELECT, INSERT, DELETE ON ' || p_schema || '.' || t.nom || ' TO cine09';
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('tables du site creees : ' || p_schema);
  END;
BEGIN
  creer_site('CINE09_NANCY', 2);
  creer_site('CINE09_METZ',  3);
  creer_site('CINE09_REIMS', 4);
END;
/

-- ------------------------------------------------------- 4. Tables du siège
DECLARE
  PROCEDURE ddl (p_sql VARCHAR2) IS
  BEGIN
    EXECUTE IMMEDIATE p_sql;
  END;
BEGIN
  ddl('CREATE TABLE cine09_siege.cinema (
         id_cinema NUMBER(3)    CONSTRAINT pk_cinema PRIMARY KEY,
         nom       VARCHAR2(50) CONSTRAINT nn_cinema_nom   NOT NULL,
         ville     VARCHAR2(50) CONSTRAINT nn_cinema_ville NOT NULL,
         role      VARCHAR2(10) CONSTRAINT nn_cinema_role  NOT NULL,
         CONSTRAINT uq_cinema_ville UNIQUE (ville),
         CONSTRAINT ck_cinema_role  CHECK (role IN (UNISTR(''si\00e8ge''), ''site'')))');
  ddl('CREATE TABLE cine09_siege.categorie (
         code_categorie VARCHAR2(5)  CONSTRAINT pk_categorie PRIMARY KEY,
         libelle        VARCHAR2(30) CONSTRAINT nn_categorie_libelle NOT NULL,
         CONSTRAINT uq_categorie_libelle UNIQUE (libelle))');
  -- Opération groupée multi-sites : la commande engage plusieurs sites, elle est au siège.
  ddl('CREATE TABLE cine09_siege.commande (
         id_commande          VARCHAR2(10) CONSTRAINT pk_commande PRIMARY KEY,
         id_spectateur_payeur NUMBER(8)    CONSTRAINT nn_commande_payeur NOT NULL,
         date_commande        DATE         CONSTRAINT nn_commande_date   NOT NULL)');
  -- Carte d'abonnement multi-sites (héritage conservé tel qu'au L1)
  ddl('CREATE TABLE cine09_siege.carte_abonnement (
         id_carte      NUMBER(8)    CONSTRAINT pk_carte PRIMARY KEY,
         id_spectateur NUMBER(8)    CONSTRAINT nn_carte_spectateur NOT NULL,
         type_carte    VARCHAR2(10) CONSTRAINT nn_carte_type  NOT NULL,
         date_debut    DATE         CONSTRAINT nn_carte_debut NOT NULL,
         date_fin      DATE         CONSTRAINT nn_carte_fin   NOT NULL,
         CONSTRAINT ck_carte_type    CHECK (type_carte IN (''ILLIMITEE'', ''PLACES'')),
         CONSTRAINT ck_carte_dates   CHECK (date_fin > date_debut),
         CONSTRAINT uq_carte_id_type UNIQUE (id_carte, type_carte))');
  ddl('CREATE TABLE cine09_siege.carte_illimitee (
         id_carte      NUMBER(8)    CONSTRAINT pk_carte_illimitee PRIMARY KEY,
         type_carte    VARCHAR2(10) DEFAULT ''ILLIMITEE'' CONSTRAINT nn_illimitee_type NOT NULL,
         tarif_mensuel NUMBER(6,2)  CONSTRAINT nn_illimitee_tarif NOT NULL,
         CONSTRAINT fk_illimitee_carte FOREIGN KEY (id_carte, type_carte)
                    REFERENCES cine09_siege.carte_abonnement (id_carte, type_carte),
         CONSTRAINT ck_illimitee_type  CHECK (type_carte = ''ILLIMITEE''))');
  ddl('CREATE TABLE cine09_siege.carte_places (
         id_carte            NUMBER(8)    CONSTRAINT pk_carte_places PRIMARY KEY,
         type_carte          VARCHAR2(10) DEFAULT ''PLACES'' CONSTRAINT nn_places_type NOT NULL,
         nb_places_achetees  NUMBER(3)    CONSTRAINT nn_places_achetees  NOT NULL,
         nb_places_restantes NUMBER(3)    CONSTRAINT nn_places_restantes NOT NULL,
         CONSTRAINT fk_places_carte     FOREIGN KEY (id_carte, type_carte)
                    REFERENCES cine09_siege.carte_abonnement (id_carte, type_carte),
         CONSTRAINT ck_places_type      CHECK (type_carte = ''PLACES''),
         CONSTRAINT ck_places_restantes CHECK (nb_places_restantes BETWEEN 0 AND nb_places_achetees))');
  ddl('CREATE TABLE cine09_siege.acces (
         id_carte           NUMBER(8) CONSTRAINT nn_acces_carte  NOT NULL,
         id_cinema          NUMBER(3) CONSTRAINT nn_acces_cinema NOT NULL,
         date_premier_acces DATE      CONSTRAINT nn_acces_date   NOT NULL,
         nb_entrees         NUMBER(5) DEFAULT 0 CONSTRAINT nn_acces_entrees NOT NULL,
         CONSTRAINT pk_acces        PRIMARY KEY (id_carte, id_cinema),
         CONSTRAINT fk_acces_carte  FOREIGN KEY (id_carte)  REFERENCES cine09_siege.carte_abonnement (id_carte),
         CONSTRAINT fk_acces_cinema FOREIGN KEY (id_cinema) REFERENCES cine09_siege.cinema (id_cinema))');

  FOR t IN (SELECT 'CINEMA' AS nom FROM dual UNION ALL SELECT 'CATEGORIE' FROM dual UNION ALL
            SELECT 'COMMANDE' FROM dual UNION ALL SELECT 'CARTE_ABONNEMENT' FROM dual UNION ALL
            SELECT 'CARTE_ILLIMITEE' FROM dual UNION ALL SELECT 'CARTE_PLACES' FROM dual UNION ALL
            SELECT 'ACCES' FROM dual) LOOP
    EXECUTE IMMEDIATE 'GRANT SELECT, INSERT, DELETE ON cine09_siege.' || t.nom || ' TO cine09';
  END LOOP;
  DBMS_OUTPUT.PUT_LINE('tables du siege creees : CINE09_SIEGE');
END;
/

-- ------------------------------------------------------- 5. Vérification
-- Attendu : 4 comptes OPEN ; 5 tables par site, 7 au siège.
COLUMN username       FORMAT A14
COLUMN account_status FORMAT A16
SELECT username, account_status
FROM   dba_users
WHERE  username IN ('CINE09_SIEGE','CINE09_NANCY','CINE09_METZ','CINE09_REIMS')
ORDER  BY username;

COLUMN owner FORMAT A14
COLUMN tables FORMAT A90
SELECT owner, COUNT(*) AS nb_tables,
       LISTAGG(table_name, ', ') WITHIN GROUP (ORDER BY table_name) AS tables
FROM   dba_tables
WHERE  owner IN ('CINE09_SIEGE','CINE09_NANCY','CINE09_METZ','CINE09_REIMS')
GROUP  BY owner
ORDER  BY owner;

-- Prédicats de fragmentation posés en contraintes (attendu : 6 lignes)
COLUMN table_name        FORMAT A12
COLUMN constraint_name   FORMAT A24
COLUMN search_condition_vc FORMAT A20
SELECT owner, table_name, constraint_name, search_condition_vc
FROM   dba_constraints
WHERE  owner IN ('CINE09_NANCY','CINE09_METZ','CINE09_REIMS')
AND    constraint_name IN ('CK_SPECTATEUR_FRAGMENT','CK_SEANCE_FRAGMENT')
ORDER  BY owner, table_name;
