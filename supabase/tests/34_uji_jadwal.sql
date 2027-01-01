-- =====================================================================
-- Uji Simulasi Jadwal Kuliah & Ujian (migrasi 20270101000100, dengan aturan 20270101000200 terpasang). Data rekaan (data_jadwal/benih.sql), tanpa data pribadi.
-- DB uji: bash supabase/tests/db_jadwal.sh. Berhenti pada kegagalan pertama. Tanggal relatif terhadap hari ini, jadi bisa dijalankan kapan saja.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
\t on
\o /dev/null
\ir data_jadwal/bantu.sql

-- ---------- 1. Akses ----------
set role anon;
select pg_temp.sebagai(null);
select pg_temp.harus_gagal('select pesanruang.jd_data()', 'anon membaca simulasi jadwal', '42501');
reset role; set role authenticated;
create or replace function pg_temp.semua_ditolak(siapa text) returns void language plpgsql as $$
declare q text;
begin
  foreach q in array array['jd_data()', 'jd_katalog(''2026-2'')', 'jd_impor(''2026-2'', ''[{}]'')', 'jd_simpan_semester(''2026-2'', ''{}'')', 'jd_simpan_aturan(''2026-2'', ''{}'')', 'jd_hapus_semester(''2026-2'')', 'jd_simpan_mk(gen_random_uuid(), ''{}'')',
    'jd_atur_kelas(array[gen_random_uuid()], ''{}'')', 'jd_hapus_mk(array[gen_random_uuid()])', 'jd_simpan_ruang(''2026-2'', ''{}'')', 'jd_hapus_ruang(gen_random_uuid())', 'jd_buat_simulasi(''2026-2'', ''kuliah'', ''x'')',
    'jd_ubah_simulasi(gen_random_uuid(), ''{}'')', 'jd_hapus_simulasi(gen_random_uuid())', 'jd_simpan_posisi(gen_random_uuid(), 1, ''[]'')', 'jd_simpan_ujian(gen_random_uuid(), 1, ''[]'')', 'jd_bolehkan(gen_random_uuid(), ''x'', ''y'')',
    'jd_final(gen_random_uuid(), true)', 'jd_terbitkan(gen_random_uuid(), true)', 'jd_tarik(''2026-2'', ''kuliah'')'] loop
    begin execute 'select pesanruang.' || q; exception when insufficient_privilege then continue; when others then raise exception 'GAGAL: % memanggil % -> % %', siapa, q, sqlstate, sqlerrm; end;
    raise exception 'GAGAL: % bisa memanggil %', siapa, q;
  end loop;
  raise notice 'OK  % ditolak di 20 RPC', siapa;
end $$;
grant execute on function pg_temp.semua_ditolak(text) to authenticated;
select pg_temp.sebagai('herisutanta@ugm.ac.id'); select pg_temp.semua_ditolak('dosen biasa');
select pg_temp.sebagai('adminruang@ugm.ac.id'); select pg_temp.semua_ditolak('admin Pesan Ruang');
select pg_temp.cek(pesanruang.saya() @> '{"admin":true,"jadwal":false}', 'admin Pesan Ruang: tombol Simulasi Jadwal tidak tampil');
select pg_temp.sebagai('mhs1@mail.ugm.ac.id'); select pg_temp.semua_ditolak('mahasiswa');
select pg_temp.sebagai('sigitm@ugm.ac.id'); select pg_temp.cek((pesanruang.saya() ->> 'jadwal')::boolean, 'sigitm@: tombol tampil');
select pg_temp.sebagai('geodesi@ugm.ac.id'); select pg_temp.cek((pesanruang.saya() ->> 'jadwal')::boolean and (pesanruang.jd_data() -> 'saya' ->> 'ubah')::boolean, 'geodesi@: tombol tampil & boleh mengubah');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id'); select pg_temp.cek((pesanruang.saya() ->> 'jadwal')::boolean and pesanruang.jd_data() -> 'saya' ->> 'level' = 'superadmin', 'superadmin MyDTGD: otomatis punya akses');
select pg_temp.harus_gagal('select count(*) from pesanruang.jd_mk', 'tabel tidak bisa dibaca langsung', '42501');
select pg_temp.harus_gagal('insert into pesanruang.jd_semester (kode) values (''2030-1'')', 'tabel tidak bisa ditulis langsung', '42501');
select pg_temp.harus_gagal('select private.jd_penghalang(gen_random_uuid())', 'fungsi private tidak bisa dipanggil', '42501');

-- ---------- 2. Semester & ruang luar ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek(pesanruang.jd_data() -> 'semester' = 'null'::jsonb and pesanruang.jd_data() -> 'daftar' = '[]'::jsonb and jsonb_array_length(pesanruang.jd_data() -> 'slot') = 12, 'sebelum ada semester: kosong, 12 slot');
select pg_temp.cek(pesanruang.jd_data() -> 'slot' -> 0 = '{"no":1,"mulai":"07:15","selesai":"08:05"}' and pesanruang.jd_data() -> 'slot' -> 11 ->> 'selesai' = '18:05', 'slot 1 07.15-08.05 sampai slot 12 berakhir 18.05');
select pg_temp.cek((pesanruang.jd_data() -> 'usulan' ->> 'uts_mulai')::date = date_trunc('week', (pesanruang.jd_data() -> 'usulan' ->> 'kuliah_mulai')::date)::date + 49
  and extract(isodow from (pesanruang.jd_data() -> 'usulan' ->> 'uas_mulai')::date) = 1, 'usulan kalender: UTS minggu ke-8, UAS mulai Senin');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_semester('2026-3', pg_temp.kalender())$q$, 'kode semester salah', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender() - 'uts_mulai')$q$, 'tanggal UTS kosong', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender(jsonb_build_object('uas_mulai', pg_temp.t(100))))$q$, 'UAS sebelum kuliah selesai', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender('{"kuliah_mulai":"31-02-2027"}'))$q$, 'tanggal ngawur', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender('{"bawaan":{"S1W":[0,70]}}'))$q$, 'bawaan jumlah kelas 0', '22023');
