#!/bin/bash
# DB uji "t" untuk Pesan Ruang: DB SIGMA (semua migrasi + impor lokal) + migrasi 20261123000200 + impor CONTOH
# (tests/data_pesanruang/pesanan_ruang_contoh.csv, bukan data asli). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -f supabase/tests/14_uji_pesanruang.sql
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_sigma.sh >/dev/null || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -d t"
T=$(mktemp -d)
mkdir -p "$T/_impor_lokal" "$T/tools"
cp supabase/tools/bangun_impor_pesanruang.py "$T/tools/"
python3 "$T/tools/bangun_impor_pesanruang.py" supabase/tests/data_pesanruang/pesanan_ruang_contoh.csv >/dev/null || exit 1
for f in supabase/migrations/20261123000200_pesanruang.sql supabase/migrations/20261123000300_pesanruang_admin.sql supabase/migrations/20261126000300_pesanruang_peserta.sql supabase/migrations/20261206000200_pesanruang_multi_ruang.sql supabase/migrations/20270101000100_pesanruang_jadwal.sql supabase/migrations/20270101000200_pesanruang_jadwal_aturan.sql supabase/migrations/20270101000300_pesanruang_jadwal_istirahat.sql supabase/migrations/20270101000400_pesanruang_jadwal_ruang.sql "$T/_impor_lokal/16_impor_pesanruang.sql"; do
  $P -f "$f" >/tmp/db_pr.log 2>&1 || { echo "GAGAL $f"; tail -20 /tmp/db_pr.log; exit 1; }
done
rm -rf "$T"
echo "DB t (pesanruang) siap"
