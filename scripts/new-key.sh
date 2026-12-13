#!/usr/bin/env bash
# new-key.sh — create a virtual key for one client/device, with its own budget.
#   ./scripts/new-key.sh <alias> <monthly-budget-usd> [models]
#   ./scripts/new-key.sh macbook 50
#   ./scripts/new-key.sh devcontainer 10 coder-large,coder-small   # local models only
# The budget resets every 30 days. A warning threshold (soft budget) is set at 80%.
# Default models: coder-large,coder-small,claude-fallback,qwen-coder (alias)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

ALIAS="${1:-}"; BUDGET="${2:-}"; MODELS="${3:-coder-large,coder-small,claude-fallback,qwen-coder}"
[[ "$ALIAS" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "Usage: $0 <alias> <monthly-budget-usd> [models]  (alias: letters, digits, - or _)" >&2; exit 1; }
[[ "$BUDGET" =~ ^[0-9]+(\.[0-9]+)?$ ]] || { echo "Budget must be a number of US dollars, e.g. 50" >&2; exit 1; }
[[ "$MODELS" =~ ^[A-Za-z0-9_.,:-]+$ ]] || { echo "Models must be a comma-separated list of model names" >&2; exit 1; }

SOFT="$(awk "BEGIN { printf \"%.2f\", $BUDGET * 0.8 }")"
MODELS_JSON="\"$(echo "$MODELS" | sed 's/,/","/g')\""

RESPONSE="$(curl -sS -X POST "$GATEWAY_URL/key/generate" \
  -H "Authorization: Bearer $MASTER_KEY" -H "Content-Type: application/json" \
  -d "{\"key_alias\":\"$ALIAS\",\"max_budget\":$BUDGET,\"soft_budget\":$SOFT,\"budget_duration\":\"30d\",\"models\":[$MODELS_JSON]}")"

KEY="$(printf '%s' "$RESPONSE" | grep -o '"key":"[^"]*"' | head -1 | cut -d'"' -f4)"
if [[ -z "$KEY" ]]; then
  echo "[ERROR] Key not created. Gateway said:" >&2
  printf '%s\n' "$RESPONSE" >&2
  exit 1
fi
echo "Key for '$ALIAS' (budget \$$BUDGET / 30 days, warning at \$$SOFT, models: $MODELS):"
echo "$KEY"
echo "It is shown only once: store it in that device's password manager or env, not in git."
