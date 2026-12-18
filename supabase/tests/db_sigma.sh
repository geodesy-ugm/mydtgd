#!/bin/bash
# DB uji "t" untuk SIGMA: semua migrasi + impor lokal (db_lapor.sh) + migrasi 20261123* (sigma) + impor lokal 15. Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -f supabase/tests/13_uji_sigma.sql
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lapor.sh >/dev/null || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -d t"
for f in supabase/migrations/20261123000100_sigma.sql supabase/migrations/20261125001200_sigma_cek_skrip.sql supabase/migrations/20261126000100_sigma_buang_skrip.sql supabase/_impor_lokal/15_impor_sigma.sql; do
  $P -f "$f" >/tmp/db_sigma.log 2>&1 || { echo "GAGAL $f"; tail -20 /tmp/db_sigma.log; exit 1; }
done
echo "DB t (sigma) siap"
