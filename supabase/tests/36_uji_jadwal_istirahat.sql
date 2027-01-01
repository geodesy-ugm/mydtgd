-- =====================================================================
-- Uji batas kelas per hari, jeda, dan pengambilan jadwal semester lain (migrasi 20270101000300).
-- Dijalankan SETELAH 34 dan 35 pada DB yang sama (db_jadwal.sh). Kesamaan dengan halaman diuji di uji_jadwal_aturan.js.
-- =====================================================================
\set ON_ERROR_STOP 1
\o /dev/null
\ir data_jadwal/bantu.sql
create or replace function pg_temp.atur() returns jsonb language sql stable as $$ select pg_temp.data() -> 'semester' -> 'aturan' $$;
create or replace function pg_temp.ada(p text) returns boolean language sql volatile as $$ select pg_temp.masalah('Uji istirahat') ~ ('(^|,)' || p || '(,|$)') $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');

-- ---------- 1. Simpan ----------
select pg_temp.cek(pg_temp.atur() -> 'istirahat' = '{"maks":3,"maks_dosen":3,"jeda":40}', 'bawaan: 3 kelas sehari, jeda 40 menit');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"maks":0}}')$q$, 'batas 0 kelas', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"maks_dosen":13}}')$q$, 'batas 13 kelas', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"jeda":181}}')$q$, 'jeda 181 menit', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"jeda":""}}')$q$, 'jeda kosong', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"lain":1}}')$q$, 'batas yang tidak dikenal', '22023');
select pg_temp.cek(pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"jeda":"50"},"tingkat":{"maksmhs":2,"jedamhs":2,"maksdosen":1,"jedadosen":1}}') -> 'istirahat' = '{"maks":3,"maks_dosen":3,"jeda":50}', 'hanya jeda yang diubah; batasnya tetap');
select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"jeda":40}}');

-- ---------- 2. Pemeriksaan ----------
select pesanruang.jd_buat_simulasi('2026-2', 'kuliah', 'Uji istirahat');
select pg_temp.taruh('Uji istirahat', '4A Sistem Informasi Geografis', 1, 1, 1, 'D:III.5');
select pg_temp.taruh('Uji istirahat', '4A Praktikum Sistem Informasi Geografis', 1, 1, 7, 'D:III.5');
select pg_temp.cek(not pg_temp.ada('jedamhs'), 'pagi lalu siang: ada jeda');
select pg_temp.taruh('Uji istirahat', '4A Sistem Informasi Geografis', 1, 1, 5, 'D:III.5');
select pg_temp.cek(not pg_temp.ada('jedamhs'), 'sebelum dan sesudah istirahat siang: 40 menit dihitung jeda');
select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"jeda":50}}');
select pg_temp.cek(pg_temp.ada('jedamhs'), 'jeda diminta 50 menit: istirahat siang tidak cukup');
select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"jeda":0}}');
select pg_temp.taruh('Uji istirahat', '4A Sistem Informasi Geografis', 1, 1, 10, 'D:III.5');
select pg_temp.cek(not pg_temp.ada('jedamhs'), 'jeda 0: tidak diperiksa');
select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"jeda":40}}');
select pg_temp.cek(pg_temp.ada('jedamhs'), 'praktikum 13.00-15.30 lalu kuliah 15.35: tanpa jeda');
select pg_temp.taruh('Uji istirahat', '2A Hitung Perataan Uji', 1, 3, 1, 'D:III.5');
select pg_temp.taruh('Uji istirahat', '2A Kalkulus Uji', 1, 3, 4, 'D:III.5');
select pg_temp.taruh('Uji istirahat', '2A Pemrograman Komputer', 1, 3, 7, 'D:III.5');
select pg_temp.cek(not pg_temp.ada('maksmhs'), 'tiga kelas 2A sehari: masih boleh');
select pg_temp.taruh('Uji istirahat', '2A Hitung Perataan Uji', 2, 3, 3, 'D:III.5');
select pg_temp.cek(not pg_temp.ada('maksmhs') and pg_temp.masalah('Uji istirahat') ~ 'jedamhs', 'pertemuan kedua dari kelas yang sama tidak menambah hitungan, tetapi kini menempel pada Kalkulus');
select pg_temp.taruh('Uji istirahat', '2A Hitung Perataan Uji', 2, null, null, null);
select pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"maks":2}}');
select pg_temp.cek((select count(*) from pg_temp.periksa((pg_temp.sim('Uji istirahat') ->> 'id')::uuid) m where m.kunci = 'maksmhs|S1|2|3' and not m.keras and m.a is null) = 1, 'batas 2: satu catatan per angkatan per hari');

