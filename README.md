# SDD Local AI Infrastructure & Full-Stack Polyglot Workflow

Complete local, private, and observable AI development stack designed for **Spec-Driven Development (SDD)** across **Web**, **Mobile**, and **Polyglot Backends (Rust, C#, Java)**.

The entire stack is defined in [`compose.yaml`](./compose.yaml) and parameterized by [`.env`](./.env.example) — no hardcoded secrets, no manual container setup.

---

## 1. Target Hardware Profile

* **CPU:** AMD Ryzen 9 7950X (16 physical cores / 32 threads, 4.50 GHz)
* **RAM:** 64.0 GB DDR5 (63.2 GB usable)
* **GPU:** NVIDIA GeForce RTX 3090 (24 GB GDDR6X VRAM)
* **Storage:** NVMe SSD + Native WSL2 Podman Volume (`sdd-infra_models_data`) for high-speed model hot-swapping (~2.2 GB/s read throughput)

---

## 2. Quick Start

### Prerequisites

* Podman (with `podman compose`) running on WSL2
* NVIDIA Container Toolkit (for `nvidia.com/gpu=all` GPU passthrough)
* External models volume (created once):

```powershell
podman volume create sdd-infra_models_data
```

### 1. Configure the environment

`compose.yaml` reads all credentials and ports from `.env` via `--env-file`. Create it from the template and replace every `change-me`:

```powershell
Copy-Item .env.example .env
notepad .env
```

### 2. Validate everything before starting

The preflight scripts check that all required files exist, all mandatory `.env` keys are set, and `compose.yaml` parses correctly:

```powershell
.\preflight.ps1   # Windows / PowerShell
```

```bash
./preflight.sh    # Linux / WSL / Git Bash
```

### 3. Start the stack

```powershell
podman compose --env-file .env -f compose.yaml up -d
```

### 4. Download the GGUF models (~70 GB, first run only)

The `models-init` service (profile `init`) downloads Muse Glimmer 1.5, Qwen4-35B-A3B, and Ternary Bonsai 2.5 from Hugging Face into the native volume (requires `HF_TOKEN` in `.env`):

```powershell
podman compose --env-file .env -f compose.yaml --profile init up models-init
```

---

## 3. Repository Structure

```text
sdd-infra/
|-- compose.yaml                        # Single source of truth - all services, networks, volumes
|-- .env.example                        # Template for .env (secrets, ports, credentials)
|-- .env                                # Your local secrets (never committed)
|-- preflight.ps1 / preflight.sh        # Pre-startup validation (files, .env keys, compose syntax)
|-- test-models.ps1 / test-models.sh    # Sequential hot-swap benchmark via LiteLLM
|-- models/
|   +-- models.ini                      # llama-server --models-preset (models, ctx, offload, sampling)
|-- configurations/
|   |-- litellm/config.yaml             # LiteLLM router model definitions + OTel
|   |-- otel/config.yaml                # OTel Collector pipeline (traces/metrics/logs)
|   |-- prometheus/prometheus.yml       # Scrape targets (llama.cpp, GPU, node exporters)
|   |-- grafana/provisioning/           # Auto-provisioned datasources + RTX 3090 dashboard
|   |   |-- datasources/datasources.yaml
|   |   +-- dashboards/                 # dashboards.yaml + json/llama-cpp-rtx3090.json
|   |-- keycloak/realm-sdd.json         # SDD realm, clients, and users
|   |-- searxng/settings.yml            # Private meta-search engine config
|   +-- pgadmin_servers.json            # Auto-registered PostgreSQL server in pgAdmin
+-- init-scripts/
    +-- 01-extensions.sql               # Postgres extensions (pgvector) on first boot
```

---

## 4. Architecture Overview

All services run inside a dedicated Podman bridge network (`sdd-net`):

| Layer | Service | Port | Purpose |
| :--- | :--- | :---: | :--- |
| **Inference Router** | `sdd-llama-router` (`llama.cpp` CUDA) | `8002` | On-demand model loading & GPU hot-swapping (`--models-max 1`) |
| **Unified AI Proxy** | `sdd-litellm` | `4000` | Single OpenAI-compatible gateway, `drop_params`, and OTel tracing |
| **User Interface** | `sdd-openwebui` (`v0.14.3`) | `3000` | Chat, RAG (`bge-m3`), STT (`Whisper`), TTS (`Kokoro`), and MCP tools |
| **Text-to-Speech** | `kokoro-tts` (CPU) | `8880` | OpenAI-compatible Kokoro TTS endpoint (preserves 100% of VRAM) |
| **Agent Terminal** | `sdd-open-terminal` | `8001` | Web terminal & ACP agent host for **Cline** (`cline --acp`) |
| **Identity / SSO** | `sdd-keycloak` (`v26.1`) | `8090` | OpenID Connect authentication provider |
| **Database & RAG** | `sdd-postgres` (`pgvector` PG17) | `5432` | Application persistence and 1024-dim vector storage (`bge-m3`) |
| **DB Admin** | `sdd-pgadmin` | `5050` | Web management for PostgreSQL |
| **Event Bus** | `sdd-nats` (NATS JetStream) | `4222` | Async messaging and event-driven microservices |
| **Web Search** | `sdd-searxng` | `8080` | Private local meta-search engine for Open WebUI |
| **Model Downloader** | `sdd-models-init` (profile `init`) | — | One-shot GGUF download from Hugging Face into the models volume |
| **Observability** | `sdd-otel-collector` | `4317/4318` | OpenTelemetry gRPC/HTTP ingestion pipeline |
| **Tracing** | `sdd-jaeger` | `16686` | Distributed request traces (Open WebUI -> LiteLLM -> llama.cpp) |
| **Metrics** | `sdd-prometheus` + `nvidia-gpu-exporter` + `sdd-node-exporter` | `9090` / `9835` / `9100` | Time-series scraping for `llama.cpp`, RTX 3090, and Ryzen 9 7950X telemetry |
| **Logs** | `sdd-loki` (`v3.3.2`) | `3100` | OTLP log aggregation |
| **Dashboards** | `sdd-grafana` (`v11.2.0`) | `3001` | Real-time RTX 3090 & LLM throughput dashboards (auto-provisioned) |
---

## 5. Local LLM Roster & Benchmark Performance

Configured in [`models/models.ini`](./models/models.ini) and stored in the native WSL2 volume `sdd-infra_models_data`:

| Model ID | Architecture & Quantization | Context | Cold Swap + Inference | Prompt Prefill | Generation Speed | Best Use Case |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **`muse-glimmer-1.5`** | 30B Hybrid + DFlash Drafter (`UD-Q4_K_XL`) | `131,072` | `16.81 s` | `451.0 tok/s` | **`109.6 tok/s`** | Daily coding in Cline, React Web, and Expo Mobile UI |
| **`qwen4-35b-a3b`** | 35B MoE + Q8_0 Engram + MTP (`UD-Q4_K_XL`) | `65,536` | `14.83 s` | `77.0 tok/s` | **`47.4 tok/s`** | Complex backend logic (Rust/C#/Java), SQL, debugging |
| **`ternary-bonsai-2.5-27b`** | 27B 1.58-bit Ternary + MTP (`Q2_0-mtp`) | `262,144` | `7.38 s` | `123.8 tok/s` | **`92.3 tok/s`** | Full-repo analysis, long specs, large OpenAPI contracts |

### Key Hardware Tuning Applied

* **CPU Threading:** `threads = 16` and `threads-batch = 16` matched to the 16 physical Zen 4 cores of the Ryzen 9 7950X (avoiding SMT contention).
* **Qwen4 Hybrid Offload:** Layers `0..21` + attention kept in the 24 GB VRAM of the RTX 3090; Engram table (`20.75 GB`) and experts `22..39` mapped via `mmap` into the 64 GB DDR5 RAM.
* **KV Cache Quantization:** `cache-type-k = q8_0` and `cache-type-v = q8_0` with `flash-attn = on` to fit 64k–262k context windows inside 24 GB VRAM without PCIe spill.

---

## 6. Operations & Maintenance Commands

### Start / Stop the Stack

```powershell
# Start all infrastructure services
podman compose --env-file .env -f compose.yaml up -d

# Stop all services
podman compose --env-file .env -f compose.yaml down
```

### Sync models.ini Changes or Download Models

Whenever `models/models.ini` is updated on Windows, sync it into the native WSL2 volume and reload the router:

```powershell
podman compose --env-file .env -f compose.yaml --profile init up models-init
podman restart sdd-llama-router
Start-Sleep -Seconds 3
podman restart sdd-litellm
```

### Run Sequential Hot-Swap Benchmark

Benchmarks cold-swap + inference for all three models through LiteLLM (`http://localhost:4000`):

```powershell
.\test-models.ps1   # Windows / PowerShell
```

```bash
./test-models.sh    # Linux / WSL / Git Bash
```

### Export / Backup the Native Models Volume (~70 GB)

```powershell
podman volume export sdd-infra_models_data -o models_backup.tar
```
---

## 8. Quick Access URLs

| Service | URL |
| :--- | :--- |
| Open WebUI | http://localhost:3000 |
| Grafana Telemetry | http://localhost:3001 (Dashboard: Local LLM -> llama.cpp Router - RTX 3090 Telemetry) |
| Jaeger Traces | http://localhost:16686 |
| Prometheus | http://localhost:9090 |
| LiteLLM API | http://localhost:4000/v1 |
| Keycloak SSO | http://localhost:8090 |
| pgAdmin | http://localhost:5050 |
| SearXNG | http://localhost:8080 |
| Kokoro TTS | http://localhost:8880 |
| Open Terminal | http://localhost:8001 |