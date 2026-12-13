#!/usr/bin/env bash
# setup-ollama-node.sh — set up an Apple-silicon Mac to serve a model to the gateway.
# Run it ON that Mac (not on the gateway):
#   ./scripts/setup-ollama-node.sh large   # main model:      qwen3-coder:30b (~19 GB)
#   ./scripts/setup-ollama-node.sh small   # always-on model: qwen2.5-coder:7b (~4.7 GB)
#
# It installs Ollama (Homebrew), runs it as a login service reachable from the
# LAN with memory-saving settings, and pulls the model. Model names must match
# config.yaml (coder-large / coder-small).
set -euo pipefail

ROLE="${1:-}"
case "$ROLE" in
  large) MODEL="qwen3-coder:30b";  KEEP_ALIVE="10m" ;;  # frees ~20 GB soon after use
  small) MODEL="qwen2.5-coder:7b"; KEEP_ALIVE="30m" ;;
  *) echo "Usage: $0 large|small" >&2; exit 1 ;;
esac

LABEL="local.llm-gateway.ollama"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/llm-gateway-ollama.log"
PORT=11434

info()    { echo "[INFO]  $*"; }
success() { echo "[OK]    $*"; }
warn()    { echo "[WARN]  $*"; }
error()   { echo "[ERROR] $*" >&2; exit 1; }

# 1. Preflight
[[ "$(uname)" == "Darwin" ]] || error "Run this on a Mac."
[[ "$(uname -m)" == "arm64" ]] || error "This Mac isn't Apple silicon: Ollama would run on the CPU only and be too slow."
command -v brew &>/dev/null || error "Install Homebrew from https://brew.sh first."

# 2. Install Ollama
if command -v ollama &>/dev/null; then
  success "Ollama installed ($(ollama --version 2>/dev/null | tail -1))."
else
  info "Installing Ollama via Homebrew..."
  brew install ollama
fi
OLLAMA_BIN="$(command -v ollama)"

# 3. Make sure nothing else is serving Ollama on this port
if pgrep -xq Ollama; then
  error "The Ollama desktop app is running. Quit it (menu bar icon > Quit) and remove it from System Settings > General > Login Items, then re-run."
fi
if brew services list 2>/dev/null | awk '$1=="ollama" {print $2}' | grep -qx started; then
  info "Stopping the Homebrew Ollama service (replaced by this one)..."
  brew services stop ollama
fi

# 4. Login service: listens on the LAN, one model and one request at a time,
#    quantised context cache (half the memory).
info "Writing $PLIST..."
mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$OLLAMA_BIN</string><string>serve</string></array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>OLLAMA_HOST</key><string>0.0.0.0:$PORT</string>
    <key>OLLAMA_FLASH_ATTENTION</key><string>1</string>
    <key>OLLAMA_KV_CACHE_TYPE</key><string>q8_0</string>
    <key>OLLAMA_NUM_PARALLEL</key><string>1</string>
    <key>OLLAMA_MAX_LOADED_MODELS</key><string>1</string>
    <key>OLLAMA_KEEP_ALIVE</key><string>$KEEP_ALIVE</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST
plutil -lint "$PLIST" >/dev/null || error "Generated plist is invalid: $PLIST"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
if lsof -nP -iTCP:$PORT -sTCP:LISTEN &>/dev/null; then
  error "Something else is already listening on port $PORT: $(lsof -nP -iTCP:$PORT -sTCP:LISTEN | awk 'NR==2 {print $1" (pid "$2")"}'). Stop it and re-run."
fi
launchctl bootstrap "gui/$(id -u)" "$PLIST"

info "Waiting for Ollama..."
for _ in $(seq 1 20); do
  curl -sf "http://localhost:$PORT/api/version" &>/dev/null && break
  sleep 1
done
curl -sf "http://localhost:$PORT/api/version" &>/dev/null || error "Ollama didn't start. See $LOG"
success "Ollama running as a login service (logs: $LOG)."

# 5. Pull the model
if ollama list 2>/dev/null | awk 'NR>1 {print $1}' | grep -qxF "$MODEL"; then
  success "Model $MODEL already present."
else
  info "Pulling $MODEL (this can take a while)..."
  ollama pull "$MODEL"
fi

# 6. What to put in the gateway's .env
IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
VAR="OLLAMA_$(echo "$ROLE" | tr '[:lower:]' '[:upper:]')_ADDR"
echo ""
echo "======================================================"
echo "  This Mac now serves $MODEL as coder-$ROLE."
echo ""
echo "  On the gateway, set in .env (then ./start.sh):"
echo "    ${VAR}=${IP:-<LAN IP of this Mac>}:$PORT"
echo ""
echo "  Next:"
echo "  - Give this Mac a fixed IP (DHCP reservation on your router)."
echo "  - Ollama has no password: allow only the gateway to reach port $PORT"
echo "    (see README: 'Restricting access to the Ollama Macs')."
if [[ "$ROLE" == "large" ]]; then
  echo "  - To serve while docked with the lid closed or display off: System Settings"
  echo "    > Battery > Options > 'Prevent automatic sleeping on power adapter"
  echo "    when the display is off'. When it sleeps, the gateway uses coder-small."
fi
echo "  Undo: launchctl bootout gui/\$(id -u)/$LABEL && rm $PLIST"
echo "======================================================"
