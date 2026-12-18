#!/bin/bash
# Bandingkan skor JS vs DB (jalankan setelah db_sirisma.sh).
cd "$(dirname "$0")/../.." || exit 1
psql -h /tmp -p 54329 -U postgres -d t -Atq <<'SQL' > /tmp/sirisma_skor.json
select set_config('request.jwt.claims', '{"email":"calvin.wijaya@mail.ugm.ac.id","role":"authenticated"}', false) \g /dev/null
set role authenticated;
select json_build_object('artikel', sirisma.data_artikel(), 'indeksasi', (select json_agg(i) from sirisma.indeksasi i));
SQL
node supabase/tests/uji_skor_sirisma.js /tmp/sirisma_skor.json
