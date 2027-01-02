#!/bin/bash
# Uji UI Simulasi Jadwal dan Okupansi Ruang: DB rekaan (db_jadwal.sh) -> emulator PostgREST -> Chrome headless (uji_ui_jadwal.py, uji_ui_okupansi.py).
#   UJI=uji_ui_okupansi bash supabase/tests/uji_ui_jadwal.sh   hanya dashboard okupansi
#   bash supabase/tests/uji_ui_jadwal.sh            bangun DB, uji, selesai
#   bash supabase/tests/uji_ui_jadwal.sh --serve    bangun DB + server saja (http://localhost:8787/pesanruang/jadwal.html)
cd "$(dirname "$0")/../.." || exit 1
HANYA_DB=1 bash supabase/tests/db_jadwal.sh || exit 1
W=${WEB:-/home/claude/web_jadwal_uji}; rm -rf "$W"; mkdir -p "$W"
cp -r js assets index.html pesanruang "$W"/ 2>/dev/null
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py" 2>/dev/null; sleep 0.5
PYTHONUTF8=1 PGCLIENTENCODING=UTF8 python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_jd.log 2>&1 &
sleep 1.5
[ "$1" = "--serve" ] && { echo "server di http://localhost:8787/pesanruang/jadwal.html"; exit 0; }
rc=0; for f in ${UJI:-uji_ui_okupansi uji_ui_jadwal}; do PYTHONUTF8=1 python3 supabase/tests/$f.py || rc=1; done
pkill -f "pgrest_mini.py $W"
exit $rc
