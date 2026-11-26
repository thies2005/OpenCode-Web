#!/bin/bash
set -e

BACKUP_DIR="/workspace/.opencode-backup"
AUTH_FILE="/root/.local/share/opencode/auth.json"
CONFIG_FILE="/root/.config/opencode/opencode.json"
DB_FILE="/root/.local/share/opencode/opencode.db"

mkdir -p "$BACKUP_DIR"

backup() (
  umask 077
  staging="$(mktemp -d "$BACKUP_DIR/.backup.XXXXXX")"
  trap 'rm -rf -- "$staging"' EXIT
  echo "[opencode-persist] Backing up state..."
  if [ ! -f "$DB_FILE" ]; then
    echo "[opencode-persist] Database is missing: $DB_FILE" >&2
    return 1
  fi
  sqlite3 -batch -bail -readonly "$DB_FILE" ".timeout 5000" ".backup '$staging/opencode.db'"
  # Publish a standalone database that can be read without WAL sidecars.
  sqlite3 -batch -bail "$staging/opencode.db" "PRAGMA journal_mode=DELETE;" >/dev/null
  if [ -f "$AUTH_FILE" ]; then
    cp "$AUTH_FILE" "$staging/auth.json"
  fi
  if [ -f "$CONFIG_FILE" ]; then
    cp "$CONFIG_FILE" "$staging/opencode.json"
  fi
  for file in "$staging/"*; do
    mv -fT -- "$file" "$BACKUP_DIR/${file##*/}"
  done
  echo "[opencode-persist] Backup complete."
)

restore_file() (
  local source="$1" destination="$2" staging
  umask 077
  mkdir -p -- "$(dirname -- "$destination")"
  staging="$(mktemp "$(dirname -- "$destination")/.opencode-restore.XXXXXX")"
  trap 'rm -f -- "$staging"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  cp -- "$source" "$staging"
  mv -fT -- "$staging" "$destination"
)

restore() {
  RESTORED=false
  if [ ! -f "$AUTH_FILE" ] && [ -f "$BACKUP_DIR/auth.json" ]; then
    restore_file "$BACKUP_DIR/auth.json" "$AUTH_FILE"
    RESTORED=true
    echo "[opencode-persist] Restored auth.json"
  fi
  if [ ! -f "$CONFIG_FILE" ] && [ -f "$BACKUP_DIR/opencode.json" ]; then
    restore_file "$BACKUP_DIR/opencode.json" "$CONFIG_FILE"
    RESTORED=true
    echo "[opencode-persist] Restored opencode.json"
  fi
  if [ ! -f "$DB_FILE" ] && [ -f "$BACKUP_DIR/opencode.db" ]; then
    restore_file "$BACKUP_DIR/opencode.db" "$DB_FILE"
    RESTORED=true
    echo "[opencode-persist] Restored opencode.db"
  fi
  if [ "$RESTORED" = true ]; then
    echo "[opencode-persist] State restored from backup."
  else
    echo "[opencode-persist] No restore needed - state files present."
  fi
}

case "$1" in
  backup) backup ;;
  restore) restore ;;
  *) restore ;;
esac