select pg_temp.cek(pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender()) @> '{"ok":true,"baru":true}', 'semester Genap 2026/2027 disiapkan');
reset role; select pg_temp.tanpa_istirahat(); set role authenticated;
select pg_temp.cek((select count(*) from jsonb_array_elements(pg_temp.data() -> 'ruang_luar') r where (r ->> 'bebas')::boolean) = 2 and pg_temp.sim('Simulasi 1') is not null, 'semester baru: 2 ruang bersama (SGLC menyusul, Lapangan) + Simulasi 1');
select pg_temp.cek(pg_temp.data() -> 'semester' ->> 'label' = 'Genap 2026/2027' and pg_temp.data() -> 'semester' -> 'bawaan' -> 'S1W' = '[2,70]' and pg_temp.data() -> 'semester' -> 'slot_tutup' = '[506]', 'bawaan: wajib 2 kelas x 70, Jumat slot 6 ditutup');
select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender('{"jumat_tutup":false}'));
select pg_temp.cek(pg_temp.data() -> 'semester' -> 'slot_tutup' = '[]', 'Jumat 11.30 bisa dibuka');
select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender('{"jumat_tutup":true}'));
select pg_temp.cek(pesanruang.jd_simpan_ruang('2026-2', '{"nama_banyak":["4B2"," 11B1 ","5B3","4b2"],"kapasitas":"100","jatah":[11,12,21,99]}') = 3, 'tambah 3 ruang SGLC sekaligus (nama ganda dibuang)');
select pg_temp.cek((select r -> 'jatah' = '[11,12,21]' and (r ->> 'kapasitas')::int = 100 and r ->> 'gedung' = 'SGLC' from jsonb_array_elements(pg_temp.data() -> 'ruang_luar') r where r ->> 'nama' = '4B2'), 'kapasitas & jatah waktu tersimpan, jatah tidak sah dibuang');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_ruang('2026-2', '{"nama_banyak":["4b2"]}')$q$, 'nama ruang ganda', '23505');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_ruang('2026-2', '{"nama":"X1","kapasitas":"0"}')$q$, 'kapasitas 0', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_ruang('2026-2', '{"nama":" "}')$q$, 'nama ruang kosong', '22023');

-- ---------- 3. Katalog & impor ----------
select pg_temp.simpan('kat', pesanruang.jd_katalog('2026-2')::text);
create or replace function pg_temp.kat(p_kode text) returns jsonb language sql stable as $$ select m from jsonb_array_elements(pg_temp.ambil('kat')::jsonb -> 'mk') m where m ->> 'kode' = p_kode $$;
create or replace function pg_temp.bm(p_prog text, p_kode text) returns jsonb language sql stable as $$ select pg_temp.ambil('kat')::jsonb -> 'bm' -> (p_prog || '|' || (pg_temp.kat(p_kode) ->> 'id')) $$;
grant execute on function pg_temp.kat(text), pg_temp.bm(text, text) to authenticated;
select pg_temp.cek((pg_temp.kat('TKGD262205') ->> 'praktikum')::int = 1 and (pg_temp.kat('TKGD262403') ->> 'praktikum')::int = 1 and (pg_temp.kat('TKGD262402') ->> 'praktikum')::int = 0, 'praktikum bawaan: Pemrograman Komputer 2+1, Praktikum SIG seluruhnya, SIG tidak');
select pg_temp.cek((pg_temp.kat('TKGD262601') ->> 'ke')::int = 6 and (pg_temp.kat('TKD214711') ->> 'ke')::int = 7 and (pg_temp.kat('TKGD262802') ->> 'ta')::boolean, 'semester MK pilihan dibaca dari kodenya; Skripsi bertanda');
select pg_temp.cek((pg_temp.kat('TKGD262401') ->> 'tawar')::boolean and jsonb_array_length(pg_temp.kat('TKGD262401') -> 'pengampu') = 1, 'penawaran & pengampu SIPORTO terbaca');
select pg_temp.cek(jsonb_array_length(pg_temp.bm('S1','TKGD262402') -> 'kelas') = 2 and jsonb_array_length(pg_temp.bm('S1','TKGD262402') -> 'kelas' -> 0 -> 'dosen') = 2 and pg_temp.bm('S1','TKGD262404') -> 'kelas' -> 0 ->> 'luar' = 'MIPA'
  and pg_temp.bm('S1','TKGD262404') -> 'kelas' -> 1 ->> 'luar' = 'Dosen luar', 'Beban Mengajar: kelas A & B, dosen, dan dosen luar terbaca');
select pg_temp.cek((select count(*) from jsonb_each(pg_temp.ambil('kat')::jsonb -> 'bm') b, jsonb_array_elements(b.value -> 'kelas') k, jsonb_object_keys(k) z where z not in ('label','n','luar','dosen')) = 0, 'angka beban mengajar tidak ikut dikirim');
-- baris impor: program, kode, ke, sifat, teori, praktikum, [[jenis,label,kuota,dosen...]]
create or replace function pg_temp.org(p_kode text) returns text language sql stable as $$ select d ->> 'id' from jsonb_array_elements(pg_temp.data() -> 'dosen') d where d ->> 'kode' = p_kode $$;
create or replace function pg_temp.baris(p_prog text, p_kode text, ke int, sifat text, teori int, prak int, kelas jsonb) returns jsonb language sql stable as $$
  select jsonb_build_object('program', p_prog, 'mk_id', pg_temp.kat(p_kode) ->> 'id', 'ke', coalesce(ke::text, ''), 'sifat', sifat, 'teori', teori, 'praktikum', prak, 'kelas',
    (select jsonb_agg(jsonb_build_object('jenis', k ->> 0, 'label', k ->> 1, 'kuota', (k ->> 2)::int, 'luar', '', 'dosen', (select coalesce(jsonb_agg(pg_temp.org(x) order by o), '[]') from unnest(string_to_array(nullif(k ->> 3, ''), '/')) with ordinality z(x, o)))) from jsonb_array_elements(kelas) k)) $$;
grant execute on function pg_temp.org(text), pg_temp.baris(text, text, int, text, int, int, jsonb) to authenticated;
select pg_temp.harus_gagal($q$select pesanruang.jd_impor('2026-2', '[]')$q$, 'impor kosong', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_impor('2025-2', jsonb_build_array(pg_temp.baris('S1','TKGD262402',4,'W',2,0,'[["teori","A",70,"CLV/HST"]]')))$q$, 'semester belum disiapkan', 'P0002');
select pg_temp.harus_gagal($q$select pesanruang.jd_impor('2026-2', jsonb_build_array(pg_temp.baris('S2','TKGD262402',4,'W',2,0,'[["teori","A",70,"CLV/HST"]]')))$q$, 'MK S1 diimpor sebagai S2', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_impor('2026-2', jsonb_build_array(pg_temp.baris('S1','TKGD262402',4,'W',2,0,'[["teori","A",70,"CLV"],["teori","a",70,"CLV"]]')))$q$, 'label kelas ganda', '23505');
select pg_temp.harus_gagal($q$select pesanruang.jd_impor('2026-2', jsonb_build_array(pg_temp.baris('S1','TKGD262402',4,'W',0,0,'[["teori","A",70,"CLV"]]')))$q$, 'SKS nol', '22023');
select pg_temp.cek(jsonb_array_length(pg_temp.data() -> 'mk') = 0, 'impor yang gagal tidak meninggalkan data');
select pg_temp.cek(pesanruang.jd_impor('2026-2', jsonb_build_array(
  pg_temp.baris('S1','TKGD262201',2,'W',2,0,'[["teori","A",70,"AAA/BBB"],["teori","B",70,"AAA/BBB"]]'),
  pg_temp.baris('S1','TKGD262204',2,'W',3,0,'[["teori","A",70,"TAD/HST/DYN"],["teori","B",70,"TAD/HST/DYN"]]'),
  pg_temp.baris('S1','TKGD262205',2,'W',2,1,'[["teori","A",70,"CLV/CPT"],["teori","B",70,"CLV/CPT"],["praktikum","A",70,"CPT"],["praktikum","B",70,"CPT"],["praktikum","C",30,"CCC"]]'),
  pg_temp.baris('S1','TKGD262402',4,'W',2,0,'[["teori","A",70,"CLV/HST"],["teori","B",70,"CLV/HST"]]'),
  pg_temp.baris('S1','TKGD262403',4,'W',0,1,'[["praktikum","A",70,"CLV"],["praktikum","B",70,"CLV"]]'),
  pg_temp.baris('S1','TKGD262404',4,'W',2,0,'[["teori","A",70,""],["teori","B",70,""]]'),
  pg_temp.baris('S1','TKGD262601',6,'PW',2,0,'[["teori","A",70,"CCC"]]'), pg_temp.baris('S1','TKGD262602',6,'PW',2,0,'[["teori","A",70,"BBB"]]'), pg_temp.baris('S1','TKGD262603',6,'W',3,0,'[["teori","A",70,"DLN"]]'),
  pg_temp.baris('S1','UNKU260001',6,'U',2,0,'[["teori","A",70,""]]'), pg_temp.baris('S1','UNKU260002',6,'U',2,0,'[["teori","A",20,""]]'),
  pg_temp.baris('IUP','TKGD262402',4,'W',2,0,'[["teori","IUP",15,"TAD"]]'), pg_temp.baris('S2','TKD226201',null,'W',3,0,'[["teori","A",40,"DLN"]]'))) @> '{"mk":13,"kelas":22,"dilewati":0}', 'impor 13 MK, 22 kelas');
