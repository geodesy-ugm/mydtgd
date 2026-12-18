-- =====================================================================
-- Uji SIPINTAS Tesis - Magister by Research (MBR), migrasi 20261218000100_tesis_mbr.sql + 000200 (jalur publikasi).
-- DB uji: db_lengkap.sh + semua migrasi 20261122* ... 20261218*. Berhenti pada kegagalan pertama.
-- Tesis M (MBR jalur 2 prosiding konferensi): proposal + seminar tesis + naskah publikasi 1 & 2 (jadwal/tim bisa terpisah).
-- Tesis R (Reguler): hanya naskah publikasi 1 (perilaku lama); Reguler -> MBR konferensi -> Reguler.
-- Tesis J (MBR jalur 1 jurnal internasional): hanya naskah 1; jurnal -> konferensi -> jurnal.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, false) $$;
create or replace function pg_temp.dosen(k text) returns uuid language sql as
$$ select orang_id from core.dosen where kode_dosen = k $$;
create or replace function pg_temp.skor(n int, v int) returns jsonb language sql as
$$ select jsonb_object_agg(i::text, v) from generate_series(1, n) i $$;
create or replace function pg_temp.harus_gagal(sql text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql; exception when others then raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return; end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
create or replace function pg_temp.pub(t text, k int) returns uuid language sql as
$$ select id from sipintas.ujian where tugas_akhir_id = t::uuid and tahap = 'publikasi' and ke = k and status <> 'dibatalkan' order by percobaan desc limit 1 $$;
create or replace function pg_temp.panel(u uuid) returns text language sql as
$$ select string_agg(g.peran || '=' || d.kode_dosen, ',' order by g.peran) from sipintas.penguji g join core.dosen d on d.orang_id = g.orang_id where g.ujian_id = u $$;
grant execute on all functions in schema pg_temp to authenticated;

-- sisa uji sebelumnya
delete from sipintas.tugas_akhir where id::text like 'f1000000%';
delete from core.mahasiswa where nim like '25/59930_/PTK/1793_';
delete from core.orang where email like 'uji.mbr%@mail.ugm.ac.id';

select o.email as e_tad from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'TAD' \gset
select o.email as e_hst from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'HST' \gset
select o.email as e_ran from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'RAN' \gset
select o.email as e_ima from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'IMA' \gset

-- ---------- 0. kolom program ----------
do $$ begin
  assert (select count(*) from sipintas.tugas_akhir where program <> 'reguler') = 0, 'data lama semua Reguler';
  assert (select column_default from information_schema.columns where table_schema = 'sipintas' and table_name = 'tugas_akhir' and column_name = 'program') like '%reguler%', 'bawaan reguler';
  raise notice 'OK  kolom program: bawaan Reguler, semua data lama Reguler';
end $$;
select pg_temp.harus_gagal($$update sipintas.tugas_akhir set program = 'mbr' where id = (select id from sipintas.tugas_akhir where jenis = 'skripsi' limit 1)$$, 'program MBR untuk skripsi');
select pg_temp.harus_gagal($$update sipintas.tugas_akhir set program = 'xyz' where id = (select id from sipintas.tugas_akhir where jenis = 'tesis' limit 1)$$, 'program tidak dikenal');

-- ---------- persiapan: 3 tesis (Pembimbing RAN; Ketua TAD; Anggota HST) ----------
do $$ declare m uuid; i int; begin
  for i in 1..3 loop
    insert into core.orang (email, nama) values (format('uji.mbr%s@mail.ugm.ac.id', i), 'Uji MBR ' || i) returning id into m;
    insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi) values (m, format('25/59930%s/PTK/1793%s', i, i), 2025, 'S2', 'Magister Teknik Geomatika');
    insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal, program, jumlah_naskah)
    values (('f1000000-0000-0000-0000-00000000000' || i)::uuid, 'tesis', m, 'seminar_proposal', 'Judul MBR ' || i,
            case when i = 2 then 'reguler' else 'mbr' end, case when i = 1 then 2 else 1 end);
    insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (('f1000000-0000-0000-0000-00000000000' || i)::uuid, 1, pg_temp.dosen('RAN'));
  end loop;
end $$;

-- admin tesis menjadwalkan proposal & seminar tesis (seperti jadwal_batch / detail admin)
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal) values
  ('f2000000-0000-0000-0000-000000000001', 'f1000000-0000-0000-0000-000000000001', 'proposal', current_date - 30);
