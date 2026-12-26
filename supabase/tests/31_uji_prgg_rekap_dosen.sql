-- =====================================================================
-- Uji Rekap Nilai PRGG untuk dosen biasa: sipintas.prgg_rekap_saya (migrasi 20261226000100).
-- Jalankan di DB "t" lengkap (db_semua.sh). Berhenti pada kegagalan pertama.
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/31_uji_prgg_rekap_dosen.sql
-- Data uji: periode 2027/2028 (uji) + mahasiswa fiktif 22/99930x; dibuat di dalam transaksi lalu di-rollback.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, true) $$;
-- email & id dosen diambil sekali sebagai postgres (setelah berganti peran, core.orang dibatasi RLS)
create temp table em on commit drop as
  select d.kode_dosen as kode, d.orang_id as id, o.email from core.dosen d join core.orang o on o.id = d.orang_id;
create temp table mhs_em on commit drop as
  select o.email from sipintas.prgg_anggota a join core.orang o on o.id = a.mahasiswa_id where o.email is not null limit 1;
grant select on pg_temp.em, pg_temp.mhs_em to authenticated, anon;
create or replace function pg_temp.email(k text) returns text language sql as $$ select email from pg_temp.em where kode = k $$;
create or replace function pg_temp.dosen(k text) returns uuid language sql as $$ select id from pg_temp.em where kode = k $$;
create or replace function pg_temp.harus_gagal(sql text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql; exception when others then raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return; end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
create or replace function pg_temp.skor_lengkap(p_pen uuid, dasar int) returns jsonb language sql as $$
  select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, dasar + b.no) from sipintas.prgg_butir b
                                           join sipintas.prgg_komponen k on k.mk_id = b.mk_id where k.id = p.komponen_id))
  from sipintas.prgg_penilaian p join sipintas.prgg_anggota a on a.kelompok_id = p.kelompok_id and a.status = 'aktif'
  where p.id = p_pen $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set local role authenticated;

-- ---------- 1. Data 2025/2026 (semua final): dosen hanya melihat kelompok yang ia nilai ----------
select pg_temp.sebagai(pg_temp.email('TAD'));
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(null)) > 0
              and (select count(*) from sipintas.prgg_rekap_saya(null) r
                   where not exists (select 1 from sipintas.prgg_penilaian p join sipintas.prgg_komponen k on k.id = p.komponen_id
                                     where p.kelompok_id = r.kelompok_id and k.mk_id = r.mk_id and p.penilai_id = pg_temp.dosen('TAD'))) = 0
              and (select count(*) from sipintas.prgg_rekap_saya(null))
                  = (select count(*) from sipintas.prgg_anggota a where a.kelompok_id in
                       (select p.kelompok_id from sipintas.prgg_penilaian p where p.penilai_id = pg_temp.dosen('TAD'))),
       'TAD: hanya anggota kelompok yang ia bimbing/uji (semua anggotanya, termasuk yang mundur)');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(null) r where r.peran_saya is null or r.peran_saya = '') = 0
              and (select bool_and(r.semua_final) from sipintas.prgg_rekap_saya(null) r)
              and (select bool_and(r.komponen ? 'pembimbing' and r.komponen ? 'penguji1' and r.komponen ? 'penguji2') from sipintas.prgg_rekap_saya(null) r)
              and (select bool_and((r.komponen -> 'penguji1' ->> 'nilai') is not null and (r.komponen -> 'penguji2' ->> 'nilai') is not null
                                   and (r.komponen -> 'pembimbing' ->> 'nilai') is not null)
                   from sipintas.prgg_rekap_saya(null) r where r.status = 'aktif'),
       'TAD: peran saya terisi; nilai ketiga penilai (final) terlihat untuk benchmark');
