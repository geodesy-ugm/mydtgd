-- Uji RPC, hak akses, aturan & antrean GAS Pesan Ruang (DB uji tests/db_pesanruang.sh: semua migrasi + 20261123000200
-- + impor contoh tests/data_pesanruang/pesanan_ruang_contoh.csv). Tanggal relatif terhadap hari ini (Asia/Jakarta).
-- Orang uji: calvin (superadmin), dwi.sapto@ (admin, tendik), abd_basith@ & bambangkun@ (dosen), hanifahdwi@ (tendik),
-- nabilaarinurhasanah@ (mahasiswa, tanpa akses), anon (layar TV).
\set ON_ERROR_STOP 1
\pset tuples_only on

create or replace function pg_temp.sebagai(p_email text) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.anon() returns void language plpgsql as $$
begin reset role; perform set_config('request.jwt.claims', '', false); execute 'set role anon'; end $$;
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
-- tanggal relatif (hari ini + n) sebagai teks ISO
create or replace function pg_temp.h(n int) returns text language sql as $$ select ((now() at time zone 'Asia/Jakarta')::date + n)::text $$;
-- tanggal Senin depan + n
create or replace function pg_temp.senin(n int) returns text language sql as $$
  select ((now() at time zone 'Asia/Jakarta')::date + (8 - extract(isodow from (now() at time zone 'Asia/Jakarta')::date)::int) + 7 + n)::text $$;

\set SU '''calvin.wijaya@mail.ugm.ac.id'''
\set ADM '''dwi.sapto@ugm.ac.id'''
\set D1 '''abd_basith@ugm.ac.id'''
\set D2 '''bambangkun@ugm.ac.id'''
\set TDK '''hanifahdwi@ugm.ac.id'''
\set TDK2 '''helmy@ugm.ac.id'''
\set MHS '''nabilaarinurhasanah@mail.ugm.ac.id'''

-- 0. struktur & impor -------------------------------------------------------------------------------------------------
reset role;
select pg_temp.cek((select count(*) from pesanruang.ruang) = 20 and not (select cek_bentrok from pesanruang.ruang where kode = 'Lainnya'),
  '20 ruang; Lainnya tanpa cek bentrok');
select pg_temp.cek((select level from core.akses a join core.orang o on o.id = a.orang_id where o.email = :ADM and a.aplikasi_id = 'pesanruang') = 'admin',
  'dwi.sapto@ = admin Pesan Ruang');
select pg_temp.cek((select count(*) from pesanruang.pesanan where sumber = 'impor') = 11, 'impor contoh: 11 agenda');
select pg_temp.cek((select hari_ulang from pesanruang.seri where kode_lama = 'DTGD-1754000000100') = '{2,4}'
  and (select count(*) from pesanruang.pesanan p join pesanruang.seri s on s.id = p.seri_id where s.kode_lama = 'DTGD-1754000000100') = 3,
  'impor: seri berulang Selasa & Kamis (3 pertemuan)');
select pg_temp.cek((select bentrok_lama from pesanruang.pesanan where kode_lama = 'DTGD-1754000000002'), 'impor: bentrok lama ditandai, tetap diimpor');
select pg_temp.cek((select acara from pesanruang.pesanan where kode_lama = 'DTGD-1754000000500') = '[Ruang Baca] Ruang lama', 'impor: ruang tak dikenal → Lainnya + nama lama di acara');
select pg_temp.gagal($$insert into pesanruang.pesanan (tanggal, mulai, selesai, ruang_kode, acara, pic) values ('2026-08-03', '10:30', '10:45', 'RS.1', 'x', 'y')$$,
  'pesanan_tanpa_bentrok', 'constraint exclusion menolak sisipan langsung yang tumpang-tindih');

-- 1. anon (layar TV) ---------------------------------------------------------------------------------------------------
select pg_temp.anon();
select pg_temp.cek(jsonb_array_length(pesanruang.referensi() -> 'ruang') = 20 and pesanruang.referensi() -> 'pengaturan' ->> 'jam_buka' = '07:00',
  'anon: referensi ruang & pengaturan');
