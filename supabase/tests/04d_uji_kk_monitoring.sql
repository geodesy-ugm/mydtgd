-- =====================================================================
-- Uji Monitoring Progress & presensi KK (migrasi 20261228000100_kk_monitoring.sql dan 20261228001000_kk_pergantian_shift.sql).
-- Dijalankan oleh tests/uji_kk_db.sh, atau langsung di DB "t" lengkap yang bersih (db_semua.sh):
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/04d_uji_kk_monitoring.sql
-- Data uji dibuat di dalam transaksi lalu di-rollback. Tanggal dihitung dari hari ini (h) karena server memakai now().
-- Angka Shift 1 KK 2025 (28 kelompok, tanpa nama/NIM) dipakai untuk mencocokkan rumus dengan spreadsheet lama.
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

-- ---------- data uji (sebagai postgres) ----------
select private.kk_hari_ini() as h \gset
insert into core.orang (email, nama) select 'uji.mon' || i || '@mail.ugm.ac.id', 'Uji Mon ' || i from generate_series(1, 9) i;
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
  select id, '23/9998' || lpad(right(nama, 1), 2, '0') || '/TK/9998' || right(nama, 1), 2023, 'S1' from core.orang where email like 'uji.mon%';
insert into core.orang (email, nama) values ('uji.tamu@contoh.ac.id', 'Uji Tamu'), ('uji.dosen.cabut@ugm.ac.id', 'Uji Dosen Dicabut'), ('uji.dosen.belajar@ugm.ac.id', 'Uji Dosen Tugas Belajar');
insert into core.tamu (orang_id, instansi, berlaku_sampai) select id, 'Kampus Lain', current_date + 30 from core.orang where email = 'uji.tamu@contoh.ac.id';
insert into core.dosen (orang_id, status) select id, case when email like '%belajar%' then 'Tugas Belajar' else 'Aktif' end from core.orang where email like 'uji.dosen.%';
insert into core.akses (orang_id, aplikasi_id, level) select id, 'sipintas', 'cabut' from core.orang where email = 'uji.dosen.cabut@ugm.ac.id';

select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_buat_periode('2026/2027', 'Kemah Kerja 2026/2027') as per \gset
select sipintas.kk_buat_periode('2027/2028', 'Kemah Kerja 2027/2028') as per2 \gset
insert into sipintas.kk_kelompok (periode_id, no) select :'per', i from generate_series(1, 5) i;
insert into sipintas.kk_kelompok (periode_id, no) select :'per2', i from generate_series(1, 28) i;
-- kelompok 1: mhs 1-3, kelompok 2: 4-5, kelompok 3: 6-7, kelompok 4: 8 (aktif) dan 9 (mundur); kelompok 5 tanpa anggota
insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan, status)
  select k.id, o.id, :'per', right(o.nama, 1)::int, case right(o.nama, 1) when '9' then 'mundur' else 'aktif' end
    from core.orang o join sipintas.kk_kelompok k on k.periode_id = :'per'
     and k.no = case when right(o.nama, 1)::int <= 3 then 1 when right(o.nama, 1)::int <= 5 then 2 when right(o.nama, 1)::int <= 7 then 3 else 4 end
   where o.email like 'uji.mon%';
select id as k1 from sipintas.kk_kelompok where periode_id = :'per' and no = 1 \gset
select id as k2 from sipintas.kk_kelompok where periode_id = :'per' and no = 2 \gset
select id as k3 from sipintas.kk_kelompok where periode_id = :'per' and no = 3 \gset
select id as k4 from sipintas.kk_kelompok where periode_id = :'per' and no = 4 \gset
select id as k5 from sipintas.kk_kelompok where periode_id = :'per' and no = 5 \gset
select id as m1 from core.orang where email = 'uji.mon1@mail.ugm.ac.id' \gset
select id as m2 from core.orang where email = 'uji.mon2@mail.ugm.ac.id' \gset
select id as m6 from core.orang where email = 'uji.mon6@mail.ugm.ac.id' \gset
select id as m9 from core.orang where email = 'uji.mon9@mail.ugm.ac.id' \gset

-- enam dosen biasa (tanpa peran admin/pemantau): d1, d2 = Shift 1; d3, d4 = Shift 2; d5 = Shift 3; d6 tanpa tugas
create temp table ds as select row_number() over (order by o.email) as n, o.id, o.email, d.kode_dosen from core.dosen d join core.orang o on o.id = d.orang_id
  where d.status in ('Aktif', '') and o.aktif and o.email not like 'uji.%' and not exists (select 1 from core.akses a where a.orang_id = d.orang_id) order by o.email limit 6;
select max(email) filter (where n = 1) as d1, max(email) filter (where n = 2) as d2, max(email) filter (where n = 3) as d3,
       max(email) filter (where n = 4) as d4, max(email) filter (where n = 5) as d5, max(email) filter (where n = 6) as d6,
       max(kode_dosen) filter (where n = 1) as kd1 from ds \gset
insert into sipintas.kk_penilaian (kelompok_id, komponen_id, penilai_id)
  select k.id, km.id, (select id from ds where n = t.dosen)
    from (values ('shift1', 1, 1), ('shift1', 2, 1), ('shift1', 3, 2), ('shift1', 4, 2),
                 ('shift2', 1, 3), ('shift2', 3, 3), ('shift2', 2, 4), ('shift2', 4, 4),
                 ('shift3', 1, 5), ('shift3', 2, 5), ('shift3', 3, 5), ('shift3', 4, 1)) t(kode, no, dosen)
    join sipintas.kk_kelompok k on k.periode_id = :'per' and k.no = t.no
    join sipintas.kk_komponen km on km.periode_id = :'per' and km.kode = t.kode;
select o.email as superadmin from core.akses a join core.orang o on o.id = a.orang_id where a.level = 'superadmin' order by o.email limit 1 \gset
select o.email as tendik_biasa from core.tendik t join core.orang o on o.id = t.orang_id
 where t.status in ('Aktif', '') and not exists (select 1 from core.akses a where a.orang_id = t.orang_id)
   and not exists (select 1 from core.dosen d where d.orang_id = t.orang_id) order by o.email limit 1 \gset
select pg_temp.cek((select count(*) from ds) = 6 and :'superadmin' <> '' and :'tendik_biasa' <> '', 'persiapan: 6 dosen, superadmin, tendik');
grant execute on all functions in schema pg_temp to authenticated, anon;

-- bantu: jadwal relatif terhadap hari ini, simpan progres/presensi sebagai seseorang
create or replace function pg_temp.jadwal(h date, a int, b int, c int, d int, e int, f int) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('shift', 1, 'mulai', h + a, 'selesai', h + b), jsonb_build_object('shift', 2, 'mulai', h + c, 'selesai', h + d),
                           jsonb_build_object('shift', 3, 'mulai', h + e, 'selesai', h + f)) $$;
