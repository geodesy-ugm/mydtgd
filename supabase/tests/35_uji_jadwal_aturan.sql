-- =====================================================================
-- Uji aturan & urutan prioritas Simulasi Jadwal (migrasi 20270101000200). Dijalankan SETELAH 34_uji_jadwal.sql pada DB yang sama (db_jadwal.sh).
-- Kecocokan seluruh aturan dengan halaman diuji terpisah: node supabase/tests/uji_jadwal_aturan.js t 2026-2.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
\t on
\o /dev/null
\ir data_jadwal/bantu.sql
create or replace function pg_temp.atur() returns jsonb language sql stable as $$ select pg_temp.data() -> 'semester' -> 'aturan' $$;
create or replace function pg_temp.sgl() returns text language sql stable as $$ select 'L:' || (r ->> 'id') from jsonb_array_elements(pg_temp.data() -> 'ruang_luar') r where r ->> 'nama' like 'SGLC (%' $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---------- 1. Bawaan & simpan ----------
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.jd_semester where jsonb_set(aturan, '{tingkat}', aturan -> 'tingkat' || '{"maksmhs":2,"jedamhs":2,"maksdosen":1,"jedadosen":1,"sglc":2}') || jsonb_build_object('sglc', private.jd_aturan_bawaan() -> 'sglc', 'briefing', private.jd_aturan_bawaan() -> 'briefing') = private.jd_aturan_bawaan()$q$) = 1, 'semester yang sudah ada mendapat aturan bawaan lengkap');
select pg_temp.tanpa_istirahat();
set role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((select string_agg(b ->> 'mk', ',' order by b ->> 'mk') from jsonb_array_elements(pg_temp.atur() -> 'bracket') b) = 'Aljabar Linear,Fisika Dasar,Humaniora Digital,Kalkulus,Kimia Dasar'
  and pg_temp.atur() -> 'kosong' -> 0 @> '{"hari":5,"mulai":"09:00","selesai":"11:00"}' and (select count(*) from jsonb_object_keys(pg_temp.atur() -> 'ruang') k where k in ('III.3','III.4','III.7')) = 3, 'isi bawaan: 5 MK bersama FT, Jumat 09.00-11.00, ruang III.3, III.4, III.7');
select pg_temp.cek(pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":" Kalkulus Uji ","hari":[4,2,2,9],"sesi":1,"mulai":"07:00"},{"mk":"Fisika Uji","hari":["5"],"sesi":"2","mulai":""}]}') -> 'bracket'
  = '[{"mk":"Kalkulus Uji","hari":[2,4],"sesi":1,"mulai":"07:00"},{"mk":"Fisika Uji","hari":[5],"sesi":2,"mulai":null}]', 'jadwal pasti disimpan: nama dirapikan, hari diurutkan');
