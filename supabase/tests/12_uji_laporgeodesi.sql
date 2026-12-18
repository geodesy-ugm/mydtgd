-- Uji RLS & RPC Lapor Geodesi (DB uji tests/db_lapor.sh: semua migrasi + impor lokal + 001500 + impor 14).
-- Orang uji (data core hasil impor lokal): calvin (superadmin), nuri_ana (tendik, admin Lapor), helmy (tendik biasa),
-- CLV/TAD/HST (dosen; HST = Kaprodi S1 di core.eksekutif), mahasiswa A (16 pelanggaran), B & C (tanpa catatan).
\set ON_ERROR_STOP 1
\pset tuples_only on

create or replace function pg_temp.sebagai(p_email text) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.cek(ok boolean, pesan text) returns void language plpgsql as $$
begin if not ok then raise exception 'GAGAL: %', pesan; end if; raise notice 'OK  %', pesan; end $$;
-- jalankan SQL yang HARUS gagal dengan pesan mengandung pola
create or replace function pg_temp.gagal(p_sql text, p_pola text, pesan text) returns void language plpgsql as $$
begin
  begin execute p_sql;
  exception when others then
    if sqlerrm ~* p_pola then raise notice 'OK  % (ditolak: %)', pesan, sqlerrm; return; end if;
    raise exception 'GAGAL: % — pesan lain: %', pesan, sqlerrm;
  end;
  raise exception 'GAGAL: % — tidak ditolak', pesan;
end $$;
create or replace function pg_temp.dsn(k text) returns uuid language sql security definer as $$ select orang_id from core.dosen where kode_dosen = k $$;
create or replace function pg_temp.mk(k text) returns uuid language sql security definer as $$ select id from siporto.mata_kuliah where kode = k $$;
create or replace function pg_temp.mhs(n text) returns uuid language sql security definer as $$ select orang_id from core.mahasiswa where nim = n $$;
create temp table v (k text primary key, id uuid);
grant all on v to authenticated;

\set MA '''arifmuhammadibadurahman2004@mail.ugm.ac.id'''
\set MB '''narayanlazuwardaidan@mail.ugm.ac.id'''
\set MC '''fadhillahhartanto@mail.ugm.ac.id'''

-- 0. impor & struktur
reset role;
select pg_temp.cek((select count(*) from laporgeodesi.pelanggaran) = 537 and (select count(*) from laporgeodesi.pelanggaran where sumber = 'impor') = 537, 'impor 537 pelanggaran');
select pg_temp.cek((select count(*) from laporgeodesi.pelanggaran where ujian is null) = 0
  and (select count(*) from laporgeodesi.pelanggaran where ujian = 'UTS' and semester = 'Genap' and tahun_akademik = 2025) = 131
  and (select count(*) from laporgeodesi.pelanggaran where ujian = 'UAS' and semester = 'Genap' and tahun_akademik = 2024) = 112, 'sesi ujian terurai: UTS Genap 25/26 = 131, UAS Genap 24/25 = 112');
select pg_temp.cek((select count(*) from laporgeodesi.pelanggaran where jenis = 'terlambat_ujian') = 464 and (select count(*) from laporgeodesi.pelanggaran where jenis = 'tanpa_kartu') = 73, 'jenis 464 terlambat + 73 tanpa kartu');
select pg_temp.cek((select keterangan from laporgeodesi.pelanggaran where no_lama = 2) = 'terlambat karena kecelakaan', 'keterangan tanpa awalan sesi');
select pg_temp.cek((select count(distinct mahasiswa_id) from laporgeodesi.pelanggaran) = 197, '197 mahasiswa');
select pg_temp.cek(not exists (select 1 from information_schema.columns where table_schema = 'laporgeodesi' and column_name ilike '%putih%'), 'tidak ada kolom pemutihan');
select pg_temp.cek((select count(*) from laporgeodesi.transparansi) = 57 and (select count(*) from laporgeodesi.transparansi where status = 'diajukan') = 11
  and (select count(*) from laporgeodesi.transparansi_lampiran) = 10, 'impor transparansi 57 (11 diajukan), 10 gambar');
