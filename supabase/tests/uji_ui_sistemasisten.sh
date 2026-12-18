#!/bin/bash
# Uji UI Sistem Asisten: DB uji (core + dummy + sistemasisten + impor contoh) → emulator PostgREST → Chrome headless.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_sistemasisten.sh || exit 1
W=/home/claude/web_sa; rm -rf "$W"; mkdir -p "$W"
cp -r sistemasisten js assets "$W"/ 2>/dev/null
echo '<!DOCTYPE html><title>Portal</title><p>portal</p>' > "$W/index.html"
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py $W" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_sa.log 2>&1 &
sleep 1.5
python3 supabase/tests/uji_ui_sistemasisten.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
