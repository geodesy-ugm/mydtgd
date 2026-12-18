#!/bin/bash
# Uji UI Pesan Ruang v2: DB uji (db_pesanruang.sh) → emulator PostgREST → Chrome headless (uji_ui_pesanruang.py).
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_pesanruang.sh || exit 1
W=/home/claude/web_pesanruang; rm -rf "$W"; mkdir -p "$W"
cp -r js assets index.html pesanruang "$W"/ 2>/dev/null
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_pr.log 2>&1 &
sleep 1.5
[ "$1" = "--serve" ] && { echo "server di http://localhost:8787/pesanruang/"; exit 0; }
python3 supabase/tests/uji_ui_pesanruang.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
