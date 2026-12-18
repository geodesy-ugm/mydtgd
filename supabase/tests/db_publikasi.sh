#!/bin/bash
# DB uji "t" untuk Kinerja Publikasi SIRISMA: SEMUA migrasi + impor lokal (db_lengkap.sh + 20261122… ke atas, termasuk
# 20261207* publikasi). Pejabat uji: herisutanta@ (Kaprodi S1). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/21_uji_publikasi.sql
cd "$(dirname "$0")/../.." || exit 1
ARGS=""
for f in $(ls supabase/migrations/2026112[2-9]*.sql supabase/migrations/202612*.sql); do
  ARGS="$ARGS $f"
  [ "$(basename "$f")" = "20261123000500_sistemasisten_aturan.sql" ] && [ -f supabase/_impor_lokal/17_impor_sistemasisten.sql ] && ARGS="$ARGS supabase/_impor_lokal/17_impor_sistemasisten.sql"
done
bash supabase/tests/db_lengkap.sh $ARGS >/tmp/db_pub.log 2>&1 || { tail -30 /tmp/db_pub.log; exit 1; }
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -d t"
$P -c "insert into core.eksekutif (email, jabatan) values ('herisutanta@ugm.ac.id', 'Kaprodi S1') on conflict do nothing" >/dev/null || exit 1
echo "DB t (publikasi) siap"
