-- =====================================================================
-- Uji migrasi 20261223001000_kk_nama_bobot_komponen.sql (23 Des 2026)
-- Dijalankan oleh tests/uji_kk_db.sh pada DB t yang baru dibangun (setelah migrasi, sebelum 04_uji_kk.sql).
-- Jalankan dari akar repo (memakai \i supabase/migrations/...).
-- =====================================================================
\set ON_ERROR_STOP 1
create or replace function pg_temp.cek(ok boolean, pesan text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
create or replace function pg_temp.bobot(p_kode text) returns text language sql as $$
  select string_agg(k.kode || '=' || trim(trailing '.' from trim(trailing '0' from k.bobot::text)), ',' order by k.urutan)
  from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = p_kode $$;
create or replace function pg_temp.buat_periode(p_kode text) returns uuid language plpgsql as $$
declare v uuid;
begin
  perform set_config('request.jwt.claims', json_build_object('email', 'sigitm@ugm.ac.id', 'role', 'authenticated')::text, true);
  set local role authenticated;
  v := sipintas.kk_buat_periode(p_kode, 'Kemah Kerja ' || p_kode);
  reset role;
  return v;
end $$;

-- ---------- 1. nama komponen berubah di semua periode; bobot 2025/2026 tetap
select pg_temp.cek((select count(*) from sipintas.kk_komponen where kode = 'elok' and nama <> 'Tes Awal') = 0
               and (select count(*) from sipintas.kk_komponen where kode = 'pretest' and nama <> 'Ujian Praktik') = 0
               and (select count(*) from sipintas.kk_komponen where kode in ('elok', 'pretest') and grup <> 'Tes Awal & Ujian Praktik') = 0,
   'nama komponen: Pre-test eLOK -> Tes Awal, Pre-test Alat -> Ujian Praktik (semua periode)');
select pg_temp.cek((select count(*) from sipintas.kk_butir b join sipintas.kk_komponen k on k.id = b.komponen_id
                    where k.kode = 'elok' and b.uraian = 'Nilai Tes Awal') = (select count(*) from sipintas.kk_periode)
               and not exists (select 1 from sipintas.kk_komponen where petunjuk ilike '%elok%'),
   'butir & petunjuk Tes Awal tanpa kata eLOK');
select pg_temp.cek(pg_temp.bobot('2025/2026') = 'elok=5,pretest=10,shift1=19,shift2=18,shift3=18,studio=30',
   '2025/2026 (selesai) tetap memakai bobot lama: ' || pg_temp.bobot('2025/2026'));

-- ---------- 2. periode berjalan mendapat bobot baru
select pg_temp.buat_periode('2026/2027') is not null as x \gset
select pg_temp.cek(pg_temp.bobot('2026/2027') = 'elok=5,pretest=10,shift1=19,shift2=18,shift3=18,studio=30'
               and (select k.nama from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027' and k.kode = 'elok') = 'Tes Awal',
   'periode baru (disalin dari 2025/2026) awalnya bobot lama, nama baru');
\i supabase/migrations/20261223001000_kk_nama_bobot_komponen.sql
select pg_temp.cek(pg_temp.bobot('2026/2027') = 'elok=10,pretest=15,shift1=17,shift2=17,shift3=16,studio=25',
   'periode berjalan 2026/2027: Tes Awal 10, Ujian Praktik 15, Shift 1 17, Shift 2 17, Shift 3 16, Studio 25');
select pg_temp.cek(pg_temp.bobot('2025/2026') = 'elok=5,pretest=10,shift1=19,shift2=18,shift3=18,studio=30', '2025/2026 tidak ikut berubah');
\i supabase/migrations/20261223001000_kk_nama_bobot_komponen.sql
select pg_temp.cek(pg_temp.bobot('2026/2027') = 'elok=10,pretest=15,shift1=17,shift2=17,shift3=16,studio=25', 'migrasi aman dijalankan ulang');
select pg_temp.cek((select count(*) from core.audit_log where tabel = 'kk_komponen' and aksi = 'UPDATE') >= 6, 'perubahan bobot tercatat di audit log');

-- ---------- 3. periode baru berikutnya menyalin bobot baru
select pg_temp.buat_periode('2027/2028') is not null as x \gset
select pg_temp.cek(pg_temp.bobot('2027/2028') = 'elok=10,pretest=15,shift1=17,shift2=17,shift3=16,studio=25', 'periode berikutnya menyalin bobot baru');

-- ---------- 4. dua periode belum selesai -> migrasi berhenti, bobot tidak diubah
update sipintas.kk_komponen k set bobot = v.b
  from sipintas.kk_periode p, (values ('elok', 5), ('pretest', 10), ('shift1', 19), ('shift2', 18), ('shift3', 18), ('studio', 30)) as v(kode, b)
 where p.id = k.periode_id and p.kode = '2027/2028' and k.kode = v.kode;
\set ON_ERROR_STOP 0
\echo '(galat "Ada 2 periode KK yang belum selesai" di bawah ini memang diharapkan)'
\i supabase/migrations/20261223001000_kk_nama_bobot_komponen.sql
\set ON_ERROR_STOP 1
select pg_temp.cek(pg_temp.bobot('2027/2028') = 'elok=5,pretest=10,shift1=19,shift2=18,shift3=18,studio=30',
   'dua periode belum selesai: migrasi berhenti tanpa mengubah bobot');

-- ---------- 5. tidak ada periode berjalan -> hanya pemberitahuan
update sipintas.kk_periode set status = 'selesai' where kode in ('2026/2027', '2027/2028');
\i supabase/migrations/20261223001000_kk_nama_bobot_komponen.sql
select pg_temp.cek(pg_temp.bobot('2027/2028') = 'elok=5,pretest=10,shift1=19,shift2=18,shift3=18,studio=30', 'tanpa periode berjalan: bobot tidak diubah');

-- bersihkan: kembalikan ke keadaan sebelum uji 04 (hanya 2025/2026)
delete from sipintas.kk_butir b using sipintas.kk_komponen k, sipintas.kk_periode p
 where k.id = b.komponen_id and p.id = k.periode_id and p.kode in ('2026/2027', '2027/2028');
delete from sipintas.kk_komponen k using sipintas.kk_periode p where p.id = k.periode_id and p.kode in ('2026/2027', '2027/2028');
delete from sipintas.kk_periode where kode in ('2026/2027', '2027/2028');
\echo 'SEMUA UJI BOBOT KK LULUS'
