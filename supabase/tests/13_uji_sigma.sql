-- Uji RLS, RPC, antrean GAS & impor SIGMA (DB uji tests/db_sigma.sh: semua migrasi + impor lokal + 20261123000100 + impor 15).
-- Orang uji: calvin (superadmin), krishna.dut2002@ (THL pengirim, level pengguna), nabilaarinurhasanah@ (pengirim, mahasiswa aktif),
-- dosen TAD (tanpa akses SIGMA), anon (halaman berhenti berlangganan).
\set ON_ERROR_STOP 1
\pset tuples_only on

create or replace function pg_temp.sebagai(p_email text) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.cek(ok boolean, pesan text) returns void language plpgsql as $$
begin if not coalesce(ok, false) then raise exception 'GAGAL: %', pesan; end if; raise notice 'OK  %', pesan; end $$;
create or replace function pg_temp.gagal(p_sql text, p_pola text, pesan text) returns void language plpgsql as $$
begin
  begin execute p_sql;
  exception when others then
    if sqlerrm ~* p_pola then raise notice 'OK  % (ditolak: %)', pesan, sqlerrm; return; end if;
    raise exception 'GAGAL: % — pesan lain: %', pesan, sqlerrm;
  end;
  raise exception 'GAGAL: % — tidak ditolak', pesan;
end $$;
create temp table v (k text primary key, t text);
grant all on v to authenticated, anon;
create or replace function pg_temp.simpan(k text, t text) returns void language sql as $$ insert into v values (k, t) on conflict (k) do update set t = excluded.t $$;
create or replace function pg_temp.ambil(k text) returns text language sql as $$ select t from v where v.k = $1 $$;
\set SU '''calvin.wijaya@mail.ugm.ac.id'''
\set THL '''krishna.dut2002@mail.ugm.ac.id'''
\set THL2 '''nabilaarinurhasanah@mail.ugm.ac.id'''
select pg_temp.simpan('dsn', (select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'TAD'));

-- 0. impor & struktur ---------------------------------------------------------------------------------------------
reset role;
select pg_temp.cek((select count(*) from sigma.alumni) = 3242, 'impor 3242 alumni (baris uji palsu NIU 10001 dilewati)');
select pg_temp.cek((select count(*) from sigma.alumni where niu = '8299') = 2, 'NIU ganda tetap diimpor (bukan unik)');
select pg_temp.cek((select count(*) from sigma.alumni where email is not null) = 1404
  and (select count(*) from sigma.alumni where email is not null and not private.sg_email_ok(email)) = 3, '1404 alumni beremail, 3 format salah ditandai');
select pg_temp.cek((select lokasi from sigma.alumni where nama = 'Calvin Wijaya' and niu = '47720') is null, 'lokasi "Untuk Testing" dikosongkan');
select pg_temp.cek((select count(*) from sigma.alumni where lokasi = 'Aceh') = 1, 'Nangroe Aceh Darussalam → Aceh');
select pg_temp.cek((select count(*) from sigma.mitra) = 282 and (select count(*) from sigma.pengguna_lulusan) = 265, 'impor 282 mitra, 265 pengguna');
select pg_temp.cek((select count(*) from sigma.pengguna_lulusan where kelompok = 'S2 - Tracer Study') = 5, 'segmen survei sheet User → kolom kelompok');
select pg_temp.cek((select count(*) from sigma.broadcast where status = 'arsip') = 46
  and (select count(*) from sigma.broadcast where status = 'arsip' and mode = 'milis') = 11, '46 log lama (11 milis)');
select pg_temp.cek((select cardinality(gagal_lama) from sigma.broadcast where no_lama = 4) = 50, 'log No 4: 50 email gagal tersimpan');
select pg_temp.cek((select count(*) from sigma.kirim where status = 'dibatalkan') = 903, 'antrean macet 903 → dibatalkan');
select pg_temp.cek((select count(*) from core.akses where aplikasi_id = 'sigma' and level = 'pengguna') = 9, '9 pengguna SIGMA lama');
select pg_temp.cek((select count(*) from sigma.provinsi) = 38 and (select count(*) from sigma.milis) = 5, '38 provinsi, 5 milis');

