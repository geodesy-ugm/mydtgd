-- Uji Sistem Asisten (jalankan setelah tests/db_sistemasisten.sh):
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/15_uji_sistemasisten.sql
-- Setiap pemeriksaan mencetak NOTICE "OK …"; kegagalan menghentikan skrip.
\set QUIET on
set client_min_messages = notice;

-- ---------- id bantu (sebagai postgres)
create or replace function public.uji_id(p_kode text, p_kelas text) returns uuid language sql stable security definer as $$
  select k.id from sistemasisten.kelas k join sistemasisten.periode p on p.id = k.periode_id where p.aktif and k.kode_mk = p_kode and k.kelas = p_kelas $$;
create or replace function public.uji_daftar(p_email text, p_kode text, p_kelas text) returns uuid language sql stable security definer as $$
  select d.id from sistemasisten.pendaftaran d join core.orang o on o.id = d.orang_id where o.email = p_email and d.kelas_id = public.uji_id(p_kode, p_kelas) $$;
create or replace function public.uji_status(p_email text, p_kode text, p_kelas text) returns text language sql stable security definer as $$
  select d.status from sistemasisten.pendaftaran d where d.id = public.uji_daftar(p_email, p_kode, p_kelas) $$;
create or replace function public.uji_log(p_lama text) returns uuid language sql stable security definer as $$
  select l.id from sistemasisten.logbook l where l.log_lama = p_lama $$;
grant execute on function public.uji_log(text) to authenticated;
create or replace function public.uji_orang(p text) returns uuid language sql stable security definer as $$ select id from core.orang where email = p $$;
create or replace function public.uji_pk(p text) returns uuid language sql stable security definer as $$ select id from sistemasisten.thl_pekerjaan where nama = p $$;
grant execute on function public.uji_orang(text), public.uji_pk(text) to authenticated;
create or replace procedure public.sebagai(p_email text) language plpgsql as $$
begin perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false); end $$;
-- harus_gagal(sql, potongan pesan)
create or replace function public.harus_gagal(p_sql text, p_pesan text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm not ilike '%' || p_pesan || '%' then raise exception 'Pesan berbeda untuk [%]: % (diharapkan: %)', p_sql, sqlerrm, p_pesan; end if;
    raise notice 'OK ditolak: % → %', left(p_sql, 70), left(sqlerrm, 90);
    return;
  end;
  raise exception 'Seharusnya gagal: %', p_sql;
end $$;
drop routine if exists public.ok(boolean, text);
create or replace function public.ok(p boolean, p_teks text) returns void language plpgsql as $$
begin if not coalesce(p, false) then raise exception 'GAGAL: %', p_teks; end if; raise notice 'OK %', p_teks; end $$;
grant execute on function public.uji_id(text, text), public.uji_daftar(text, text, text), public.uji_status(text, text, text),
  public.harus_gagal(text, text) to authenticated, anon;
grant execute on procedure public.sebagai(text) to authenticated;
grant execute on function public.ok(boolean, text) to authenticated;

set role authenticated;

-- ======================================================== 1. profil & akses
call sebagai('calvin.wijaya@mail.ugm.ac.id');
select ok((select (sistemasisten.saya() ->> 'superadmin')::boolean and (sistemasisten.saya() ->> 'pemantau_thl')::boolean), 'calvin superadmin + pemantau THL');
call sebagai('nuri_ana@ugm.ac.id');
select ok((select (sistemasisten.saya() ->> 'admin')::boolean and not (sistemasisten.saya() ->> 'dosen')::boolean), 'nuri_ana admin (tendik)');
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select (s ->> 'pemantau_thl')::boolean and (s ->> 'media')::boolean and not (s ->> 'admin')::boolean and s ->> 'kode_dosen' = 'CPT'
         from (select sistemasisten.saya() s) x), 'cecep dosen + pemantau THL + media, bukan admin');
call sebagai('herisutanta@ugm.ac.id');
select ok((select not (s ->> 'pemantau_thl')::boolean and not (s ->> 'media')::boolean from (select sistemasisten.saya() s) x), 'dosen biasa tanpa Monitor THL/Tracker');
call sebagai('fadilasobasita@mail.ugm.ac.id');
select ok((select (s ->> 'tim_media')::boolean and (s ->> 'thl')::boolean and s ->> 'level' = 'pengguna' from (select sistemasisten.saya() s) x),
        'tendik media (anggota pekerjaan Media) masuk sebagai THL tim media');
