#!/bin/bash
# DB uji "t" untuk Statistik Skripsi TANPA data pribadi: core + SIPINTAS + SIPORTO (data rekaan) + migrasi 20261230000300-400.
#   bash supabase/tests/db_statistik_skripsi.sh
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations
grep -m1 'alter table core.tamu add column if not exists nama_gelar' $M/20261119000900_disertasi.sql > /tmp/tamu_gelar.sql   # gelar tamu berasal dari migrasi disertasi
bash supabase/tests/db_siporto.sh /tmp/tamu_gelar.sql $M/20261230000300_beban_mengajar.sql \
  $M/20261230000400_statistik_skripsi.sql $M/20261230000400_statistik_skripsi.sql || exit 1      # dua kali = aman dijalankan ulang
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/33_uji_statistik_skripsi.sql 2>&1 | grep -E 'NOTICE|ERROR|GAGAL|LULUS|LINE' | sed 's/^psql:[^ ]* //; s/^NOTICE:  //'
