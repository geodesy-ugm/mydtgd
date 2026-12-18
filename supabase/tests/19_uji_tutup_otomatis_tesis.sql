-- =====================================================================
-- Uji SIPINTAS Tesis · tutup ujian otomatis (migrasi 20261202000200).
-- DB uji: db_lengkap.sh + migrasi 20261122* … 20261202*. Berhenti pada kegagalan pertama.
-- Tesis A: proposal + seminar tesis + naskah publikasi, ketiga penilai mengirim nilai final.
-- Tesis B: proposal, hanya 2 dari 3 penilai → tidak pernah ditutup otomatis.
-- Tesis C: proposal lengkap tetapi admin menutup manual lebih dulu.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, false) $$;
create or replace function pg_temp.dosen(k text) returns uuid language sql as
$$ select orang_id from core.dosen where kode_dosen = k $$;
create or replace function pg_temp.email(k text) returns text language sql as
$$ select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = k $$;
create or replace function pg_temp.skor(n int, v int) returns jsonb language sql as
$$ select jsonb_object_agg(i::text, v) from generate_series(1, n) i $$;
create or replace function pg_temp.harus_gagal(sql text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql; exception when others then raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return; end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

-- sisa uji sebelumnya
delete from sipintas.tugas_akhir where id::text like 'c0000000%';
delete from core.mahasiswa where nim like '25/59920_/PTK/1792_';
delete from core.orang where email like 'uji.tutup.tesis%@mail.ugm.ac.id';

do $$ begin
  assert (select jeda = interval '24 hours' and aktif and wajib_ba from sipintas.tutup_otomatis where jenis = 'tesis'), 'aturan tesis 24 jam';
  raise notice 'OK  aturan tesis: aktif, 24 jam, wajib hasil BA (kecuali naskah publikasi)';
end $$;
select count(*) as n_lama from private.ujian_siap_tutup('tesis') \gset
\echo ujian tesis lama yang siap ditutup saat migrasi: :n_lama

-- ---------- persiapan (sebagai pemilik DB): 3 tesis, Pembimbing RAN/HRT/BKC, Ketua TAD, Anggota HST ----------
do $$ declare m uuid; t uuid; i int; pb text[] := array['RAN','HRT','BKC']; begin
  for i in 1..3 loop
    insert into core.orang (email, nama) values (format('uji.tutup.tesis%s@mail.ugm.ac.id', i), 'Uji Tutup Tesis ' || i) returning id into m;
    insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi) values (m, format('25/59920%s/PTK/1792%s', i, i), 2025, 'S2', 'Magister Teknik Geomatika');
    insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal)
    values (('c0000000-0000-0000-0000-00000000000' || i)::uuid, 'tesis', m, 'seminar_proposal', 'Judul tesis ' || i) returning id into t;
    insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (t, 1, pg_temp.dosen(pb[i]));
    insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal) values (('d0000000-0000-0000-0000-00000000000' || i)::uuid, t, 'proposal', current_date);
    insert into sipintas.penguji (ujian_id, peran, orang_id) values
      (('d0000000-0000-0000-0000-00000000000' || i)::uuid, 'ketua', pg_temp.dosen('TAD')),
      (('d0000000-0000-0000-0000-00000000000' || i)::uuid, 'penguji1', pg_temp.dosen('HST'));
  end loop;
  -- tesis A juga seminar tesis → ujian naskah publikasi dibuat otomatis (jadwal & tim sama)
  update sipintas.tugas_akhir set status = 'seminar_akhir', judul_akhir = 'Judul tesis 1' where id = 'c0000000-0000-0000-0000-000000000001';
  insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal) values ('e0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', 'akhir', current_date);
  insert into sipintas.penguji (ujian_id, peran, orang_id) values
    ('e0000000-0000-0000-0000-000000000001', 'ketua', pg_temp.dosen('TAD')),
    ('e0000000-0000-0000-0000-000000000001', 'penguji1', pg_temp.dosen('HST'));
  assert (select count(*) from sipintas.penguji g join sipintas.ujian u on u.id = g.ujian_id
          where u.tugas_akhir_id = 'c0000000-0000-0000-0000-000000000001' and u.tahap = 'publikasi') = 3, 'panel publikasi ikut seminar tesis';
  assert (select orang_id from sipintas.penguji where ujian_id = 'd0000000-0000-0000-0000-000000000001' and peran = 'penguji2') = pg_temp.dosen('RAN'), 'pembimbing otomatis penguji2';
  raise notice 'OK  persiapan: 3 tesis, Pembimbing otomatis Penguji 2, ujian publikasi dibuat otomatis';