call sebagai('tendik.lain@ugm.ac.id');
select ok(sistemasisten.saya() is null, 'tendik lain tidak punya akses');
select harus_gagal('select sistemasisten.referensi()', 'tidak memiliki akses');
call sebagai('krishna.dut2002@mail.ugm.ac.id');
select ok((select (s ->> 'thl')::boolean and not (s ->> 'tim_media')::boolean from (select sistemasisten.saya() s) x), 'THL non-media');

-- status mahasiswa pada periode aktif (ditutup)
call sebagai('baru.mhs@mail.ugm.ac.id');
select ok((select not (s -> 'status_mhs' ->> 'boleh_masuk')::boolean from (select sistemasisten.saya() s) x), 'periode tutup + hanya ditolak → tidak boleh masuk');
call sebagai('mhs.empat@mail.ugm.ac.id');
select ok((select (s -> 'status_mhs' ->> 'asisten')::boolean and (s -> 'status_mhs' ->> 'boleh_masuk')::boolean from (select sistemasisten.saya() s) x), 'asisten terpilih tetap boleh masuk');
call sebagai('mhs.tiga@mail.ugm.ac.id');
select ok((select (s -> 'status_mhs' ->> 'menunggu')::int = 0 and not (s -> 'status_mhs' ->> 'boleh_masuk')::boolean from (select sistemasisten.saya() s) x),
        'impor (periode tutup): tidak ada yang menunggu, mahasiswa tertolak tidak boleh masuk');
select ok(uji_status('mhs.tiga@mail.ugm.ac.id', 'TKGD262101', 'IUP') = 'ditolak' and uji_status('mhs.tiga@mail.ugm.ac.id', 'TKGD262102', 'A') = 'ditolak',
        'impor: semua pendaftar yang belum diputuskan → ditolak otomatis');
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262107','B'), '{"no_hp":"081234567890","nilai_teori":"A","nilai_praktikum":"A"}')$$, 'periode pendaftaran asisten sudah ditutup');

-- tabel tidak bisa dibaca langsung
select harus_gagal('select * from sistemasisten.pendaftaran', 'permission denied');
select harus_gagal('select * from sistemasisten.logbook', 'permission denied');

-- ======================================================== 2. periode dibuka (admin)
call sebagai('herisutanta@ugm.ac.id');
select harus_gagal($$select sistemasisten.atur_periode('{"aksi":"buka"}')$$, 'Hanya admin');
call sebagai('nuri_ana@ugm.ac.id');
select sistemasisten.atur_periode('{"aksi":"buka"}');
select ok((select sistemasisten.saya() -> 'periode' ->> 'pendaftaran') = 'buka', 'admin membuka pendaftaran');
call sebagai('baru.mhs@mail.ugm.ac.id');
select ok((select (sistemasisten.saya() -> 'status_mhs' ->> 'boleh_masuk')::boolean), 'periode buka → semua mahasiswa boleh masuk');

