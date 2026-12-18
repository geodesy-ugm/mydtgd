-- Uji RLS & RPC Dokumen Geodesi (jalankan pada DB uji setelah migrasi 000500 + impor 000600).
-- Orang uji (tests/db_dokumen.sh): calvin (superadmin), dosen.admin (admin dokumen), cecep (dosen, pemantau), herisutanta (dosen),
-- mhs.satu (mahasiswa), helmy (tendik — tidak punya akses), tamu.luar (tamu — tanpa akses),
-- mhs.admin (mahasiswa yang dijadikan admin di sini).
\set ON_ERROR_STOP 1
\pset tuples_only on
insert into core.akses (orang_id, aplikasi_id, level)
select id, 'dokumengeodesi', 'admin' from core.orang where email = 'mhs.admin@mail.ugm.ac.id' on conflict do nothing;

create or replace function pg_temp.sebagai(p_email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.cek(ok boolean, pesan text) returns void language plpgsql as $$
begin if not ok then raise exception 'GAGAL: %', pesan; end if; raise notice 'OK  %', pesan; end $$;

-- 1. anon: tidak ada akses schema
reset role; set role anon;
do $$ begin
  begin perform 1 from dokumen.dokumen; raise exception 'anon bisa membaca';
  exception when insufficient_privilege then raise notice 'OK  anon ditolak membaca dokumen'; end;
end $$;
reset role;

-- 2. dosen biasa: semua kategori, tidak bisa menulis
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 14, 'dosen melihat 14 dokumen');
select pg_temp.cek((select count(*) from dokumen.riwayat_versi) = 4, 'dosen melihat 4 riwayat');
select pg_temp.cek((dokumen.saya() ->> 'admin')::boolean = false, 'dosen bukan admin');
do $$ begin
  begin perform dokumen.simpan(null, '{"kategori":"panduan","judul":"Coba","sumber":"1O02J9m5E0W7qScZV8HXYTVs3UF7eygb1"}'); raise exception 'dosen bisa menyimpan';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak menyimpan'; end;
  begin insert into dokumen.dokumen (kode, kategori, judul, drive_id) values ('PANDUAN-900','panduan','x','1O02J9m5E0W7qScZV8HXYTVs3UF7eygb1'); raise exception 'insert langsung lolos';
  exception when insufficient_privilege then raise notice 'OK  insert langsung ditolak'; end;
  begin update dokumen.dokumen set judul = 'x'; raise exception 'update langsung lolos';
  exception when insufficient_privilege then raise notice 'OK  update langsung ditolak'; end;
end $$;
reset role;

-- 3. mahasiswa: hanya Panduan + Tautan (dan riwayatnya)
select pg_temp.sebagai('mhs.satu@mail.ugm.ac.id');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 7, 'mahasiswa melihat 7 dokumen (5 panduan + 2 tautan)');
select pg_temp.cek(not exists (select 1 from dokumen.dokumen where kategori in ('jaminan_mutu','peraturan')), 'mahasiswa tidak melihat jaminan mutu/peraturan');
select pg_temp.cek((select count(*) from dokumen.kategori) = 2, 'mahasiswa melihat 2 kategori');
select pg_temp.cek((dokumen.saya() ->> 'mahasiswa_saja')::boolean, 'saya(): mahasiswa_saja');
reset role;

-- 4. tendik & tamu tanpa akses: kosong, saya() = null
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 0 and dokumen.saya() is null, 'tendik tanpa akses: kosong');
reset role;
select pg_temp.sebagai('tamu.luar@gmail.com');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 0, 'tamu tanpa akses: kosong');
reset role;
select pg_temp.sebagai('orang.asing@gmail.com');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 0 and dokumen.saya() is null, 'email tak terdaftar: kosong');
reset role;
-- tamu diberi akses pengguna lewat core.akses → melihat semua kategori
insert into core.akses (orang_id, aplikasi_id, level) select id, 'dokumengeodesi', 'pengguna' from core.orang where email = 'tamu.luar@gmail.com';
select pg_temp.sebagai('tamu.luar@gmail.com');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 14, 'tamu dengan akses: 14 dokumen');
reset role;
-- cabut mengalahkan akses dasar
insert into core.akses (orang_id, aplikasi_id, level) select id, 'dokumengeodesi', 'cabut' from core.orang where email = 'herisutanta@ugm.ac.id';
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 0, 'akses dicabut: kosong');
reset role;
delete from core.akses where aplikasi_id = 'dokumengeodesi' and level = 'cabut';