-- nilai akhir sama dengan rekap admin (dibandingkan sebagai pemantau)
create temp table rs on commit drop as select * from sipintas.prgg_rekap_saya(null);
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((select count(*) from pg_temp.rs s join sipintas.prgg_rekap(s.mk_id) r
                     on r.mahasiswa_id = s.mahasiswa_id and r.kelompok_id = s.kelompok_id
                    where r.nilai_akhir is not distinct from s.nilai_akhir and r.huruf is not distinct from s.huruf)
                  = (select count(*) from pg_temp.rs),
       'nilai akhir & huruf di rekap dosen = rekap admin (prgg_rekap)');
select pg_temp.cek((select count(*) from pg_temp.rs where periode_kode = '2025/2026' and mk_nama = 'PRGG') = (select count(*) from pg_temp.rs),
       'kolom periode & mata kuliah terisi');

-- ---------- 2. Akses: dosen tanpa penugasan, mahasiswa, anon ----------
select pg_temp.sebagai(pg_temp.email('HRT'));
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(null)) = 0,
       'dosen tanpa kelompok PRGG (HRT di data 2025/2026): tidak ada baris');
select pg_temp.sebagai((select email from pg_temp.mhs_em));
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(null)) = 0, 'mahasiswa anggota PRGG: tidak ada baris (tidak melihat nilai)');
select pg_temp.sebagai('tidak.terdaftar@contoh.id');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(null)) = 0, 'akun tidak terdaftar: tidak ada baris');
reset role;
set local role anon;
select pg_temp.harus_gagal('select * from sipintas.prgg_rekap_saya(null)', 'anon memanggil prgg_rekap_saya');
reset role;
set local role authenticated;

-- ---------- 3. Periode uji 2027/2028: PRGG I & II, satu kelompok ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.prgg_buat_periode('2027/2028', 'PRGG 2027/2028 (uji rekap dosen)') as per \gset
select m.id as mk1 from sipintas.prgg_mk m where m.periode_id = :'per' and m.kode = 'prgg1' \gset
select m.id as mk2 from sipintas.prgg_mk m where m.periode_id = :'per' and m.kode = 'prgg2' \gset
select (sipintas.prgg_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"22/999301/TK/99301","nama":"Rekap Satu","judul":"Topik Rekap"},
  {"baris":3,"kelompok":"1","nim":"22/999302/TK/99302","nama":"Rekap Dua"},
  {"baris":4,"kelompok":"1","nim":"22/999303/TK/99303","nama":"Rekap Tiga"},
  {"baris":5,"kelompok":"2","nim":"22/999304/TK/99304","nama":"Rekap Empat","judul":"Topik Lain"}
]$j$::jsonb, true) ->> 'disimpan')::boolean as ok \gset
select k.id as kel1 from sipintas.prgg_kelompok k where k.periode_id = :'per' and k.no = 1 \gset
select k.id as kel2 from sipintas.prgg_kelompok k where k.periode_id = :'per' and k.no = 2 \gset
select (select id from sipintas.prgg_komponen where mk_id = :mk1 and kode = 'pembimbing') as k1pb,
       (select id from sipintas.prgg_komponen where mk_id = :mk1 and kode = 'penguji1') as k1p1,
       (select id from sipintas.prgg_komponen where mk_id = :mk1 and kode = 'penguji2') as k1p2,
       (select id from sipintas.prgg_komponen where mk_id = :mk2 and kode = 'pembimbing') as k2pb,
       (select id from sipintas.prgg_komponen where mk_id = :mk2 and kode = 'penguji1') as k2p1,
       (select id from sipintas.prgg_komponen where mk_id = :mk2 and kode = 'penguji2') as k2p2 \gset
