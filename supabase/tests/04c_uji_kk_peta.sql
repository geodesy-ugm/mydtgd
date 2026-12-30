-- =====================================================================
-- Uji Peta Lokasi KK untuk seluruh dosen: sipintas.kk_peta (migrasi 20261227000100_kk_peta_dosen.sql).
-- Dijalankan oleh tests/uji_kk_db.sh, atau langsung di DB "t" lengkap (db_semua.sh):
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/04c_uji_kk_peta.sql
-- Data uji (periode 2026/2027 & 2027/2028, set lokasi, akun fiktif) dibuat di dalam transaksi lalu di-rollback.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, true) $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
create or replace function pg_temp.harus_gagal(sql text, kode text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql;
  exception when others then
    if sqlstate <> kode then raise exception 'GAGAL: % ditolak dengan % (%), seharusnya %', pesan, sqlstate, sqlerrm, kode; end if;
    raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return;
  end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
-- poligon persegi kecil di sekitar Yogyakarta
create or replace function pg_temp.kotak(x numeric, y numeric) returns jsonb language sql as $$
  select jsonb_build_object('type', 'Polygon', 'coordinates', jsonb_build_array(jsonb_build_array(
    jsonb_build_array(x, y), jsonb_build_array(x + 0.0015, y), jsonb_build_array(x + 0.0015, y + 0.0015), jsonb_build_array(x, y + 0.0015), jsonb_build_array(x, y)))) $$;

-- ---------- data uji (sebagai postgres) ----------
insert into core.orang (email, nama) values ('uji.tamu@contoh.ac.id', 'Uji Tamu'), ('uji.mhs@mail.ugm.ac.id', 'Uji Mahasiswa'),
  ('uji.dosen.cabut@ugm.ac.id', 'Uji Dosen Dicabut'), ('uji.dosen.nonaktif@ugm.ac.id', 'Uji Dosen Nonaktif'), ('uji.dosen.belajar@ugm.ac.id', 'Uji Dosen Tugas Belajar');
insert into core.tamu (orang_id, instansi, berlaku_sampai) select id, 'Kampus Lain', current_date + 30 from core.orang where email = 'uji.tamu@contoh.ac.id';
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select id, '23/999901/TK/99901', 2023, 'S1' from core.orang where email = 'uji.mhs@mail.ugm.ac.id';
insert into core.dosen (orang_id, status) select id, case when email like '%belajar%' then 'Tugas Belajar' else 'Aktif' end from core.orang where email like 'uji.dosen.%';
insert into core.akses (orang_id, aplikasi_id, level) select id, 'sipintas', 'cabut' from core.orang where email = 'uji.dosen.cabut@ugm.ac.id';
update core.orang set aktif = false where email = 'uji.dosen.nonaktif@ugm.ac.id';

select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_buat_periode('2026/2027', 'Kemah Kerja 2026/2027') as per \gset
select sipintas.kk_buat_periode('2027/2028', 'Kemah Kerja 2027/2028') as per2 \gset
insert into sipintas.kk_kelompok (periode_id, no, lokasi) values (:'per', 1, 'B'), (:'per', 2, 'A'), (:'per', 3, null), (:'per', 4, 'AA'), (:'per', 5, 'Z');
insert into sipintas.kk_kelompok (periode_id, no, lokasi) values (:'per2', 9, 'A');
-- set lokasi: urutan di file sengaja acak; luas m2
select sipintas.kk_simpan_lokasi_set('Uji Peta', jsonb_build_array(
         jsonb_build_object('fid', 26, 'kode', 'AA', 'luas', 41000,    'geom', pg_temp.kotak(110.300, -7.800)),
         jsonb_build_object('fid', 1,  'kode', 'B',  'luas', 28900.5,  'geom', pg_temp.kotak(110.302, -7.800)),
         jsonb_build_object('fid', 0,  'kode', 'A',  'luas', 30000,    'geom', pg_temp.kotak(110.304, -7.800)),
         jsonb_build_object('fid', 2,  'kode', 'C',  'luas', null,     'geom', pg_temp.kotak(110.306, -7.800))),
         'uji.geojson', 'EPSG:4326', :'per') ->> 'set_id' as set_id \gset
select sipintas.kk_pakai_lokasi_set(:'per2', :'set_id') is not null as x \gset
select pg_temp.cek((select count(*) from sipintas.kk_kelompok where periode_id = :'per' and lokasi_id is not null) = 3,
   'persiapan: 3 dari 5 kelompok terhubung ke poligon (A, B, AA)');

-- dosen aktif yang tidak menilai kelompok KK mana pun, dan dosen yang menilai (periode 2025/2026)
select o.email as dosen_lepas from core.dosen d join core.orang o on o.id = d.orang_id
 where d.status in ('Aktif', '') and o.aktif and o.email not like 'uji.%'
   and not exists (select 1 from sipintas.kk_penilaian p where p.penilai_id = d.orang_id)
   and not exists (select 1 from core.akses a where a.orang_id = d.orang_id)
 order by o.email limit 1 \gset
select o.email as dosen_nilai from core.dosen d join core.orang o on o.id = d.orang_id
 where d.status in ('Aktif', '') and exists (select 1 from sipintas.kk_penilaian p where p.penilai_id = d.orang_id)
   and not exists (select 1 from core.akses a where a.orang_id = d.orang_id)
 order by o.email limit 1 \gset
select o.email as tendik_biasa from core.tendik t join core.orang o on o.id = t.orang_id
 where t.status in ('Aktif', '') and not exists (select 1 from core.akses a where a.orang_id = t.orang_id)
   and not exists (select 1 from core.dosen d where d.orang_id = t.orang_id)
 order by o.email limit 1 \gset
select o.email as superadmin from core.akses a join core.orang o on o.id = a.orang_id where a.level = 'superadmin' order by o.email limit 1 \gset
select pg_temp.cek(:'dosen_lepas' <> '' and :'dosen_nilai' <> '' and :'tendik_biasa' <> '' and :'superadmin' <> '', 'persiapan: akun uji per peran tersedia');
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;
-- ---------- 1. Dosen tanpa tugas KK: melihat seluruh lokasi + nomor kelompok ----------
select pg_temp.sebagai(:'dosen_lepas');
select sipintas.kk_peta(:'per') as p \gset
select pg_temp.cek((select string_agg(l ->> 'kode', ',' order by i) from jsonb_array_elements(:'p'::jsonb -> 'lokasi') with ordinality t(l, i)) = 'A,B,C,AA',
   'dosen tanpa tugas KK: semua lokasi, urut A, B, C, AA (bukan urutan file)');
select pg_temp.cek((select string_agg(concat_ws(':', l ->> 'kode', l ->> 'fid', coalesce(l -> 'kelompok' ->> 'no', '-')), ' ' order by i)
                    from jsonb_array_elements(:'p'::jsonb -> 'lokasi') with ordinality t(l, i)) = 'A:0:2 B:1:1 C:2:- AA:26:4',
   'id lokasi (atribut file) dan nomor kelompok benar; lokasi C belum ditempati');
select pg_temp.cek((:'p'::jsonb -> 'lokasi' -> 0 ->> 'luas')::numeric = 30000 and (:'p'::jsonb -> 'lokasi' -> 1 ->> 'luas')::numeric = 28900.5
               and :'p'::jsonb -> 'lokasi' -> 2 -> 'luas' = 'null'::jsonb and :'p'::jsonb -> 'lokasi' -> 2 -> 'kelompok' = 'null'::jsonb,
   'luas dalam m2; luas/kelompok kosong tetap null');
select pg_temp.cek((select bool_and(l -> 'geom' ->> 'type' = 'Polygon' and jsonb_array_length(l -> 'geom' -> 'coordinates' -> 0) = 5) from jsonb_array_elements(:'p'::jsonb -> 'lokasi') l),
   'geometri GeoJSON ikut terkirim');
select pg_temp.cek(:'p'::jsonb -> 'tanpa_lokasi' = '[3, 5]'::jsonb, 'kelompok yang lokasinya belum ditetapkan: 3 dan 5');

-- ---------- 2. Data yang keluar dibatasi: nomor kelompok saja ----------
select pg_temp.cek((select string_agg(distinct k, ',' order by k) from jsonb_array_elements(:'p'::jsonb -> 'lokasi') l, jsonb_object_keys(l) k) = 'fid,geom,id,kelompok,kode,luas'
               and (select string_agg(distinct k, ',' order by k) from jsonb_array_elements(:'p'::jsonb -> 'lokasi') l, jsonb_object_keys(l -> 'kelompok') k
                    where jsonb_typeof(l -> 'kelompok') = 'object') = 'id,no,progres'
               and (select string_agg(k, ',' order by k) from jsonb_object_keys(:'p'::jsonb) k) = 'lokasi,tanpa_lokasi',
   'isi respons hanya id, lokasi, luas, geometri, nomor kelompok, dan persen progres (tanpa nama/NIM/penilai/nilai)');
select pg_temp.cek((select bool_and(l -> 'kelompok' -> 'progres' = '{"s1":null,"s2":null,"s3":null,"uji":false}'::jsonb) from jsonb_array_elements(:'p'::jsonb -> 'lokasi') l where jsonb_typeof(l -> 'kelompok') = 'object'),
   'kelompok tanpa catatan Monitoring Progress: persen Shift 1-3 kosong');
select pg_temp.cek((select count(*) from sipintas.kk_kelompok) = 0 and (select count(*) from sipintas.v_kk_anggota) = 0 and (select count(*) from sipintas.kk_nilai) = 0,
   'RLS tidak dilonggarkan: dosen tanpa tugas tetap tidak bisa membaca kelompok, anggota, dan nilai secara langsung');

-- ---------- 3. Periode ----------
select sipintas.kk_peta(:'per2') as p2 \gset
select pg_temp.cek((select string_agg(concat_ws(':', l ->> 'kode', coalesce(l -> 'kelompok' ->> 'no', '-')), ' ' order by i)
                    from jsonb_array_elements(:'p2'::jsonb -> 'lokasi') with ordinality t(l, i)) = 'A:9 B:- C:- AA:-' and :'p2'::jsonb -> 'tanpa_lokasi' = '[]'::jsonb,
   'set yang sama dipakai dua periode: kelompok periode lain tidak tercampur');
select sipintas.kk_peta((select id from sipintas.kk_periode where kode = '2025/2026')) as p0 \gset
select pg_temp.cek(:'p0'::jsonb -> 'lokasi' = '[]'::jsonb and jsonb_array_length(:'p0'::jsonb -> 'tanpa_lokasi') = 30, 'periode tanpa set lokasi: daftar lokasi kosong, bukan galat');
select pg_temp.harus_gagal($$select sipintas.kk_peta('00000000-0000-0000-0000-000000000000')$$, 'P0002', 'periode yang tidak ada');
select pg_temp.harus_gagal($$select sipintas.kk_peta(null)$$, 'P0002', 'periode kosong');

-- ---------- 4. Peran yang boleh ----------
select pg_temp.sebagai(:'dosen_nilai');
select pg_temp.cek(jsonb_array_length(sipintas.kk_peta(:'per') -> 'lokasi') = 4, 'dosen penilai KK melihat semua lokasi, bukan hanya kelompoknya');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.kk_peta(:'per') -> 'lokasi') = 4, 'pemantau KK');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.kk_peta(:'per') -> 'lokasi') = 4, 'admin KK (tendik)');
select pg_temp.sebagai(:'superadmin');
select pg_temp.cek(jsonb_array_length(sipintas.kk_peta(:'per') -> 'lokasi') = 4, 'superadmin');
select pg_temp.sebagai('madeandi@ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.kk_peta(:'per') -> 'lokasi') = 4, 'dosen dengan peran di modul lain (pemantau tesis)');

-- ---------- 5. Peran yang ditolak ----------
create or replace function pg_temp.tolak(e text, per uuid, pesan text) returns void language plpgsql as $$
begin
  perform pg_temp.sebagai(e);
  perform pg_temp.harus_gagal(format('select sipintas.kk_peta(%L)', per), '42501', pesan);
end $$;
select pg_temp.tolak('uji.mhs@mail.ugm.ac.id', :'per', 'mahasiswa');
select pg_temp.tolak('uji.tamu@contoh.ac.id', :'per', 'penguji tamu (eksternal)');
select pg_temp.tolak(:'tendik_biasa', :'per', 'tendik tanpa peran KK');
select pg_temp.tolak('helmy@ugm.ac.id', :'per', 'admin skripsi (tendik, bukan pengelola KK)');
select pg_temp.tolak('uji.dosen.cabut@ugm.ac.id', :'per', 'dosen yang akses SIPINTAS-nya dicabut');
select pg_temp.tolak('uji.dosen.nonaktif@ugm.ac.id', :'per', 'dosen dengan akun nonaktif');
select pg_temp.tolak('uji.dosen.belajar@ugm.ac.id', :'per', 'dosen berstatus Tugas Belajar (belum punya akses SIPINTAS)');
select pg_temp.tolak('orang.luar@gmail.com', :'per', 'akun Google yang tidak terdaftar');
select set_config('request.jwt.claims', '{}', true) \g /dev/null
select pg_temp.harus_gagal(format('select sipintas.kk_peta(%L)', :'per'), '42501', 'tanpa email di token');
set local role anon;
select pg_temp.harus_gagal(format('select sipintas.kk_peta(%L)', :'per'), '42501', 'anon (belum login)');
-- persen ringkas Shift 1-3 dari Monitoring Progress (diuji lengkap di 04d) ikut terkirim
reset role;
insert into sipintas.kk_kerangka (kelompok_id, tanggal, titik_poligon, titik_cabang, kkh_poligon, kkh_cabang, kkv_poligon)
  select id, current_date, 10, 0, 10, 0, 5 from sipintas.kk_kelompok where periode_id = :'per' and no = 2;
insert into sipintas.kk_detil (kelompok_id, tanggal, titik, persen) select id, current_date, 200, 60 from sipintas.kk_kelompok where periode_id = :'per' and no = 2;
insert into sipintas.kk_plot (kelompok_id, tanggal, titik) select id, current_date, 50 from sipintas.kk_kelompok where periode_id = :'per' and no = 2;
set local role authenticated;
select pg_temp.sebagai(:'dosen_lepas');
select pg_temp.cek((select l -> 'kelompok' -> 'progres' = '{"s1":37.5,"s2":60,"s3":25,"uji":false}'::jsonb and l -> 'kelompok' ->> 'id' is not null
                    from jsonb_array_elements(sipintas.kk_peta(:'per') -> 'lokasi') l where l ->> 'kode' = 'A'), 'progres kelompok di peta: Shift 1 37,5% (titik terukur saja, belum ada hitungan), Shift 2 60%, Shift 3 25%');
reset role;

-- ---------- 6. Perbaikan: set lokasi diganti (unduh -> sunting di QGIS -> unggah lagi) -> kelompok tetap di lokasinya ----------
set local role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
-- set baru: B & AA & Z digeser/diganti luasnya, A tetap ada, C dihapus dari file, D baru
select sipintas.kk_simpan_lokasi_set('Uji Peta v2', jsonb_build_array(
         jsonb_build_object('fid', 0, 'kode', 'A',  'luas', 30100, 'geom', pg_temp.kotak(110.3041, -7.8001)),
         jsonb_build_object('fid', 1, 'kode', 'B',  'luas', 29000, 'geom', pg_temp.kotak(110.3021, -7.8001)),
         jsonb_build_object('fid', 3, 'kode', 'D',  'luas', 10000, 'geom', pg_temp.kotak(110.3081, -7.8001)),
         jsonb_build_object('fid', 26, 'kode', 'AA', 'luas', 41100, 'geom', pg_temp.kotak(110.3001, -7.8001))),
         'uji_v2.geojson', 'EPSG:4326', :'per') as r \gset
select :'r'::jsonb ->> 'set_id' as set2 \gset
select sipintas.kk_peta(:'per') as p \gset
select pg_temp.cek((:'r'::jsonb ->> 'dicocokkan')::int = 3
               and (select string_agg(concat_ws(':', l ->> 'kode', coalesce(l -> 'kelompok' ->> 'no', '-')), ' ' order by i)
                    from jsonb_array_elements(:'p'::jsonb -> 'lokasi') with ordinality t(l, i)) = 'A:2 B:1 D:- AA:4'
               and (:'p'::jsonb -> 'lokasi' -> 0 ->> 'luas')::numeric = 30100,
   'unggah ulang set berkode sama: 3 kelompok tetap di A, B, AA dengan poligon baru');
select pg_temp.cek((select string_agg(k.no || ':' || coalesce(k.lokasi, '-'), ' ' order by k.no) from sipintas.kk_kelompok k where k.periode_id = :'per')
                   = '1:B 2:A 3:- 4:AA 5:Z', 'teks kode lokasi kelompok ikut terjaga');
-- kode yang hilang di set baru dilepas; kembali ke set lama tetap menghubungkan yang masih punya kode
select sipintas.kk_atur_lokasi((select id from sipintas.kk_kelompok where periode_id = :'per' and no = 3),
       (select id from sipintas.kk_lokasi where set_id = :'set2' and kode = 'D')) is not null as x \gset
select sipintas.kk_pakai_lokasi_set(:'per', :'set_id') as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'dicocokkan')::int = 3
               and (select string_agg(k.no || ':' || coalesce(k.lokasi, '-') || ':' || (k.lokasi_id is not null), ' ' order by k.no)
                    from sipintas.kk_kelompok k where k.periode_id = :'per') = '1:B:true 2:A:true 3:-:false 4:AA:true 5:Z:false',
   'kembali ke set lama: A, B, AA terhubung; kelompok di D (tidak ada di set itu) dilepas');