select pg_temp.cek((select count(*) from laporgeodesi.transparansi_dosen where dosen_id is null) = 1
  and (select nama_lama from laporgeodesi.transparansi_dosen where dosen_id is null) like 'Sekar Nugraheni%', 'dosen tak dikenal disimpan sebagai nama (Sekar Nugraheni)');
select pg_temp.cek((select count(*) from laporgeodesi.transparansi t join laporgeodesi.transparansi_dosen x on x.transparansi_id = t.id
  where t.no_lama = 1 and x.dosen_id = pg_temp.dsn('CLV')) = 1, 'transparansi No 1 → CLV salah satu pengampu');
select pg_temp.cek((select count(*) from laporgeodesi.mata_kuliah) = 101 and not exists (select 1 from laporgeodesi.mata_kuliah where aktif), '101 MK lama = arsip (nonaktif)');
select pg_temp.cek(not exists (select 1 from pg_proc where proname = 'simpan_mata_kuliah'), 'RPC simpan_mata_kuliah dihapus (MK dikelola di SIPORTO)');
select pg_temp.cek((select level from core.akses a join core.orang o on o.id = a.orang_id where o.email = 'nuri_ana@ugm.ac.id' and aplikasi_id = 'laporgeodesi') = 'admin', 'nuri_ana@ admin Lapor Geodesi');

-- 1. anon ditolak
reset role; set role anon;
do $$ begin
  begin perform 1 from laporgeodesi.pelanggaran; raise exception 'anon bisa membaca';
  exception when insufficient_privilege then raise notice 'OK  anon tidak bisa membaca pelanggaran'; end;
  begin perform laporgeodesi.saya(); raise exception 'anon bisa rpc';
  exception when insufficient_privilege then raise notice 'OK  anon tidak bisa memanggil RPC'; end;
end $$;

-- 2. mahasiswa A: hanya pelanggarannya sendiri
select pg_temp.sebagai(:MA);
select pg_temp.cek((laporgeodesi.saya() ->> 'pemantau')::boolean = false and laporgeodesi.saya() -> 'mahasiswa' ->> 'nim' = '22/505441/TK/55312', 'saya(): mahasiswa, bukan pemantau');
select pg_temp.cek((select count(*) from laporgeodesi.pelanggaran) = 16, 'mahasiswa A melihat 16 baris miliknya (RLS tabel)');
select pg_temp.cek(jsonb_array_length(laporgeodesi.data_pelanggaran()) = 16, 'data_pelanggaran() mahasiswa = 16');
select pg_temp.cek((select bool_and(x ->> 'dicatat_oleh' is null) from jsonb_array_elements(laporgeodesi.data_pelanggaran()) x), 'mahasiswa tidak melihat pencatat');
select pg_temp.gagal($$select laporgeodesi.simpan_pelanggaran_batch('{"baris":[{"tanggal":"2026-11-01","mahasiswa_id":"00000000-0000-0000-0000-000000000000","jenis":"lain"}]}')$$, 'admin', 'mahasiswa tidak bisa mencatat pelanggaran');
select pg_temp.gagal($$select * from laporgeodesi.aduan$$, 'permission', 'tabel aduan tidak bisa dibaca langsung');
select pg_temp.gagal($$select * from laporgeodesi.transparansi$$, 'permission', 'tabel transparansi tidak bisa dibaca langsung');
select pg_temp.gagal($$select laporgeodesi.aspirasi_semua()$$, 'pejabat', 'mahasiswa tidak bisa membaca semua aspirasi');
select pg_temp.gagal($$select laporgeodesi.cocokkan_mahasiswa(array['505441'])$$, 'admin', 'cocokkan_mahasiswa khusus admin');
select pg_temp.cek((select count(*) from laporgeodesi.cari_mahasiswa('5054')) between 1 and 15 and (select count(*) from laporgeodesi.cari_mahasiswa('ab')) = 0, 'cari mahasiswa: min 3 huruf, maks 15');