create or replace function pg_temp.isi(e text, k uuid, kerja text, t date, d jsonb) returns void language plpgsql as $$
begin perform pg_temp.sebagai(e); perform sipintas.kk_simpan_progres(k, kerja, t, d); end $$;
create or replace function pg_temp.tolak_isi(e text, k uuid, kerja text, t date, d jsonb, kode text, pesan text) returns void language plpgsql as $$
begin perform pg_temp.sebagai(e); perform pg_temp.harus_gagal(format('select sipintas.kk_simpan_progres(%L, %L, %L, %L)', k, kerja, t, d), kode, pesan); end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;
-- ---------- 1. Jadwal shift ----------
select pg_temp.tolak_isi('sigitm@ugm.ac.id', :'k1', 'kerangka', :'h', '{"titik_poligon":9}', '55000', 'mengisi progres sebelum jadwal diatur (admin sekalipun)');
select pg_temp.sebagai(:'d1');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -6, -3, -2, 1, 2, 5)), '42501', 'dosen biasa mengatur jadwal');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -6, -3, -2, 1, 2, 5)), '42501', 'pemantau mengatur jadwal');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -6, -3, -6, 1, 2, 5)), '22023', 'Shift 2 mulai pada hari yang sama dengan Shift 1');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -6, -3, -2, 1, -4, 5)), '22023', 'Shift 3 mulai sebelum Shift 2');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -6, 1, -2, 1, 2, 5)), '22023', 'Shift 2 selesai pada hari yang sama dengan Shift 1');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -3, -6, -2, 1, 2, 5)), '22023', 'tanggal selesai sebelum mulai');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -400, -3, -2, 1, 2, 5)), '22023', 'shift lebih dari 31 hari (salah tahun)');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -6, -3, -2, 1, 2, 5) - 1), '22023', 'jadwal Shift 2 tidak diisi');
-- hari ini = hari ke-3 Shift 2; Shift 1: h-6..h-3, Shift 2: h-2..h+1, Shift 3: h+2..h+5
select pg_temp.cek((sipintas.kk_atur_jadwal(:'per', pg_temp.jadwal(:'h', -6, -3, -2, 1, 2, 5)) ->> 'disimpan')::boolean, 'admin KK mengatur jadwal tiga shift');
select pg_temp.sebagai(:'d6');
select pg_temp.cek((select string_agg(shift || ':' || (mulai - :'h'::date) || '..' || (selesai - :'h'::date), ' ' order by shift) from sipintas.kk_jadwal where periode_id = :'per')
                   = '1:-6..-3 2:-2..1 3:2..5', 'jadwal dapat dibaca dosen');
select pg_temp.harus_gagal(format('insert into sipintas.kk_jadwal (periode_id, shift, mulai, selesai) values (%L, 1, %L, %L)', :'per2', :'h', :'h'), '42501', 'dosen menulis jadwal langsung ke tabel');

-- ---------- 2. Hak mengisi progres: dosen yang bertugas pada tanggal itu ----------
select pg_temp.isi(:'d1', :'k1', 'kerangka', :'h'::date - 6, '{"titik_poligon":9,"titik_cabang":3,"kkh_poligon":4,"kkh_cabang":0}');
select pg_temp.isi(:'d1', :'k1', 'kerangka', :'h'::date - 5, '{"titik_poligon":9,"titik_cabang":3,"kkh_poligon":9,"kkh_cabang":2,"fs":-26.25,"fs_toleransi":30,"fl":49326,"kkv_poligon":9,"kkv_cabang":0,"dh_pergi":10,"dh_pulang":-8,"dh_toleransi":10.1,"catatan":"  KKV cabang menyusul  "}');
select pg_temp.sebagai(:'d6');
select sipintas.kk_monitoring_kelompok(:'k1') as d \gset
select pg_temp.cek((select string_agg((x ->> 'tanggal')::date - :'h'::date || ':' || (x ->> 'persen_kkh'), ' ' order by i) from jsonb_array_elements(:'d'::jsonb -> 'kerangka') with ordinality t(x, i))
                   = '-6:11.11 -5:91.67', 'dosen Shift 1 mengisi kelompoknya pada dua tanggal Shift 1; riwayat per tanggal tersimpan');
select pg_temp.cek(:'d'::jsonb -> 'kerangka' -> 1 ->> 'oleh' = :'kd1' and :'d'::jsonb -> 'kerangka' -> 1 ->> 'catatan' = 'KKV cabang menyusul'
               and (:'d'::jsonb -> 'kerangka' -> 1 ->> 'fs_ok')::boolean and (:'d'::jsonb -> 'kerangka' -> 1 ->> 'fl_ok')::boolean and (:'d'::jsonb -> 'kerangka' -> 1 ->> 'dh_ok')::boolean
               and (:'d'::jsonb -> 'kerangka' -> 1 ->> 'dh_selisih')::numeric = 2 and (:'d'::jsonb -> 'kerangka' -> 1 ->> 'persen_kkv')::numeric = 75,
   'pengisi (kode dosen), catatan, dan hitungan otomatis; fs negatif dibandingkan nilai mutlaknya');
select pg_temp.tolak_isi(:'d1', :'k3', 'kerangka', :'h'::date - 5, '{"titik_poligon":9}', '42501', 'dosen Shift 1 kelompok 1-2 mengisi kelompok 3 di Shift 1');
select pg_temp.tolak_isi(:'d1', :'k1', 'kerangka', :'h'::date - 1, '{"titik_poligon":9}', '42501', 'dosen Shift 1 mengisi kelompok bimbingannya pada tanggal Shift 2');
select pg_temp.tolak_isi(:'d1', :'k1', 'detil', :'h'::date - 1, '{"titik":100}', '42501', 'dosen Shift 1 mengisi progres detil pada tanggal Shift 2');
select pg_temp.tolak_isi(:'d1', :'k1', 'detil', :'h'::date - 4, '{"titik":100}', '42501', 'dosen Shift 1 mengisi pekerjaan Shift 2 pada tanggal Shift 1');
select pg_temp.isi(:'d3', :'k1', 'detil', :'h'::date - 2, '{"titik":176,"poligon":2}');
select pg_temp.isi(:'d3', :'k1', 'detil', :'h', '{"titik":420,"persen":35,"poligon":3}');
select pg_temp.isi(:'d3', :'k1', 'kerangka', :'h'::date - 1, '{"titik_poligon":9,"titik_cabang":3,"kkh_poligon":9,"kkh_cabang":3,"fs":-26.25,"fs_toleransi":30,"fl":49326,"kkv_poligon":9,"kkv_cabang":3,"dh_pergi":10,"dh_pulang":-8,"dh_toleransi":10.1}');
select pg_temp.sebagai(:'d6');
select pg_temp.cek((select jsonb_array_length(x -> 'detil') = 2 and jsonb_array_length(x -> 'kerangka') = 3 and (x -> 'kerangka' -> 2 ->> 'persen_kkv')::numeric = 100
                    from sipintas.kk_monitoring_kelompok(:'k1') x), 'dosen Shift 2 mengisi detil dan melanjutkan kerangka yang belum selesai pada tanggal Shift 2');
select pg_temp.sebagai(:'d6');
select pg_temp.cek((select k ->> 's2' = '35.00' and k -> 's3' = 'null'::jsonb and k -> 'plot' = 'null'::jsonb and k -> 'uji' = 'null'::jsonb from jsonb_array_elements(sipintas.kk_monitoring(:'per') -> 'kelompok') k where k ->> 'no' = '1'),
   'detil sudah ada tetapi plotting belum: persen Shift 3 kosong, bukan 100%');