select pg_temp.cek((select count(*) from sipintas.kk_kelompok k join sipintas.kk_lokasi l on l.id = k.lokasi_id
                    where k.periode_id = :'per' and l.set_id <> :'set_id') = 0, 'tidak ada kelompok yang masih menunjuk poligon set lain');
select sipintas.kk_pakai_lokasi_set(:'per', :'set_id') as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'dicocokkan')::int = 0 and (select count(*) from sipintas.kk_kelompok where periode_id = :'per' and lokasi_id is not null) = 3,
   'memakai set yang sama lagi tidak melepas kelompok');
select pg_temp.cek((select k.lokasi_id is not null and k.lokasi = 'A' from sipintas.kk_kelompok k where k.periode_id = :'per2'), 'periode lain yang memakai set lama tidak terpengaruh');
select sipintas.kk_pakai_lokasi_set(:'per', null) is not null as x \gset
select pg_temp.cek((select count(*) from sipintas.kk_kelompok where periode_id = :'per' and lokasi_id is not null) = 0
               and sipintas.kk_peta(:'per') -> 'lokasi' = '[]'::jsonb, 'tanpa set lokasi: semua tautan dilepas, peta kosong');
select pg_temp.harus_gagal(format('select sipintas.kk_pakai_lokasi_set(%L, %L)', :'per', '00000000-0000-0000-0000-000000000000'), 'P0002', 'set yang tidak ada');
select sipintas.kk_kunci_periode(:'per2', true) \g /dev/null
select pg_temp.harus_gagal(format('select sipintas.kk_pakai_lokasi_set(%L, %L)', :'per2', :'set2'), '55000', 'ganti set pada periode terkunci');
select pg_temp.cek(jsonb_array_length(sipintas.kk_peta(:'per2') -> 'lokasi') = 4, 'peta periode terkunci tetap bisa dilihat');
select pg_temp.sebagai(:'dosen_lepas');
select pg_temp.harus_gagal(format('select sipintas.kk_pakai_lokasi_set(%L, %L)', :'per', :'set_id'), '42501', 'dosen biasa mengganti set lokasi');
reset role;

rollback;
\echo 'SEMUA UJI PETA LOKASI KK LULUS'
