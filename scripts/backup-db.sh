#!/usr/bin/env bash
# backup-db.sh — dump the spend/keys database to backups/ (kept for 30 days).
# Schedule it daily with launchd or cron, e.g.:
#   0 3 * * * /path/to/imac-llm-gateway/scripts/backup-db.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$ROOT/backups"
OUT="$ROOT/backups/litellm-$(date +%Y%m%d-%H%M%S).sql.gz"
cd "$ROOT"
docker compose exec -T postgres pg_dump -U litellm -d litellm | gzip > "$OUT"
chmod 600 "$OUT"
find "$ROOT/backups" -name 'litellm-*.sql.gz' -mtime +30 -delete
echo "Backup written: $OUT"