-- 1. anon -----------------------------------------------------------------------------------------------------------
reset role; set role anon;
do $$ begin
  begin perform 1 from sigma.alumni; raise exception 'anon bisa membaca';
  exception when insufficient_privilege then raise notice 'OK  anon tidak bisa membaca alumni'; end;
  begin perform sigma.saya(); raise exception 'anon bisa rpc';
  exception when insufficient_privilege then raise notice 'OK  anon tidak bisa memanggil RPC sigma'; end;
end $$;
select pg_temp.gagal($$select gerbang.sigma_ambil('salah', 100)$$, 'Token tidak valid', 'anon tanpa token tidak bisa mengambil antrean');
select pg_temp.gagal($$select gerbang.sigma_lapor(null, '[]')$$, 'Token tidak valid', 'anon tanpa token tidak bisa melapor');
select pg_temp.gagal($$select gerbang.sigma_berhenti('bukan email')$$, 'tidak valid', 'formulir berhenti: email tidak valid ditolak');

-- 2. tanpa akses ------------------------------------------------------------------------------------------------------
select pg_temp.sebagai(pg_temp.ambil('dsn'));
select pg_temp.cek(sigma.saya() is null, 'dosen tanpa akses: saya() null');
select pg_temp.cek((select count(*) from sigma.alumni) = 0, 'dosen tanpa akses: RLS → 0 alumni');
select pg_temp.gagal($$select sigma.statistik()$$, 'tidak memiliki akses SIGMA', 'dosen tanpa akses tidak bisa statistik');

-- 3. THL (pengguna) ---------------------------------------------------------------------------------------------------
select pg_temp.sebagai(:THL);
select pg_temp.cek((sigma.saya() ->> 'level') = 'pengguna' and not (sigma.saya() ->> 'admin')::boolean and (sigma.saya() ->> 'thl')::boolean, 'THL: level pengguna, bukan admin');
select pg_temp.cek((select count(*) from sigma.alumni) = 3242 and (select count(*) from sigma.mitra) = 282, 'THL melihat semua data');
select pg_temp.cek((sigma.statistik() -> 'alumni' ->> 'bisa_dikirim')::int = 1401, 'statistik: 1401 alumni bisa dikirimi');
do $$ begin
  begin perform 1 from sigma.broadcast; raise exception 'THL bisa membaca tabel broadcast langsung';
  exception when insufficient_privilege then raise notice 'OK  tabel broadcast hanya lewat RPC'; end;
  begin insert into sigma.alumni (nama) values ('x'); raise exception 'insert langsung lolos';
  exception when insufficient_privilege then raise notice 'OK  insert langsung ditolak'; end;
end $$;
select pg_temp.gagal($$select sigma.simpan_kontak('alumni', null, '{"nama":"X"}')$$, 'Hanya admin', 'THL tidak bisa menambah alumni');
select pg_temp.gagal($$select sigma.hapus_kontak('alumni', (select id from sigma.alumni limit 1))$$, 'Hanya admin', 'THL tidak bisa menghapus');
select pg_temp.gagal($$select sigma.impor_kontak('alumni', '[]')$$, 'Hanya admin', 'THL tidak bisa impor');
select pg_temp.gagal($$select sigma.atur_berhenti('a@b.co', true)$$, 'Hanya admin', 'THL tidak bisa mengatur berhenti');
select pg_temp.gagal($$select sigma.simpan_pengaturan('{}')$$, 'superadmin', 'THL tidak bisa mengubah pengaturan');
select pg_temp.gagal($$select sigma.buat_token_gas()$$, 'superadmin', 'THL tidak bisa membuat token');
select pg_temp.simpan('nls', (sigma.simpan_newsletter(null, '{"judul":"Skrip sisipan","template":"pengumuman","html":"<html><head><!-- Global site tag (gtag.js) - Google Analytics -->\n<script async src=\"https://www.googletagmanager.com/gtag/js?id=UA-1\"></script>\n<SCRIPT>gtag(1)</SCRIPT></head><body><p>0123456789012345678901234567890123456789012345678901234567</p><script>alert(1)</script></body></html>"}') ->> 'id'));
reset role;
select pg_temp.cek((select html from sigma.newsletter where id = pg_temp.ambil('nls')::uuid) !~* 'script|gtag|Global site tag'
  and (select html from sigma.newsletter where id = pg_temp.ambil('nls')::uuid) like '%<p>0123%', 'skrip (gtag sisipan server, <script>) dibuang saat simpan, isi tetap');
