-- Uji RLS & RPC SIRISMA (DB uji tests/db_sirisma.sh: semua migrasi + impor core/skripsi/tesis lokal + impor 001300).
-- Orang uji (data core hasil impor lokal): calvin (superadmin), cecep.pratama (CPT, dosen S1), triasaditya (TAD, S3),
-- herisutanta (HST), ruliandaru (RAN, pembimbing tesis), harintaka (HRT), satu mahasiswa aktif, tendik helmy@.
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
create or replace function pg_temp.dsn(k text) returns uuid language sql as $$ select orang_id from core.dosen where kode_dosen = k $$;
create or replace function pg_temp.art(k text) returns uuid language sql as $$ select id from sirisma.artikel where kode_lama = k $$;
create or replace function pg_temp.ta(p_nim text) returns uuid language sql as $$
  select t.id from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = p_nim $$;
create or replace function pg_temp.bobot_prodi(p_art uuid) returns numeric language sql security definer as $$
  select max(bobot) from private.sir_prodi() where artikel_id = p_art $$;
create or replace function pg_temp.kontrib(p_art uuid, k text) returns text language sql security definer as $$
  select peran || ':' || skor::text from private.sir_kontribusi() where artikel_id = p_art and kode_dosen = k $$;

-- 0. impor
reset role;
select pg_temp.cek((select akses_dasar from core.aplikasi where id = 'sirisma') = array['dosen'], 'akses dasar sirisma = dosen');
select pg_temp.cek((select count(*) from sirisma.artikel) = 47 and (select count(*) from sirisma.artikel where terbit) = 5, 'impor: 48 artikel − duplikat No 9 = 47, 5 Published');
select pg_temp.cek((select count(*) from sirisma.artikel where tipe = 'jurnal') = 36 and (select count(*) from sirisma.artikel where tipe = 'prosiding') = 9
  and (select count(*) from sirisma.artikel where tipe = 'buku') = 2, '36 jurnal, 9 prosiding, 2 buku');
select pg_temp.cek((select count(*) from sirisma.artikel where sumber = 'skripsi' and tugas_akhir_id is not null) = 6, '6 artikel endorse skripsi lama tertaut (5 berlabel + No 2 judul sama)');
select pg_temp.cek((select tugas_akhir_id from sirisma.artikel where kode_lama = 'JURNAL_SINTA_3_0002') = pg_temp.ta('22/498584/TK/54695')
  and (select sumber from sirisma.artikel where kode_lama = 'JURNAL_SINTA_3_0002') = 'skripsi', 'No 2 (judul = judul skripsi NIU 498584) ditautkan sebagai endorse skripsi');
select pg_temp.cek((select count(*) from sirisma.penulis where jenis = 'dosen') = 114 and (select count(*) from sirisma.penulis where jenis = 'mahasiswa') = 17
  and (select count(*) from sirisma.penulis where jenis = 'eksternal') = 161, 'penulis: 114 dosen, 17 mahasiswa, 161 eksternal');
select pg_temp.cek(exists (select 1 from sirisma.penulis where artikel_id = pg_temp.art('PROSIDING_INTERNASIONAL_0029') and orang_id = pg_temp.dsn('IMA')), 'kode lama MAA → IMA');
select pg_temp.cek((select judul from sirisma.artikel where kode_lama = 'JURNAL_Q2_0032') like 'Analysis of plasma bubble%', 'penomoran judul dibersihkan');
select pg_temp.cek((select tanggal_terbit from sirisma.artikel where kode_lama = 'JURNAL_Q3_0017') = date '2026-05-26', 'tanggal terbit dari Tgl Published');
select pg_temp.cek((select pemilik_id from sirisma.artikel where kode_lama = 'JURNAL_Q1_0003') = pg_temp.dsn('CPT')
  and (select dicatat_oleh from sirisma.artikel where kode_lama = 'JURNAL_Q1_0003') = 'muhammad.rakha1803@mail.ugm.ac.id', 'pengisi THL → pemilik = corresponding author (CPT)');
