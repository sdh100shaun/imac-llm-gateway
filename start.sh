#!/usr/bin/env bash
# start.sh — Start Ollama (if not running) and the LiteLLM Docker gateway
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Start Ollama natively if it isn't answering (uses Apple Metal GPU)
if ! curl -sf http://localhost:11434 &>/dev/null; then
  echo "Starting Ollama..."
  brew services start ollama 2>/dev/null || (ollama serve &>/dev/null &)
  for _ in $(seq 1 10); do
    curl -sf http://localhost:11434 &>/dev/null && break
    sleep 1
  done
fi

# Start LiteLLM via Docker Compose
cd "$SCRIPT_DIR"
docker compose up -d

echo "Gateway starting at http://localhost:4000"
echo "View logs: docker compose logs -f"