select pg_temp.cek(pesanruang.jd_impor('2026-2', jsonb_build_array(pg_temp.baris('S1','TKGD262402',4,'W',2,0,'[["teori","A",70,"CLV"]]'))) @> '{"mk":0,"dilewati":1}', 'impor ulang MK yang sama dilewati, tidak menimpa');
select pg_temp.cek((select k -> 'pola' from jsonb_array_elements(pg_temp.data() -> 'kelas') k where k ->> 'judul' = '2A Hitung Perataan Uji') = '[2,1]' and (select k -> 'pola' from jsonb_array_elements(pg_temp.data() -> 'kelas') k where k ->> 'judul' = '2A Praktikum Pemrograman Komputer') = '[3]', 'pola bawaan: 3 SKS = 2 + 1, praktikum 1 SKS = 3 slot');
select pg_temp.cek(pg_temp.kls('4IUP Sistem Informasi Geografis') is not null and pg_temp.kls('Referensi Uji S2') is not null and pg_temp.kls('4A Praktikum Sistem Informasi Geografis') is not null, 'nama kelas: 4IUP ..., ... S2, 4A Praktikum ...');
select pg_temp.cek((select m ->> 'ujian' from jsonb_array_elements(pg_temp.data() -> 'mk') m where m ->> 'kode' = 'TKGD262403') = 'false', 'MK praktikum murni: tanpa ujian');
select pg_temp.cek((pesanruang.jd_katalog('2026-2') -> 'mk' @> jsonb_build_array(jsonb_build_object('kode','TKGD262402','ada', jsonb_build_array('S1','IUP')))), 'katalog menandai MK yang sudah ada');

-- ---------- 4. Ubah MK & kelas ----------
create or replace function pg_temp.penuh(p_mk text, p_ubah jsonb default '{}') returns jsonb language sql stable as $$
  select jsonb_build_object('ke', m ->> 'ke', 'sifat', m ->> 'sifat', 'teori', m ->> 'sks_teori', 'praktikum', m ->> 'sks_praktikum', 'ujian', m -> 'ujian', 'catatan', '', 'kelas',
    (select jsonb_agg(jsonb_build_object('id', k ->> 'id', 'jenis', k ->> 'jenis', 'label', k ->> 'label', 'kuota', k -> 'kuota', 'pola', k -> 'pola', 'peserta', coalesce(k -> 'peserta', '[]'), 'luar', '', 'dosen', k -> 'dosen') order by k ->> 'jenis', k ->> 'label')
     from jsonb_array_elements(pg_temp.data() -> 'kelas') k where k ->> 'mk' = p_mk)) || p_ubah
  from jsonb_array_elements(pg_temp.data() -> 'mk') m where m ->> 'id' = p_mk $$;
grant execute on function pg_temp.penuh(text, jsonb) to authenticated;
select pg_temp.simpan('sigA', pg_temp.kls('4A Sistem Informasi Geografis')); select pg_temp.simpan('sigB', pg_temp.kls('4B Sistem Informasi Geografis'));
select pesanruang.jd_simpan_mk(pg_temp.mk('TKGD262402')::uuid, jsonb_set(jsonb_set(pg_temp.penuh(pg_temp.mk('TKGD262402')), '{kelas,0,label}', '"B"'), '{kelas,1,label}', '"A"'));
select pg_temp.cek(pg_temp.kls('4B Sistem Informasi Geografis') = pg_temp.ambil('sigA'), 'tukar label A <-> B diterima');
select pesanruang.jd_simpan_mk(pg_temp.mk('TKGD262402')::uuid, jsonb_set(jsonb_set(pg_temp.penuh(pg_temp.mk('TKGD262402')), '{kelas,0,label}', '"B"'), '{kelas,1,label}', '"A"'));
select pg_temp.cek(pg_temp.kls('4A Sistem Informasi Geografis') = pg_temp.ambil('sigA'), 'label dikembalikan');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_mk(pg_temp.mk('TKGD262402')::uuid, pg_temp.penuh(pg_temp.mk('TKGD262402'), '{"kelas":[]}'))$q$, 'MK tanpa kelas', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_mk(pg_temp.mk('TKGD262402')::uuid, jsonb_set(pg_temp.penuh(pg_temp.mk('TKGD262402')), '{kelas,0,jenis}', '"praktikum"'))$q$, 'kelas praktikum padahal SKS praktikum 0', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_mk(pg_temp.mk('TKGD262402')::uuid, jsonb_set(pg_temp.penuh(pg_temp.mk('TKGD262402')), '{kelas,0,kuota}', '0'))$q$, 'kuota 0', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_mk(pg_temp.mk('TKGD262402')::uuid, jsonb_set(pg_temp.penuh(pg_temp.mk('TKGD262402')), '{kelas,0,dosen}', jsonb_build_array(gen_random_uuid())))$q$, 'dosen tidak dikenal', '22023');
select pesanruang.jd_atur_kelas(array[pg_temp.ambil('sigA'), pg_temp.ambil('sigB')]::uuid[], jsonb_build_object('kuota', 60, 'dosen', jsonb_build_array(pg_temp.org('HST'), pg_temp.org('CLV'), pg_temp.org('AAA'), pg_temp.org('Purnama'))));
select pg_temp.cek((select count(*) from jsonb_array_elements(pg_temp.data() -> 'kelas') k where k ->> 'id' in (pg_temp.ambil('sigA'), pg_temp.ambil('sigB')) and (k ->> 'kuota')::int = 60 and jsonb_array_length(k -> 'dosen') = 4 and k -> 'dosen' ->> 0 = pg_temp.org('HST')) = 2,
  'ubah cepat kelas A & B: kuota, 4 dosen berurutan (termasuk purnatugas tanpa kode)');
