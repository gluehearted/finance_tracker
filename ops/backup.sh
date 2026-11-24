#!/bin/sh
# Schedule daily on the database operator host. Credentials use PG* env or .pgpass.
set -eu
umask 077
: "${PGDATABASE:?Set PGDATABASE to the source database}"
: "${BACKUP_SCHEMA:?Set BACKUP_SCHEMA (financial for Supabase)}"
: "${BACKUP_DIR:?Set BACKUP_DIR on an encrypted volume}"
mkdir -p "$BACKUP_DIR"
backup_file="$BACKUP_DIR/kucingkeuangan-$(date -u +%Y%m%dT%H%M%SZ).dump"
pg_dump --schema="$BACKUP_SCHEMA" --format=custom --no-owner --no-acl --file="$backup_file"
pg_restore --list "$backup_file" > /dev/null
printf 'Backup created: %s\n' "$backup_file"
