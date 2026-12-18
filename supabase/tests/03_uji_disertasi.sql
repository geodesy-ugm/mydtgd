-- =====================================================================
-- Uji SIPINTAS Disertasi (setelah migrasi 09). Jalankan pada DB uji yang
-- berisi impor core (dosen asli TAD, PBS, NRW, HST, HRT, LSH, YLK, RAN …;
-- afiat@ admin disertasi, helmy@ admin skripsi).
-- Setiap pemeriksaan memakai assert → berhenti pada kegagalan pertama.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, false) $$;
create or replace function pg_temp.dosen(k text) returns uuid language sql as
$$ select orang_id from core.dosen where kode_dosen = k $$;
create or replace function pg_temp.email(k text) returns text language sql as
$$ select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = k $$;
create or replace function pg_temp.harus_gagal(sql text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql; exception when others then raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return; end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

set role authenticated;

-- ---------- 1. Admin disertasi (afiat@) membuat data ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
select sipintas.tambah_mahasiswa('23/999003/STK/99003', 'Mahasiswa Uji Doktor', null, null, 'S3') as mhs \gset
insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, judul_proposal, link_proposal)
values ('50000000-0000-0000-0000-000000000001', 'disertasi', :'mhs', 'Judul Usulan Disertasi Uji', 'https://drive.google.com/uji');
insert into sipintas.pembimbing values
  ('50000000-0000-0000-0000-000000000001', 1, pg_temp.dosen('TAD')),
  ('50000000-0000-0000-0000-000000000001', 2, pg_temp.dosen('PBS'));
do $$ begin
  assert (select status from sipintas.tugas_akhir where id = '50000000-0000-0000-0000-000000000001') = 'komprehensif',
         'status awal disertasi';
  raise notice 'OK  disertasi baru berstatus Ujian Komprehensif; mahasiswa jenjang S3';
end $$;
select pg_temp.harus_gagal($$update sipintas.tugas_akhir set status = 'seminar_proposal' where id = '50000000-0000-0000-0000-000000000001'$$,
                           'status skripsi/tesis dipakai untuk disertasi');

select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.harus_gagal($$insert into sipintas.ujian (tugas_akhir_id, tahap) values ('50000000-0000-0000-0000-000000000001','komprehensif')$$,
                           'admin skripsi membuat ujian disertasi');
select pg_temp.sebagai('afiat@ugm.ac.id');

-- ---------- 2. Ujian Komprehensif: Promotor & Ko-Promotor 1 otomatis ----------
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
values ('60000000-0000-0000-0000-000000000001', '50000000-0000-0000-0000-000000000001', 'komprehensif', '2026-11-25');
do $$ begin
  assert (select orang_id from sipintas.penguji where ujian_id = '60000000-0000-0000-0000-000000000001' and peran = 'promotor') = pg_temp.dosen('TAD'), 'promotor';
  assert (select orang_id from sipintas.penguji where ujian_id = '60000000-0000-0000-0000-000000000001' and peran = 'kopromotor1') = pg_temp.dosen('PBS'), 'ko1';
  assert not exists (select 1 from sipintas.penguji where ujian_id = '60000000-0000-0000-0000-000000000001' and peran = 'kopromotor2'), 'ko2 kosong';
  raise notice 'OK  Promotor & Ko-Promotor 1 otomatis dari pembimbing; Ko-Promotor 2 kosong';
end $$;
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('60000000-0000-0000-0000-000000000001','ketua', pg_temp.dosen('TAD'))$$,
                           'Promotor sekaligus Ketua Sidang');
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('60000000-0000-0000-0000-000000000001','penguji1', pg_temp.dosen('HRT'))$$,
                           'peran Penguji 1 di Ujian Komprehensif');
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('60000000-0000-0000-0000-000000000001','pembahas2', pg_temp.dosen('HRT'))$$,
                           'Pembahas 2 di Ujian Komprehensif (hanya Pembahas 1)');
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('60000000-0000-0000-0000-000000000001','kopromotor2', pg_temp.dosen('HRT'))$$,
                           'Ko-Promotor 2 diisi bukan pembimbing urutan 3');
