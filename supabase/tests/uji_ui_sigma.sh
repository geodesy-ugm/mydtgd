#!/bin/bash
# Uji UI SIGMA v2: DB uji (db_sigma.sh) → emulator PostgREST → Chrome headless (uji_ui_sigma.py).
# Folder sigma_v2/ = isi baru folder sigma/ di server (dipakai sebelum menggantikan sigma/ lama).
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_sigma.sh || exit 1
SRC=${SIGMA_SRC:-sigma_v2}
W=/home/claude/web_sigma; rm -rf "$W"; mkdir -p "$W"
cp -r js assets index.html "$W"/ 2>/dev/null; cp -r "$SRC" "$W/sigma"
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
pkill -f "pgrest_mini.py" 2>/dev/null; sleep 0.5
python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_sigma.log 2>&1 &
sleep 1.5
[ "$1" = "--serve" ] && { echo "server di http://localhost:8787/sigma/"; exit 0; }
python3 supabase/tests/uji_ui_sigma.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