select pg_temp.cek(jsonb_array_length(pesanruang.agenda('2026-08-01', '2026-08-31')) = 6, 'anon: agenda Agustus terbaca (6)');
select pg_temp.cek(pesanruang.agenda('2026-08-01', '2026-08-31')::text !~ '@', 'anon: agenda tanpa email pemesan/CC');
select pg_temp.cek(not (pesanruang.rincian((select (x ->> 'id')::bigint from jsonb_array_elements(pesanruang.agenda('2026-08-03','2026-08-03')) x limit 1)) ? 'cc'),
  'anon: rincian tanpa CC & pemilik');
select pg_temp.gagal($$select pesanruang.agenda('2026-01-01', '2026-12-31')$$, 'maksimal 100 hari', 'rentang agenda > 100 hari ditolak');
do $$ begin
  begin perform 1 from pesanruang.pesanan; raise exception 'anon bisa membaca tabel';
  exception when insufficient_privilege then raise notice 'OK  anon tidak bisa membaca tabel langsung'; end;
  begin perform pesanruang.pesan('{}'); raise exception 'anon bisa memesan';
  exception when insufficient_privilege then raise notice 'OK  anon tidak bisa memanggil pesan()'; end;
end $$;
select pg_temp.gagal($$select gerbang.pesanruang_ambil('salah', 100)$$, 'Token tidak valid', 'gerbang tanpa token ditolak');

-- 2. hak dasar ---------------------------------------------------------------------------------------------------------
select pg_temp.sebagai(:MHS);
select pg_temp.cek(not (pesanruang.saya() ->> 'boleh_pesan')::boolean, 'mahasiswa: tidak boleh memesan');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.2","mulai":"09:00","selesai":"10:00","acara":"x","pic":"y"}')$$, pg_temp.h(1)),
  'tidak memiliki akses', 'mahasiswa: pesan ditolak');
select pg_temp.gagal($$select pesanruang.kontak()$$, 'tidak memiliki akses', 'mahasiswa: daftar kontak ditolak');
select pg_temp.sebagai(:D1);
select pg_temp.cek((pesanruang.saya() ->> 'boleh_pesan')::boolean and not (pesanruang.saya() ->> 'admin')::boolean, 'dosen: boleh pesan, bukan admin');
select pg_temp.sebagai(:ADM);
select pg_temp.cek((pesanruang.saya() ->> 'admin')::boolean and not (pesanruang.saya() ->> 'superadmin')::boolean, 'dwi.sapto: admin');
select pg_temp.sebagai(:SU);
select pg_temp.cek((pesanruang.saya() ->> 'superadmin')::boolean, 'calvin: superadmin');
select pg_temp.sebagai(:TDK);
select pg_temp.cek((pesanruang.saya() ->> 'admin')::boolean and not (pesanruang.saya() ->> 'superadmin')::boolean,
  'hanifahdwi: tetap admin (migrasi 20261123000300)');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((pesanruang.saya() ->> 'boleh_pesan')::boolean and not (pesanruang.saya() ->> 'admin')::boolean,
  'sigitm (admin lama): kini pengguna biasa');
select pg_temp.sebagai(:TDK);
select pg_temp.cek(jsonb_array_length(pesanruang.kontak()) between 30 and 60, 'kontak CC: dosen + tendik aktif');

-- 3. pesan harian, bentrok, CC ---------------------------------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.simpan('r1', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'RS.2', 'mulai', '09:00', 'selesai', '10:00',
  'acara', 'Bimbingan <script>alert(1)</script>', 'pic', 'Abdul Basith', 'peserta', '5', 'cc_mode', 'individu',
  'cc_individu', jsonb_build_array(:D2, :TDK), 'cc_manual', 'tamu@contoh.id; '))::text);