select pesanruang.jd_atur_kelas(array[pg_temp.ambil('sigA'), pg_temp.ambil('sigB')]::uuid[], jsonb_build_object('kuota', 70, 'dosen', jsonb_build_array(pg_temp.org('CLV'), pg_temp.org('HST'))));
select pg_temp.harus_gagal($q$select pesanruang.jd_atur_kelas(array[pg_temp.ambil('sigA')]::uuid[], '{"pola":[7]}')$q$, 'pertemuan 7 slot', '22023');

-- ---------- 5. Posisi & aturan ----------
select pg_temp.taruh('Simulasi 1', '4A Sistem Informasi Geografis', 1, 1, 1, 'D:III.5');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = '', 'satu kelas di ruang cukup: tanpa masalah');
select pg_temp.taruh('Simulasi 1', '4B Sistem Informasi Geografis', 1, 1, 2, 'D:III.6');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'dosen!', 'SIG A & B beririsan 1 slot: dosen CLV & HST bentrok, mahasiswa tidak');
select pg_temp.harus_gagal($q$select pg_temp.taruh('Simulasi 1', '4A Sistem Informasi Geografis', 2, 1, 1, null)$q$, 'pertemuan ke-2 tidak ada', 'P0002');
select pg_temp.harus_gagal($q$select pg_temp.taruh('Simulasi 1', '4A Sistem Informasi Geografis', 1, 1, 12, null)$q$, 'melewati slot terakhir', '22023');
select pg_temp.harus_gagal($q$select pg_temp.taruh('Simulasi 1', '4A Sistem Informasi Geografis', 1, 1, 1, 'D:III.99')$q$, 'ruang tidak ada', 'P0002');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_posisi((pg_temp.sim('Simulasi 1') ->> 'id')::uuid, 1, jsonb_build_array(jsonb_build_object('k', pg_temp.ambil('sigA'), 'n', 1, 'h', 2, 's', 1)))$q$, 'versi lama ditolak', '40001');
select pg_temp.taruh('Simulasi 1', '4B Sistem Informasi Geografis', 1, 1, 3, 'D:III.5');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = '', 'berurutan (slot 1-2 lalu 3-4) di ruang sama: tidak bentrok');
select pg_temp.taruh('Simulasi 1', '4A Geodesi Uji', 1, 1, 1, 'D:III.6');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'mahasiswa!', '4A di dua MK pada jam sama: mahasiswa bentrok');
select pg_temp.taruh('Simulasi 1', '4A Geodesi Uji', 1, null, null, null); select pg_temp.taruh('Simulasi 1', '4B Geodesi Uji', 1, 1, 1, 'D:III.6');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = '', '4A dan 4B berbeda kelas: boleh bersamaan');
select pg_temp.taruh('Simulasi 1', '2A Kalkulus Uji', 1, 1, 1, 'D:III.5');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'ruang!,sglc', 'beda angkatan di ruang sama: ruang bentrok; tahun pertama di luar SGLC diberi catatan');
select pg_temp.taruh('Simulasi 1', '2A Kalkulus Uji', 1, 1, 1, 'D:III.4');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'kapasitas!,ruangprioritas,sglc', 'kuota 70 di ruang 20 kursi: kapasitas bentrok');
select pg_temp.simpan('4B2', r ->> 'id') from jsonb_array_elements(pg_temp.data() -> 'ruang_luar') r where r ->> 'nama' = '4B2';
select pg_temp.taruh('Simulasi 1', '2A Kalkulus Uji', 1, 1, 1, 'L:' || pg_temp.ambil('4B2'));
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = '', 'ruang SGLC dalam jatah (Senin sesi 1): bersih');
select pg_temp.taruh('Simulasi 1', '2A Kalkulus Uji', 1, 3, 1, 'L:' || pg_temp.ambil('4B2'));
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'jatah!', 'ruang SGLC di luar jatah (Rabu): bentrok jatah');
select pg_temp.taruh('Simulasi 1', '2A Kalkulus Uji', 1, 5, 5, 'L:' || (select r ->> 'id' from jsonb_array_elements(pg_temp.data() -> 'ruang_luar') r where r ->> 'nama' like 'SGLC (%'));
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'jam!,jamkosong', 'Jumat slot 5-6 memakai jam salat Jumat: bentrok jam');
select pg_temp.taruh('Simulasi 1', '2A Kalkulus Uji', 1, 2, 6, 'L:' || (select r ->> 'id' from jsonb_array_elements(pg_temp.data() -> 'ruang_luar') r where r ->> 'nama' like 'SGLC (%'));
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'jam!', 'slot 6-7 memotong jeda siang: bentrok jam');
select pg_temp.taruh('Simulasi 1', '2A Kalkulus Uji', 1, 4, 1, null);
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'tanparuang', 'jam tanpa ruang: hanya catatan');
-- MK pilihan seangkatan boleh bersamaan (catatan), pilihan vs wajib tidak; MK universitas vs universitas boleh
select pg_temp.taruh('Simulasi 1', '6A Kecerdasan Uji', 1, 2, 1, 'D:III.1'); select pg_temp.taruh('Simulasi 1', '6A Infrastruktur Uji', 1, 2, 1, 'D:III.2');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'pilihan,tanparuang', 'dua MK pilihan seangkatan bersamaan: catatan saja');
select pg_temp.taruh('Simulasi 1', '6A Aplikasi Uji', 2, 2, 2, 'D:III.3'); select pesanruang.jd_atur_kelas(array[pg_temp.kls('6A Aplikasi Uji')]::uuid[], '{"kuota":40}');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'pilihan,pilihanwajib!,pilihanwajib!,ruangprioritas,tanparuang', 'MK wajib seangkatan dengan dua MK pilihan: bentrok pilihan & wajib');
select pg_temp.taruh('Simulasi 1', '6A Aplikasi Uji', 2, null, null, null);
select pg_temp.taruh('Simulasi 1', '6A Agama Uji Satu', 1, 3, 1, 'D:III.1'); select pg_temp.taruh('Simulasi 1', '6A Agama Uji Dua', 1, 3, 1, 'D:III.4');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'pilihan,pilihan,ruangprioritas,tanparuang', 'MK universitas (agama) bersamaan: catatan saja');
-- praktikum: laboratorium, ruang pengarahan, kelas tambahan C bercampur
select pg_temp.taruh('Simulasi 1', '2C Praktikum Pemrograman Komputer', 1, 4, 1, 'D:Lab CAGE', 'III.3');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'kapasitasprak,mahasiswa!,pilihan,pilihan,ruangprioritas,tanparuang', 'kelas C (campuran A & B) bentrok dengan 2A; kapasitas lab hanya catatan');
select pesanruang.jd_atur_kelas(array[pg_temp.kls('2C Praktikum Pemrograman Komputer')]::uuid[], '{"peserta":["b"]}');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') = 'kapasitasprak,pilihan,pilihan,ruangprioritas,tanparuang', 'kelas C khusus mahasiswa B: tidak bentrok dengan 2A');
select pg_temp.taruh('Simulasi 1', 'Referensi Uji S2', 2, 4, 1, 'D:III.3');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') like '%ruang!%', 'ruang pengarahan dipakai kelas lain di slot pertama: ruang bentrok');
select pg_temp.taruh('Simulasi 1', 'Referensi Uji S2', 2, 4, 2, 'D:III.3');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') not like '%ruang!%', 'setelah slot pertama ruang pengarahan bebas lagi');
select pg_temp.taruh('Simulasi 1', '4A Praktikum Sistem Informasi Geografis', 1, 4, 7, 'D:III.1');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') like '%jenisruang%', 'praktikum di ruang kuliah: catatan');
select pg_temp.taruh('Simulasi 1', '4A Praktikum Sistem Informasi Geografis', 1, 4, 7, 'D:Lab Geokom');
-- mengubah pola: pertemuan yang hilang ikut keluar dari papan
select pg_temp.taruh('Simulasi 1', '2A Hitung Perataan Uji', 1, 5, 1, null); select pg_temp.taruh('Simulasi 1', '2A Hitung Perataan Uji', 2, 5, 12, null);
select pesanruang.jd_atur_kelas(array[pg_temp.kls('2A Hitung Perataan Uji')]::uuid[], '{"pola":[3]}');
select pg_temp.cek((select count(*) from jsonb_array_elements(pg_temp.sim('Simulasi 1') -> 'posisi') p where p ->> 0 = pg_temp.kls('2A Hitung Perataan Uji')) = 1, 'pola 2+1 menjadi 3: pertemuan ke-2 dilepas');
select pesanruang.jd_atur_kelas(array[pg_temp.kls('2A Hitung Perataan Uji')]::uuid[], '{"pola":[2,1]}'); select pg_temp.taruh('Simulasi 1', '2A Hitung Perataan Uji', 1, null, null, null);

