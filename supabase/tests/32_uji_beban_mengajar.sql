-- =====================================================================
-- Uji Pembagian Beban Mengajar (migrasi 20261230000300). Data rekaan, tanpa data pribadi.
-- DB uji: bash supabase/tests/db_beban_mengajar.sh. Berhenti pada kegagalan pertama.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
\t on
\o /dev/null
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', case when e is null then '' else json_build_object('email', e)::text end, false) $$;
create or replace function pg_temp.harus_gagal(q text, pesan text, kode text default null) returns void language plpgsql as $$
begin
  begin execute q; exception when others then
    if kode is not null and sqlstate <> kode then raise exception 'GAGAL: % -> sqlstate % (%), seharusnya %', pesan, sqlstate, sqlerrm, kode; end if;
    raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return;
  end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
-- beban menurut rumus (dipakai untuk mencocokkan; di aplikasi dihitung di browser)
create or replace function pg_temp.beban(p_sem text, p_email text) returns numeric language sql security definer as $$
  select round(sum(k.jumlah_kelas * i.nilai * coalesce(k.sks_khusus, m.sks) /
                   (coalesce(k.luar_nilai, 0) + (select sum(j.nilai) from sipintas.bm_isi j where j.kelas_id = k.id))), 6)
  from sipintas.bm_isi i join sipintas.bm_kelas k on k.id = i.kelas_id join siporto.mata_kuliah m on m.id = k.mk_id join core.orang o on o.id = i.orang_id
  where k.semester = p_sem and o.email = p_email
$$;
create temp table id (k text primary key, v uuid);
grant all on id to authenticated, anon;
create or replace function pg_temp.id(p text) returns uuid language sql as $$ select v from id where k = p $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- data dasar: NIP untuk urutan, status dosen, purna tugas, katalog MK SIPORTO
update core.dosen set nip = '198001012005011001' where kode_dosen = 'HST';
update core.dosen set nip = '197001011995011001' where kode_dosen = 'TAD';
update core.dosen set nip = '111199001201701201' where kode_dosen = 'CLV';
update core.dosen set status = 'Tugas Belajar' where kode_dosen = 'DLN';
with o as (insert into core.orang (nama, aktif) values ('Purna Satu', false), ('Keluar Satu', false) returning id, nama)
insert into core.dosen (orang_id, nama_gelar, status) select id, nama, case when nama like 'Purna%' then 'Pensiun' else 'Nonaktif' end from o;
insert into id select 'purna', id from core.orang where nama = 'Purna Satu';
insert into id select 'keluar', id from core.orang where nama = 'Keluar Satu';
insert into id select lower(d.kode_dosen), d.orang_id from core.dosen d where d.kode_dosen is not null;

set role authenticated;
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
insert into id select 'perataan', siporto.simpan_mk(null, '{"kurikulum_id":"S1-2026","kode":"TKGD262204","nama":"Hitung Perataan","sks":"3","semester":"2","sifat":"W"}');
insert into id select 'prak', siporto.simpan_mk(null, '{"kurikulum_id":"S1-2026","kode":"TKGD262207","nama":"Praktikum Terestris","sks":"1","semester":"2","sifat":"W"}');
insert into id select 'hukum', siporto.simpan_mk(null, '{"kurikulum_id":"S1-2026","kode":"TKGD262208","nama":"Hukum Agraria","sks":"2","semester":"2","sifat":"W"}');
insert into id select 'komputasi', siporto.simpan_mk(null, '{"kurikulum_id":"S2-2021","kode":"TKD226205","nama":"Komputasi Geospasial","sks":"2"}');
insert into id select 'bekas', siporto.simpan_mk(null, '{"kurikulum_id":"S1-2026","kode":"TKGD262299","nama":"MK Uji Hapus","sks":"2","semester":"2","sifat":"P"}');
select siporto.simpan_penawaran(null, jsonb_build_object('semester', '2026-2', 'mk_id', pg_temp.id('perataan'), 'dosen', jsonb_build_array(pg_temp.id('tad'), pg_temp.id('hst'))));