select pg_temp.cek(pg_temp.atur() -> 'ruang' ? 'III.3' and (pg_temp.atur() -> 'tingkat' ->> 'ulang')::int = 2, 'bagian yang tidak dikirim tidak berubah');
select pg_temp.simpan('lama', pg_temp.atur()::text);
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":"Kalkulus","hari":[2],"sesi":1},{"mk":"KALKULUS","hari":[4],"sesi":1}]}')$q$, 'MK tercantum dua kali', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":" ","hari":[2],"sesi":1}]}')$q$, 'nama MK kosong', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":"Kalkulus","hari":[],"sesi":1}]}')$q$, 'tanpa hari', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":"Kalkulus","hari":[2],"sesi":5}]}')$q$, 'sesi 5', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":"Kalkulus","hari":[2],"sesi":1,"mulai":"10:00"}]}')$q$, 'jam mulai jauh dari sesinya', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":"Kalkulus","hari":[2],"sesi":1,"mulai":"pagi"}]}')$q$, 'jam ngawur', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":{"mk":"Kalkulus"}}')$q$, 'jadwal pasti bukan daftar', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"kosong":[{"hari":5,"mulai":"11:00","selesai":"09:00"}]}')$q$, 'jam kosong terbalik', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"kosong":[{"hari":0,"mulai":"09:00","selesai":"11:00"}]}')$q$, 'jam kosong tanpa hari', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"ruang":{"III.99":["S2"]}}')$q$, 'ruang tidak dikenal', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"ruang":{"III.3":["S4"]}}')$q$, 'program tidak dikenal', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"dosen":1}}')$q$, 'bentrok dosen diturunkan', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"ulang":4}}')$q$, 'tingkat 4', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '[]')$q$, 'aturan bukan objek', '22023');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2031-1', '{}')$q$, 'semester belum ada', 'P0002');
select pg_temp.cek(pg_temp.atur() = pg_temp.ambil('lama')::jsonb, 'yang ditolak tidak mengubah apa pun');
select pg_temp.sebagai('lihatjadwal@ugm.ac.id');
select pg_temp.harus_gagal($q$select pesanruang.jd_simpan_aturan('2026-2', '{}')$q$, 'pemantau mengubah aturan', '42501');
select pg_temp.cek(pg_temp.atur() ? 'bracket', 'pemantau tetap bisa membaca aturannya');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pesanruang.jd_simpan_aturan('2026-2', '{"ruang":{"III.3":["IUP","S2","S2"],"III.4":[],"III.7":["S3","IUP"]},"kosong":[{"hari":5,"mulai":"09:00","selesai":"11:00","ket":"RKD"},{"hari":1,"mulai":"10:00","selesai":"11:00"}]}');
select pg_temp.cek(pg_temp.atur() -> 'ruang' = '{"III.3":["IUP","S2"],"III.7":["IUP","S3"]}' and pg_temp.atur() -> 'kosong' -> 0 ->> 'hari' = '1' and pg_temp.atur() -> 'kosong' -> 0 ->> 'ket' = '', 'ruang tanpa program dibuang, program tidak ganda, jam kosong diurutkan');
select pesanruang.jd_simpan_aturan('2026-2', '{"kosong":[{"hari":5,"mulai":"09:00","selesai":"11:00","ket":"RKD"}]}');