select pg_temp.cek((pg_temp.ambil('r1')::jsonb ->> 'ok')::boolean and (pg_temp.ambil('r1')::jsonb ->> 'jumlah')::int = 1, 'dosen: pesan harian besok');
select pg_temp.simpan('id1', pg_temp.ambil('r1')::jsonb -> 'ids' ->> 0);
reset role;
select pg_temp.cek((select cc from pesanruang.pesanan where id = pg_temp.ambil('id1')::bigint) = array[:D2, :TDK, 'tamu@contoh.id']::text[],
  'CC: 2 perorangan + 1 manual, urutan dipertahankan');
select pg_temp.cek((select count(*) from pesanruang.notifikasi where pesanan_id = pg_temp.ambil('id1')::bigint and jenis = 'baru'
  and kepada = :D1 and cardinality(cc) = 3) = 1, 'notifikasi konfirmasi masuk antrean (ke pemesan + CC)');
select pg_temp.sebagai(:D2);
select pg_temp.simpan('r2', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'RS.2', 'mulai', '09:30', 'selesai', '11:00',
  'acara', 'Rapat lab', 'pic', 'Bambang'))::text);
select pg_temp.cek(pg_temp.ambil('r2')::jsonb ->> 'alasan' = 'bentrok' and jsonb_array_length(pg_temp.ambil('r2')::jsonb -> 'bentrok') = 1,
  'dosen lain: jam tumpang-tindih ditolak (daftar bentrok dikembalikan)');
select pg_temp.cek((pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'RS.2', 'mulai', '10:00', 'selesai', '11:00',
  'acara', 'Rapat lab', 'pic', 'Bambang', 'kirim_email', false)) ->> 'ok')::boolean, 'jam bersambung (10:00 setelah 09–10) boleh');
select pg_temp.cek((pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'Lainnya', 'mulai', '09:00', 'selesai', '12:00',
  'acara', 'Lobby: pameran', 'pic', 'Bambang', 'kirim_email', false)) ->> 'ok')::boolean
  and (pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'Lainnya', 'mulai', '09:00', 'selesai', '12:00',
  'acara', 'Parkir: bazar', 'pic', 'Bambang', 'kirim_email', false)) ->> 'ok')::boolean, '"Lainnya" boleh dipakai bersamaan');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"09:00","selesai":"10:00","acara":"x","pic":"y","cc_individu":["abd_basith@ugm.ac.id","caris@ugm.ac.id","bilal.maruf@ugm.ac.id","cecep.pratama@ugm.ac.id"]}')$$, pg_temp.h(2)),
  'maksimal 3', 'CC perorangan > 3 ditolak');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"09:00","selesai":"10:00","acara":"x","pic":"y","cc_individu":["bukan.staf@gmail.com"]}')$$, pg_temp.h(2)),
  'tidak ada di daftar', 'CC perorangan di luar dosen/tendik ditolak');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"09:00","selesai":"10:00","acara":"x","pic":"y","cc_manual":"a@b"}')$$, pg_temp.h(2)),
  'tidak valid', 'email CC manual tidak valid ditolak');
select pg_temp.simpan('r3', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(2), 'ruang', 'RS.3', 'mulai', '13:00', 'selesai', '14:00',
  'acara', 'Info untuk semua', 'pic', 'Bambang', 'cc_mode', 'seluruh'))::text);
reset role;
select pg_temp.cek((select cc_label from pesanruang.pesanan where id = (pg_temp.ambil('r3')::jsonb -> 'ids' ->> 0)::bigint) = 'Seluruh Dosen DTGD'
  and (select cardinality(cc) from pesanruang.pesanan where id = (pg_temp.ambil('r3')::jsonb -> 'ids' ->> 0)::bigint) = (select count(*) - 1 from core.dosen),
  'CC seluruh dosen (tanpa pemesan sendiri) + label');
select pg_temp.sebagai(:D2);
select pg_temp.simpan('r4', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(2), 'ruang', 'RS.3', 'mulai', '15:00', 'selesai', '16:00',
  'acara', 'Info lab', 'pic', 'Bambang', 'cc_mode', 'lab', 'cc_lab', 'Survei Hidrografi', 'kirim_email', false))::text);
