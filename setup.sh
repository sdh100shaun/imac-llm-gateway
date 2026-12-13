#!/usr/bin/env bash
# setup.sh — One-shot setup for LiteLLM gateway on iMac
# Sets up .env and starts the gateway (LiteLLM, Redis, Postgres, ollama-proxy) via Docker Compose.
# The models themselves run on other Macs: set those up with scripts/setup-ollama-node.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LITELLM_PORT=4000

###############################################################################
# Helpers
###############################################################################
info()    { echo "[INFO]  $*"; }
success() { echo "[OK]    $*"; }
warn()    { echo "[WARN]  $*"; }
error()   { echo "[ERROR] $*" >&2; exit 1; }

require_cmd() {
  command -v "$1" &>/dev/null || error "'$1' is required but not found. $2"
}

###############################################################################
# 1. Preflight checks
###############################################################################
info "Checking prerequisites..."

[[ "$(uname)" == "Darwin" ]] || error "This script is designed for macOS."

require_cmd docker "Install Docker Desktop from https://www.docker.com/products/docker-desktop/ first."

docker info &>/dev/null || error "Docker Desktop is not running. Please start it and re-run this script."
success "Prerequisites OK."

###############################################################################
# 2. Set up .env
###############################################################################
ENV_FILE="$SCRIPT_DIR/.env"
ENV_EXAMPLE="$SCRIPT_DIR/.env.example"

if [[ -f "$ENV_FILE" ]]; then
  info ".env already exists — skipping creation."
else
  info "Creating .env from .env.example..."
  cp "$ENV_EXAMPLE" "$ENV_FILE"
fi

# Prompt for ANTHROPIC_API_KEY if placeholder is still present
if grep -q "^ANTHROPIC_API_KEY=sk-ant-\.\.\." "$ENV_FILE" || grep -q "^ANTHROPIC_API_KEY=$" "$ENV_FILE"; then
  read -rp "Enter your Anthropic API key (or press Enter to skip): " ANTHROPIC_KEY
  if [[ -n "$ANTHROPIC_KEY" ]]; then
    # macOS-compatible sed (in-place with empty backup extension)
    sed -i '' "s|^ANTHROPIC_API_KEY=.*|ANTHROPIC_API_KEY=${ANTHROPIC_KEY}|" "$ENV_FILE"
    success "ANTHROPIC_API_KEY set."
  else
    warn "ANTHROPIC_API_KEY not set — Claude fallback will not work."
  fi
else
  success "ANTHROPIC_API_KEY already configured."
fi

# Auto-generate LITELLM_MASTER_KEY if still using the default placeholder
if grep -q "^LITELLM_MASTER_KEY=sk-dvsa-local-master-key" "$ENV_FILE"; then
  GENERATED_KEY="sk-$(openssl rand -hex 16)"
  sed -i '' "s|^LITELLM_MASTER_KEY=.*|LITELLM_MASTER_KEY=${GENERATED_KEY}|" "$ENV_FILE"
  info "Generated LITELLM_MASTER_KEY: $GENERATED_KEY"
  success "LITELLM_MASTER_KEY updated in .env."
fi

# Addresses of the Macs that run the models (host:port, e.g. 192.168.1.20:11434)
ask_addr() {
  local var="$1" what="$2" value
  if ! grep -q "^${var}=." "$ENV_FILE"; then
    read -rp "Address of the ${what} Ollama Mac (host:port, e.g. 192.168.1.20:11434): " value
    [[ "$value" =~ ^[A-Za-z0-9.-]+:[0-9]+$ ]] || error "Expected host:port, got '${value}'."
    if grep -q "^${var}=" "$ENV_FILE"; then
      sed -i '' "s|^${var}=.*|${var}=${value}|" "$ENV_FILE"
    else
      echo "${var}=${value}" >> "$ENV_FILE"
    fi
    success "${var} set."
  fi
}
ask_addr OLLAMA_LARGE_ADDR "main (coder-large)"
ask_addr OLLAMA_SMALL_ADDR "always-on (coder-small)"