select pg_temp.tolak_isi(:'d3', :'k1', 'plot', :'h', '{"titik":10}', '42501', 'dosen Shift 2 mengisi plotting (pekerjaan Shift 3)');
select pg_temp.tolak_isi(:'d3', :'k1', 'kerangka', :'h'::date - 4, '{"titik_poligon":9}', '42501', 'dosen Shift 2 mengubah catatan tanggal Shift 1');
select pg_temp.tolak_isi(:'d3', :'k2', 'detil', :'h', '{"titik":10}', '42501', 'dosen Shift 2 mengisi kelompok yang tidak ia bimbing');
select pg_temp.tolak_isi(:'d3', :'k5', 'detil', :'h', '{"titik":10}', '42501', 'kelompok tanpa dosen shift: dosen lain tidak bisa mengisi');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h'::date + 1, '{"titik":500}', '22023', 'tanggal yang belum berlangsung');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h'::date - 30, '{"titik":500}', '22023', 'tanggal di luar jadwal');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', null, '{"titik":500}', '22023', 'tanpa tanggal');
select pg_temp.tolak_isi(:'d3', '00000000-0000-0000-0000-000000000000', 'detil', :'h', '{"titik":500}', 'P0002', 'kelompok yang tidak ada');
select pg_temp.tolak_isi(:'d6', :'k1', 'detil', :'h', '{"titik":10}', '42501', 'dosen tanpa tugas KK');
select pg_temp.tolak_isi('herisutanta@ugm.ac.id', :'k1', 'detil', :'h', '{"titik":10}', '42501', 'pemantau KK (hanya melihat)');
select pg_temp.tolak_isi('uji.mon1@mail.ugm.ac.id', :'k1', 'detil', :'h', '{"titik":10}', '42501', 'mahasiswa anggota kelompok');
select pg_temp.tolak_isi('uji.tamu@contoh.ac.id', :'k1', 'detil', :'h', '{"titik":10}', '42501', 'penguji tamu');
select pg_temp.tolak_isi('uji.dosen.cabut@ugm.ac.id', :'k1', 'detil', :'h', '{"titik":10}', '42501', 'dosen yang aksesnya dicabut');
select pg_temp.tolak_isi(:'tendik_biasa', :'k1', 'detil', :'h', '{"titik":10}', '42501', 'tendik tanpa peran KK');
select pg_temp.isi('sigitm@ugm.ac.id', :'k5', 'plot', :'h'::date + 3, '{"titik":5}');
select pg_temp.isi(:'superadmin', :'k5', 'kerangka', :'h'::date - 6, '{"titik_poligon":4,"titik_cabang":0,"kkh_poligon":2}');
select pg_temp.sebagai(:'d6');
select pg_temp.cek((select x -> 'plot' -> 0 ->> 'titik' = '5' and (x -> 'kerangka' -> 0 ->> 'persen_kkh')::numeric = 25 and (x -> 'kerangka' -> 0 ->> 'persen_kkv')::numeric = 0
                    from sipintas.kk_monitoring_kelompok(:'k5') x), 'admin & superadmin mengisi kelompok mana pun pada tanggal mana pun; tanpa titik cabang = separuh persen titik poligon');

-- ---------- 3. Pemeriksaan isian ----------
select pg_temp.tolak_isi(:'d3', :'k3', 'kerangka', :'h', '{"titik_cabang":3}', '22023', 'jumlah titik poligon kosong');
select pg_temp.tolak_isi(:'d3', :'k3', 'kerangka', :'h', '{"titik_poligon":6,"kkh_poligon":7}', '22023', 'titik terukur melebihi jumlah titik');
select pg_temp.tolak_isi(:'d3', :'k3', 'kerangka', :'h', '{"titik_poligon":6,"titik_cabang":2,"kkv_cabang":3}', '22023', 'titik cabang terukur melebihi jumlah titik cabang');
select pg_temp.tolak_isi(:'d3', :'k3', 'kerangka', :'h', '{"titik_poligon":6.5}', '22023', 'jumlah titik pecahan');
select pg_temp.tolak_isi(:'d3', :'k3', 'kerangka', :'h', '{"titik_poligon":6,"fs":"abc"}', '22023', 'isian bukan angka');
select pg_temp.tolak_isi(:'d3', :'k3', 'kerangka', :'h', '{"titik_poligon":6,"dh_toleransi":0}', '22023', 'toleransi nol');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h', '{"titik":500,"poligon":10}', '22023', 'titik poligon terpakai melebihi jumlah titik poligon');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h', '{"titik":500,"persen":101}', '22023', 'persen lebih dari 100');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h', '{"persen":10}', '22023', 'jumlah titik detil kosong');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h', jsonb_build_object('titik', 1, 'catatan', repeat('x', 501)), '22023', 'catatan lebih dari 500 karakter');
select pg_temp.tolak_isi(:'d3', :'k1', 'lain', :'h', '{"titik":1}', '22023', 'pekerjaan yang tidak dikenal');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h', '[1]', '22023', 'format bukan objek');

-- ---------- 3b. Persen KKH dan KKV: 50% titik terukur + 50% hitungan yang MEMENUHI toleransi (Pak RMY lewat Calvin, 30 Des 2026) ----------
savepoint persen;
-- simpan satu catatan kerangka kelompok 3 (satu-satunya), kembalikan "KKH KKV Shift1"
create or replace function pg_temp.persen(per uuid, k uuid, t date, d jsonb) returns text language plpgsql as $$
declare x jsonb;
begin
  perform sipintas.kk_simpan_progres(k, 'kerangka', t, d);
  select z into x from jsonb_array_elements(sipintas.kk_monitoring(per) -> 'kelompok') z where z ->> 'id' = k::text;
  return concat_ws(' ', trim_scale((x -> 'kerangka' ->> 'persen_kkh')::numeric), trim_scale((x -> 'kerangka' ->> 'persen_kkv')::numeric), trim_scale((x ->> 's1')::numeric));
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
select pg_temp.sebagai('sigitm@ugm.ac.id');
\set penuh '{"titik_poligon":8,"titik_cabang":4,"kkh_poligon":8,"kkh_cabang":4,"kkv_poligon":8,"kkv_cabang":4}'
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, '{"titik_poligon":8,"titik_cabang":4}') = '0 0 0', 'persen: belum ada yang diukur = 0%');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh') = '50 50 50', 'persen: semua titik terukur tanpa hitungan = 50%, bukan 100%');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"fs":10,"fs_toleransi":28.28}') = '75 50 62.5', 'persen: sudut memenuhi = +25% di KKH; Shift 1 = rata-rata KKH dan KKV');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"fl":10001}') = '75 50 62.5', 'persen: linier memenuhi = +25% di KKH');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"dh_pergi":5,"dh_pulang":-7,"dh_toleransi":10}') = '50 100 75', 'persen: beda tinggi memenuhi = +50% di KKV, KKH tidak terpengaruh');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"fs":-10,"fs_toleransi":28.28,"fl":12000,"dh_pergi":5,"dh_pulang":-7,"dh_toleransi":10}') = '100 100 100', 'persen: semua titik terukur dan semua hitungan memenuhi = 100%');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"fs":-28.29,"fs_toleransi":28.28,"fl":9999,"dh_pergi":15,"dh_pulang":-4,"dh_toleransi":10}') = '50 50 50', 'persen: hitungan ada tetapi tidak memenuhi = sama dengan belum dihitung');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"fs":28,"fs_toleransi":28,"fl":10000}') = '50 50 50', 'persen: sudut dan linier tepat sama dengan batasnya = tidak memenuhi (|fs| < toleransi, fl > 10.000)');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"fs":1,"dh_pergi":1,"dh_toleransi":10}') = '50 50 50', 'persen: fs tanpa toleransi dan beda tinggi tanpa arah pulang belum terhitung');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, :'penuh'::jsonb || '{"dh_pergi":5,"dh_pulang":-7}') = '50 50 50', 'persen: beda tinggi tanpa 12 mm akar D belum terhitung');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, '{"titik_poligon":8,"titik_cabang":4,"kkh_poligon":8,"kkh_cabang":3,"kkv_poligon":7,"kkv_cabang":4,"fs":-10,"fs_toleransi":28.28,"fl":12000,"dh_pergi":5,"dh_pulang":-7,"dh_toleransi":10}')
                   = '93.75 96.88 95.32', 'persen: hitungan memenuhi tetapi satu titik belum terukur = belum 100%');