end $$;
select id as pub from sipintas.ujian where tugas_akhir_id = 'c0000000-0000-0000-0000-000000000001' and tahap = 'publikasi' \gset

-- ---------- kirim nilai final ----------
select pg_temp.email('TAD') as e_tad, pg_temp.email('HST') as e_hst, pg_temp.email('RAN') as e_ran, pg_temp.email('BKC') as e_bkc \gset
set role authenticated;
select pg_temp.sebagai(:'e_tad');
select sipintas.kirim_nilai(('d0000000-0000-0000-0000-00000000000' || i)::uuid, pg_temp.skor(10, 80), true) from generate_series(1, 3) i;
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(9, 80), true);
select sipintas.kirim_nilai(:'pub', pg_temp.skor(10, 82), true);
select pg_temp.sebagai(:'e_hst');
select sipintas.kirim_nilai(('d0000000-0000-0000-0000-00000000000' || i)::uuid, pg_temp.skor(10, 78), true) from generate_series(1, 3) i;
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(9, 78), true);
select sipintas.kirim_nilai(:'pub', pg_temp.skor(10, 80), true);
select pg_temp.sebagai(:'e_ran');                       -- pembimbing tesis A: ketiga tahap
select sipintas.kirim_nilai('d0000000-0000-0000-0000-000000000001', pg_temp.skor(10, 84), true);
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(9, 84), true);
select sipintas.kirim_nilai(:'pub', pg_temp.skor(10, 85), true);
select pg_temp.sebagai(:'e_bkc');                       -- pembimbing tesis C (tesis B: pembimbing HRT belum menilai)
select sipintas.kirim_nilai('d0000000-0000-0000-0000-000000000003', pg_temp.skor(10, 81), true);
reset role;

-- ---------- 1. belum 24 jam → tidak ada yang ditutup ----------
do $$ begin
  perform private.tutup_ujian_otomatis('tesis');
  assert (select count(*) from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
          where t.id::text like 'c0000000%' and u.status = 'selesai') = 0, 'belum 24 jam';
  assert (select count(*) from private.ujian_siap_tutup('tesis') where tugas_akhir_id::text like 'c0000000%') = 4,
    'siap: proposal A & C, seminar tesis A, publikasi A (proposal B baru 2 nilai)';
  raise notice 'OK  belum lewat 24 jam → tetap terbuka; nilai belum lengkap (2 dari 3) tidak masuk daftar';
end $$;

-- ---------- 2. admin menutup tesis C secara manual sebelum 24 jam ----------
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
update sipintas.ujian set status = 'selesai', dikunci = true where id = 'd0000000-0000-0000-0000-000000000003';
reset role;

-- mundurkan waktu kirim 25 jam (simulasi lewat jeda)
update sipintas.penilaian set dikirim_at = now() - interval '25 hours'
 where ujian_id in (select u.id from sipintas.ujian u where u.tugas_akhir_id::text like 'c0000000%');

