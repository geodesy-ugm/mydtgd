#!/bin/bash
# DB uji "t" untuk SIPORTO TANPA data pribadi: migrasi core (01–04) + orang dummy + migrasi siporto.
# Katalog MK, penawaran, portofolio & nilai dibuat oleh skrip uji lewat RPC (data rekaan). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/16_uji_siporto.sql
# (Uji impor data asli: jalankan supabase/tools/bangun_impor_siporto.py ke supabase/_impor_lokal/siporto —
#  JANGAN di-commit — lalu jalankan berkas 18_impor_siporto_*.sql hasilnya setelah skrip ini.)
cd "$(dirname "$0")/../.." || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q"
$P -tc "select 1 from pg_roles where rolname='anon'" | grep -q 1 || $P -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls; create role supabase_auth_admin nologin; grant anon, authenticated, service_role to postgres;"
$P -c "drop database if exists t" -c "create database t" >/dev/null
$P -d t -c "create extension if not exists btree_gist; create schema auth; create function auth.jwt() returns jsonb language sql stable as \$\$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb \$\$; grant usage on schema auth to anon, authenticated, service_role; grant execute on function auth.jwt() to anon, authenticated, service_role;" >/dev/null
M=supabase/migrations
# simpan_narasi & simpan_porto versi terpasang (perbaikan akses 19 Des); bagian sistem lain di berkas itu tidak ada di DB uji ini
sed -n '/^CREATE OR REPLACE FUNCTION siporto\.simpan_narasi/,/^CREATE OR REPLACE FUNCTION sistemasisten\./p' $M/20261219000100_perbaikan_akses_null.sql | sed '$d' > /tmp/akses_null_siporto.sql
for f in $M/20261119000100_core.sql $M/20261119000200_sipintas.sql $M/20261119000300_rls_grants.sql $M/20261119000400_seed_referensi.sql \
         supabase/tests/data_siporto/orang_uji.sql $M/20261123000600_siporto.sql $M/20261123000700_siporto_revisi.sql $M/20261123000800_siporto_semester.sql \
         /tmp/akses_null_siporto.sql $M/20261230000100_siporto_cek_nim.sql $M/20261230000200_siporto_cek_nama.sql "$@"; do
  $P -d t -f "$f" >/tmp/db_sp.log 2>&1 || { echo "GAGAL $f"; tail -20 /tmp/db_sp.log; exit 1; }
done
echo "DB t (siporto) siap"