select pg_temp.cek((select pemilik_id from sirisma.artikel where kode_lama = 'JURNAL_Q1_0045') = pg_temp.dsn('LSH'), 'tanpa corresponding → dosen pertama (LSH)');
select pg_temp.cek((select count(*) from sirisma.riwayat) = 62 and (select count(*) from sirisma.riwayat where artikel_id = pg_temp.art('JURNAL_Q3_0017')) = 4, 'riwayat timeline diimpor (62; No 17 = 4 tahap)');
select pg_temp.cek((select count(*) from sirisma.jurnal) = 144 and (select count(*) from sirisma.konferensi) = 8, 'hub: 144 jurnal, 8 konferensi');
select pg_temp.cek((select skor_overall from sirisma.sinta_prodi where ugm and jenjang = 'S1') = 10257 and (select count(*) from sirisma.sinta_prodi) = 23, 'skor dasar S1 UGM 10257; 23 prodi');
select pg_temp.cek((select count(*) from sirisma.artikel where not urutan_dicek) = 46, '46 artikel ditandai "periksa urutan penulis"');
-- skor pribadi: Q1 No 3 (DWL, CPT* …) → DWL first 24, CPT (corresponding) member 16, NRW member 16
select pg_temp.cek(pg_temp.kontrib(pg_temp.art('JURNAL_Q1_0003'), 'DWL') = 'first:24' and pg_temp.kontrib(pg_temp.art('JURNAL_Q1_0003'), 'CPT') = 'member:16'
  and pg_temp.kontrib(pg_temp.art('JURNAL_Q1_0003'), 'NRW') = 'member:16', 'peran pribadi: penulis pertama = first; corresponding & lainnya = member');
select pg_temp.cek(pg_temp.art('JURNAL_Q1_0009') is null and pg_temp.art('JURNAL_Q1_0035') is not null, 'duplikat No 9 dihapus, No 35 dipertahankan');
select pg_temp.cek((select string_agg(kode || '=' || bobot::text, ',' order by urutan) from sirisma.indeksasi where kode in ('q1','q2','q3','q4','non_q','buku_ajar','buku_referensi','buku_monograf'))
  = 'q1=40,q2=24,q3=22,q4=20,non_q=30,buku_referensi=40,buku_monograf=20,buku_ajar=20', 'bobot prodi: Q1 40, Q2 24, Q3 22, Q4 20, Non-Q 30, buku 40/20/20');
select pg_temp.cek((select count(*) from private.sir_prodi() where artikel_id = pg_temp.art('JURNAL_Q1_0003') and homebase = 'S1') = 1
  and (select bobot from private.sir_prodi() where artikel_id = pg_temp.art('JURNAL_Q1_0003') and homebase = 'S1') = 40
  and (select count(*) from private.sir_prodi() where artikel_id = pg_temp.art('JURNAL_Q1_0003')) = 3, 'skor prodi: No 3 (3 dosen S1) → S1 +40 sekali; S1, S2, S3 masing-masing 1×');
select pg_temp.cek(pg_temp.kontrib(pg_temp.art('JURNAL_Q1_0045'), 'LSH') = 'single:40', 'satu-satunya penulis = single (40)');
select pg_temp.cek(pg_temp.kontrib(pg_temp.art('JURNAL_Q2_0047'), 'LSH') = 'member:14', 'endorse skripsi: mahasiswa first, LSH corresponding = member (Q2 14)');

-- 1. anon ditolak
reset role; set role anon;
do $$ begin
  begin perform 1 from sirisma.artikel; raise exception 'anon bisa membaca';
  exception when insufficient_privilege then raise notice 'OK  anon ditolak membaca artikel'; end;
  begin perform sirisma.saya(); raise exception 'anon bisa memanggil saya()';
  exception when insufficient_privilege then raise notice 'OK  anon ditolak memanggil RPC'; end;
end $$;

-- 2. mahasiswa & tendik: tidak punya akses
reset role;
select pg_temp.sebagai((select o.email from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.status = 'Aktif' and o.email is not null order by m.nim limit 1));
select pg_temp.cek(sirisma.saya() is null and (select count(*) from sirisma.artikel) = 0 and (select count(*) from sirisma.jurnal) = 0, 'mahasiswa: tanpa akses SIRISMA');
do $$ begin
  begin perform sirisma.data_artikel(); raise exception 'mahasiswa bisa data_artikel';
  exception when insufficient_privilege then raise notice 'OK  mahasiswa ditolak data_artikel'; end;
end $$;
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek(sirisma.saya() is null, 'tendik: tanpa akses SIRISMA');

