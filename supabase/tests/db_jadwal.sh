#!/bin/bash
# DB uji "t" untuk Simulasi Jadwal TANPA data pribadi: core + SIPINTAS + SIPORTO + Beban Mengajar + Pesan Ruang + migrasi 20270101000100
# dan 20270101000200, dengan data rekaan (data_jadwal/benih.sql).
#   bash supabase/tests/db_jadwal.sh             -> bangun DB, lalu jalankan 34 sampai 38 (38 = dashboard okupansi ruang)
#   HANYA_DB=1 bash supabase/tests/db_jadwal.sh  -> bangun DB saja (dipakai uji_jadwal_aturan.js & uji_ui_jadwal.sh)
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations
# level 'pemantau' + level_akses() terkini (bagian lain berkas itu tidak diperlukan)
sed -n '/^alter table core.akses drop constraint if exists akses_level_check/,/^end \$\$;/p' $M/20261119000500_aturan_skripsi.sql > /tmp/akses_level.sql
bash supabase/tests/db_siporto.sh /tmp/akses_level.sql $M/20261230000300_beban_mengajar.sql $M/20261123000200_pesanruang.sql $M/20261123000300_pesanruang_admin.sql \
  $M/20261126000300_pesanruang_peserta.sql $M/20261206000200_pesanruang_multi_ruang.sql $M/20270101000100_pesanruang_jadwal.sql supabase/tests/data_jadwal/benih.sql $M/20270101000100_pesanruang_jadwal.sql \
  $M/20270101000200_pesanruang_jadwal_aturan.sql $M/20270101000300_pesanruang_jadwal_istirahat.sql $M/20270101000400_pesanruang_jadwal_ruang.sql $M/20270102000100_pesanruang_okupansi.sql || exit 1   # …0100 dijalankan dua kali: akses sigitm@ & geodesi@ baru bisa diberikan setelah orangnya ada
[ -n "$HANYA_DB" ] && exit 0
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/38_uji_okupansi.sql 2>&1 | grep -E 'GAGAL|ERROR' 
for f in 34_uji_jadwal 35_uji_jadwal_aturan 36_uji_jadwal_istirahat 37_uji_jadwal_ruang; do [ -f supabase/tests/$f.sql ] && psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/$f.sql 2>&1; done | grep -E 'NOTICE|ERROR|GAGAL|LULUS|LINE' | sed 's/^psql:[^ ]* //; s/^NOTICE:  //'
