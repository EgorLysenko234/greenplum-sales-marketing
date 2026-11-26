\set ON_ERROR_STOP on
\if :{?project_db}
\else
    \set project_db sales_marketing
\endif

-- CREATE DATABASE выполняется отдельной командой до транзакции сборки.
SELECT format('CREATE DATABASE %I', :'project_db')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'project_db')
\gexec

\connect :project_db
\ir run.sql
