-- =====================================================================
-- Uji SIPINTAS Tesis - pendaftaran Google Form kolom L-S (18 Des 2026, migrasi 20261218000200_tesis_mbr_jalur.sql)
-- Jalur Mahasiswa (Reguler/MBR), Jalur/Status/Nama jurnal-konferensi Publikasi 1 & 2, Judul Artikel Naskah 2
--   -> tugas_akhir.program, jumlah_naskah, sipintas.publikasi ke 1/2 (+ peringatan syarat MBR).
-- DB uji: db_lengkap.sh + semua migrasi 20261122* ... 20261218*. Berhenti pada kegagalan pertama.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, false) $$;
create or replace function pg_temp.ta(n text) returns uuid language sql as
$$ select t.id from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = n and t.jenis = 'tesis' $$;
create or replace function pg_temp.pub(ta uuid, k int) returns uuid language sql as
$$ select u.id from sipintas.ujian u where u.tugas_akhir_id = ta and u.tahap = 'publikasi' and u.ke = k and u.status <> 'dibatalkan' $$;
create or replace function pg_temp.bersih() returns void language plpgsql as $$ begin
  delete from sipintas.pendaftaran where nim_asli like '25/59950_/PTK/1795_';
  delete from sipintas.tugas_akhir t using core.mahasiswa m where m.orang_id = t.mahasiswa_id and m.nim like '25/59950_/PTK/1795_';
  delete from core.mahasiswa where nim like '25/59950_/PTK/1795_';
  delete from core.orang where email like 'uji.jalur%@mail.ugm.ac.id';
end $$;
select pg_temp.bersih();

-- ---------- 1. kotak masuk: kolom L-S tersimpan ----------
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
do $$ declare h jsonb; begin
  h := sipintas.ta_impor_pendaftaran('tesis', 'proposal', jsonb_build_array(
    jsonb_build_object('tahap', 'proposal', 'waktu', '2026-12-01T09:00:00+07:00', 'nim', '25/599501/PTK/17951', 'nama', 'Uji Jalur Satu',
      'email', 'uji.jalur1@mail.ugm.ac.id', 'pembimbing', 'Dr. Ruli Andaru (RAN)', 'judul', 'Proposal Jalur Satu', 'jalur_mahasiswa', 'MBR')));
  assert (h ->> 'baru')::int = 1, 'proposal: ' || h::text;
  h := sipintas.ta_impor_pendaftaran('tesis', 'akhir', jsonb_build_array(
    -- MBR, 2 prosiding konferensi internasional
    jsonb_build_object('waktu', '2026-12-10T09:00:00+07:00', 'nim', '25/599501/PTK/17951', 'nama', 'Uji Jalur Satu',
      'email', 'uji.jalur1@mail.ugm.ac.id', 'pembimbing', 'Dr. Ruli Andaru (RAN)', 'judul', 'Tesis Jalur Satu',
      'judul_artikel', 'Artikel Konferensi A', 'jalur_mahasiswa', 'MBR',
      'jalur_publikasi1', 'Konferensi Internasional', 'status_publikasi1', 'Accepted', 'nama_publikasi1', 'ICGG 2026',
      'jalur_publikasi2', 'Konferensi Internasional', 'status_publikasi2', 'Submitted', 'nama_publikasi2', 'ISPRS Geospatial Week',
      'judul_artikel2', 'Artikel Konferensi B'),
    -- MBR, jurnal nasional Sinta 1-2 (tidak sesuai syarat MBR -> peringatan, 1 naskah)
    jsonb_build_object('waktu', '2026-12-10T10:00:00+07:00', 'nim', '25/599502/PTK/17952', 'nama', 'Uji Jalur Dua',
      'email', 'uji.jalur2@mail.ugm.ac.id', 'pembimbing', 'Dr. Ruli Andaru (RAN)', 'judul', 'Tesis Jalur Dua',
      'judul_artikel', 'Artikel Jurnal Dua', 'jalur_mahasiswa', 'MBR',
      'jalur_publikasi1', 'Jurnal Nasional (Sinta 1 - Sinta 2)', 'status_publikasi1', 'Submitted', 'nama_publikasi1', 'Jurnal Geodesi'),
    -- Reguler, isian publikasi 2 diabaikan
    jsonb_build_object('waktu', '2026-12-10T11:00:00+07:00', 'nim', '25/599503/PTK/17953', 'nama', 'Uji Jalur Tiga',
      'email', 'uji.jalur3@mail.ugm.ac.id', 'pembimbing', 'Dr. Ruli Andaru (RAN)', 'judul', 'Tesis Jalur Tiga',
      'judul_artikel', 'Artikel Reguler', 'jalur_mahasiswa', 'Reguler',
      'jalur_publikasi1', 'Jurnal Nasional (Sinta 5 - Sinta 6)', 'status_publikasi1', 'Accepted', 'nama_publikasi1', 'Jurnal Sinta 6',
      'jalur_publikasi2', 'Konferensi Nasional', 'judul_artikel2', 'Tidak dipakai'),
    -- MBR, konferensi nasional + internasional (peringatan)
    jsonb_build_object('waktu', '2026-12-10T12:00:00+07:00', 'nim', '25/599504/PTK/17954', 'nama', 'Uji Jalur Empat',
      'email', 'uji.jalur4@mail.ugm.ac.id', 'pembimbing', 'Dr. Ruli Andaru (RAN)', 'judul', 'Tesis Jalur Empat',
      'jalur_mahasiswa', 'MBR', 'jalur_publikasi1', 'Konferensi Nasional', 'status_publikasi1', 'Accepted', 'nama_publikasi1', 'Semnas X',
      'jalur_publikasi2', 'Konferensi Internasional', 'status_publikasi2', 'Accepted', 'nama_publikasi2', 'ICX'),
    -- pilihan gabungan "Sinta 3 - Sinta 6": jenis tidak ditebak, peringatan
    jsonb_build_object('waktu', '2026-12-10T14:00:00+07:00', 'nim', '25/599506/PTK/17956', 'nama', 'Uji Jalur Enam',
      'email', 'uji.jalur6@mail.ugm.ac.id', 'pembimbing', 'Dr. Ruli Andaru (RAN)', 'judul', 'Tesis Jalur Enam',
      'judul_artikel', 'Artikel Sinta Gabungan', 'jalur_mahasiswa', 'Reguler',
      'jalur_publikasi1', 'Jurnal Nasional (Sinta 3 - Sinta 6)', 'status_publikasi1', 'Accepted', 'nama_publikasi1', 'Jurnal X'),
    -- data form lama (tanpa kolom L-S): tetap seperti sebelumnya
    jsonb_build_object('waktu', '2026-12-10T13:00:00+07:00', 'nim', '25/599505/PTK/17955', 'nama', 'Uji Jalur Lima',
      'email', 'uji.jalur5@mail.ugm.ac.id', 'pembimbing', 'Dr. Ruli Andaru (RAN)', 'judul', 'Tesis Jalur Lima', 'judul_artikel', 'Artikel Lama')));
  assert (h ->> 'baru')::int = 6, 'akhir: ' || h::text;