select pg_temp.sebagai(:THL);
select pg_temp.gagal($$select sigma.simpan_newsletter(null, '{"judul":"x","template":"pengumuman","html":"<p style=\"margin:0\" onclick=\"x()\">012345678901234567890123456789012345678901234567890123456789</p>"}')$$,
  'tidak diizinkan: <p style', 'atribut onclick di dalam tag ditolak (pesan menyebut potongannya)');
select pg_temp.gagal($$select sigma.simpan_newsletter(null, '{"judul":"x","template":"pengumuman","html":"<p>0123456789012345678901234567890123456789012345678901234567<a href=\" javascript:alert(1)\">x</a></p>"}')$$,
  'tidak diizinkan', 'tautan javascript: ditolak');
select pg_temp.cek((sigma.simpan_newsletter(null, '{"judul":"Teks biasa","template":"pengumuman","html":"<p>Kuliah tamu secara online = gratis. Kelas JavaScript: dasar. Tulisan &lt;script&gt; sebagai teks. Daftar di https://forms.gle/x?online=1</p>"}') ->> 'id') is not null,
  'teks biasa "online = …", "JavaScript:", "&lt;script&gt;" diterima (dulu salah ditolak)');
select pg_temp.simpan('nl', (sigma.simpan_newsletter(null, jsonb_build_object('judul', 'Uji SIGMA', 'template', 'pengumuman', 'personalisasi', true,
  'isian', '{"judul":"Uji SIGMA"}'::jsonb, 'html', '<html><body><p>Yth. {{NAMA_PENERIMA}}, isi uji newsletter SIGMA.</p><a href="{{TAUTAN_BERHENTI}}">berhenti</a></body></html>')) ->> 'id'));
select pg_temp.cek((select count(*) from sigma.daftar_newsletter() where id = pg_temp.ambil('nl')::uuid) = 1, 'THL membuat newsletter');
select pg_temp.gagal(format($$select sigma.simpan_newsletter(%L, '{"judul":"y","template":"pengumuman","html":"<p>012345678901234567890123456789012345678901234567890123456789</p>"}', '2000-01-01')$$, pg_temp.ambil('nl')),
  'baru saja diubah', 'cek versi: penyuntingan bentrok ditolak');

-- sasaran
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"alumni"}') ->> 'kirim')::int = 1401, 'sasaran semua alumni = 1401');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"alumni","angkatan_dari":1990,"angkatan_sampai":2010}') ->> 'kirim')::int
  = (select count(*) from sigma.alumni where angkatan between 1990 and 2010 and private.sg_email_ok(email)), 'sasaran alumni produktif 1990–2010');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"alumni","lokasi":["DKI Jakarta"]}') ->> 'kirim')::int
  = (select count(*) from sigma.alumni where lokasi = 'DKI Jakarta' and private.sg_email_ok(email)), 'sasaran alumni per lokasi');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"alumni","kosong_lokasi":true}') ->> 'kirim')::int
  = (select count(*) from sigma.alumni where lokasi is null and private.sg_email_ok(email)), 'sasaran alumni lokasi kosong');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"mitra","kategori":["Sekolah"]}') ->> 'duplikat')::int >= 1, 'mitra: email ganda dihitung sekali');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"pengguna","kelompok_survei":["S1 - Tracer Study"]}') ->> 'kirim')::int = 5, 'pengguna per segmen survei');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"internal","jenis":["dosen"]}') ->> 'kirim')::int > 20, 'internal: dosen aktif dari core');
select pg_temp.gagal($$select sigma.hitung_sasaran(jsonb_build_object('kelompok','manual','email',(select jsonb_agg('x'||g||'@ugm.ac.id') from generate_series(1,51) g)))$$,
  'maksimal 50', 'manual > 50 email ditolak');