insert into sipintas.penguji values
  ('60000000-0000-0000-0000-000000000001', 'ketua',     pg_temp.dosen('NRW')),
  ('60000000-0000-0000-0000-000000000001', 'pembahas1', pg_temp.dosen('HST'));
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('60000000-0000-0000-0000-000000000001','pembahas1', pg_temp.dosen('NRW'))$$,
                           'satu orang dua peran');

-- ---------- 3. Penilaian (angka Miranty di sheet) ----------
select pg_temp.sebagai(pg_temp.email('NRW'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000001', '{"1":80,"2":80}', true, null,
  '{"komentar":"Latar belakang kuat","saran":"Perjelas kebaruan","rekomendasi_hasil":"lulus_perbaikan"}');
select pg_temp.harus_gagal($$select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000001','{"1":80,"2":80}', false)$$,
                           'mengubah nilai yang sudah terkirim');
select pg_temp.sebagai(pg_temp.email('TAD'));
select pg_temp.harus_gagal($$select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000001','{"1":80,"2":78}', true, null, '{"rekomendasi_hasil":"diterima"}')$$,
                           'rekomendasi hasil yang tidak berlaku');
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000001', '{"1":80,"2":78}', true);
select pg_temp.sebagai(pg_temp.email('PBS'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000001', '{"1":81,"2":80}', true);
select pg_temp.sebagai('afiat@ugm.ac.id');
do $$ begin
  assert (select nilai_ujian from sipintas.v_nilai_ujian where ujian_id = '60000000-0000-0000-0000-000000000001') is null,
         'belum lengkap → kosong';
  raise notice 'OK  nilai tahap kosong selama ada penguji yang belum mengirim';
end $$;
select pg_temp.sebagai(pg_temp.email('HST'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000001', '{"1":82,"2":79}', true, null, '{"komentar":"Pembahas"}');
do $$ begin
  assert (select count(*) from sipintas.penilaian where ujian_id = '60000000-0000-0000-0000-000000000001') = 1, 'pembahas hanya lihat miliknya';
  assert (select komentar from sipintas.v_penguji where ujian_id = '60000000-0000-0000-0000-000000000001' and peran = 'ketua') is null,
         'komentar ketua tersembunyi bagi pembahas';
  raise notice 'OK  pembahas hanya melihat nilai & komentarnya sendiri';
end $$;
select pg_temp.sebagai(pg_temp.email('NRW'));
do $$ begin
  assert (select count(*) from sipintas.penilaian where ujian_id = '60000000-0000-0000-0000-000000000001') = 4, 'ketua lihat 4';
  assert (select komentar from sipintas.v_penguji where ujian_id = '60000000-0000-0000-0000-000000000001' and peran = 'pembahas1') = 'Pembahas',
         'ketua lihat komentar pembahas';
  -- (80 + 79 + 80,5 + 80,5) / 4 = 80
  assert (select nilai_ujian from sipintas.v_nilai_ujian where ujian_id = '60000000-0000-0000-0000-000000000001') = 80, 'rerata 80';
  assert (select label_peran_saya from sipintas.v_kartu_ujian where ujian_id = '60000000-0000-0000-0000-000000000001') = 'Ketua Sidang', 'label';
  raise notice 'OK  Ketua Sidang melihat 4 nilai & komentar; rerata = (80 + 79 + 80,5 + 80,5)/4 = 80,00';
end $$;

-- ---------- 4. Berita acara ----------
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.harus_gagal($$select sipintas.simpan_berita_acara('60000000-0000-0000-0000-000000000001','09:00','11:00','Ruang Sidang 1','lulus')$$,
                           'pembahas mengisi BA');
select pg_temp.sebagai(pg_temp.email('NRW'));
select pg_temp.harus_gagal($$select sipintas.simpan_berita_acara('60000000-0000-0000-0000-000000000001','09:00','11:00','Ruang Sidang 1','diterima')$$,
                           'hasil proposal skripsi di Ujian Komprehensif');
select sipintas.simpan_berita_acara('60000000-0000-0000-0000-000000000001', '09:00', '11:00', 'Ruang Sidang 1',
  'lulus_perbaikan_sidang', null, 'Perbaikan usulan dalam 1 bulan');
do $$ begin
  assert (select hasil from sipintas.ujian where id = '60000000-0000-0000-0000-000000000001') = 'lulus_perbaikan_sidang', 'hasil';
  raise notice 'OK  BA Ujian Komprehensif oleh Ketua Sidang (4 opsi hasil)';
end $$;

-- ---------- 5. Penguji eksternal (tamu) ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
select sipintas.tambah_tamu('Walter.Uji@TUM.de', 'Walter Uji', 'Prof. Dr. Walter Uji', 'TU München', current_date + 5) as tamu \gset
do $$ begin
  assert sipintas.tambah_tamu(pg_temp.email('HRT'), 'Harintaka') = pg_temp.dosen('HRT'), 'dosen';
  assert not exists (select 1 from core.tamu where orang_id = pg_temp.dosen('HRT')), 'dosen bukan tamu';
  assert exists (select 1 from core.orang where email = 'walter.uji@tum.de'), 'email huruf kecil';
  raise notice 'OK  tambah_tamu: email dinormalkan; dosen tidak dicatat sebagai tamu';
end $$;
select pg_temp.harus_gagal($$select sipintas.tambah_tamu('bukan-email', 'X')$$, 'email tamu tidak valid');
select pg_temp.sebagai(pg_temp.email('YLK'));
select pg_temp.harus_gagal($$select sipintas.tambah_tamu('x@y.org', 'X')$$, 'dosen biasa menambah tamu');
select pg_temp.sebagai('afiat@ugm.ac.id');

-- Ujian Tertutup dengan penguji eksternal
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
values ('60000000-0000-0000-0000-000000000006', '50000000-0000-0000-0000-000000000001', 'tertutup', current_date + 40);
insert into sipintas.penguji values
  ('60000000-0000-0000-0000-000000000006', 'ketua',      pg_temp.dosen('NRW')),
  ('60000000-0000-0000-0000-000000000006', 'pembahas1',  pg_temp.dosen('HST')),
  ('60000000-0000-0000-0000-000000000006', 'eksternal1', :'tamu');
do $$ begin
  assert (select berlaku_sampai from core.tamu where orang_id = (select orang_id from core.tamu t join core.orang o on o.id = t.orang_id where o.email = 'walter.uji@tum.de'))
         = current_date + 70, 'masa berlaku diperpanjang';
  raise notice 'OK  akses tamu otomatis diperpanjang s.d. tanggal ujian + 30 hari';
end $$;
select pg_temp.sebagai('walter.uji@tum.de');
do $$ begin
  assert (select (sipintas.saya() ->> 'tamu')::boolean), 'saya().tamu';
  assert (select count(*) from sipintas.v_kartu_ujian where peran_saya is not null) = 1, 'tamu hanya 1 kartu penilaian';
  assert (select label_peran_saya from sipintas.v_kartu_ujian where peran_saya is not null) = 'Penguji Eksternal 1', 'label tamu';
  assert (select count(*) from sipintas.penilaian) = 0, 'tamu tidak melihat nilai orang lain';
  assert (select count(*) from sipintas.tugas_akhir) = 1, 'tamu hanya 1 TA';
  raise notice 'OK  penguji eksternal hanya melihat ujian yang ia uji';
end $$;
select pg_temp.harus_gagal($$select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000001','{"1":80,"2":80}', true)$$,
                           'tamu menilai ujian yang bukan miliknya');
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000006', '{"1":85,"2":86,"3":84,"4":85}', true, null,
  '{"komentar":"Very good","alasan_penolakan":"","rekomendasi_hasil":"lulus"}');
reset role;
update core.tamu set berlaku_sampai = current_date - 1 where orang_id = :'tamu';
set role authenticated;
select pg_temp.sebagai('walter.uji@tum.de');
do $$ begin
  assert sipintas.saya() is null, 'tamu kedaluwarsa';
  assert (select count(*) from sipintas.v_kartu_ujian) = 0, 'kedaluwarsa tidak lihat apa pun';
  raise notice 'OK  tamu kedaluwarsa tidak bisa melihat apa pun';
end $$;
reset role;
do $$ begin
  assert public.hook_cek_pengguna_mydtgd('{"user":{"email":"walter.uji@tum.de"}}') ? 'error', 'hook menolak tamu kedaluwarsa';
  raise notice 'OK  hook pendaftaran menolak tamu kedaluwarsa';
end $$;
update core.tamu set berlaku_sampai = current_date + 70 where orang_id = :'tamu';
set role authenticated;

-- ---------- 6. Ko-Promotor 2 ditambahkan kemudian (promotor eksternal) ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
values ('60000000-0000-0000-0000-000000000002', '50000000-0000-0000-0000-000000000001', 'seminar1', '2026-12-01');
select sipintas.tambah_tamu('kopro.uji@uni.ac.id', 'Kopro Uji', null, 'Universitas Lain', '2027-12-31') as kopro \gset
insert into sipintas.pembimbing values ('50000000-0000-0000-0000-000000000001', 3, :'kopro');
do $$ begin
  assert (select count(*) from sipintas.penguji where peran = 'kopromotor2' and ujian_id in
          ('60000000-0000-0000-0000-000000000002','60000000-0000-0000-0000-000000000006')) = 2, 'ko2 masuk ujian terbuka';
  raise notice 'OK  pembimbing urutan 3 → Ko-Promotor 2 otomatis masuk ujian yang masih terbuka';
end $$;
delete from sipintas.pembimbing where tugas_akhir_id = '50000000-0000-0000-0000-000000000001' and urutan = 3;
do $$ begin
  assert not exists (select 1 from sipintas.penguji where peran = 'kopromotor2' and ujian_id = '60000000-0000-0000-0000-000000000002'),
         'ko2 dihapus';
  raise notice 'OK  pembimbing dihapus → slotnya di ujian terbuka ikut dihapus';
end $$;

-- ---------- 7. Kelayakan Naskah + BA Rapat ----------
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
values ('60000000-0000-0000-0000-000000000004', '50000000-0000-0000-0000-000000000001', 'kelayakan', '2027-03-01');
insert into sipintas.penguji values
  ('60000000-0000-0000-0000-000000000004', 'ketua',    pg_temp.dosen('LSH')),
  ('60000000-0000-0000-0000-000000000004', 'penguji1', pg_temp.dosen('HRT')),
  ('60000000-0000-0000-0000-000000000004', 'penguji2', pg_temp.dosen('YLK'));
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('60000000-0000-0000-0000-000000000004','promotor', pg_temp.dosen('TAD'))$$,
                           'Promotor sebagai penilai Kelayakan');
select pg_temp.sebagai(pg_temp.email('HRT'));
select pg_temp.harus_gagal($$select sipintas.simpan_rapat('60000000-0000-0000-0000-000000000004','pendahuluan','2027-02-20','09:00','10:00',null,'Layak dilanjutkan',null)$$,
                           'anggota tim penilai mengisi BA rapat');
select pg_temp.sebagai(pg_temp.email('LSH'));
select sipintas.simpan_rapat('60000000-0000-0000-0000-000000000004', 'pendahuluan', '2027-02-20', '09:00', '10:00', 'Ruang Sidang 2',
  'Naskah dapat dinilai', null);
select sipintas.simpan_rapat('60000000-0000-0000-0000-000000000004', 'pleno', '2027-03-01', '13:00', '14:00', 'Ruang Sidang 2',
  'Naskah dan publikasi layak diujikan', 'Revisi minor bab 4');
select pg_temp.harus_gagal($$select sipintas.simpan_rapat('60000000-0000-0000-0000-000000000006','pleno',null,null,null,null,'x',null)$$,
                           'BA rapat pada Ujian Tertutup');
do $$ begin
  assert (select count(*) from sipintas.rapat where ujian_id = '60000000-0000-0000-0000-000000000004') = 2, '2 BA rapat';
  raise notice 'OK  BA Rapat Pendahuluan & Pleno oleh Ketua Tim Penilai';
end $$;
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000004', '{"1":80,"2":86,"3":87,"4":88,"5":78}', true);   -- 83,80
select pg_temp.sebagai(pg_temp.email('HRT'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000004', '{"1":80,"2":80,"3":80,"4":80,"5":80}', true);   -- 80
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000004', '{"1":76,"2":77,"3":78,"4":79,"5":80}', true);   -- 78

-- ---------- 8. Publikasi ke-1 & ke-2 (tim penilai boleh berbeda) ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
insert into sipintas.ujian (id, tugas_akhir_id, tahap, ke, tanggal) values
  ('60000000-0000-0000-0000-000000000051', '50000000-0000-0000-0000-000000000001', 'publikasi', 1, '2027-03-01'),
  ('60000000-0000-0000-0000-000000000052', '50000000-0000-0000-0000-000000000001', 'publikasi', 2, '2027-03-01');
select pg_temp.harus_gagal($$insert into sipintas.ujian (tugas_akhir_id, tahap, ke) values ('50000000-0000-0000-0000-000000000001','seminar2',2)$$,
                           'nomor ke-2 untuk tahap selain publikasi');
insert into sipintas.penguji values
  ('60000000-0000-0000-0000-000000000051', 'ketua',    pg_temp.dosen('LSH')),
  ('60000000-0000-0000-0000-000000000051', 'penguji1', pg_temp.dosen('HRT')),
  ('60000000-0000-0000-0000-000000000051', 'penguji2', pg_temp.dosen('YLK')),
  ('60000000-0000-0000-0000-000000000052', 'ketua',    pg_temp.dosen('HRT')),
  ('60000000-0000-0000-0000-000000000052', 'penguji1', pg_temp.dosen('RAN')),
  ('60000000-0000-0000-0000-000000000052', 'penguji2', pg_temp.dosen('YLK'));
select sipintas.simpan_publikasi('50000000-0000-0000-0000-000000000001', 'jurnal_nasional', 'diterima', 'Jurnal Uji',
  'https://drive.google.com/pub1', null, 1::smallint, 'Publikasi Pertama');
select pg_temp.sebagai(pg_temp.email('RAN'));
select pg_temp.harus_gagal($$select sipintas.simpan_publikasi('50000000-0000-0000-0000-000000000001','jurnal_nasional','diterima','X',null,null,1::smallint)$$,
                           'penilai publikasi ke-2 mengubah publikasi ke-1');
select sipintas.simpan_publikasi('50000000-0000-0000-0000-000000000001', 'jurnal_terakreditasi', 'dipublikasikan', 'Jurnal Sinta',
  'https://drive.google.com/pub2', null, 2::smallint, 'Publikasi Kedua');
select pg_temp.sebagai('afiat@ugm.ac.id');
do $$ begin
  assert (select saran_skor_tempat from sipintas.v_publikasi where tugas_akhir_id = '50000000-0000-0000-0000-000000000001' and ke = 1) = 85,
         'jurnal nasional diterima disertasi = 85 (tesis 80)';
  assert (select saran_skor_tempat from sipintas.v_publikasi where tugas_akhir_id = '50000000-0000-0000-0000-000000000001' and ke = 2) = 95,
         'terakreditasi dipublikasikan = 95';
  assert (select judul from sipintas.v_kartu_ujian where ujian_id = '60000000-0000-0000-0000-000000000052') = 'Publikasi Kedua', 'judul kartu';
  assert (select skor from sipintas.skor_tempat_publikasi where jenis_ta = 'tesis' and jenis_publikasi = 'jurnal_nasional' and status_publikasi = 'diterima') = 80,
         'skor tesis tidak berubah';
  raise notice 'OK  saran nilai tempat publikasi disertasi (85 / 95) terpisah dari tesis (80)';
end $$;
select pg_temp.sebagai(pg_temp.email('LSH'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000051', '{"1":80,"2":85,"3":80,"4":83}', true);   -- 82
select pg_temp.sebagai(pg_temp.email('HRT'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000051', '{"1":80,"2":85,"3":80,"4":79}', true);   -- 81
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000052', '{"1":90,"2":95,"3":90,"4":89}', true);   -- 91
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000051', '{"1":80,"2":85,"3":80,"4":75}', true);   -- 80
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000052', '{"1":88,"2":95,"3":88,"4":89}', true);   -- 90
select pg_temp.sebagai(pg_temp.email('RAN'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000052', '{"1":86,"2":95,"3":86,"4":89}', true);   -- 89

-- ---------- 9. Kinerja: penilai = tim promotor (otomatis) ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
values ('60000000-0000-0000-0000-000000000008', '50000000-0000-0000-0000-000000000001', 'kinerja', '2027-05-01');
do $$ begin
  assert (select count(*) from sipintas.penguji where ujian_id = '60000000-0000-0000-0000-000000000008') = 2, 'kinerja otomatis 2 penilai';
  raise notice 'OK  panel Kinerja terisi otomatis (Promotor + Ko-Promotor)';
end $$;
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('60000000-0000-0000-0000-000000000008','ketua', pg_temp.dosen('NRW'))$$,
                           'Ketua di tahap Kinerja');
select pg_temp.sebagai(pg_temp.email('TAD'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000008', '{"1":45}', true);
select pg_temp.sebagai(pg_temp.email('PBS'));
select sipintas.kirim_nilai('60000000-0000-0000-0000-000000000008', '{"1":49}', true);

-- ---------- 10. Rekap disertasi ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
do $$
declare r record;
begin
  select * into r from sipintas.v_rekap_disertasi where tugas_akhir_id = '50000000-0000-0000-0000-000000000001';
  assert r.nilai_komprehensif = 80 and r.huruf_komprehensif = 'A', 'komprehensif 80 A';
  assert r.nilai_kelayakan = 80.6 and r.huruf_kelayakan = 'A', 'kelayakan (83,8 + 80 + 78)/3 = 80,60';
  -- publikasi 1 = (82+81+80)/3 = 81; publikasi 2 = (91+90+89)/3 = 90 → 85,5
  assert r.nilai_publikasi = 85.5 and r.jumlah_publikasi = 2, 'publikasi rata-rata 2 naskah';
  assert r.nilai_kinerja = 47 and r.huruf_kinerja is null, 'kinerja 47 → tanpa huruf';
  assert r.nilai_seminar1 is null and r.nilai_tertutup is null, 'belum dinilai';
  assert r.komponen_lengkap = 4, 'komponen lengkap 4';
  raise notice 'OK  rekap: komprehensif 80 (A) · kelayakan 80,60 (A) · publikasi 85,50 (2 naskah) · kinerja 47 (-) · 4/8 komponen';
end $$;
select pg_temp.sebagai(pg_temp.email('HST'));
do $$ begin
  assert (sipintas.ringkasan_nilai('50000000-0000-0000-0000-000000000001') ->> 'nilai_komprehensif')::numeric = 80, 'ringkasan';
  raise notice 'OK  ringkasan_nilai disertasi untuk pembahas';
end $$;

-- ---------- 11. Batas akses ----------
select pg_temp.sebagai('madeandi@ugm.ac.id');
do $$ begin
  assert (select count(*) from sipintas.tugas_akhir where jenis = 'disertasi') = 0, 'pemantau tesis tidak lihat disertasi';
  raise notice 'OK  pemantau tesis tidak melihat disertasi';
end $$;
select pg_temp.sebagai(pg_temp.email('CAR'));
do $$ begin
  assert (select count(*) from sipintas.v_rekap_disertasi) = 0, 'dosen lain';
  raise notice 'OK  dosen yang tidak terlibat tidak melihat disertasi';
end $$;
select pg_temp.sebagai('afiat@ugm.ac.id');
select pg_temp.harus_gagal($$select sipintas.simpan_publikasi(t.id, 'jurnal_terakreditasi', 'diterima', 'X')
                             from sipintas.tugas_akhir t where t.jenis = 'tesis' limit 1$$,
                           'jenis publikasi khusus disertasi dipakai di tesis');
update sipintas.peran_tahap set label = 'x';
reset role;
do $$ begin
  assert not exists (select 1 from sipintas.peran_tahap where label = 'x'), 'referensi tidak berubah';
  raise notice 'OK  admin tidak bisa mengubah referensi peran (superadmin saja)';
end $$;
\echo 'SEMUA UJI DISERTASI LULUS'
