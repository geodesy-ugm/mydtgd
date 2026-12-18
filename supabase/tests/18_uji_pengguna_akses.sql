-- Uji migrasi 20261126000200_pengguna_akses.sql (+ penyamaan 21) pada DB uji "t" (db_lengkap.sh + semua migrasi 202611xx).
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/18_uji_pengguna_akses.sql
-- Semua dijalankan dalam satu transaksi lalu ROLLBACK (DB tidak berubah).
begin;
create temp table _hasil (no serial, uji text, ok boolean, ket text);
grant all on _hasil to authenticated; grant usage, select on sequence _hasil_no_seq to authenticated;

create or replace function pg_temp.sebagai(p_email text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.cek(p_uji text, p_ok boolean, p_ket text default null) returns void language sql as $$
  insert into _hasil (uji, ok, ket) values (p_uji, coalesce(p_ok, false), p_ket);
$$;
create or replace function pg_temp.gagal(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return null; exception when others then return sqlerrm; end $$;

-- data uji: satu mahasiswa aktif, satu dosen, satu tendik
create temp table _x as
select (select o.email from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.aktif and m.status = 'Aktif' and o.email is not null
          and private.pa_alasan_tetap_login(o.id) is null order by m.nim desc limit 1) as mhs,
       (select o.email from core.dosen d join core.orang o on o.id = d.orang_id where o.email = 'triasaditya@ugm.ac.id') as dosen,
       (select o.email from core.tendik t join core.orang o on o.id = t.orang_id where o.email = 'helmy@ugm.ac.id') as tendik;
grant select on _x to authenticated;

set local role authenticated;

-- ---------------------------------------------------------------- 1. portal_saya
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek('superadmin: status ok, peran superadmin, 10 aplikasi',
  (core.portal_saya() ->> 'status') = 'ok' and (core.portal_saya() ->> 'peran') = 'superadmin' and jsonb_array_length(core.portal_saya() -> 'apps') = 10);
select pg_temp.cek('superadmin: matriks pratinjau dikirim', core.portal_saya() -> 'pratinjau' ? 'mahasiswa');

select pg_temp.sebagai((select mhs from _x));
select pg_temp.cek('mahasiswa: peran mahasiswa, 3 aplikasi bawaan, tanpa pratinjau',
  (core.portal_saya() ->> 'peran') = 'mahasiswa'
  and (select array_agg(e ->> 'id' order by e ->> 'id') from jsonb_array_elements(core.portal_saya() -> 'apps') e) = array['dokumengeodesi','laporgeodesi','sistemasisten']
  and core.portal_saya() -> 'pratinjau' = 'null'::jsonb, (core.portal_saya() -> 'apps')::text);

select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek('tendik admin SIPINTAS: sipintas level admin + aplikasi tendik + pratinjau',
  exists (select 1 from jsonb_array_elements(core.portal_saya() -> 'apps') e where e ->> 'id' = 'sipintas' and e ->> 'level' = 'admin')
  and exists (select 1 from jsonb_array_elements(core.portal_saya() -> 'apps') e where e ->> 'id' = 'pesanruang')
  and core.portal_saya() -> 'pratinjau' <> 'null'::jsonb);

select pg_temp.sebagai('tidak.ada@ugm.ac.id');
select pg_temp.cek('email tak terdaftar → tidak_terdaftar', (core.portal_saya() ->> 'status') = 'tidak_terdaftar');
select pg_temp.sebagai('NAMA.ACAK@Mail.UGM.ac.id');
select pg_temp.cek('email huruf besar dinormalkan (tetap tidak_terdaftar, tanpa galat)', (core.portal_saya() ->> 'status') = 'tidak_terdaftar');

-- ---------------------------------------------------------------- 2. semua pa_* menolak non-superadmin
select pg_temp.sebagai((select dosen from _x));
select pg_temp.cek('dosen biasa (pejabat) ditolak: ' || f, pg_temp.gagal(f) ~ 'Hanya superadmin', pg_temp.gagal(f))
from unnest(array[
  'select core.pa_ringkasan()', 'select core.pa_daftar()',
  'select core.pa_orang((select id from core.orang limit 1))',
  'select core.pa_simpan_orang(''{"nama":"X","email":"x@ugm.ac.id"}'')',
  'select core.pa_simpan_akses((select id from core.orang where email = ''triasaditya@ugm.ac.id''), ''*'', ''superadmin'')',
  'select core.pa_simpan_aplikasi(''sigma'', ''{dosen}'')',
  'select core.pa_daftar_pejabat()', 'select core.pa_simpan_pejabat(''a@ugm.ac.id'', ''X'')', 'select core.pa_hapus_pejabat(''dwilestari@ugm.ac.id'')',
  'select core.pa_impor_mahasiswa(''[{"email":"a@mail.ugm.ac.id","nim":"26/111111/TK/11111","nama":"A"}]'', true)',
  'select core.pa_status_mahasiswa(array[''x''], ''Lulus'', true)', 'select core.pa_riwayat()']) f;
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek('admin aplikasi (bukan superadmin) ditolak pa_simpan_akses',
  pg_temp.gagal('select core.pa_simpan_akses((select id from core.orang where email = ''helmy@ugm.ac.id''), ''*'', ''superadmin'')') ~ 'Hanya superadmin');
reset role;
select pg_temp.cek('anon tidak punya EXECUTE pa_daftar / portal_saya',
  not has_function_privilege('anon', 'core.pa_daftar()', 'execute') and not has_function_privilege('anon', 'core.portal_saya()', 'execute'));
set local role authenticated;

-- ---------------------------------------------------------------- 3. ringkasan & daftar
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek('pa_ringkasan memuat jumlah per jenis', (core.pa_ringkasan() -> 'dosen' ->> 'aktif')::int > 0 and core.pa_ringkasan() ? 'terakhir');
select pg_temp.cek('pa_daftar = semua orang', jsonb_array_length(core.pa_daftar()) = (select count(*) from core.orang));

-- ---------------------------------------------------------------- 4. simpan orang + profil
create temp table _id (k text primary key, v uuid);
grant all on _id to authenticated;
insert into _id select 'baru', core.pa_simpan_orang('{"email":"Tendik.Baru@UGM.ac.id","nama":"Tendik Baru","tendik":{"jabatan":"Pengelola Uji","status":"Aktif"}}');
select pg_temp.cek('orang baru tersimpan (email huruf kecil) + profil tendik',
  exists (select 1 from core.orang o join core.tendik t on t.orang_id = o.id where o.email = 'tendik.baru@ugm.ac.id' and t.jabatan = 'Pengelola Uji'));
select pg_temp.cek('email ganda ditolak', pg_temp.gagal('select core.pa_simpan_orang(''{"email":"helmy@ugm.ac.id","nama":"Helmy Palsu"}'')') ~ 'sudah dipakai');
select pg_temp.cek('kode dosen ganda ditolak',
  pg_temp.gagal(format('select core.pa_simpan_orang(%L)', jsonb_build_object('id', (select v from _id where k = 'baru'), 'email', 'tendik.baru@ugm.ac.id', 'nama', 'Tendik Baru',
    'dosen', jsonb_build_object('kode_dosen', (select kode_dosen from core.dosen where kode_dosen is not null limit 1)))::text)) ~ 'sudah dipakai');
select pg_temp.cek('NIM salah format ditolak',
  pg_temp.gagal(format('select core.pa_simpan_orang(%L)', jsonb_build_object('id', (select v from _id where k = 'baru'), 'email', 'tendik.baru@ugm.ac.id', 'nama', 'Tendik Baru',
    'mahasiswa', jsonb_build_object('nim', '123'))::text)) ~ 'Format NIM');
select pg_temp.cek('superadmin tidak bisa menonaktifkan login sendiri',
  pg_temp.gagal(format('select core.pa_simpan_orang(%L)', jsonb_build_object('id', (select id from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id'),
    'email', 'calvin.wijaya@mail.ugm.ac.id', 'nama', 'Calvin Wijaya', 'aktif', false)::text)) ~ 'akun Anda sendiri');
select core.pa_simpan_orang(jsonb_build_object('id', (select v from _id where k = 'baru'), 'email', 'tendik.baru@ugm.ac.id', 'nama', 'Tendik Baru', 'aktif', false));
reset role;
select pg_temp.sebagai('tendik.baru@ugm.ac.id');
set local role authenticated;
select pg_temp.cek('login nonaktif → portal_saya nonaktif & orang_saya null',
  (core.portal_saya() ->> 'status') = 'nonaktif' and private.orang_saya() is null);
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek('perubahan tercatat di audit dengan aktor superadmin',
  exists (select 1 from core.audit_log where tabel = 'orang' and baris_id = (select v from _id where k = 'baru')::text and aktor_email = 'calvin.wijaya@mail.ugm.ac.id' and aksi = 'UPDATE'));
select pg_temp.cek('pa_riwayat(orang) memuat perubahan login', exists (select 1 from jsonb_array_elements(core.pa_riwayat((select v from _id where k = 'baru'), 20)) r
  where r ->> 'tabel' = 'orang' and r -> 'kolom' @> '[{"k":"aktif"}]'));

-- ---------------------------------------------------------------- 5. akses per aplikasi
select core.pa_simpan_akses((select id from core.orang where email = 'triasaditya@ugm.ac.id'), 'akurasi', 'cabut');
reset role; select pg_temp.sebagai('triasaditya@ugm.ac.id'); set local role authenticated;
select pg_temp.cek('cabut AKURASI → tidak tampil di portal & level_akses null',
  not exists (select 1 from jsonb_array_elements(core.portal_saya() -> 'apps') e where e ->> 'id' = 'akurasi') and private.level_akses('akurasi') is null);
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select core.pa_simpan_akses((select id from core.orang where email = 'triasaditya@ugm.ac.id'), 'akurasi', null);
select core.pa_simpan_akses((select id from core.orang where email = 'helmy@ugm.ac.id'), 'sipintas', 'admin', array['skripsi','tesis'], 'Admin Skripsi & Tesis');
select pg_temp.cek('cakupan SIPINTAS tersimpan', (select cakupan from core.akses a join core.orang o on o.id = a.orang_id where o.email = 'helmy@ugm.ac.id' and aplikasi_id = 'sipintas') = array['skripsi','tesis']);
select pg_temp.cek('cakupan untuk aplikasi lain ditolak',
  pg_temp.gagal('select core.pa_simpan_akses((select id from core.orang where email = ''helmy@ugm.ac.id''), ''sigma'', ''admin'', array[''skripsi''])') ~ 'hanya berlaku untuk SIPINTAS');
select pg_temp.cek('superadmin hanya untuk "*"',
  pg_temp.gagal('select core.pa_simpan_akses((select id from core.orang where email = ''helmy@ugm.ac.id''), ''sigma'', ''superadmin'')') ~ 'Superadmin hanya');
select pg_temp.cek('tidak bisa mencabut superadmin sendiri',
  pg_temp.gagal('select core.pa_simpan_akses((select id from core.orang where email = ''calvin.wijaya@mail.ugm.ac.id''), ''*'', null)') ~ 'sendiri');
select pg_temp.cek('cecep superadmin (penyamaan)', private.pa_superadmin_orang((select id from core.orang where email = 'cecep.pratama@ugm.ac.id')));
select core.pa_simpan_akses((select id from core.orang where email = 'cecep.pratama@ugm.ac.id'), '*', null);
select pg_temp.cek('cabut superadmin orang lain boleh; akses khusus lain tetap',
  not private.pa_superadmin_orang((select id from core.orang where email = 'cecep.pratama@ugm.ac.id'))
  and private.pa_level_orang((select id from core.orang where email = 'cecep.pratama@ugm.ac.id'), 'siporto') = 'admin');

-- ---------------------------------------------------------------- 6. matriks aplikasi
select core.pa_simpan_aplikasi('sigma', array['thl','dosen','dosen'], true);
select pg_temp.cek('akses dasar disimpan unik & terurut', (select akses_dasar from core.aplikasi where id = 'sigma') = array['dosen','thl']);
select pg_temp.cek('jenis tak dikenal ditolak', pg_temp.gagal('select core.pa_simpan_aplikasi(''sigma'', array[''alumni''])') ~ 'tidak dikenal');
select pg_temp.cek('baris "*" tidak bisa diubah', pg_temp.gagal('select core.pa_simpan_aplikasi(''*'', array[''dosen''])') ~ 'bukan aplikasi');
select core.pa_simpan_aplikasi('sigma', '{}', true);

-- ---------------------------------------------------------------- 7. pejabat
select pg_temp.cek('penyamaan: 6 pejabat manual termasuk Kaprodi S3 & Sekprodi S1',
  (select count(*) from core.eksekutif where sumber = 'manual') >= 6
  and exists (select 1 from core.eksekutif where email = 'purnamabs@ugm.ac.id' and jabatan = 'Ketua Program Studi S3')
  and exists (select 1 from core.eksekutif where email = 'cecep.pratama@ugm.ac.id' and jabatan = 'Sekretaris Program Studi S1'));
select core.pa_simpan_pejabat('triasaditya@ugm.ac.id', 'Ketua Departemen', current_date - 1);
select core.pa_simpan_pejabat('ruliandaru@ugm.ac.id', 'Ketua Departemen', null);
reset role; select pg_temp.sebagai('triasaditya@ugm.ac.id'); set local role authenticated;
select pg_temp.cek('pejabat lama (berlaku_sampai lewat) tidak lagi eksekutif', not private.is_eksekutif());
select pg_temp.sebagai('ruliandaru@ugm.ac.id');
select pg_temp.cek('pejabat baru langsung eksekutif + jabatan di portal', private.is_eksekutif() and (core.portal_saya() ->> 'jabatan') = 'Ketua Departemen');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select core.pa_simpan_pejabat('ruliandaru@ugm.ac.id', 'Ketua Departemen (mulai Des 2026)', null, 'ruliandaru@ugm.ac.id');
select core.pa_hapus_pejabat('ruliandaru@ugm.ac.id');
select pg_temp.cek('hapus pejabat', not exists (select 1 from core.eksekutif where email = 'ruliandaru@ugm.ac.id'));
reset role;
select pg_temp.cek('token sinkron pejabat dikosongkan', (select token_hash from private.eks_sinkron) is null);
set local role authenticated;
select pg_temp.cek('buat token sinkron ditolak', pg_temp.gagal('select sipintas.eks_buat_token()') ~ 'sudah dihentikan');

-- ---------------------------------------------------------------- 8. impor mahasiswa
create temp table _imp (j jsonb); grant all on _imp to authenticated;
insert into _imp select core.pa_impor_mahasiswa(jsonb_build_array(
  jsonb_build_object('email', 'Uji.Satu@mail.ugm.ac.id', 'nim', '26/900001/TK/90001', 'nama', '  Uji   Satu ', 'angkatan', '', 'jenjang', ''),
  jsonb_build_object('email', 'uji.dua@mail.ugm.ac.id', 'nim', '26/900002/TK/90002', 'nama', 'Uji Dua', 'angkatan', '2026', 'jenjang', 'S1', 'status', 'aktif'),
  jsonb_build_object('email', 'uji.tiga@gmail.com', 'nim', '26/900003/TK/90003', 'nama', 'Uji Tiga'),
  jsonb_build_object('email', 'uji.empat@mail.ugm.ac.id', 'nim', '123', 'nama', 'NIM salah'),
  jsonb_build_object('email', 'uji.dua@mail.ugm.ac.id', 'nim', '26/900009/TK/90009', 'nama', 'Email ganda'),
  jsonb_build_object('email', 'uji.lima@mail.ugm.ac.id', 'nim', '26/900005/PTK/90005', 'nama', 'S2 tanpa jenjang'),
  jsonb_build_object('email', 'lain@mail.ugm.ac.id', 'nim', (select m.nim from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.email is not null and o.email <> (select mhs from _x) order by m.nim limit 1), 'nama', 'Pencuri NIM'),
  jsonb_build_object('email', (select mhs from _x), 'nim', (select nim from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.email = (select mhs from _x)),
                     'nama', 'Nama Diperbarui', 'angkatan', (select angkatan from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.email = (select mhs from _x))::text, 'jenjang', 'S1')
), false);
select pg_temp.cek('pratinjau impor: 3 baru, 1 ubah, 4 tolak', (select j -> 'ringkasan' from _imp) @> '{"baru":3,"ubah":1,"tolak":4}', (select (j -> 'ringkasan')::text from _imp));
select pg_temp.cek('pratinjau tidak menyimpan apa pun', not exists (select 1 from core.orang where email = 'uji.satu@mail.ugm.ac.id'));
select pg_temp.cek('alasan tolak jelas (NIM, ganda, jenjang S2, NIM milik orang lain)',
  (select string_agg(x ->> 'alasan', ' | ' order by (x ->> 'no')::int) from _imp, jsonb_array_elements(j -> 'baris') x where x ->> 'hasil' = 'tolak')
  ~ 'format NIM.*email ganda.*jenjang wajib.*NIM sudah terdaftar', (select string_agg(x ->> 'alasan', ' | ') from _imp, jsonb_array_elements(j -> 'baris') x where x ->> 'hasil' = 'tolak'));
select pg_temp.cek('peringatan email bukan UGM', exists (select 1 from _imp, jsonb_array_elements(j -> 'baris') x where x ->> 'email' = 'uji.tiga@gmail.com' and x -> 'catatan' ? 'email bukan akun UGM'));
delete from _imp;
insert into _imp select core.pa_impor_mahasiswa(jsonb_build_array(
  jsonb_build_object('email', 'Uji.Satu@mail.ugm.ac.id', 'nim', '26/900001/TK/90001', 'nama', '  Uji   Satu ', 'angkatan', '', 'jenjang', ''),
  jsonb_build_object('email', 'uji.dua@mail.ugm.ac.id', 'nim', '26/900002/TK/90002', 'nama', 'Uji Dua', 'angkatan', '2026', 'jenjang', 'S1', 'status', 'aktif'),
  jsonb_build_object('email', (select mhs from _x), 'nim', (select nim from core.mahasiswa m join core.orang o on o.id = m.orang_id where o.email = (select mhs from _x)),
                     'nama', 'Nama Diperbarui')), true);
select pg_temp.cek('impor simpan: baru (nama dirapikan, angkatan dari NIM, jenjang S1, login aktif) + nama diperbarui',
  exists (select 1 from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.email = 'uji.satu@mail.ugm.ac.id' and o.nama = 'Uji Satu'
          and m.angkatan = 2026 and m.jenjang = 'S1' and m.status = 'Aktif' and o.aktif)
  and exists (select 1 from core.orang where email = (select mhs from _x) and nama = 'Nama Diperbarui'));
reset role; select pg_temp.sebagai('uji.satu@mail.ugm.ac.id'); set local role authenticated;
select pg_temp.cek('mahasiswa hasil impor langsung bisa login portal', (core.portal_saya() ->> 'peran') = 'mahasiswa');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
-- NIM milik orang tanpa email (data SIPINTAS) → email dilengkapi
reset role;
insert into core.orang (email, nama) values (null, 'Mhs S2 Tanpa Email');
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select id, '24/800001/PTK/80001', 2024, 'S2' from core.orang where nama = 'Mhs S2 Tanpa Email';
set local role authenticated;
delete from _imp;
insert into _imp select core.pa_impor_mahasiswa('[{"email":"s2.lengkap@mail.ugm.ac.id","nim":"24/800001/PTK/80001","nama":"Mhs S2 Lengkap","jenjang":"S2"}]', true);
select pg_temp.cek('NIM milik orang tanpa email → email dilengkapi (bukan orang baru)',
  (select j -> 'ringkasan' ->> 'ubah' from _imp) = '1'
  and (select count(*) from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim = '24/800001/PTK/80001' and o.email = 's2.lengkap@mail.ugm.ac.id') = 1);

-- ---------------------------------------------------------------- 9. status mahasiswa (kelulusan)
delete from _imp;
insert into _imp select core.pa_status_mahasiswa(array['26/900001/TK/90001', '900002', 'tidak.ada@x.id', 'nabilaarinurhasanah@mail.ugm.ac.id'], 'Lulus', false);
select pg_temp.cek('pratinjau kelulusan: 3 ubah, 1 tidak ditemukan', (select j -> 'ringkasan' from _imp) @> '{"ubah":3,"tidak_ditemukan":1}', (select (j -> 'ringkasan')::text from _imp));
select pg_temp.cek('punya akses khusus SIGMA → login tetap aktif',
  exists (select 1 from _imp, jsonb_array_elements(j -> 'baris') x where x ->> 'email' = 'nabilaarinurhasanah@mail.ugm.ac.id' and x ->> 'login' = 'tetap aktif'));
select core.pa_status_mahasiswa(array['26/900001/TK/90001', '900002', 'nabilaarinurhasanah@mail.ugm.ac.id'], 'Lulus', true);
select pg_temp.cek('lulus: status Lulus + login nonaktif; data mahasiswa tetap ada',
  (select count(*) from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim in ('26/900001/TK/90001','26/900002/TK/90002') and m.status = 'Lulus' and not o.aktif) = 2);
select pg_temp.cek('yang punya akses khusus: status Lulus, login tetap aktif',
  exists (select 1 from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.email = 'nabilaarinurhasanah@mail.ugm.ac.id' and m.status = 'Lulus' and o.aktif));
reset role; select pg_temp.sebagai('nabilaarinurhasanah@mail.ugm.ac.id'); set local role authenticated;
select pg_temp.cek('…dan aplikasi mahasiswa tertutup, SIGMA tetap',
  (select array_agg(e ->> 'id') from jsonb_array_elements(core.portal_saya() -> 'apps') e) = array['sigma']);
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select core.pa_status_mahasiswa(array['900002'], 'Aktif', true);
select pg_temp.cek('aktifkan kembali: status Aktif + login aktif',
  exists (select 1 from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim = '26/900002/TK/90002' and m.status = 'Aktif' and o.aktif));
delete from _imp;
insert into _imp select core.pa_status_mahasiswa(array['900002'], 'Aktif', false);
select pg_temp.cek('status sama → hasil sama', (select j -> 'ringkasan' ->> 'sama' from _imp) = '1');

-- ---------------------------------------------------------------- 10. penyamaan (21) sudah dijalankan pada DB uji
reset role;
select pg_temp.cek('penyamaan: mahasiswa angkatan 2026 dari sheet ada & aktif',
  (select count(*) from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.angkatan = 2026 and o.aktif and m.nim like '26/58%') >= 2);
select pg_temp.cek('penyamaan: mahasiswa yang hilang dari sheet → login nonaktif, status tetap Aktif',
  (select count(*) from core.orang o join core.mahasiswa m on m.orang_id = o.id where not o.aktif and m.status = 'Aktif' and o.catatan like '%tidak ada lagi di tab Mahasiswa%') > 100);
select pg_temp.cek('penyamaan: geodesi@ tidak dijadikan superadmin', not private.pa_superadmin_orang((select id from core.orang where email = 'geodesi@ugm.ac.id')));

select format('%s %s%s', case when ok then 'OK  ' else 'GAGAL' end, uji, case when not ok and ket is not null then ' — ' || ket else '' end) as hasil from _hasil order by no;
select count(*) filter (where ok) as lulus, count(*) filter (where not ok) as gagal from _hasil;
rollback;