-- 3. dosen biasa hanya melihat artikel miliknya / memuat namanya
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((sirisma.saya() ->> 'level') = 'pengguna' and (sirisma.saya() ->> 'kode_dosen') = 'CPT' and not (sirisma.saya() ->> 'admin')::boolean, 'saya(): CPT pengguna');
select pg_temp.cek((select count(*) from sirisma.artikel) = 25 and jsonb_array_length(sirisma.data_artikel()) = 25, 'CPT melihat 25 artikel (tabel & data_artikel)');
select pg_temp.cek(not exists (select 1 from sirisma.artikel where kode_lama = 'JURNAL_Q1_0036'), 'CPT tidak melihat artikel TAD & CLV');
select pg_temp.cek((select count(*) from sirisma.penulis p where p.artikel_id not in (select id from sirisma.artikel)) = 0, 'penulis hanya untuk artikel yang terlihat');
select pg_temp.cek((sirisma.ringkasan(null) -> 'analitik') = 'null'::jsonb and (sirisma.ringkasan(null) #>> '{prodi,S1,terbit}') is not null, 'ringkasan dosen: agregat prodi tanpa analitik per artikel');
select pg_temp.cek((select count(*) from sirisma.cari_mahasiswa('ab')) = 0 and (select count(*) from sirisma.cari_mahasiswa('a')) = 0
  and (select count(*) from sirisma.cari_mahasiswa('nur')) between 1 and 15, 'cari_mahasiswa: minimal 3 huruf, maks 15 hasil');
select pg_temp.cek((select count(*) from sirisma.daftar_dosen()) = 25, 'daftar_dosen: 25 dosen');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((sirisma.saya() ->> 'eksekutif')::boolean and jsonb_array_length(sirisma.ringkasan(null) -> 'analitik') = 47
  and (select count(*) from sirisma.artikel) < 47, 'pejabat (Kaprodi S1): analitik 47 artikel tanpa membuka tabel artikel orang lain');
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
do $$ begin
  begin update sirisma.artikel set judul = 'x'; raise exception 'update langsung bisa';
  exception when insufficient_privilege then raise notice 'OK  update langsung ditolak'; end;
  begin insert into sirisma.penulis (artikel_id, urutan, jenis, nama) values (pg_temp.art('JURNAL_Q1_0003'), 99, 'eksternal', 'x'); raise exception 'insert langsung bisa';
  exception when insufficient_privilege then raise notice 'OK  insert langsung ditolak'; end;
  begin perform sirisma.simpan_jurnal(null, '{"nama":"Jurnal X"}'); raise exception 'dosen bisa tambah jurnal';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak menambah jurnal hub'; end;
  begin perform sirisma.simpan_skor('[]'); raise exception 'dosen bisa ubah skor';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak mengubah skor'; end;
  begin perform sirisma.hapus_artikel(pg_temp.art('JURNAL_Q2_0011')); raise notice 'OK  pemilik (CPT) boleh menghapus No 11'; end;
end $$;
-- validasi
do $$ begin
  begin perform sirisma.simpan_artikel(null, jsonb_build_object('judul','Artikel uji tanpa URL','tipe','jurnal','indeksasi','q1','tahun_target',2026,'status','published',
    'penulis', jsonb_build_array(jsonb_build_object('jenis','dosen','orang_id',private.orang_saya())))); raise exception 'published tanpa url diterima';
  exception when raise_exception then raise notice 'OK  Published tanpa URL ditolak'; end;
  begin perform sirisma.simpan_artikel(null, jsonb_build_object('judul','Artikel uji indeks salah','tipe','prosiding','indeksasi','q1','tahun_target',2026,
    'penulis', jsonb_build_array(jsonb_build_object('jenis','dosen','orang_id',private.orang_saya())))); raise exception 'indeks salah diterima';
  exception when raise_exception then raise notice 'OK  indeksasi tidak sesuai tipe ditolak'; end;
  begin perform sirisma.simpan_artikel(null, jsonb_build_object('judul','Artikel uji tanpa dosen','tipe','jurnal','indeksasi','q2','tahun_target',2026,
    'penulis', jsonb_build_array(jsonb_build_object('jenis','eksternal','nama','Orang Luar')))); raise exception 'tanpa dosen diterima';
  exception when raise_exception then raise notice 'OK  artikel tanpa penulis dosen ditolak'; end;
  begin perform sirisma.simpan_artikel(null, jsonb_build_object('judul','Artikel uji penulis ganda','tipe','jurnal','indeksasi','q2','tahun_target',2026,
    'penulis', jsonb_build_array(jsonb_build_object('jenis','dosen','orang_id',private.orang_saya()), jsonb_build_object('jenis','dosen','orang_id',private.orang_saya())))); raise exception 'ganda diterima';
  exception when raise_exception then raise notice 'OK  penulis ganda ditolak'; end;
  begin perform sirisma.simpan_artikel(null, jsonb_build_object('judul','Artikel uji mhs palsu','tipe','jurnal','indeksasi','q2','tahun_target',2026,
    'penulis', jsonb_build_array(jsonb_build_object('jenis','dosen','orang_id',private.orang_saya()), jsonb_build_object('jenis','mahasiswa','orang_id',pg_temp.dsn('TAD'))))); raise exception 'dosen sebagai mahasiswa diterima';
  exception when raise_exception then raise notice 'OK  orang_id bukan mahasiswa ditolak'; end;
end $$;

-- 4. buat artikel bersama TAD → TAD melihat & mengubah, tidak bisa menghapus / mengeluarkan dirinya
create temp table uji_id (k text primary key, v uuid);
grant all on uji_id to authenticated;
insert into uji_id values ('baru', sirisma.simpan_artikel(null, jsonb_build_object('judul','Artikel uji SIRISMA bersama Prof. Trias','tipe','jurnal','indeksasi','q2',
  'venue','Journal of Applied Geodesy','tahun_target',2026,'status','draft','catatan','uji',
  'penulis', jsonb_build_array(jsonb_build_object('jenis','dosen','orang_id',private.orang_saya(),'korespondensi',true),
                               jsonb_build_object('jenis','dosen','orang_id',pg_temp.dsn('TAD')),
                               jsonb_build_object('jenis','mahasiswa','orang_id',(select orang_id from core.mahasiswa order by nim limit 1)),
                               jsonb_build_object('jenis','eksternal','nama','Jen-Yu Han','afiliasi','National Taiwan University')))));
select pg_temp.cek((select pemilik_id from sirisma.artikel where id = (select v from uji_id where k = 'baru')) = private.orang_saya()
  and (select count(*) from sirisma.penulis where artikel_id = (select v from uji_id where k = 'baru')) = 4
  and (select count(*) from sirisma.riwayat where artikel_id = (select v from uji_id where k = 'baru') and status = 'draft') = 1, 'artikel baru: pemilik CPT, 4 penulis, riwayat draft');
select pg_temp.cek(pg_temp.kontrib((select v from uji_id where k = 'baru'), 'CPT') = 'first:22' and pg_temp.kontrib((select v from uji_id where k = 'baru'), 'TAD') = 'member:14', 'skor: CPT first 22, TAD member 14 (Q2)');
select pg_temp.sebagai('triasaditya@ugm.ac.id');
select pg_temp.cek(exists (select 1 from sirisma.artikel where id = (select v from uji_id where k = 'baru')), 'TAD melihat artikel yang memuat namanya');
select pg_temp.cek((select (x ->> 'bisa_ubah')::boolean and not (x ->> 'bisa_hapus')::boolean from jsonb_array_elements(sirisma.data_artikel()) x
  where (x ->> 'id')::uuid = (select v from uji_id where k = 'baru')), 'data_artikel: TAD bisa ubah, tidak bisa hapus');
select sirisma.simpan_artikel((select v from uji_id where k = 'baru'), jsonb_build_object('judul','Artikel uji SIRISMA bersama Prof. Trias (revisi)','tipe','jurnal','indeksasi','q2',
  'venue','Journal of Applied Geodesy','tahun_target',2026,'status','submitted','tanggal_status','2026-11-01'));
select pg_temp.cek((select status from sirisma.artikel where id = (select v from uji_id where k = 'baru')) = 'submitted'
  and (select count(*) from sirisma.penulis where artikel_id = (select v from uji_id where k = 'baru')) = 4
  and exists (select 1 from sirisma.riwayat where artikel_id = (select v from uji_id where k = 'baru') and status = 'submitted' and tanggal::date = date '2026-11-01'),
  'TAD mengubah status → Submitted (tanggal mundur 1 Nov), penulis tetap');
do $$ begin
  begin perform sirisma.hapus_artikel((select v from uji_id where k = 'baru')); raise exception 'TAD bisa menghapus';
  exception when insufficient_privilege then raise notice 'OK  dosen penulis (bukan pemilik) ditolak menghapus'; end;
  begin perform sirisma.simpan_artikel((select v from uji_id where k = 'baru'), jsonb_build_object('judul','Artikel uji SIRISMA bersama Prof. Trias','tipe','jurnal','indeksasi','q2','tahun_target',2026,'status','submitted',
      'penulis', jsonb_build_array(jsonb_build_object('jenis','dosen','orang_id',pg_temp.dsn('CPT'))))); raise exception 'TAD bisa mengeluarkan dirinya';
  exception when insufficient_privilege then raise notice 'OK  dosen penulis tidak bisa mengeluarkan dirinya sendiri'; end;
  begin perform sirisma.simpan_artikel((select v from uji_id where k = 'baru'), jsonb_build_object('judul','Artikel uji versi lama','tipe','jurnal','indeksasi','q2','tahun_target',2026,'status','submitted'),
      '2020-01-01'::timestamptz); raise exception 'versi lama diterima';
  exception when serialization_failure then raise notice 'OK  perubahan dengan versi lama ditolak'; end;
end $$;
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek(not exists (select 1 from sirisma.artikel where id = (select v from uji_id where k = 'baru')), 'HST (bukan penulis) tidak melihat artikel');
do $$ begin
  begin perform sirisma.simpan_artikel((select v from uji_id where k = 'baru'), jsonb_build_object('judul','Dibajak HST','tipe','jurnal','indeksasi','q2','tahun_target',2026)); raise exception 'HST bisa mengubah';
  exception when insufficient_privilege then raise notice 'OK  dosen lain ditolak mengubah'; end;
  begin perform sirisma.hapus_artikel((select v from uji_id where k = 'baru')); raise exception 'HST bisa menghapus';
  exception when insufficient_privilege then raise notice 'OK  dosen lain ditolak menghapus'; end;
end $$;

-- 5. publish → tambahan skor prodi
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select sirisma.simpan_artikel((select v from uji_id where k = 'baru'), jsonb_build_object('judul','Artikel uji SIRISMA bersama Prof. Trias (revisi)','tipe','jurnal','indeksasi','q2',
  'tahun_target',2026,'status','published','url_publikasi','https://doi.org/10.1515/jag-2026-0001','tanggal_terbit','2026-11-20'));
select pg_temp.cek((select terbit and tanggal_terbit = date '2026-11-20' and tahun = 2026 from sirisma.artikel where id = (select v from uji_id where k = 'baru')), 'Published: terbit, tanggal terbit 20 Nov');
select pg_temp.cek((sirisma.ringkasan(2026::smallint) #>> '{prodi,S1,terbit}')::numeric = 62 + 24 and (sirisma.ringkasan(2026::smallint) #>> '{prodi,S3,terbit}')::numeric = 58 + 24,
  'skor prodi terbit: Q2 bobot 24 → S1 +24 dan S3 +24 (sekali per prodi)');
select pg_temp.cek(exists (select 1 from jsonb_array_elements(sirisma.ringkasan(2026::smallint) -> 'rincian') x
  where x ->> 'homebase' = 'S1' and x ->> 'indeksasi' = 'q2' and (x ->> 'bobot')::numeric = 24 and (x ->> 'terbit')::int = 1), 'rincian Metrics Score: S1 × Q2 bobot 24, 1 terbit');
select sirisma.hapus_artikel((select v from uji_id where k = 'baru'));
select pg_temp.cek(not exists (select 1 from sirisma.artikel where id = (select v from uji_id where k = 'baru'))
  and not exists (select 1 from sirisma.penulis where artikel_id = (select v from uji_id where k = 'baru')), 'pemilik menghapus artikel (penulis ikut terhapus)');

-- 6. endorse skripsi (CPT pembimbing, seminar akhir sudah ada)
select pg_temp.cek((select bisa_endorse from sirisma.endorse_info(array[pg_temp.ta('22/494787/TK/54311')])) = true
  and (select bisa_endorse from sirisma.endorse_info(array[pg_temp.ta('22/505388/TK/55301')])) = false
  and (select artikel_id from sirisma.endorse_info(array[pg_temp.ta('22/505388/TK/55301')])) is not null, 'endorse_info: skripsi siap → bisa; yang sudah tertaut → tidak');
insert into uji_id values ('endorse', sirisma.endorse_ta(pg_temp.ta('22/494787/TK/54311'), '{"tipe":"jurnal","indeksasi":"sinta2","venue":"JGISE"}'));
select pg_temp.cek((select sumber = 'skripsi' and tugas_akhir_id = pg_temp.ta('22/494787/TK/54311') and pemilik_id = pg_temp.dsn('CPT') and status = 'draft'
                    and judul is not null and tahun_target = extract(year from current_date)
                    from sirisma.artikel where id = (select v from uji_id where k = 'endorse')), 'endorse: artikel skripsi dibuat, pemilik CPT, draft');
select pg_temp.cek((select string_agg(jenis || coalesce('*' || nullif(korespondensi, false)::text, ''), ',' order by urutan) from sirisma.penulis
                    where artikel_id = (select v from uji_id where k = 'endorse')) = 'mahasiswa,dosen*true', 'endorse: mahasiswa penulis pertama, pembimbing kedua & corresponding');
select pg_temp.cek(pg_temp.kontrib((select v from uji_id where k = 'endorse'), 'CPT') = 'member:10', 'endorse: pembimbing (second author + corresponding) = member (Sinta 2 → 10)');
do $$ begin
  begin perform sirisma.endorse_ta(pg_temp.ta('22/494787/TK/54311'), '{"tipe":"jurnal","indeksasi":"sinta2"}'); raise exception 'endorse ganda';
  exception when unique_violation then raise notice 'OK  endorse kedua untuk skripsi yang sama ditolak'; end;
  begin perform sirisma.endorse_ta(pg_temp.ta('22/505388/TK/55301'), '{"tipe":"jurnal","indeksasi":"sinta2"}'); raise exception 'endorse sebelum seminar akhir';
  exception when raise_exception then raise notice 'OK  endorse sebelum seminar akhir dijadwalkan ditolak'; end;
  begin perform sirisma.endorse_ta(pg_temp.ta('22/504443/TK/55176'), '{"tipe":"prosiding","indeksasi":"q1"}'); raise exception 'indeks salah endorse';
  exception when raise_exception then raise notice 'OK  endorse dengan indeksasi tidak sesuai ditolak'; end;
end $$;
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select count(*) from sirisma.endorse_info(array[pg_temp.ta('22/504443/TK/55176')])) = 0, 'endorse_info kosong untuk bukan pembimbing');
do $$ begin
  begin perform sirisma.endorse_ta(pg_temp.ta('22/504443/TK/55176'), '{"tipe":"jurnal","indeksasi":"q1"}'); raise exception 'HST bisa endorse';
  exception when insufficient_privilege then raise notice 'OK  bukan pembimbing ditolak meng-endorse'; end;
end $$;

-- 7. endorse tesis + pembimbing pendamping (RAN utama, HRT pendamping ditambahkan untuk uji)
reset role;
insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (pg_temp.ta('23/528953/PTK/15598'), 2, pg_temp.dsn('HRT')) on conflict do nothing;
select pg_temp.sebagai('ruliandaru@ugm.ac.id');
select pg_temp.cek((select bisa_endorse and pendamping is not null from sirisma.endorse_info(array[pg_temp.ta('23/528953/PTK/15598')])), 'endorse_info tesis: bisa, ada pendamping');
insert into uji_id values ('tesis', sirisma.endorse_ta(pg_temp.ta('23/528953/PTK/15598'), '{"tipe":"jurnal","indeksasi":"q3","pendamping":true,"status":"submitted"}'));
select pg_temp.cek((select string_agg(coalesce(d.kode_dosen, p.jenis) || case when p.korespondensi then '*' else '' end, ',' order by p.urutan)
                    from sirisma.penulis p left join core.dosen d on d.orang_id = p.orang_id where p.artikel_id = (select v from uji_id where k = 'tesis')) = 'mahasiswa,RAN*,HRT',
  'endorse tesis: mahasiswa, RAN (corresponding), HRT (pendamping)');
select pg_temp.cek((select sumber from sirisma.artikel where id = (select v from uji_id where k = 'tesis')) = 'tesis', 'sumber = tesis');
select pg_temp.sebagai('harintaka@ugm.ac.id');
select pg_temp.cek(exists (select 1 from sirisma.artikel where id = (select v from uji_id where k = 'tesis')), 'pendamping (HRT) melihat artikel endorse');
select pg_temp.cek((select artikel_id is not null and not bisa_endorse and judul is not null from sirisma.endorse_info(array[pg_temp.ta('23/528953/PTK/15598')])), 'kartu pendamping: sudah di-endorse (judul terlihat)');

-- 8. superadmin: lihat semua, hub, skor, pemilik
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((sirisma.saya() ->> 'superadmin')::boolean and (select count(*) from sirisma.artikel) = 48, 'superadmin melihat semua artikel (48)');
select pg_temp.cek(jsonb_array_length(sirisma.ringkasan(null) -> 'analitik') = 48, 'superadmin: analitik per artikel');
select pg_temp.cek(not exists (select 1 from jsonb_array_elements(sirisma.ringkasan(null) -> 'analitik') x where x ? 'judul'), 'analitik tanpa judul');
insert into uji_id values ('jurnal', sirisma.simpan_jurnal(null, '{"nama":"Jurnal Uji","indeksasi":"Q2","sjr":"0,5","pembayaran":"Free","url":"https://example.org/j"}'));
select pg_temp.cek((select sjr from sirisma.jurnal where id = (select v from uji_id where k = 'jurnal')) = 0.5, 'superadmin menambah jurnal (SJR koma → 0.5)');
select sirisma.hapus_hub('jurnal', (select v from uji_id where k = 'jurnal'));
insert into uji_id values ('konf', sirisma.simpan_konferensi(null, '{"nama":"Konferensi Uji","batas_akhir":"2027-01-31","url":"https://example.org/k"}'));
select sirisma.simpan_konferensi((select v from uji_id where k = 'konf'), '{"nama":"Konferensi Uji 2","batas_akhir":"2027-02-28","url":"https://example.org/k"}');
select pg_temp.cek((select batas_akhir from sirisma.konferensi where id = (select v from uji_id where k = 'konf')) = date '2027-02-28', 'superadmin mengubah konferensi');
select sirisma.hapus_hub('konferensi', (select v from uji_id where k = 'konf'));
select pg_temp.cek(sirisma.simpan_skor('[{"kode":"q2","skor_single":40,"skor_first":22,"skor_member":15,"effort":15,"bobot":25}]') = 1, 'superadmin mengubah skor Q2');
select pg_temp.cek(pg_temp.kontrib(pg_temp.art('JURNAL_Q2_0047'), 'LSH') = 'member:15'
  and pg_temp.bobot_prodi(pg_temp.art('JURNAL_Q2_0047')) = 25, 'perubahan skor & bobot langsung berlaku (member 15, bobot 25)');
select sirisma.simpan_skor('[{"kode":"q2","skor_single":40,"skor_first":22,"skor_member":14,"effort":15,"bobot":24}]');
select sirisma.ubah_pemilik(pg_temp.art('JURNAL_Q1_0045'), pg_temp.dsn('CPT'));
select pg_temp.cek((select pemilik_id from sirisma.artikel where kode_lama = 'JURNAL_Q1_0045') = pg_temp.dsn('CPT'), 'superadmin mengalihkan pemilik');
select sirisma.konfirmasi_urutan(pg_temp.art('JURNAL_Q1_0045'));
select pg_temp.cek((select urutan_dicek from sirisma.artikel where kode_lama = 'JURNAL_Q1_0045'), 'konfirmasi urutan penulis');
select sirisma.simpan_sinta_prodi((select id from sirisma.sinta_prodi where ugm and jenjang = 'S2'),
  '{"universitas":"Universitas Gadjah Mada","prodi":"Magister Teknik Geomatika","jenjang":"S2","skor_overall":5600,"skor_3yr":1500}') is not null;
select pg_temp.cek((sirisma.ringkasan(null) #>> '{dasar,S2,overall}')::int = 5600, 'superadmin memperbarui skor dasar S2');
reset role;

-- 9. audit
select pg_temp.cek((select count(*) from core.audit_log where skema = 'sirisma' and tabel = 'artikel' and aksi = 'DELETE' and aktor_email = 'cecep.pratama@ugm.ac.id') = 2, 'audit: hapus artikel tercatat');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'sirisma' and tabel = 'indeksasi' and aksi = 'UPDATE' and aktor_email = 'calvin.wijaya@mail.ugm.ac.id') = 2, 'audit: perubahan skor tercatat');
select 'SEMUA UJI SIRISMA LULUS';
