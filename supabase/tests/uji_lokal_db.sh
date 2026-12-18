#!/bin/bash
# Bangun ulang DB t sesuai urutan di Supabase: 01-05, impor 06-07, 06(akses), 07, 08, impor 09, [09 disertasi, impor 10]
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q"
$P -tc "select 1 from pg_roles where rolname='anon'" | grep -q 1 || $P -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls; create role supabase_auth_admin nologin; grant anon, authenticated, service_role to postgres;"
$P -c "drop database if exists t" -c "create database t"
$P -d t -c "create schema auth; create function auth.jwt() returns jsonb language sql stable as \$\$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb \$\$; grant usage on schema auth to anon, authenticated, service_role; grant execute on function auth.jwt() to anon, authenticated, service_role;"
M=supabase/migrations; I=supabase/_impor_lokal
for f in $M/*1119000100* $M/*1119000200* $M/*1119000300* $M/*1119000400* $M/*1119000500* $I/06_impor_core.sql $I/07_impor_skripsi.sql $M/*1119000600* $M/*1119000700* $M/*1119000800* $I/09_impor_tesis.sql "$@"; do
  $P -d t -f $f >/tmp/o.txt 2>&1 || { echo "GAGAL $f"; tail -20 /tmp/o.txt; exit 1; }
  grep -i "warn\|error" /tmp/o.txt | head -3
done
echo "DB t siap"
