#!/bin/sh
# Applies database/*.sql that this database has not run yet, in filename order,
# each in its own transaction, and records them in public.schema_migrations.
# Runs as the one-shot `migrate` Compose service before the API starts, so
# `docker compose up` keeps every database current.
set -eu

export PGOPTIONS="-c client_min_messages=warning" # hide "already exists, skipping" notices
DIR="${MIGRATIONS_DIR:-/migrations}"
psql_q() { psql -v ON_ERROR_STOP=1 -qAtX "$@"; }

until psql_q -c 'select 1' >/dev/null 2>&1; do echo "migrate: waiting for database…"; sleep 2; done

# Muse 1.1 and older kept its data in Supabase's Postgres. Never start with an
# empty database next to it: that would look as if everything was lost.
if [ -e /old-database/PG_VERSION ] && [ -z "${MOVING:-}" ] && [ -z "$(psql_q -c "select to_regclass('public.schema_migrations')")" ]; then
  echo "migrate: your data is still in the old Supabase database. Nothing is lost. Move it once with: ./scripts/move_from_supabase.sh" >&2
  exit 1
fi

psql_q -c "create table if not exists public.schema_migrations (name text primary key, applied_at timestamptz not null default now())"

applied=0
for file in "$DIR"/*.sql; do
  name="$(basename "$file")"
  if [ -z "$(psql_q -c "select 1 from public.schema_migrations where name = '$name'")" ]; then
    echo "migrate: applying $name"
    # One transaction per file: a failing migration leaves nothing half-done
    # and stops the API from starting against a broken schema.
    # (`-f -` because psql only wraps -f/-c input in --single-transaction.)
    { cat "$file"; printf "\ninsert into public.schema_migrations(name) values ('%s');\n" "$name"; } | psql_q --single-transaction -f -
    applied=$((applied + 1))
  fi
done
echo "migrate: done ($applied applied)"
