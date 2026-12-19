#!/bin/bash
# DB t dengan SEMUA migrasi berurutan (dasar + impor lokal lewat db_lengkap.sh, lalu sisa migrasi menurut nama file).
# Dipakai untuk uji UI dengan sipintas.js terkini (hub memanggil view/RPC dari banyak modul). Contoh:
#   bash supabase/tests/db_semua.sh && bash supabase/tests/siapkan_web_uji.sh /home/claude/web
#   python3 supabase/tests/pgrest_mini.py /home/claude/web 8787 &   python3 supabase/tests/uji_ui_kk.py
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations
rest=()
for f in $M/*.sql; do
  case $(basename "$f") in 20261119*|20261120000[1-6]*) continue;; esac   # sudah di db_lengkap.sh
  rest+=("$f")
done
bash supabase/tests/db_lengkap.sh "${rest[@]}"