-- ---------- 6. Simulasi: salin, nama, izin, final ----------
select pg_temp.simpan('s2', pesanruang.jd_buat_simulasi('2026-2', 'kuliah', 'Simulasi 2', (pg_temp.sim('Simulasi 1') ->> 'id')::uuid)::text);
select pg_temp.cek(jsonb_array_length(pg_temp.sim('Simulasi 2') -> 'posisi') = jsonb_array_length(pg_temp.sim('Simulasi 1') -> 'posisi') and jsonb_array_length(pg_temp.sim('Simulasi 2') -> 'posisi') > 8, 'salin simulasi: semua letak ikut');
select pg_temp.harus_gagal($q$select pesanruang.jd_buat_simulasi('2026-2', 'kuliah', 'simulasi 2')$q$, 'nama simulasi ganda', '23505');
select pg_temp.harus_gagal($q$select pesanruang.jd_ubah_simulasi(pg_temp.ambil('s2')::uuid, '{"nama":" "}')$q$, 'nama kosong', '22023');
select pg_temp.taruh('Simulasi 2', '4B Sistem Informasi Geografis', 1, 1, 1, 'D:III.1'); select pg_temp.taruh('Simulasi 2', '4B Geodesi Uji', 1, 1, 7, 'D:III.6');
select pg_temp.cek(pg_temp.masalah('Simulasi 1') not like '%dosen!%' and pg_temp.masalah('Simulasi 2') like '%dosen!%', 'mengubah salinan tidak mengubah aslinya');
select pg_temp.cek(pesanruang.jd_final(pg_temp.ambil('s2')::uuid, true) @> '{"ok":false,"bentrok":[{"jenis":"dosen"}]}' and not (pg_temp.sim('Simulasi 2') ->> 'final')::boolean, 'final ditolak selama ada bentrok');
select pg_temp.simpan('kunci', kunci) from pg_temp.periksa(pg_temp.ambil('s2')::uuid) where keras;
select pg_temp.harus_gagal($q$select pesanruang.jd_bolehkan(pg_temp.ambil('s2')::uuid, 'ruang|D:III.1|x|y', 'alasan')$q$, 'bentrok ruang tidak bisa dibolehkan', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_bolehkan(pg_temp.ambil('s2')::uuid, pg_temp.ambil('kunci'), ' ')$q$, 'izin tanpa alasan', '22023');
select pesanruang.jd_bolehkan(pg_temp.ambil('s2')::uuid, pg_temp.ambil('kunci'), 'Mengajar bergantian tiap minggu');
select pg_temp.cek(pesanruang.jd_final(pg_temp.ambil('s2')::uuid, true) = '{"ok":true}', 'bentrok dosen dibolehkan dengan alasan: bisa final');
select pg_temp.cek((pg_temp.sim('Simulasi 2') ->> 'final')::boolean and pg_temp.sim('Simulasi 2') -> 'izin' -> 0 ->> 'alasan' = 'Mengajar bergantian tiap minggu', 'status final & alasan izin tersimpan');
select pg_temp.harus_gagal($q$select pg_temp.taruh('Simulasi 2', '4B Geodesi Uji', 1, 1, 9, 'D:III.6')$q$, 'simulasi final dikunci', '55000');
select pg_temp.harus_gagal($q$select pesanruang.jd_hapus_simulasi(pg_temp.ambil('s2')::uuid)$q$, 'simulasi final tidak bisa dihapus', '55000');
select pesanruang.jd_final((pg_temp.sim('Simulasi 1') ->> 'id')::uuid, true);
select pg_temp.cek((pg_temp.sim('Simulasi 1') ->> 'final')::boolean and not (pg_temp.sim('Simulasi 2') ->> 'final')::boolean, 'hanya satu final: Simulasi 1 menggantikan Simulasi 2');
select pesanruang.jd_final((pg_temp.sim('Simulasi 1') ->> 'id')::uuid, false);
select pg_temp.harus_gagal($q$select pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true)$q$, 'terbit sebelum final', '55000');
select pg_temp.sebagai('lihatjadwal@ugm.ac.id');
select pg_temp.cek(jsonb_array_length(pg_temp.data() -> 'mk') = 13 and not (pg_temp.data() -> 'saya' ->> 'ubah')::boolean, 'pemantau: bisa melihat');
select pg_temp.harus_gagal($q$select pesanruang.jd_hapus_simulasi(pg_temp.ambil('s2')::uuid)$q$, 'pemantau menghapus simulasi', '42501');
select pg_temp.harus_gagal($q$select pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, false)$q$, 'pemantau melihat pratinjau terbit', '42501');