select pg_temp.cek(pg_temp.persen(:'per', :'k3', :'h'::date - 6, '{"titik_poligon":6,"titik_cabang":0,"kkh_poligon":6,"kkv_poligon":3,"fs":2,"fs_toleransi":24,"fl":20000}') = '100 25 62.5', 'persen: tanpa titik cabang, 100% cukup dari titik poligon dan hitungannya');
-- KKV: yang dibandingkan dengan 12 mm akar D adalah SELISIH pergi + pulang, bukan reratanya (dikoreksi Calvin, 31 Des 2026).
-- Diukur bolak-balik, jumlahnya seharusnya 0; sisanya kesalahan ukur dan tidak boleh LEBIH dari 12 mm akar D (D dalam km).
create or replace function pg_temp.kkv(k uuid, t date, pergi numeric, pulang numeric, tol numeric) returns text language plpgsql as $$
declare x jsonb;
begin
  perform sipintas.kk_simpan_progres(k, 'kerangka', t, jsonb_build_object('titik_poligon', 8, 'dh_pergi', pergi, 'dh_pulang', pulang, 'dh_toleransi', tol));
  select z into x from jsonb_array_elements(sipintas.kk_monitoring_kelompok(k) -> 'kerangka') z where z ->> 'tanggal' = t::text;
  return concat_ws(' ', coalesce(trim_scale((x ->> 'dh_selisih')::numeric)::text, '-'), case x ->> 'dh_ok' when 'true' then 'memenuhi' when 'false' then 'tidak' else 'belum' end);
end $$;
select pg_temp.cek(pg_temp.kkv(:'k3', :'h'::date - 6, 1234, -1236, 10) = '-2 memenuhi' and pg_temp.kkv(:'k3', :'h'::date - 6, -1236, 1234, 10) = '-2 memenuhi',
   'KKV: beda tinggi 1.234 mm dan -1.236 mm selisihnya -2 mm = memenuhi (reratanya 1.235 mm)');
select pg_temp.cek(pg_temp.kkv(:'k3', :'h'::date - 6, 1250, -1238, 10) = '12 tidak' and pg_temp.kkv(:'k3', :'h'::date - 6, 1238, -1250, 10) = '-12 tidak',
   'KKV: selisih 12 mm atau -12 mm dengan batas 10 mm = tidak memenuhi (nilai mutlak)');
select pg_temp.cek(pg_temp.kkv(:'k3', :'h'::date - 6, 1234, 1236, 10) = '2470 tidak', 'KKV: tanda pulang keliru (sama dengan pergi) tidak lagi lolos');
select pg_temp.cek(pg_temp.kkv(:'k3', :'h'::date - 6, 3, 5, 8) = '8 memenuhi' and pg_temp.kkv(:'k3', :'h'::date - 6, -3, -5, 8) = '-8 memenuhi' and pg_temp.kkv(:'k3', :'h'::date - 6, 3.001, 5, 8) = '8.001 tidak',
   'KKV: selisih tepat 12 mm akar D masih memenuhi (tidak boleh LEBIH dari), lewat 0,001 mm tidak');
select pg_temp.cek(pg_temp.kkv(:'k3', :'h'::date - 6, 1234, null, 10) = '- belum' and pg_temp.kkv(:'k3', :'h'::date - 6, 1234, -1236, null) = '-2 belum',
   'KKV: tanpa arah pulang atau tanpa 12 mm akar D = belum dihitung');
-- semua kombinasi titik x hitungan: 100% hanya bila semuanya lengkap dan memenuhi, dan tidak pernah di luar 0-100
reset role;
insert into sipintas.kk_kerangka (kelompok_id, tanggal, titik_poligon, titik_cabang, kkh_poligon, kkh_cabang, fs, fs_toleransi, fl, kkv_poligon, kkv_cabang, dh_pergi, dh_pulang, dh_toleransi)
  select :'k4', date '2000-01-01' + (row_number() over ())::int, 8, 4, p, c, s, 28, l, p, c, d, -100, 10
    from (values (0), (7), (8)) a(p), (values (null), (3), (4)) b(c), (values (null), (27.999), (28), (-27.999), (-40)) e(s), (values (null), (9999.99), (10000), (10000.01)) f(l), (values (null), (110), (110.001), (90)) g(d);
select pg_temp.cek((select count(*) = 720 and bool_and((persen_kkh = 100) = (kkh_poligon = 8 and kkh_cabang is not distinct from 4 and fs_ok is true and fl_ok is true))
                         and bool_and((persen_kkv = 100) = (kkv_poligon = 8 and kkv_cabang is not distinct from 4 and dh_ok is true))
                         and min(least(persen_kkh, persen_kkv)) = 0 and max(greatest(persen_kkh, persen_kkv)) = 100 and count(*) filter (where persen_kkh = 100) = 8 and count(*) filter (where persen_kkv = 100) = 40
                      from sipintas.kk_kerangka where kelompok_id = :'k4' and tanggal < '2010-01-01'), 'persen: di 720 kombinasi, 100% hanya bila semua titik terukur dan statusnya Memenuhi semua');
rollback to savepoint persen;
set local role authenticated;

-- ---------- 4. Presensi: dosen mana pun yang bertugas di shift tanggal itu, untuk semua kelompok ----------
select pg_temp.sebagai(:'d3');
select sipintas.kk_simpan_presensi(:'per', :'h', (select jsonb_object_agg(a ->> 'id', 'H') from jsonb_array_elements(sipintas.kk_presensi(:'per') -> 'kelompok') k, jsonb_array_elements(k -> 'anggota') a
                                                    where not (a ->> 'mundur')::boolean)) as r \gset