-- ---------- 2. Aturan pada papan ----------
select pg_temp.simpan('at', pesanruang.jd_buat_simulasi('2026-2', 'kuliah', 'Aturan')::text);
select pg_temp.taruh('Aturan', '2A Kalkulus Uji', 1, 1, 1, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') = 'bracket!', 'MK bersama FT di hari yang salah (Senin): bentrok jadwal FT');
select pg_temp.taruh('Aturan', '2A Kalkulus Uji', 1, 2, 3, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') = 'bracket!', 'hari benar tetapi melewati sesi 1: bentrok jadwal FT');
select pg_temp.taruh('Aturan', '2A Kalkulus Uji', 1, 4, 2, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') = '', 'Kamis slot 2-3, utuh di sesi 1: bersih');
select pg_temp.taruh('Aturan', '2B Hitung Perataan Uji', 1, 2, 3, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') = 'jambracket', 'MK lain semester 2 di Selasa sesi 1: diberi perhatian walau belum bertabrakan');
select pg_temp.taruh('Aturan', '2B Hitung Perataan Uji', 1, 5, 3, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') = 'jamkosong', 'Jumat 09.00-10.40: imbauan jam kosong');
select pg_temp.taruh('Aturan', '2B Hitung Perataan Uji', 1, 5, 1, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') = '', 'Jumat 07.15-08.55: di luar jam kosong');
select pg_temp.taruh('Aturan', '4A Sistem Informasi Geografis', 1, 4, 1, 'D:III.5');
select pg_temp.cek(pg_temp.masalah('Aturan') = '', '4A SIG bersamaan dengan 2A Kalkulus: 4A masih bisa mengulang di kelas B yang belum dijadwalkan');
select pg_temp.taruh('Aturan', '2B Kalkulus Uji', 1, 4, 1, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') like '%ulang%' and pg_temp.masalah('Aturan') not like '%ulang!%', 'kedua kelas Kalkulus bersamaan dengan wajib 4A: 4A tidak bisa mengulang (perhatian)');
select pg_temp.cek(pg_temp.hitung(format('select count(*) from private.jd_periksa(%L) where kunci = %L', pg_temp.ambil('at'), 'ulang|' || pg_temp.mk('TKGD262201') || '|teori|S1|4|A')) = 1, 'kuncinya: MK, jenis kelas, dan kelompok mahasiswanya');
select pg_temp.taruh('Aturan', '2B Kalkulus Uji', 1, null, null, null); select pg_temp.taruh('Aturan', '4A Sistem Informasi Geografis', 1, 4, 4, 'D:III.3');
select pg_temp.cek(pg_temp.masalah('Aturan') = 'kapasitas!,ruangprioritas', 'S1 di III.3: kapasitas bentrok dan ruang prioritas IUP/S2');
select pg_temp.taruh('Aturan', '4A Sistem Informasi Geografis', 1, null, null, null);
select pg_temp.taruh('Aturan', '4IUP Sistem Informasi Geografis', 1, 4, 4, 'D:III.3');
select pg_temp.cek(pg_temp.masalah('Aturan') = '', 'IUP di III.3: bersih');

-- ---------- 3. Tingkat menentukan boleh tidaknya final; izin ----------
select pg_temp.taruh('Aturan', '2A Kalkulus Uji', 1, 1, 1, 'D:III.5');
select pg_temp.cek(pesanruang.jd_final(pg_temp.ambil('at')::uuid, true) @> '{"ok":false,"bentrok":[{"jenis":"bracket"}]}', 'final ditolak selama jadwal pasti FT dilanggar');
select pg_temp.cek(pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"bracket":2,"sglc":0}}') -> 'tingkat' @> '{"bracket":2,"sglc":0,"ulang":2}', 'tingkat diubah per aturan');
select pg_temp.cek(pg_temp.masalah('Aturan') = 'bracket' and pesanruang.jd_final(pg_temp.ambil('at')::uuid, true) = '{"ok":true}', 'jadwal FT diturunkan menjadi diutamakan: final boleh; SGLC dimatikan: tidak muncul');
select pesanruang.jd_final(pg_temp.ambil('at')::uuid, false); select pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"bracket":3,"jamkosong":3,"sglc":1}}');
select pg_temp.taruh('Aturan', '2B Hitung Perataan Uji', 1, 5, 4, pg_temp.sgl());
select pg_temp.cek(pg_temp.masalah('Aturan') = 'bracket!,jamkosong!,sglc', 'Jumat kosong dinaikkan menjadi wajib');
select pesanruang.jd_bolehkan(pg_temp.ambil('at')::uuid, 'bracket|' || pg_temp.kls('2A Kalkulus Uji') || ':1', 'Dosen MIPA hanya bisa Senin');
select pesanruang.jd_bolehkan(pg_temp.ambil('at')::uuid, 'jamkosong|' || pg_temp.kls('2B Hitung Perataan Uji') || ':1', 'Tidak ada jam lain');
select pg_temp.cek(pesanruang.jd_final(pg_temp.ambil('at')::uuid, true) = '{"ok":true}', 'pengecualian dengan alasan: final boleh');
select pesanruang.jd_final(pg_temp.ambil('at')::uuid, false);
select pg_temp.harus_gagal(format('select pesanruang.jd_bolehkan(%L, %L, %L)', pg_temp.ambil('at'), x || '|a', 'alasan'), 'membolehkan ' || x, '22023') from unnest(array['ruang','jam','jatah','libur','entah','']) x;
select pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"jamkosong":1}}');
select pesanruang.jd_bolehkan(pg_temp.ambil('at')::uuid, 'bracket|' || pg_temp.kls('2A Kalkulus Uji') || ':1', null);

-- ---------- 4. Terbit: jam fakultas ----------
select pg_temp.taruh('Aturan', '2A Kalkulus Uji', 1, 2, 1, 'D:III.5'); select pg_temp.taruh('Aturan', '2B Kalkulus Uji', 1, 4, 2, 'D:III.5'); select pg_temp.taruh('Aturan', '4B Sistem Informasi Geografis', 1, 2, 4, 'D:III.5');
select pg_temp.cek(pesanruang.jd_final(pg_temp.ambil('at')::uuid, true) = '{"ok":true}' and (pesanruang.jd_terbitkan(pg_temp.ambil('at')::uuid, true) ->> 'ok')::boolean, 'terbit dengan MK bersama FT di ruang departemen');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara = '2A Kalkulus Uji' and sumber = 'jadwal' and (mulai, selesai) = ('07:00', '08:40') and extract(isodow from tanggal) = 2$q$) > 10
  and pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara = '2B Kalkulus Uji' and sumber = 'jadwal' and (mulai, selesai) = ('07:50', '09:30') and extract(isodow from tanggal) = 4$q$) > 10, 'agendanya memakai jam fakultas: slot 1-2 = 07.00-08.40, slot 2-3 = 07.50-09.30');
