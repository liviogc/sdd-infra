# SDD Infrastructure Stack

This repository provides a fully-local, GPU-accelerated development stack for Spec-Driven Development (SDD) projects using podman compose. It offers a reproducible environment with all necessary tools and services to build, test, and deploy AI-powered applications locally.

## Overview

The stack is designed to support the full SDD workflow:
1. **Specs** (FR/NFR/CON/ADR)
2. **Design** (with `qwen3.8:27b`)
3. **Implement** (with `qwen3-coder:30b`)
4. **Review** (with `devstral:24b`)

It includes services for LLM inference (`Ollama`), vector storage (`PostgreSQL` with `pgvector`), RAG capabilities (`Open WebUI`), messaging (`NATS`), and web search (`SearXNG`). All services are configured to work together seamlessly in a single podman network.

## Architecture

The stack is composed of the following components:

```text
+------------------+     +------------------+     +--------------------+
|   Specs (FR/NFR)  | --> | Open WebUI (RAG) | --> | Ollama (LLMs)      |
+------------------+     +------------------+     +--------------------+
                                      |         |                    |
                                      v         v                    v
                            +----------------+    +-----------------+
                            | PostgreSQL     |    | SearXNG (Search)|
                            | (pgvector)     |    +-----------------+
                            +----------------+          |
                                                        v
                                                 +--------------+
                                                 | NATS         |
                                                 | (JetStream)  |
                                                 +--------------+

```

**Data Flow:**
1. Specs are stored in `specs/` directory.
2. Open WebUI provides an interface for managing specs and executing SDD functions.
3. Ollama serves as the LLM runtime, with models pulled by `ollama-init`.
4. PostgreSQL stores project data and embeddings (via pgvector).
5. NATS handles messaging between services.
6. SearXNG provides local web search capabilities.

## Services

| Service | Image | Port | Purpose |
|--------|-------|------|---------|
| `open-webui` | `ghcr.io/open-webui/open-webui:cuda` | 3000 | Main UI for RAG and SDD functions |
| `ollama` | `ollama/ollama:latest` | 11434 | Local LLM inference API |
| `searxng` | `searxng/searxng:latest` | 8080 | Private web search engine |
| `postgres` | `pgvector/pgvector:pg17` | (internal) | Database with pgvector support |
| `pgadmin` | `dpage/pgadmin4:latest` | (internal) | PostgreSQL administration UI |
| `nats` | `nats:2.10-alpine` | (internal) | Message broker (JetStream) |
| `ollama-init` | `ollama/ollama:latest` | — | One-time model pull |
| `mcpo-filesystem` | `ghcr.io/open-webui/mcpo:main` | 8000 | Filesystem access for Open WebUI |
| `otel-collector` | `otel/opentelemetry-collector-contrib:0.112.0` | 4317, 4318 | OTLP gateway for observability |
| `jaeger` | `jaegertracing/all-in-one:1.62.0` | 16686 | Traces visualization |
| `prometheus` | `prom/prometheus:v2.53.1` | 9090 | Metrics collection |
| `grafana` | `grafana/grafana:11.2.0` | 3001 | Dashboards for metrics |
| `litellm` | `ghcr.io/berriai/litellm:main-latest` | 4000 | LLM proxy with OTel support |

### Service Details

#### `postgres`
- Uses PostgreSQL 16 with `pgvector` extension.
- Extends with `vector`, `uuid-ossp`, and `pg_trgm` extensions.
- Healthcheck configured to verify database readiness.
- Volume: `postgres_data`

#### `pgadmin`
- Admin UI for PostgreSQL.
- Auto-imports server configuration from `configurations/pgadmin_servers.json`.
- Volume: `pgadmin_data`

#### `ollama`
- GPU-accelerated LLM runtime.
- Sets `MAX_LOADED_MODELS=2` and context size to 16384.
- Volume: `ollama_data`
- Port: `11434`