reset role;
select pg_temp.cek((select cc_label from pesanruang.pesanan where id = (pg_temp.ambil('r4')::jsonb -> 'ids' ->> 0)::bigint) = 'Dosen Lab. Survei Hidrografi'
  and (select count(*) from pesanruang.notifikasi where pesanan_id = (pg_temp.ambil('r4')::jsonb -> 'ids' ->> 0)::bigint) = 0,
  'CC per lab + kirim_email=false tidak membuat notifikasi');

-- 4. aturan non-admin: waktu, H-3, kapasitas, tanggal lampau -------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"10:00","selesai":"09:00","acara":"x","pic":"y"}')$$, pg_temp.h(3)),
  'setelah waktu mulai', 'jam selesai sebelum mulai ditolak');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"06:00","selesai":"09:00","acara":"x","pic":"y"}')$$, pg_temp.h(3)),
  'di antara 07:00 dan 20:00', 'di luar jam operasional ditolak');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"09:03","selesai":"10:00","acara":"x","pic":"y"}')$$, pg_temp.h(3)),
  'kelipatan 5', 'menit bukan kelipatan 5 ditolak');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"III.1","mulai":"08:00","selesai":"13:00","acara":"Seminar","pic":"y"}')$$, pg_temp.h(2)),
  'H-3', 'durasi 5 jam pada H-2 ditolak (non-admin)');
select pg_temp.cek((pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(3), 'ruang', 'III.1', 'mulai', '08:00', 'selesai', '13:00',
  'acara', 'Seminar', 'pic', 'Abdul', 'kirim_email', false)) ->> 'ok')::boolean, 'durasi 5 jam pada H-3 boleh');
select pg_temp.cek((pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'III.2', 'mulai', '08:00', 'selesai', '12:55',
  'acara', 'Kuliah panjang', 'pic', 'Abdul', 'kirim_email', false)) ->> 'ok')::boolean, 'durasi < 5 jam besok boleh');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"10:00","selesai":"11:00","acara":"x","pic":"y","peserta":20}')$$, pg_temp.h(4)),
  'Kapasitas ruangan RS.3 maksimal 12', 'peserta melebihi kapasitas ditolak (non-admin)');
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"RS.3","mulai":"10:00","selesai":"11:00","acara":"x","pic":"y"}')$$, pg_temp.h(-1)),
  'sudah lewat', 'tanggal kemarin ditolak (non-admin)');
select pg_temp.sebagai(:ADM);
select pg_temp.cek((pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'RS.3', 'mulai', '08:00', 'selesai', '15:00',
  'acara', 'Ujian (admin)', 'pic', 'Admin', 'peserta', 30, 'kirim_email', false)) ->> 'ok')::boolean
  and (pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(-1), 'ruang', 'RS.1', 'mulai', '08:00', 'selesai', '09:00',
  'acara', 'Catat susulan', 'pic', 'Admin', 'kirim_email', false)) ->> 'ok')::boolean, 'admin: lewati H-3, kapasitas & tanggal lampau');
select pg_temp.cek(pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(1), 'ruang', 'RS.3', 'mulai', '14:00', 'selesai', '16:00',
  'acara', 'x', 'pic', 'y', 'kirim_email', false)) ->> 'alasan' = 'bentrok', 'admin pun tidak boleh bentrok');

-- 5. berulang & periodik ---------------------------------------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.simpan('s1', pesanruang.pesan(jsonb_build_object('mode', 'berulang', 'tanggal_awal', pg_temp.senin(0), 'tanggal_akhir', pg_temp.senin(18),
  'hari_ulang', '[1,3]'::jsonb, 'ruang', 'III.4', 'mulai', '07:00', 'selesai', '09:30', 'acara', 'Kuliah Hitung Perataan', 'pic', 'Abdul', 'peserta', 18))::text);