-- 3. dosen & tendik biasa: semua pelanggaran; dosen tidak bisa menulis
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((select count(*) from laporgeodesi.pelanggaran) = 537 and jsonb_array_length(laporgeodesi.data_pelanggaran()) = 537, 'dosen melihat 537');
select pg_temp.cek((laporgeodesi.data_pelanggaran() -> 0 ->> 'nama') is not null, 'dosen melihat nama & NIM');
select pg_temp.gagal($$select laporgeodesi.hapus_pelanggaran((select id from laporgeodesi.pelanggaran limit 1))$$, 'admin', 'dosen tidak bisa menghapus');
select pg_temp.gagal($$select laporgeodesi.aduan_masuk()$$, 'admin', 'dosen tidak bisa membuka antrean aduan');
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek((laporgeodesi.saya() ->> 'pemantau')::boolean and (laporgeodesi.saya() ->> 'admin')::boolean = false, 'tendik biasa = pemantau, bukan admin');
select pg_temp.cek(jsonb_array_length(laporgeodesi.data_pelanggaran()) = 537, 'tendik melihat 537');

-- 4. admin (Bu Nuri): input batch pelanggaran ujian
select pg_temp.sebagai('nuri_ana@ugm.ac.id');
select pg_temp.cek((laporgeodesi.saya() ->> 'admin')::boolean and (laporgeodesi.saya() ->> 'superadmin')::boolean = false, 'nuri = admin');
select pg_temp.cek((select count(*) from laporgeodesi.cocokkan_mahasiswa(array['505441', '22/505441/TK/55312', 'xx'])) = 3
  and (select count(orang_id) from laporgeodesi.cocokkan_mahasiswa(array['505441', '22/505441/TK/55312', 'xx'])) = 2, 'cocokkan NIU/NIM (2 cocok, 1 tidak)');
select pg_temp.cek(laporgeodesi.simpan_pelanggaran_batch(jsonb_build_object('ujian', 'UAS', 'semester', 'Gasal', 'tahun_akademik', 2026,
  'baris', jsonb_build_array(
    jsonb_build_object('tanggal', '2026-11-20', 'mahasiswa_id', pg_temp.mhs('22/505441/TK/55312'), 'jenis', 'terlambat_ujian', 'keterangan', 'terlambat 15 menit', 'mata_kuliah', 'Survei Rekayasa'),
    jsonb_build_object('tanggal', '2026-11-20', 'mahasiswa_id', pg_temp.mhs('25/570004/TK/64202'), 'jenis', 'tanpa_kartu')))) = 2, 'batch 2 baris tersimpan');
select pg_temp.cek((select count(*) from laporgeodesi.pelanggaran where tahun_akademik = 2026 and ujian = 'UAS' and dicatat_oleh is not null and sumber = 'input') = 2, 'sesi & pencatat tersimpan');
select pg_temp.gagal($$select laporgeodesi.simpan_pelanggaran_batch('{"ujian":"UTS","baris":[{"tanggal":"2026-11-01","mahasiswa_id":"00000000-0000-0000-0000-000000000000","jenis":"lain"}]}')$$, 'lengkap', 'sesi ujian setengah ditolak');
select pg_temp.gagal(format($$select laporgeodesi.simpan_pelanggaran_batch('{"baris":[{"tanggal":"2099-01-01","mahasiswa_id":"%s","jenis":"lain"}]}')$$, pg_temp.mhs('25/570004/TK/64202')), 'masa depan', 'tanggal masa depan ditolak');
select pg_temp.gagal($$select laporgeodesi.simpan_pelanggaran_batch('{"baris":[{"tanggal":"2026-11-01","mahasiswa_id":"00000000-0000-0000-0000-000000000000","jenis":"lain"}]}')$$, 'Baris 1: mahasiswa', 'mahasiswa tidak dikenal ditolak');
insert into v select 'pel', id from laporgeodesi.pelanggaran where mata_kuliah = 'Survei Rekayasa';
select pg_temp.cek((laporgeodesi.ubah_pelanggaran((select id from v where k = 'pel'), jsonb_build_object('tanggal', '2026-11-21', 'jenis', 'mencontek',
  'ujian', 'UAS', 'semester', 'Gasal', 'tahun_akademik', 2026, 'keterangan', 'koreksi')) ->> 'jenis') = 'mencontek', 'admin mengubah pelanggaran');