#### `ollama-init`
- One-time container to pull required models:
  - `bge-m3` (for RAG)
  - `qwen3.8:27b` (for design)
  - `qwen3-coder:30b` (for implementation)
  - `devstral:24b` (for review)

#### `searxng`
- Web search engine with JSON output enabled.
- Disables the limiter for local use.
- Runs 3 instances.
- Port: `8080`

#### `open-webui`
- RAG-enabled UI for managing specs and executing SDD functions.
- Mounts `functions/` and `workspace/specs/:ro` directories.
- Uses 4 volumes:
  - `open_webui_data`: main data
  - `webui_storage`: file storage
  - `webui_cache`: cache files
  - `webui_vector_db`: vector database
- Depends on: `postgres`, `ollama`, `searxng`

#### `mcpo-filesystem`
- Filesystem access for Open WebUI via Model Context Protocol.
- Port: `8000`
- Volume: `./workspace:/workspace:rw,z`

#### `otel-collector`
- OTLP gateway for observability.
- Port: `4317`, `4318`

#### `jaeger`
- Traces visualization.
- Port: `16686`

#### `prometheus`
- Metrics collection.
- Port: `9090`

#### `grafana`
- Dashboards for metrics.
- Port: `3001`

#### `litellm`
- LLM proxy with OTel support.
- Port: `4000`

## Network Topology

The stack uses a single bridge network named `sdd-net`, with services organized into layers:

1. **Core Layer**: `postgres`, `nats`
2. **Application Layer**: `open-webui`, `ollama`, `searxng`, `mcpo-filesystem`
3. **Admin Layer**: `pgadmin` (Note: nats-monitor is not defined in compose.yaml)
4. **Observability Layer**: `otel-collector`, `jaeger`, `prometheus`, `grafana`
5. **Maintenance Layer**: `ollama-init`

## Persistence

The stack uses the following named volumes for persistence:

| Volume | Purpose |
|--------|---------|
| `postgres_data` | PostgreSQL data |
| `pgadmin_data` | pgAdmin configuration and sessions |
| `ollama_data` | Ollama models and data |
| `nats_data` | NATS JetStream data |
| `open_webui_data` | Open WebUI main data |
| `webui_storage` | File storage for Open WebUI |
| `webui_cache` | Cache files for Open WebUI |
| `webui_vector_db` | Vector database for Open WebUI |
| `prometheus_data` | Prometheus metrics |
| `grafana_data` | Grafana dashboards |

## Configuration

### Environment Variables (`.env`)
The `.env` file contains configuration variables for all services. It's git-ignored and should contain sensitive information like passwords and API keys.

| Section | Variable | Description |
|--------|----------|-------------|
| PostgreSQL | `POSTGRES_PASSWORD` | Database password |
| PgAdmin | `PGADMIN_DEFAULT_EMAIL`, `PGADMIN_DEFAULT_PASSWORD` | Admin credentials |
| RAG | `OPEN_WEBUI_RAG_EMBEDDING_MODEL` | RAG embedding model |
| Ollama | `OLLAMA_HOST` | Host for Ollama API |
| NATS | `NATS_SERVER_URL` | NATS server URL |
| WebUI | `WEBUI_SECRET_KEY` | WebUI secret key |
| SearXNG | `SERPAPI_API_KEY` | API key for SerpApi (optional) |

### Configuration Files
- `configurations/pgadmin_servers.json`: PostgreSQL server configuration for pgAdmin.
- `configurations/searxng/settings.yml`: SearXNG search engine settings.
- `configurations/otel/config.yaml`: OpenTelemetry collector configuration.
- `configurations/prometheus/prometheus.yml`: Prometheus metrics collection configuration.
- `configurations/grafana/provisioning`: Grafana provisioning configuration.

### Initialization Scripts
- `init-scripts/01-extensions.sql`: SQL script to initialize database extensions (`vector`, `uuid-ossp`, `pg_trgm`).