select pg_temp.cek((pg_temp.ambil('s1')::jsonb ->> 'jumlah')::int = 6 and pg_temp.ambil('s1')::jsonb ->> 'seri_id' is not null,
  'berulang Senin & Rabu, 3 minggu → 6 agenda dalam satu seri');
reset role;
select pg_temp.cek((select count(*) from pesanruang.notifikasi where seri_id = (pg_temp.ambil('s1')::jsonb ->> 'seri_id')::uuid) = 1
  and (select data ->> 'jumlah' from pesanruang.notifikasi where seri_id = (pg_temp.ambil('s1')::jsonb ->> 'seri_id')::uuid) = '6',
  'satu email untuk satu seri (berisi jumlah pertemuan)');
select pg_temp.sebagai(:D2);
select pg_temp.simpan('s2', pesanruang.pesan(jsonb_build_object('mode', 'periodik', 'tanggal_awal', pg_temp.senin(14), 'tanggal_akhir', pg_temp.senin(20),
  'ruang', 'III.4', 'mulai', '09:00', 'selesai', '10:00', 'acara', 'Pelatihan', 'pic', 'Bambang', 'kirim_email', false))::text);
select pg_temp.cek(pg_temp.ambil('s2')::jsonb ->> 'alasan' = 'bentrok' and jsonb_array_length(pg_temp.ambil('s2')::jsonb -> 'bentrok') = 2,
  'periodik bentrok di 2 tanggal → seluruh seri ditolak');
select pg_temp.cek((pesanruang.pesan(jsonb_build_object('mode', 'periodik', 'tanggal_awal', pg_temp.senin(14), 'tanggal_akhir', pg_temp.senin(20),
  'ruang', 'III.4', 'mulai', '09:30', 'selesai', '10:30', 'acara', 'Pelatihan', 'pic', 'Bambang', 'kirim_email', false)) ->> 'jumlah')::int = 7,
  'periodik 7 hari (termasuk Sabtu/Minggu) boleh');
select pg_temp.gagal(format($$select pesanruang.pesan('{"mode":"berulang","tanggal_awal":"%s","tanggal_akhir":"%s","hari_ulang":[],"ruang":"III.5","mulai":"09:00","selesai":"10:00","acara":"x","pic":"y"}')$$, pg_temp.h(3), pg_temp.h(20)),
  'minimal satu hari', 'berulang tanpa hari ditolak');
select pg_temp.gagal(format($$select pesanruang.pesan('{"mode":"periodik","tanggal_awal":"%s","tanggal_akhir":"%s","ruang":"III.5","mulai":"09:00","selesai":"10:00","acara":"x","pic":"y"}')$$, pg_temp.h(3), pg_temp.h(800)),
  'terlalu panjang', 'rentang seri > 366 hari ditolak');

-- 6. ubah & hapus (pemilik vs orang lain vs admin) -------------------------------------------------------------------
select pg_temp.sebagai(:D2);
select pg_temp.gagal(format($$select pesanruang.ubah(%s, '{"acara":"diambil alih"}', null)$$, pg_temp.ambil('id1')),
  'milik sendiri', 'dosen lain tidak bisa mengubah');
select pg_temp.gagal(format($$select pesanruang.hapus(%s)$$, pg_temp.ambil('id1')), 'milik sendiri', 'dosen lain tidak bisa menghapus');
select pg_temp.sebagai(:D1);
select pg_temp.cek((pesanruang.rincian(pg_temp.ambil('id1')::bigint) ->> 'ubah')::boolean
  and jsonb_array_length(pesanruang.rincian(pg_temp.ambil('id1')::bigint) -> 'cc') = 3, 'pemilik: rincian berisi CC, boleh ubah');
select pg_temp.cek((pesanruang.ubah(pg_temp.ambil('id1')::bigint, '{"acara":"Bimbingan skripsi","peserta":6}', 1) ->> 'ok')::boolean, 'pemilik mengubah acara');
select pg_temp.gagal(format($$select pesanruang.ubah(%s, '{"acara":"lagi"}', 1)$$, pg_temp.ambil('id1')), 'diubah orang lain', 'versi usang ditolak');
select pg_temp.cek(pesanruang.ubah(pg_temp.ambil('id1')::bigint, '{"mulai":"10:00","selesai":"10:30"}', 2) ->> 'alasan' = 'bentrok',
  'ubah ke jam yang terisi → bentrok');