end $$;
do $$ declare v record; begin
  select * into v from sipintas.v_pendaftaran where nim_asli = '25/599501/PTK/17951' and tahap = 'akhir';
  assert v.jalur_mahasiswa = 'MBR' and v.publikasi_form -> '1' ->> 'jalur' = 'Konferensi Internasional'
     and v.publikasi_form -> '2' ->> 'nama' = 'ISPRS Geospatial Week' and v.publikasi_form -> '2' ->> 'judul' = 'Artikel Konferensi B',
     'kolom L-S tersimpan: ' || coalesce(v.publikasi_form::text, 'null');
  assert (select publikasi_form from sipintas.v_pendaftaran where nim_asli = '25/599505/PTK/17955') is null
     and (select jalur_mahasiswa from sipintas.v_pendaftaran where nim_asli = '25/599505/PTK/17955') is null, 'form lama: kolom baru kosong';
  raise notice 'OK  kotak masuk menyimpan Jalur Mahasiswa & data publikasi 1/2 (form lama tetap diterima)';
end $$;

-- ---------- 2. proses proposal: program MBR ----------
do $$ declare h jsonb; begin
  h := sipintas.ta_proses_pendaftaran(array(select id from sipintas.pendaftaran where nim_asli = '25/599501/PTK/17951' and tahap = 'proposal'));
  assert h -> 0 ->> 'aksi' = 'dibuat', h::text;
  assert (select (program, jumlah_naskah) = ('mbr', 1::smallint) from sipintas.tugas_akhir where id = pg_temp.ta('25/599501/PTK/17951')), 'proposal MBR: program mbr, 1 naskah (jalur belum diisi)';
  raise notice 'OK  proposal MBR -> program MBR (jalur publikasi belum diketahui: 1 naskah) · %', h -> 0 ->> 'catatan';