-- ======================================================== 3. pendaftaran mahasiswa
call sebagai('mhs.tiga@mail.ugm.ac.id');
-- punya: Aljabar IUP & Statistika I (keduanya ditolak) → tidak dihitung. Daftar Hidrografi B + Terestris I B → 2 MK.
select sistemasisten.daftar(uji_id('TKGD262505','B'), '{"no_hp":"+62 812-3456-7890","nilai_teori":"A","nilai_praktikum":"a-"}');
select ok(uji_status('mhs.tiga@mail.ugm.ac.id','TKGD262505','B') = 'menunggu', 'pendaftaran ditolak tidak dihitung; daftar MK baru berhasil (HP +62… dinormalkan)');
select sistemasisten.daftar(uji_id('TKGD262107','B'), '{"no_hp":"081234567890","nilai_teori":"A","nilai_praktikum":"A"}');
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262101','A'), '{"no_hp":"081234567890","nilai_teori":"A"}')$$, 'mata kuliah berbeda (batas 2)');
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262505','B'), '{"no_hp":"081234567890","nilai_teori":"A","nilai_praktikum":"A"}')$$, 'sudah mendaftar di kelas ini');
-- batalkan Terestris → boleh daftar Aljabar A dan B (MK sama dihitung 1)
select sistemasisten.batal_pendaftaran(uji_daftar('mhs.tiga@mail.ugm.ac.id','TKGD262107','B'));
select ok(uji_daftar('mhs.tiga@mail.ugm.ac.id','TKGD262107','B') is null, 'batal pendaftaran (menunggu, periode buka)');
select sistemasisten.daftar(uji_id('TKGD262101','A'), '{"no_hp":"081234567890","nilai_teori":"A"}');
select sistemasisten.daftar(uji_id('TKGD262101','B'), '{"no_hp":"081234567890","nilai_teori":"A"}');
select ok(uji_status('mhs.tiga@mail.ugm.ac.id','TKGD262101','B') = 'menunggu', 'kelas lain di MK yang sama tidak menambah hitungan MK');
select ok((select jsonb_array_length(sistemasisten.pendaftaran_saya())) = 5, 'pendaftaran_saya: 5 baris (termasuk yang ditolak)');
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262107','A'), '{"no_hp":"12","nilai_teori":"A","nilai_praktikum":"A"}')$$, 'Nomor HP');
select sistemasisten.ubah_pendaftaran(uji_daftar('mhs.tiga@mail.ugm.ac.id','TKGD262101','A'), '{"no_hp":"081111111111","nilai_teori":"B+"}');
select ok((select d.no_hp from sistemasisten.pendaftaran_saya() x, jsonb_to_recordset(x) d(no_hp text, kelas text, kode_mk text) where d.kode_mk = 'TKGD262101' and d.kelas = 'A') = '081111111111', 'ubah pendaftaran');
call sebagai('mhs.dua@mail.ugm.ac.id');   -- diterima Aljabar A (Selasa 09:50–12:20)
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262107','A'), '{"no_hp":"081234567890","nilai_teori":"A","nilai_praktikum":"A"}')$$, 'Jadwal bentrok');
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262107','B'), '{"no_hp":"081234567890","nilai_teori":"A"}')$$, 'Nilai praktikum');
select harus_gagal($$select sistemasisten.ubah_pendaftaran(uji_daftar('mhs.dua@mail.ugm.ac.id','TKGD262101','A'), '{"no_hp":"081234567890","nilai_teori":"A"}')$$, 'sudah diputuskan');
call sebagai('cecep.pratama@ugm.ac.id');
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262107','B'), '{"no_hp":"081234567890","nilai_teori":"A","nilai_praktikum":"A"}')$$, 'hanya untuk mahasiswa');

-- ======================================================== 4. dosen: kelas, pendaftar, keputusan
call sebagai('bambangkun@ugm.ac.id');   -- BKC: Aljabar (A,B,IUP) + Hidrografi B
select ok((select jsonb_array_length(sistemasisten.pendaftar())) = 4, 'BKC hanya melihat 4 kelas yang diampu');
select ok((select count(*) from jsonb_array_elements(sistemasisten.daftar_kelas())) = 8, 'daftar_kelas: semua kelas periode aktif terlihat');
call sebagai('herisutanta@ugm.ac.id');
select ok((select jsonb_array_length(sistemasisten.pendaftar())) = 0, 'dosen bukan pengampu tidak melihat pendaftar');
select harus_gagal(format('select sistemasisten.putuskan(%L, %L)', uji_daftar('mhs.tiga@mail.ugm.ac.id','TKGD262505','B'), 'diterima'), 'Hanya dosen pengampu');
call sebagai('nuri_ana@ugm.ac.id');
select ok((select jsonb_array_length(sistemasisten.pendaftar())) = 8, 'admin melihat semua kelas');
call sebagai('abd_basith@ugm.ac.id');   -- ABS: Hidrografi B (kuota 2, sudah 1 diterima)
select ok((select (sistemasisten.putuskan(uji_daftar('mhs.tiga@mail.ugm.ac.id','TKGD262505','B'), 'diterima') ->> 'status')) = 'diterima', 'pengampu menerima pendaftar');
select ok((select (p -> 'pendaftar' -> 0 ->> 'mk_lain') is not null from jsonb_array_elements(sistemasisten.pendaftar()) p limit 1), 'pendaftar memuat MK lain yang didaftar');
call sebagai('mhs.dua@mail.ugm.ac.id');
select harus_gagal($$select sistemasisten.daftar(uji_id('TKGD262505','B'), '{"no_hp":"081234567890","nilai_teori":"A","nilai_praktikum":"A"}')$$, 'Kuota asisten kelas ini sudah terpenuhi');
-- riwayat reviu tampil ke pengampu ketika mendaftar lagi: mhs.lima (reviu Genap) mendaftar Survei Terestris I B
call sebagai('mhs.lima@mail.ugm.ac.id');
select sistemasisten.daftar(uji_id('TKGD262107','B'), '{"no_hp":"081200000002","nilai_teori":"A","nilai_praktikum":"A"}');
call sebagai('ruliandaru@ugm.ac.id');
select ok((select x ->> 'isi' from jsonb_array_elements(sistemasisten.pendaftar()) k, jsonb_array_elements(k -> 'pendaftar') p, jsonb_array_elements(p -> 'riwayat') x
         where p ->> 'nama' = 'Mahasiswa Lima') = 'OK', 'reviu semester lalu melekat & tampil ke pengampu');
