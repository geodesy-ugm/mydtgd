#!/bin/bash
# DB uji "t" untuk Sistem Asisten TANPA data pribadi: migrasi core (01–04) + orang dummy + migrasi sistemasisten
# + SIPORTO (0600–0800) + penawaran rekaan (data_sistemasisten/siporto_uji.sql) + 1000 (MK dari SIPORTO) + 20261127000100 (dashboard eksekutif) + 20261128000100 (aturan akhir semester)
# + 20261231001000 (presensi THL berbasis lokasi)
# + impor dari CSV CONTOH (tests/data_sistemasisten/*.csv, bentuk kolom sama dengan spreadsheet asli). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -f supabase/tests/15_uji_sistemasisten.sql
cd "$(dirname "$0")/../.." || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q"
$P -tc "select 1 from pg_roles where rolname='anon'" | grep -q 1 || $P -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls; create role supabase_auth_admin nologin; grant anon, authenticated, service_role to postgres;"
$P -c "drop database if exists t" -c "create database t" >/dev/null
$P -d t -c "create extension if not exists btree_gist; create schema auth; create function auth.jwt() returns jsonb language sql stable as \$\$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb \$\$; grant usage on schema auth to anon, authenticated, service_role; grant execute on function auth.jwt() to anon, authenticated, service_role;" >/dev/null
M=supabase/migrations
T=$(mktemp -d)
python3 supabase/tools/bangun_impor_sistemasisten.py supabase/tests/data_sistemasisten "$T" >/dev/null || { echo "GAGAL bangun impor"; exit 1; }
for f in $M/20261119000100_core.sql $M/20261119000200_sipintas.sql $M/20261119000300_rls_grants.sql $M/20261119000400_seed_referensi.sql \
         supabase/tests/data_sistemasisten/orang_uji.sql $M/20261123000400_sistemasisten.sql $M/20261123000500_sistemasisten_aturan.sql "$T/17_impor_sistemasisten.sql" \
         $M/20261123000600_siporto.sql $M/20261123000700_siporto_revisi.sql $M/20261123000800_siporto_semester.sql \
         supabase/tests/data_sistemasisten/siporto_uji.sql $M/20261123001000_sistemasisten_siporto.sql \
         $M/20261127000100_sistemasisten_eksekutif.sql $M/20261128000100_sistemasisten_disiplin_akhir.sql \
         $M/20261231001000_sistemasisten_presensi_thl.sql "$@"; do
  $P -d t -f "$f" >/tmp/db_sa.log 2>&1 || { echo "GAGAL $f"; tail -20 /tmp/db_sa.log; exit 1; }
done
cp "$T/laporan_impor_sistemasisten.md" /tmp/laporan_impor_sistemasisten_uji.md
rm -rf "$T"
echo "DB t (sistemasisten) siap"
