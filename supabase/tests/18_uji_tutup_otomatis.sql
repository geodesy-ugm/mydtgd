-- =====================================================================
-- Uji SIPINTAS · tutup ujian otomatis (migrasi 20261202000100).
-- DB uji: db_lengkap.sh + migrasi 20261122* … 20261202*. Berhenti pada kegagalan pertama.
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

-- ujian lama hasil impor yang semua nilainya sudah masuk ikut ditutup pada jalan pertama
select count(*) as n_lama from private.ujian_siap_tutup('skripsi') \gset
\echo ujian lama siap ditutup: :n_lama

-- ---------- persiapan: 3 skripsi, seminar proposal, penguji YLK/CAR, pembimbing HST/RAN/DAT ----------
set role authenticated;
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ declare m uuid; t uuid; i int; pb text[] := array['HST','RAN','DAT']; begin
  for i in 1..3 loop
    m := sipintas.tambah_mahasiswa(format('23/59910%s/TK/5910%s', i, i), 'Uji Tutup ' || i, null);
    insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal)
    values (('a0000000-0000-0000-0000-00000000000' || i)::uuid, 'skripsi', m, 'seminar_proposal', 'Judul ' || i) returning id into t;
    insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (t, 1, pg_temp.dosen(pb[i]));
    insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal) values (('b0000000-0000-0000-0000-00000000000' || i)::uuid, t, 'proposal', current_date);
    insert into sipintas.penguji (ujian_id, peran, orang_id) values
      (('b0000000-0000-0000-0000-00000000000' || i)::uuid, 'penguji1', pg_temp.dosen('YLK')),
      (('b0000000-0000-0000-0000-00000000000' || i)::uuid, 'penguji2', pg_temp.dosen('CAR'));
  end loop;
end $$;

-- semua penguji ujian 1 & 2 mengirim nilai final; ujian 3 hanya 2 penguji
select pg_temp.sebagai(pg_temp.email('HST'));
select sipintas.kirim_nilai('b0000000-0000-0000-0000-000000000001', '{"1":80,"2":80,"3":80,"4":80,"5":80,"6":80,"7":80}', true);
select pg_temp.sebagai(pg_temp.email('RAN'));
select sipintas.kirim_nilai('b0000000-0000-0000-0000-000000000002', '{"1":82,"2":82,"3":82,"4":82,"5":82,"6":82,"7":82}', true);
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai(('b0000000-0000-0000-0000-00000000000' || i)::uuid, '{"1":78,"2":78,"3":78,"4":78,"5":78,"6":78,"7":78}', true) from generate_series(1, 3) i;
select pg_temp.sebagai(pg_temp.email('CAR'));
select sipintas.kirim_nilai(('b0000000-0000-0000-0000-00000000000' || i)::uuid, '{"1":76,"2":76,"3":76,"4":76,"5":76,"6":76,"7":76}', true) from generate_series(1, 3) i;

-- ---------- 1. belum 24 jam → tidak ditutup ----------
reset role;
do $$ begin
  assert private.tutup_ujian_otomatis('skripsi') >= 0;
  assert (select status from sipintas.ujian where id = 'b0000000-0000-0000-0000-000000000001') = 'dijadwalkan', 'belum 24 jam';
  assert (select count(*) from private.ujian_siap_tutup('skripsi') where ujian_id::text like 'b0000000%') = 2, 'ujian 3 (2 penguji) tidak masuk daftar';
  raise notice 'OK  belum lewat 24 jam / nilai belum lengkap → tetap terbuka';
end $$;

-- mundurkan waktu kirim 25 jam (simulasi)
update sipintas.penilaian set dikirim_at = now() - interval '25 hours' where ujian_id::text like 'b0000000%';