-- 4b. pemantau (cecep): lihat semua, tidak bisa menulis
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((dokumen.saya() ->> 'pemantau')::boolean and not (dokumen.saya() ->> 'admin')::boolean and dokumen.saya() ->> 'level' = 'pemantau', 'cecep: level pemantau, bukan admin');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 14, 'pemantau melihat 14 dokumen');
do $$ begin
  begin perform dokumen.simpan(null, '{"kategori":"panduan","judul":"Coba","sumber":"1O02J9m5E0W7qScZV8HXYTVs3UF7eygb1"}'); raise exception 'pemantau bisa menyimpan';
  exception when insufficient_privilege then raise notice 'OK  pemantau ditolak menyimpan'; end;
  begin perform dokumen.hapus((select id from dokumen.dokumen limit 1), 'X'); raise exception 'pemantau bisa menghapus';
  exception when insufficient_privilege then raise notice 'OK  pemantau ditolak menghapus'; end;
end $$;
reset role;

-- 5. admin (dosen): tambah, edit koreksi, edit versi baru, hapus riwayat, hapus
select pg_temp.sebagai('dosen.admin@ugm.ac.id');
create temp table _d (id uuid, kode text);
grant all on _d to authenticated;
insert into _d select id, kode from dokumen.simpan(null, jsonb_build_object(
  'kategori','panduan','judul','Panduan Uji','deskripsi','Uji',
  'sumber','https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456/view?usp=sharing',
  'versi','v1.0','tanggal_update','2026-11-22','tag','#Akademik #s1 s2, #akademik','catatan_versi','Rilis pertama'));
select pg_temp.cek((select kode from _d) = 'PANDUAN-010', 'kode otomatis PANDUAN-010');
select pg_temp.cek((select drive_id = '1AbCdEfGhIjKlMnOpQrStUvWxYz0123456' and thumbnail_id = drive_id and tag = '{akademik,s1,s2}' and dibuat_oleh is not null
                    from dokumen.dokumen where id = (select id from _d)), 'ID Drive diekstrak, sampul = berkas, tag dinormalisasi');
select dokumen.simpan((select id from _d), jsonb_build_object('kategori','panduan','judul','Panduan Uji (koreksi)','sumber','1AbCdEfGhIjKlMnOpQrStUvWxYz0123456','versi','v1.0','tag', jsonb_build_array('akademik')), false);
select pg_temp.cek((select count(*) from dokumen.riwayat_versi where dokumen_id = (select id from _d)) = 0, 'koreksi tidak menambah riwayat');
do $$ begin
  begin perform dokumen.simpan((select id from _d), jsonb_build_object('kategori','panduan','judul','Panduan Uji','sumber','1AbCdEfGhIjKlMnOpQrStUvWxYz0123456','versi','v1.0'), true);
    raise exception 'versi baru identik lolos';
  exception when raise_exception then
    if sqlerrm like 'versi baru identik%' then raise; end if; raise notice 'OK  versi baru identik ditolak'; end;
