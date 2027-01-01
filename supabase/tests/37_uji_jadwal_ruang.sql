-- =====================================================================
-- Uji ruang briefing praktikum dan daftar kuliah di SGLC (migrasi 20270101000400).
-- Dijalankan SETELAH 34, 35, dan 36 pada DB yang sama (db_jadwal.sh). Kesamaan dengan halaman diuji di uji_jadwal_aturan.js.
-- =====================================================================
\set ON_ERROR_STOP 1
\o /dev/null
\ir data_jadwal/bantu.sql
create or replace function pg_temp.atur() returns jsonb language sql stable as $$ select pg_temp.data() -> 'semester' -> 'aturan' $$;
create or replace function pg_temp.ada(p text) returns boolean language sql volatile as $$ select pg_temp.masalah('Uji ruang') ~ ('(^|,)' || p || '(,|$)') $$;
create or replace function pg_temp.sgl() returns text language sql stable as $$ select 'L:' || (r ->> 'id') from jsonb_array_elements(pg_temp.data() -> 'ruang_luar') r where r ->> 'nama' like 'SGLC (%' $$;
create or replace function pg_temp.di_sglc(p_program text, p_ke int, p_nama text, p_atur jsonb default null) returns boolean language sql security definer as $$ select private.jd_di_sglc(coalesce(p_atur, private.jd_aturan_bawaan()), p_program, p_ke, p_nama) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---------- 1. Bawaan, dan semester yang aturannya masih versi 20270101000300 ----------
update pesanruang.jd_semester set aturan = '{}';
select pg_temp.cek((select aturan -> 'briefing' = '["1.1"]' and aturan -> 'sglc' -> 'semester' = '[1]' and jsonb_array_length(aturan -> 'sglc' -> 'mk') = 7 and aturan -> 'tingkat' @> '{"sglc":2,"ruangbriefing":2}' from pesanruang.jd_semester where kode = '2026-2'), 'bawaan: 1.1 untuk briefing, semester 1 dan tujuh MK di SGLC, keduanya diutamakan');
select pg_temp.cek(pg_temp.di_sglc('S1', 1, 'Statistika I') and pg_temp.di_sglc('S1', 2, ' fisika ii ') and pg_temp.di_sglc('S1', 2, 'Keterampilan Masa Depan Berkelanjutan') and pg_temp.di_sglc('S1', 6, 'Humaniora Digital'), 'di SGLC: semester 1, Fisika II, Keterampilan Masa Depan, Humaniora Digital');
select pg_temp.cek(not pg_temp.di_sglc('S1', 2, 'Hitung Perataan') and not pg_temp.di_sglc('S1', null, 'Seminar') and not pg_temp.di_sglc('IUP', 1, 'Kalkulus') and not pg_temp.di_sglc('S1', 1, 'Kalkulus', '{}'), 'di departemen: semester 2 lainnya, MK tanpa semester, IUP');
alter table pesanruang.jd_semester disable trigger trg_aturan;
update pesanruang.jd_semester set aturan = jsonb_set((aturan - 'sglc') - 'briefing', '{tingkat}', (aturan -> 'tingkat') - 'ruangbriefing' || '{"sglc":1}');
alter table pesanruang.jd_semester enable trigger trg_aturan;
\ir ../migrations/20270101000400_pesanruang_jadwal_ruang.sql
\o /dev/null
select pg_temp.cek((select aturan ? 'sglc' and aturan -> 'briefing' = '["1.1"]' and aturan -> 'tingkat' @> '{"sglc":2,"ruangbriefing":2}' from pesanruang.jd_semester where kode = '2026-2'), 'semester lama: daftar dipasang, tingkat SGLC naik menjadi diutamakan');