-- ---------- 2. lewat 24 jam tetapi BA belum diisi → tertahan ----------
set role authenticated;
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');                       -- pemantau boleh memicu cek
do $$ declare r jsonb; begin
  r := sipintas.tutup_otomatis_cek('skripsi');
  assert (select status from sipintas.ujian where id = 'b0000000-0000-0000-0000-000000000001') = 'dijadwalkan', 'BA kosong → tidak ditutup';
  assert (select (e ->> 'tertahan')::boolean from jsonb_array_elements(r -> 'menunggu') e where e ->> 'ujian_id' = 'b0000000-0000-0000-0000-000000000001'), 'tertahan: ' || r::text;
  assert (r -> 'aturan' ->> 'wajib_ba')::boolean, 'aturan wajib_ba';
  raise notice 'OK  lewat 24 jam tanpa hasil BA → tertahan (ditandai "BA belum diisi")';
end $$;
select pg_temp.sebagai(pg_temp.email('RAN'));
select pg_temp.harus_gagal($$select sipintas.tutup_otomatis_cek('skripsi')$$, 'dosen biasa memicu cek');

-- ---------- 3. ketua mengisi BA → ditutup & dikunci ----------
select pg_temp.sebagai(pg_temp.email('HST'));
select sipintas.simpan_berita_acara('b0000000-0000-0000-0000-000000000001', '08:00', '09:00', 'Ruang Sidang 1', 'diterima_perbaikan');
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ declare r jsonb; begin
  r := sipintas.tutup_otomatis_cek('skripsi');
  assert (r ->> 'ditutup')::int >= 1, 'ditutup: ' || r::text;
  assert (select status || '|' || dikunci || '|' || (ditutup_otomatis_at is not null) from sipintas.ujian
          where id = 'b0000000-0000-0000-0000-000000000001') = 'selesai|true|true', 'status selesai, dikunci, tercatat otomatis';
  assert (select status from sipintas.ujian where id = 'b0000000-0000-0000-0000-000000000002') = 'dijadwalkan', 'ujian 2 (BA kosong) tetap terbuka';
  raise notice 'OK  BA terisi → otomatis Selesai & dikunci';
end $$;
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.harus_gagal($$select sipintas.simpan_berita_acara('b0000000-0000-0000-0000-000000000001', '08:00', '09:00', 'R1', 'diterima')$$, 'ubah BA setelah dikunci');

-- ---------- 4. tanpa syarat BA (wajib_ba=false, superadmin) ----------
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
update sipintas.tutup_otomatis set wajib_ba = false where jenis = 'skripsi';
select pg_temp.sebagai('helmy@ugm.ac.id');
update sipintas.tutup_otomatis set jeda = interval '1 hour' where jenis = 'skripsi';   -- RLS: 0 baris
do $$ begin
  assert (select jeda from sipintas.tutup_otomatis where jenis = 'skripsi') = interval '24 hours', 'admin biasa tidak bisa mengubah aturan';
  perform sipintas.tutup_otomatis_cek('skripsi');
  assert (select status from sipintas.ujian where id = 'b0000000-0000-0000-0000-000000000002') = 'selesai', 'wajib_ba=false → ditutup';
  assert (select status from sipintas.ujian where id = 'b0000000-0000-0000-0000-000000000003') = 'dijadwalkan', 'ujian 3 (nilai belum lengkap) tetap terbuka';
  raise notice 'OK  aturan tanpa syarat BA; nilai belum lengkap tidak ditutup';
end $$;

-- ---------- 5. nonaktif → tidak ada yang ditutup ----------
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
update sipintas.tutup_otomatis set aktif = false, wajib_ba = true where jenis = 'skripsi';
reset role;
update sipintas.penilaian set dikirim_at = now() - interval '3 days' where ujian_id = 'b0000000-0000-0000-0000-000000000003';
do $$ begin
  assert private.tutup_ujian_otomatis() = 0, 'nonaktif → 0';
  raise notice 'OK  aturan nonaktif → tidak ada yang ditutup';
end $$;
update sipintas.tutup_otomatis set aktif = true where jenis = 'skripsi';
\echo SEMUA UJI TUTUP OTOMATIS LULUS
