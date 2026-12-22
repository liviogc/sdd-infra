#!/usr/bin/env bash
set -u

FILES=(
  ".env"
  "compose.yaml"
  "models/models.ini"
  "configurations/litellm/config.yaml"
  "configurations/otel/config.yaml"
  "configurations/prometheus/prometheus.yml"
  "configurations/grafana/provisioning/datasources/datasources.yaml"
  "configurations/grafana/provisioning/dashboards/dashboards.yaml"
  "configurations/grafana/provisioning/dashboards/json/llama-cpp-rtx3090.json"
  "configurations/keycloak/realm-sdd.json"
  "configurations/pgadmin_servers.json"
)

DIRS=(
  "configurations/searxng"
  "init-scripts"
)

KEYS=(
  "POSTGRES_DB" "POSTGRES_USER" "POSTGRES_PASSWORD"
  "DB_URL" "PGVECTOR_URL"
  "LLAMA_API_KEY" "LITELLM_MASTER_KEY" "OPEN_TERMINAL_API_KEY"
  "WEBUI_SECRET_KEY" "KEYCLOAK_ADMIN_PASSWORD" "GRAFANA_PASSWORD"
)

ERRORS=0

echo "=== 1. Checking Required Files ==="
for f in "${FILES[@]}"; do
  if [[ -f "$f" ]]; then
    echo "  [OK] $f"
  else
    echo "  [MISSING] $f"
    ((ERRORS++))
  fi
done

echo -e "\n=== 2. Checking Required Directories ==="
for d in "${DIRS[@]}"; do
  if [[ -d "$d" ]]; then
    echo "  [OK] $d"
  else
    echo "  [MISSING] $d"
    ((ERRORS++))
  fi
done

echo -e "\n=== 3. Checking .env Keys ==="
if [[ -f ".env" ]]; then
  for k in "${KEYS[@]}"; do
    if grep -Eq "^[[:space:]]*${k}[[:space:]]*=[[:space:]]*[^[:space:]#]+" .env; then
      echo "  [OK] $k"
    else
      echo "  [EMPTY/MISSING] $k"
      ((ERRORS++))
    fi
  done
fi

echo -e "\n=== 4. Validating Compose Syntax ==="
if podman compose --env-file .env -f compose.yaml config --quiet; then
  echo "  [OK] compose.yaml syntax valid"
else
  echo "  [ERROR] compose.yaml validation failed"
  ((ERRORS++))
fi

if [[ $ERRORS -eq 0 ]]; then
  echo -e "\n[ALL CHECKS PASSED] Ready to run: podman compose --env-file .env -f compose.yaml up -d"
else
  echo -e "\n[FAILED] $ERRORS issue(s) found above."
  exit 1
fi
