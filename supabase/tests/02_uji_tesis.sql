-- =====================================================================
-- Uji SIPINTAS Tesis (setelah migrasi 08). Jalankan pada DB uji yang berisi
-- impor core (dosen asli: RAN, YLK, HRT, CAR …; afiat@ admin tesis,
-- madeandi@ pemantau tesis, helmy@ admin skripsi).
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

-- ---------- 1. Admin tesis (afiat@) membuat data ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
select sipintas.tambah_mahasiswa('25/999001/PTK/99001', 'Mahasiswa Uji Tesis', null, null, 'S2') as mhs \gset
do $$ begin
  assert (select jenjang from core.mahasiswa where nim = '25/999001/PTK/99001') = 'S2', 'jenjang S2';
  raise notice 'OK  tambah_mahasiswa S2';
end $$;
insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal, judul_akhir)
values ('30000000-0000-0000-0000-000000000001', 'tesis', :'mhs', 'seminar_proposal', 'Judul Uji', 'Judul Tesis Uji');
insert into sipintas.pembimbing values ('30000000-0000-0000-0000-000000000001', 1, pg_temp.dosen('RAN'));

-- helmy@ (admin skripsi) tidak boleh menulis tesis
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.harus_gagal($$insert into sipintas.ujian (tugas_akhir_id, tahap) values ('30000000-0000-0000-0000-000000000001','proposal')$$,
                           'admin skripsi membuat ujian tesis');
select pg_temp.sebagai('afiat@ugm.ac.id');

-- ---------- 2. Proposal: Penguji 2 otomatis = pembimbing ----------
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
values ('40000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001', 'proposal', '2026-11-20');
do $$ begin
  assert (select orang_id from sipintas.penguji where ujian_id = '40000000-0000-0000-0000-000000000001' and peran = 'penguji2')
         = pg_temp.dosen('RAN'), 'penguji2 = pembimbing';
  raise notice 'OK  Penguji 2 otomatis = Pembimbing utama';
end $$;
select pg_temp.harus_gagal($$insert into sipintas.penguji values ('40000000-0000-0000-0000-000000000001','ketua', pg_temp.dosen('RAN'))$$,
                           'pembimbing ditaruh sebagai Ketua');
select pg_temp.harus_gagal($$update sipintas.penguji set orang_id = pg_temp.dosen('HRT') where ujian_id = '40000000-0000-0000-0000-000000000001' and peran = 'penguji2'$$,
                           'Penguji 2 diganti bukan pembimbing');
insert into sipintas.penguji values
  ('40000000-0000-0000-0000-000000000001', 'ketua',    pg_temp.dosen('YLK')),
  ('40000000-0000-0000-0000-000000000001', 'penguji1', pg_temp.dosen('HRT'));

-- ---------- 3. Penilaian proposal (10 butir) ----------
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000001',
  '{"1":80,"2":81,"3":81,"4":81,"5":81,"6":80,"7":81,"8":81,"9":79,"10":82}', true);       -- 80,7
select pg_temp.sebagai(pg_temp.email('HRT'));
select pg_temp.harus_gagal($$select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000001','{"1":80}', true)$$, 'butir tidak lengkap');
select pg_temp.harus_gagal($$select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000001','{"1":80,"2":80,"3":80,"4":80,"5":80,"6":80,"7":80,"8":80,"9":80,"10":80}', true, 'penguji2')$$,
                           'dosen mengirim atas nama peran lain');
select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000001',
  '{"1":80,"2":80,"3":80,"4":80,"5":85,"6":80,"7":85,"8":80,"9":80,"10":82}', true);       -- 81,2
select pg_temp.sebagai(pg_temp.email('RAN'));
select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000001',
  '{"1":80,"2":82,"3":82,"4":80,"5":81,"6":81,"7":82,"8":81,"9":82,"10":82}', true);       -- 81,3
select pg_temp.sebagai('afiat@ugm.ac.id');
do $$ begin
  -- 0,25·80,7 + 0,25·81,2 + 0,5·81,3 = 81,125
  assert (select nilai_ujian from sipintas.v_nilai_ujian where ujian_id = '40000000-0000-0000-0000-000000000001') = 81.125,
         'nilai proposal 0,25/0,25/0,5';
  raise notice 'OK  NA proposal = 0,25·K + 0,25·P1 + 0,5·Pembimbing = 81,125';
end $$;

-- ---------- 4. Seminar akhir → ujian publikasi dibuat & mengikuti ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
update sipintas.tugas_akhir set status = 'seminar_akhir' where id = '30000000-0000-0000-0000-000000000001';
insert into sipintas.ujian (id, tugas_akhir_id, tahap, tanggal)
values ('40000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000001', 'akhir', '2026-12-01');
insert into sipintas.penguji values
  ('40000000-0000-0000-0000-000000000002', 'ketua',    pg_temp.dosen('YLK')),
  ('40000000-0000-0000-0000-000000000002', 'penguji1', pg_temp.dosen('HRT'));
