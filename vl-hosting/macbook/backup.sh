#!/usr/bin/env bash
# Nightly backup of the Mac-hosted vlproject: database dump + attachments.
# Writes to BACKUP_DIR (a OneDrive/SharePoint-synced folder) and prunes old copies.
set -euo pipefail

cd "$(dirname "$0")"

# Docker Desktop's CLI is not on launchd's default PATH.
export PATH="/usr/local/bin:/opt/homebrew/bin:/Applications/Docker.app/Contents/Resources/bin:$PATH"

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a
fi

: "${BACKUP_DIR:?set BACKUP_DIR in .env}"
KEEP_DAYS="${BACKUP_KEEP_DAYS:-14}"
STAMP="$(date +%Y-%m-%d_%H%M)"

mkdir -p "$BACKUP_DIR"

if ! docker compose ps --status running --services | grep -qx openproject; then
  echo "$(date): openproject is not running; skipping backup" >&2
  exit 1
fi

echo "$(date): dumping database"
docker compose exec -T openproject bash -c \
  'PGPASSWORD=openproject "$PGBIN/pg_dump" -h 127.0.0.1 -U openproject -Fc openproject' \
  > "$BACKUP_DIR/vlproject-db_$STAMP.dump.partial"
mv "$BACKUP_DIR/vlproject-db_$STAMP.dump.partial" "$BACKUP_DIR/vlproject-db_$STAMP.dump"

echo "$(date): archiving attachments"
docker compose exec -T openproject tar czf - -C /var/openproject/assets . \
  > "$BACKUP_DIR/vlproject-assets_$STAMP.tar.gz.partial"
mv "$BACKUP_DIR/vlproject-assets_$STAMP.tar.gz.partial" "$BACKUP_DIR/vlproject-assets_$STAMP.tar.gz"

echo "$(date): pruning backups older than $KEEP_DAYS days"
find "$BACKUP_DIR" -maxdepth 1 -type f \( -name 'vlproject-db_*' -o -name 'vlproject-assets_*' \) \
  -mtime +"$KEEP_DAYS" -delete

echo "$(date): backup done"
