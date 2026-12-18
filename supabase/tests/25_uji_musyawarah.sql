-- =====================================================================
-- Uji SIPINTAS Skripsi · musyawarah nilai seminar akhir (migrasi 20261208003000).
-- DB uji: db_lengkap.sh + migrasi 20261122* … 20261208* (termasuk 20261208003200: hanya Ketua Sidang). Berhenti pada kegagalan pertama.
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
create or replace function pg_temp.skor(n int, v numeric) returns jsonb language sql as
$$ select jsonb_object_agg(i::text, v) from generate_series(1, n) i $$;
grant execute on all functions in schema pg_temp to authenticated;

-- ---------- persiapan: 3 skripsi; proposal sudah final & selesai; seminar akhir dijadwalkan ----------
-- pembimbing (= Ketua Sidang) HST; penguji YLK (P1) & CAR (P2)
set role authenticated;
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ declare m uuid; t uuid; i int; begin
  for i in 1..3 loop
    m := sipintas.tambah_mahasiswa(format('23/58810%s/TK/5810%s', i, i), 'Uji Musyawarah ' || i, null);
    insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal, judul_akhir)
    values (('c0000000-0000-0000-0000-00000000000' || i)::uuid, 'skripsi', m, 'seminar_proposal', 'Proposal ' || i, 'Judul Skripsi ' || i) returning id into t;
    insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (t, 1, pg_temp.dosen('HST'));
    insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal) values (('d0000000-0000-0000-0000-00000000000' || i)::uuid, t, 'proposal', current_date - 60);
    insert into sipintas.penguji (ujian_id, peran, orang_id) values
      (('d0000000-0000-0000-0000-00000000000' || i)::uuid, 'penguji1', pg_temp.dosen('YLK')),
      (('d0000000-0000-0000-0000-00000000000' || i)::uuid, 'penguji2', pg_temp.dosen('CAR'));
  end loop;
end $$;
-- proposal: tidak bermusyawarah → kirim langsung terkunci
select pg_temp.sebagai(pg_temp.email('HST'));
select sipintas.kirim_nilai(('d0000000-0000-0000-0000-00000000000' || i)::uuid, pg_temp.skor(7, 80), true) from generate_series(1, 3) i;
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai(('d0000000-0000-0000-0000-00000000000' || i)::uuid, pg_temp.skor(7, 78), true) from generate_series(1, 3) i;
select pg_temp.sebagai(pg_temp.email('CAR'));
select sipintas.kirim_nilai(('d0000000-0000-0000-0000-00000000000' || i)::uuid, pg_temp.skor(7, 76), true) from generate_series(1, 3) i;
reset role;
do $$ begin
  assert (select count(*) from sipintas.penilaian where ujian_id::text like 'd0000000%' and dikunci) = 9, 'proposal langsung terkunci';
  raise notice 'OK  seminar proposal (tidak bermusyawarah): kirim = langsung terkunci';
end $$;
update sipintas.ujian set status = 'selesai', hasil = 'diterima' where id::text like 'd0000000%';
update sipintas.tugas_akhir set status = 'seminar_akhir' where id::text like 'c0000000%';
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
select ('e0000000-0000-0000-0000-00000000000' || i)::uuid, ('c0000000-0000-0000-0000-00000000000' || i)::uuid, 'akhir', current_date from generate_series(1, 3) i;
insert into sipintas.penguji (ujian_id, peran, orang_id)
select ('e0000000-0000-0000-0000-00000000000' || i)::uuid, x.peran, pg_temp.dosen(x.k)
from generate_series(1, 3) i, (values ('penguji1','YLK'), ('penguji2','CAR')) x(peran, k);

-- ---------- 1. seminar akhir: kirim = terkirim, belum dikunci; masih bisa diubah & dikirim ulang ----------
set role authenticated;
select pg_temp.sebagai(pg_temp.email('YLK'));
do $$ declare r jsonb; begin
  r := sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(12, 70), true);
  assert (r ->> 'menunggu_musyawarah')::boolean and not (r ->> 'final')::boolean, r::text;
  assert (select terkirim and not dikunci from sipintas.v_penguji where ujian_id = 'e0000000-0000-0000-0000-000000000001' and peran = 'penguji1'), 'terkirim, belum dikunci';
