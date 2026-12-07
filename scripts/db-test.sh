#!/usr/bin/env bash
# Runs supabase/tests/*.sql against the remote DB. Each test rolls back.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
set -a; source "$ROOT/.env"; set +a
export PGPASSWORD="$SUPABASE_DB_PASSWORD"
CONN="host=${SUPABASE_POOLER_HOST:-aws-1-ap-south-1.pooler.supabase.com} port=5432 dbname=postgres user=postgres.$SUPABASE_PROJECT_REF sslmode=require"
for f in "$ROOT"/supabase/tests/*.sql; do echo "== $(basename "$f")"; psql "$CONN" -X -q -o /dev/null -f "$f" 2>&1 | sed "s/^psql:.*NOTICE:  /  /"; done
