#!/bin/bash
# DB uji "t" untuk Pengguna & Akses: SEMUA migrasi + impor lokal (db_lengkap.sh + 20261122…20261126) + penyamaan 21
# dari ekspor spreadsheet Autentifikasi (argumen 1; BERISI DATA PRIBADI, tidak di-commit). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/18_uji_pengguna_akses.sql   (dan 19_uji_pengguna_gabung.sql)
cd "$(dirname "$0")/../.." || exit 1
SHEET=${1:?"pakai: db_pengguna.sh <ekspor Autentifikasi MyDTGD (## Sheet name: …)>"}
# migrasi 20261122… ke atas; impor Sistem Asisten (17) tepat setelah aturannya (sumber data ganda "email vs NIM")
ARGS=""
for f in $(ls supabase/migrations/2026112[2-9]*.sql supabase/migrations/202612*.sql); do
  ARGS="$ARGS $f"
  [ "$(basename "$f")" = "20261123000500_sistemasisten_aturan.sql" ] && [ -f supabase/_impor_lokal/17_impor_sistemasisten.sql ] && ARGS="$ARGS supabase/_impor_lokal/17_impor_sistemasisten.sql"
done
bash supabase/tests/db_lengkap.sh $ARGS >/tmp/db_pa.log 2>&1 || { tail -20 /tmp/db_pa.log; exit 1; }
python3 supabase/tools/bangun_penyamaan_autentifikasi.py "$SHEET" /tmp/21_penyamaan_uji.sql >/dev/null || exit 1
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -q -c "$(cat /tmp/21_penyamaan_uji.sql)" >/tmp/db_pa21.log 2>&1 || { tail -20 /tmp/db_pa21.log; exit 1; }
rm -f /tmp/21_penyamaan_uji.sql
echo "DB t (pengguna & akses) siap"
