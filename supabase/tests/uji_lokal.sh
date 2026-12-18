#!/bin/bash
# Mulai Postgres lokal (bila mati) dan bangun ulang DB "t" = migrasi + impor
B=/usr/lib/postgresql/16/bin
pg_isready -h /tmp -p 54329 -q || { rm -f /tmp/pgdata/postmaster.pid; su pgt -c "$B/pg_ctl -D /tmp/pgdata -o '-k /tmp -p 54329' -l /tmp/pg.log start" >/dev/null; sleep 2; }
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q"
$P -tc "select 1 from pg_roles where rolname='anon'" | grep -q 1 || $P -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls; create role supabase_auth_admin nologin; grant anon, authenticated, service_role to postgres;"
$P -c "drop database if exists t" -c "create database t"
$P -d t -c "create schema auth; create function auth.jwt() returns jsonb language sql stable as \$\$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb \$\$; grant usage on schema auth to anon, authenticated, service_role; grant execute on function auth.jwt() to anon, authenticated, service_role;"
cd /home/claude/sip
for f in supabase/migrations/*.sql out/06_impor_core.sql out/07_impor_skripsi.sql; do
  case $f in *000600*) continue;; esac   # 06 dijalankan setelah impor (sama seperti urutan di Supabase)
  $P -d t -f $f >/tmp/o.txt 2>&1 || { echo "GAGAL $f"; cat /tmp/o.txt; exit 1; }
done
for f in supabase/migrations/*.sql; do case $f in *000600*|*000[7-9]00*) $P -d t -f $f >/tmp/o.txt 2>&1 || { echo "GAGAL $f"; cat /tmp/o.txt; exit 1; };; esac; done
echo "DB t siap"