insert into sipintas.penguji (ujian_id, peran, orang_id) values
  ('f2000000-0000-0000-0000-000000000001', 'ketua', pg_temp.dosen('TAD')), ('f2000000-0000-0000-0000-000000000001', 'penguji1', pg_temp.dosen('HST'));
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal, jam_mulai, jam_selesai, ruang) values
  ('f3000000-0000-0000-0000-000000000001', 'f1000000-0000-0000-0000-000000000001', 'akhir', current_date, '09:00', '11:00', 'Ruang Sidang 1'),
  ('f3000000-0000-0000-0000-000000000002', 'f1000000-0000-0000-0000-000000000002', 'akhir', current_date, '13:00', '15:00', 'Ruang Sidang 2'),
  ('f3000000-0000-0000-0000-000000000003', 'f1000000-0000-0000-0000-000000000003', 'akhir', current_date, '15:00', '17:00', 'Ruang Sidang 3');
insert into sipintas.penguji (ujian_id, peran, orang_id) values
  ('f3000000-0000-0000-0000-000000000003', 'ketua', pg_temp.dosen('TAD')), ('f3000000-0000-0000-0000-000000000003', 'penguji1', pg_temp.dosen('HST')),
  ('f3000000-0000-0000-0000-000000000001', 'ketua', pg_temp.dosen('TAD')), ('f3000000-0000-0000-0000-000000000001', 'penguji1', pg_temp.dosen('HST')),
  ('f3000000-0000-0000-0000-000000000002', 'ketua', pg_temp.dosen('TAD')), ('f3000000-0000-0000-0000-000000000002', 'penguji1', pg_temp.dosen('HST'));
reset role;

-- ---------- 1. naskah publikasi dibuat otomatis ----------
do $$ begin
  assert pg_temp.pub('f1000000-0000-0000-0000-000000000001', 1) is not null and pg_temp.pub('f1000000-0000-0000-0000-000000000001', 2) is not null, 'MBR: naskah 1 & 2';
  assert pg_temp.pub('f1000000-0000-0000-0000-000000000002', 1) is not null and pg_temp.pub('f1000000-0000-0000-0000-000000000002', 2) is null, 'Reguler: hanya naskah 1';
  assert (select count(*) from sipintas.ujian u where u.tugas_akhir_id = 'f1000000-0000-0000-0000-000000000001' and u.tahap = 'publikasi'
          and (u.tanggal, u.jam_mulai, u.ruang) = (current_date, '09:00'::time, 'Ruang Sidang 1')) = 2, 'jadwal ikut seminar tesis';
  assert pg_temp.panel(pg_temp.pub('f1000000-0000-0000-0000-000000000001', 1)) = 'ketua=TAD,penguji1=HST,penguji2=RAN'
     and pg_temp.panel(pg_temp.pub('f1000000-0000-0000-0000-000000000001', 2)) = 'ketua=TAD,penguji1=HST,penguji2=RAN', 'tim ikut seminar tesis';
  assert pg_temp.pub('f1000000-0000-0000-0000-000000000003', 1) is not null and pg_temp.pub('f1000000-0000-0000-0000-000000000003', 2) is null, 'MBR jurnal: hanya naskah 1';
  raise notice 'OK  MBR konferensi: Naskah Publikasi 1 & 2 dibuat otomatis (jadwal & tim = seminar tesis); MBR jurnal & Reguler: hanya naskah 1';
end $$;
select pg_temp.pub('f1000000-0000-0000-0000-000000000001', 1) as p1, pg_temp.pub('f1000000-0000-0000-0000-000000000001', 2) as p2 \gset

-- ---------- 2. jadwal & tim terpisah ----------
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
update sipintas.ujian set tanggal = current_date + 7, ruang = 'Ruang Rapat' where id = :'p2';       -- admin memindah naskah 2
update sipintas.penguji set orang_id = pg_temp.dosen('IMA') where ujian_id = :'p2' and peran = 'penguji1';
update sipintas.ujian set tanggal = current_date + 1, jam_mulai = '10:00' where id = 'f3000000-0000-0000-0000-000000000001';   -- seminar tesis diundur
update sipintas.penguji set orang_id = pg_temp.dosen('YLK') where ujian_id = 'f3000000-0000-0000-0000-000000000001' and peran = 'ketua';
update sipintas.penguji set orang_id = pg_temp.dosen('LSH') where ujian_id = 'f3000000-0000-0000-0000-000000000001' and peran = 'penguji1';
reset role;
do $$ declare v1 uuid := pg_temp.pub('f1000000-0000-0000-0000-000000000001', 1); v2 uuid := pg_temp.pub('f1000000-0000-0000-0000-000000000001', 2); begin
  assert (select (tanggal, jam_mulai, ruang) = (current_date + 1, '10:00'::time, 'Ruang Sidang 1') from sipintas.ujian where id = v1), 'naskah 1 ikut jadwal baru';
  assert (select (tanggal, jam_mulai, ruang) = (current_date + 7, '10:00'::time, 'Ruang Rapat') from sipintas.ujian where id = v2), 'naskah 2: tanggal/ruang sendiri, jam (belum diubah) ikut';
  assert pg_temp.panel(v1) = 'ketua=YLK,penguji1=LSH,penguji2=RAN', 'naskah 1 ikut tim baru: ' || pg_temp.panel(v1);
  assert pg_temp.panel(v2) = 'ketua=YLK,penguji1=IMA,penguji2=RAN', 'naskah 2: ketua ikut, anggota tetap pilihan admin: ' || pg_temp.panel(v2);
  raise notice 'OK  jadwal/tim terpisah: perubahan seminar tesis hanya diteruskan ke isian naskah yang belum diubah admin';