-- ---------- 1. Akses ----------
select pg_temp.cek(sipintas.bm_data() -> 'daftar' = '[]'::jsonb and sipintas.bm_data() ->> 'semester' is null, 'superadmin: data kosong sebelum ada semester');
create or replace function pg_temp.semua_ditolak(siapa text) returns void language plpgsql as $$
declare s text;
begin
  foreach s in array array[
    $q$select sipintas.bm_data()$q$, $q$select sipintas.bm_katalog('S1', '2026-2')$q$, $q$select sipintas.bm_buat_semester('2026-2')$q$,
    $q$select sipintas.bm_atur_semester('2026-2', '{"dikunci":true}')$q$, $q$select sipintas.bm_hapus_semester('2026-2')$q$,
    $q$select sipintas.bm_tambah_kelas('2026-2', 'S1', 2, array[gen_random_uuid()], array['A'])$q$, $q$select sipintas.bm_ubah_kelas(gen_random_uuid(), '{}')$q$,
    $q$select sipintas.bm_hapus_kelas(gen_random_uuid())$q$, $q$select sipintas.bm_urutkan('2026-2', array[gen_random_uuid()])$q$,
    $q$select sipintas.bm_simpan_isi('2026-2', '[{"k":"00000000-0000-0000-0000-000000000000","v":"1"}]')$q$] loop
    perform pg_temp.harus_gagal(s, siapa || ': ' || substr(s, 8, 32), '42501');
  end loop;
end $$;
select pg_temp.sebagai('triasaditya@ugm.ac.id');       select pg_temp.semua_ditolak('dosen biasa');
select pg_temp.sebagai('tendik@ugm.ac.id');            select pg_temp.semua_ditolak('tendik');
select pg_temp.sebagai('mhs1@mail.ugm.ac.id');         select pg_temp.semua_ditolak('mahasiswa');
select pg_temp.sebagai('orang.asing@gmail.com');       select pg_temp.semua_ditolak('akun tidak terdaftar');
reset role;
do $$ begin   -- core.eksekutif hanya ada di DB uji lengkap
  if to_regclass('core.eksekutif') is not null then
    execute $q$insert into core.eksekutif (email, jabatan, sumber) values ('herisutanta@ugm.ac.id', 'Ketua Program Studi S1', 'manual') on conflict do nothing$q$;
  end if;
end $$;
set role authenticated;
select pg_temp.sebagai('herisutanta@ugm.ac.id');       select pg_temp.semua_ditolak('pejabat (bukan superadmin)');
reset role; set role anon;
select pg_temp.sebagai(null);                          select pg_temp.semua_ditolak('anon');
reset role; set role authenticated;
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.harus_gagal('select * from sipintas.' || t, 'superadmin membaca tabel langsung: ' || t, '42501') from unnest(array['bm_semester','bm_kelas','bm_isi']) t;
select pg_temp.harus_gagal('select private.bm_cek()', 'fungsi private tidak bisa dipanggil langsung', '42501');

-- ---------- 2. Semester ----------
select pg_temp.harus_gagal($$select sipintas.bm_buat_semester('2026-3')$$, 'kode semester salah');
select pg_temp.cek(sipintas.bm_buat_semester('2026-2') ->> 'kode' = '2026-2', 'buat Genap 2026/2027 (kosong)');
select pg_temp.harus_gagal($$select sipintas.bm_buat_semester('2026-2')$$, 'semester ganda', '23505');
select pg_temp.harus_gagal($$select sipintas.bm_buat_semester('2027-2', '2020-2')$$, 'menyalin semester yang tidak ada', 'P0002');
select pg_temp.cek((select d ->> 'semester' = '2026-2' and d -> 'daftar' -> 0 ->> 'label' = 'Genap 2026/2027' and (d -> 'daftar' -> 0 ->> 'sks_normal')::numeric = 4
  from (select sipintas.bm_data() d) x), 'bm_data: semester terbaru jadi bawaan, label & beban normal 4 SKS');

-- ---------- 3. Dosen ----------
select pg_temp.cek((select jsonb_agg(x -> 'kode') = '["TAD","HST","CLV","CPT","DYN","DLN",null]'::jsonb from jsonb_array_elements(sipintas.bm_data() -> 'dosen') x),
  'urutan dosen: PNS menurut masa kerja, pegawai tetap, lalu tanpa NIP menurut nama; purna tugas ikut, Nonaktif tidak');