end $$;
-- autosave mengubah isian setelah dikirim (transaksi lain) → tidak lagi "terkirim"
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(12, 74), false);
do $$ begin
  assert not (select terkirim from sipintas.v_penguji where ujian_id = 'e0000000-0000-0000-0000-000000000001' and peran = 'penguji1'), 'diubah → belum terkirim';
end $$;
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(12, 74), true);     -- kirim ulang
do $$ begin
  assert (select terkirim and nilai = 74 from sipintas.v_penguji where ujian_id = 'e0000000-0000-0000-0000-000000000001' and peran = 'penguji1'), 'kirim ulang';
  raise notice 'OK  seminar akhir: kirim → terkirim (belum dikunci); ubah → perlu kirim ulang; kirim ulang diterima';
end $$;
select pg_temp.sebagai(pg_temp.email('CAR'));
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(12, 72), true);
select pg_temp.sebagai(pg_temp.email('HST'));
do $$ declare r jsonb; begin
  r := sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001');
  assert not (r ->> 'lengkap')::boolean, 'ketua belum kirim';
  assert (r ->> 'boleh_sepakati')::boolean and (r ->> 'perlu_musyawarah')::boolean, r::text;
end $$;
select pg_temp.harus_gagal($$select sipintas.musyawarah_sepakati('e0000000-0000-0000-0000-000000000001', 'x', true)$$, 'kunci sebelum 3 nilai terkirim');
-- ketua (pembimbing) memberi nilai jauh lebih tinggi → peringatan
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(12, 88), true);
select sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001') as r \gset
\echo ringkasan: :r
do $$ declare r jsonb; begin
  r := sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001');
  assert (r ->> 'lengkap')::boolean, 'lengkap';
  -- proposal (2*80+78+76)/4 = 78.5; akhir (2*88+74+72)/4 = 80.5; nilai akhir (78.5 + 3*80.5)/4 = 80 → A
  assert (r -> 'tahapan' -> 0 ->> 'na')::numeric = 78.5 and (r -> 'tahapan' -> 1 ->> 'na')::numeric = 80.5, r::text;
  assert (r ->> 'nilai_akhir')::numeric = 80 and r ->> 'huruf' = 'A', r::text;
  assert (r -> 'tahapan' -> 0 ->> 'tanggal') = (current_date - 60)::text, 'tanggal proposal';
  assert exists (select 1 from jsonb_array_elements(r -> 'peringatan') e where e ->> 'jenis' = 'pembimbing' and e ->> 'tingkat' = 'tinggi'
                 and e ->> 'tahap' = 'akhir'), 'peringatan pembimbing: ' || (r -> 'peringatan')::text;
  assert exists (select 1 from jsonb_array_elements(r -> 'peringatan') e where e ->> 'jenis' = 'selisih' and e ->> 'tingkat' = 'tinggi'), 'selisih 16 = tinggi';
  assert not exists (select 1 from jsonb_array_elements(r -> 'peringatan') e where e ->> 'tahap' = 'proposal' and e ->> 'jenis' = 'selisih'
                     and (e ->> 'selisih')::numeric < 5), 'selisih < 5 tidak diperingatkan';
  raise notice 'OK  pernyataan: proposal 78,50; akhir 80,50; nilai akhir 80,00 (A); peringatan selisih & pembimbing lebih tinggi';