end $$;
select dokumen.simpan((select id from _d), jsonb_build_object('kategori','panduan','judul','Panduan Uji','sumber','https://drive.google.com/open?id=1ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543','versi','v2.0','catatan_versi','Bab 2 diperbarui'), true);
select pg_temp.cek((select count(*) from dokumen.riwayat_versi where dokumen_id = (select id from _d) and versi = 'v1.0' and drive_id = '1AbCdEfGhIjKlMnOpQrStUvWxYz0123456') = 1, 'versi baru: v1.0 masuk riwayat');
select pg_temp.cek((select versi = 'v2.0' and drive_id = '1ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543' and thumbnail_id = drive_id from dokumen.dokumen where id = (select id from _d)), 'versi baru: dokumen = v2.0 (open?id=)');
-- tautan eksternal + sampul
insert into _d select id, kode from dokumen.simpan(null, jsonb_build_object('kategori','link','judul','Situs Uji','sumber','https://geodesi.ugm.ac.id/','thumbnail','https://drive.google.com/file/d/1BFQepI9m9s_WwgNKXEWJKDmo_bSAazb0/view'));
select pg_temp.cek((select url = 'https://geodesi.ugm.ac.id/' and drive_id is null and thumbnail_id = '1BFQepI9m9s_WwgNKXEWJKDmo_bSAazb0' from dokumen.dokumen where kode = 'LINK-003'), 'tautan eksternal LINK-003 + sampul');
do $$ begin
  begin perform dokumen.simpan(null, '{"kategori":"link","judul":"Bahaya","sumber":"javascript:alert(1)"}'); raise exception 'javascript: lolos';
  exception when raise_exception then if sqlerrm like '%lolos' then raise; end if; raise notice 'OK  URL non-https ditolak'; end;
  begin perform dokumen.simpan(null, '{"kategori":"link","judul":"Bahaya","sumber":"http://contoh.id"}'); raise exception 'http lolos';
  exception when raise_exception then if sqlerrm like '%lolos' then raise; end if; raise notice 'OK  URL http ditolak'; end;
  begin perform dokumen.simpan(null, '{"kategori":"tidakada","judul":"X","sumber":"1AbCdEfGhIjKlMnOpQrStUvWxYz0123456"}'); raise exception 'kategori lolos';
  exception when raise_exception then if sqlerrm like '%lolos' then raise; end if; raise notice 'OK  kategori tak dikenal ditolak'; end;
  begin perform dokumen.simpan(null, '{"kategori":"panduan","judul":"","sumber":"1AbCdEfGhIjKlMnOpQrStUvWxYz0123456"}'); raise exception 'judul kosong lolos';
  exception when raise_exception then if sqlerrm like '%lolos' then raise; end if; raise notice 'OK  judul kosong ditolak'; end;
end $$;
-- hapus riwayat & dokumen
select dokumen.hapus_riwayat((select id from dokumen.riwayat_versi where dokumen_id = (select id from _d where kode = 'PANDUAN-010')));
do $$ begin
  begin perform dokumen.hapus((select id from _d where kode = 'PANDUAN-010'), 'PANDUAN-01'); raise exception 'konfirmasi salah lolos';
  exception when raise_exception then if sqlerrm like '%lolos' then raise; end if; raise notice 'OK  konfirmasi salah ditolak'; end;
end $$;
select pg_temp.cek(dokumen.hapus((select id from _d where kode = 'PANDUAN-010'), 'panduan-010') = 'PANDUAN-010', 'hapus dengan konfirmasi kode');
select pg_temp.cek(not exists (select 1 from dokumen.dokumen where kode = 'PANDUAN-010'), 'PANDUAN-010 terhapus');
reset role;
select pg_temp.cek((select count(*) from core.audit_log where skema = 'dokumen' and tabel = 'dokumen' and aksi = 'DELETE' and data_lama ->> 'kode' = 'PANDUAN-010'
                    and aktor_email = 'dosen.admin@ugm.ac.id') = 1, 'hapus tercatat di audit_log (siapa + data lama)');

-- 6. mahasiswa admin: melihat & mengelola semua kategori
select pg_temp.sebagai('mhs.admin@mail.ugm.ac.id');
select pg_temp.cek((select count(*) from dokumen.dokumen) = 15, 'mahasiswa admin melihat semua (15)');
select pg_temp.cek((select kode from dokumen.simpan(null, '{"kategori":"peraturan","judul":"Peraturan Uji","sumber":"1QoahLnT-zgmdnrj3UxE-tZ1TpZ2ZPeOH"}')) = 'PERATURAN-003', 'mahasiswa admin menambah PERATURAN-003');
reset role;

-- 7. superadmin
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((dokumen.saya() ->> 'superadmin')::boolean and (select count(*) from dokumen.dokumen) = 16, 'superadmin melihat 16 & superadmin=true');
reset role;
-- kategori nonaktif: tersembunyi untuk pengguna, tetap tampak untuk admin
update dokumen.kategori set aktif = false where kode = 'peraturan';
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek(not exists (select 1 from dokumen.dokumen where kategori = 'peraturan'), 'kategori nonaktif tersembunyi untuk dosen');
reset role;
select pg_temp.sebagai('dosen.admin@ugm.ac.id');
select pg_temp.cek(exists (select 1 from dokumen.dokumen where kategori = 'peraturan'), 'kategori nonaktif tetap tampak untuk admin');
reset role;
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek(exists (select 1 from dokumen.dokumen where kategori = 'peraturan'), 'kategori nonaktif tetap tampak untuk pemantau');
reset role;
update dokumen.kategori set aktif = true where kode = 'peraturan';
select 'SEMUA UJI DOKUMEN LULUS';