select pg_temp.gagal(format($$select sigma.buat_broadcast(%L, 'milis', '{"kelompok":"alumni"}')$$, pg_temp.ambil('nl')), 'Mode milis', 'mode milis harus sasaran milis');
select pg_temp.gagal(format($$select sigma.buat_broadcast(%L, 'bcc', '{"kelompok":"alumni","angkatan_dari":2099}')$$, pg_temp.ambil('nl')), 'Tidak ada penerima', 'tanpa penerima ditolak');
select pg_temp.simpan('b1', sigma.buat_broadcast(pg_temp.ambil('nl')::uuid, 'personal',
  '{"kelompok":"manual","email":["satu@contoh.ac.id","dua@contoh.ac.id","tiga@contoh.ac.id","empat@contoh.ac.id","salah@gmail,com"]}', null, 'uji') ->> 'id');
select pg_temp.gagal(format($$select sigma.buat_broadcast(%L, 'personal', '{"kelompok":"manual","email":["satu@contoh.ac.id","dua@contoh.ac.id","tiga@contoh.ac.id","empat@contoh.ac.id","salah@gmail,com"]}')$$,
  pg_temp.ambil('nl')), 'baru saja dibuat', 'klik ganda dicegah');
select pg_temp.cek((sigma.riwayat(1, 5) -> 'baris' -> 0 ->> 'jumlah')::int = 4, 'broadcast baru: 4 penerima (email salah dilewati)');

-- 4. superadmin & antrean GAS -------------------------------------------------------------------------------------------
select pg_temp.sebagai(:SU);
select pg_temp.cek((sigma.saya() ->> 'superadmin')::boolean, 'calvin superadmin');
select pg_temp.simpan('tok', sigma.buat_token_gas());
select pg_temp.gagal($$select sigma.simpan_pengaturan('{"gas_url":"https://evil.example/x"}')$$, 'tidak valid', 'URL GAS harus script.google.com');
select pg_temp.cek((sigma.simpan_pengaturan('{"gas_url":"https://script.google.com/macros/s/AKfyc_uji-123/exec","url_publik":"https://sms.ft.ugm.ac.id/dtgd/sigma"}') ->> 'url_publik')
  = 'https://sms.ft.ugm.ac.id/dtgd/sigma/', 'pengaturan: URL publik dilengkapi "/"');
reset role; set role anon;
select pg_temp.cek((gerbang.sigma_ambil(pg_temp.ambil('tok'), 3, 100, 'uji') -> 'penerima' ->> 0) is not null, 'GAS mengambil batch');
reset role;
select pg_temp.cek((select count(*) from sigma.kirim where broadcast_id = pg_temp.ambil('b1')::uuid and status = 'proses') = 3, 'kuota 3 → 3 penerima diklaim (proses)');
select pg_temp.cek((select status from sigma.broadcast where id = pg_temp.ambil('b1')::uuid) = 'dikirim', 'status broadcast → dikirim');
select pg_temp.simpan('h1', (select jsonb_agg(jsonb_build_object('id', id, 'ok', email <> 'dua@contoh.ac.id', 'galat', case when email = 'dua@contoh.ac.id' then 'Invalid email' end))
   from sigma.kirim where broadcast_id = pg_temp.ambil('b1')::uuid and status = 'proses')::text);