-- ---------- 3. Tingkat wajib menghalangi final, dan bisa dibolehkan ----------
select pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"maksmhs":3}}');
select pg_temp.cek(pg_temp.masalah('Uji istirahat') ~ 'maksmhs!', 'dinaikkan menjadi wajib: bentrok');
select pesanruang.jd_bolehkan((pg_temp.sim('Uji istirahat') ->> 'id')::uuid, 'maksmhs|S1|2|3', 'Kelas lapangan hanya dua minggu');
select pesanruang.jd_bolehkan((pg_temp.sim('Uji istirahat') ->> 'id')::uuid, 'jedamhs|a|b', 'contoh'), pesanruang.jd_bolehkan((pg_temp.sim('Uji istirahat') ->> 'id')::uuid, 'maksdosen|a|1', 'contoh'), pesanruang.jd_bolehkan((pg_temp.sim('Uji istirahat') ->> 'id')::uuid, 'jedadosen|a|b', 'contoh');
select pg_temp.cek(jsonb_array_length(pg_temp.sim('Uji istirahat') -> 'izin') = 4, 'keempat aturan baru bisa dibolehkan dengan alasan');
reset role;
select pg_temp.cek(not exists (select 1 from private.jd_penghalang((pg_temp.sim('Uji istirahat') ->> 'id')::uuid) p where p::text like '%maksmhs%'), 'yang dibolehkan tidak menghalangi final');

-- ---------- 4. Semester berikutnya ----------
set role authenticated;
select pesanruang.jd_simpan_semester('2027-2', pg_temp.kalender());
select pg_temp.cek(pesanruang.jd_data('2027-2') -> 'semester' -> 'aturan' -> 'istirahat' = pg_temp.atur() -> 'istirahat'
  and (pesanruang.jd_data('2027-2') -> 'semester' -> 'aturan' -> 'tingkat' ->> 'maksmhs')::int = 3, 'semester baru memakai batas dan tingkat semester terakhir');
select pg_temp.cek(pesanruang.jd_impor('2027-2', (select jsonb_build_array(jsonb_build_object('mk_id', m ->> 'mk_id', 'program', 'S1', 'ke', 4, 'sifat', 'W', 'teori', 2, 'praktikum', 0, 'ujian', false, 'kelas', '[{"jenis":"teori","label":"A","kuota":70}]'::jsonb))
  from jsonb_array_elements(pg_temp.data() -> 'mk') m where m ->> 'nama' = 'Sistem Informasi Geografis' and m ->> 'program' = 'S1')) @> '{"mk":1}', 'impor ke semester baru');
select pg_temp.cek((pesanruang.jd_data('2027-2') -> 'mk' -> 0 ->> 'ujian')::boolean = false, 'tanda tidak diujikan dari semester asal ikut');
select pesanruang.jd_hapus_semester('2027-2');
reset role;
insert into siporto.mk_ekuivalen (mk_id, mk_lama_id) select a.id, b.id from (select id from siporto.mata_kuliah order by id limit 1) a, (select id from siporto.mata_kuliah order by id desc limit 1) b;
set role authenticated;
select pg_temp.cek(jsonb_array_length(pesanruang.jd_setara()) = 1 and jsonb_array_length(pesanruang.jd_setara() -> 0) = 2, 'padanan MK antarkurikulum terbaca');
select pg_temp.sebagai('bukan.siapa@ugm.ac.id');
select pg_temp.harus_gagal('select pesanruang.jd_setara()', 'orang tanpa akses membaca padanan', '42501');
reset role;
delete from siporto.mk_ekuivalen;

-- ---------- 5. Dijalankan ulang ----------
\ir ../migrations/20270101000300_pesanruang_jadwal_istirahat.sql
\ir ../migrations/20270101000400_pesanruang_jadwal_ruang.sql
\o /dev/null
select pg_temp.cek((select (aturan -> 'istirahat' ->> 'maks')::int = 2 and (aturan -> 'tingkat' ->> 'maksmhs')::int = 3 from pesanruang.jd_semester where kode = '2026-2'), 'migrasi dijalankan ulang tidak menimpa batas yang sudah diubah');
select pg_temp.cek(not has_function_privilege('anon', 'pesanruang.jd_setara()', 'execute') and not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'private' and p.proname like 'jd\_%' and has_function_privilege('authenticated', p.oid, 'execute')), 'hak panggil tetap tertutup');
-- dikembalikan untuk uji berikutnya
set role authenticated; select pg_temp.sebagai('sigitm@ugm.ac.id');
select pesanruang.jd_hapus_simulasi((pg_temp.sim('Uji istirahat') ->> 'id')::uuid), pesanruang.jd_simpan_aturan('2026-2', '{"istirahat":{"maks":3},"tingkat":{"maksmhs":2}}');
\o
\echo LULUS 36_uji_jadwal_istirahat
