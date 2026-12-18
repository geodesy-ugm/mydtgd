#!/bin/bash
# Uji UI Dokumen Geodesi: DB uji (semua migrasi + orang dummy) → emulator PostgREST → Chrome headless.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_dokumen.sh || exit 1
W=/home/claude/web_dok; rm -rf "$W"; mkdir -p "$W"
cp -r dokumengeodesi js assets index.html "$W"/ 2>/dev/null
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py $W" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_dok.log 2>&1 &
sleep 1.5
python3 supabase/tests/uji_ui_dokumen.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