select pg_temp.cek(position('nip' in (sipintas.bm_data() ->> 'dosen')) = 0 and position('198001012005011001' in sipintas.bm_data()::text) = 0, 'NIP tidak pernah dikirim ke browser');

-- ---------- 4. Katalog & tambah kelas ----------
select pg_temp.cek((select count(*) = 4 from jsonb_array_elements(sipintas.bm_katalog('S1', '2026-2'))), 'katalog S1: 4 MK dari SIPORTO');
select pg_temp.cek((select x ->> 'kode' = 'TKD226205' from jsonb_array_elements(sipintas.bm_katalog('MBR', '2026-2')) x), 'katalog MBR memakai MK jenjang S2');
select pg_temp.cek((select (x ->> 'tawar')::boolean and x -> 'pengampu' = '["TAD","HST"]'::jsonb from jsonb_array_elements(sipintas.bm_katalog('IUP', '2026-2')) x where x ->> 'kode' = 'TKGD262204'),
  'katalog menandai MK yang ditawarkan di SIPORTO beserta pengampunya');
select pg_temp.harus_gagal($$select sipintas.bm_katalog('S9', '2026-2')$$, 'program tidak dikenal');
select pg_temp.cek(sipintas.bm_tambah_kelas('2026-2', 'S1', 2, array[pg_temp.id('perataan'), pg_temp.id('prak'), pg_temp.id('hukum')], array['A','B']) = '{"ditambah":6,"dilewati":0,"isi":0}'::jsonb,
  'tambah 3 MK x kelas A, B = 6 kolom');
select pg_temp.cek(sipintas.bm_tambah_kelas('2026-2', 'S1', 2, array[pg_temp.id('perataan')], array['B','C']) = '{"ditambah":1,"dilewati":1,"isi":0}'::jsonb, 'kelas yang sudah ada dilewati');
select pg_temp.cek(sipintas.bm_tambah_kelas('2026-2', 'IUP', 2, array[pg_temp.id('perataan')], array['IUP'], true) = '{"ditambah":1,"dilewati":0,"isi":2}'::jsonb, 'isi awal dari pengampu SIPORTO');
select pg_temp.cek((sipintas.bm_tambah_kelas('2026-2', 'S2', null, array[pg_temp.id('komputasi')], array['A']) ->> 'ditambah') = '1', 'lembar S2 tanpa semester kurikulum');
select pg_temp.harus_gagal($$select sipintas.bm_tambah_kelas('2026-2', 'S2', 2, array[pg_temp.id('komputasi')], array['A'])$$, 'S2 dengan semester kurikulum');
select pg_temp.harus_gagal($$select sipintas.bm_tambah_kelas('2026-2', 'S1', null, array[pg_temp.id('perataan')], array['A'])$$, 'S1 tanpa semester kurikulum');
select pg_temp.harus_gagal($$select sipintas.bm_tambah_kelas('2026-2', 'S1', 2, array[pg_temp.id('komputasi')], array['A'])$$, 'MK S2 di lembar S1');
select pg_temp.harus_gagal($$select sipintas.bm_tambah_kelas('2026-2', 'S1', 2, array[pg_temp.id('hukum')], array['a b'])$$, 'label kelas tidak valid');
select pg_temp.harus_gagal($$select sipintas.bm_tambah_kelas('2026-2', 'S1', 2, '{}', array['A'])$$, 'tanpa MK');
select pg_temp.harus_gagal($$select sipintas.bm_tambah_kelas('2030-1', 'S1', 1, array[pg_temp.id('hukum')], array['A'])$$, 'semester belum dibuat', 'P0002');
insert into id select x ->> 'kode' || ':' || (x ->> 'program') || ':' || (x ->> 'kelas'), (x ->> 'id')::uuid from jsonb_array_elements(sipintas.bm_data('2026-2') -> 'kelas') x;
select pg_temp.cek((select x ->> 'nama' = 'Hitung Perataan' and (x ->> 'sks')::int = 3 and x ->> 'sifat' = 'W' and x -> 'sks_khusus' = 'null'::jsonb
  from jsonb_array_elements(sipintas.bm_data('2026-2') -> 'kelas') x where x ->> 'id' = pg_temp.id('TKGD262204:S1:A')::text), 'nama, SKS, sifat dibaca langsung dari SIPORTO');