-- ---------- 7. Terbit ke Pesan Ruang ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
-- Simulasi 2: 4A SIG & 4B SIG Senin 1 (III.5, III.1), 4B Geodesi Senin 7 (III.6), 6A Kecerdasan & Infrastruktur Selasa 1, Agama Rabu 1, 2A Kalkulus Kamis tanpa ruang,
-- 2C praktikum Kamis 1 (Lab CAGE + pengarahan III.3), Referensi S2 Kamis 2 (III.3), 4A Praktikum SIG Kamis 7 (Lab Geokom)
select pesanruang.jd_final(pg_temp.ambil('s2')::uuid, true);
select pg_temp.simpan('pra', pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, false)::text);
-- Senin 13x (16 minggu - 2 UTS - 1 libur), Selasa/Rabu/Kamis 14x; baris: Senin 3, Selasa 2, Rabu 2, Kamis 4
select pg_temp.cek((pg_temp.ambil('pra')::jsonb ->> 'tambah')::int = 13 * 3 + 14 * 8 and (pg_temp.ambil('pra')::jsonb ->> 'seri')::int = 11 and pg_temp.ambil('pra')::jsonb -> 'bentrok' = '[]', 'pratinjau: 151 agenda dari 11 seri (UTS & libur dilewati)');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal'$q$) = 0, 'pratinjau tidak menulis apa pun');
-- pesanan orang lain di III.5 Senin minggu ke-2 jam 08.00 -> dilaporkan, tidak ditimpa
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.t(7), 'ruang', 'III.5', 'mulai', '08:00', 'selesai', '09:00', 'acara', 'Rapat Uji', 'pic', 'HST', 'kirim_email', false));
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.simpan('h', pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true)::text);
select pg_temp.cek((pg_temp.ambil('h')::jsonb ->> 'tambah')::int = 150 and jsonb_array_length(pg_temp.ambil('h')::jsonb -> 'bentrok') = 1 and pg_temp.ambil('h')::jsonb -> 'bentrok' -> 0 ->> 'dengan' like 'Rapat Uji%' and pg_temp.ambil('h')::jsonb -> 'bentrok' -> 0 ->> 'acara' = '4A Sistem Informasi Geografis',
  'terbit: 150 masuk, 1 dilaporkan bentrok dengan Rapat Uji');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal'$q$) = 150 and pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara = 'Rapat Uji'$q$) = 1, 'pesanan orang lain utuh');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal' and acara = '4A Sistem Informasi Geografis' and ruang_kode = 'III.5' and mulai = '07:15' and selesai = '08:55' and pic = 'CLV/HST' and peserta = 70 and tipe = 'berulang' and extract(isodow from tanggal) = 1$q$) = 12, 'isi agenda: nama, jam, ruang, PIC kode dosen, kuota');
select pg_temp.cek(pg_temp.hitung(format($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal' and (tanggal between %L and %L or tanggal = %L or tanggal not between %L and %L)$q$, pg_temp.t(49), pg_temp.t(60), pg_temp.t(14), pg_temp.t(0), pg_temp.t(109))) = 0, 'tidak ada agenda di masa UTS, hari libur, dan di luar masa kuliah');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal' and acara like '2A Kalkulus%'$q$) = 0, 'kelas tanpa ruang departemen tidak diterbitkan');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal' and ruang_kode = 'III.3' and acara like '2C Praktikum%(pengarahan)' and mulai = '07:15' and selesai = '08:05'$q$) = 14, 'ruang pengarahan terbit hanya untuk slot pertama');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal' and acara = 'Referensi Uji S2' and pic = 'DLN'$q$) = 14, 'nama MK S2 dan PIC');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal' and acara = '4B Geodesi Uji' and pic = 'Pengajaran DTGD'$q$) = 13, 'tanpa dosen: PIC Pengajaran DTGD');
select pg_temp.cek(pg_temp.hitung($q$select count(distinct seri_id) from pesanruang.pesanan where sumber = 'jadwal'$q$) = 11, 'satu seri berulang per pertemuan mingguan');
select pg_temp.cek((pg_temp.data() -> 'terbit' ->> 'kuliah')::int = 150 and pg_temp.sim('Simulasi 2') ->> 'terbit_oleh' = 'Sigit Uji', 'status terbit tercatat');
select pg_temp.cek((pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true)) @> '{"tambah":0,"hapus":0,"tetap":150}', 'terbit ulang tanpa perubahan: tidak ada yang berubah');
-- dosen pengampu: tag peserta -> Pengingat portal & tanda Diundang; penerbit tidak dianggap pemesan
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.peserta t join pesanruang.pesanan p on p.id = t.pesanan_id where p.sumber = 'jadwal' and p.acara = '4A Sistem Informasi Geografis' and t.nilai = 'herisutanta@ugm.ac.id'$q$) = 12, 'dosen pengampu menjadi peserta agenda');
select pg_temp.cek((select count(*) from jsonb_array_elements(pesanruang.agenda(pg_temp.t(0), pg_temp.t(0))) a where (a ->> 'saya')::boolean) = 0, 'penerbit: agenda terbitan bukan "pesanan saya"');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select count(*) from jsonb_array_elements(pesanruang.agenda(pg_temp.t(0), pg_temp.t(0))) a where (a ->> 'diundang')::boolean and a ->> 'acara' like '4_ Sistem Informasi Geografis') = 2, 'dosen pengampu: kuliahnya bertanda Diundang');
select pg_temp.simpan('id1', pg_temp.hitung(format($q$select id from pesanruang.pesanan where sumber = 'jadwal' and acara = '4B Geodesi Uji' and tanggal = %L$q$, pg_temp.t(7)))::text);
select pg_temp.harus_gagal($q$select pesanruang.ubah(pg_temp.ambil('id1')::bigint, '{"acara":"X"}', null, 'satu')$q$, 'dosen biasa mengubah agenda terbitan', '42501');
select pg_temp.cek((pesanruang.rincian(pg_temp.ambil('id1')::bigint) ->> 'jumlah_peserta')::int = 70, 'detail agenda: jumlah partisipan ada (kunci terpisah dari daftar undangan)');
-- pengelola jadwal (bukan admin Pesan Ruang) mengubah & menghapus langsung di Pesan Ruang
select pg_temp.sebagai('geodesi@ugm.ac.id');
select pg_temp.cek((pesanruang.rincian(pg_temp.ambil('id1')::bigint) ->> 'ubah')::boolean and pesanruang.ubah(pg_temp.ambil('id1')::bigint, '{"ruang":"III.1","kirim_email":true}', null, 'satu') @> '{"ok":true}', 'pengelola jadwal lain memindah satu pertemuan ke III.1');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.notifikasi$q$) = 0, 'tanpa pemilik: tidak ada email yang diantre');
select pg_temp.cek((pesanruang.hapus(pg_temp.hitung(format($q$select id from pesanruang.pesanan where sumber = 'jadwal' and acara = '4B Geodesi Uji' and tanggal = %L$q$, pg_temp.t(21))), 'satu')) @> '{"ok":true,"jumlah":1}', 'satu pertemuan dihapus manual');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true)) @> '{"tambah":0,"hapus":0,"manual":1,"dihapus_manual":1}', 'terbit ulang: perubahan manual dan penghapusan manual dihormati');
select pg_temp.cek((pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true, '{"pulihkan":true}')) @> '{"tambah":1,"hapus":0,"manual":1,"dihapus_manual":1}', 'opsi pulihkan mengembalikan yang dihapus');
-- simulasi diubah -> hanya selisihnya yang berganti
select pesanruang.jd_final(pg_temp.ambil('s2')::uuid, false); select pg_temp.taruh('Simulasi 2', '4B Geodesi Uji', 1, 2, 7, 'D:III.6'); select pesanruang.jd_final(pg_temp.ambil('s2')::uuid, true);
select pg_temp.cek((pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true)) @> '{"tambah":14,"hapus":12,"manual":1}', 'pindah Senin ke Selasa: 14 masuk, 12 lama dihapus, 1 yang diubah manual dibiarkan');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.seri r where r.jd_kunci is not null and not exists (select 1 from pesanruang.pesanan p where p.seri_id = r.id)$q$) = 0, 'tidak ada seri yatim');
-- data kelas berubah setelah final sampai menimbulkan bentrok -> terbit ditolak
select pesanruang.jd_atur_kelas(array[pg_temp.kls('6A Infrastruktur Uji')]::uuid[], jsonb_build_object('dosen', jsonb_build_array(pg_temp.org('CCC'))));
select pg_temp.cek(pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true) @> '{"ok":false,"alasan":"bentrok"}', 'dosen diganti setelah final hingga bentrok: terbit ditolak');
select pesanruang.jd_atur_kelas(array[pg_temp.kls('6A Infrastruktur Uji')]::uuid[], jsonb_build_object('dosen', jsonb_build_array(pg_temp.org('BBB'))));
select pg_temp.harus_gagal($q$select pesanruang.jd_hapus_semester('2026-2')$q$, 'hapus semester yang masih terbit', '55000');
-- masa kuliah yang sudah berjalan: agenda lampau tidak dibuat
select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender(jsonb_build_object('kuliah_mulai', pg_temp.t(-35))));
select pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true);
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal' and tanggal < private.pr_hari_ini()$q$) = 0, 'terbit saat semester berjalan: hanya mulai hari ini');
select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender());
select pg_temp.cek((pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true, '{"tandai":false}') ->> 'hapus')::int > 0, 'kalender dikembalikan: kelebihan agenda dihapus');
select pg_temp.cek(pesanruang.jd_tarik('2026-2', 'kuliah') @> '{"ok":true,"manual":1}' and pg_temp.hitung($q$select count(*) from pesanruang.pesanan where sumber = 'jadwal'$q$) = 1, 'tarik: semua agenda terbitan hilang kecuali yang diubah manual');
select pg_temp.cek((pesanruang.jd_terbitkan(pg_temp.ambil('s2')::uuid, true) ->> 'tambah')::int = 151, 'setelah ditarik bisa diterbitkan lagi penuh');
select pesanruang.jd_tarik('2026-2', 'kuliah');

