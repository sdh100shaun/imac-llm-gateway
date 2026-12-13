#!/usr/bin/env bash
# start.sh — Start the gateway (LiteLLM, Redis, Postgres, ollama-proxy).
# The models run on the Ollama Macs (scripts/setup-ollama-node.sh); they start
# on their own at login.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

for var in OLLAMA_LARGE_ADDR OLLAMA_SMALL_ADDR POSTGRES_PASSWORD; do
  grep -q "^${var}=." .env 2>/dev/null || { echo "[ERROR] ${var} is not set in .env. Run ./setup.sh." >&2; exit 1; }
done

docker compose up -d

echo "Gateway starting at http://localhost:4000"
echo "View logs: docker compose logs -f"
echo "Which Ollama Macs are reachable: docker compose logs ollama-proxy | grep -E 'UP|DOWN'"