end $$;

-- ---------- 3. proses seminar tesis ----------
do $$ declare h jsonb; z jsonb; t1 uuid := pg_temp.ta('25/599501/PTK/17951'); begin
  h := sipintas.ta_proses_pendaftaran(array(select id from sipintas.pendaftaran where nim_asli like '25/59950_/PTK/1795_' and tahap = 'akhir' and status = 'baru'));
  for z in select * from jsonb_array_elements(h) loop raise notice '   % % · % · %', z ->> 'nim', z ->> 'aksi', z ->> 'pesan', z ->> 'catatan'; end loop;
  assert (select count(*) from jsonb_array_elements(h) e where e ->> 'aksi' = 'galat') = 0, 'tanpa galat';
  -- 1: MBR konferensi
  assert (select (program, jumlah_naskah) = ('mbr', 2::smallint) from sipintas.tugas_akhir where id = t1), 'MBR konferensi: 2 naskah';
  assert (select (judul, jenis_publikasi, status_publikasi, nama_venue) = ('Artikel Konferensi A', 'konferensi_internasional', 'diterima', 'ICGG 2026')
          from sipintas.publikasi where tugas_akhir_id = t1 and ke = 1), 'publikasi 1';
  assert (select (judul, jenis_publikasi, status_publikasi, nama_venue) = ('Artikel Konferensi B', 'konferensi_internasional', 'submitted', 'ISPRS Geospatial Week')
          from sipintas.publikasi where tugas_akhir_id = t1 and ke = 2), 'publikasi 2';
  -- 2: MBR jurnal Sinta 1-2 -> 1 naskah + peringatan
  assert (select (program, jumlah_naskah) = ('mbr', 1::smallint) from sipintas.tugas_akhir where id = pg_temp.ta('25/599502/PTK/17952')), 'MBR jurnal: 1 naskah';
  assert (select jenis_publikasi from sipintas.publikasi where tugas_akhir_id = pg_temp.ta('25/599502/PTK/17952') and ke = 1) = 'jurnal_sinta_1_2', 'Sinta 1-2';
  assert (select hasil from sipintas.pendaftaran where nim_asli = '25/599502/PTK/17952') like '%jurnal internasional bereputasi%', 'peringatan jurnal MBR';
  -- 3: Reguler, publikasi 2 diabaikan
  assert (select (program, jumlah_naskah) = ('reguler', 1::smallint) from sipintas.tugas_akhir where id = pg_temp.ta('25/599503/PTK/17953')), 'Reguler';
  assert (select jenis_publikasi from sipintas.publikasi where tugas_akhir_id = pg_temp.ta('25/599503/PTK/17953') and ke = 1) = 'jurnal_sinta_5_6', 'Sinta 5-6 -> sinta_5_6';
  -- 6: Sinta 3 - Sinta 6 (gabungan) -> jenis kosong + peringatan, data lain tetap tercatat
  assert (select jenis_publikasi is null and status_publikasi = 'diterima' and judul = 'Artikel Sinta Gabungan'
          from sipintas.publikasi where tugas_akhir_id = pg_temp.ta('25/599506/PTK/17956') and ke = 1), 'Sinta 3-6: jenis dikosongkan';
  assert (select hasil from sipintas.pendaftaran where nim_asli = '25/599506/PTK/17956') like '%belum dapat ditentukan%Sinta 3-4 atau Sinta 5-6%', 'peringatan Sinta 3-6';
  assert not exists (select 1 from sipintas.publikasi where tugas_akhir_id = pg_temp.ta('25/599503/PTK/17953') and ke = 2), 'Reguler: tanpa publikasi 2';
  assert (select hasil from sipintas.pendaftaran where nim_asli = '25/599503/PTK/17953') like '%publikasi 2 di form diabaikan%', 'peringatan Reguler';
  -- 4: MBR konferensi nasional -> peringatan
  assert (select jumlah_naskah from sipintas.tugas_akhir where id = pg_temp.ta('25/599504/PTK/17954')) = 2, 'MBR konferensi nasional: tetap 2 naskah';
  assert (select hasil from sipintas.pendaftaran where nim_asli = '25/599504/PTK/17954') like '%konferensi internasional bereputasi%', 'peringatan prosiding MBR';
  -- 5: form lama
  assert (select (program, jumlah_naskah) = ('reguler', 1::smallint) from sipintas.tugas_akhir where id = pg_temp.ta('25/599505/PTK/17955'))
     and (select judul from sipintas.publikasi where tugas_akhir_id = pg_temp.ta('25/599505/PTK/17955') and ke = 1) = 'Artikel Lama', 'form lama';
  raise notice 'OK  proses seminar tesis: program, jumlah naskah, data publikasi 1/2, Sinta 5-6 / Sinta 3-6 dan peringatan syarat MBR';
