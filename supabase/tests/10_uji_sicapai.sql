-- Uji RLS & RPC SICAPAI (DB uji tests/db_sicapai.sh: semua migrasi + impor 001100 + orang uji).
-- Orang uji: calvin (superadmin), fadilasobasita (tendik, admin SICAPAI), sigitm / helmy / afiat (tendik, PIC),
-- andris (tendik, bukan PIC), herisutanta (dosen biasa), mhs.satu (mahasiswa), thl.satu (THL), tamu.luar (tamu).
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
create or replace function pg_temp.ind(p text, n text) returns uuid language sql as $$
  select id from sicapai.indikator where periode = p and no = n $$;

-- 0. data impor & rumus
select pg_temp.cek((select akses_dasar from core.aplikasi where id = 'sicapai') = array['dosen','tendik'], 'akses dasar sicapai = dosen + tendik');
select pg_temp.cek((select count(*) from sicapai.indikator where periode = 'master') = 37
  and (select count(*) from sicapai.indikator where periode = '2025') = 37
  and (select count(*) from sicapai.indikator where periode = '2026') = 42, 'impor: Master 37, 2025 37, 2026 42 indikator');
select pg_temp.cek((select terkunci from sicapai.periode where id = '2025') and not (select terkunci from sicapai.periode where id = '2026'), '2025 terkunci, 2026 terbuka');
select pg_temp.cek((select count(*) from sicapai.indikator where periode = '2025' and tercapai) = 28
  and (select count(*) from sicapai.indikator where periode = '2026' and tercapai) = 31, 'tercapai 2025 = 28, 2026 = 31 (sama dengan sheet)');
select pg_temp.cek((select capaian from sicapai.indikator where periode = '2025' and no = '16') = 1433
  and (select cara_hitung from sicapai.indikator where periode = '2025' and no = '16') = 'maks', '2025 no 16 sitasi: MAX = 1433');
select pg_temp.cek((select capaian from sicapai.indikator where periode = '2026' and no = '1c') = 5004933546
  and (select satuan from sicapai.indikator where periode = '2026' and no = '1c') = 'rupiah', '2026 1c creative funding: Rp5.004.933.546');
select pg_temp.cek((select satuan from sicapai.indikator where periode = '2026' and no = '1b') = 'jumlah', '2026 1b bukan Rupiah');
select pg_temp.cek((select persen = 1 and tercapai from sicapai.indikator where periode = '2026' and no = '2b'), '2026 2b target 0 → 100 % tercapai');
select pg_temp.cek((select not tercapai and round(persen, 4) = 0.9968 from sicapai.indikator where periode = '2025' and no = '6b'), '2025 6b 99,68 % tidak tercapai (tanpa pembulatan)');
select pg_temp.cek((select count(*) from sicapai.pic p join sicapai.indikator i on i.id = p.indikator_id where i.periode = '2026') = 62, '62 penugasan PIC 2026');
select pg_temp.cek((select count(*) from sicapai.indikator where periode = 'master' and (tw1 is not null or tw2 is not null)) = 0, 'Master tanpa capaian');

-- 1. anon ditolak
reset role; set role anon;
do $$ begin
  begin perform 1 from sicapai.indikator; raise exception 'anon bisa membaca';
  exception when insufficient_privilege then raise notice 'OK  anon ditolak membaca indikator'; end;
  begin perform sicapai.saya(); raise exception 'anon bisa memanggil saya()';
  exception when insufficient_privilege then raise notice 'OK  anon ditolak memanggil RPC'; end;
end $$;

