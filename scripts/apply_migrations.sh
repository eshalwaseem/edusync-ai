#!/usr/bin/env bash
# Applies every migration, oldest first, and the seed to an EMPTY PostgreSQL
# (NFR-023, DEVOPS-01). For CI and local test databases only, never for Supabase.
# The connection comes from the usual PGHOST, PGUSER, PGPASSWORD, PGDATABASE.
set -euo pipefail
cd "$(dirname "$0")/../supabase"

run() { psql -X -v ON_ERROR_STOP=1 -q "$@"; }

tables=$(run -At -c "select count(*) from pg_catalog.pg_tables
  where schemaname not in ('pg_catalog', 'information_schema')")
if [ "$tables" != "0" ]; then
  echo "The database is not empty ($tables tables). Use a new one." >&2
  exit 1
fi

run -f tests/local_auth_stub.sql
for file in migrations/*.sql; do
  echo "Applying $file"
  run -f "$file"
done
echo "Applying seed.sql"
run -f seed.sql