-- ---------- 8. Ujian ----------
select pg_temp.simpan('u1', pesanruang.jd_buat_simulasi('2026-2', 'uts', 'UTS 1')::text);
create or replace function pg_temp.uji(p_sim text, p_mk text, p_t date, p_i int, p_r jsonb, p_prog text default 'S1') returns int language sql volatile as $$
  select pesanruang.jd_simpan_ujian(pg_temp.ambil(p_sim)::uuid, null, jsonb_build_array(jsonb_build_object('m', pg_temp.mk(p_mk, p_prog), 't', p_t, 'i', p_i, 'r', p_r))) $$;
grant execute on function pg_temp.uji(text, text, date, int, jsonb, text) to authenticated;
select pg_temp.cek(pg_temp.sim('UTS 1', 'uts') -> 'pengaturan' @> '{"maks":2,"isi":100,"sabtu":false}' and jsonb_array_length(pg_temp.sim('UTS 1', 'uts') -> 'pengaturan' -> 'sesi') = 3, 'simulasi ujian baru: 3 sesi, maksimal 2 per hari');
select pg_temp.uji('u1', 'TKGD262402', pg_temp.t(49), 1, '["D:III.6"]');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = '', 'SIG A+B (140 peserta) di III.6 (190): bersih');
select pg_temp.uji('u1', 'TKGD262404', pg_temp.t(49), 1, '["D:III.5"]');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = 'kapasitas!,mahasiswa!', 'MK semester 4 lain di sesi yang sama: mahasiswa bentrok; 140 peserta di 80 kursi: kapasitas bentrok');
select pg_temp.uji('u1', 'TKGD262404', pg_temp.t(49), 2, '["D:III.5","D:III.2"]');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = '', 'dua ruang 80 + 80 cukup untuk 140 peserta; sesi berbeda');
select pg_temp.uji('u1', 'TKGD262201', pg_temp.t(49), 2, '["D:III.6","D:III.2"]');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = 'ruang!,ulang', 'III.2 dipakai dua ujian bersamaan; ujian semester 2 dan 4 serentak menyulitkan yang mengulang');
select pg_temp.uji('u1', 'TKGD262201', pg_temp.t(49), 3, '["D:III.6"]');
select pg_temp.uji('u1', 'TKGD262601', pg_temp.t(50), 1, '["D:III.1"]'); select pg_temp.uji('u1', 'TKGD262602', pg_temp.t(50), 2, '["D:III.1"]'); select pg_temp.uji('u1', 'TKGD262603', pg_temp.t(50), 3, '[]');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = 'padat,padat,padat,tanparuang', 'tiga ujian sehari satu angkatan: catatan padat; tanpa ruang: catatan');
select pg_temp.uji('u1', 'TKGD262603', pg_temp.t(54), 1, '["D:III.1"]');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = 'libur!', 'Sabtu tanpa izin: bentrok tanggal');
select pesanruang.jd_ubah_simulasi(pg_temp.ambil('u1')::uuid, '{"pengaturan":{"sesi":[["07:30","09:30"],["10:00","12:00"],["13:00","15:00"]],"maks":2,"isi":50,"sabtu":true}}');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = 'kapasitas!,kapasitas!,kapasitas!,kapasitas!,kapasitas!', 'Sabtu dibuka; duduk berselang (50 persen) membuat kapasitas kurang');
select pg_temp.harus_gagal($q$select pesanruang.jd_ubah_simulasi(pg_temp.ambil('u1')::uuid, '{"pengaturan":{"sesi":[["07:30","09:30"],["09:00","11:00"]]}}')$q$, 'sesi tumpang-tindih', '22023');
select pesanruang.jd_ubah_simulasi(pg_temp.ambil('u1')::uuid, '{"pengaturan":{"sesi":[["07:30","09:30"],["10:00","12:00"],["13:00","15:00"]],"maks":2,"isi":100,"sabtu":true}}');
select pg_temp.uji('u1', 'TKGD262402', pg_temp.t(49), 1, '["D:III.1"]', 'IUP');
select pg_temp.cek(pg_temp.masalah('UTS 1', 'uts') = '', 'SIG IUP di sesi yang sama dengan SIG reguler: angkatan berbeda, dosen berbeda');
select pg_temp.cek(pesanruang.jd_final(pg_temp.ambil('u1')::uuid, true) = '{"ok":true}', 'simulasi UTS final');
select pg_temp.cek(pesanruang.jd_terbitkan(pg_temp.ambil('u1')::uuid, true) @> '{"ok":true,"tambah":8,"hapus":0}', 'UTS terbit: 7 ujian di 8 ruang');
select pg_temp.cek(pg_temp.hitung(format($q$select count(*) from pesanruang.pesanan where acara = 'UTS Geodesi Uji (4A, 4B)' and tipe = 'harian' and tanggal = %L and mulai = '10:00' and selesai = '12:00' and grup_id is not null and peserta is null$q$, pg_temp.t(49))) = 2
  and pg_temp.hitung($q$select count(distinct grup_id) from pesanruang.pesanan where acara = 'UTS Geodesi Uji (4A, 4B)'$q$) = 1, 'ujian dua ruang: satu grup, nama "UTS Geodesi Uji (4A, 4B)"');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara = 'UTS Sistem Informasi Geografis (4A, 4B)' and peserta = 140 and pic = 'CLV/HST'$q$) = 1 and pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara = 'UTS Sistem Informasi Geografis (4IUP)' and peserta = 15$q$) = 1, 'ujian satu ruang: peserta = jumlah kuota');