# Generate the Postgres password if missing
if ! grep -q "^POSTGRES_PASSWORD=." "$ENV_FILE"; then
  PG_PW="$(openssl rand -hex 24)"
  if grep -q "^POSTGRES_PASSWORD=" "$ENV_FILE"; then
    sed -i '' "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=${PG_PW}|" "$ENV_FILE"
  else
    echo "POSTGRES_PASSWORD=${PG_PW}" >> "$ENV_FILE"
  fi
  success "POSTGRES_PASSWORD generated."
fi

# Replace the placeholder admin UI password
if grep -q "^UI_PASSWORD=changeme$" "$ENV_FILE"; then
  UI_PW="$(openssl rand -hex 12)"
  sed -i '' "s|^UI_PASSWORD=.*|UI_PASSWORD=${UI_PW}|" "$ENV_FILE"
  success "UI_PASSWORD generated (see .env)."
fi

###############################################################################
# 3. Check the committed config files are present
###############################################################################
for f in config.yaml docker-compose.yml haproxy.cfg; do
  [[ -f "$SCRIPT_DIR/$f" ]] || error "$f is missing — restore it from git (git checkout -- $f)."
done
success "config.yaml, docker-compose.yml and haproxy.cfg present."

###############################################################################
# 4. Start the gateway via Docker Compose
###############################################################################
info "Starting LiteLLM container..."
cd "$SCRIPT_DIR"
docker compose pull --quiet
docker compose up -d
success "LiteLLM container started."

###############################################################################
# 5. Health check — wait for LiteLLM to be ready
###############################################################################
info "Waiting for LiteLLM to be healthy (up to 120s; first start runs database migrations)..."
for i in $(seq 1 40); do
  if curl -sf "http://localhost:${LITELLM_PORT}/health/liveliness" &>/dev/null; then
    success "LiteLLM is healthy!"
    break
  fi
  sleep 3
  if [[ "$i" -eq 40 ]]; then
    warn "LiteLLM did not respond in time. Check logs with: docker compose logs -f"
  fi
done

###############################################################################
# 6. Print summary
###############################################################################
MASTER_KEY=$(grep "^LITELLM_MASTER_KEY=" "$ENV_FILE" | cut -d= -f2-)

echo ""
echo "======================================================"
echo "  LLM Gateway Setup Complete"
echo "======================================================"
echo "  Gateway URL  : http://localhost:${LITELLM_PORT}"
echo "  Models       : coder-large -> coder-small -> claude-fallback (claude-opus-5-5)"
echo "  Ollama Macs  : $(grep "^OLLAMA_LARGE_ADDR=" "$ENV_FILE" | cut -d= -f2-) (large), $(grep "^OLLAMA_SMALL_ADDR=" "$ENV_FILE" | cut -d= -f2-) (small)"
echo "  Redis cache  : enabled (internal to the compose network)"
echo "  Spend/budgets: Postgres, admin UI at http://localhost:${LITELLM_PORT}/ui"
echo "  Master key   : ${MASTER_KEY}"
echo ""
echo "  Test commands:"
echo ""
echo "  # List models"
echo "  curl http://localhost:${LITELLM_PORT}/models \\"
echo "    -H \"Authorization: Bearer ${MASTER_KEY}\""
echo ""
echo "  # Chat completion (best available local model, Claude as last resort)"
echo "  curl -X POST http://localhost:${LITELLM_PORT}/chat/completions \\"
echo "    -H \"Content-Type: application/json\" \\"
echo "    -H \"Authorization: Bearer ${MASTER_KEY}\" \\"
echo "    -d '{\"model\": \"coder-large\", \"messages\": [{\"role\": \"user\", \"content\": \"Write a Python hello world\"}]}'"
echo ""
echo "  # Create a key per device (uses the master key):"
echo "  ./scripts/new-key.sh macbook 50"
echo ""
echo "  # Manage:"
echo "  ./start.sh   — start gateway"
echo "  ./stop.sh    — stop gateway"
echo "  ./scripts/spend.sh — spend so far"
echo "  ./scripts/backup-db.sh — back up spend data"
echo "  docker compose logs -f — view logs"
echo "======================================================"