end $$;

-- ---------- 4. penjadwalan: naskah 2 hanya untuk MBR konferensi ----------
insert into sipintas.ujian (tugas_akhir_id, tahap, tanggal, ruang)
select pg_temp.ta(n), 'akhir', current_date, 'Ruang Sidang 1' from unnest(array['25/599501/PTK/17951', '25/599502/PTK/17952']) n;
do $$ begin
  assert pg_temp.pub(pg_temp.ta('25/599501/PTK/17951'), 2) is not null, 'MBR konferensi: naskah 2 dibuat';
  assert pg_temp.pub(pg_temp.ta('25/599502/PTK/17952'), 1) is not null and pg_temp.pub(pg_temp.ta('25/599502/PTK/17952'), 2) is null, 'MBR jurnal: hanya naskah 1';
  raise notice 'OK  jadwal seminar tesis: MBR konferensi 2 naskah, MBR jurnal 1 naskah';
end $$;

-- ---------- 5. daftar ulang ganti jalur (konferensi -> jurnal internasional) sebelum dinilai ----------
do $$ declare h jsonb; t1 uuid := pg_temp.ta('25/599501/PTK/17951'); begin
  perform sipintas.ta_impor_pendaftaran('tesis', 'akhir', jsonb_build_array(
    jsonb_build_object('waktu', '2026-12-12T09:00:00+07:00', 'nim', '25/599501/PTK/17951', 'nama', 'Uji Jalur Satu',
      'pembimbing', 'RAN', 'judul', 'Tesis Jalur Satu', 'judul_artikel', 'Artikel Jurnal Internasional', 'jalur_mahasiswa', 'MBR',
      'jalur_publikasi1', 'Jurnal Internasional', 'status_publikasi1', 'Accepted', 'nama_publikasi1', 'Remote Sensing')));
  h := sipintas.ta_proses_pendaftaran(array(select id from sipintas.pendaftaran where nim_asli = '25/599501/PTK/17951' and tahap = 'akhir' and status = 'baru'));
  assert h -> 0 ->> 'aksi' = 'diperbarui', h::text;
  assert (select jumlah_naskah from sipintas.tugas_akhir where id = t1) = 1 and pg_temp.pub(t1, 2) is null, 'jalur jurnal: naskah 2 dihapus';
  assert (select (jenis_publikasi, nama_venue) = ('jurnal_internasional', 'Remote Sensing') from sipintas.publikasi where tugas_akhir_id = t1 and ke = 1), 'publikasi 1 diperbarui';
  raise notice 'OK  daftar ulang konferensi -> jurnal internasional: 1 naskah, Naskah Publikasi 2 (belum dinilai) dihapus';
end $$;
-- koreksi admin saat proses (p_ubah): jumlah naskah 2
do $$ declare h jsonb; v uuid; begin
  perform sipintas.ta_impor_pendaftaran('tesis', 'akhir', jsonb_build_array(
    jsonb_build_object('waktu', '2026-12-13T09:00:00+07:00', 'nim', '25/599502/PTK/17952', 'nama', 'Uji Jalur Dua',
      'pembimbing', 'RAN', 'judul', 'Tesis Jalur Dua', 'jalur_mahasiswa', 'MBR')));
  select id into v from sipintas.pendaftaran where nim_asli = '25/599502/PTK/17952' and status = 'baru';
  h := sipintas.ta_proses_pendaftaran(array[v], jsonb_build_object(v::text, jsonb_build_object('jumlah_naskah', 2)));
  assert (select jumlah_naskah from sipintas.tugas_akhir where id = pg_temp.ta('25/599502/PTK/17952')) = 2
     and pg_temp.pub(pg_temp.ta('25/599502/PTK/17952'), 2) is not null, 'koreksi admin: 2 naskah ' || h::text;
  raise notice 'OK  koreksi admin saat proses (jumlah_naskah) diterapkan';
end $$;
reset role;

select pg_temp.bersih();
\echo SEMUA UJI PENDAFTARAN JALUR TESIS LULUS
