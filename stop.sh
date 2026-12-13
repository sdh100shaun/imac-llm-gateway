#!/usr/bin/env bash
# stop.sh — Stop the gateway containers. Spend data is kept (Postgres volume).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$SCRIPT_DIR"
docker compose down

echo "Gateway stopped. The Ollama Macs keep running."