select laporgeodesi.hapus_pelanggaran((select id from v where k = 'pel'));
select pg_temp.cek(not exists (select 1 from laporgeodesi.pelanggaran where id = (select id from v where k = 'pel')), 'admin menghapus pelanggaran');
reset role;
select pg_temp.cek(exists (select 1 from core.audit_log where skema = 'laporgeodesi' and tabel = 'pelanggaran' and aksi = 'DELETE'), 'hapus tercatat di audit_log');

-- 5. aduan: mahasiswa B mengadukan A → antrean → admin terima (pelapor tidak pernah terlihat)
select pg_temp.sebagai(:MB);
select pg_temp.gagal(format($$select laporgeodesi.kirim_aduan('{"terlapor_id":"%s","tanggal_kejadian":"2026-11-10","jenis":"mencontek","kronologi":"x","bukti_url":"https://drive.google.com/x"}')$$, pg_temp.mhs('25/570004/TK/64202')), 'diri sendiri', 'tidak bisa mengadukan diri sendiri');
select pg_temp.gagal(format($$select laporgeodesi.kirim_aduan('{"terlapor_id":"%s","tanggal_kejadian":"2026-11-10","jenis":"mencontek","kronologi":"x","bukti_url":""}')$$, pg_temp.mhs('22/505441/TK/55312')), 'bukti', 'bukti wajib');
insert into v select 'aduan', laporgeodesi.kirim_aduan(jsonb_build_object('terlapor_id', pg_temp.mhs('22/505441/TK/55312'), 'tanggal_kejadian', '2026-11-10',
  'jenis', 'mencontek', 'ujian', 'UTS', 'semester', 'Gasal', 'tahun_akademik', 2026, 'kronologi', 'Membawa catatan saat UTS.', 'bukti_url', 'https://drive.google.com/bukti'));
insert into v select 'aduan2', laporgeodesi.kirim_aduan(jsonb_build_object('terlapor_id', pg_temp.mhs('22/505441/TK/55312'), 'tanggal_kejadian', '2026-11-11',
  'jenis', 'titip_absen', 'kronologi', 'Titip absen kuliah.', 'bukti_url', 'https://drive.google.com/bukti2'));
select pg_temp.cek(jsonb_array_length(laporgeodesi.aduan_saya()) = 2 and laporgeodesi.aduan_saya() -> 0 ->> 'status' = 'masuk', 'pelapor melihat 2 aduannya (masuk)');
select pg_temp.sebagai(:MA);
select pg_temp.cek(jsonb_array_length(laporgeodesi.aduan_saya()) = 0 and (select count(*) from laporgeodesi.pelanggaran) = 16, 'terlapor tidak melihat aduan; belum jadi pelanggaran');
select pg_temp.sebagai('nuri_ana@ugm.ac.id');
select pg_temp.cek((select count(*) from jsonb_array_elements(laporgeodesi.aduan_masuk()) x where x ->> 'status' = 'masuk') = 2, 'admin melihat 2 aduan masuk');
select pg_temp.cek(laporgeodesi.aduan_masuk()::text !~* 'pelapor' and position((select id::text from core.orang where email = :MB) in laporgeodesi.aduan_masuk()::text) = 0, 'aduan_masuk tidak memuat pelapor');
select pg_temp.gagal(format($$select laporgeodesi.putuskan_aduan('%s', false, '{}')$$, (select id from v where k = 'aduan2')), 'alasan', 'tolak tanpa alasan ditolak');
select laporgeodesi.putuskan_aduan((select id from v where k = 'aduan2'), false, '{"catatan_admin":"Bukti tidak cukup"}');
insert into v select 'pel_aduan', laporgeodesi.putuskan_aduan((select id from v where k = 'aduan'), true, '{"catatan_admin":"Terbukti"}');
select pg_temp.gagal(format($$select laporgeodesi.putuskan_aduan('%s', true, '{}')$$, (select id from v where k = 'aduan')), 'sudah diputus', 'aduan tidak bisa diputus dua kali');
reset role;
select pg_temp.cek((select sumber || '|' || ujian || '|' || semester || '|' || tahun_akademik || '|' || bukti_url from laporgeodesi.pelanggaran where id = (select id from v where k = 'pel_aduan'))
  = 'aduan|UTS|Gasal|2026|https://drive.google.com/bukti', 'aduan diterima → pelanggaran sumber aduan, sesi & bukti terbawa');
