#!/bin/bash
# Uji UI login portal (Supabase saja) + Pengguna & Akses: DB uji (db_pengguna.sh) → emulator PostgREST → Chrome headless.
#   bash supabase/tests/uji_ui_pengguna.sh <ekspor Autentifikasi MyDTGD>
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_pengguna.sh "$1" || exit 1
W=/home/claude/web_pa; rm -rf "$W"; mkdir -p "$W"
cp -r pengguna js css assets index.html "$W"/ 2>/dev/null
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_pa.log 2>&1 &
sleep 1.5
[ "$2" = "--serve" ] && { echo "server di http://localhost:8787/"; exit 0; }
python3 supabase/tests/uji_ui_pengguna.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
