#!/usr/bin/env bash
set -euo pipefail

if [[ ! -f ".env" ]]; then
  echo "Erro: arquivo .env não encontrado."
  exit 1
fi

set -a
source .env
set +a

LLAMA_PORT="${LLAMA_ROUTER_PORT:-8002}"

echo "=== 1. Listando modelos no llama-router (porta ${LLAMA_PORT}) ==="
curl -fsS "http://127.0.0.1:${LLAMA_PORT}/v1/models" \
  -H "Authorization: Bearer ${LLAMA_API_KEY}" | grep -o '"id":"[^"]*"'

echo -e "\n=== 2. Testando hot-swap e inferência via LiteLLM (porta 4000) ==="
for MODEL in "muse-glimmer-1.5" "qwen4-35b-a3b" "ternary-bonsai-2.5-27b"; do
  echo -e "\n-> Testando: ${MODEL} (carregando na RTX 3090...)"
  START=$(date +%s)

  if [[ "${MODEL}" == "ternary-bonsai-2.5-27b" ]]; then
    EXTRA=""
  else
    EXTRA='"reasoning_effort": "low",'
  fi

  RESP=$(curl -fsS --max-time 600 "http://127.0.0.1:4000/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer ${LITELLM_MASTER_KEY}" \
    -d "{
      \"model\": \"${MODEL}\",
      ${EXTRA}
      \"max_tokens\": 64,
      \"messages\": [{\"role\": \"user\", \"content\": \"Responda apenas: OK ${MODEL} pronto.\"}]
    }")

  END=$(date +%s)
  ELAPSED=$((END - START))
  echo "  [OK] Concluído em ${ELAPSED}s"
  echo "  Payload: ${RESP}" | cut -c 1-220
done