select pg_temp.cek((select count(*) from jsonb_object_keys(:'r'::jsonb)) = 8, 'dosen Shift 2 mencatat hadir 8 mahasiswa aktif di 4 kelompok sekaligus, termasuk kelompok yang tidak ia bimbing');
select sipintas.kk_simpan_presensi(:'per', :'h', jsonb_build_object(:'m2', 'T', :'m6', 'S')) as r \gset
select pg_temp.cek(:'r'::jsonb ->> :'m2' = 'T' and :'r'::jsonb ->> :'m6' = 'S' and :'r'::jsonb ->> :'m1' = 'H', 'menandai terlambat/sakit tidak mengubah yang lain');
select pg_temp.sebagai(:'d4');
select sipintas.kk_simpan_presensi(:'per', :'h', jsonb_build_object(:'m6', null)) as r \gset
select pg_temp.cek(not :'r'::jsonb ? :'m6' and (select count(*) from jsonb_object_keys(:'r'::jsonb)) = 7, 'dosen Shift 2 lain mengosongkan presensi yang keliru');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h'::date - 4, jsonb_build_object(:'m1', 'H')), '42501', 'dosen Shift 2 mengisi presensi tanggal Shift 1');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h'::date + 1, jsonb_build_object(:'m1', 'H')), '22023', 'presensi tanggal yang belum berlangsung');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h', jsonb_build_object(:'m1', 'X')), '22023', 'status yang tidak dikenal');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h', jsonb_build_object(:'m9', 'H')), '22023', 'mahasiswa yang mundur');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per2', :'h', jsonb_build_object(:'m1', 'H')), '55000', 'periode lain tanpa jadwal');
select pg_temp.sebagai(:'d1');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h', jsonb_build_object(:'m1', 'T')), '42501', 'dosen Shift 1 & 3 mengisi presensi tanggal Shift 2');
select sipintas.kk_simpan_presensi(:'per', :'h'::date - 6, jsonb_build_object(:'m1', 'H', :'m2', 'I')) is not null as x \gset
select pg_temp.sebagai(:'d6');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h', jsonb_build_object(:'m1', 'T')), '42501', 'dosen tanpa tugas KK mengisi presensi');
select pg_temp.cek((select x -> 'anggota' -> 1 -> 'presensi' = jsonb_build_object(:'h'::date - 6, 'I', :'h', 'T') from sipintas.kk_monitoring_kelompok(:'k1') x), 'presensi per tanggal tampil di halaman kelompok');
select pg_temp.cek((select x -> 'presensi_hari_ini' = '{"terisi":7,"hadir":7,"total":8}'::jsonb from sipintas.kk_monitoring(:'per') x), 'ringkasan presensi hari ini: 7 dari 8 mahasiswa aktif');
reset role;
select updated_at as u1, diisi_oleh as o1 from sipintas.kk_presensi where mahasiswa_id = :'m1' and tanggal = :'h' \gset
select count(*) as au from core.audit_log where tabel = 'kk_presensi' \gset
set local role authenticated;
select pg_temp.sebagai(:'d4');
select sipintas.kk_simpan_presensi(:'per', :'h', jsonb_build_object(:'m1', 'H')) is not null as x \gset
reset role;
select pg_temp.cek((select diisi_oleh = :'o1' from sipintas.kk_presensi where mahasiswa_id = :'m1' and tanggal = :'h') and (select count(*) from core.audit_log where tabel = 'kk_presensi') = :au,
   'menyimpan status yang sama tidak menulis ulang dan tidak memenuhi audit');
-- pindah kelompok (hapus + masukkan lagi): presensi tetap melekat pada mahasiswa
set local role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_kelola_anggota(:'k1', 'pindah', jsonb_build_object('mahasiswa_id', :'m2', 'kelompok', '2')) is not null as x \gset
select pg_temp.cek((select a -> 'presensi' ->> :'h' from jsonb_array_elements(sipintas.kk_monitoring_kelompok(:'k2') -> 'anggota') a where a ->> 'id' = :'m2') = 'T', 'mahasiswa dipindah ke kelompok 2: presensinya ikut');

-- ---------- 4b. Hari pergantian: satu tanggal milik dua shift (pola lazim 27-31, 31-4, 4-8) ----------
savepoint pergantian;
create or replace function pg_temp.pesan(sql text) returns text language plpgsql as $$ begin execute sql; return null; exception when others then return sqlerrm; end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
-- hari ini = hari terakhir Shift 1 = hari pertama Shift 2
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((sipintas.kk_atur_jadwal(:'per', pg_temp.jadwal(:'h', -4, 0, 0, 4, 4, 8), true) ->> 'disimpan')::boolean, 'shift dimulai pada hari terakhir shift sebelumnya: jadwal tersimpan');
select pg_temp.isi(:'d1', :'k1', 'kerangka', :'h', '{"titik_poligon":9,"titik_cabang":3,"kkh_poligon":9}');
select pg_temp.isi(:'d3', :'k1', 'kerangka', :'h', '{"titik_poligon":9,"titik_cabang":3,"kkh_poligon":9,"kkh_cabang":3}');
select pg_temp.isi(:'d3', :'k1', 'detil', :'h', '{"titik":50}');
select pg_temp.sebagai(:'d6');
select pg_temp.cek((select x -> 'kerangka' -> -1 ->> 'tanggal' = :'h' and (x -> 'kerangka' -> -1 ->> 'persen_kkh')::numeric = 50 and x -> 'detil' -> -1 ->> 'titik' = '50'
                    from sipintas.kk_monitoring_kelompok(:'k1') x), 'hari pergantian: dosen Shift 1 mengisi kerangka, dosen Shift 2 melanjutkannya dan mulai mengisi detil');
select pg_temp.tolak_isi(:'d1', :'k1', 'detil', :'h', '{"titik":60}', '42501', 'hari pergantian: dosen Shift 1 tetap tidak mengisi pekerjaan Shift 2');
select pg_temp.tolak_isi(:'d3', :'k1', 'plot', :'h', '{"titik":10}', '42501', 'hari pergantian Shift 1-2: plotting belum dapat diisi');
select pg_temp.tolak_isi(:'d4', :'k1', 'kerangka', :'h', '{"titik_poligon":9}', '42501', 'hari pergantian: dosen Shift 2 kelompok lain');
select pg_temp.tolak_isi(:'d5', :'k1', 'kerangka', :'h', '{"titik_poligon":9}', '42501', 'hari pergantian Shift 1-2: dosen Shift 3 kelompok itu');
select pg_temp.tolak_isi(:'d3', :'k1', 'kerangka', :'h'::date - 1, '{"titik_poligon":9}', '42501', 'sehari sebelum pergantian: hanya dosen Shift 1');
select pg_temp.isi(:'d1', :'k1', 'kerangka', :'h'::date - 1, '{"titik_poligon":9}');
select pg_temp.sebagai(:'d4');
select pg_temp.cek(pg_temp.pesan(format('select sipintas.kk_simpan_progres(%L, %L, %L, %L)', :'k1', 'kerangka', :'h', '{"titik_poligon":9}')) like '%dosen pembimbing Shift 1 atau 2 kelompok itu%', 'pesan penolakan menyebut kedua shift');
select pg_temp.sebagai(:'d2');
select sipintas.kk_simpan_presensi(:'per', :'h', jsonb_build_object(:'m1', 'H', :'m6', 'H')) is not null as x \gset
select pg_temp.sebagai(:'d4');
select sipintas.kk_simpan_presensi(:'per', :'h', jsonb_build_object(:'m6', 'T')) as r \gset
reset role;
select pg_temp.cek(:'r'::jsonb ->> :'m6' = 'T' and (select count(*) = 1 from sipintas.kk_presensi where mahasiswa_id = :'m6' and tanggal = :'h'), 'presensi hari pergantian: satu catatan per mahasiswa, dapat diisi dosen Shift 1 maupun Shift 2');
set local role authenticated;
select pg_temp.sebagai(:'d5');
select pg_temp.cek(pg_temp.pesan(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h', jsonb_build_object(:'m1', 'T'))) like '%dosen pembimbing Shift 1 atau 2 atau admin%', 'presensi hari pergantian Shift 1-2: dosen Shift 3 ditolak');
-- hari ini = hari terakhir Shift 2 = hari pertama Shift 3
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_atur_jadwal(:'per', pg_temp.jadwal(:'h', -8, -4, -4, 0, 0, 4), true) is not null as x \gset
select pg_temp.isi(:'d3', :'k1', 'detil', :'h', '{"titik":900}');
select pg_temp.isi(:'d5', :'k1', 'detil', :'h', '{"titik":1000}');
select pg_temp.isi(:'d5', :'k1', 'plot', :'h', '{"titik":100}');
select pg_temp.sebagai(:'d5');
select sipintas.kk_simpan_uji_peta(:'k1', jsonb_build_object('tanggal', :'h', 'plan_titik', 20)) is null as x \gset
select pg_temp.cek((select x -> 'detil' -> -1 ->> 'titik' = '1000' and x -> 'plot' -> 0 ->> 'persen' = '10.00' and x -> 'uji' ->> 'plan_titik' = '20' from sipintas.kk_monitoring_kelompok(:'k1') x),
   'hari pergantian Shift 2-3: detil diisi dosen kedua shift, plotting dan uji peta oleh dosen Shift 3');
select pg_temp.tolak_isi(:'d3', :'k1', 'plot', :'h', '{"titik":10}', '42501', 'hari pergantian: dosen Shift 2 tetap tidak mengisi plotting');
select pg_temp.sebagai(:'d3');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_uji_peta(%L, null)', :'k1'), '42501', 'hari pergantian: dosen Shift 2 menghapus uji peta');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((sipintas.kk_atur_jadwal(:'per', pg_temp.jadwal(:'h', -8, -3, -4, 1, 0, 4)) ->> 'disimpan')::boolean, 'irisan dua hari juga diterima selama urutannya benar');
rollback to savepoint pergantian;

-- ---------- 5. Shift 3: jadwal digeser sehingga hari ini = hari ke-2 Shift 3 ----------
select sipintas.kk_atur_jadwal(:'per', pg_temp.jadwal(:'h', -8, -5, -4, -2, -1, 2)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'disimpan')::boolean = false and (:'r'::jsonb ->> 'progres')::int = 1 and (:'r'::jsonb ->> 'presensi')::int = 0
               and :'r'::jsonb -> 'tanggal' = jsonb_build_array(:'h'::date + 3) and (select max(selesai) from sipintas.kk_jadwal where periode_id = :'per') = :'h'::date + 5,
   'jadwal baru yang membuang catatan tidak langsung disimpan; jumlah dan tanggalnya dilaporkan');
select sipintas.kk_atur_jadwal(:'per', pg_temp.jadwal(:'h', -8, -5, -4, -2, -1, 2), true) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'disimpan')::boolean
               and (select jsonb_array_length(x -> 'plot') = 0 and jsonb_array_length(x -> 'kerangka') = 1 from sipintas.kk_monitoring_kelompok(:'k5') x)
               and (select jsonb_array_length(x -> 'detil') = 2 from sipintas.kk_monitoring_kelompok(:'k1') x), 'setelah dikonfirmasi: hanya catatan di luar jadwal yang dihapus');
