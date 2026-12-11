# SDD Infrastructure Stack

This repository provides a fully-local, GPU-accelerated infrastructure for Spec-Driven Development (SDD) projects. The single source of truth for the stack is [`compose.yaml`](compose.yaml): every service, port, volume, and environment variable of the infrastructure is defined there.

## Overview

The stack supports the full SDD workflow using two complementary front-ends:

1. **Spec creation** — use **Open WebUI** (RAG-enabled, [http://localhost:3000](http://localhost:3000)) to draft, organize, and query project specifications (FR/NFR/CON/ADR).
2. **Planning & development** — use **VS Code** with the **Cline** extension to plan the implementation and write code, talking to the local LLM served by Ollama/LiteLLM.

```text
+---------------------------+      +---------------------------+
|  Open WebUI (specs, RAG)  | ---> |  Ollama                   |
|  :3000  spec creation     |      |  :11434  qwen4:35b-a3b    |
+---------------------------+      |  + bge-m3 (embeddings)    |
                                   +---------------------------+
+---------------------------+             |
|  VS Code + Cline          |             v
|  :11434 / :4000 (LLM)     |   +-----------------+  +-----------------+
|  planning & development   |   | PostgreSQL      |  | SearXNG (search)|
+---------------------------+   | (pgvector) :5432|  | :8080           |
                                +-----------------+  +-----------------+
                                          |
                                +-----------------+  +-----------------+
                                | NATS (JetStream)|  | Keycloak (OIDC) |
                                | :4222 / :8222   |  | :8090           |
                                +-----------------+  +-----------------+
```

**Data flow:**
1. Specifications are created and enriched with RAG in Open WebUI.
2. VS Code + Cline reads the specs and plans/implements code against the local LLM.
3. Ollama serves the LLM runtime; models are pulled automatically by `ollama-init`.
4. PostgreSQL (pgvector) stores Open WebUI data and vector embeddings.
5. NATS provides messaging between services; SearXNG provides private web search.
6. The observability layer (OTel Collector → Jaeger/Prometheus/Grafana) collects traces and metrics.

## Models

| Model           | Purpose                                                 |
|-----------------|---------------------------------------------------------|
| `qwen4:35b-a3b` | Main LLM — planning, design, implementation, and review |
| `bge-m3`        | Embedding model for RAG                                 |

Models are pulled automatically by the one-time `ollama-init` container.

## Hardware

This stack was developed and tested on the following local machine:

| Component | Specification                             |
|-----------|-------------------------------------------|
| CPU       | AMD Ryzen 9 7950X (16 cores / 32 threads) |
| GPU       | NVIDIA GeForce RTX 3090 (24 GB VRAM)      |
| RAM       | 60 GB                                     |
| OS        | Windows 11 Pro (64-bit)                   |

> **Note:** The 24 GB of VRAM is the key requirement for running `qwen4:35b-a3b` (with `OLLAMA_MAX_LOADED_MODELS=2`, flash attention, and `q8_0` KV cache quantization to fit the context window). Without an NVIDIA GPU, Ollama falls back to CPU inference, which is significantly slower.

## Services

All services are defined in [`compose.yaml`](compose.yaml) and joined in a single bridge network (`sdd-net`).

| Service         | Image                                          | Host Port(s)      | Purpose                                                      |
|-----------------|------------------------------------------------|-------------------|--------------------------------------------------------------|
| `open-webui`    | `ghcr.io/open-webui/open-webui:0.14.0-cuda`    | 3000              | Central UI: spec creation, RAG chat, tool access             |
| `ollama`        | `ollama/ollama:latest`                         | 11434             | Local LLM inference API (`qwen4:35b-a3b`, `bge-m3`)          |
| `ollama-init`   | `ollama/ollama:latest`                         | —                 | One-time model pull                                          |
| `searxng`       | `searxng/searxng:latest`                       | 8080              | Private web search engine                                    |
| `postgres`      | `pgvector/pgvector:pg17`                       | 5432              | Database + vector store (pgvector)                           |
| `pgadmin`       | `dpage/pgadmin4:latest`                        | 5050              | PostgreSQL administration UI                                 |
| `nats`          | `nats:2.10-alpine`                             | 4222, 8222        | Message broker (JetStream) + monitoring                      |
| `keycloak`      | `quay.io/keycloak/keycloak:26.1`               | 8090              | OpenID Connect provider for Open WebUI                       |
| `open-terminal` | `ghcr.io/open-webui/open-terminal:latest`      | 8001              | Web terminal with LLM support (Cline/CLI agents via LiteLLM) |
| `litellm`       | `ghcr.io/berriai/litellm:main-latest`          | 4000              | LLM proxy with OTel support                                  |
| `otel-collector`| `otel/opentelemetry-collector-contrib:0.112.0` | 4317, 4318, 13133 | OTLP gateway for observability                               |
| `jaeger`        | `jaegertracing/all-in-one:1.62.0`              | 16686             | Trace visualization                                          |
| `prometheus`    | `prom/prometheus:v2.53.1`                      | 9090              | Metrics collection                                           |
| `grafana`       | `grafana/grafana:11.2.0`                       | 3001              | Metrics dashboards                                           |
| `loki`          | `grafana/loki:3.3.2`                           | 3100              | Log aggregation (prometheus stack)                             |

### Service Layers

1. **Core layer**: `postgres`, `nats`
2. **Application layer**: `open-webui`, `ollama`, `searxng`, `open-terminal`
3. **Admin/identity layer**: `pgadmin`, `keycloak`
4. **Observability layer**: `otel-collector`, `jaeger`, `prometheus`, `grafana`, `loki`, `litellm`
5. **Maintenance layer**: `ollama-init`

### Service Details

#### `postgres`
- PostgreSQL 17 with the `pgvector` extension.
- Initializes extensions via `init-scripts/01-extensions.sql` (`vector`, `uuid-ossp`, `pg_trgm`).
- Tuned for the local hardware (`shared_buffers=2GB`, `effective_cache_size=8GB`).
- Volume: `postgres_data` · Host port: `5432`

#### `pgadmin`
- Admin UI for PostgreSQL, auto-importing server configuration from `configurations/pgadmin_servers.json`.
- Volume: `pgadmin_data` · Host port: `5050`

#### `ollama`
- GPU-accelerated LLM runtime (NVIDIA device passthrough).
- `OLLAMA_MAX_LOADED_MODELS=2`, flash attention enabled, KV cache quantized to `q8_0`, context length defaults to `131072` (configurable via `OLLAMA_CONTEXT_LENGTH` in `.env`).
- Volume: `ollama_data` · Host port: `11434`

#### `ollama-init`
- One-time container that pulls the required models from Ollama:
  - `bge-m3` (embeddings/RAG)
  - `qwen4:35b-a3b` (planning, implementation, and review)
- Open WebUI waits for this container to complete successfully before starting.

#### `open-webui`
- Central UI for spec creation and RAG chat.
- Backed by PostgreSQL + pgvector for storage and vector search (`VECTOR_DB=pgvector`).
- RAG: `bge-m3` embeddings, hybrid search, chunking tuned via `CHUNK_SIZE`/`CHUNK_OVERLAP`.
- Web search via SearXNG (and optional SerpApi).
- OIDC single sign-on via Keycloak.
- Machine connection to `open-terminal` for tool access.
- OpenTelemetry traces/metrics/logs exported to `otel-collector` (gRPC `4317`).
- Volume: `open_webui_data` · Host port: `3000` (configurable via `WEBUI_HOST_PORT`)

#### `searxng`
- Private, self-hosted web search engine used by Open WebUI for web results.
- Configuration bind-mounted from `configurations/searxng/` (`settings.yml`).
- Host port: `8080`

#### `nats`
- Message broker with JetStream persistence (`-js`), monitoring UI on port 8222.
- Volume: `nats_data` · Host ports: `4222` (clients), `8222` (monitor)

#### `keycloak`
- OIDC provider for Open WebUI; imports the `sdd` realm from `configurations/keycloak/realm-sdd.json`.
- Volume: `keycloak_data` · Host port: `8090`

#### `open-terminal`
- Web-based terminal (host port `8001`) with LLM-backed CLI agents (e.g. Cline) routed through LiteLLM.
- Mounts `C:/Projetos/SDD-projects` into the container so specs/code can be edited from the host.
- Volume: `open-terminal`

#### `litellm`
- LLM proxy in front of Ollama, with OpenTelemetry export.
- Host port: `4000` — use `http://localhost:4000/v1` as an OpenAI-compatible endpoint.

#### Observability stack
- `otel-collector` receives OTLP traces/metrics/logs from Open WebUI and LiteLLM (HTTP `4318`, gRPC `4317`).
- `jaeger` visualizes traces (UI `16686`, OTLP `14268`); `prometheus` scrapes metrics (`9090`); `loki` aggregates logs (`3100`); `grafana` renders dashboards (`3001`).
- Grafana is pre-provisioned with datasources/dashboards from `configurations/grafana/provisioning/`.
- Volumes: `prometheus_data`, `grafana_data`, `loki_data`

## Spec-Driven Development (SDD) Workflow

The intended day-to-day workflow with this stack:

1. **Create specs in Open WebUI**
   - Open [http://localhost:3000](http://localhost:3000) and sign in (OIDC via Keycloak).
   - Create knowledge base documents for your specs (FR/NFR/CON/ADR). RAG with `bge-m3` embeddings makes them searchable.
   - Ask `qwen4:35b-a3b` questions against the specs to draft and refine them.
2. **Plan & develop in VS Code + Cline**
   - Open your project folder in VS Code with the Cline extension installed.
   - Point Cline at the local LLM: Ollama at `http://localhost:11434` (or LiteLLM at `http://localhost:4000/v1` as an OpenAI-compatible API).
   - Use the specs (created in step 1, kept in your project folder) as the source of truth; Cline plans the implementation and writes the code with `qwen4:35b-a3b`.
3. **Review**
   - Use `qwen4:35b-a3b` in Cline (or Open WebUI) to review the implementation against the specs, iterating until the specs are satisfied.

## Requirements

- **Podman** (v4+; on Windows it runs a WSL-based `podman machine` under the hood)
- **podman-compose** (provides the `podman compose` subcommand): `pip install podman-compose`
- **NVIDIA GPU** with drivers installed (for GPU acceleration via Ollama)
- **NVIDIA Container Toolkit** inside the Podman machine (needed to generate the CDI spec for GPU passthrough: `nvidia-ctk cdi generate`)
- **Open WebUI-compatible web browser** (Chrome, Firefox, etc.)

## Setup

1. **Clone the repository** and navigate into the directory:
   ```bash
   cd c:\Projetos\Infraestrutura-geral\sdd-infra
   ```

2. **Create the environment file:**
   ```bash
   cp .env.example .env
   ```

3. **Start the stack** (this is the single source of truth for the infrastructure):
   ```bash
   podman compose --env-file .env -f compose.yaml up -d
   ```
   The first start takes a few minutes: it downloads the images and the `qwen4:35b-a3b` + `bge-m3` models.

4. **Check the status:**
   ```bash
   podman compose --env-file .env -f compose.yaml ps
   ```
   All services should be `running` (or `exited (0)` for `ollama-init`, which is expected — it finishes after pulling the models).

5. **Verify Ollama:**
   ```bash
   curl http://localhost:11434/api/tags
   ```
   You should see `qwen4:35b-a3b` and `bge-m3` in the model list.

## Usage

### Spec creation (Open WebUI)

- Open [http://localhost:3000](http://localhost:3000) and sign in via Keycloak OIDC.
- Create knowledge base documents with your specifications (FR/NFR/CON/ADR).
- Chat with `qwen4:35b-a3b` using RAG over the knowledge base to draft/refine the specs.

### Planning & development (VS Code + Cline)

- Install the **Cline** extension in VS Code (this repo's `.vscode/settings.json` loads `.env` into the terminal via `python.terminal.useEnvFile`).
- Configure Cline's API provider to use the local LLM:
  - **Ollama provider**: base URL `http://localhost:11434`, model `qwen4:35b-a3b`
  - **OpenAI-compatible provider** (via LiteLLM): base URL `http://localhost:4000/v1`, model `qwen4:35b-a3b`, API key from `.env` (`LITELLM_MASTER_KEY`)
- Open your project specs as the source of truth and let Cline plan and implement against them.

### Admin & monitoring

| Service | URL |
|---------|-----|
| Open WebUI | [http://localhost:3000](http://localhost:3000) |
| Ollama API | [http://localhost:11434](http://localhost:11434) |
| LiteLLM proxy | [http://localhost:4000](http://localhost:4000) (`/v1` OpenAI-compatible) |
| SearXNG | [http://localhost:8080](http://localhost:8080) |
| pgAdmin | [http://localhost:5050](http://localhost:5050) |
| Keycloak | [http://localhost:8090](http://localhost:8090) |
| NATS monitoring | [http://localhost:8222](http://localhost:8222) |
| Open Terminal | [http://localhost:8001](http://localhost:8001) |
| Jaeger | [http://localhost:16686](http://localhost:16686) |
| Prometheus | [http://localhost:9090](http://localhost:9090) |
| Grafana | [http://localhost:3001](http://localhost:3001) |
| Loki    | [http://localhost:3100](http://localhost:3100) |

## Project Structure

```
sdd-infra/
├── compose.yaml                     # Single source of truth for the stack
├── .env                             # Secrets and configuration (not committed)
├── .env.example                       # Template for .env
├── .vscode/
│   ├── settings.json                     # VS Code: load .env into terminal
│   └── extensions.json                     # Recommended VS Code extensions
├── init-scripts/
│   └── 01-extensions.sql              # PostgreSQL extensions (vector, uuid-ossp, pg_trgm)
├── configurations/
│   ├── pgadmin_servers.json            # pgAdmin auto-import
│   ├── grafana/
│   │   └── provisioning/               # Grafana datasources/dashboards (auto-loaded)
│   ├── keycloak/
│   │   └── realm-sdd.json              # Keycloak realm sdd import
│   ├── litellm/
│   │   └── config.yaml                 # LiteLLM model routing
│   ├── otel/
│   │   └── config.yaml                 # OTel collector pipelines
│   ├── prometheus/
│   │   └── prometheus.yml              # Prometheus scrape config
│   └── searxng/
│       └── settings.yml                # SearXNG settings
└── README.md
```

Named volumes (`postgres_data`, `ollama_data`, `open_webui_data`, `nats_data`, `pgadmin_data`, `prometheus_data`, `grafana_data`, `keycloak_data`, `open-terminal`, `loki_data`) are created by Podman on first start.

## Customization

Adjust the stack in two places:

- **`compose.yaml`**: images, ports, volumes, healthchecks, and service wiring.
- **`.env`**: credentials and tunables. Notable variables:
  - `OLLAMA_CONTEXT_LENGTH` (compose default `131072`) — adjust according to your available VRAM.
  - `OLLAMA_MAX_LOADED_MODELS` (default `2` — `qwen4:35b-a3b` + `bge-m3`).
  - `EMBEDDING_ENGINE`, `EMBEDDING_MODEL`, `CHUNK_SIZE`, `CHUNK_OVERLAP`, `RAG_TOP_K` — RAG behavior.
  - `WEBUI_HOST_PORT`, `GRAFANA_USER`, `GRAFANA_PASSWORD`, `KEYCLOAK_ADMIN`, etc.

After changing `.env`, apply with:
```bash
podman compose --env-file .env -f compose.yaml up -d
```

## Troubleshooting

**Ollama not using the GPU:**
```bash
podman exec sdd-ollama nvidia-smi
```
Ensure the Podman machine has GPU access enabled (`podman machine` WSL backend with NVIDIA drivers available) and that the CDI spec for the GPU exists inside the machine (`nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml`, then reinstall with `podman system migrate` if needed).

**Podman machine runs out of memory:**
The WSL machine defaults to a small memory allocation; the stack expects plenty of headroom (`shared_buffers=2GB` alone). Increase it:
```bash
podman machine set podman-machine-default --memory 16384 --cpus 16
podman machine stop; podman machine start
```

**Open WebUI stuck on "starting":**
Open WebUI waits for `ollama-init` (model pull) to complete. Check its logs:
```bash
podman compose --env-file .env -f compose.yaml logs ollama-init
```

**Model not found (`qwen4:35b-a3b`):**
```bash
podman exec sdd-ollama ollama pull qwen4:35b-a3b
```

**Reset everything:**
```bash
podman compose --env-file .env -f compose.yaml down -v
```
> ⚠️ This removes all volumes (`postgres_data`, `ollama_data`, `open_webui_data`, ...), i.e. all data and downloaded models.