-- ---------- 5. Isi matriks & rumus ----------
create or replace function pg_temp.isi(variadic a text[]) returns int language sql as $$   -- a = kelas, dosen, isian, kelas, dosen, isian, ...
  select sipintas.bm_simpan_isi('2026-2', (select jsonb_agg(jsonb_build_object('k', pg_temp.id(a[i]), 'o', pg_temp.id(a[i + 1]), 'v', a[i + 2])) from generate_series(1, cardinality(a), 3) i))
$$;
grant execute on function pg_temp.isi(text[]) to authenticated;
select pg_temp.cek(pg_temp.isi('TKGD262204:S1:A','tad','1', 'TKGD262204:S1:A','hst','1', 'TKGD262204:S1:A','clv','1') = 3, 'simpan 3 sel sekaligus');
select pg_temp.cek(pg_temp.beban('2026-2', 'calvin.wijaya@mail.ugm.ac.id') = 1, 'rumus: 1 kelas x 1 x 3 SKS / 3 pengampu = 1 SKS');
select pg_temp.isi('TKGD262207:S1:A','hst','4/14', 'TKGD262207:S1:A','clv','10/14');
select pg_temp.cek(pg_temp.beban('2026-2', 'calvin.wijaya@mail.ugm.ac.id') = round(1 + 10.0/14, 6), 'pecahan pertemuan: 10/14 x 1 SKS / 1 = 0,714 SKS');
select pg_temp.isi('TKD226205:S2:A','cpt','20/14', 'TKD226205:S2:A','dyn','8 / 14');
select pg_temp.cek(pg_temp.beban('2026-2', 'cecep.pratama@ugm.ac.id') = round(20.0/14, 6) and pg_temp.beban('2026-2', 'diyono@ugm.ac.id') = round(8.0/14, 6), '20/14 + 8/14 = 2 pengampu: beban 1,429 + 0,571 = 2 SKS (spasi dirapikan)');
select pg_temp.isi('TKGD262208:S1:A','luar','1');   -- id("luar") = null -> dosen luar
select pg_temp.isi('TKGD262208:S1:A','dyn','1');
select pg_temp.cek(pg_temp.beban('2026-2', 'diyono@ugm.ac.id') = round(8.0/14 + 1, 6), 'dosen luar ikut dihitung sebagai pengampu: 2 SKS / 2 = 1 SKS');
select pg_temp.isi('TKGD262208:S1:A','purna','0,5');
select pg_temp.cek((select i ->> 2 = '0.5' from jsonb_array_elements(sipintas.bm_data() -> 'isi') i where i ->> 1 = pg_temp.id('purna')::text), 'desimal koma disimpan sebagai 0.5; purna tugas bisa diisi');
select pg_temp.isi('TKGD262208:S1:A','purna','');
select pg_temp.cek(not exists (select 1 from jsonb_array_elements(sipintas.bm_data() -> 'isi') i where i ->> 1 = pg_temp.id('purna')::text), 'isian kosong menghapus sel');
select pg_temp.isi('TKGD262208:S1:B','dyn','0');
select pg_temp.cek((select count(*) = 1 from jsonb_array_elements(sipintas.bm_data() -> 'isi') i where i ->> 1 = pg_temp.id('dyn')::text and i ->> 0 = any (array[pg_temp.id('TKGD262208:S1:A')::text, pg_temp.id('TKGD262208:S1:B')::text])), 'isian 0 dianggap kosong');
select pg_temp.harus_gagal($$select pg_temp.isi('TKGD262204:S1:B','tad',$$ || quote_literal(v) || ')', 'isian "' || v || '" ditolak', '22023') from unnest(array['satu','1/0','-1','1/2/3','21','1e3']) v;
select pg_temp.harus_gagal($$select pg_temp.isi('TKGD262204:S1:B','tad','1', 'TKGD262204:S1:B','hst','x')$$, 'satu sel salah', '22023');
select pg_temp.cek(not exists (select 1 from jsonb_array_elements(sipintas.bm_data() -> 'isi') i where i ->> 0 = pg_temp.id('TKGD262204:S1:B')::text), 'satu sel salah membatalkan semua sel yang dikirim bersamanya');
select pg_temp.harus_gagal($$select sipintas.bm_simpan_isi('2026-2', jsonb_build_array(jsonb_build_object('k', pg_temp.id('TKGD262204:S1:A'), 'o', gen_random_uuid(), 'v', '1')))$$, 'orang yang bukan dosen', '22023');
select pg_temp.harus_gagal($$select sipintas.bm_simpan_isi('2026-2', '[]')$$, 'tanpa perubahan');
select pg_temp.cek((select bool_and(abs(t.jml - t.sks) < 0.000001) from (
  select k.id, k.jumlah_kelas * coalesce(k.sks_khusus, m.sks) as sks, (select sum(k.jumlah_kelas * j.nilai * coalesce(k.sks_khusus, m.sks) / q.p) from
    (select i.nilai from jsonb_array_elements(sipintas.bm_data() -> 'isi') a, lateral (select split_part(a ->> 2, '/', 1)::numeric / coalesce(nullif(split_part(a ->> 2, '/', 2), '')::numeric, 1) nilai) i where a ->> 0 = k.id::text) j) + k.jumlah_kelas * coalesce(k.luar_nilai, 0) * coalesce(k.sks_khusus, m.sks) / q.p as jml
  from (select (x ->> 'id')::uuid id, (x ->> 'n')::int jumlah_kelas, (x ->> 'sks_khusus')::numeric sks_khusus, (x ->> 'sks')::numeric mk_sks, (x ->> 'luar')::numeric luar_nilai from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x) k,
       lateral (select k.mk_sks as sks) m,
       lateral (select coalesce(k.luar_nilai, 0) + coalesce(sum(split_part(a ->> 2, '/', 1)::numeric / coalesce(nullif(split_part(a ->> 2, '/', 2), '')::numeric, 1)), 0) p from jsonb_array_elements(sipintas.bm_data() -> 'isi') a where a ->> 0 = k.id::text) q
  where q.p > 0) t), 'jumlah beban semua pengampu tiap kelas = jumlah kelas x SKS');

-- ---------- 6. Ubah kolom ----------
select sipintas.bm_ubah_kelas(pg_temp.id('TKGD262204:S1:A'), '{"sks":"4"}');
select pg_temp.cek((select count(*) = 3 from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x where x ->> 'kode' = 'TKGD262204' and x ->> 'program' = 'S1' and (x ->> 'sks_khusus')::numeric = 4)
  and (select x -> 'sks_khusus' = 'null'::jsonb from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x where x ->> 'program' = 'IUP'), 'SKS khusus berlaku untuk semua kelas MK di lembar itu, tidak ke lembar IUP');
select sipintas.bm_tambah_kelas('2026-2', 'S1', 2, array[pg_temp.id('perataan')], array['D']);
select pg_temp.cek((select (x ->> 'sks_khusus')::numeric = 4 from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x where x ->> 'kelas' = 'D'), 'kelas tambahan ikut memakai SKS khusus');
select sipintas.bm_ubah_kelas(pg_temp.id('TKGD262204:S1:A'), '{"sks":"3"}');
select pg_temp.cek((select bool_and(x -> 'sks_khusus' = 'null'::jsonb) from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x where x ->> 'kode' = 'TKGD262204'), 'SKS sama dengan SIPORTO -> kembali mengikuti SIPORTO');
select sipintas.bm_ubah_kelas(pg_temp.id('TKGD262208:S1:A'), '{"n":"2","luar":"2","luar_dari":"Fakultas Hukum","catatan":"minta 2 orang","sifat":"p"}');
select pg_temp.cek((select (x ->> 'n')::int = 2 and x ->> 'luar' = '2' and x ->> 'luar_dari' = 'Fakultas Hukum' and x ->> 'catatan' = 'minta 2 orang' and x ->> 'sifat_khusus' = 'P'
  from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x where x ->> 'id' = pg_temp.id('TKGD262208:S1:A')::text), 'jumlah kelas, dosen luar + asalnya, catatan, sifat tersimpan');
select pg_temp.cek(pg_temp.beban('2026-2', 'diyono@ugm.ac.id') = round(8.0/14 + 2 * 1 * 2 / 3.0, 6), 'jumlah kelas 2, 3 pengampu: 2 x 1 x 2 SKS / 3 = 1,333 SKS');
select pg_temp.harus_gagal($$select sipintas.bm_ubah_kelas(pg_temp.id('TKGD262208:S1:A'), $$ || quote_literal(v) || ')', 'ubah kolom ditolak: ' || v)
  from unnest(array['{"n":"0"}','{"n":"21"}','{"sks":"30"}','{"sks":"dua"}','{"sifat":"X"}','{"kelas":"B"}','{"kelas":""}','{"luar":"banyak"}']) v;
select sipintas.bm_ubah_kelas(pg_temp.id('TKGD262208:S1:B'), '{"kelas":"c"}');
select pg_temp.cek((select x ->> 'kelas' = 'C' from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x where x ->> 'id' = pg_temp.id('TKGD262208:S1:B')::text), 'ganti label kelas B -> C');
select sipintas.bm_urutkan('2026-2', array[pg_temp.id('TKGD262208:S1:A'), pg_temp.id('TKGD262204:S1:A')]);
select pg_temp.cek((select (sipintas.bm_data() -> 'kelas') is not null and min((x ->> 'urutan')::int) filter (where x ->> 'id' = pg_temp.id('TKGD262208:S1:A')::text) = 1
  and min((x ->> 'urutan')::int) filter (where x ->> 'id' = pg_temp.id('TKGD262204:S1:A')::text) = 2 from jsonb_array_elements(sipintas.bm_data() -> 'kelas') x), 'susun ulang kolom');

-- ---------- 7. Salin semester ----------
select pg_temp.cek((select (r ->> 'kelas')::int = (select count(*) from jsonb_array_elements(sipintas.bm_data('2026-2') -> 'kelas')) and (r ->> 'isi')::int = (select count(*) from jsonb_array_elements(sipintas.bm_data('2026-2') -> 'isi'))
  from (select sipintas.bm_buat_semester('2027-2', '2026-2') r) x), 'salin Genap 2026/2027 ke Genap 2027/2028: semua kolom dan isian');
select pg_temp.cek(pg_temp.beban('2027-2', 'diyono@ugm.ac.id') = pg_temp.beban('2026-2', 'diyono@ugm.ac.id'), 'beban hasil salinan sama');
select pg_temp.cek((select x ->> 'luar_dari' = 'Fakultas Hukum' and (x ->> 'n')::int = 2 from jsonb_array_elements(sipintas.bm_data('2027-2') -> 'kelas') x where x ->> 'kode' = 'TKGD262208' and x ->> 'kelas' = 'A'), 'salinan membawa jumlah kelas & dosen luar');
select pg_temp.cek((select (r ->> 'kelas')::int > 0 and r ->> 'isi' = '0' from (select sipintas.bm_buat_semester('2028-2', '2026-2', false) r) x), 'salin susunan MK saja');
select pg_temp.cek((select count(*) > 0 and bool_and(x -> 'luar' = 'null'::jsonb) from jsonb_array_elements(sipintas.bm_data('2028-2') -> 'kelas') x)
  and sipintas.bm_data('2028-2') -> 'isi' = '[]'::jsonb, 'salinan susunan MK tidak membawa isian dosen maupun dosen luar');
select pg_temp.harus_gagal($$select sipintas.bm_simpan_isi('2027-2', jsonb_build_array(jsonb_build_object('k', pg_temp.id('TKGD262204:S1:A'), 'o', pg_temp.id('tad'), 'v', '1')))$$, 'kolom milik semester lain', 'P0002');
select pg_temp.cek((select sipintas.bm_data('2026-2') ->> 'semester' = '2026-2' and sipintas.bm_data('1999-1') ->> 'semester' = '2028-2'), 'semester yang diminta dipakai; yang tidak ada -> terbaru');

-- ---------- 8. Kunci ----------
select sipintas.bm_atur_semester('2026-2', '{"sks_normal":"6","catatan":"  Rapat 5 Jan  "}');
select pg_temp.cek((select (x ->> 'sks_normal')::numeric = 6 and x ->> 'catatan' = 'Rapat 5 Jan' from jsonb_array_elements(sipintas.bm_data() -> 'daftar') x where x ->> 'kode' = '2026-2'), 'beban normal & catatan semester');
select pg_temp.harus_gagal($$select sipintas.bm_atur_semester('2026-2', '{"sks_normal":"99"}')$$, 'beban normal di luar 0-24');
select sipintas.bm_atur_semester('2026-2', '{"dikunci":true}');
select pg_temp.harus_gagal(q, 'terkunci: ' || substr(q, 8, 30), '55000') from unnest(array[
  $q$select pg_temp.isi('TKGD262204:S1:A','tad','')$q$, $q$select sipintas.bm_ubah_kelas(pg_temp.id('TKGD262204:S1:A'), '{"n":"2"}')$q$,
  $q$select sipintas.bm_hapus_kelas(pg_temp.id('TKGD262204:S1:A'))$q$, $q$select sipintas.bm_tambah_kelas('2026-2','S1',2,array[pg_temp.id('hukum')],array['Z'])$q$,
  $q$select sipintas.bm_urutkan('2026-2', array[pg_temp.id('TKGD262204:S1:A')])$q$, $q$select sipintas.bm_atur_semester('2026-2', '{"catatan":"x"}')$q$, $q$select sipintas.bm_hapus_semester('2026-2')$q$]) q;
select sipintas.bm_atur_semester('2026-2', '{"dikunci":false}');
select pg_temp.cek(pg_temp.isi('TKGD262204:S1:B','tad','1') = 1, 'setelah dibuka kuncinya bisa diubah lagi');

-- ---------- 9. Dosen nonaktif dengan isian, SIPORTO hapus MK, hapus ----------
select pg_temp.isi('TKGD262204:S1:B','keluar','1');
select pg_temp.cek((select count(*) = 1 from jsonb_array_elements(sipintas.bm_data('2026-2') -> 'dosen') x where x ->> 'status' = 'Nonaktif'), 'dosen nonaktif tetap tampil bila punya isian di tahun itu');
select sipintas.bm_tambah_kelas('2026-2', 'S1', 2, array[pg_temp.id('bekas')], array['A']);
select pg_temp.cek(siporto.hapus_mk(pg_temp.id('bekas')) = 'nonaktif', 'SIPORTO: MK yang dipakai matriks dinonaktifkan, bukan dihapus');
select pg_temp.cek((select not (x ->> 'mk_aktif')::boolean from jsonb_array_elements(sipintas.bm_data('2026-2') -> 'kelas') x where x ->> 'kode' = 'TKGD262299'), 'MK nonaktif ditandai di data matriks');
select pg_temp.cek((select count(*) = 3 from jsonb_array_elements(sipintas.bm_katalog('S1', '2026-2'))), 'MK nonaktif tidak ditawarkan lagi di katalog');
select sipintas.bm_hapus_kelas((select (x ->> 'id')::uuid from jsonb_array_elements(sipintas.bm_data('2026-2') -> 'kelas') x where x ->> 'kode' = 'TKGD262299'));
select pg_temp.cek(siporto.hapus_mk(pg_temp.id('bekas')) = 'dihapus', 'setelah tidak dipakai, MK bisa dihapus dari SIPORTO');
select pg_temp.harus_gagal($$select sipintas.bm_hapus_kelas(gen_random_uuid())$$, 'hapus kolom yang tidak ada', 'P0002');
select sipintas.bm_hapus_semester('2028-2');
select pg_temp.cek((select count(*) = 2 from jsonb_array_elements(sipintas.bm_data() -> 'daftar')), 'hapus semester');

-- ---------- 10. Pilihan dosen SIPINTAS & audit ----------
reset role;
select pg_temp.cek((select count(*) = 0 from sipintas.v_dosen where nama = 'Purna Satu') and (select count(*) = 7 from sipintas.v_dosen), 'purna tugas tanpa email tidak muncul di pilihan pembimbing/penguji SIPINTAS; dosen lain tetap');
select pg_temp.cek((select 'security_invoker=true' = any (reloptions) from pg_class where oid = 'sipintas.v_dosen'::regclass), 'v_dosen tetap memakai RLS pemanggil');
select pg_temp.cek((select count(*) > 0 and bool_and(aktor_email is not null) from core.audit_log where skema = 'sipintas' and tabel = 'bm_isi' and aksi = 'INSERT'), 'perubahan sel tercatat di audit beserta pelakunya');
select pg_temp.cek((select count(*) > 0 from core.audit_log where tabel = 'bm_semester' and aksi = 'UPDATE' and data_baru ->> 'dikunci' = 'true'), 'penguncian semester tercatat di audit');
\o
\echo LULUS