end $$;

-- ---------- 3. penilaian & nilai akhir MBR ----------
set role authenticated;
select pg_temp.sebagai(:'e_tad');
select sipintas.kirim_nilai('f2000000-0000-0000-0000-000000000001', pg_temp.skor(10, 80), true);
select pg_temp.sebagai(:'e_hst');
select sipintas.kirim_nilai('f2000000-0000-0000-0000-000000000001', pg_temp.skor(10, 76), true);
select pg_temp.sebagai(:'e_ran');
select sipintas.kirim_nilai('f2000000-0000-0000-0000-000000000001', pg_temp.skor(10, 84), true);
select sipintas.kirim_nilai('f3000000-0000-0000-0000-000000000001', pg_temp.skor(9, 86), true);
select sipintas.kirim_nilai(:'p1', pg_temp.skor(10, 90), true);
select sipintas.kirim_nilai(:'p2', pg_temp.skor(10, 70), true);
-- data publikasi naskah 2 oleh penilainya
select sipintas.simpan_publikasi('f1000000-0000-0000-0000-000000000001', 'jurnal_sinta_1_2', 'diterima', 'Jurnal Uji', null, null, 2::smallint, 'Artikel kedua');
reset role;
select o.email as e_ylk from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'YLK' \gset
select o.email as e_lsh from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'LSH' \gset
set role authenticated;
select pg_temp.sebagai(:'e_ylk');
select sipintas.kirim_nilai('f3000000-0000-0000-0000-000000000001', pg_temp.skor(9, 82), true);
select sipintas.kirim_nilai(:'p1', pg_temp.skor(10, 80), true);
select pg_temp.sebagai(:'e_lsh');
select sipintas.kirim_nilai('f3000000-0000-0000-0000-000000000001', pg_temp.skor(9, 78), true);
select sipintas.kirim_nilai(:'p1', pg_temp.skor(10, 76), true);
select pg_temp.sebagai(:'e_ima');                              -- anggota naskah 2 (berbeda dari seminar)
select sipintas.kirim_nilai(:'p2', pg_temp.skor(10, 74), true);
reset role;
do $$ declare r record; begin
  select * into r from sipintas.v_rekap where tugas_akhir_id = 'f1000000-0000-0000-0000-000000000001';
  assert r.program = 'mbr' and r.nilai_publikasi1 = 84 and r.nilai_publikasi2 is null and r.nilai_publikasi is null and r.nilai_ta is null,
    'naskah 2 belum lengkap -> nilai publikasi & NA belum ada: ' || row_to_json(r)::text;
  raise notice 'OK  MBR: NA belum muncul selama Naskah Publikasi 2 belum lengkap (naskah 1 = 84,00)';
end $$;
set role authenticated;
select pg_temp.sebagai(:'e_ylk');
select sipintas.kirim_nilai(:'p2', pg_temp.skor(10, 78), true);
reset role;
do $$ declare r record; v_harap numeric; begin
  select * into r from sipintas.v_rekap where tugas_akhir_id = 'f1000000-0000-0000-0000-000000000001';
  -- proposal = .25*80 + .25*76 + .5*84 = 81 ; seminar = .25*82 + .25*78 + .5*86 = 83 ; pub1 = .25*80+.25*76+.5*90 = 84 ; pub2 = .25*78+.25*74+.5*70 = 73
  v_harap := round((2 * 81 + 5 * 83 + 1 * ((84 + 73) / 2.0)) / 8, 2);
  assert r.nilai_proposal = 81 and r.nilai_akhir = 83 and r.nilai_publikasi1 = 84 and r.nilai_publikasi2 = 73 and r.nilai_publikasi = 78.5,
    'nilai tahap: ' || row_to_json(r)::text;
  assert r.nilai_ta = v_harap and r.nilai_ta = 81.94 and r.huruf = 'A-', 'NA MBR = (2x81 + 5x83 + 1x78,5)/8 = 81,94 (A-): ' || r.nilai_ta || ' ' || r.huruf;
  raise notice 'OK  NA MBR = (2 x 81 + 5 x 83 + 1 x rata-rata(84; 73)=78,5) / 8 = 81,94 -> A-';
