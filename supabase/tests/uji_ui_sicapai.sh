#!/bin/bash
# Uji UI SICAPAI: DB uji (semua migrasi + impor + orang uji) → emulator PostgREST → Chrome headless.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_sicapai.sh || exit 1
W=/home/claude/web_cap; rm -rf "$W"; mkdir -p "$W"
cp -r sicapai js assets index.html "$W"/ 2>/dev/null
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py $W" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_cap.log 2>&1 &
sleep 1.5
[ "$1" = "--serve" ] && { echo "server di http://localhost:8787/sicapai/"; exit 0; }
python3 supabase/tests/uji_ui_sicapai.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