-- kelas: ajukan, ubah, hapus
call sebagai('dwilestari@ugm.ac.id');
select harus_gagal(format($$select sistemasisten.simpan_kelas(null, '{"kode_mk":"TKGD262199","nama_mk":"MK Uji","kebutuhan":"Tutor","kelas":"A","hari":"Senin","kuota_asisten":1,"dosen":["%s"]}')$$,
                   uji_orang('herisutanta@ugm.ac.id')), 'harus tercantum');
select set_config('uji.kelas_baru', sistemasisten.simpan_kelas(null, jsonb_build_object('kode_mk','tkgd 262199','nama_mk','MK Uji','kebutuhan','Tutor','kelas','a',
  'hari','Senin','kuota_asisten',1,'dosen', jsonb_build_array(uji_orang('dwilestari@ugm.ac.id'))))::text, false);
select ok((select k ->> 'kelas' = 'A' and k ->> 'kode_mk' = 'TKGD262199' from jsonb_array_elements(sistemasisten.daftar_kelas()) k where k ->> 'id' = current_setting('uji.kelas_baru')),
        'dosen mengajukan kelas (kode & kelas dinormalkan)');
select harus_gagal(format($$select sistemasisten.simpan_kelas(null, '{"kode_mk":"TKGD262199","nama_mk":"MK Uji","kebutuhan":"Asisten Praktikum","kelas":"B","dosen":["%s"]}')$$,
                   uji_orang('dwilestari@ugm.ac.id')), 'Hari dan jam praktikum');
select harus_gagal(format('select sistemasisten.hapus_kelas(%L)', uji_id('TKGD262101','A')), 'sudah memiliki pendaftar');
call sebagai('herisutanta@ugm.ac.id');
select harus_gagal(format($$select sistemasisten.simpan_kelas(%L, '{"kode_mk":"TKGD262199","nama_mk":"X","kebutuhan":"Tutor","kelas":"A","dosen":[]}')$$, current_setting('uji.kelas_baru')), 'Hanya dosen pengampu');
call sebagai('dwilestari@ugm.ac.id');
select sistemasisten.hapus_kelas(current_setting('uji.kelas_baru')::uuid);
select ok(not exists (select 1 from jsonb_array_elements(sistemasisten.daftar_kelas()) k where k ->> 'id' = current_setting('uji.kelas_baru')), 'pengampu menghapus kelas tanpa pendaftar');

-- ======================================================== 5. periode ditutup → tolak otomatis
call sebagai('nuri_ana@ugm.ac.id');
select ok((select (sistemasisten.atur_periode('{"aksi":"tutup"}') ->> 'ditolak_otomatis')::int) = 3, 'tutup periode: 3 pendaftar yang belum diputuskan ditolak otomatis');
select ok(uji_status('mhs.lima@mail.ugm.ac.id','TKGD262107','B') = 'ditolak', 'pendaftar menunggu → ditolak saat periode ditutup');
call sebagai('mhs.lima@mail.ugm.ac.id');
select harus_gagal($$select sistemasisten.batal_pendaftaran(uji_daftar('mhs.lima@mail.ugm.ac.id','TKGD262107','B'))$$, 'sudah diputuskan');
call sebagai('baru.mhs@mail.ugm.ac.id');
select ok((select not (sistemasisten.saya() -> 'status_mhs' ->> 'boleh_masuk')::boolean), 'setelah ditutup, yang tertolak tidak boleh masuk lagi');

