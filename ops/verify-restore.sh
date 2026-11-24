#!/bin/sh
# Target must be an empty, separate database. Never use the source database here.
set -eu
: "${RESTORE_TEST_DATABASE:?Set a separate restore database name}"
: "${RESTORE_SCHEMA:?Set RESTORE_SCHEMA (financial for Supabase)}"
: "${PGDATABASE:?Set the source database name for the safety check}"
[ "$RESTORE_TEST_DATABASE" != "$PGDATABASE" ] || { printf 'Restore target must differ from source\n' >&2; exit 1; }
case "$RESTORE_TEST_DATABASE" in *_restore_test) ;; *) printf 'Restore target name must end in _restore_test\n' >&2; exit 1;; esac
[ "$#" -eq 1 ] || { printf 'Usage: verify-restore.sh backup.dump\n' >&2; exit 1; }
case "$RESTORE_SCHEMA" in financial|public) ;; *) printf 'RESTORE_SCHEMA must be financial or public\n' >&2; exit 1;; esac
restore_objects=$(PGDATABASE="$RESTORE_TEST_DATABASE" psql -X -At -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM pg_tables WHERE schemaname='$RESTORE_SCHEMA'")
[ "$restore_objects" = 0 ] || { printf 'Restore target must be empty\n' >&2; exit 1; }
restore_list=$(mktemp)
trap 'rm -f "$restore_list"' EXIT HUP INT TERM
# An empty PostgreSQL database already has a public schema; preserve it.
pg_restore --list "$1" | awk '!($4 == "SCHEMA" && $6 == "public")' > "$restore_list"
PGDATABASE="$RESTORE_TEST_DATABASE" pg_restore --exit-on-error --single-transaction --no-owner --no-acl --use-list="$restore_list" --dbname="$RESTORE_TEST_DATABASE" "$1"
restore_mismatches=$(PGOPTIONS="-c search_path=$RESTORE_SCHEMA" PGDATABASE="$RESTORE_TEST_DATABASE" psql -X -At -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM (SELECT w.id FROM wallets w LEFT JOIN ledger_entries l ON l.wallet_id=w.id AND l.user_id=w.user_id GROUP BY w.id,w.balance HAVING w.balance<>COALESCE(SUM(l.amount_delta),0)) mismatches")
[ "$restore_mismatches" = 0 ] || { printf 'Restore reconciliation failed\n' >&2; exit 1; }
printf 'Restore verified; all wallet balances match the ledger.\n'
