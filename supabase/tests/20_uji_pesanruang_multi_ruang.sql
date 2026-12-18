-- (helper sama dengan 14) Uji PESAN BANYAK RUANG + PERIODIK HARI KERJA (migrasi 20261206000200) — jalankan setelah 14 & 19 pada DB db_pesanruang.sh.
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
create temp table if not exists v (k text primary key, t text);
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


\set LAB '''harintaka@ugm.ac.id'''
\set TDK3 '''sigitm@ugm.ac.id'''

reset role;
delete from pesanruang.pesanan where acara like 'UJI-MR%';
delete from pesanruang.notifikasi where data ->> 'acara' like 'UJI-MR%';

-- 0. helper ringkas ruang -----------------------------------------------------------------------------------
select pg_temp.cek(private.pr_ringkas_ruang('{III.1,III.2,III.3,III.4,III.5,III.6,III.7}') = 'III.1–III.7', 'ringkas: III.1–III.7');
select pg_temp.cek(private.pr_ringkas_ruang('{III.1,III.2}') = 'III.1, III.2', 'ringkas: dua ruang ditulis lengkap');
select pg_temp.cek(private.pr_ringkas_ruang('{RS.1,RS.2,RS.3,III.5,Lainnya}') = 'RS.1–RS.3, III.5, Lainnya', 'ringkas: campuran');
select pg_temp.cek(private.pr_ringkas_ruang('{1.1,III.1,III.3}') = '1.1, III.1, III.3', 'ringkas: tidak berurutan tidak diringkas');

-- 1. dosen memesan UAS periodik hari kerja di 7 ruang, Rabu libur ---------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.simpan('uas', pesanruang.pesan(jsonb_build_object('mode', 'periodik', 'tanggal_awal', pg_temp.senin(140), 'tanggal_akhir', pg_temp.senin(146),
  'hari_kerja', true, 'lewati_tanggal', jsonb_build_array(pg_temp.senin(142), '2099-01-01'),
  'ruang_list', '["III.7","III.1","III.2","III.3","III.4","III.5","III.6","III.1"]'::jsonb, 'mulai', '08:00', 'selesai', '12:00',
  'acara', 'UJI-MR Ujian Akhir Semester (UAS)', 'pic', 'Akademik', 'kirim_email', true))::text);
select pg_temp.cek((pg_temp.ambil('uas')::jsonb ->> 'ok')::boolean, 'pesan 7 ruang sekaligus berhasil');
select pg_temp.cek((pg_temp.ambil('uas')::jsonb ->> 'jumlah')::int = 28, '7 ruang × 4 hari = 28 agenda (Sabtu, Minggu, Rabu libur dilewati)');
select pg_temp.cek((pg_temp.ambil('uas')::jsonb ->> 'jumlah_ruang')::int = 7 and (pg_temp.ambil('uas')::jsonb ->> 'jumlah_tanggal')::int = 4, 'jumlah_ruang 7, jumlah_tanggal 4');
select pg_temp.cek(pg_temp.ambil('uas')::jsonb -> 'dilewati' = jsonb_build_array(pg_temp.senin(142), pg_temp.senin(145), pg_temp.senin(146)), 'dilewati: Rabu (libur), Sabtu, Minggu');
select pg_temp.cek(pg_temp.ambil('uas')::jsonb ->> 'grup_id' is not null, 'grup_id terbentuk');
select pg_temp.cek((select count(*) from jsonb_array_elements(pesanruang.agenda(pg_temp.senin(140)::date, pg_temp.senin(146)::date)) x
  where x ->> 'grup_id' = pg_temp.ambil('uas')::jsonb ->> 'grup_id') = 28, 'agenda(): 28 baris dengan grup_id sama');
select pg_temp.cek(not exists (select 1 from jsonb_array_elements(pesanruang.agenda(pg_temp.senin(145)::date, pg_temp.senin(146)::date)) x
  where x ->> 'acara' like 'UJI-MR%'), 'tidak ada agenda di Sabtu/Minggu');
reset role;
select pg_temp.cek((select count(distinct seri_id) from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid) = 7, '7 seri (satu per ruang)');
select pg_temp.cek((select bool_and(s.hari_ulang = '{1,2,3,4,5}' and s.mode = 'periodik') from pesanruang.seri s
  where s.id in (select seri_id from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid)), 'seri periodik hari kerja (hari_ulang 1–5)');
select pg_temp.cek((select count(*) from pesanruang.notifikasi n where n.data ->> 'acara' like 'UJI-MR Ujian%') = 1, 'satu email konfirmasi untuk seluruh grup');
select pg_temp.cek((select n.data ->> 'ruang_teks' = 'III.1–III.7' and (n.data ->> 'jumlah')::int = 4 and (n.data ->> 'jumlah_ruang')::int = 7
  and jsonb_array_length(n.data -> 'dilewati') = 3 from pesanruang.notifikasi n where n.data ->> 'acara' like 'UJI-MR Ujian%'), 'email: ruang III.1–III.7, 4 hari, 3 tanggal dilewati');
