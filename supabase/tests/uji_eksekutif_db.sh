#!/bin/bash
# Bangun ulang DB t lengkap + migrasi 22 Nov (KK, KP, PRGG, eksekutif), lalu uji eksekutif + regresi KP/PRGG/KK.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lengkap.sh supabase/migrations/20261122000100_kk_kinerja_lokasi.sql \
  supabase/migrations/20261122000200_kp_kinerja_admin.sql supabase/migrations/20261122000300_prgg_mk_kinerja.sql \
  supabase/migrations/20261122000400_eksekutif.sql || exit 1
for f in 07_uji_eksekutif.sql 06_uji_kp.sql 05_uji_prgg.sql 04_uji_kk.sql; do
  psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/$f 2>&1 \
    | grep -E 'NOTICE|ERROR|GAGAL|LULUS|LINE' | sed 's/^psql:[^ ]* //'
done
