#!/bin/bash
# Bangun ulang DB t lengkap (semua migrasi + impor) + migrasi KK 22 Nov, lalu jalankan uji KK (04).
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lengkap.sh supabase/migrations/20261122000100_kk_kinerja_lokasi.sql supabase/migrations/20261123000900_kk_kartu_periode_baru.sql supabase/migrations/20261124001000_kk_kelola_anggota_luas.sql || exit 1
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/04_uji_kk.sql 2>&1 \
  | grep -E 'NOTICE|ERROR|GAGAL|LULUS|LINE' | sed 's/^psql:[^ ]* //'
