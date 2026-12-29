#!/usr/bin/env bash
# area: checks
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp="$(mktemp -d)"
prefix="ast$(basename "$tmp" | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]')"
admin="${prefix}_admin"
template="${prefix}_template"
azure_sys="${prefix}_sys"
app="${prefix}_app"
other="${prefix}_other"
export PGHOST="${POSTGRES_HOST:-127.0.0.1}" PGPORT="${POSTGRES_PORT:-5432}"
export PGUSER="${POSTGRES_USER:-postgres}" PGPASSWORD="${POSTGRES_PASSWORD:-postgres}"
export PGDATABASE="${POSTGRES_DB:-postgres}"
created=false
cleanup() {
  local status=$?
  if $created; then
    if ! psql -X -v ON_ERROR_STOP=1 <<SQL >/dev/null
DROP DATABASE IF EXISTS "$app";
DROP DATABASE IF EXISTS "$other";
DROP DATABASE IF EXISTS "$azure_sys";
DROP DATABASE IF EXISTS "$template";
DROP DATABASE IF EXISTS "$admin";
DROP ROLE IF EXISTS "$app-id";
DROP ROLE IF EXISTS "$other-id";
SQL
    then
      echo "Failed to clean up PostgreSQL test objects with prefix $prefix" >&2
      status=1
    fi
  fi
  rm -rf "$tmp"
  exit "$status"
}
trap cleanup EXIT

if [[ "$(psql -X -At -v ON_ERROR_STOP=1 -c \
  "SELECT EXISTS (SELECT FROM pg_database WHERE datname LIKE '${prefix}%') OR EXISTS (SELECT FROM pg_roles WHERE rolname LIKE '${prefix}%')")" != f ]]; then
  echo "PostgreSQL test object prefix already exists: $prefix" >&2
  exit 1
fi
created=true
export SETUP_SQL_DIR="$tmp"
pwsh -NoProfile -File "$root/.github/scripts/test-setup-azure.ps1" \
  -Script "$root/template/scripts/setup-azure.ps1"

psql -X -v ON_ERROR_STOP=1 <<SQL >/dev/null
CREATE DATABASE "$admin";
CREATE DATABASE "$template";
CREATE DATABASE "$azure_sys";
SQL
psql -X -v ON_ERROR_STOP=1 -d "$admin" <<'SQL' >/dev/null
CREATE TABLE principals (name text, object_id text, kind text, admin integer, mfa integer);
CREATE FUNCTION pgaadauth_list_principals(boolean)
RETURNS TABLE (rolename text, "objectId" text, "principalType" text, "isAdmin" integer, "isMfa" integer)
LANGUAGE sql AS 'SELECT name, object_id, kind, admin, mfa FROM principals';
CREATE FUNCTION pgaadauth_create_principal_with_oid(text, text, text, boolean, boolean)
RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE format('CREATE ROLE %I LOGIN', $1);
  INSERT INTO principals VALUES ($1, $2, $3, $4::integer, $5::integer);
  RETURN $1;
END
$$;
SQL

export TEST_PREFIX="$prefix" TEST_ADMIN="$admin" TEST_TEMPLATE="$template" TEST_SYS="$azure_sys" TEST_APP="$app"
python - "$tmp" <<'PY'
import os
import sys
from pathlib import Path

directory = Path(sys.argv[1])
sql = (directory / "postgres.sql").read_text(encoding="utf-8-sig")
for old, new in (
    ("DATABASE postgres", f'DATABASE "{os.environ["TEST_ADMIN"]}"'),
    ("DATABASE template1", f'DATABASE "{os.environ["TEST_TEMPLATE"]}"'),
    ("azure_sys", os.environ["TEST_SYS"]),
    ("azure_maintenance", os.environ["TEST_PREFIX"] + "_maintenance"),
    ("testapp", os.environ["TEST_APP"]),
):
    assert old in sql
    sql = sql.replace(old, new)
for old, new in (
    ("WHERE d.datallowconn AND", f"WHERE d.datname LIKE '{os.environ['TEST_PREFIX']}%' AND d.datallowconn AND"),
    ("WHERE datallowconn AND", f"WHERE datname LIKE '{os.environ['TEST_PREFIX']}%' AND datallowconn AND"),
):
    assert sql.count(old) == 1
    sql = sql.replace(old, new)