select pg_temp.simpan('a1', pesanruang.jd_buat_simulasi('2026-2', 'uas', 'UAS 1', pg_temp.ambil('u1')::uuid)::text);
select pg_temp.cek(jsonb_array_length(pg_temp.sim('UAS 1', 'uas') -> 'ujian') = 0 and pg_temp.sim('UAS 1', 'uas') -> 'pengaturan' -> 'sesi' -> 0 ->> 0 = '07:30', 'UAS disalin dari UTS: aturan sesi ikut, tanggal tidak');
select pg_temp.uji('a1', 'TKGD262402', pg_temp.t(114), 1, '["D:III.6"]');
select pg_temp.cek(pg_temp.masalah('UAS 1', 'uas') = 'libur!', 'UAS di tanggal merah: bentrok tanggal');
select pg_temp.uji('a1', 'TKGD262402', pg_temp.t(49), 1, '["D:III.6"]');
select pg_temp.cek(pg_temp.masalah('UAS 1', 'uas') = 'libur!', 'UAS di luar dua minggu UAS: bentrok tanggal');
select pg_temp.uji('a1', 'TKGD262402', pg_temp.t(112), 1, '["D:III.6","D:III.6"]');
select pg_temp.cek(pesanruang.jd_final(pg_temp.ambil('a1')::uuid, true) = '{"ok":true}' and pesanruang.jd_terbitkan(pg_temp.ambil('a1')::uuid, true) @> '{"tambah":1}', 'UAS terbit terpisah dari UTS');
select pesanruang.jd_simpan_mk(pg_temp.mk('TKGD262404')::uuid, pg_temp.penuh(pg_temp.mk('TKGD262404'), '{"ujian":false}'));
select pg_temp.cek(pesanruang.jd_terbitkan(pg_temp.ambil('u1')::uuid, true) @> '{"tambah":0,"hapus":2,"tetap":6}', 'MK ditandai tanpa ujian: agenda UTS-nya ditarik saat terbit ulang');
select pg_temp.cek(pesanruang.jd_tarik('2026-2', 'uts') @> '{"dihapus":6}', 'tarik UTS');
select pg_temp.cek((pg_temp.data() -> 'terbit' ->> 'uas')::int = 1 and (pg_temp.data() -> 'terbit' ->> 'uts')::int = 0, 'tarik UTS tidak menyentuh UAS');
select pesanruang.jd_tarik('2026-2', 'uas');

-- ---------- 9. Hapus & semester berikutnya ----------
select pg_temp.harus_gagal($q$select pesanruang.jd_hapus_ruang(pg_temp.ambil('4B2')::uuid) from (select pesanruang.jd_final(pg_temp.ambil('s2')::uuid, false), pg_temp.taruh('Simulasi 2', '2A Kalkulus Uji', 1, 1, 4, 'L:' || pg_temp.ambil('4B2')), pesanruang.jd_final(pg_temp.ambil('s2')::uuid, true)) x$q$, 'hapus ruang yang dipakai simulasi final', '55000');
select pesanruang.jd_final(pg_temp.ambil('s2')::uuid, false); select pg_temp.taruh('Simulasi 2', '2A Kalkulus Uji', 1, 1, 4, 'L:' || pg_temp.ambil('4B2'));
select pesanruang.jd_hapus_ruang(pg_temp.ambil('4B2')::uuid);
select pg_temp.cek((select p ->> 4 is null and p ->> 2 = '1' from jsonb_array_elements(pg_temp.sim('Simulasi 2') -> 'posisi') p where p ->> 0 = pg_temp.kls('2A Kalkulus Uji')), 'hapus ruang luar: jamnya tetap, ruangnya kosong');
select pg_temp.simpan('mk404', m ->> 'mk_id') from jsonb_array_elements(pg_temp.data() -> 'mk') m where m ->> 'kode' = 'TKGD262404';
select pg_temp.jalankan('delete from sipintas.bm_kelas where mk_id = ' || quote_literal(pg_temp.ambil('mk404')));
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek(siporto.hapus_mk(pg_temp.ambil('mk404')::uuid) = 'nonaktif', 'SIPORTO: MK yang dipakai jadwal dinonaktifkan, bukan dihapus');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek(pg_temp.mk('TKGD262404') is not null and not pesanruang.jd_katalog('2026-2') -> 'mk' @> '[{"kode":"TKGD262404"}]', 'MK nonaktif: tetap ada di jadwal, tidak ditawarkan lagi saat impor');
select pesanruang.jd_hapus_mk(array[pg_temp.mk('TKGD262404')]::uuid[]);
select pg_temp.cek(pg_temp.mk('TKGD262404') is null, 'MK dikeluarkan dari jadwal');
select pg_temp.cek(pesanruang.jd_simpan_semester('2027-1', pg_temp.kalender(jsonb_build_object('kuliah_mulai', pg_temp.t(182), 'kuliah_selesai', pg_temp.t(284), 'uts_mulai', pg_temp.t(231), 'uts_selesai', pg_temp.t(242), 'uas_mulai', pg_temp.t(287), 'uas_selesai', pg_temp.t(298)))) ->> 'baru' = 'true', 'semester Gasal 2027/2028 disiapkan');
select pg_temp.cek((select count(*) from jsonb_array_elements(pesanruang.jd_data('2027-1') -> 'ruang_luar') r where r ->> 'nama' in ('11B1','5B3') and r -> 'jatah' = '[]') = 2, 'ruang SGLC semester lalu disalin tanpa jatah waktunya');
select pg_temp.cek((select (m ->> 'praktikum')::int from jsonb_array_elements(pesanruang.jd_katalog('2027-1') -> 'mk') m where m ->> 'kode' = 'TKGD262205') = 1, 'pembagian praktikum semester lalu diingat');
select pesanruang.jd_hapus_semester('2027-1');
select pg_temp.cek(jsonb_array_length(pesanruang.jd_data() -> 'daftar') = 1, 'semester yang belum terbit bisa dihapus');
reset role;
select pg_temp.cek((select count(*) from core.audit_log where tabel like '%jd\_%') > 30 and not exists (select 1 from core.audit_log where tabel like '%jd\_posisi%'), 'audit: semester, MK, kelas, simulasi, izin tercatat; geseran blok tidak');
\o
\echo LULUS 34_uji_jadwal