-- 2. dosen biasa: lihat semua, tidak bisa menulis
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select count(*) from sicapai.indikator) = 116, 'dosen melihat 116 baris indikator');
select pg_temp.cek((sicapai.saya() ->> 'level') = 'pengguna' and not (sicapai.saya() ->> 'admin')::boolean, 'saya(): dosen pengguna');
select pg_temp.cek((select count(*) from sicapai.daftar_pic('2026')) = 62 and (select count(*) from sicapai.daftar_pic('2026') where nama is null) = 0, 'dosen melihat nama 62 PIC 2026');
do $$ begin
  begin perform sicapai.simpan_capaian(pg_temp.ind('2026','1a'), 1, 1, 1, 1, null); raise exception 'dosen bisa mengisi';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak mengisi capaian'; end;
  begin perform sicapai.simpan_penugasan('2026', '[]'); raise exception 'dosen bisa assign';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak assign PIC'; end;
  begin perform sicapai.calon_pic(); raise exception 'dosen bisa melihat calon PIC';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak calon_pic'; end;
  begin update sicapai.indikator set tw1 = 9; raise exception 'dosen bisa update langsung';
  exception when insufficient_privilege then raise notice 'OK  update langsung ditolak'; end;
  begin insert into sicapai.pic values (pg_temp.ind('2026','1a'), private.orang_saya()); raise exception 'dosen bisa insert pic';
  exception when insufficient_privilege then raise notice 'OK  insert langsung ditolak'; end;
end $$;

-- 3. mahasiswa, tamu, THL (belum PIC): tanpa akses
select pg_temp.sebagai('mhs.satu@mail.ugm.ac.id');
select pg_temp.cek(sicapai.saya() is null and (select count(*) from sicapai.indikator) = 0, 'mahasiswa tanpa akses');
select pg_temp.sebagai('tamu.luar@gmail.com');
select pg_temp.cek(sicapai.saya() is null and (select count(*) from sicapai.daftar_pic()) = 0, 'tamu tanpa akses');
select pg_temp.sebagai('thl.satu@mail.ugm.ac.id');
select pg_temp.cek(sicapai.saya() is null, 'THL tanpa akses sebelum menjadi PIC');

-- 4. PIC sigitm: hanya indikator miliknya
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((sicapai.saya() ->> 'jumlah_pic')::int = 16, 'saya(): sigit PIC 16 indikator (2025+2026)');
select pg_temp.cek((sicapai.simpan_capaian(pg_temp.ind('2026','2a'), 1, 1, 2, null, 'https://drive.google.com/drive/folders/abc')).capaian = 2,
  'PIC mengisi 2a (maks → 2)');
select pg_temp.cek((select diisi_oleh = private.orang_saya() and persen = 2 and tercapai from sicapai.indikator where id = pg_temp.ind('2026','2a')), 'capaian/persen/status otomatis, diisi_oleh tercatat');
do $$ begin
  begin perform sicapai.simpan_capaian(pg_temp.ind('2026','1a'), 1, 1, 1, 1, null); raise exception 'PIC mengisi indikator orang lain';
  exception when insufficient_privilege then raise notice 'OK  PIC ditolak mengisi indikator bukan miliknya'; end;
  begin perform sicapai.simpan_capaian(pg_temp.ind('2025','2'), 1, 1, 1, 1, null); raise exception 'PIC mengisi tahun terkunci';
  exception when insufficient_privilege then raise notice 'OK  PIC ditolak mengisi TCK 2025 (terkunci)'; end;
  begin perform sicapai.simpan_capaian(pg_temp.ind('2026','2a'), 1, 1, 1, 1, 'javascript:alert(1)'); raise exception 'URL tak aman diterima';
  exception when raise_exception then raise notice 'OK  tautan bukti non-https ditolak'; end;
  begin perform sicapai.simpan_capaian(pg_temp.ind('2026','2a'), 1, 1, 1, 1, null, '2000-01-01'); raise exception 'versi lama diterima';
  exception when serialization_failure then raise notice 'OK  versi kedaluwarsa ditolak (konflik dua PIC)'; end;
  begin perform sicapai.simpan_capaian(pg_temp.ind('master','2'), 1, 1, 1, 1, null); raise exception 'mengisi master';
  exception when insufficient_privilege or raise_exception then raise notice 'OK  Master tidak bisa diisi'; end;
  begin perform sicapai.tandai_tidak_mungkin(pg_temp.ind('2026','2a'), true); raise exception 'PIC menandai mustahil';
  exception when insufficient_privilege then raise notice 'OK  PIC ditolak menandai tidak mungkin'; end;
end $$;
select pg_temp.cek((sicapai.simpan_capaian(pg_temp.ind('2026','2a'), 1, null, null, null, '',
  (select updated_at from sicapai.indikator where id = pg_temp.ind('2026','2a')))).bukti_url is null, 'versi cocok diterima; bukti kosong → null');

