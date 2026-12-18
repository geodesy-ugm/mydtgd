#!/bin/bash
# DB uji "t" untuk AKURASI: semua migrasi + orang dummy (db_dokumen.sh) lalu migrasi AKURASI dijalankan ulang
# (agar admin awal cecep.pratama@ terbentuk) + impor 000900. Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -f supabase/tests/09_uji_akurasi.sql
#   python3 supabase/tests/uji_impor_akurasi.py ; node supabase/tests/uji_rumus_akurasi.js /tmp/akurasi_dump.json
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_dokumen.sh || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -d t"
$P -f supabase/migrations/20261122000800_akurasi.sql >/dev/null 2>&1 || { echo "GAGAL ulang 000800"; exit 1; }
$P -f supabase/migrations/20261122000900_impor_akurasi.sql >/dev/null 2>&1 || { echo "GAGAL ulang 000900"; exit 1; }
$P -Atc "select json_build_object('lamtek',(select json_agg(l order by jenjang,urutan) from akurasi.lamtek l),'simulasi',(select json_agg(s) from akurasi.simulasi s))" > /tmp/akurasi_dump.json
echo "DB t (akurasi) siap"