set role anon;
select pg_temp.cek((gerbang.sigma_ambil(pg_temp.ambil('tok'), 0, 100) ->> 'alasan') = 'kuota harian habis', 'kuota habis → tidak mengambil');
select pg_temp.cek((gerbang.sigma_lapor(pg_temp.ambil('tok'), pg_temp.ambil('h1')::jsonb, 7) ->> 'terkirim')::int = 2, 'lapor: 2 terkirim, 1 gagal');
select pg_temp.cek((gerbang.sigma_ambil(pg_temp.ambil('tok'), 7, 100) -> 'penerima' -> 0 ->> 'email') = 'tiga@contoh.ac.id', 'sisa antrean diambil di putaran berikut');
reset role;
-- simulasi GAS mati di tengah jalan: klaim > 20 menit kembali ke antrean
update sigma.kirim set diklaim_at = now() - interval '25 minutes' where broadcast_id = pg_temp.ambil('b1')::uuid and status = 'proses';
set role anon;
select pg_temp.cek(jsonb_array_length(gerbang.sigma_ambil(pg_temp.ambil('tok'), 7, 100) -> 'penerima') = 1, 'klaim kedaluwarsa (> 20 menit) diambil ulang');
reset role;
select pg_temp.simpan('h2', (select jsonb_agg(jsonb_build_object('id', id, 'ok', true)) from sigma.kirim where status = 'proses')::text);
set role anon;
select gerbang.sigma_lapor(pg_temp.ambil('tok'), pg_temp.ambil('h2')::jsonb, 6);
reset role;
select pg_temp.cek((select status from sigma.broadcast where id = pg_temp.ambil('b1')::uuid) = 'selesai', 'semua dilaporkan → selesai');
select pg_temp.sebagai(:SU);
select pg_temp.cek((sigma.riwayat(1, 5) -> 'baris' -> 0 ->> 'terkirim')::int = 3 and (sigma.riwayat(1, 5) -> 'baris' -> 0 ->> 'gagal')::int = 1, 'riwayat: 3 terkirim, 1 gagal');
select pg_temp.cek((sigma.status_gas() ->> 'kuota_sisa')::int = 6 and (sigma.status_gas() ->> 'versi') = 'uji', 'status GAS: kuota & versi tercatat');
-- kirim ulang yang gagal (pembuat/admin)
select pg_temp.sebagai(:THL2);
select pg_temp.gagal(format($$select sigma.kirim_ulang_gagal(%L)$$, pg_temp.ambil('b1')), 'pembuat broadcast atau admin', 'pengirim lain tidak bisa mengirim ulang');
select pg_temp.gagal(format($$select sigma.hapus_newsletter(%L)$$, pg_temp.ambil('nl')), 'pembuat newsletter atau admin', 'pengirim lain tidak bisa menghapus newsletter');
select pg_temp.sebagai(:THL);
select pg_temp.cek((sigma.kirim_ulang_gagal(pg_temp.ambil('b1')::uuid) ->> 'diantrekan')::int = 1, 'pembuat mengantrekan ulang 1 yang gagal');
select pg_temp.cek((sigma.batalkan_broadcast(pg_temp.ambil('b1')::uuid) ->> 'dibatalkan')::int = 1, 'pembuat membatalkan sisa antrean');

-- 5. berhenti berlangganan ---------------------------------------------------------------------------------------------
reset role;
select pg_temp.simpan('tk', (select token::text from sigma.kirim where email = 'satu@contoh.ac.id' limit 1));
set role anon;
select pg_temp.cek((gerbang.sigma_berhenti(pg_temp.ambil('tk')) ->> 'email') like 'sa•••@contoh.ac.id', 'berhenti lewat token (email disamarkan)');
reset role;
select pg_temp.cek((select sumber from sigma.berhenti where email = 'satu@contoh.ac.id') = 'tautan', 'berhenti tercatat sumber tautan');
select pg_temp.simpan('ae', (select email from sigma.alumni where private.sg_email_ok(email) and aktif order by email limit 1));
set role anon;
select gerbang.sigma_berhenti(upper(pg_temp.ambil('ae')), 'Terlalu sering');
reset role;
select pg_temp.cek((select not aktif from sigma.alumni where email = pg_temp.ambil('ae')), 'berhenti lewat formulir → alumni otomatis tidak aktif');
select pg_temp.sebagai(:THL);
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"alumni"}') ->> 'kirim')::int = 1400 and (sigma.hitung_sasaran('{"kelompok":"alumni"}') ->> 'berhenti')::int = 1,
  'sasaran alumni kini 1400 (1 berhenti)');
select pg_temp.cek((sigma.hitung_sasaran(jsonb_build_object('kelompok', 'manual', 'email', jsonb_build_array(pg_temp.ambil('ae')))) ->> 'kirim')::int = 0,
  'email berhenti tidak bisa dikirimi lewat daftar manual');

