#!/bin/bash
# DB uji lengkap (semua migrasi + impor lokal + KP s.d. hub) + migrasi email penilaian KP, lalu regresi 06 KP + uji 27.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lengkap.sh supabase/migrations/20261122000100_kk_kinerja_lokasi.sql \
  supabase/migrations/20261122000200_kp_kinerja_admin.sql supabase/migrations/20261122000300_prgg_mk_kinerja.sql \
  supabase/migrations/20261123000900_kk_kartu_periode_baru.sql supabase/migrations/20261124000100_prgg_anggota_tautan.sql \
  supabase/migrations/20261124000200_kp_kelola_anggota.sql supabase/migrations/20261124001000_kk_kelola_anggota_luas.sql \
  supabase/migrations/20261125001100_kp_impor_opsional.sql \
  supabase/migrations/20261208001000_kp_hub_pendaftaran.sql \
  supabase/migrations/20261217000100_kp_email_penilaian.sql || exit 1
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -q -f supabase/migrations/20261217000100_kp_email_penilaian.sql || exit 1   # aman diulang
for f in 06_uji_kp.sql 27_uji_kp_email.sql; do   # 06 dulu: 06 menghitung jumlah DELETE periode di audit
  psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/$f 2>&1 \
    | grep -E 'NOTICE|WARNING|ERROR|GAGAL|LULUS|LINE' | sed 's/^psql:[^ ]* //'
done
