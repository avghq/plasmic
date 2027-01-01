#!/usr/bin/env bash
# Start Plasmic Studio (backend + built frontend) in production mode.
# All secrets come from environment variables; nothing is baked into the image.
set -euo pipefail

: "${PUBLIC_URL:?PUBLIC_URL is required (for example https://plasmic.avghq.com)}"
: "${POSTGRES_HOST:?POSTGRES_HOST is required}"
: "${POSTGRES_ADMIN_USER:=postgres}"
: "${POSTGRES_ADMIN_PASSWORD:?POSTGRES_ADMIN_PASSWORD is required}"
: "${WAB_DB_PASSWORD:?WAB_DB_PASSWORD is required}"
: "${SESSION_SECRET:?SESSION_SECRET is required}"
: "${PLASMIC_ENCRYPTION_KEY:?PLASMIC_ENCRYPTION_KEY is required (any long random string)}"
: "${PLASMIC_ENCRYPTION_KEY_V2:?PLASMIC_ENCRYPTION_KEY_V2 is required (any long random string; hashed to 32 bytes hex)}"

cd /plasmic/platform/wab

# Secrets file in the format Plasmic reads (see src/wab/server/secrets.ts).
export PLASMIC_SECRETS_FILE=/tmp/plasmic-secrets.json
umask 077
node -e '
  const fs = require("fs");
  fs.writeFileSync(process.env.PLASMIC_SECRETS_FILE, JSON.stringify({
    encryptionKey: process.env.PLASMIC_ENCRYPTION_KEY,
    // Plasmic wants 32 bytes as 64 hex characters: derive them from any long random string.
    encryptionKeyV2: require("crypto").createHash("sha256")
      .update(process.env.PLASMIC_ENCRYPTION_KEY_V2).digest("hex"),
  }));
'

# Wait for Postgres.
export PGPASSWORD="$POSTGRES_ADMIN_PASSWORD"
until psql -X -h "$POSTGRES_HOST" -U "$POSTGRES_ADMIN_USER" -d postgres -Atc 'select 1' >/dev/null 2>&1; do
  echo "waiting for postgres at $POSTGRES_HOST ..."
  sleep 2
done

# Create the application role and database if missing (idempotent).
psql -X -v ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_ADMIN_USER" -d postgres \
  -v wab_password="$WAB_DB_PASSWORD" <<'SQL'
select 'create role wab login' where not exists (select from pg_roles where rolname = 'wab')
\gexec
alter role wab with login password :'wab_password';
select 'create database wab owner wab' where not exists (select from pg_database where datname = 'wab')
\gexec
SQL
psql -X -v ON_ERROR_STOP=1 -h "$POSTGRES_HOST" -U "$POSTGRES_ADMIN_USER" -d wab \
  -c 'create extension if not exists "uuid-ossp"'
unset PGPASSWORD

# Point the TypeORM CLI at this database (same edit the upstream dev compose makes).
tmp=$(mktemp)
jq --arg host "$POSTGRES_HOST" --arg pw "$WAB_DB_PASSWORD" \
  '.host = $host | .password = $pw' ormconfig.json > "$tmp"
cat "$tmp" > ormconfig.json
rm -f "$tmp"

echo "running migrations ..."
node -r esbuild-register -r dotenv/config ./node_modules/typeorm/cli.js migration:run

export DATABASE_URI="postgres://wab:${WAB_DB_PASSWORD}@${POSTGRES_HOST}:5432/wab"
export HOST="$PUBLIC_URL"
export REACT_APP_PUBLIC_URL="$PUBLIC_URL"
export CODEGEN_HOST="$PUBLIC_URL"
# The dev launcher sets DISABLE_BWRAP=1 because unprivileged containers cannot create
# the bubblewrap sandbox. Keep that default; set DISABLE_BWRAP=0 only if it works.
export DISABLE_BWRAP="${DISABLE_BWRAP:-1}"

echo "starting Plasmic backend on :3004 ..."
export NODE_OPTIONS="--max-old-space-size=${MAX_HEAP_SIZE:-4096} ${NODE_OPTIONS:-}"
exec node -r esbuild-register -r dotenv/config src/wab/server/main.ts