-- ======================================================== 6. logbook asisten (anti-backdate)
call sebagai('mhs.tiga@mail.ugm.ac.id');   -- diterima Hidrografi B
select set_config('uji.d3', uji_daftar('mhs.tiga@mail.ugm.ac.id','TKGD262505','B')::text, false);
select harus_gagal(format($$select sistemasisten.simpan_logbook(null, %L, jsonb_build_object('tanggal', (now() at time zone 'Asia/Jakarta')::date - 1,
  'jam_mulai','13:00','jam_selesai','15:30','materi','Uji','jenis','Praktikum','jumlah_hadir',60,'link_dokumentasi','https://drive.google.com/x'))$$, current_setting('uji.d3')), 'tanggal yang sudah lewat');
select set_config('uji.log1', sistemasisten.simpan_logbook(null, current_setting('uji.d3')::uuid, jsonb_build_object('tanggal', (now() at time zone 'Asia/Jakarta')::date,
  'jam_mulai','13:00','jam_selesai','15:30','materi','Pertemuan hari ini','jenis','Praktikum','jumlah_hadir',60,'link_dokumentasi','https://drive.google.com/drive/folders/abc'))::text, false);
select ok(current_setting('uji.log1') <> '', 'logbook hari ini berhasil');
select sistemasisten.simpan_logbook(null, current_setting('uji.d3')::uuid, jsonb_build_object('tanggal', (now() at time zone 'Asia/Jakarta')::date + 7,
  'jam_mulai','13:00','jam_selesai','15:30','materi','Rencana minggu depan','jenis','Praktikum','link_dokumentasi','https://drive.google.com/drive/folders/abc'));
select ok((select jsonb_array_length(sistemasisten.asisten_saya() -> 0 -> 'logbook')) = 2, 'logbook ke depan boleh; asisten_saya memuat 2 logbook');
select harus_gagal(format($$select sistemasisten.simpan_logbook(%L, null, jsonb_build_object('tanggal', (now() at time zone 'Asia/Jakarta')::date - 3,
  'jam_mulai','13:00','jam_selesai','15:30','materi','pindah ke lalu','link_dokumentasi','https://drive.google.com/x'))$$, current_setting('uji.log1')), 'tidak bisa dipindah');
select harus_gagal(format($$select sistemasisten.simpan_logbook(null, %L, jsonb_build_object('tanggal', (now() at time zone 'Asia/Jakarta')::date,
  'jam_mulai','13:00','jam_selesai','15:30','materi','x','link_dokumentasi','https://example.com/foto'))$$, current_setting('uji.d3')), 'Google Drive');
select sistemasisten.simpan_logbook(current_setting('uji.log1')::uuid, null, jsonb_build_object('tanggal', (now() at time zone 'Asia/Jakarta')::date,
  'jam_mulai','13:00','jam_selesai','15:40','materi','Pertemuan hari ini (diperbaiki)','jenis','Praktikum','jumlah_hadir',61,'link_dokumentasi','https://drive.google.com/drive/folders/abc'));
select ok(true, 'ubah logbook sendiri');
call sebagai('mhs.satu@mail.ugm.ac.id');   -- logbook impor 19 Agustus (> 7 hari lalu)
select harus_gagal(format($$select sistemasisten.simpan_logbook(%L, null, '{"tanggal":"2026-08-19","jam_mulai":"13:00","jam_selesai":"15:30","materi":"ubah","link_dokumentasi":"https://drive.google.com/x"}')$$,
                   uji_log('50001TKGD2625051787152009358')), 'sudah lewat dan tidak bisa diubah');
select harus_gagal(format('select sistemasisten.hapus_logbook(%L)', uji_log('50001TKGD2625051787152009358')), 'sudah lewat dan tidak bisa dihapus');
select harus_gagal(format($$select sistemasisten.simpan_logbook(null, %L, jsonb_build_object('tanggal', (now() at time zone 'Asia/Jakarta')::date,
  'jam_mulai','13:00','jam_selesai','15:30','materi','curang','link_dokumentasi','https://drive.google.com/x'))$$, current_setting('uji.d3')), 'asisten yang bersangkutan');