-- 6. admin: CRUD, impor, versi -------------------------------------------------------------------------------------------
select pg_temp.sebagai(:SU);
select pg_temp.gagal($$select sigma.simpan_kontak('alumni', null, '{"nama":"Uji","email":"uji@gmail,com"}')$$, 'tidak valid', 'email salah ditolak saat simpan');
select pg_temp.gagal($$select sigma.simpan_kontak('alumni', null, '{"nama":"Uji","angkatan":"19x"}')$$, 'Tahun', 'tahun salah ditolak');
select pg_temp.simpan('al', sigma.simpan_kontak('alumni', null, '{"niu":"999001","nama":"Alumni Uji","angkatan":"2015","tahun_lulus":"2019","email":" Uji.Alumni@Gmail.com ","lokasi":"jogja"}')::text);
reset role;
select pg_temp.cek((select email || '|' || lokasi from sigma.alumni where id = pg_temp.ambil('al')::uuid) = 'uji.alumni@gmail.com|Daerah Istimewa Yogyakarta', 'email dinormalkan, "jogja" → DIY');
select pg_temp.sebagai(:SU);
select pg_temp.gagal(format($$select sigma.simpan_kontak('alumni', %L, '{"nama":"Alumni Uji 2"}', '2000-01-01')$$, pg_temp.ambil('al')), 'baru saja diubah', 'cek versi alumni');
select pg_temp.cek((sigma.impor_kontak('alumni', '[{"niu":"999001","nama":"Alumni Uji","lokasi":"Jawa Barat"},{"niu":"999002","nama":"Baru Impor","email":"baru@ugm.ac.id"},{"nama":""}]', true)
  ->> 'ditambah')::int = 1, 'impor: 1 baru, 1 diperbarui, 1 dilewati');
reset role;
select pg_temp.cek((select lokasi from sigma.alumni where niu = '999001') = 'Jawa Barat' and (select email from sigma.alumni where niu = '999001') = 'uji.alumni@gmail.com',
  'impor timpa: kolom kosong tidak menimpa email');
select pg_temp.sebagai(:SU);
select sigma.hapus_kontak('alumni', pg_temp.ambil('al')::uuid);
select sigma.simpan_milis('alumni.s2@ugm.ac.id', 'Alumni S2', 9::smallint, true);
select pg_temp.cek((select count(*) from sigma.milis) = 6, 'admin menambah milis');
select pg_temp.cek((sigma.riwayat(1, 10, '', 'arsip') ->> 'total')::int = 46 and jsonb_array_length(sigma.riwayat(2, 10, '', 'arsip') -> 'baris') = 10
  and jsonb_array_length(sigma.riwayat(5, 10, '', 'arsip') -> 'baris') = 6, 'riwayat berhalaman: 46 log = 10+10+10+10+6');
select pg_temp.cek((sigma.riwayat(1, 20, 'IUP', '') ->> 'total')::int >= 10, 'riwayat: cari subjek');
select pg_temp.cek((sigma.riwayat(1, 20, '', '', '2026-08') ->> 'total')::int = 11, 'riwayat: filter bulan Agustus 2026 (WIB)');
reset role;
select pg_temp.simpan('lama', (select id::text from sigma.broadcast where status = 'dibatalkan' and no_lama is null and jumlah = 903));
select pg_temp.sebagai(:SU);
select pg_temp.cek((sigma.rincian_broadcast(pg_temp.ambil('lama')::uuid, 2, 200) ->> 'total')::int = 903
  and jsonb_array_length(sigma.rincian_broadcast(pg_temp.ambil('lama')::uuid, 5, 200) -> 'penerima') = 103,
  'rincian antrean lama berhalaman (903)');
select sigma.hapus_newsletter(pg_temp.ambil('nl')::uuid);
reset role;
select pg_temp.cek((select html from sigma.broadcast where id = pg_temp.ambil('b1')::uuid) like '%isi uji%'
  and (select newsletter_id from sigma.broadcast where id = pg_temp.ambil('b1')::uuid) is null, 'hapus newsletter: salinan HTML broadcast tetap');
-- impor draf lama (GAS)
reset role; set role anon;
select pg_temp.cek((gerbang.sigma_impor_draf(pg_temp.ambil('tok'), '[{"drive_file_id":"1HZ3PiPGPIOF8ZJ3SJ-uji","judul":"Draf lama","html":"<html><body><img src=\"https://calvinwijaya.github.io/sigma/template/cover_newsletter.png\"><a href=\"http://ugm.id/UnsubscribeGeodesi\">x</a></body></html>","isian":{"templateType":"undangan","usePersonalisasi":true},"dibuat":"2026-11-20T06:58:45Z"}]') ->> 'diimpor')::int = 1
  and (gerbang.sigma_impor_draf(pg_temp.ambil('tok'), '[{"drive_file_id":"1HZ3PiPGPIOF8ZJ3SJ-uji","judul":"x","html":"<p>0123456789012345678901234567890123456789012345678901234567890</p>"}]') ->> 'dilewati')::int = 1,
  'impor draf lama sekali saja (drive_file_id unik)');