update sipintas.penguji set orang_id = pg_temp.dosen('CAR')
 where ujian_id = '40000000-0000-0000-0000-000000000002' and peran = 'penguji1';
update sipintas.ujian set tanggal = '2026-12-03', ruang = 'R. Sidang' where id = '40000000-0000-0000-0000-000000000002';
select id as pub from sipintas.ujian where tugas_akhir_id = '30000000-0000-0000-0000-000000000001' and tahap = 'publikasi' \gset
do $$
declare v_pub uuid := (select id from sipintas.ujian where tugas_akhir_id = '30000000-0000-0000-0000-000000000001' and tahap = 'publikasi');
begin
  assert v_pub is not null, 'ujian publikasi dibuat';
  assert (select string_agg(peran || '=' || orang_id, ',' order by peran) from sipintas.penguji where ujian_id = v_pub)
       = (select string_agg(peran || '=' || orang_id, ',' order by peran) from sipintas.penguji where ujian_id = '40000000-0000-0000-0000-000000000002'),
         'panel publikasi = panel seminar';
  assert (select tanggal = '2026-12-03' and ruang = 'R. Sidang' from sipintas.ujian where id = v_pub), 'jadwal ikut';
  raise notice 'OK  ujian publikasi otomatis; panel & jadwal mengikuti seminar akhir';
end $$;

-- ---------- 5. Data publikasi + saran butir 10 ----------
select pg_temp.sebagai(pg_temp.email('CAR'));
select sipintas.simpan_publikasi('30000000-0000-0000-0000-000000000001', 'jurnal_sinta_3_4', 'diterima', 'Jurnal Geoid',
                                 'https://drive.google.com/uji');
select pg_temp.sebagai(pg_temp.email('DAT'));
select pg_temp.harus_gagal($$select sipintas.simpan_publikasi('30000000-0000-0000-0000-000000000001','jurnal_internasional','dipublikasikan','X')$$,
                           'dosen bukan penguji mengubah data publikasi');
select pg_temp.sebagai(pg_temp.email('CAR'));
do $$ begin
  assert (select saran_skor_tempat from sipintas.v_publikasi where tugas_akhir_id = '30000000-0000-0000-0000-000000000001') = 85,
         'saran butir 10';
  assert (select link_naskah from sipintas.v_kartu_ujian where tugas_akhir_id = '30000000-0000-0000-0000-000000000001' and tahap = 'publikasi')
         = 'https://drive.google.com/uji', 'link kartu publikasi';
  raise notice 'OK  saran butir 10 (Sinta 3–4, diterima) = 85; kartu publikasi memakai link naskah publikasi';
end $$;

-- ---------- 6. Nilai seminar (9 butir A/B/C/D) & publikasi ----------
-- Contoh No 1 di sheet: K 82,4 · P1 77,5 · P2 81 → 80,475 ; publikasi 82,8 · 77,25 · 80,9 → 80,4625
select pg_temp.sebagai(pg_temp.email('YLK'));
select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000002', '{"1":82,"2":84,"3":82,"4":84,"5":80,"6":82,"7":80,"8":84,"9":84}', true);
select sipintas.kirim_nilai(:'pub', '{"1":80,"2":82,"3":82,"4":80,"5":84,"6":82,"7":82,"8":82,"9":84,"10":90}', true);
select pg_temp.sebagai(pg_temp.email('CAR'));
select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000002', '{"1":75,"2":77.5,"3":75,"4":77.5,"5":77.5,"6":80,"7":80,"8":77.5,"9":77.5}', true);
select sipintas.kirim_nilai(:'pub', '{"1":75,"2":75,"3":75,"4":75,"5":77.5,"6":75,"7":77.5,"8":72.5,"9":80,"10":90}', true);
select pg_temp.sebagai(pg_temp.email('RAN'));
select sipintas.kirim_nilai('40000000-0000-0000-0000-000000000002', '{"1":83,"2":83,"3":78,"4":84,"5":80,"6":79,"7":79,"8":82,"9":80}', true);
select sipintas.kirim_nilai(:'pub', '{"1":78,"2":82,"3":81,"4":80,"5":78,"6":78,"7":81,"8":81,"9":80,"10":90}', true);
select pg_temp.sebagai('afiat@ugm.ac.id');
do $$ begin
  assert (select string_agg(peran || '=' || nilai, ',' order by peran) from sipintas.penilaian
           where ujian_id = '40000000-0000-0000-0000-000000000002') = 'ketua=82.40,penguji1=77.50,penguji2=81.00',
         'rerata seminar (3A+3B+2C+2D)/10';
  raise notice 'OK  rerata seminar per penilai (3A+3B+2C+2D)/10 = 82,40 / 77,50 / 81,00 (sama dengan sheet)';
end $$;

