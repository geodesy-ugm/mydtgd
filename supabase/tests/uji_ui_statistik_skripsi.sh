#!/bin/bash
# Uji UI Statistik Skripsi: DB semua migrasi (db_semua.sh, perlu supabase/_impor_lokal) → emulator PostgREST → Chrome headless.
#   bash supabase/tests/uji_ui_statistik_skripsi.sh            bangun DB lalu uji
#   TANPA_DB=1 bash supabase/tests/uji_ui_statistik_skripsi.sh pakai DB "t" yang sudah ada
cd "$(dirname "$0")/../.." || exit 1
[ -n "$TANPA_DB" ] || bash supabase/tests/db_semua.sh || exit 1
W=${WEB:-/home/claude/web}
bash supabase/tests/siapkan_web_uji.sh "$W" || exit 1
pkill -f "pgrest_mini.py" 2>/dev/null; sleep 0.5
PYTHONUTF8=1 PGCLIENTENCODING=UTF8 python3 supabase/tests/pgrest_mini.py "$W" 8787 >/tmp/pgrest_ss.log 2>&1 &
sleep 1.5
PYTHONUTF8=1 python3 supabase/tests/uji_ui_statistik_skripsi.py; rc=$?
pkill -f "pgrest_mini.py $W"
exit $rc
