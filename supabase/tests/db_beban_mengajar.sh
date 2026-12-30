#!/bin/bash
# DB uji "t" untuk Pembagian Beban Mengajar TANPA data pribadi: core + SIPINTAS + SIPORTO (data rekaan) + migrasi 20261230000300.
#   bash supabase/tests/db_beban_mengajar.sh
#   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/32_uji_beban_mengajar.sql
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_siporto.sh supabase/migrations/20261230000300_beban_mengajar.sql || exit 1
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/32_uji_beban_mengajar.sql 2>&1 | grep -E 'NOTICE|ERROR|GAGAL|LULUS|LINE' | sed 's/^psql:[^ ]* //; s/^NOTICE:  //'
