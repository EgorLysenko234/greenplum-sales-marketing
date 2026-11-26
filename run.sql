\set ON_ERROR_STOP on
\echo Building sales and marketing DWH
BEGIN;
\ir sql/01_schema.sql
\ir sql/02_stg.sql
\ir sql/03_dds.sql
\ir sql/04_mart.sql
\ir sql/06_checks.sql
COMMIT;
\ir sql/05_analyze.sql
\echo DWH build complete