(directory / "postgres.sql").write_text(sql)
schema = (directory / "testapp.sql").read_text(encoding="utf-8-sig")
(directory / "testapp.sql").write_text(schema.replace("testapp", os.environ["TEST_APP"]))
PY

expect_failure() {
  local message="$1"
  if psql -X -v ON_ERROR_STOP=1 -d "$admin" -f "$tmp/postgres.sql" >"$tmp/output" 2>&1; then
    echo "Expected setup to fail: $message" >&2
    exit 1
  fi
  grep -Fq "$message" "$tmp/output"
}

psql -X -v ON_ERROR_STOP=1 -d "$azure_sys" <<'SQL' >/dev/null
CREATE SCHEMA query_store;
CREATE TABLE query_store.query_texts_view (query_sql_text text);
CREATE TABLE query_store.qs_view (query_sql_text text);
SQL
psql -X -v ON_ERROR_STOP=1 -d "$azure_sys" -f "$tmp/azure_sys.sql" >/dev/null
for view in query_texts_view qs_view; do
  psql -X -v ON_ERROR_STOP=1 -d "$azure_sys" -c "INSERT INTO query_store.$view VALUES ('SELECT 1')" >/dev/null
  if psql -X -v ON_ERROR_STOP=1 -d "$azure_sys" -f "$tmp/azure_sys.sql" >"$tmp/output" 2>&1; then
    echo "Expected setup to fail: retained Query Store data in $view" >&2
    exit 1
  fi
  grep -Fq 'Query Store has retained data' "$tmp/output"
  psql -X -v ON_ERROR_STOP=1 -d "$azure_sys" -c "DELETE FROM query_store.$view" >/dev/null
done

psql -X -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"$other\"" >/dev/null
expect_failure 'Another database permits PUBLIC connections'
psql -X -v ON_ERROR_STOP=1 -c "DROP DATABASE \"$other\"" >/dev/null

for run in 1 2; do
  psql -X -v ON_ERROR_STOP=1 -d "$admin" -f "$tmp/postgres.sql" >/dev/null
  psql -X -v ON_ERROR_STOP=1 -d "$app" -f "$tmp/testapp.sql" >/dev/null
done

psql -X -v ON_ERROR_STOP=1 <<SQL >/dev/null
CREATE ROLE "$other-id" LOGIN;
CREATE DATABASE "$other";
REVOKE ALL ON DATABASE "$other" FROM PUBLIC;
GRANT CONNECT ON DATABASE "$other" TO "$other-id";
DO \$\$
BEGIN
  IF NOT has_database_privilege('$app-id', '$app', 'CONNECT')
     OR has_database_privilege('$app-id', '$other', 'CONNECT')
     OR has_database_privilege('$other-id', '$app', 'CONNECT')
     OR NOT has_database_privilege('$app-id', '$azure_sys', 'CONNECT') THEN
    RAISE EXCEPTION 'Database isolation failed';
  END IF;
END
\$\$;
SQL
psql -X -v ON_ERROR_STOP=1 -c "GRANT CONNECT ON DATABASE \"$other\" TO \"$app-id\"" >/dev/null
expect_failure 'App role already has access to another database'
psql -X -v ON_ERROR_STOP=1 -c "REVOKE CONNECT ON DATABASE \"$other\" FROM \"$app-id\"" >/dev/null
psql -X -v ON_ERROR_STOP=1 -c "GRANT CONNECT ON DATABASE \"$app\" TO \"$other-id\"" >/dev/null
expect_failure 'Another app role already has access to this database'
psql -X -v ON_ERROR_STOP=1 -c "REVOKE CONNECT ON DATABASE \"$app\" FROM \"$other-id\"" >/dev/null
psql -X -v ON_ERROR_STOP=1 -d "$admin" -c "UPDATE principals SET object_id = 'wrong'" >/dev/null
expect_failure 'Existing database role does not match the app managed identity'
echo 'PostgreSQL provisioning, repeat and isolation checks passed'