select pg_temp.cek(not exists (select 1 from core.audit_log where skema = 'laporgeodesi' and tabel = 'aduan'), 'aduan tidak masuk audit_log (pelapor tidak bocor)');
select pg_temp.sebagai(:MB);
select pg_temp.cek((select string_agg(x ->> 'status', ',' order by x ->> 'tanggal_kejadian') from jsonb_array_elements(laporgeodesi.aduan_saya()) x) = 'diterima,ditolak'
  and laporgeodesi.aduan_saya()::text !~ 'diputus_oleh', 'pelapor melihat status (diterima/ditolak), tanpa nama admin');
select pg_temp.sebagai(:MA);
select pg_temp.cek((select count(*) from laporgeodesi.pelanggaran) = 17, 'terlapor kini melihat 17 pelanggaran (16 + 1 dari aduan; baris batch sudah dihapus)');

-- 6. aspirasi
select pg_temp.sebagai(:MB);
insert into v select 'asp', laporgeodesi.kirim_aspirasi('{"kategori":"sarpras","isi":"AC ruang 2 rusak.","sembunyikan_nama":true}');
insert into v select 'asp2', laporgeodesi.kirim_aspirasi('{"kategori":"perkuliahan","isi":"Mohon jadwal UTS diumumkan lebih awal."}');
select pg_temp.gagal($$select laporgeodesi.kirim_aspirasi('{"kategori":"x","isi":"a"}')$$, 'kategori', 'kategori tidak valid ditolak');
select pg_temp.gagal($$select laporgeodesi.kirim_aspirasi('{"kategori":"lain","isi":"a","tautan":"javascript:alert(1)"}')$$, 'https', 'tautan non-http ditolak');
select laporgeodesi.hapus_aspirasi((select id from v where k = 'asp2'));
select pg_temp.cek(jsonb_array_length(laporgeodesi.aspirasi_saya()) = 1, 'pengirim menarik aspirasi yang belum ditanggapi');
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.gagal($$select laporgeodesi.aspirasi_semua()$$, 'pejabat', 'dosen biasa tidak membaca aspirasi');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek(jsonb_array_length(laporgeodesi.aspirasi_semua()) = 1 and laporgeodesi.aspirasi_semua() -> 0 -> 'pengirim' = 'null'::jsonb
  and (laporgeodesi.aspirasi_semua() -> 0 ->> 'anonim')::boolean, 'pejabat membaca; nama disembunyikan sesuai permintaan');
select pg_temp.gagal(format($$select laporgeodesi.tanggapi_aspirasi('%s', 'selesai', 'ok')$$, (select id from v where k = 'asp')), 'admin', 'pejabat tidak menanggapi (hanya admin)');
select pg_temp.sebagai('nuri_ana@ugm.ac.id');
select laporgeodesi.tanggapi_aspirasi((select id from v where k = 'asp'), 'diproses', 'Sudah diteruskan ke bagian sarpras.');
select pg_temp.sebagai(:MB);
select pg_temp.cek(laporgeodesi.aspirasi_saya() -> 0 ->> 'status' = 'diproses' and laporgeodesi.aspirasi_saya()::text !~ 'ditanggapi_oleh', 'pengirim melihat tanggapan, tanpa nama penanggap');
select pg_temp.gagal(format($$select laporgeodesi.hapus_aspirasi('%s')$$, (select id from v where k = 'asp')), 'tidak bisa ditarik', 'aspirasi yang sudah ditanggapi tidak bisa ditarik');

-- 7. transparansi nilai
select pg_temp.sebagai(:MC);
select pg_temp.gagal(format($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"%s","kelas":"A","nilai_awal":"C","hal":"x","alasan":"y","dosen":["%s"]}')$$,
  pg_temp.mk('TKGD269001'), pg_temp.dsn('CLV')), 'ditutup', 'masa tutup → pengajuan ditolak');