end $$;

-- ---------- 4. previu, ringkasan, rekap dosen ----------
set role authenticated;
select pg_temp.sebagai(:'e_ran');
do $$ declare p jsonb; rg jsonb; rk jsonb; begin
  p := sipintas.previu_nilai('f3000000-0000-0000-0000-000000000001');
  assert p ->> 'program' = 'mbr' and (p ->> 'jumlah_naskah')::int = 2, 'previu: program & jumlah naskah';
  assert (select count(*) from jsonb_array_elements(p -> 'ujian') e where e ->> 'tahap' = 'publikasi') = 2, 'previu: 2 naskah';
  assert (select string_agg(e ->> 'ke', ',' order by (e ->> 'ke')::int) from jsonb_array_elements(p -> 'ujian') e where e ->> 'tahap' = 'publikasi') = '1,2', 'previu: ke 1,2';
  rg := sipintas.ringkasan_nilai('f1000000-0000-0000-0000-000000000001');
  assert rg ->> 'program' = 'mbr' and (rg ->> 'nilai_publikasi1')::numeric = 84 and (rg ->> 'nilai_publikasi2')::numeric = 73
     and (rg ->> 'nilai_publikasi')::numeric = 78.5 and (rg ->> 'nilai_ta')::numeric = 81.94, 'ringkasan: ' || rg::text;
  rk := sipintas.rekap_saya('tesis');
  assert (select (e ->> 'nilai_publikasi2')::numeric from jsonb_array_elements(rk) e where e ->> 'tugas_akhir_id' = 'f1000000-0000-0000-0000-000000000001') = 73, 'rekap dosen memuat naskah 2';
  raise notice 'OK  previu_nilai (4 komponen), ringkasan_nilai, rekap_saya memuat Naskah Publikasi 1 & 2';
end $$;
reset role;

-- ---------- 5. data publikasi naskah 2 ----------
do $$ begin
  assert (select judul || '|' || jenis_publikasi from sipintas.publikasi where tugas_akhir_id = 'f1000000-0000-0000-0000-000000000001' and ke = 2) = 'Artikel kedua|jurnal_sinta_1_2', 'publikasi ke-2 tersimpan';
  raise notice 'OK  data publikasi naskah 2 disimpan penilainya';
end $$;
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
select pg_temp.harus_gagal($$select sipintas.simpan_publikasi('f1000000-0000-0000-0000-000000000002', 'jurnal_nasional', 'diterima', 'X', null, null, 2::smallint, null)$$, 'naskah ke-2 untuk tesis Reguler');
select pg_temp.harus_gagal($$select sipintas.simpan_publikasi('f1000000-0000-0000-0000-000000000001', 'jurnal_nasional', 'diterima', 'X', null, null, 3::smallint, null)$$, 'naskah ke-3 untuk tesis MBR');

-- ---------- 6. ganti program ----------
select pg_temp.harus_gagal($$update sipintas.tugas_akhir set program = 'reguler' where id = 'f1000000-0000-0000-0000-000000000001'$$, 'MBR -> Reguler padahal naskah 2 sudah dinilai');
select pg_temp.harus_gagal($$update sipintas.tugas_akhir set jumlah_naskah = 1 where id = 'f1000000-0000-0000-0000-000000000001'$$, 'konferensi -> jurnal padahal naskah 2 sudah dinilai');
update sipintas.tugas_akhir set jumlah_naskah = 2 where id = 'f1000000-0000-0000-0000-000000000002';    -- Reguler tidak bisa dua naskah (dipaksa 1)
update sipintas.tugas_akhir set program = 'mbr' where id = 'f1000000-0000-0000-0000-000000000002';      -- Reguler -> MBR (bawaan jalur jurnal: 1 naskah)
do $$ begin
  assert (select jumlah_naskah from sipintas.tugas_akhir where id = 'f1000000-0000-0000-0000-000000000002') = 1
     and pg_temp.pub('f1000000-0000-0000-0000-000000000002', 2) is null, 'Reguler / MBR jurnal: tetap satu naskah';