select pg_temp.cek(pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara = '4B Sistem Informasi Geografis' and sumber = 'jadwal' and (mulai, selesai) = ('09:50', '11:30')$q$) > 10 and pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara in ('2A Kalkulus Uji','2B Kalkulus Uji','4B Sistem Informasi Geografis') and sumber = 'jadwal' and mulai not in ('07:00','07:50','09:50')$q$) = 0, 'MK lain tetap memakai jam slot departemen');
select pesanruang.jd_simpan_aturan('2026-2', '{"bracket":[{"mk":"Kalkulus Uji","hari":[2,4],"sesi":1,"mulai":null}]}');
select pg_temp.cek(pesanruang.jd_terbitkan(pg_temp.ambil('at')::uuid, false) ->> 'tambah' = (pg_temp.hitung($q$select count(*) from pesanruang.pesanan where acara like '2_ Kalkulus Uji' and sumber = 'jadwal'$q$))::text, 'jam fakultas dikosongkan: terbit ulang memindahkan agendanya ke jam departemen');
select pesanruang.jd_tarik('2026-2', 'kuliah'); select pesanruang.jd_final(pg_temp.ambil('at')::uuid, false);

-- ---------- 5. Ujian ----------
select pg_temp.simpan('au', pesanruang.jd_buat_simulasi('2026-2', 'uts', 'UTS aturan')::text);
create or replace function pg_temp.uji(p_mk text, p_t date, p_i int, p_r jsonb) returns int language sql volatile as $$
  select pesanruang.jd_simpan_ujian(pg_temp.ambil('au')::uuid, null, jsonb_build_array(jsonb_build_object('m', pg_temp.mk(p_mk), 't', p_t, 'i', p_i, 'r', p_r))) $$;
grant execute on function pg_temp.uji(text, date, int, jsonb) to authenticated;
select pg_temp.uji('TKGD262201', pg_temp.t(49), 1, '["D:III.6"]'); select pg_temp.uji('TKGD262402', pg_temp.t(49), 1, '["D:III.5","D:III.2"]');
select pg_temp.cek(pg_temp.masalah('UTS aturan', 'uts') = 'ulang', 'ujian wajib semester 2 dan 4 serentak: yang mengulang kesulitan (perhatian)');
select pesanruang.jd_simpan_aturan('2026-2', '{"tingkat":{"u_ulang":3}}');
select pg_temp.cek(pg_temp.masalah('UTS aturan', 'uts') = 'ulang!' and pg_temp.masalah('Aturan') not like '%ulang!%', 'tingkat ujian terpisah dari tingkat kuliah');
select pg_temp.uji('TKGD262402', pg_temp.t(53), 2, '["D:III.5","D:III.2"]');
select pg_temp.cek(pg_temp.masalah('UTS aturan', 'uts') = '', 'Jumat sesi 2 sampai 11.30: boleh');
select pesanruang.jd_ubah_simulasi(pg_temp.ambil('au')::uuid, '{"pengaturan":{"sesi":[["07:30","09:30"],["10:00","12:00"],["13:00","15:00"]]}}');
select pg_temp.cek(pg_temp.masalah('UTS aturan', 'uts') = 'jam!', 'sesi 10.00-12.00 di hari Jumat memotong salat Jumat: bentrok');
select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender('{"jumat_tutup":false}')); select pg_temp.cek(pg_temp.masalah('UTS aturan', 'uts') = '', 'slot salat Jumat dibuka di kalender: tidak diperiksa');
select pesanruang.jd_simpan_semester('2026-2', pg_temp.kalender('{"jumat_tutup":true}'));
select pg_temp.cek((pg_temp.atur() -> 'tingkat' ->> 'u_ulang')::int = 3 and jsonb_array_length(pg_temp.atur() -> 'bracket') = 1, 'menyimpan kalender tidak menyentuh aturan');

