#!/usr/bin/env bash
# Moves the data of Muse 1.1 (Supabase's Postgres, vault and Qdrant) into the
# plain Postgres that Muse uses since 1.2. Run it once, from any folder.
#
# The old database is only read. Its volume and a backup file both stay, so you
# can go back: git checkout android-v1.1.0 && docker compose up -d
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

OLD=muse-old-database
OLD_IMAGE=supabase/postgres:15.8.1.060
VOLUME="${OLD_VOLUME:-$(docker compose config --format json | grep -oE '"name": *"[^"]*postgres-data"' | cut -d'"' -f4)}"
BACKUPS="${BACKUPS:-$HOME/muse-backups}"

old() { docker exec -i "$OLD" sh -c 'PGPASSWORD=$POSTGRES_PASSWORD exec "$0" -h 127.0.0.1 -U supabase_admin -d postgres "$@"' "$@"; }
new() { docker compose exec -T db psql -U muse -v ON_ERROR_STOP=1 -qAtX "$@"; }
stop_old() { docker stop -t 30 "$OLD" >/dev/null 2>&1 || true; docker rm "$OLD" >/dev/null 2>&1 || true; }
COPYING=
failed() {
  stop_old
  # Half a copy is worth nothing: leave an empty database for the next try.
  [ -z "$COPYING" ] || docker compose exec -T db sh -c 'dropdb -U muse --maintenance-db=postgres --force muse && createdb -U muse --maintenance-db=postgres muse' || true
  echo "Stopped before the end. Your old data is untouched. Run this script again, or go back with: git checkout android-v1.1.0 && docker compose up -d" >&2
}
trap failed ERR

refuse_if_moved() {
  if [ "$(new -c "select exists (select 1 from app_owner)" 2>/dev/null || true)" = t ]; then
    trap - ERR; stop_old
    echo "The new database already holds your Muse. Nothing was changed. Start it with: docker compose up -d" >&2
    exit 1
  fi
}

docker volume inspect "$VOLUME" >/dev/null
refuse_if_moved
echo "1/6 Building the new version (Muse keeps running)…"
docker compose build -q server nginx
docker compose pull -q db

echo "2/6 Stopping Muse and opening the old database…"
docker compose stop server db >/dev/null 2>&1
stop_old
docker run -d --name "$OLD" --env-file .env -v "$VOLUME:/var/lib/postgresql/data" \
  -v "$PWD/docker/pgsodium_root.key:/etc/postgresql-custom/pgsodium_root.key:ro" "$OLD_IMAGE" >/dev/null
for _ in $(seq 60); do old psql -qAtc 'select 1' >/dev/null 2>&1 && break; sleep 1; done
if [ "$(old psql -qAtc "select count(*) from schema_migrations where name like '029%'")" != 1 ]; then
  echo "Update to Muse 1.1 first: git checkout android-v1.1.0 && docker compose up -d --build" >&2; false
fi

echo "3/6 Backing up…"
mkdir -p "$BACKUPS"; chmod 700 "$BACKUPS"
BACKUP="$BACKUPS/before-plain-postgres-$(date +%F-%H%M%S).dump"
(umask 077; old pg_dump -Fc > "$BACKUP" 2>/dev/null)
docker exec -i "$OLD" pg_restore -l < "$BACKUP" >/dev/null
echo "    $BACKUP"

echo "4/6 Copying your data…"
docker compose up -d --wait db >/dev/null 2>&1
refuse_if_moved
COPYING=1
docker compose run --rm -T -e MOVING=1 migrate
old pg_dump --data-only --disable-triggers --schema=public --exclude-table=public.schema_migrations 2>/dev/null | new --single-transaction -f - >/dev/null

echo "5/6 Checking every table, then moving the AI keys…"
tables="$(new -c "select table_name from information_schema.columns where table_schema = 'public' and table_name not in ('schema_migrations', 'note_vectors') group by 1 order by 1")"
for table in $tables; do
  # Compares all rows, on the columns both have, not only their number.
  columns="$(old psql -qAtc "select string_agg(quote_ident(column_name), ',' order by column_name) from information_schema.columns where table_schema = 'public' and table_name = '$table'")"
  check="set timezone = 'UTC'; select count(*) || ' ' || coalesce(md5(string_agg(line, '' order by line collate \"C\")), '') from (select md5(row_to_json(r)::text) as line from (select $columns from public.$table) r) l"
  before="$(old psql -qAtc "$check")"; after="$(new -c "$check")"
  if [ "$before" != "$after" ]; then echo "$table differs: $before / $after" >&2; false; fi
  [ "${after%% *}" = 0 ] || echo "    $table: ${after%% *}"
done
old psql -qAtc "select coalesce(json_agg(json_build_object('name', name, 'secret', decrypted_secret)), '[]') from vault.decrypted_secrets where name ~ '^(provider|gemini|ollama):'" \
  | docker compose run --rm -T --no-deps server node server/dist/scripts/import-keys.js
stop_old
trap - ERR

echo "6/6 Starting Muse…"
if ! docker compose up -d --remove-orphans --wait server nginx >/dev/null 2>&1; then
  echo "Your data has moved, but Muse did not start. See why with: docker compose logs server" >&2
  exit 1
fi
echo "Done. The old volume ($VOLUME) and the backup are still there; delete them when you are sure."