-- ---------- 2. Simpan ----------
set role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"briefing":["X.9"]}')$q$, 'ruang briefing yang tidak ada', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"sglc":[1]}')$q$, 'daftar SGLC bukan objek', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"sglc":{"semester":[1],"mk":["  "]}}')$q$, 'nama MK kosong', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"sglc":{"semester":["satu"]}}')$q$, 'semester bukan angka', '22023');
select pg_temp.cek(pesanruang.jd_simpan_aturan('2026-2', '{"briefing":["III.5","III.5","1.1"],"sglc":{"semester":[2,2,9,1],"mk":[" Geologi ","geologi","Kalkulus"]},"tingkat":{"maksmhs":0,"jedamhs":0,"maksdosen":0,"jedadosen":0}}')
  @> '{"briefing":["1.1","III.5"],"sglc":{"semester":[1,2],"mk":["Geologi","Kalkulus"]}}', 'yang ganda dan di luar rentang dibuang');

-- ---------- 3. Pemeriksaan ----------
select pesanruang.jd_simpan_aturan('2026-2', '{"briefing":["1.1"],"sglc":{"semester":[1],"mk":["kalkulus uji"]}}');
select pesanruang.jd_buat_simulasi('2026-2', 'kuliah', 'Uji ruang');
select pg_temp.taruh('Uji ruang', '2A Hitung Perataan Uji', 1, 1, 1, 'D:III.5');
select pg_temp.cek(not pg_temp.ada('sglc') and not pg_temp.ada('ruangbriefing'), 'MK semester 2 di III.5: sesuai');
select pg_temp.taruh('Uji ruang', '2A Hitung Perataan Uji', 1, 1, 1, 'D:1.1');
select pg_temp.cek(pg_temp.ada('ruangbriefing') and not pg_temp.ada('ruangbriefing!'), 'kuliah di 1.1: perhatian, tidak menghalangi final');
select pg_temp.taruh('Uji ruang', '2A Hitung Perataan Uji', 1, 1, 1, pg_temp.sgl());
select pg_temp.cek(pg_temp.ada('sglc') and not pg_temp.ada('ruangbriefing'), 'MK departemen ditaruh di SGLC: ditandai');
select pg_temp.taruh('Uji ruang', '2A Hitung Perataan Uji', 1, null, null, null);
select pg_temp.taruh('Uji ruang', '2A Kalkulus Uji', 1, 1, 1, 'D:III.5');
select pg_temp.cek(pg_temp.ada('sglc'), 'MK yang terdaftar di SGLC ditaruh di departemen: ditandai');
select pg_temp.taruh('Uji ruang', '2A Kalkulus Uji', 1, 1, 1, pg_temp.sgl());
select pg_temp.taruh('Uji ruang', '4A Praktikum Sistem Informasi Geografis', 1, 2, 1, 'D:Lab Geokom', '1.1');
select pg_temp.cek(not pg_temp.ada('sglc') and not pg_temp.ada('ruangbriefing'), 'di SGLC dan briefing praktikum di 1.1: sesuai');
select pesanruang.jd_bolehkan((pg_temp.sim('Uji ruang') ->> 'id')::uuid, 'ruangbriefing|contoh', 'Ruang lain sedang diperbaiki');
select pg_temp.cek(jsonb_array_length(pg_temp.sim('Uji ruang') -> 'izin') = 1, 'pemakaian ruang briefing bisa dibolehkan dengan alasan');

-- ---------- 4. Dijalankan ulang ----------
select pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"sglc":1}}');
reset role;
\ir ../migrations/20270101000400_pesanruang_jadwal_ruang.sql
\o /dev/null
select pg_temp.cek((select aturan -> 'sglc' -> 'mk' = '["kalkulus uji"]' and (aturan -> 'tingkat' ->> 'sglc')::int = 1 from pesanruang.jd_semester where kode = '2026-2'), 'migrasi dijalankan ulang tidak menimpa daftar dan tingkat yang sudah diubah');
select pg_temp.cek(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'private' and p.proname like 'jd\_%' and has_function_privilege('authenticated', p.oid, 'execute')), 'fungsi private tetap tertutup');
-- dikembalikan untuk uji berikutnya
set role authenticated; select pg_temp.sebagai('sigitm@ugm.ac.id'); select pesanruang.jd_hapus_simulasi((pg_temp.sim('Uji ruang') ->> 'id')::uuid); reset role; update pesanruang.jd_semester set aturan = '{}';
\o
\echo LULUS 37_uji_jadwal_ruang
