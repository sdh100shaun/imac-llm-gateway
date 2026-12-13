# shellcheck shell=bash
# Shared helpers for scripts/*.sh (sourced, not run).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
GATEWAY_URL="${GATEWAY_URL:-http://localhost:4000}"

[[ -f "$ENV_FILE" ]] || { echo "[ERROR] $ENV_FILE not found. Run ./setup.sh first." >&2; exit 1; }
MASTER_KEY="$(grep '^LITELLM_MASTER_KEY=' "$ENV_FILE" | cut -d= -f2-)"
[[ -n "$MASTER_KEY" ]] || { echo "[ERROR] LITELLM_MASTER_KEY is not set in .env." >&2; exit 1; }