select pg_temp.sebagai('nuri_ana@ugm.ac.id');
select pg_temp.gagal($$select laporgeodesi.atur_masa_transparansi(true, 'Gasal', 2026::smallint)$$, 'superadmin', 'admin biasa tidak bisa membuka masa');
select pg_temp.gagal($$select laporgeodesi.transparansi_semua()$$, 'superadmin', 'admin biasa tidak melihat semua transparansi');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((laporgeodesi.atur_masa_transparansi(true, 'Gasal', 2026::smallint) ->> 'buka')::boolean, 'superadmin membuka masa Gasal 2026/2027');
select pg_temp.cek(jsonb_array_length(laporgeodesi.transparansi_semua()) = 57, 'superadmin melihat 57 pengajuan lama');
select pg_temp.cek(laporgeodesi.mk_semester() ->> 'semester' = '2026-1' and jsonb_array_length(laporgeodesi.mk_semester() -> 'mk') = 6, 'superadmin: MK SIPORTO 2026-1 = 6 (S1 + S2, tanpa MK tak ditawarkan)');
select pg_temp.cek(jsonb_array_length(laporgeodesi.mk_semester('2025-2') -> 'mk') = 0, 'semester lain dibaca dari SIPORTO (2025-2 kosong di DB uji)');
select pg_temp.sebagai(:MC);
select pg_temp.gagal(format($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"%s","kelas":"A","nilai_awal":"A","hal":"x","alasan":"y","dosen":["%s"]}')$$,
  pg_temp.mk('TKGD269001'), pg_temp.dsn('CLV')), 'A-', 'nilai A tidak bisa diajukan');
select pg_temp.cek(laporgeodesi.mk_semester() ->> 'jenjang' = 'S1' and jsonb_array_length(laporgeodesi.mk_semester() -> 'mk') = 5
  and laporgeodesi.mk_semester()::text !~ 'Komputasi Geospasial Lanjut' and laporgeodesi.mk_semester()::text !~ '@', 'mahasiswa S1: 5 MK S1 dari SIPORTO (tanpa MK S2, tanpa email dosen)');
