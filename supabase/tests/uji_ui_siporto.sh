#!/bin/bash
# Uji UI SIPORTO: DB uji (core + dummy + siporto) + data rekaan dari 16_uji_siporto.sql → emulator PostgREST → Chrome headless.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_siporto.sh || exit 1
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -q -f supabase/tests/16_uji_siporto.sql >/tmp/uji_sp_sql.log 2>&1 || { echo "GAGAL 16_uji_siporto.sql"; tail -5 /tmp/uji_sp_sql.log; exit 1; }
W=/home/claude/web_sp; rm -rf "$W"; mkdir -p "$W"
cp -r siporto js assets "$W"/ 2>/dev/null
echo '<!DOCTYPE html><title>Portal</title><p>portal</p>' > "$W/index.html"
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py $W" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_sp.log 2>&1 &
sleep 1.5
python3 supabase/tests/uji_ui_siporto.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
