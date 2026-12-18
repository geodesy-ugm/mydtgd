#!/bin/bash
# Uji UI Lapor Geodesi: DB uji (db_lapor.sh) → emulator PostgREST → Chrome headless.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lapor.sh || exit 1
W=/home/claude/web_lapor; rm -rf "$W"; mkdir -p "$W"
cp -r laporgeodesi js assets index.html "$W"/ 2>/dev/null
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_lapor.log 2>&1 &
sleep 1.5
[ "$1" = "--serve" ] && { echo "server di http://localhost:8787/laporgeodesi/"; exit 0; }
python3 supabase/tests/uji_ui_laporgeodesi.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