-- 5. tendik bukan PIC (andris): lihat saja
select pg_temp.sebagai('andris.tgd@ugm.ac.id');
select pg_temp.cek((sicapai.saya() ->> 'jumlah_pic')::int = 0 and (select count(*) from sicapai.indikator) = 116, 'tendik non-PIC melihat semua');
do $$ begin
  begin perform sicapai.simpan_capaian(pg_temp.ind('2026','2a'), 5, 5, 5, 5, null); raise exception 'non-PIC mengisi';
  exception when insufficient_privilege then raise notice 'OK  tendik non-PIC ditolak mengisi'; end;
end $$;

-- 6. admin SICAPAI (fadilasobasita): assign PIC, target, indikator, tahun
select pg_temp.sebagai('fadilasobasita@mail.ugm.ac.id');
select pg_temp.cek((sicapai.saya() ->> 'admin')::boolean and sicapai.saya() ->> 'level' = 'admin', 'saya(): Sita admin');
select pg_temp.cek((select count(*) from sicapai.calon_pic() where jenis = 'tendik') >= 12 and (select count(*) from sicapai.calon_pic() where jenis = 'thl') = 1, 'calon PIC: tendik + THL');
select pg_temp.cek(sicapai.simpan_penugasan('2026', jsonb_build_array(jsonb_build_object('id', pg_temp.ind('2026','2a'), 'target', 3,
  'keterangan', 'Cek ke Kaprodi', 'pic', jsonb_build_array((select id from core.orang where email = 'sigitm@ugm.ac.id'), (select id from core.orang where email = 'thl.satu@mail.ugm.ac.id'))))) = 1,
  'admin: target + PIC (2 orang) + keterangan');
select pg_temp.cek((select target = 3 and keterangan = 'Cek ke Kaprodi' from sicapai.indikator where id = pg_temp.ind('2026','2a'))
  and (select count(*) from sicapai.pic where indikator_id = pg_temp.ind('2026','2a')) = 2, 'penugasan tersimpan');
select pg_temp.cek(sicapai.simpan_penugasan('2026', jsonb_build_array(jsonb_build_object('id', pg_temp.ind('2026','2a'), 'target', '3'))) = 0, 'tanpa perubahan → 0');
select pg_temp.cek((sicapai.simpan_capaian(pg_temp.ind('2026','1a'), 5, 7, 2, 1, null)).capaian = 15, 'admin mengisi indikator mana pun');
select pg_temp.cek((sicapai.simpan_capaian(pg_temp.ind('2025','2'), 26, 26, 22, 22, null)).capaian = 96, 'admin boleh mengoreksi tahun terkunci');
select pg_temp.cek(sicapai.tandai_tidak_mungkin(pg_temp.ind('2026','4a'), true), 'admin menandai 4a tidak mungkin tercapai');
select pg_temp.cek((sicapai.simpan_indikator(null, '2026', '{"no":"33","bidang":"keuangan","nama":"Indikator uji baru","cara_hitung":"maks","target":"10"}')).urutan = 43, 'admin menambah indikator 33');
select pg_temp.cek((sicapai.simpan_indikator(pg_temp.ind('2026','33'), '2026', '{"definisi":"Definisi uji","satuan":"persen"}')).definisi = 'Definisi uji', 'admin mengubah definisi');
do $$ begin
  begin perform sicapai.simpan_indikator(null, '2026', '{"no":"33","bidang":"keuangan","nama":"Ganda"}'); raise exception 'no ganda diterima';
  exception when raise_exception then raise notice 'OK  nomor ganda ditolak'; end;
  begin perform sicapai.simpan_indikator(null, '2026', '{"no":"3 4","bidang":"keuangan","nama":"x yz"}'); raise exception 'no aneh diterima';
  exception when raise_exception then raise notice 'OK  format nomor ditolak'; end;
  begin perform sicapai.simpan_penugasan('2026', jsonb_build_array(jsonb_build_object('id', pg_temp.ind('2026','1a'), 'target', 'abc'))); raise exception 'target teks diterima';
  exception when raise_exception then raise notice 'OK  target bukan angka ditolak'; end;
  begin perform sicapai.simpan_penugasan('2026', jsonb_build_array(jsonb_build_object('id', pg_temp.ind('2025','1a'), 'target', 1))); raise exception 'lintas periode';
  exception when raise_exception then raise notice 'OK  indikator periode lain ditolak'; end;
  begin perform sicapai.hapus_periode('2026'); raise exception 'admin menghapus tahun';
  exception when insufficient_privilege then raise notice 'OK  admin tidak bisa menghapus tahun (superadmin saja)'; end;