select pg_temp.isi(:'d5', :'k1', 'detil', :'h'::date - 1, '{"titik":1080,"persen":100,"poligon":9}');
select pg_temp.isi(:'d5', :'k1', 'plot', :'h'::date - 1, '{"titik":80}');
select pg_temp.isi(:'d5', :'k1', 'plot', :'h', '{"titik":300,"catatan":"sheet 2"}');
select pg_temp.sebagai(:'d6');
select sipintas.kk_monitoring_kelompok(:'k1') as d \gset
select pg_temp.cek((select string_agg((x ->> 'titik') || '=' || (x ->> 'persen'), ' ' order by i) from jsonb_array_elements(:'d'::jsonb -> 'plot') with ordinality t(x, i)) = '80=19.05 300=71.43'
               and (:'d'::jsonb -> 'detil' -> -1 ->> 'titik')::int = 420, 'persen plotting dihitung dari detil terbaru menurut tanggal (420 titik), bukan yang terakhir diketik (1080)');
select pg_temp.isi('sigitm@ugm.ac.id', :'k1', 'detil', :'h', '{"titik":1080,"persen":100,"poligon":9}');
select pg_temp.cek((select x -> 'plot' -> 1 ->> 'persen' = '27.78' from sipintas.kk_monitoring_kelompok(:'k1') x), 'dosen Shift 3 melanjutkan detil pada tanggal Shift 3; 300 dari 1080 titik = 27,78%');
select pg_temp.tolak_isi(:'d3', :'k1', 'detil', :'h', '{"titik":10}', '42501', 'dosen Shift 2 mengisi detil pada tanggal Shift 3');
select pg_temp.isi(:'d3', :'k1', 'detil', :'h'::date - 3, '{"titik":300,"persen":25,"poligon":2}');
select pg_temp.tolak_isi(:'d1', :'k1', 'plot', :'h', '{"titik":10}', '42501', 'pembimbing Shift 3 kelompok 4 mengisi kelompok 1');
select pg_temp.isi(:'d1', :'k4', 'plot', :'h', '{"titik":0}');
select pg_temp.sebagai(:'d1');
select pg_temp.cek((select x -> 'shift_saya' = '[1, 3]'::jsonb from sipintas.kk_monitoring(:'per') x) and (select x -> 'shift_saya' = '[3]'::jsonb and not (x ->> 'admin')::boolean from sipintas.kk_monitoring_kelompok(:'k4') x)
               and (select x -> 'shift_saya' = '[1]'::jsonb from sipintas.kk_monitoring_kelompok(:'k1') x), 'hak isi dihitung per kelompok (satu dosen bisa bertugas di dua shift)');

-- ---------- 6. Uji peta ----------
create or replace function pg_temp.uji(k uuid, d jsonb) returns text language sql as $$ select format('select sipintas.kk_simpan_uji_peta(%L, %L)', k, d) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
select pg_temp.sebagai(:'d5');
select sipintas.kk_simpan_uji_peta(:'k1', jsonb_build_object('tanggal', :'h', 'penguji_id', :'k2', 'plan_titik', 20, 'plan_memenuhi', 16, 'plan_kelas', 1,
  'elev_kontur', 10, 'elev_titik', 20, 'elev_memenuhi', 10, 'elev_kelas', 1, 'atribut_catatan', 'belum ada label kontur')) is null as x \gset
select pg_temp.cek((select (x -> 'uji' ->> 'plan_persen')::numeric = 80 and (x -> 'uji' ->> 'elev_persen')::numeric = 50 and x -> 'uji' ->> 'penguji_id' = :'k2' from sipintas.kk_monitoring_kelompok(:'k1') x),
   'uji peta: 16/20 = 80% planimetris, 10/20 = 50% elevasi, penguji kelompok 2');
select pg_temp.cek((select z ->> 'menguji' = '1' from sipintas.kk_monitoring_kelompok(:'k3') x, jsonb_array_elements(x -> 'kelompok_lain') z where z ->> 'no' = '2'), 'kelompok 2 ditandai sudah menguji kelompok 1');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h', 'penguji_id', :'k1')), '22023', 'menguji peta sendiri');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h', 'penguji_id', (select k ->> 'id' from jsonb_array_elements(sipintas.kk_monitoring(:'per2') -> 'kelompok') k limit 1))), '22023', 'penguji dari periode lain');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h', 'plan_titik', 20, 'plan_memenuhi', 21)), '22023', 'titik memenuhi melebihi titik uji');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h', 'elev_memenuhi', 5)), '22023', 'titik memenuhi tanpa jumlah titik uji');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h', 'plan_kelas', 4)), '22023', 'kelas 4');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h')), '22023', 'semua isian kosong');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h'::date - 3, 'plan_titik', 20)), '42501', 'uji peta pada tanggal Shift 2');
select pg_temp.harus_gagal(pg_temp.uji(:'k4', jsonb_build_object('tanggal', :'h', 'plan_titik', 20)), '42501', 'uji peta kelompok yang tidak ia bimbing');
select pg_temp.sebagai(:'d3');
select pg_temp.harus_gagal(pg_temp.uji(:'k1', jsonb_build_object('tanggal', :'h', 'plan_titik', 20)), '42501', 'dosen Shift 2 mengisi uji peta');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_uji_peta(%L, null)', :'k1'), '42501', 'dosen Shift 2 menghapus uji peta');