select pg_temp.simpan('selasa_iii3', (select id::text from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid
  and ruang_kode = 'III.3' and tanggal = pg_temp.senin(141)::date));
select pg_temp.simpan('kamis_iii5', (select id::text from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid
  and ruang_kode = 'III.5' and tanggal = pg_temp.senin(143)::date));
select pg_temp.simpan('senin_iii1', (select id::text from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid
  and ruang_kode = 'III.1' and tanggal = pg_temp.senin(140)::date));

-- 2. rincian grup -----------------------------------------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('selasa_iii3')::bigint) -> 'grup' ->> 'ruang_teks' = 'III.1–III.7', 'rincian: grup ruang_teks');
select pg_temp.cek((pesanruang.rincian(pg_temp.ambil('selasa_iii3')::bigint) -> 'grup' ->> 'berikutnya')::int = 21
  and (pesanruang.rincian(pg_temp.ambil('selasa_iii3')::bigint) -> 'grup' ->> 'tanggal_berikutnya')::int = 3, 'rincian: 21 agenda / 3 tanggal berikutnya dari Selasa');
select pg_temp.cek(jsonb_array_length(pesanruang.rincian(pg_temp.ambil('selasa_iii3')::bigint) -> 'grup' -> 'ruang') = 7, 'rincian: daftar 7 ruang');

-- 3. bentrok atomik: satu ruang bentrok → tidak ada yang disimpan --------------------------------------------------
select pg_temp.sebagai(:D2);
select pg_temp.simpan('b', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.senin(141), 'ruang_list', '["R. Bersama","III.4"]'::jsonb,
  'mulai', '09:00', 'selesai', '10:00', 'acara', 'UJI-MR Bentrok', 'pic', 'X', 'kirim_email', false))::text);
select pg_temp.cek(not (pg_temp.ambil('b')::jsonb ->> 'ok')::boolean and pg_temp.ambil('b')::jsonb ->> 'alasan' = 'bentrok', 'bentrok di III.4 dilaporkan');
select pg_temp.cek((select bool_and(x ->> 'ruang' = 'III.4') from jsonb_array_elements(pg_temp.ambil('b')::jsonb -> 'bentrok') x), 'daftar bentrok menyebut III.4');
select pg_temp.cek(not exists (select 1 from jsonb_array_elements(pesanruang.agenda(pg_temp.senin(141)::date, pg_temp.senin(141)::date)) x
  where x ->> 'acara' = 'UJI-MR Bentrok'), 'R. Bersama TIDAK ikut tersimpan (atomik)');
select pg_temp.gagal($$select pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.senin(150), 'ruang_list', '["III.1","Tidak Ada"]'::jsonb,
  'mulai', '09:00', 'selesai', '10:00', 'acara', 'UJI-MR', 'pic', 'X'))$$, 'Tidak Ada tidak tersedia', 'ruang tak dikenal ditolak');
select pg_temp.gagal($$select pesanruang.pesan(jsonb_build_object('mode', 'periodik', 'tanggal_awal', pg_temp.senin(145), 'tanggal_akhir', pg_temp.senin(146),
  'hari_kerja', true, 'ruang', 'III.1', 'mulai', '09:00', 'selesai', '10:00', 'acara', 'UJI-MR', 'pic', 'X'))$$, 'akhir pekan', 'periodik Sabtu–Minggu saja + hari kerja → ditolak');
select pg_temp.gagal($$select pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.senin(150), 'ruang_list', '["III.7","III.4"]'::jsonb, 'peserta', 50,
  'mulai', '09:00', 'selesai', '10:00', 'acara', 'UJI-MR', 'pic', 'X'))$$, 'Kapasitas ruangan.*per ruang', 'kapasitas tiap ruang diperiksa (non-admin)');

-- 4. satu ruang (cara lama) tetap jalan, tanpa grup ------------------------------------------------------------------
select pg_temp.simpan('s1', pesanruang.pesan(jsonb_build_object('mode', 'periodik', 'tanggal_awal', pg_temp.senin(147), 'tanggal_akhir', pg_temp.senin(153),
  'ruang', 'R. Bersama', 'mulai', '09:00', 'selesai', '10:00', 'acara', 'UJI-MR Satu Ruang', 'pic', 'X', 'kirim_email', false))::text);
select pg_temp.cek((pg_temp.ambil('s1')::jsonb ->> 'jumlah')::int = 7 and pg_temp.ambil('s1')::jsonb -> 'grup_id' = 'null'::jsonb,
  'periodik tanpa hari_kerja: 7 hari termasuk akhir pekan, tanpa grup (perilaku lama)');

-- 5. hak akses: dosen lain tidak boleh ubah/hapus grup -------------------------------------------------------------
select pg_temp.gagal(format($$select pesanruang.hapus(%s, 'grup')$$, pg_temp.ambil('selasa_iii3')), 'milik sendiri', 'dosen lain tidak bisa hapus grup');

