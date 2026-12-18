#!/bin/bash
# DB uji "t" untuk Lapor Geodesi: semua migrasi + impor lokal (db_lengkap.sh) + migrasi 20261122* (termasuk 001500
# laporgeodesi) + impor lokal 14 (pelanggaran, transparansi) + SIPORTO 0600–0800 + penawaran rekaan 2026-1
# (data_lapor/siporto_uji.sql) + 001100 (MK transparansi dari SIPORTO). Pejabat uji: herisutanta@ (Kaprodi S1). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -f supabase/tests/12_uji_laporgeodesi.sql
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations
bash supabase/tests/db_lengkap.sh $M/20261122*.sql supabase/_impor_lokal/14_impor_laporgeodesi.sql >/tmp/db_lapor.log 2>&1 || { cat /tmp/db_lapor.log; exit 1; }
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -d t"
for f in $M/20261123000600_siporto.sql $M/20261123000700_siporto_revisi.sql $M/20261123000800_siporto_semester.sql \
         supabase/tests/data_lapor/siporto_uji.sql $M/20261123001100_laporgeodesi_siporto.sql; do
  $P -f "$f" >/tmp/db_lapor2.log 2>&1 || { echo "GAGAL $f"; tail -20 /tmp/db_lapor2.log; exit 1; }
done
$P -c "insert into core.eksekutif (email, jabatan) values ('herisutanta@ugm.ac.id', 'Kaprodi S1') on conflict do nothing" >/dev/null || exit 1
echo "DB t (lapor) siap"
