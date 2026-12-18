#!/bin/bash
# Bangun DB uji lengkap + migrasi 22 Nov (termasuk eksekutif), sinkron 6 pejabat lewat webhook, lalu uji UI Dashboard Eksekutif.
# Emulator: bash supabase/tests/siapkan_web_uji.sh /home/claude/web && python3 supabase/tests/pgrest_mini.py /home/claude/web 8787
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lengkap.sh supabase/migrations/20261122000100_kk_kinerja_lokasi.sql \
  supabase/migrations/20261122000200_kp_kinerja_admin.sql supabase/migrations/20261122000300_prgg_mk_kinerja.sql \
  supabase/migrations/20261122000400_eksekutif.sql || exit 1
psql -h /tmp -p 54329 -U postgres -d t -q -v ON_ERROR_STOP=1 <<'SQL'
\o /dev/null
create temp table tok (t text); grant all on tok to authenticated, anon;
select set_config('request.jwt.claims', '{"email":"calvin.wijaya@mail.ugm.ac.id"}', false);
set role authenticated;
insert into tok select sipintas.eks_buat_token();
reset role; set role anon;
select gerbang.eks_sinkron((select t from tok), '[
 {"email":"triasaditya@ugm.ac.id","jabatan":"Ketua Departemen","berlaku_sampai":"2026-12-31"},
 {"email":"dwilestari@ugm.ac.id","jabatan":"Sekretaris Departemen"},
 {"email":"herisutanta@ugm.ac.id","jabatan":"Ketua Program Studi S1"},
 {"email":"cecep.pratama@ugm.ac.id","jabatan":"Sekretaris Program Studi S1"},
 {"email":"madeandi@ugm.ac.id","jabatan":"Ketua Program Studi S2"},
 {"email":"purnamabs@ugm.ac.id","jabatan":"Ketua Program Studi S3"}]');
SQL
python3 supabase/tests/uji_ui_eksekutif.py
