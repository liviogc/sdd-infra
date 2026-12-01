-- Extensões necessárias para RAG + SDD
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- Index para busca híbrida (HNSW) — o Open WebUI cria as tabelas,
-- mas garantir que a extensão vector está ativa é essencial.

-- Configuração de performance para pgvector
ALTER SYSTEM SET maintenance_work_mem = '512MB';
SELECT pg_reload_conf();