select pg_temp.gagal(format($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"%s","kelas":"A","nilai_awal":"C","hal":"x","alasan":"y"}')$$, pg_temp.mk('TKD279901')), 'jenjang', 'MK S2 ditolak untuk mahasiswa S1');
select pg_temp.gagal(format($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"%s","kelas":"A","nilai_awal":"C","hal":"x","alasan":"y"}')$$, pg_temp.mk('TKGD269009')), 'ditawarkan', 'MK yang tidak ditawarkan ditolak');
select pg_temp.gagal($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"1","kelas":"A","nilai_awal":"C","hal":"x","alasan":"y"}')$$, 'ditawarkan', 'id MK lama (laporgeodesi.mata_kuliah) ditolak');
select pg_temp.gagal(format($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"%s","kelas":"A","nilai_awal":"C","hal":"x","alasan":"y"}')$$, pg_temp.mk('TKGD269004')), 'belum memiliki dosen pengampu', 'MK tanpa pengampu: wajib memilih dosen');
insert into v select 'tr', laporgeodesi.ajukan_transparansi(null, jsonb_build_object('mk_id', pg_temp.mk('TKGD269001'),
  'kelas', 'A', 'nilai_awal', 'C+', 'hal', 'Nilai UAS', 'alasan', 'Mohon rincian.', 'dosen', jsonb_build_array(pg_temp.dsn('CLV'), pg_temp.dsn('TAD'))));
select pg_temp.cek((select jsonb_agg(d -> 'id' order by (d ->> 'urutan')::int) from jsonb_array_elements((select x -> 'dosen' from jsonb_array_elements(laporgeodesi.transparansi_saya()) x
  where x ->> 'id' = (select id::text from v where k = 'tr'))) d) = jsonb_build_array(pg_temp.dsn('CLV'), pg_temp.dsn('TAD'))
  and (select x ->> 'mk_siporto' from jsonb_array_elements(laporgeodesi.transparansi_saya()) x where x ->> 'id' = (select id::text from v where k = 'tr')) = pg_temp.mk('TKGD269001')::text,
  'dosen tujuan otomatis = pengampu SIPORTO (CLV, TAD); mk_siporto tersimpan');
select pg_temp.gagal(format($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"%s","kelas":"A","nilai_awal":"C","hal":"x","alasan":"y","dosen":["%s"]}')$$,
  pg_temp.mk('TKGD269001'), pg_temp.dsn('CLV')), 'masih menunggu', 'MK sama yang masih menunggu ditolak');
select laporgeodesi.ajukan_transparansi(null, jsonb_build_object('mk_id', pg_temp.mk('TKGD269002'), 'kelas', 'B', 'nilai_awal', 'D', 'hal', 'a', 'alasan', 'b', 'dosen', jsonb_build_array(pg_temp.dsn('CLV'))));
select laporgeodesi.ajukan_transparansi(null, jsonb_build_object('mk_id', pg_temp.mk('TKGD269004'), 'kelas', 'B', 'nilai_awal', 'D', 'hal', 'a', 'alasan', 'b', 'dosen', jsonb_build_array(pg_temp.dsn('CLV'))));
select pg_temp.gagal(format($$select laporgeodesi.ajukan_transparansi(null, '{"mk_id":"%s","kelas":"A","nilai_awal":"C","hal":"x","alasan":"y","dosen":["%s"]}')$$,
  pg_temp.mk('TKGD269005'), pg_temp.dsn('CLV')), '3 pengajuan', 'maksimal 3 pengajuan aktif');
select pg_temp.cek((select jsonb_array_length(x -> 'dosen') = 1 and x -> 'dosen' -> 0 ->> 'id' = pg_temp.dsn('CLV')::text from jsonb_array_elements(laporgeodesi.transparansi_saya()) x
  where x ->> 'mk_kode' = 'TKGD269004'), 'MK tanpa pengampu SIPORTO: dosen pilihan mahasiswa (CLV)');
select pg_temp.sebagai(:MB);
select laporgeodesi.ajukan_transparansi(null, jsonb_build_object('mk_id', pg_temp.mk('TKGD269005'),
  'kelas', 'A', 'nilai_awal', 'C', 'hal', 'a', 'alasan', 'b', 'dosen', jsonb_build_array(pg_temp.dsn('DWL'))));
select pg_temp.cek((select jsonb_array_length(x -> 'dosen') from jsonb_array_elements(laporgeodesi.transparansi_saya()) x where x ->> 'mk_kode' = 'TKGD269005') = 5
  and laporgeodesi.transparansi_saya()::text !~ pg_temp.dsn('DWL')::text, 'MK 5 pengampu: pengajuan masuk ke kelima pengampu (pilihan dosen klien diabaikan)');
select pg_temp.sebagai(:MC);
select pg_temp.cek((laporgeodesi.ajukan_transparansi((select id from v where k = 'tr'), jsonb_build_object('mk_id', pg_temp.mk('TKGD269001'),
  'kelas', 'IUP', 'nilai_awal', 'C', 'hal', 'Nilai UAS', 'alasan', 'Mohon rincian.', 'dosen', jsonb_build_array(pg_temp.dsn('CLV'), pg_temp.dsn('TAD'))))) = (select id from v where k = 'tr'), 'mahasiswa mengubah pengajuan yang belum ditanggapi');
-- kedua dosen melihat pengajuan; CLV menanggapi lebih dulu → TAD terkunci
select pg_temp.sebagai('triasaditya@ugm.ac.id');
select pg_temp.cek((select (x ->> 'bisa_tanggapi')::boolean from jsonb_array_elements(laporgeodesi.transparansi_masuk()) x where x ->> 'id' = (select id::text from v where k = 'tr')), 'TAD melihat pengajuan (bisa tanggapi)');
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek(not exists (select 1 from jsonb_array_elements(laporgeodesi.transparansi_masuk()) x where x ->> 'id' = (select id::text from v where k = 'tr')), 'dosen lain tidak melihat');
select pg_temp.gagal(format($$select laporgeodesi.tanggapi_transparansi('%s', '{"nilai_hasil":"B","tanggapan":"x"}')$$, (select id from v where k = 'tr')), 'tidak ditujukan', 'dosen lain tidak bisa menanggapi');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.gagal(format($$select laporgeodesi.tanggapi_transparansi('%s', '{"nilai_hasil":"B","tanggapan":"x","lampiran":"data:text/html;base64,AAAA"}')$$, (select id from v where k = 'tr')), 'format', 'lampiran bukan gambar ditolak');
select pg_temp.cek(laporgeodesi.tanggapi_transparansi((select id from v where k = 'tr'), '{"nilai_hasil":"B","tanggapan":"Nilai UAS dikoreksi.","lampiran":"data:image/jpeg;base64,/9j/4AAQ"}') ->> 'status' = 'dikonfirmasi', 'CLV menanggapi (dengan gambar)');
select pg_temp.sebagai('triasaditya@ugm.ac.id');
select pg_temp.cek((select (x ->> 'bisa_tanggapi')::boolean = false and x -> 'direspon_oleh' ->> 'nama' like 'Calvin%'
  from jsonb_array_elements(laporgeodesi.transparansi_masuk()) x where x ->> 'id' = (select id::text from v where k = 'tr')), 'TAD: terkunci, melihat "ditanggapi oleh Calvin"');
select pg_temp.gagal(format($$select laporgeodesi.tanggapi_transparansi('%s', '{"nilai_hasil":"B+","tanggapan":"x"}')$$, (select id from v where k = 'tr')), 'sudah ditanggapi oleh Calvin', 'TAD tidak bisa menanggapi lagi');
select pg_temp.cek(laporgeodesi.lampiran_transparansi((select id from v where k = 'tr')) like 'data:image/jpeg%', 'dosen tujuan bisa membuka lampiran');
select pg_temp.sebagai(:MC);
select pg_temp.cek((select x ->> 'status' = 'dikonfirmasi' and x ->> 'nilai_hasil' = 'B' and x -> 'direspon_oleh' = 'null'::jsonb and (x ->> 'ada_lampiran')::boolean
  from jsonb_array_elements(laporgeodesi.transparansi_saya()) x where x ->> 'id' = (select id::text from v where k = 'tr')), 'mahasiswa melihat hasil TANPA nama dosen penanggap');
select pg_temp.cek(laporgeodesi.lampiran_transparansi((select id from v where k = 'tr')) is not null, 'mahasiswa pemilik bisa membuka lampiran');
select pg_temp.gagal(format($$select laporgeodesi.hapus_transparansi('%s')$$, (select id from v where k = 'tr')), 'sudah ditanggapi', 'pengajuan yang sudah ditanggapi tidak bisa dihapus');
select pg_temp.sebagai(:MB);
select pg_temp.gagal(format($$select laporgeodesi.lampiran_transparansi('%s')$$, (select id from v where k = 'tr')), 'akses', 'mahasiswa lain tidak bisa membuka lampiran');
select pg_temp.cek(jsonb_array_length(laporgeodesi.transparansi_saya()) = 1 and position((select id::text from v where k = 'tr') in laporgeodesi.transparansi_saya()::text) = 0, 'mahasiswa lain hanya melihat pengajuannya sendiri');
-- CLV merevisi tanggapannya sendiri (penanggap & waktu tetap)
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek(laporgeodesi.tanggapi_transparansi((select id from v where k = 'tr'), '{"nilai_hasil":"B+","tanggapan":"Revisi: B+.","lampiran":""}') ->> 'nilai_hasil' = 'B+', 'penanggap merevisi & menghapus gambar');
reset role;
select pg_temp.cek(not exists (select 1 from laporgeodesi.transparansi_lampiran where transparansi_id = (select id from v where k = 'tr')), 'gambar terhapus');
-- data lama: penanggap tidak tercatat → hanya superadmin yang bisa merevisi
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((select (x ->> 'bisa_tanggapi')::boolean = false from jsonb_array_elements(laporgeodesi.transparansi_masuk()) x where (x ->> 'no_lama')::int = 1), 'data lama terkonfirmasi: dosen tidak bisa menanggapi ulang');

\echo 'SEMUA UJI LAPOR GEODESI LULUS'