-- ---------- 7. Menghapus catatan ----------
select pg_temp.harus_gagal(format('select sipintas.kk_hapus_progres(%L, %L, %L)', :'k1', 'detil', :'h'), '42501', 'dosen Shift 2 menghapus catatan tanggal Shift 3');
select sipintas.kk_hapus_progres(:'k1', 'detil', :'h'::date - 3) is null as x \gset
select pg_temp.harus_gagal(format('select sipintas.kk_hapus_progres(%L, %L, %L)', :'k1', 'detil', :'h'::date - 3), 'P0002', 'catatan yang sudah tidak ada');
select pg_temp.harus_gagal(format('select sipintas.kk_hapus_progres(%L, %L, %L)', :'k1', 'penilaian; drop table sipintas.kk_detil', :'h'), '22023', 'nama pekerjaan sembarang');
select pg_temp.sebagai(:'d5');
select sipintas.kk_simpan_uji_peta(:'k1', null) is null as x \gset
select pg_temp.cek((select x -> 'uji' = 'null'::jsonb and jsonb_array_length(x -> 'detil') = 3 from sipintas.kk_monitoring_kelompok(:'k1') x), 'dosen yang bertugas menghapus catatannya sendiri');

-- ---------- 8. Yang boleh melihat, dan isi respons ----------
select pg_temp.sebagai(:'d6');
select sipintas.kk_monitoring(:'per') as p \gset
select pg_temp.cek((select string_agg(k ->> 'no', ',' order by i) from jsonb_array_elements(:'p'::jsonb -> 'kelompok') with ordinality t(k, i)) = '1,2,3,4,5'
               and (:'p'::jsonb -> 'kelompok' -> 0 ->> 's1')::numeric = 100 and (:'p'::jsonb -> 'kelompok' -> 0 ->> 's2')::numeric = 100 and (:'p'::jsonb -> 'kelompok' -> 0 ->> 's3')::numeric = 27.78
               and :'p'::jsonb -> 'kelompok' -> 0 -> 'dosen' -> '1' ->> 'kode' = :'kd1' and :'p'::jsonb -> 'kelompok' -> 4 -> 'dosen' = '{}'::jsonb,
   'dosen tanpa tugas KK melihat progres seluruh kelompok beserta kode dosen tiap shift');
select pg_temp.cek(not (:'p'::jsonb ->> 'admin')::boolean and :'p'::jsonb -> 'shift_saya' = '[]'::jsonb and :'p' !~ 'uji\.mon|23/9998|@', 'ringkasan tidak memuat nama, NIM, atau email mahasiswa');
select pg_temp.cek(sipintas.kk_monitoring_kelompok(:'k1')::text !~ '@|skor|nilai|penilai', 'halaman kelompok: nama, NIM, presensi, dan progres saja (tanpa email dan nilai)');
select pg_temp.cek((select l -> 'kelompok' from jsonb_array_elements(sipintas.kk_peta(:'per') -> 'lokasi') l limit 1) is null, 'peta tanpa set lokasi tetap berjalan');
select pg_temp.harus_gagal('select count(*) from sipintas.kk_presensi', '42501', 'membaca tabel presensi langsung');
select pg_temp.harus_gagal('select count(*) from sipintas.kk_kerangka', '42501', 'membaca tabel progres langsung');
select pg_temp.harus_gagal(format('insert into sipintas.kk_detil (kelompok_id, tanggal, titik) values (%L, %L, 1)', :'k1', :'h'), '42501', 'menulis tabel progres langsung');
select pg_temp.harus_gagal('select sipintas.kk_monitoring(''00000000-0000-0000-0000-000000000000'')', 'P0002', 'periode yang tidak ada');
create or replace function pg_temp.tolak_lihat(e text, per uuid, k uuid, pesan text) returns void language plpgsql as $$
begin
  perform pg_temp.sebagai(e);
  perform pg_temp.harus_gagal(format('select sipintas.kk_monitoring(%L)', per), '42501', pesan || ': ringkasan');
  perform pg_temp.harus_gagal(format('select sipintas.kk_monitoring_kelompok(%L)', k), '42501', pesan || ': halaman kelompok');
  perform pg_temp.harus_gagal(format('select sipintas.kk_presensi(%L)', per), '42501', pesan || ': presensi');
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
select pg_temp.tolak_lihat('uji.mon1@mail.ugm.ac.id', :'per', :'k1', 'mahasiswa');
select pg_temp.tolak_lihat('uji.tamu@contoh.ac.id', :'per', :'k1', 'penguji tamu');
select pg_temp.tolak_lihat('uji.dosen.cabut@ugm.ac.id', :'per', :'k1', 'dosen yang aksesnya dicabut');
select pg_temp.tolak_lihat('uji.dosen.belajar@ugm.ac.id', :'per', :'k1', 'dosen Tugas Belajar');
select pg_temp.tolak_lihat(:'tendik_biasa', :'per', :'k1', 'tendik tanpa peran KK');
select pg_temp.tolak_lihat('tidak.terdaftar@gmail.com', :'per', :'k1', 'akun tidak terdaftar');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.kk_monitoring(:'per') -> 'kelompok') = 5 and jsonb_array_length(sipintas.kk_presensi(:'per') -> 'kelompok') = 4, 'pemantau KK melihat progres dan presensi');
reset role;
set local role anon;
select pg_temp.harus_gagal(format('select sipintas.kk_monitoring(%L)', :'per'), '42501', 'tanpa login');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h', '{}'), '42501', 'tanpa login: presensi');
reset role;