select sipintas.prgg_atur_penilai(:'per', jsonb_build_array(
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k1pb, 'penilai_id', pg_temp.dosen('DYN')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k1p1, 'penilai_id', pg_temp.dosen('NRW')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k1p2, 'penilai_id', pg_temp.dosen('HST')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k2pb, 'penilai_id', pg_temp.dosen('DYN')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k2p1, 'penilai_id', pg_temp.dosen('HST')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k2p2, 'penilai_id', pg_temp.dosen('CAR')),
  jsonb_build_object('kelompok_id', :'kel2', 'komponen_id', :k1pb, 'penilai_id', pg_temp.dosen('BKC'))
)) ->> 'diubah' as n \gset
select sipintas.prgg_atur_komponen(id, true) from sipintas.prgg_komponen where periode_id = :'per';
select id as pen_pb from sipintas.prgg_penilaian where kelompok_id = :'kel1' and komponen_id = :k1pb \gset
select id as pen_p1 from sipintas.prgg_penilaian where kelompok_id = :'kel1' and komponen_id = :k1p1 \gset
select id as pen_p2 from sipintas.prgg_penilaian where kelompok_id = :'kel1' and komponen_id = :k1p2 \gset
select pg_temp.cek(:'ok'::boolean and :n::int = 7, 'periode uji: 2 kelompok, 7 penugasan (HST penguji 2 PRGG I & penguji 1 PRGG II)');

-- HST: peran per mata kuliah, tanpa kelompok 2
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(:'per')) = 6
              and (select string_agg(distinct peran_saya, '|' order by peran_saya) from sipintas.prgg_rekap_saya(:'per')) = 'penguji1|penguji2'
              and (select bool_and(peran_saya = 'penguji2') from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1)
              and (select bool_and(peran_saya = 'penguji1') from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk2)
              and not exists (select 1 from sipintas.prgg_rekap_saya(:'per') where kelompok_id = :'kel2')
              and (select bool_and(judul = 'Topik Rekap' and pembimbing_kode = 'DYN') from sipintas.prgg_rekap_saya(:'per')),
       'HST: 3 anggota × PRGG I & II, peran per mata kuliah, judul & pembimbing; kelompok 2 tidak terlihat');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(null) where periode_id = :'per') = 6
              and (select count(*) from sipintas.prgg_rekap_saya(null)) > 6,
       'tanpa filter periode: semua periode (2025/2026 + uji)');
-- NRW hanya PRGG I; CAR hanya PRGG II
select pg_temp.sebagai(pg_temp.email('NRW'));
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(:'per')) = 3
              and (select bool_and(mk_id = :mk1) from sipintas.prgg_rekap_saya(:'per')),
       'NRW (hanya penguji 1 PRGG I): tidak melihat PRGG II kelompok yang sama');
select pg_temp.sebagai(pg_temp.email('CAR'));
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(:'per')) = 3
              and (select bool_and(mk_id = :mk2) from sipintas.prgg_rekap_saya(:'per')),
       'CAR (hanya penguji 2 PRGG II): hanya PRGG II');

-- ---------- 4. Draf penilai lain tersembunyi, final terlihat; nilai akhir saat semua final ----------
select pg_temp.sebagai(pg_temp.email('NRW'));
select sipintas.prgg_kirim_nilai(:'pen_p1', pg_temp.skor_lengkap(:'pen_p1', 70), false, '2027-01-20') ->> 'status' as st \gset
select pg_temp.cek((select bool_and((komponen -> 'penguji1' ->> 'nilai') is not null and (komponen -> 'penguji1' ->> 'saya')::boolean
                                    and komponen -> 'penguji1' ->> 'status' = 'draf' and not (komponen -> 'penguji1' ->> 'final')::boolean)
                    from sipintas.prgg_rekap_saya(:'per')),
       'NRW: drafnya sendiri terlihat (ditandai draf, milik saya)');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select bool_and((komponen -> 'penguji1' ->> 'nilai') is null and (komponen -> 'penguji1' ->> 'kontribusi') is null
                                    and komponen -> 'penguji1' ->> 'status' = 'draf' and komponen -> 'penguji1' ->> 'penilai' is not null)
                    from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1),
       'DYN: draf penilai lain tidak terlihat angkanya (hanya status & nama penilai)');