end $$;
update sipintas.tugas_akhir set jumlah_naskah = 2 where id = 'f1000000-0000-0000-0000-000000000002';    -- MBR jalur konferensi (seminar tesis sudah dijadwalkan)
reset role;
do $$ declare v uuid := pg_temp.pub('f1000000-0000-0000-0000-000000000002', 2); begin
  assert v is not null, 'naskah 2 dibuat saat program diubah ke MBR';
  assert (select (tanggal, ruang) = (current_date, 'Ruang Sidang 2') from sipintas.ujian where id = v), 'jadwal naskah 2 = seminar tesis';
  assert pg_temp.panel(v) = 'ketua=TAD,penguji1=HST,penguji2=RAN', 'tim naskah 2 = seminar tesis: ' || pg_temp.panel(v);
  raise notice 'OK  Reguler -> MBR jalur konferensi: Naskah Publikasi 2 dibuat dengan jadwal & tim seminar tesis';
end $$;
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
update sipintas.tugas_akhir set program = 'reguler' where id = 'f1000000-0000-0000-0000-000000000002';  -- kembali (belum dinilai)
select pg_temp.sebagai(:'e_hst');
update sipintas.tugas_akhir set jumlah_naskah = 2 where id = 'f1000000-0000-0000-0000-000000000003';   -- RLS: 0 baris berubah
reset role;
do $$ begin
  assert pg_temp.pub('f1000000-0000-0000-0000-000000000002', 2) is null
     and (select jumlah_naskah from sipintas.tugas_akhir where id = 'f1000000-0000-0000-0000-000000000002') = 1, 'naskah 2 dihapus, kembali 1 naskah';
  assert (select jumlah_naskah from sipintas.tugas_akhir where id = 'f1000000-0000-0000-0000-000000000003') = 1, 'dosen tidak bisa mengubah jalur';
  raise notice 'OK  MBR -> Reguler (belum dinilai): Naskah Publikasi 2 dihapus; dosen biasa tidak bisa mengubah program/jalur';
end $$;
-- MBR jurnal -> konferensi -> jurnal (admin)
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
update sipintas.tugas_akhir set jumlah_naskah = 2 where id = 'f1000000-0000-0000-0000-000000000003';
reset role;
do $$ begin
  assert pg_temp.pub('f1000000-0000-0000-0000-000000000003', 2) is not null, 'jurnal -> konferensi: naskah 2 dibuat';
  assert (select v.jumlah_naskah from sipintas.v_ta v where v.id = 'f1000000-0000-0000-0000-000000000003') = 2
     and (select v.jumlah_naskah from sipintas.v_rekap v where v.tugas_akhir_id = 'f1000000-0000-0000-0000-000000000003') = 2, 'v_ta & v_rekap: jumlah_naskah';
end $$;
set role authenticated;
select pg_temp.sebagai('afiat@ugm.ac.id');
update sipintas.tugas_akhir set jumlah_naskah = 1 where id = 'f1000000-0000-0000-0000-000000000003';
reset role;
do $$ begin
  assert pg_temp.pub('f1000000-0000-0000-0000-000000000003', 2) is null, 'konferensi -> jurnal: naskah 2 (belum dinilai) dihapus';
  raise notice 'OK  MBR jalur jurnal <-> konferensi: Naskah Publikasi 2 dibuat / dihapus';
end $$;

-- ---------- 7. tutup otomatis memakai naskah 2 juga ----------
update sipintas.penilaian set dikirim_at = now() - interval '25 hours' where ujian_id = :'p2';
do $$ begin
  assert exists (select 1 from private.ujian_siap_tutup('tesis') s where s.ujian_id = pg_temp.pub('f1000000-0000-0000-0000-000000000001', 2) and s.ba_terisi),
    'naskah 2 lengkap > 24 jam siap ditutup otomatis (tanpa BA)';
  perform private.tutup_ujian_otomatis('tesis');
  assert (select status = 'selesai' and dikunci and ditutup_otomatis_at is not null from sipintas.ujian u
          where u.tugas_akhir_id = 'f1000000-0000-0000-0000-000000000001' and u.tahap = 'publikasi' and u.ke = 2), 'naskah 2 ditutup otomatis';
  raise notice 'OK  tutup otomatis 24 jam juga berlaku untuk Naskah Publikasi 2';
end $$;

-- bersihkan
delete from sipintas.tugas_akhir where id::text like 'f1000000%';
delete from core.mahasiswa where nim like '25/59930_/PTK/1793_';
delete from core.orang where email like 'uji.mbr%@mail.ugm.ac.id';
\echo SEMUA UJI TESIS MBR LULUS