## Spec-Driven Development (SDD)

The stack supports the full SDD workflow with three functions:

1. **`sdd_design.py`** - Uses `qwen3.8:27b` to generate design specifications from project specs.
2. **`sdd_implement.py`** - Uses `qwen3-coder:30b` to implement code based on design specifications.
3. **`sdd_review.py`** - Uses `devstral:24b` to review and validate implementation.

The workflow is:
```
workspace/specs → sdd_design → sdd_implement → sdd_review
```

## Hardware

This stack was developed and tested on the following local machine.
The 24 GB of VRAM is the key requirement for running the SDD models
(`qwen3-coder:30b`, `devstral:24b`) with `MAX_LOADED_MODELS=2`:

| Component | Specification |
|-----------|---------------|
| CPU | AMD Ryzen 9 7950X (16 cores / 32 threads) |
| GPU | NVIDIA GeForce RTX 3090 (24 GB VRAM) |
| RAM | 64 GB |
| OS  | Windows 11 Pro (64-bit) |

> **Note:** A minimum of 16 GB VRAM is recommended for loading the
> implementation/review models. Without an NVIDIA GPU, Ollama falls
> back to CPU inference, which is significantly slower.

## Access / Ports

| Service | Host Port | Purpose |
|--------|-----------|---------|
| Open WebUI | 3000 | Main UI for RAG and SDD functions |
| Ollama | 11434 | Local LLM inference API |
| SearXNG | 8080 | Private web search engine |
| NATS Monitor | 8222 | NATS monitoring UI |
| Postgres / PgAdmin / NATS | *(internal only)* | Not exposed to the host |

## Getting Started

1. Ensure podman is installed and running.
2. Check that `.env` contains all required variables (see "Configuration" section).
3. Start the stack:
   ```bash
   podman compose up -d
   ```
4. Wait for `ollama-init` to complete (this pulls models).
5. Open [http://localhost:3000](http://localhost:3000) in your browser.
6. Validate setup:
   - Check that Ollama is running: `ollama list`
   - Connect to PostgreSQL: `psql -h localhost -p 5432 -U postgres`
   - Test SearXNG: [http://localhost:8080](http://localhost:8080)
   - Check NATS: [http://localhost:8222](http://localhost:8222)

## Project Structure

```
.
├── compose.yaml
├── .env
├── .gitignore
├── backups/
├── configurations/
│   ├── pgadmin/
│   │   └── servers.json
│   └── searxng/
│       └── settings.yml
├── init-scripts/
│   └── 01-extensions.sql
├── functions/
│   ├── sdd_design.py
│   ├── sdd_implement.py
│   └── sdd_review.py
├── specs/
│   └── .gitkeep
└── README.md
```

## Notes / Caveats

- The `.env` file contains sensitive information (passwords and API keys) and should not be committed to version control.
- `pgadmin` is not exposed on a host port; it's only accessible within the podman network.
- The `backup` service runs once during startup and does not perform scheduled backups. The `./backups/` directory is not in `.gitignore`, which could lead to accidental commits of backup files.
- The `nats` service references `/etc/nats/nats-server.conf`, but no file is mounted at this path, which may cause startup failures.
#### `nats`
- Message broker with JetStream support.
- Volume: `nats_data`
- Internal port

#### `nats-monitor`
- NATS monitoring UI.
- Port: `8222`

#### `backup`
- One-time container to perform a PostgreSQL backup.
- Uses `pg_dump` to save to `./backups`.
- Internal port

## Notes / Caveats

- The `.env` file contains sensitive information (passwords and API keys) and should not be committed to version control.
- `pgadmin` is not exposed on a host port; it's only accessible within the podman network.
- The `nats` service references `/etc/nats/nats-server.conf`, but no file is mounted at this path, which may cause startup failures.
- The `backup` service was documented but does not exist in the current compose.yaml.
- The `nats-monitor` service was documented but does not exist in the current compose.yaml.