select pg_temp.sebagai(:ADM);
select pg_temp.cek((pesanruang.ubah(pg_temp.ambil('id1')::bigint, jsonb_build_object('mulai', '08:00', 'selesai', '09:00', 'kirim_email', true), 2) ->> 'ok')::boolean,
  'admin mengubah agenda orang lain');
reset role;
select pg_temp.cek((select count(*) from pesanruang.notifikasi where pesanan_id = pg_temp.ambil('id1')::bigint and jenis = 'ubah'
  and data -> 'sebelum' ->> 'mulai' = '09:00') = 1, 'notifikasi perubahan berisi jadwal sebelumnya');
select pg_temp.cek((select diubah_oleh from pesanruang.pesanan where id = pg_temp.ambil('id1')::bigint)
  = (select id from core.orang where email = :ADM), 'diubah_oleh tercatat');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'pesanruang' and tabel = 'pesanan' and baris_id = pg_temp.ambil('id1')) >= 3,
  'audit log mencatat perubahan');
-- seri: ubah jam untuk agenda ini & berikutnya
select pg_temp.sebagai(:D1);
select pg_temp.simpan('s1b', (select x ->> 'id' from jsonb_array_elements(pesanruang.agenda(pg_temp.senin(0)::date, pg_temp.senin(20)::date)) x
  where x ->> 'seri_id' = pg_temp.ambil('s1')::jsonb ->> 'seri_id' order by x ->> 'tanggal' offset 2 limit 1));
select pg_temp.cek((pesanruang.ubah(pg_temp.ambil('s1b')::bigint, '{"mulai":"07:30","selesai":"09:00","ruang":"III.5"}', 1, 'seri') ->> 'jumlah')::int = 4,
  'ubah seri: agenda ke-3 & berikutnya (4) pindah ruang/jam');
reset role;
select pg_temp.cek((select count(*) from pesanruang.pesanan where seri_id = (pg_temp.ambil('s1')::jsonb ->> 'seri_id')::uuid and ruang_kode = 'III.4') = 2,
  'ubah seri: 2 agenda sebelumnya tetap');
select pg_temp.sebagai(:D1);
select pg_temp.cek((pesanruang.hapus(pg_temp.ambil('s1b')::bigint, 'seri', true) ->> 'jumlah')::int = 4, 'pemilik menghapus seri dari agenda ke-3');
reset role;
select pg_temp.cek((select count(*) from pesanruang.pesanan where seri_id = (pg_temp.ambil('s1')::jsonb ->> 'seri_id')::uuid) = 2
  and (select count(*) from pesanruang.notifikasi where jenis = 'batal') = 1, 'sisa seri 2 + notifikasi pembatalan');
-- admin pesan atas nama dosen → dosen itu pemiliknya
select pg_temp.sebagai(:ADM);
select pg_temp.simpan('r5', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(5), 'ruang', 'RS.1', 'mulai', '13:00', 'selesai', '15:00',
  'acara', 'Sidang (dipesankan admin)', 'pic', 'Bambang', 'pemilik_email', :D2))::text);
reset role;
select pg_temp.cek((select email_pemilik from pesanruang.pesanan where id = (pg_temp.ambil('r5')::jsonb -> 'ids' ->> 0)::bigint) = :D2
  and (select :ADM = any (cc) from pesanruang.notifikasi where pesanan_id = (pg_temp.ambil('r5')::jsonb -> 'ids' ->> 0)::bigint),
  'admin memesankan: pemilik = dosen, admin ikut di-CC');
select pg_temp.sebagai(:D2);
select pg_temp.cek((pesanruang.ubah((pg_temp.ambil('r5')::jsonb -> 'ids' ->> 0)::bigint, '{"pic":"Bambang K"}', 1) ->> 'ok')::boolean,
  'dosen yang dipesankan bisa mengubah pesanannya');