-- ---------- 7. Rekap: NA = (2P + 5S + 1Pub)/8, skala tesis ----------
select pg_temp.sebagai('madeandi@ugm.ac.id');   -- pemantau tesis
select nilai_proposal, nilai_akhir, nilai_publikasi, nilai_ta, huruf
from sipintas.v_rekap where tugas_akhir_id = '30000000-0000-0000-0000-000000000001' \gset r_
do $$
declare r record;
begin
  select * into r from sipintas.v_rekap where tugas_akhir_id = '30000000-0000-0000-0000-000000000001';
  assert r.nilai_ta = round((2 * r.nilai_proposal + 5 * r.nilai_akhir + r.nilai_publikasi) / 8, 2), 'rumus NA';
  assert r.huruf = sipintas.huruf(r.nilai_ta, 'tesis'), 'skala tesis';
  assert sipintas.huruf(80.43, 'tesis') = 'A/B' and sipintas.huruf(80.43, 'skripsi') = 'A', 'skala per jenis';
  assert sipintas.huruf(85, 'tesis') = 'A' and sipintas.huruf(84.99, 'tesis') = 'A-' and sipintas.huruf(34.99, 'tesis') = 'E', 'batas';
  raise notice 'OK  rekap tesis: proposal % · seminar % · publikasi % → NA % (%) ; pemantau tesis dapat melihat',
    r.nilai_proposal, r.nilai_akhir, r.nilai_publikasi, r.nilai_ta, r.huruf;
end $$;
do $$ begin
  assert (select count(*) from sipintas.v_pi where tugas_akhir_id = '30000000-0000-0000-0000-000000000001') = 5, 'PI c3 d3 e1 f1 g5';
  raise notice 'OK  v_pi tesis menghasilkan 5 PI (c3, d3, e1, f1, g5)';
end $$;

-- ---------- 8. NA belum lengkap → kosong (tidak ada "E" palsu) ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal)
select '30000000-0000-0000-0000-000000000002', 'tesis', sipintas.tambah_mahasiswa('25/999002/PTK/99002','Mhs Uji Dua',null,null,'S2'),
       'seminar_proposal', 'Judul 2';
do $$ begin
  assert (select nilai_ta is null and huruf is null from sipintas.v_rekap where tugas_akhir_id = '30000000-0000-0000-0000-000000000002'),
         'NA kosong bila belum lengkap';
  raise notice 'OK  NA & huruf kosong bila tahap belum lengkap';
end $$;

-- ---------- 9. Batas akses ----------
select pg_temp.sebagai('helmy@ugm.ac.id');   -- admin skripsi: tidak melihat tesis
do $$ begin
  assert (select count(*) from sipintas.tugas_akhir where jenis = 'tesis') = 0, 'admin skripsi tidak melihat tesis';
  raise notice 'OK  admin skripsi tidak melihat data tesis';
end $$;
select pg_temp.sebagai(pg_temp.email('DAT'));   -- dosen yang tidak terlibat
do $$ begin
  assert (select count(*) from sipintas.tugas_akhir where id::text like '30000000-%') = 0, 'dosen lain';
  assert (select count(*) from sipintas.publikasi where tugas_akhir_id::text like '30000000-%') = 0, 'publikasi tersembunyi';
  raise notice 'OK  dosen yang tidak terlibat tidak melihat tesis/publikasi';
end $$;
select pg_temp.sebagai(pg_temp.email('CAR'));   -- anggota: tidak melihat butir penilai lain
do $$ begin
  assert (select count(*) from sipintas.penilaian where ujian_id = '40000000-0000-0000-0000-000000000002') = 1, 'anggota hanya lihat nilainya';
  raise notice 'OK  anggota hanya melihat butir nilainya sendiri';
end $$;
select pg_temp.sebagai(pg_temp.email('YLK'));   -- ketua: melihat semua (untuk BA)
do $$ begin
  assert (select count(*) from sipintas.penilaian where ujian_id = '40000000-0000-0000-0000-000000000002') = 3, 'ketua lihat semua';
  raise notice 'OK  ketua tim penguji melihat ketiga nilai (untuk BA)';
end $$;

-- ---------- 10. Ganti pembimbing → slot ujian terbuka ikut, ujian terkunci tidak ----------
select pg_temp.sebagai('afiat@ugm.ac.id');
insert into sipintas.pembimbing values ('30000000-0000-0000-0000-000000000002', 1, pg_temp.dosen('PBS'));
insert into sipintas.ujian (id, tugas_akhir_id, tahap) values ('40000000-0000-0000-0000-000000000009','30000000-0000-0000-0000-000000000002','proposal');
update sipintas.pembimbing set orang_id = pg_temp.dosen('TAD') where tugas_akhir_id = '30000000-0000-0000-0000-000000000002';
do $$ begin
  assert (select orang_id from sipintas.penguji where ujian_id = '40000000-0000-0000-0000-000000000009' and peran = 'penguji2')
         = pg_temp.dosen('TAD'), 'slot ikut pembimbing baru';
  raise notice 'OK  pembimbing diganti → Penguji 2 ujian terbuka ikut diganti';
end $$;

reset role;
\echo 'SEMUA UJI TESIS LULUS'
