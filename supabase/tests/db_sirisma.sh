#!/bin/bash
# DB uji "t" untuk SIRISMA: semua migrasi + impor core/skripsi/tesis/… lokal (db_lengkap.sh) + migrasi 20261122* (dokumen,
# akurasi, sicapai, sirisma) + impor SIRISMA 001300. Pejabat uji: herisutanta@ (Kaprodi S1) di core.eksekutif. Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -f supabase/tests/11_uji_sirisma.sql
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations
bash supabase/tests/db_lengkap.sh $M/20261122*.sql >/tmp/db_sirisma.log 2>&1 || { cat /tmp/db_sirisma.log; exit 1; }
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -d t"
$P -c "insert into core.eksekutif (email, jabatan) values ('herisutanta@ugm.ac.id', 'Kaprodi S1') on conflict do nothing" >/dev/null || exit 1
echo "DB t (sirisma) siap"