-- non-admin mengirim pemilik_email: diabaikan, pemilik tetap dirinya
select pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(6), 'ruang', 'RS.1', 'mulai', '07:00', 'selesai', '08:00', 'acara', 'x', 'pic', 'y',
  'pemilik_email', :D1, 'kirim_email', false));
reset role;
select pg_temp.cek((select email_pemilik from pesanruang.pesanan where acara = 'x' and tanggal = pg_temp.h(6)::date) = :D2, 'non-admin: pemilik_email diabaikan');
-- data impor: email luar (tidak terdaftar) hanya admin; bentrok lama dibereskan admin
reset role;
select pg_temp.simpan('luar', (select id::text from pesanruang.pesanan where kode_lama = 'DTGD-1754000000300'));
select pg_temp.simpan('imp1', (select id::text from pesanruang.pesanan where kode_lama = 'DTGD-1754000000001'));
select pg_temp.simpan('imp2', (select id::text from pesanruang.pesanan where kode_lama = 'DTGD-1754000000002'));
select pg_temp.sebagai(:D1);
select pg_temp.gagal(format($$select pesanruang.hapus(%s)$$, pg_temp.ambil('luar')),
  'milik sendiri', 'impor milik orang luar: dosen tidak bisa menghapus');
select pg_temp.sebagai(:SU);
select pg_temp.cek((pesanruang.rincian(pg_temp.ambil('imp1')::bigint) -> 'pemilik' ->> 'email') = :SU,
  'impor: pemilik dicocokkan ke core.orang');
select pg_temp.cek(jsonb_array_length(pesanruang.admin_data() -> 'bentrok_lama') = 0, 'bentrok lama > 30 hari lalu tidak ditampilkan');
select pg_temp.cek((pesanruang.ubah(pg_temp.ambil('imp2')::bigint, '{"mulai":"11:00","selesai":"12:00"}', 1) ->> 'ok')::boolean,
  'admin merapikan bentrok lama');
reset role;
select pg_temp.cek(not (select bentrok_lama from pesanruang.pesanan where kode_lama = 'DTGD-1754000000002'), 'tanda bentrok_lama hilang setelah dirapikan');

-- 7. admin: ruang & pengaturan --------------------------------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.gagal($$select pesanruang.admin_data()$$, 'Hanya admin', 'dosen: admin_data ditolak');
select pg_temp.gagal($$select pesanruang.simpan_ruang('{"kode":"R. Baru","nama":"R. Baru"}')$$, 'Hanya admin', 'dosen: simpan_ruang ditolak');
select pg_temp.sebagai(:ADM);
select pg_temp.cek((pesanruang.simpan_ruang('{"kode":"R. Seminar Baru","nama":"R. Seminar Baru","kapasitas":"30","kelompok":"sidang","urutan":"20"}') ->> 'baru')::boolean,
  'admin menambah ruang');
select pg_temp.gagal($$select pesanruang.simpan_ruang('{"kode":"Lainnya","nama":"Lainnya","kelompok":"lainnya","urutan":"99","cek_bentrok":true}')$$,
  'tumpang-tindih', 'mengaktifkan cek bentrok saat ada tumpang-tindih ditolak dengan pesan jelas');
select pesanruang.simpan_pengaturan('{"kontak_admin":"Pak Dwi Sapto (ext. 123)","durasi_panjang_jam":"4"}');
select pg_temp.cek(pesanruang.referensi() -> 'pengaturan' ->> 'kontak_admin' = 'Pak Dwi Sapto (ext. 123)', 'admin mengubah pengaturan');
select pg_temp.gagal($$select pesanruang.simpan_pengaturan('{"jam_buka":"21:00"}')$$, 'tidak valid', 'jam buka > jam tutup ditolak');
select pg_temp.sebagai(:D1);
select pg_temp.gagal(format($$select pesanruang.pesan('{"tanggal":"%s","ruang":"III.6","mulai":"08:00","selesai":"12:00","acara":"x","pic":"y"}')$$, pg_temp.h(1)),
  '4 jam atau lebih', 'aturan durasi panjang mengikuti pengaturan (4 jam)');