-- ---------- 9. Rumus dicocokkan dengan spreadsheet KK 2025 (28 kelompok) ----------
create temp table kk25 (no int, u int, v int, w int, y int, fs numeric, tol numeric, fl numeric, ag int, ai int, pergi numeric, pulang numeric, tol12 numeric, aa numeric, ak numeric);
insert into kk25 values
  (1, 9, 3, 9, 2, 26.25, 30, 49326, 9, 0, 10, -8, 10.1, 0.833333, 0.5),
  (2, 7, 4, 7, 2, 13.25, 26.45, 11015, 4, 0, -2, 6, 11.7, 0.75, 0.285714),
  (3, 6, 6, 6, 6, 8.75, 9.79, 19150, 6, 6, 3, 5, 8, 1, 1),
  (4, 6, 4, 6, 4, 23.5, 24.49, 52900, 6, 4, 6, -6, 9, 1, 1),
  (5, 6, 1, 6, 1, 14, 24.49, 25514, 6, 1, 2, 0, 8.34, 1, 1),
  (6, 7, 1, 7, 1, 0.25, 26.46, 41900, 7, 1, 3, 1.5, 10, 1, 1),
  (7, 8, 3, 8, 0, 13.25, 28.28, 25000, 8, 0, -3.25, 8, 9, 0.5, 0.5),
  (8, 6, 4, 6, 2, 2, 24.494, 18469, 6, 0, -5, 5, 5.7, 0.75, 0.5),
  (9, 6, 0, 6, 0, 1.55, 9.7, 59058, 6, 0, -6, 0, 7.94, 1, 1),
  (10, 8, 3, 8, 2, 2.5, 28, 42298, 8, 2, 4, -1, 10.7, 0.833333, 0.833333),
  (11, 8, 3, 8, 1, 27.5, 28.08, 28000, 8, 0, 7, 2, 9.8, 0.666667, 0.5),
  (12, 8, 4, 8, 0, 10.75, 28, 45000, 8, 0, 1, -2, 9.7, 0.5, 0.5),
  (13, 9, 5, 9, 4, 3.75, 30, 52433, 9, 3, -4.5, 5, 9.18, 0.9, 0.8),
  (14, 9, 5, 9, 5, 25, 30, 66691, 9, 5, -2, 1, 7, 1, 1),
  (15, 8, 3, 8, 2, 9.5, 28, 21857.34, 8, 0, -9, 8.25, 10, 0.833333, 0.5),
  (16, 7, 3, 7, 3, 12.75, 26, 13000, 7, 3, 2, -6, 9.18, 1, 1),
  (17, 8, 4, 0, 0, 21.25, 28.28, 16850, 8, 0, -5, 2, 10.2, 0, 0.5),
  (18, 7, 3, 7, 3, 19, 26, 12000, 7, 3, 4, -7, 9, 1, 1),
  (19, 8, 4, 8, 0, 16.25, 28, 13000, 8, 0, -7, 3, 9.9, 0.5, 0.5),
  (20, 8, 4, 8, 4, 10, 28, 28000, 8, 4, 7, -3, 10.4, 1, 1),
  (21, 8, 6, 8, 6, 14.85, 28.285, 21777.4892, 8, 3, -2, 2, 9.3, 1, 0.75),
  (22, 8, 5, 8, 5, 11, 28.285, 21500, 4, 0, 3.5, -1.5, 9.4, 1, 0.25),
  (23, 6, 4, 6, 4, 5.38, 9.79, 22630, 6, 0, 1, 3, 8, 1, 0.5),
  (24, 7, 4, 7, 4, 8.5, 10, 10290, 6, 0, 1, -3.5, 9, 1, 0.428571),
  (25, 6, 2, 6, 2, 20.5, 24.49, 23400, 6, 2, 6.59, -6.56, 7.6, 1, 1),
  (26, 5, 0, 5, 0, 1.25, 22, 21000, 5, 0, 5, -2, 10.5, 1, 1),
  (27, 9, 4, 9, 0, 10.25, 30, 17000, 9, 0, -1, 1, 7.9, 0.5, 0.5),
  (28, 7, 1, 7, 1, 9, 26, 49000, 7, 1, -8, 5, 8.8, 1, 1);
grant select on kk25 to authenticated;
set local role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_atur_jadwal(:'per2', pg_temp.jadwal(:'h', -8, -5, -4, -2, -1, 2)) is not null as x \gset
select count(sipintas.kk_simpan_progres((k ->> 'id')::uuid, 'kerangka', :'h'::date - 5, jsonb_build_object('titik_poligon', x.u, 'titik_cabang', x.v, 'kkh_poligon', x.w, 'kkh_cabang', x.y,
         'fs', x.fs, 'fs_toleransi', x.tol, 'fl', x.fl, 'kkv_poligon', x.ag, 'kkv_cabang', x.ai, 'dh_pergi', x.pergi, 'dh_pulang', x.pulang, 'dh_toleransi', x.tol12))::text) as n
  from jsonb_array_elements(sipintas.kk_monitoring(:'per2') -> 'kelompok') k join kk25 x on x.no = (k ->> 'no')::int \gset
create temp table hasil as select x.*, k -> 'kerangka' as r from jsonb_array_elements(sipintas.kk_monitoring(:'per2') -> 'kelompok') k join kk25 x on x.no = (k ->> 'no')::int;
select pg_temp.cek((select count(*) from hasil where abs((r ->> 'persen_kkh')::numeric - (50 * aa + 50)) < 0.01 and abs((r ->> 'persen_kkv')::numeric - (50 * ak + 50)) < 0.01) = 28,
   'KKH dan KKV = separuh kolom AA dan AK + 50 (semua hitungannya memenuhi) di 28 kelompok');
select pg_temp.cek((select bool_and((r ->> 'fs_ok')::boolean and (r ->> 'fl_ok')::boolean and (r ->> 'dh_ok')::boolean) from hasil), 'status toleransi sudut, linier, dan KKV: Memenuhi di 28 kelompok, sama dengan spreadsheet');
select pg_temp.cek((select bool_and((r ->> 'dh_selisih')::numeric = pergi + pulang) and string_agg(no::text, ',') filter (where abs(pergi + pulang) = tol12) = '3' from hasil),
   'selisih pergi + pulang benar di 28 kelompok; kelompok 3 tepat di batas (3 + 5 = 8 mm) dan tetap Memenuhi');
reset role;

-- ---------- 10. Periode terkunci, hapus kelompok, audit ----------
set local role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal(format('select sipintas.kk_hapus_kelompok(%L)', :'k5'), '23503', 'menghapus kelompok yang sudah punya catatan progres');
select sipintas.kk_hapus_progres(:'k5', 'kerangka', :'h'::date - 6) is null as x \gset
select pg_temp.cek((sipintas.kk_hapus_kelompok(:'k5') ->> 'kelompok')::int = 5, 'setelah catatannya dihapus, kelompok dapat dihapus');
select sipintas.kk_kunci_periode(:'per', true) \g /dev/null
select pg_temp.tolak_isi('sigitm@ugm.ac.id', :'k1', 'detil', :'h', '{"titik":1}', '55000', 'progres pada periode terkunci (admin)');
select pg_temp.tolak_isi(:'d5', :'k1', 'plot', :'h', '{"titik":1}', '55000', 'progres pada periode terkunci (dosen)');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_presensi(%L, %L, %L)', :'per', :'h', jsonb_build_object(:'m1', 'H')), '55000', 'presensi pada periode terkunci');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_jadwal(%L, %L)', :'per', pg_temp.jadwal(:'h', -6, -3, -2, 1, 2, 5)), '55000', 'jadwal pada periode terkunci');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_uji_peta(%L, %L)', :'k1', jsonb_build_object('tanggal', :'h', 'plan_titik', 1)), '55000', 'uji peta pada periode terkunci');
select pg_temp.cek((select (x ->> 'dikunci')::boolean and jsonb_array_length(x -> 'kelompok') = 4 from sipintas.kk_monitoring(:'per') x), 'periode terkunci tetap dapat dilihat');
reset role;
select pg_temp.harus_gagal(format('update sipintas.kk_detil set titik = 1 where kelompok_id = %L', :'k1'), '55000', 'trigger menjaga periode terkunci (sebagai pemilik tabel)');
select pg_temp.cek((select count(distinct tabel) from core.audit_log where tabel in ('kk_jadwal', 'kk_presensi', 'kk_kerangka', 'kk_detil', 'kk_plot', 'kk_uji_peta')) = 6
               and exists (select 1 from core.audit_log where tabel = 'kk_plot' and aksi = 'DELETE' and aktor_email = 'sigitm@ugm.ac.id'), 'semua perubahan tercatat di audit, termasuk yang dihapus saat jadwal diganti');

rollback;
\echo SEMUA UJI MONITORING KK LULUS