-- ---------- 3. lewat 24 jam: publikasi ditutup; proposal & seminar tesis menunggu hasil BA ----------
set role authenticated;
select pg_temp.sebagai('madeandi@ugm.ac.id');                       -- pemantau tesis boleh memicu cek
do $$ declare r jsonb; v_pub uuid; begin
  r := sipintas.tutup_otomatis_cek('tesis');
  select id into v_pub from sipintas.ujian where tugas_akhir_id = 'c0000000-0000-0000-0000-000000000001' and tahap = 'publikasi';
  assert (r ->> 'ditutup')::int >= 1, 'ada yang ditutup: ' || r::text;
  assert (select status = 'selesai' and dikunci and ditutup_otomatis_at is not null from sipintas.ujian where id = v_pub),
    'naskah publikasi: selesai + dikunci otomatis tanpa BA';
  assert (select bool_and(dikunci) from sipintas.penilaian where ujian_id = v_pub), 'nilai publikasi terkunci';
  assert (select status from sipintas.ujian where id = 'd0000000-0000-0000-0000-000000000001') = 'dijadwalkan', 'proposal A: BA kosong → tidak ditutup';
  assert (select status from sipintas.ujian where id = 'e0000000-0000-0000-0000-000000000001') = 'dijadwalkan', 'seminar tesis A: BA kosong → tidak ditutup';
  assert (select (e ->> 'tertahan')::boolean from jsonb_array_elements(r -> 'menunggu') e where e ->> 'ujian_id' = 'e0000000-0000-0000-0000-000000000001'), 'tertahan';
  assert (select ditutup_otomatis_at is null from sipintas.ujian where id = 'd0000000-0000-0000-0000-000000000003'), 'tesis C ditutup admin, bukan otomatis';
  assert (select status from sipintas.ujian where id = 'd0000000-0000-0000-0000-000000000002') = 'dijadwalkan', 'tesis B: nilai belum lengkap';
  raise notice 'OK  lewat 24 jam: naskah publikasi ditutup & dikunci otomatis (tanpa BA); proposal & seminar tesis tertahan "BA belum diisi"';
  raise notice 'OK  ujian yang sudah ditutup admin tidak disentuh; nilai belum lengkap tidak ditutup';
end $$;
select pg_temp.sebagai(:'e_hst');
select pg_temp.harus_gagal($$select sipintas.tutup_otomatis_cek('tesis')$$, 'dosen biasa memicu cek tesis');
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.harus_gagal($$select sipintas.tutup_otomatis_cek('tesis')$$, 'admin skripsi memicu cek tesis');

-- ---------- 4. ketua mengisi BA → ditutup pada putaran berikutnya (seperti pg_cron) ----------
select pg_temp.sebagai(:'e_tad');
select sipintas.simpan_berita_acara('d0000000-0000-0000-0000-000000000001', '08:00', '10:00', 'Ruang Sidang 1', 'diterima_perbaikan');
select sipintas.simpan_berita_acara('e0000000-0000-0000-0000-000000000001', '13:00', '15:00', 'Ruang Sidang 1', 'lulus_perbaikan');
reset role;
do $$ declare n int; begin
  n := private.tutup_ujian_otomatis();                         -- tanpa jenis = yang dipanggil job pg_cron
  assert n >= 2, 'putaran cron menutup 2 ujian, dapat ' || n;
  assert (select bool_and(status = 'selesai' and dikunci and ditutup_otomatis_at is not null) from sipintas.ujian
          where id in ('d0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001')), 'proposal & seminar tesis A ditutup';
  assert (select hasil from sipintas.ujian where id = 'e0000000-0000-0000-0000-000000000001') = 'lulus_perbaikan', 'hasil BA tetap';
  assert (select count(*) from private.ujian_siap_tutup('tesis') where tugas_akhir_id::text like 'c0000000%') = 0, 'tidak ada lagi yang menunggu';
  -- status tesis tidak diubah otomatis (tetap oleh admin)
  assert (select status from sipintas.tugas_akhir where id = 'c0000000-0000-0000-0000-000000000001') = 'seminar_akhir', 'status tesis tetap';
  raise notice 'OK  hasil BA diisi → proposal & seminar tesis ditutup & dikunci otomatis; status tesis tidak diubah';
end $$;

-- ---------- 5. setelah dikunci: penguji tidak bisa mengubah nilai; admin masih bisa membuka kunci ----------
set role authenticated;
select pg_temp.sebagai(:'e_hst');
select pg_temp.harus_gagal($$select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(9, 90), true)$$, 'ubah nilai setelah ditutup otomatis');
reset role;

-- ---------- 6. skripsi tidak berubah: tahap skripsi tetap menunggu BA ----------
do $$ begin
  assert (select count(*) from sipintas.opsi_hasil where jenis = 'skripsi' and tahap in ('proposal','akhir')) = 7, 'skripsi: kedua tahap punya opsi hasil → tetap menunggu BA';
  raise notice 'OK  skripsi tetap menunggu hasil BA di kedua tahap';
end $$;

-- bersihkan data uji
delete from sipintas.tugas_akhir where id::text like 'c0000000%';
delete from core.mahasiswa where nim like '25/59920_/PTK/1792_';
delete from core.orang where email like 'uji.tutup.tesis%@mail.ugm.ac.id';
\echo SEMUA UJI TUTUP OTOMATIS TESIS LULUS