select pg_temp.sebagai(:ADM);
select pesanruang.simpan_pengaturan('{"durasi_panjang_jam":"5"}');
select pg_temp.gagal($$select pesanruang.buat_token_gas()$$, 'Hanya superadmin', 'admin: token GAS hanya superadmin');

-- 8. gerbang GAS ---------------------------------------------------------------------------------------------------
select pg_temp.sebagai(:SU);
select pg_temp.simpan('tok', pesanruang.buat_token_gas());
select pg_temp.anon();
select pg_temp.simpan('a1', gerbang.pesanruang_ambil(pg_temp.ambil('tok'), 5, 30, 'uji')::text);
select pg_temp.cek((pg_temp.ambil('a1')::jsonb ->> 'ada')::boolean
  and (select sum(1 + jsonb_array_length(x -> 'cc')) from jsonb_array_elements(pg_temp.ambil('a1')::jsonb -> 'notifikasi') x) <= 5,
  'ambil: klaim sesuai kuota penerima (≤ 5)');
select pg_temp.cek(pg_temp.ambil('a1')::jsonb -> 'notifikasi' -> 0 -> 'data' ->> 'acara' is not null, 'ambil: data email tersedia');
select pg_temp.cek((gerbang.pesanruang_lapor(pg_temp.ambil('tok'), (select jsonb_agg(jsonb_build_object('id', x -> 'id', 'ok', true))
  from jsonb_array_elements(pg_temp.ambil('a1')::jsonb -> 'notifikasi') x), 90) ->> 'terkirim')::int
  = jsonb_array_length(pg_temp.ambil('a1')::jsonb -> 'notifikasi'), 'lapor: terkirim');
select pg_temp.simpan('a2', gerbang.pesanruang_ambil(pg_temp.ambil('tok'), 1000, 30)::text);
select pg_temp.cek((gerbang.pesanruang_lapor(pg_temp.ambil('tok'), (select jsonb_agg(jsonb_build_object('id', x -> 'id', 'ok', false, 'galat', 'Invalid email'))
  from jsonb_array_elements(pg_temp.ambil('a2')::jsonb -> 'notifikasi') x)) ->> 'gagal')::int >= 1, 'lapor: gagal → kembali ke antrean');
reset role;
select pg_temp.cek((select count(*) from pesanruang.notifikasi where status = 'antre' and galat = 'Invalid email') >= 1, 'gagal pertama dicoba ulang');
select pg_temp.sebagai(:ADM);
select pg_temp.cek((pesanruang.admin_data() -> 'gas' ->> 'kuota_sisa')::int = 1000 and pesanruang.admin_data() -> 'gas' ->> 'versi' = 'uji'
  and (pesanruang.admin_data() -> 'notifikasi' -> 'hitung' ->> 'terkirim')::int >= 1, 'admin: status GAS & antrean terlihat');

-- 9. agenda flags ----------------------------------------------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.cek((select bool_and((x ->> 'saya')::boolean = (x ->> 'ubah')::boolean) from jsonb_array_elements(pesanruang.agenda(pg_temp.h(0)::date, pg_temp.h(7)::date)) x)
  and (select count(*) filter (where (x ->> 'saya')::boolean) from jsonb_array_elements(pesanruang.agenda(pg_temp.h(0)::date, pg_temp.h(7)::date)) x) >= 2,
  'dosen: tanda saya/ubah hanya pada pesanan sendiri');
select pg_temp.sebagai(:ADM);
select pg_temp.cek((select bool_and((x ->> 'ubah')::boolean) from jsonb_array_elements(pesanruang.agenda(pg_temp.h(0)::date, pg_temp.h(7)::date)) x),
  'admin: semua agenda bisa diubah');
reset role;
select 'SEMUA UJI PESAN RUANG LULUS';
