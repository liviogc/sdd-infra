-- Extensions required for RAG + SDD
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- Index for hybrid search (HNSW) — Open WebUI creates the tables,
-- but ensuring the vector extension is active is essential.

-- Performance configuration for pgvector
ALTER SYSTEM SET maintenance_work_mem = '512MB';
SELECT pg_reload_conf();