select pg_temp.cek((select bool_and(komponen -> 'penguji2' ->> 'status' = 'belum') from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1)
              and (select bool_and(nilai_akhir is null and huruf is null) from sipintas.prgg_rekap_saya(:'per')),
       'status "belum" untuk penilai yang belum mengisi; nilai akhir kosong');
select pg_temp.sebagai(pg_temp.email('NRW'));
select sipintas.prgg_kirim_nilai(:'pen_p1', pg_temp.skor_lengkap(:'pen_p1', 70), true, '2027-01-20') ->> 'status' as st \gset
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select bool_and((komponen -> 'penguji1' ->> 'nilai')::numeric > 70 and (komponen -> 'penguji1' ->> 'final')::boolean
                                    and komponen -> 'penguji1' ->> 'tanggal' = '2027-01-20')
                    from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1)
              and (select bool_and(tanggal = '2027-01-20') from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1),
       'setelah final: nilai penguji 1 terlihat oleh DYN; tanggal responsi = tanggal penguji');
select sipintas.prgg_kirim_nilai(:'pen_pb', pg_temp.skor_lengkap(:'pen_pb', 75), true, '2027-01-25') ->> 'status' as st \gset
select pg_temp.cek((select bool_and(nilai_akhir is null and not semua_final) from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1)
              and (select bool_and(tanggal = '2027-01-20') from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1),
       'dua dari tiga final: nilai akhir belum muncul; tanggal responsi tetap tanggal penguji (bukan pembimbing)');
select pg_temp.sebagai(pg_temp.email('HST'));
select sipintas.prgg_kirim_nilai(:'pen_p2', pg_temp.skor_lengkap(:'pen_p2', 80), true, '2027-01-21') ->> 'status' as st \gset
create temp table rs2 on commit drop as select * from sipintas.prgg_rekap_saya(:'per') where mk_id = :mk1;
select pg_temp.cek((select count(*) from pg_temp.rs2) = 3 and (select bool_and(semua_final and nilai_akhir is not null and huruf is not null) from pg_temp.rs2)
              and (select bool_and(tanggal = '2027-01-20') from pg_temp.rs2)
              and (select bool_and(round((komponen -> 'pembimbing' ->> 'kontribusi')::numeric + (komponen -> 'penguji1' ->> 'kontribusi')::numeric
                                         + (komponen -> 'penguji2' ->> 'kontribusi')::numeric, 2) = nilai_akhir) from pg_temp.rs2),
       'ketiga final: nilai akhir = jumlah kontribusi 50/25/25; huruf muncul');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((select count(*) from pg_temp.rs2 s join sipintas.prgg_rekap(:mk1) r on r.mahasiswa_id = s.mahasiswa_id
                    where r.nilai_akhir = s.nilai_akhir and r.huruf = s.huruf) = 3,
       'nilai akhir sama dengan rekap admin');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap_saya(:'per')) = 0,
       'admin PRGG yang bukan penilai: rekap dosen kosong (admin memakai prgg_rekap)');

-- ---------- 5. Anggota mundur: tidak dapat nilai akhir ----------
select sipintas.prgg_kelola_anggota(:'kel1', 'ubah', jsonb_build_object('mahasiswa_id',
  (select m.orang_id from core.mahasiswa m where m.nim = '22/999303/TK/99303'), 'status', 'mundur')) is not null as x \gset
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select r.status = 'mundur' and r.nilai_akhir is null from sipintas.prgg_rekap_saya(:'per') r
                    join core.mahasiswa m on m.orang_id = r.mahasiswa_id where m.nim = '22/999303/TK/99303' and r.mk_id = :mk1),
       'anggota mundur tetap terlihat tetapi tanpa nilai akhir');
rollback;
\echo 'SEMUA UJI REKAP DOSEN PRGG LULUS'