end $$;
select sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001') ->> 'versi' as versi \gset
-- penguji lain tidak boleh mengunci; pemantau boleh melihat
select pg_temp.sebagai(pg_temp.email('YLK'));
select pg_temp.harus_gagal(format($$select sipintas.musyawarah_sepakati('e0000000-0000-0000-0000-000000000001', %L, true)$$, :'versi'), 'penguji 1 mengunci');
select pg_temp.harus_gagal($$select sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001')$$, 'penguji 1 membuka pernyataan (tugas Ketua Sidang saja)');
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.musyawarah_sepakati('e0000000-0000-0000-0000-000000000001', %L, true)$$, :'versi'), 'admin mengunci lewat pernyataan');
select pg_temp.sebagai(pg_temp.email('RAN'));
select pg_temp.harus_gagal($$select sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001')$$, 'dosen lain melihat pernyataan');
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
do $$ begin assert (sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001') ->> 'lengkap')::boolean
  and not (sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001') ->> 'boleh_sepakati')::boolean; end $$;
select pg_temp.harus_gagal(format($$select sipintas.musyawarah_sepakati('e0000000-0000-0000-0000-000000000001', %L, true)$$, :'versi'), 'pemantau mengunci');

-- ---------- 2. Ketua: peringatan wajib dicentang; versi harus sama ----------
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.harus_gagal(format($$select sipintas.musyawarah_sepakati('e0000000-0000-0000-0000-000000000001', %L, false)$$, :'versi'), 'ada peringatan tanpa centang dibahas');
-- penguji 2 mengubah & mengirim ulang setelah pernyataan dibuka → versi lama ditolak
select pg_temp.sebagai(pg_temp.email('CAR'));
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(12, 80), true);
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.harus_gagal(format($$select sipintas.musyawarah_sepakati('e0000000-0000-0000-0000-000000000001', %L, true)$$, :'versi'), 'nilai berubah setelah pernyataan dibuka');
select sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001') ->> 'versi' as versi \gset
do $$ declare r jsonb; begin
  r := sipintas.musyawarah_sepakati('e0000000-0000-0000-0000-000000000001', (sipintas.musyawarah_ringkasan('e0000000-0000-0000-0000-000000000001') ->> 'versi'), true, 'Selisih dibahas; pembimbing menjelaskan.');
  assert (r ->> 'dikunci')::int = 3, r::text;
  assert (select count(*) from sipintas.penilaian where ujian_id = 'e0000000-0000-0000-0000-000000000001' and dikunci) = 3, 'tiga terkunci';
  assert (select cara = 'ketua' and selisih_dibahas from sipintas.musyawarah_nilai where ujian_id = 'e0000000-0000-0000-0000-000000000001'), 'catatan musyawarah';
  assert (select nilai_ujian from sipintas.v_nilai_ujian where ujian_id = 'e0000000-0000-0000-0000-000000000001') = 82.5, 'nilai ujian (2*88+74+80)/4';
  assert (select huruf from sipintas.v_rekap where tugas_akhir_id = 'c0000000-0000-0000-0000-000000000001') = (r ->> 'huruf'), 'huruf rekap = pernyataan';
  assert (select disepakati_at is not null from sipintas.v_kartu_ujian where ujian_id = 'e0000000-0000-0000-0000-000000000001'), 'kartu: disepakati_at';
  raise notice 'OK  Ketua menyepakati → 3 nilai terkunci, bukti musyawarah tersimpan, rekap = pernyataan (%)', r ->> 'huruf';
end $$;
select pg_temp.sebagai(pg_temp.email('YLK'));
select pg_temp.harus_gagal($$select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000001', pg_temp.skor(12, 90), true)$$, 'ubah nilai setelah disepakati');
do $$ begin
  assert (select (u ->> 'musyawarah') is not null from jsonb_array_elements(sipintas.previu_nilai('e0000000-0000-0000-0000-000000000001') -> 'ujian') u
          where u ->> 'tahap' = 'akhir'), 'previu memuat info musyawarah';
end $$;

-- ---------- 3. tutup otomatis 24 jam: nilai terkirim (belum disepakati) ikut dikunci ----------
select pg_temp.sebagai(pg_temp.email('HST'));
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000002', pg_temp.skor(12, 80), true);
select sipintas.simpan_berita_acara('e0000000-0000-0000-0000-000000000002', '08:00', '10:00', 'Ruang Sidang 1', 'lulus');
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000002', pg_temp.skor(12, 79), true);
select pg_temp.sebagai(pg_temp.email('CAR'));
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000002', pg_temp.skor(12, 78), true);
reset role;
do $$ begin
  assert (select count(*) from private.ujian_siap_tutup('skripsi') where ujian_id = 'e0000000-0000-0000-0000-000000000002') = 1, 'terkirim dihitung siap';
end $$;
alter table sipintas.penilaian disable trigger trg_upd;
update sipintas.penilaian set dikirim_at = now() - interval '25 hours', updated_at = now() - interval '25 hours'
 where ujian_id = 'e0000000-0000-0000-0000-000000000002';
alter table sipintas.penilaian enable trigger trg_upd;
do $$ begin
  perform private.tutup_ujian_otomatis('skripsi');
  assert (select status = 'selesai' and dikunci from sipintas.ujian where id = 'e0000000-0000-0000-0000-000000000002'), 'ditutup otomatis';
  assert (select count(*) from sipintas.penilaian where ujian_id = 'e0000000-0000-0000-0000-000000000002' and dikunci) = 3, 'nilai ikut dikunci';
  assert (select cara from sipintas.musyawarah_nilai where ujian_id = 'e0000000-0000-0000-0000-000000000002') = 'otomatis', 'cara otomatis';
  assert (select nilai_ujian from sipintas.v_nilai_ujian where ujian_id = 'e0000000-0000-0000-0000-000000000002') is not null, 'nilai ujian terhitung';
  raise notice 'OK  tutup otomatis (24 jam + BA): nilai terkirim ikut dikunci, tercatat "otomatis"';
end $$;

-- ---------- 4. admin "Kunci semua nilai": nilai terkirim ikut dikunci; draf tidak ----------
set role authenticated;
select pg_temp.sebagai(pg_temp.email('HST'));
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000003', pg_temp.skor(12, 81), true);
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000003', pg_temp.skor(12, 80), false);    -- hanya draf
select pg_temp.sebagai('helmy@ugm.ac.id');
update sipintas.ujian set dikunci = true where id = 'e0000000-0000-0000-0000-000000000003';
reset role;
do $$ begin
  assert (select dikunci from sipintas.penilaian where ujian_id = 'e0000000-0000-0000-0000-000000000003' and peran = 'ketua'), 'terkirim dikunci';
  assert not (select dikunci from sipintas.penilaian where ujian_id = 'e0000000-0000-0000-0000-000000000003' and peran = 'penguji1'), 'draf tidak dikunci';
  assert (select cara from sipintas.musyawarah_nilai where ujian_id = 'e0000000-0000-0000-0000-000000000003') = 'admin', 'cara admin';
  raise notice 'OK  admin mengunci ujian: nilai terkirim ikut dikunci (draf tidak), tercatat "admin"';
end $$;

-- ---------- 5. aturan bisa dimatikan superadmin; input admin atas nama tetap langsung terkunci ----------
set role authenticated;
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ declare n int; begin
  update sipintas.aturan_musyawarah set aktif = false where jenis = 'skripsi'; get diagnostics n = row_count;
  assert n = 0, 'admin skripsi tidak bisa mengubah aturan';
end $$;
reset role;
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal, percobaan)
values ('e0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-000000000003', 'akhir', current_date, 2);
insert into sipintas.penguji (ujian_id, peran, orang_id) values
  ('e0000000-0000-0000-0000-000000000009', 'penguji1', pg_temp.dosen('YLK')), ('e0000000-0000-0000-0000-000000000009', 'penguji2', pg_temp.dosen('CAR'));
set role authenticated;
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ declare r jsonb; begin
  r := sipintas.kirim_nilai('e0000000-0000-0000-0000-000000000009', pg_temp.skor(12, 75), true, 'penguji1');
  assert (r ->> 'final')::boolean and not (r ->> 'menunggu_musyawarah')::boolean, 'input admin langsung terkunci';
  raise notice 'OK  input admin atas nama penguji tetap langsung terkunci; aturan hanya bisa diubah superadmin';
end $$;
reset role;
\echo SELESAI 25_uji_musyawarah: semua lulus