select harus_gagal(format($$select sistemasisten.logbook_asisten(%L)$$, current_setting('uji.d3')), 'tidak berhak');
select harus_gagal('select sistemasisten.monitor()', 'hanya untuk dosen');
-- dosen: monitor, catatan, reviu
call sebagai('abd_basith@ugm.ac.id');
select ok((select (k -> 'asisten' -> 1 ->> 'jumlah_log')::int >= 0 from jsonb_array_elements(sistemasisten.monitor()) k where k ->> 'kode_mk' = 'TKGD262505'), 'monitor: asisten + jumlah logbook');
select sistemasisten.catatan_logbook(current_setting('uji.log1')::uuid, 'Dokumentasi sudah sesuai');
select ok((select l ->> 'catatan_dosen' from jsonb_array_elements(sistemasisten.logbook_asisten(current_setting('uji.d3')::uuid) -> 'logbook') l
         where l ->> 'id' = current_setting('uji.log1')) = 'Dokumentasi sudah sesuai', 'pengampu memberi catatan logbook');
select sistemasisten.simpan_reviu(current_setting('uji.d3')::uuid, 'Disiplin dan menguasai alat', 'Sangat baik');
select ok((select k -> 'asisten' from jsonb_array_elements(sistemasisten.monitor()) k where k ->> 'kode_mk' = 'TKGD262505')::text like '%Sangat baik%', 'reviu akhir semester tersimpan');
call sebagai('herisutanta@ugm.ac.id');
select harus_gagal(format($$select sistemasisten.catatan_logbook(%L, 'x')$$, current_setting('uji.log1')), 'Hanya dosen pengampu');
select harus_gagal(format($$select sistemasisten.simpan_reviu(%L, 'x')$$, current_setting('uji.d3')), 'Hanya dosen pengampu');
call sebagai('mhs.tiga@mail.ugm.ac.id');
select ok((select l ->> 'catatan_dosen' from jsonb_array_elements(sistemasisten.logbook_asisten(current_setting('uji.d3')::uuid) -> 'logbook') l
         where l ->> 'id' = current_setting('uji.log1')) = 'Dokumentasi sudah sesuai', 'asisten melihat catatan dosen');
call sebagai('abd_basith@ugm.ac.id');
select harus_gagal(format('select sistemasisten.putuskan(%L, %L)', current_setting('uji.d3'), 'menunggu'), 'sudah mengisi logbook');

-- ======================================================== 7. THL
call sebagai('krishna.dut2002@mail.ugm.ac.id');
select ok((select jsonb_array_length(t -> 'pekerjaan') = 2 and jsonb_array_length(t -> 'logbook') = 2 from (select sistemasisten.thl_saya(2026) t) x), 'THL: 2 pekerjaan + 2 logbook impor');
select set_config('uji.pk_jm', (select p ->> 'id' from jsonb_array_elements(sistemasisten.thl_saya(2026) -> 'pekerjaan') p where p ->> 'nama' = 'Jaminan Mutu DTGD'), false);
select ok((select p -> 'dosen' -> 0 ->> 'nip' from jsonb_array_elements(sistemasisten.thl_saya(2026) -> 'pekerjaan') p where p ->> 'nama' = 'Jaminan Mutu DTGD') = '198702212024061001',
        'THL menerima NIP ketua tim (untuk tanda tangan laporan)');
select sistemasisten.simpan_logbook_thl(null, jsonb_build_object('pekerjaan_id', current_setting('uji.pk_jm'), 'tanggal', (now() at time zone 'Asia/Jakarta')::date,
  'jam_masuk','08:00','jam_pulang','16:30','aktivitas','Menyusun borang'));
select ok((select (l ->> 'jumlah_jam')::numeric from jsonb_array_elements(sistemasisten.thl_saya() -> 'logbook') l where l ->> 'aktivitas' = 'Menyusun borang') = 8.5, 'logbook THL: jumlah jam dihitung database');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(null, jsonb_build_object('pekerjaan_id', %L, 'tanggal', '2026-03-01', 'jam_masuk','08:00','jam_pulang','09:00','aktivitas','x'))$$,
                   uji_pk('Media DTGD')), 'tidak terdaftar');
select harus_gagal(format($$select sistemasisten.simpan_logbook_thl(null, jsonb_build_object('pekerjaan_id', %L, 'tanggal', '2026-03-01', 'jam_masuk','10:00','jam_pulang','09:00','aktivitas','x'))$$,
                   current_setting('uji.pk_jm')), 'Jam pulang');
