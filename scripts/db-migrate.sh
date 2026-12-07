#!/usr/bin/env bash
# Applies supabase/migrations/*.sql in order, each in one transaction.
# Tracks applied versions in supabase_migrations.schema_migrations (same table the Supabase CLI uses).
# Usage: scripts/db-migrate.sh            apply pending migrations
#        scripts/db-migrate.sh --status   list applied / pending
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
set -a; source "$ROOT/.env"; set +a
: "${SUPABASE_PROJECT_REF:?}" "${SUPABASE_DB_PASSWORD:?}"
POOLER_HOST="${SUPABASE_POOLER_HOST:-aws-1-ap-south-1.pooler.supabase.com}"
export PGPASSWORD="$SUPABASE_DB_PASSWORD"
CONN="host=$POOLER_HOST port=5432 dbname=postgres user=postgres.$SUPABASE_PROJECT_REF sslmode=require"
PSQL=(psql "$CONN" -X -q -v ON_ERROR_STOP=1)

"${PSQL[@]}" -c "create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (version text primary key, statements text[], name text);"

applied="$("${PSQL[@]}" -Atc "select version from supabase_migrations.schema_migrations")"
for f in "$ROOT"/supabase/migrations/*.sql; do
  base="$(basename "$f" .sql)"; version="${base%%_*}"; name="${base#*_}"
  if grep -qx "$version" <<<"$applied"; then
    [[ "${1:-}" == "--status" ]] && echo "applied  $base"; continue
  fi
  if [[ "${1:-}" == "--status" ]]; then echo "pending  $base"; continue; fi
  echo "→ applying $base"
  "${PSQL[@]}" -1 -f "$f" -c "insert into supabase_migrations.schema_migrations(version, name) values ('$version', '$name')"
done
echo "done"