-- 6. peserta & ubah sekaligus satu grup ------------------------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.cek((pesanruang.atur_peserta(pg_temp.ambil('senin_iii1')::bigint, '[{"jenis":"dosen"}]', 'grup') ->> 'jumlah_agenda')::int = 28, 'atur_peserta lingkup grup: 28 agenda');
select pg_temp.gagal(format($$select pesanruang.ubah(%s, '{"ruang":"RS.1"}', null, 'grup')$$, pg_temp.ambil('selasa_iii3')), 'tidak dapat diganti sekaligus', 'grup: ganti ruangan ditolak');
select pg_temp.cek((pesanruang.ubah(pg_temp.ambil('selasa_iii3')::bigint, '{"ruang":"III.3","mulai":"07:30","selesai":"11:30","acara":"UJI-MR UAS Gasal"}', null, 'grup') ->> 'jumlah')::int = 21,
  'ubah grup dari Selasa: 21 agenda (7 ruang × Selasa, Kamis, Jumat)');
reset role;
select pg_temp.cek((select count(*) from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid and mulai = '07:30' and acara = 'UJI-MR UAS Gasal') = 21
  and (select count(*) from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid and mulai = '08:00' and tanggal = pg_temp.senin(140)::date) = 7,
  'Senin tetap 08:00, Selasa dst. 07:30; ruang tiap baris tidak berubah');
select pg_temp.cek((select count(distinct ruang_kode) from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid) = 7, 'tetap 7 ruang');

-- 7. ubah satu baris dalam grup: pindah tanggal → keluar dari grup & seri ----------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.cek(not (pesanruang.ubah(pg_temp.ambil('kamis_iii5')::bigint, jsonb_build_object('tanggal', pg_temp.senin(144)), null, 'satu') ->> 'ok')::boolean,
  'pindah Kamis III.5 ke Jumat → bentrok dengan grup sendiri');
select pg_temp.cek((pesanruang.ubah(pg_temp.ambil('kamis_iii5')::bigint, jsonb_build_object('tanggal', pg_temp.senin(142)), null, 'satu') ->> 'ok')::boolean,
  'pindah Kamis III.5 ke Rabu (kosong) berhasil');
reset role;
select pg_temp.cek((select grup_id is null and seri_id is null from pesanruang.pesanan where id = pg_temp.ambil('kamis_iii5')::bigint), 'baris yang dipindah tanggal keluar dari grup & seri');

-- 8. ringkasan portal: agenda sama di beberapa ruang = satu agenda ---------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.cek((pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(0), 'ruang_list', '["III.2","III.1"]'::jsonb, 'mulai', '18:00', 'selesai', '18:55',
  'acara', 'UJI-MR Ujian Susulan', 'pic', 'X', 'kirim_email', false)) ->> 'jumlah')::int = 2, 'pesan 2 ruang hari ini');
select pg_temp.cek((select count(*) from jsonb_array_elements(core.ringkasan_saya() -> 'agenda' -> 'daftar') x where x ->> 'acara' = 'UJI-MR Ujian Susulan') = 1,
  'pengingat: muncul SATU kali');
select pg_temp.cek((select x ->> 'ruang' = 'III.1, III.2' and (x ->> 'jumlah_ruang')::int = 2 from jsonb_array_elements(core.ringkasan_saya() -> 'agenda' -> 'daftar') x
  where x ->> 'acara' = 'UJI-MR Ujian Susulan'), 'pengingat: ruang "III.1, III.2"');

-- 9. hapus grup ------------------------------------------------------------------------------------------------------
select pg_temp.cek((pesanruang.hapus(pg_temp.ambil('selasa_iii3')::bigint, 'grup', true) ->> 'jumlah')::int = 20,
  'hapus grup dari Selasa: 20 agenda (21 − 1 yang sudah keluar grup)');
reset role;
select pg_temp.cek((select count(*) from pesanruang.notifikasi n where n.jenis = 'batal' and n.data ->> 'acara' like 'UJI-MR UAS%' and n.data ->> 'ruang_teks' = 'III.1–III.7') = 1,
  'email pembatalan menyebut III.1–III.7');
select pg_temp.cek((select count(*) from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid) = 7, 'tersisa 7 agenda hari Senin');
select pg_temp.sebagai(:D1);
select pg_temp.cek((pesanruang.hapus(pg_temp.ambil('senin_iii1')::bigint, 'grup') ->> 'jumlah')::int = 7, 'hapus grup dari Senin: 7 agenda');
reset role;
select pg_temp.cek(not exists (select 1 from pesanruang.seri s where s.id in (select (x)::uuid from unnest(array[]::text[]) x))
  and (select count(*) from pesanruang.pesanan where grup_id = (pg_temp.ambil('uas')::jsonb ->> 'grup_id')::uuid) = 0, 'grup kosong');
select pg_temp.cek(not exists (select 1 from pesanruang.seri s where s.mode = 'periodik' and s.hari_ulang = '{1,2,3,4,5}'
  and not exists (select 1 from pesanruang.pesanan q where q.seri_id = s.id)), 'seri kosong ikut terhapus');

reset role;
delete from pesanruang.pesanan where acara like 'UJI-MR%';
select 'SEMUA UJI PESAN BANYAK RUANG LULUS';