end $$;
select pg_temp.cek(sicapai.hapus_indikator(pg_temp.ind('2026','33')) = '33', 'admin menghapus indikator');
select pg_temp.cek(sicapai.buat_periode(2027, '2026', '{"pic":true,"target":true}') = 42, 'buka TCK 2027 dari 2026 (42 indikator)');
select pg_temp.cek((select count(*) from sicapai.indikator where periode = '2027' and (tw1 is not null or bukti_url is not null or tidak_mungkin)) = 0
  and (select target from sicapai.indikator where periode = '2027' and no = '2a') = 3
  and (select count(*) from sicapai.pic p join sicapai.indikator i on i.id = p.indikator_id where i.periode = '2027') = 63, '2027: capaian/bukti kosong, target & PIC tersalin');
select pg_temp.cek(sicapai.buat_periode(2028) = 37 and (select sum(target) from sicapai.indikator where periode = '2028') = 0, 'buka TCK 2028 dari Master tanpa target');
do $$ begin
  begin perform sicapai.buat_periode(2027); raise exception 'tahun ganda';
  exception when raise_exception then raise notice 'OK  tahun yang sudah ada ditolak'; end;
end $$;
select pg_temp.cek(sicapai.kunci_periode('2027', true), 'admin mengunci 2027');

-- 7. THL yang kini PIC 2a 2026 → bisa membuka SICAPAI dan mengisi indikatornya saja
select pg_temp.sebagai('thl.satu@mail.ugm.ac.id');
select pg_temp.cek(sicapai.saya() ->> 'level' = 'pic' and (select count(*) from sicapai.indikator) > 0, 'THL PIC bisa membuka SICAPAI');
select pg_temp.cek((sicapai.simpan_capaian(pg_temp.ind('2026','2a'), 1, 1, 1, 3, null)).tercapai, 'THL PIC mengisi 2a (3/3 tercapai)');
do $$ begin
  begin perform sicapai.simpan_capaian(pg_temp.ind('2027','2a'), 1, 1, 1, 3, null); raise exception 'isi tahun terkunci';
  exception when insufficient_privilege then raise notice 'OK  PIC ditolak mengisi TCK 2027 (terkunci)'; end;
end $$;

-- 8. superadmin
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((sicapai.saya() ->> 'superadmin')::boolean and (sicapai.saya() ->> 'admin')::boolean, 'calvin superadmin');
select pg_temp.cek(sicapai.hapus_periode('2028') = 37, 'superadmin menghapus TCK 2028 (37 indikator)');
select pg_temp.cek(not exists (select 1 from sicapai.periode where id = '2028') and not exists (select 1 from sicapai.indikator where periode = '2028'), 'TCK 2028 & indikatornya hilang');
do $$ begin
  begin perform sicapai.hapus_periode('master'); raise exception 'master terhapus';
  exception when raise_exception then raise notice 'OK  Master tidak bisa dihapus'; end;
end $$;
reset role;

-- 9. audit
select pg_temp.cek((select count(*) from core.audit_log where skema = 'sicapai' and tabel = 'indikator' and aksi = 'UPDATE' and aktor_email = 'sigitm@ugm.ac.id') >= 2, 'audit: isian PIC tercatat');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'sicapai' and tabel = 'pic' and aksi = 'INSERT' and aktor_email = 'fadilasobasita@mail.ugm.ac.id') >= 1, 'audit: penugasan PIC tercatat');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'sicapai' and tabel = 'periode' and aksi = 'DELETE' and aktor_email = 'calvin.wijaya@mail.ugm.ac.id') = 1, 'audit: hapus tahun tercatat');
select 'SEMUA UJI SICAPAI LULUS';
