#!/bin/bash
# Bangun ulang DB t lengkap (semua migrasi + impor lokal) + migrasi kinerja KK & KP,
# lalu jalankan uji KP dan regresi PRGG & KK. Opsional: KP_DATA_BESAR=1 untuk uji kinerja.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lengkap.sh supabase/migrations/20261122000100_kk_kinerja_lokasi.sql \
  supabase/migrations/20261122000200_kp_kinerja_admin.sql supabase/migrations/20261122000300_prgg_mk_kinerja.sql \
  supabase/migrations/20261123000900_kk_kartu_periode_baru.sql supabase/migrations/20261124000100_prgg_anggota_tautan.sql \
  supabase/migrations/20261124000200_kp_kelola_anggota.sql supabase/migrations/20261124001000_kk_kelola_anggota_luas.sql \
  supabase/migrations/20261125001100_kp_impor_opsional.sql \
  supabase/migrations/20261208001000_kp_hub_pendaftaran.sql \
  supabase/migrations/20261217000100_kp_email_penilaian.sql || exit 1
for f in 06_uji_kp.sql 05_uji_prgg.sql 04_uji_kk.sql; do
  psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/$f 2>&1 \
    | grep -E 'NOTICE|ERROR|GAGAL|LULUS|LINE' | sed 's/^psql:[^ ]* //'
done
if [ "${KP_DATA_BESAR:-0}" = 1 ]; then
  psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -q -f supabase/tests/kp_data_besar.sql
fi
