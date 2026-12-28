#!/usr/bin/env bash
# area: checks
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
bindir="$(pg_config --bindir)"
tmp="$(mktemp -d)"
cleanup() {
  "$bindir/pg_ctl" -D "$tmp/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT

"$bindir/initdb" -D "$tmp/data" --auth=trust --no-instructions >/dev/null
"$bindir/pg_ctl" -D "$tmp/data" -l "$tmp/log" \
  -o "-F -k $tmp -c listen_addresses='' -p 55432" -w start >/dev/null
export PGHOST="$tmp" PGPORT=55432 PGUSER="$(id -un)" PGDATABASE=postgres
export SETUP_SQL_DIR="$tmp"
pwsh -NoProfile -File "$root/.github/scripts/test-setup-azure.ps1" \
  -Script "$root/template/scripts/setup-azure.ps1"

psql -X -v ON_ERROR_STOP=1 <<'SQL' >/dev/null
CREATE DATABASE azure_sys;
CREATE DATABASE azure_maintenance;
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

expect_failure() {
  local message="$1"
  if psql -X -v ON_ERROR_STOP=1 -f "$tmp/postgres.sql" >"$tmp/output" 2>&1; then
    echo "Expected setup to fail: $message" >&2
    exit 1
  fi
  grep -Fq "$message" "$tmp/output"
}

# PUBLIC access to azure_sys must fail even when the identity is newly created.
expect_failure 'App role already has access to another database'
psql -X -v ON_ERROR_STOP=1 -c 'REVOKE CONNECT ON DATABASE azure_sys FROM PUBLIC' >/dev/null
for run in 1 2; do
  psql -X -v ON_ERROR_STOP=1 -f "$tmp/postgres.sql" >/dev/null
  psql -X -v ON_ERROR_STOP=1 -d testapp -f "$tmp/testapp.sql" >/dev/null
done

psql -X -v ON_ERROR_STOP=1 <<'SQL' >/dev/null
CREATE ROLE "other-id" LOGIN;
CREATE DATABASE otherapp;
REVOKE ALL ON DATABASE otherapp FROM PUBLIC;
GRANT CONNECT ON DATABASE otherapp TO "other-id";
DO $$
BEGIN
  IF NOT has_database_privilege('testapp-id', 'testapp', 'CONNECT')
     OR has_database_privilege('testapp-id', 'otherapp', 'CONNECT')
     OR has_database_privilege('other-id', 'testapp', 'CONNECT')
     OR has_database_privilege('testapp-id', 'azure_sys', 'CONNECT') THEN
    RAISE EXCEPTION 'Database isolation failed';
  END IF;
END
$$;
SQL
psql -X -v ON_ERROR_STOP=1 -c 'GRANT CONNECT ON DATABASE azure_sys TO "testapp-id"' >/dev/null
expect_failure 'App role already has access to another database'
psql -X -v ON_ERROR_STOP=1 -c 'REVOKE CONNECT ON DATABASE azure_sys FROM "testapp-id"' >/dev/null
psql -X -v ON_ERROR_STOP=1 -c 'GRANT CONNECT ON DATABASE testapp TO "other-id"' >/dev/null
expect_failure 'Another app role already has access to this database'
psql -X -v ON_ERROR_STOP=1 -c 'REVOKE CONNECT ON DATABASE testapp FROM "other-id"' >/dev/null
psql -X -v ON_ERROR_STOP=1 -c "UPDATE principals SET object_id = 'wrong'" >/dev/null
expect_failure 'Existing database role does not match the app managed identity'
echo 'PostgreSQL provisioning, repeat and isolation checks passed'