select harus_gagal('select sistemasisten.thl_monitor()', 'Monitor THL hanya');
select harus_gagal('select sistemasisten.media_data()', 'Tracker Media hanya');
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select jsonb_array_length(m -> 'thl') >= 5 from (select sistemasisten.thl_monitor('2026-02') m) x), 'pemantau THL melihat semua THL');
select ok((select jsonb_array_length(m -> 'logbook') = 2 from (select sistemasisten.thl_monitor('2026-02') m) x), 'monitor: logbook bulan Februari');
select sistemasisten.atur_anggota_thl(uji_pk('Media DTGD'), 'thl.baru@mail.ugm.ac.id', true, 'THL Baru', 'Baru', '081299990000');
call sebagai('thl.baru@mail.ugm.ac.id');
select ok((select (s ->> 'thl')::boolean and (s ->> 'tim_media')::boolean from (select sistemasisten.saya() s) x), 'anggota THL baru (email baru) langsung bisa masuk sebagai tim media');

-- ======================================================== 8. Tracker media (alur penuh)
call sebagai('fadilasobasita@mail.ugm.ac.id');
select set_config('uji.med', sistemasisten.media_simpan(null, '{"pemberi":"hst","jenis_konten":"Poster","judul":"Poster Uji","detail":"Arahan","medsos":["IG","XX"]}')::text, false);
call sebagai('davinamarsya@mail.ugm.ac.id');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'ambil_desain') = 'desain', 'desainer mengambil tugas');
select harus_gagal(format($$select sistemasisten.media_aksi(%L, 'kirim_desain', '{"link_desain":"https://canva.com/x"}')$$, current_setting('uji.med')), 'platform');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'kirim_desain', '{"link_desain":"https://canva.com/x","medsos":["IG","FB"]}') = 'tunggu_copy', 'desain diunggah → tunggu copywriting');
call sebagai('nabilaarinurhasanah@mail.ugm.ac.id');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'ambil_copy') = 'copywrite', 'copywriter mengambil tugas');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'kirim_caption', '{"caption":"Caption uji"}') = 'qc', 'caption diunggah → QC');
call sebagai('cecep.pratama@ugm.ac.id');
select harus_gagal(format($$select sistemasisten.media_aksi(%L, 'qc', '{"hasil":"revisi_desain"}')$$, current_setting('uji.med')), 'Catatan wajib');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'qc', '{"hasil":"revisi_desain","catatan":"Logo terlalu kecil"}') = 'revisi_desain', 'QC meminta revisi desain');
call sebagai('davinamarsya@mail.ugm.ac.id');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'kirim_desain', '{"link_desain":"https://canva.com/y","medsos":["IG","FB"]}') = 'qc', 'revisi desain langsung kembali ke QC');
call sebagai('cecep.pratama@ugm.ac.id');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'qc', '{"hasil":"lulus"}') = 'publikasi', 'QC lulus → publikasi');
call sebagai('i.hanun.azizi@mail.ugm.ac.id');
select harus_gagal(format($$select sistemasisten.media_aksi(%L, 'terbitkan', '{"link_post":[]}')$$, current_setting('uji.med')), 'minimal satu link');
select ok(sistemasisten.media_aksi(current_setting('uji.med')::uuid, 'terbitkan', '{"link_post":["https://instagram.com/p/x"],"jadwal_publikasi":"2026-11-23"}') = 'terbit', 'publikasi → terbit');
select harus_gagal(format('select sistemasisten.media_hapus(%L)', current_setting('uji.med')), 'Hanya pencatat');
select ok((select m -> 'desainer' -> 0 ->> 'nama' from jsonb_array_elements(sistemasisten.media_data() -> 'pesanan') m where m ->> 'id' = current_setting('uji.med')) = 'Davina',
        'media_data: nama panggilan desainer');
select ok((select count(*) from jsonb_array_elements(sistemasisten.media_data(2026) -> 'pesanan')) = 5, 'media_data 2026: 4 impor + 1 baru');

-- ======================================================== 9. anon tidak punya akses
reset role;
set role anon;
select harus_gagal('select sistemasisten.saya()', 'permission denied');
reset role;
select count(*) as audit_sistemasisten from core.audit_log where skema = 'sistemasisten';
\echo 'SEMUA UJI SISTEM ASISTEN LULUS'
