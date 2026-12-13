#!/usr/bin/env bash
# spend.sh — total spend against the gateway budget, and spend per key.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_common.sh"

echo "== Total (this budget period) =="
curl -sS "$GATEWAY_URL/global/spend" -H "Authorization: Bearer $MASTER_KEY"; echo
echo "== Top keys by spend =="
curl -sS "$GATEWAY_URL/global/spend/keys?limit=20" -H "Authorization: Bearer $MASTER_KEY"; echo
echo "More detail: $GATEWAY_URL/ui (login in .env: UI_USERNAME / UI_PASSWORD)"