reset role;
select pg_temp.cek((select template || personalisasi::text from sigma.newsletter where drive_file_id = '1HZ3PiPGPIOF8ZJ3SJ-uji') = 'undangantrue', 'draf lama: template & personalisasi dari data-json');
set role anon;
select pg_temp.cek((gerbang.sigma_impor_draf(pg_temp.ambil('tok'), '[{"drive_file_id":"1vI1md-3PkaZ0v6oXgYk4vUtw-uji","judul":"Tata Tertib","html":"<html><head><!-- Global site tag (gtag.js) - Google Analytics -->\n<script async src=\"https://www.googletagmanager.com/gtag/js?id=UA-165289732-1\"></script>\n<script>\n window.dataLayer = window.dataLayer || [];\n gtag(\"config\", \"x\");\n</script></head><body><p>Isi draf lama 0123456789012345678901234567890123456789</p></body></html>"}]') ->> 'diimpor')::int = 1,
  'draf lama ber-gtag (sisipan server) kini diimpor');
reset role;
select pg_temp.cek((select html from sigma.newsletter where drive_file_id = '1vI1md-3PkaZ0v6oXgYk4vUtw-uji') !~* 'script|gtag', 'draf lama: skrip gtag dibuang');
select pg_temp.cek((select html from sigma.newsletter where drive_file_id = '1HZ3PiPGPIOF8ZJ3SJ-uji') like '%https://sms.ft.ugm.ac.id/dtgd/sigma/template/cover_newsletter.png%{{TAUTAN_BERHENTI}}%'
  and (select html from sigma.newsletter where drive_file_id = '1HZ3PiPGPIOF8ZJ3SJ-uji') not like '%github.io%', 'draf lama: gambar github.io → server departemen, tautan Google Form → halaman berhenti');

-- 7. kategori "Kolega Luar Negeri" (28 Des 2026): dipindah lewat impor "perbarui", terpisah dari Non-alumni saat kirim ------------
select pg_temp.sebagai(:SU);
select pg_temp.cek((sigma.impor_kontak('mitra', '[{"kategori":"Umum","nama":"Prof. Uji Satu","email":"satu@uji.example.edu","lingkup":"Luar Negeri","lokasi":"Uji University"},{"kategori":"Umum","nama":"Dr. Uji Dua","email":"dua@uji.example.jp","lingkup":"Luar Negeri"}]') ->> 'ditambah')::int = 2,
  'impor 2 kolega dengan kategori Umum');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"mitra","lingkup":["Luar Negeri"]}') ->> 'kirim')::int = 3, 'sebelum dipisah: Luar Negeri = 2 kolega + 1 kontak lama');
select pg_temp.cek((sigma.impor_kontak('mitra', '[{"kategori":"Kolega Luar Negeri","nama":"Prof. Uji Satu","email":"satu@uji.example.edu"},{"kategori":"Kolega Luar Negeri","nama":"Dr. Uji Dua","email":"dua@uji.example.jp"}]', false) ->> 'dilewati')::int = 2,
  'impor ulang tanpa "perbarui": dilewati');
select pg_temp.cek((sigma.impor_kontak('mitra', '[{"kategori":"Kolega Luar Negeri","nama":"Prof. Uji Satu","email":"satu@uji.example.edu"},{"kategori":"Kolega Luar Negeri","nama":"Dr. Uji Dua","email":"dua@uji.example.jp"}]', true) ->> 'diperbarui')::int = 2,
  'impor ulang + "perbarui": pindah kategori');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"mitra","kategori":["Kolega Luar Negeri"]}') ->> 'kirim')::int = 2, 'sasaran kolega luar negeri = 2 saja');
select pg_temp.cek((sigma.hitung_sasaran('{"kelompok":"mitra","kategori":["Lainnya","Mahasiswa","Sekolah","Siswa","Umum"],"lingkup":["Luar Negeri"]}') ->> 'kirim')::int = 1,
  'sasaran Non-alumni Luar Negeri = 1 (tanpa kolega)');
reset role;
select 'SEMUA UJI SIGMA LULUS';