-- ---------- 6. Semester berikutnya & jalankan ulang migrasi ----------
select pesanruang.jd_simpan_semester('2027-1', pg_temp.kalender(jsonb_build_object('kuliah_mulai', pg_temp.t(182), 'kuliah_selesai', pg_temp.t(284), 'uts_mulai', pg_temp.t(231), 'uts_selesai', pg_temp.t(242), 'uas_mulai', pg_temp.t(287), 'uas_selesai', pg_temp.t(298))));
select pg_temp.cek(pesanruang.jd_data('2027-1') -> 'semester' -> 'aturan' = pg_temp.atur(), 'semester baru memakai aturan semester terakhir');
select pesanruang.jd_hapus_semester('2027-1');
select pg_temp.simpan('lama', pg_temp.atur()::text);
reset role;
-- izin versi lama: "mahasiswa|..." untuk pilihan lawan wajib (harus berganti nama) dan wajib lawan wajib (tetap)
insert into pesanruang.jd_izin (simulasi_id, kunci, alasan) select pg_temp.ambil('at')::uuid, 'mahasiswa|' || least(a, b) || '|' || greatest(a, b), 'lama' from (values
  (pg_temp.kls('6A Aplikasi Uji') || ':1', pg_temp.kls('6A Kecerdasan Uji') || ':1'), (pg_temp.kls('2A Kalkulus Uji') || ':1', pg_temp.kls('2A Hitung Perataan Uji') || ':2')) v(a, b);
\o /dev/null
\ir ../migrations/20270101000200_pesanruang_jadwal_aturan.sql
\ir ../migrations/20270101000300_pesanruang_jadwal_istirahat.sql
\ir ../migrations/20270101000400_pesanruang_jadwal_ruang.sql
\o /dev/null
select pg_temp.cek((select string_agg(split_part(kunci, '|', 1), ',' order by kunci) from pesanruang.jd_izin where simulasi_id = pg_temp.ambil('at')::uuid and alasan = 'lama') = 'mahasiswa,pilihanwajib', 'migrasi: izin lama pilihan lawan wajib berganti nama, yang lain tetap');
select pg_temp.cek((select aturan from pesanruang.jd_semester where kode = '2026-2') = pg_temp.ambil('lama')::jsonb, 'migrasi dijalankan ulang: aturan yang sudah diubah tidak ditimpa');
update pesanruang.jd_semester set aturan = (aturan #- '{tingkat,lintas}'::text[]) - 'iup' where kode = '2026-2';
select pg_temp.cek((select aturan from pesanruang.jd_semester where kode = '2026-2') = pg_temp.ambil('lama')::jsonb, 'kunci yang hilang dilengkapi otomatis');
select pg_temp.cek((select count(*) from core.audit_log where tabel like '%jd\_semester' and aksi ilike 'update') > 5, 'perubahan aturan tercatat di audit');
select pg_temp.cek(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'private' and p.proname like 'jd\_%' and has_function_privilege('authenticated', p.oid, 'execute'))
  and not has_function_privilege('anon', 'pesanruang.jd_simpan_aturan(text, jsonb)', 'execute'), 'fungsi private tertutup; anon tidak bisa menyimpan aturan');
\o
\echo LULUS 35_uji_jadwal_aturan
