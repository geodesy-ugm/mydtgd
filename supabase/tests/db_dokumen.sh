#!/bin/bash
# DB uji "t" untuk Dokumen Geodesi: semua migrasi (tanpa impor data pribadi) + data orang dummy.
cd "$(dirname "$0")/../.." || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q"
$P -tc "select 1 from pg_roles where rolname='anon'" | grep -q 1 || $P -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls; create role supabase_auth_admin nologin; grant anon, authenticated, service_role to postgres;"
$P -c "drop database if exists t" -c "create database t"
$P -d t -c "create schema auth; create function auth.jwt() returns jsonb language sql stable as \$\$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb \$\$; grant usage on schema auth to anon, authenticated, service_role; grant execute on function auth.jwt() to anon, authenticated, service_role;"
for f in supabase/migrations/*.sql; do
  $P -d t -f $f >/tmp/o.txt 2>&1 || { echo "GAGAL $f"; tail -20 /tmp/o.txt; exit 1; }
done
$P -d t <<'SQL'
insert into core.orang (email, nama) values
 ('calvin.wijaya@mail.ugm.ac.id','Calvin Wijaya'), ('cecep.pratama@ugm.ac.id','Cecep Pratama'),
 ('herisutanta@ugm.ac.id','Heri Sutanta'), ('mhs.satu@mail.ugm.ac.id','Mahasiswa Satu'),
 ('helmy@ugm.ac.id','Helmy'), ('tamu.luar@gmail.com','Tamu Luar'), ('mhs.admin@mail.ugm.ac.id','Mahasiswa Admin'),
 ('dosen.admin@ugm.ac.id','Dosen Admin')
on conflict (email) do nothing;
insert into core.dosen (orang_id, kode_dosen, nama_gelar, status) select id, k, n, 'Aktif' from core.orang
 join (values ('calvin.wijaya@mail.ugm.ac.id','CWJ','Calvin Wijaya, S.T., M.Eng.'),('cecep.pratama@ugm.ac.id','CPT','Cecep Pratama, S.Si., M.Si., D.Phil.'),
              ('herisutanta@ugm.ac.id','HST','Ir. Heri Sutanta, S.T., M.Sc., Ph.D.'),
              ('dosen.admin@ugm.ac.id','DAD','Dr. Dosen Admin, S.T.')) v(e,k,n) on v.e = email on conflict do nothing;
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, status) select id, n, 2022, 'S1', 'Aktif' from core.orang
 join (values ('mhs.satu@mail.ugm.ac.id','22/500001/TK/50001'),('mhs.admin@mail.ugm.ac.id','22/500002/TK/50002')) v(e,n) on v.e = email on conflict do nothing;
insert into core.tendik (orang_id, jabatan, status) select id, 'Admin', 'Aktif' from core.orang where email = 'helmy@ugm.ac.id' on conflict do nothing;
insert into core.tamu (orang_id, instansi) select id, 'Luar' from core.orang where email = 'tamu.luar@gmail.com' on conflict do nothing;
insert into core.akses (orang_id, aplikasi_id, level) select id, '*', 'superadmin' from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id' on conflict do nothing;
insert into core.akses (orang_id, aplikasi_id, level) select id, 'dokumengeodesi', 'admin' from core.orang where email = 'dosen.admin@ugm.ac.id' on conflict do nothing;
SQL

# orang uji baru ada sekarang → jalankan ulang migrasi pemantau (idempoten) agar cecep.pratama@ = pemantau
$P -d t -f supabase/migrations/20261122000700_dokumen_pemantau.sql >/dev/null 2>&1 || { echo "GAGAL ulang 000700"; exit 1; }
echo "DB t (dokumen) siap"
