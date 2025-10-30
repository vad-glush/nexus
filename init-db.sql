-- PostgreSQL initialization for Nexus
-- This runs only on first-time database initialization

\c postgres;
DO $$ BEGIN
  PERFORM 1 FROM pg_database WHERE datname = 'nexus';
  IF NOT FOUND THEN
    EXECUTE 'CREATE DATABASE nexus';
  END IF;
END $$;

\c nexus;

CREATE SCHEMA IF NOT EXISTS nexus;

-- Ensure the nexus user owns and can access
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'nexus') THEN
    EXECUTE 'CREATE ROLE nexus LOGIN PASSWORD ''nexuspass''';
  END IF;
END $$;

GRANT ALL PRIVILEGES ON DATABASE nexus TO nexus;
GRANT ALL PRIVILEGES ON SCHEMA nexus TO nexus;

-- Required extension
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA nexus;
