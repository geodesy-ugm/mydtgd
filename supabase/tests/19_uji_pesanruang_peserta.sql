-- (helper sama dengan 14) Uji PESERTA/UNDANGAN Pesan Ruang (migrasi 20261126000300) — jalankan setelah 14 pada DB db_pesanruang.sh.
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
delete from pesanruang.pesanan where acara like 'UJI-PST%';
-- 1. dosen D1 memesan rapat hari ini (19:00) lalu men-tag seluruh dosen ---------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.simpan('p1', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(0), 'ruang', 'R. Bersama', 'mulai', '19:00', 'selesai', '19:55',
  'acara', 'UJI-PST Rapat Departemen', 'pic', 'Kadep', 'kirim_email', false)) -> 'ids' ->> 0);
select pg_temp.cek((pesanruang.atur_peserta(pg_temp.ambil('p1')::bigint, '[{"jenis":"dosen"}]') ->> 'jumlah_tag')::int = 1, 'pemesan men-tag Seluruh Dosen');
select pg_temp.sebagai(:D2);
select pg_temp.cek((select (x ->> 'diundang')::boolean from jsonb_array_elements(pesanruang.agenda(pg_temp.h(0)::date, pg_temp.h(0)::date)) x
  where x ->> 'id' = pg_temp.ambil('p1')), 'dosen lain: agenda bertanda diundang');
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('p1')::bigint) ->> 'peran' = 'undangan', 'rincian: peran = undangan');
select pg_temp.cek((core.ringkasan_saya() -> 'agenda' ->> 'agenda_undangan')::int >= 1
  and exists (select 1 from jsonb_array_elements(core.ringkasan_saya() -> 'agenda' -> 'daftar') d where d ->> 'acara' = 'UJI-PST Rapat Departemen' and d ->> 'peran' = 'undangan'),
  'Pengingat portal dosen lain: rapat muncul sebagai undangan');
select pg_temp.gagal(format($$select pesanruang.atur_peserta(%s, '[]')$$, pg_temp.ambil('p1')), 'milik sendiri', 'dosen lain tidak bisa mengatur peserta');
select pg_temp.sebagai(:TDK3);
select pg_temp.cek(not coalesce((select (x ->> 'diundang')::boolean from jsonb_array_elements(pesanruang.agenda(pg_temp.h(0)::date, pg_temp.h(0)::date)) x
  where x ->> 'id' = pg_temp.ambil('p1')), false)
  and not exists (select 1 from jsonb_array_elements(core.ringkasan_saya() -> 'agenda' -> 'daftar') d where d ->> 'acara' = 'UJI-PST Rapat Departemen'),
  'tendik: tidak terlibat pada tag Seluruh Dosen');
select pg_temp.sebagai(:D1);
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('p1')::bigint) ->> 'peran' = 'pemesan'
  and (core.ringkasan_saya() -> 'agenda' ->> 'agenda_undangan')::int = 0, 'pemesan: peran pemesan, bukan undangan');

-- 2. tendik, lab, perorangan ------------------------------------------------------------------------------------
select pesanruang.atur_peserta(pg_temp.ambil('p1')::bigint, jsonb_build_array(jsonb_build_object('jenis','tendik'),
  jsonb_build_object('jenis','lab','nilai','Teknik Fotogrametri dan Penginderaan Jauh'), jsonb_build_object('jenis','orang','nilai', :SU),
  jsonb_build_object('jenis','orang','nilai', :SU)));
reset role;
select pg_temp.cek((select count(*) from pesanruang.peserta where pesanan_id = pg_temp.ambil('p1')::bigint) = 3, 'atur ulang: tag lama diganti, duplikat dibuang (3 tag)');
select pg_temp.sebagai(:TDK3);
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('p1')::bigint) ->> 'peran' = 'undangan', 'tag Seluruh Tendik → tendik terlibat');
select pg_temp.sebagai(:LAB);
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('p1')::bigint) ->> 'peran' = 'undangan', 'tag Lab → dosen lab itu terlibat');
select pg_temp.sebagai(:D2);
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('p1')::bigint) ->> 'peran' is null, 'dosen lab lain tidak terlibat lagi');
select pg_temp.sebagai(:SU);
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('p1')::bigint) ->> 'peran' = 'undangan', 'tag perorangan → orang itu terlibat');
select pg_temp.cek(jsonb_array_length(pesanruang.rincian(pg_temp.ambil('p1')::bigint) -> 'peserta') = 3
  and pesanruang.rincian(pg_temp.ambil('p1')::bigint)::text ~ 'Seluruh Tendik' and pesanruang.rincian(pg_temp.ambil('p1')::bigint)::text ~ 'Dosen Lab. Teknik Fotogrametri',
  'rincian (pengguna): label peserta lengkap');
select pg_temp.anon();
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('p1')::bigint)::text !~ 'calvin' and pesanruang.rincian(pg_temp.ambil('p1')::bigint)::text ~ '1 orang lainnya'
  and pesanruang.rincian(pg_temp.ambil('p1')::bigint) ->> 'peran' is null, 'anon/TV: hanya label kelompok + jumlah perorangan, tanpa nama');
select pg_temp.cek(pesanruang.agenda(pg_temp.h(0)::date, pg_temp.h(0)::date)::text !~ '"diundang": true', 'anon: tidak ada tanda diundang');

-- 3. validasi & hak -------------------------------------------------------------------------------------------
select pg_temp.sebagai(:D1);
select pg_temp.gagal(format($$select pesanruang.atur_peserta(%s, '[{"jenis":"lab","nilai":"Lab Fiktif"}]')$$, pg_temp.ambil('p1')), 'tidak dikenal', 'lab tidak dikenal ditolak');
select pg_temp.gagal(format($$select pesanruang.atur_peserta(%s, '[{"jenis":"orang","nilai":"orang.luar@gmail.com"}]')$$, pg_temp.ambil('p1')), 'tidak ada di daftar', 'perorangan di luar dosen/tendik ditolak');
select pg_temp.gagal(format($$select pesanruang.atur_peserta(%s, '[{"jenis":"mahasiswa"}]')$$, pg_temp.ambil('p1')), 'tidak dikenal', 'jenis tag tidak dikenal ditolak');
select pg_temp.sebagai(:ADM);
select pg_temp.cek((pesanruang.atur_peserta(pg_temp.ambil('p1')::bigint, '[{"jenis":"dosen"},{"jenis":"tendik"}]') ->> 'ok')::boolean, 'admin mengatur peserta agenda orang lain');
select pg_temp.simpan('lalu', pesanruang.pesan(jsonb_build_object('tanggal', pg_temp.h(-2), 'ruang', 'R. Bersama', 'mulai', '19:00', 'selesai', '19:30',
  'acara', 'UJI-PST rapat lalu', 'pic', 'x', 'pemilik_email', :D1, 'kirim_email', false)) -> 'ids' ->> 0);
select pg_temp.sebagai(:D1);
select pg_temp.gagal(format($$select pesanruang.atur_peserta(%s, '[{"jenis":"dosen"}]')$$, pg_temp.ambil('lalu')), 'sudah lewat', 'non-admin: agenda lampau ditolak');

-- 4. seri & email undangan (opsional) --------------------------------------------------------------------------
select pg_temp.simpan('s', pesanruang.pesan(jsonb_build_object('mode', 'berulang', 'tanggal_awal', pg_temp.senin(28), 'tanggal_akhir', pg_temp.senin(49),
  'hari_ulang', '[2]'::jsonb, 'ruang', 'R. Pengurus', 'mulai', '13:00', 'selesai', '14:00', 'acara', 'UJI-PST Rapat Prodi rutin', 'pic', 'Kaprodi',
  'cc_individu', jsonb_build_array(:D2), 'kirim_email', false))::text);
reset role;
select pg_temp.simpan('s2', (select id::text from pesanruang.pesanan where seri_id = (pg_temp.ambil('s')::jsonb ->> 'seri_id')::uuid order by tanggal offset 1 limit 1));
select pg_temp.sebagai(:D1);
select pg_temp.cek((pesanruang.atur_peserta(pg_temp.ambil('s2')::bigint, '[{"jenis":"lab","nilai":"Survei Hidrografi"}]', 'seri', true) ->> 'jumlah_agenda')::int = 2,
  'seri: tag pertemuan ke-2 & berikutnya (2 agenda)');
reset role;
select pg_temp.cek((select count(distinct pesanan_id) from pesanruang.peserta t join pesanruang.pesanan p on p.id = t.pesanan_id
  where p.seri_id = (pg_temp.ambil('s')::jsonb ->> 'seri_id')::uuid) = 2, 'seri: pertemuan pertama tidak ikut di-tag');
select pg_temp.cek((select count(*) from pesanruang.notifikasi n where n.jenis = 'undangan' and n.seri_id = (pg_temp.ambil('s')::jsonb ->> 'seri_id')::uuid
  and n.kepada = :D1 and not (:D1 = any (n.cc)) and not (:D2 = any (n.cc)) and :LAB <> all (n.cc) and 'lheliani@ugm.ac.id' = any (n.cc)) = 1,
  'email undangan opsional: ke dosen lab, tanpa pemesan & yang sudah di-CC');
select pg_temp.sebagai(:D1);
select pesanruang.atur_peserta(pg_temp.ambil('s2')::bigint, '[{"jenis":"lab","nilai":"Survei Hidrografi"}]', 'seri', true);
reset role;
select pg_temp.cek((select count(*) from pesanruang.notifikasi n where n.jenis = 'undangan' and n.seri_id = (pg_temp.ambil('s')::jsonb ->> 'seri_id')::uuid) = 1,
  'tanpa tag baru → tidak ada email undangan ulang');
select pg_temp.cek((select count(*) from pesanruang.notifikasi where jenis = 'undangan') = 1, 'tanpa pilihan email → tidak ada email');
select pg_temp.sebagai(:D2);
select pg_temp.cek(pesanruang.rincian(pg_temp.ambil('s2')::bigint) ->> 'peran' = 'undangan', 'orang di CC tetap terlibat (perilaku lama)');
select pg_temp.sebagai(:D1);
select pesanruang.hapus(pg_temp.ambil('s2')::bigint, 'seri');
reset role;
select pg_temp.cek(not exists (select 1 from pesanruang.peserta t where not exists (select 1 from pesanruang.pesanan p where p.id = t.pesanan_id)),
  'hapus agenda → tag ikut terhapus');
select 'SEMUA UJI PESERTA PESAN RUANG LULUS';
