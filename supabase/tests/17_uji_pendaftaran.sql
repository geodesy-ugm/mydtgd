-- =====================================================================
-- Uji SIPINTAS · pendaftaran seminar, webhook bertoken, jadwal massal, draf otomatis (migrasi 20261125000100).
-- DB uji: db_lengkap.sh + migrasi 20261122* … 20261125*. Berhenti pada kegagalan pertama.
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
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---------- 1. akses ----------
set role authenticated;
select pg_temp.sebagai(pg_temp.email('RAN'));                 -- dosen biasa
select pg_temp.harus_gagal($$select sipintas.ta_impor_pendaftaran('skripsi','proposal','[{"waktu":"2026-11-20T10:00:00+07:00","nim":"23/599001/TK/59001"}]')$$, 'dosen biasa impor');
select pg_temp.harus_gagal($$select sipintas.ta_buat_token_gform('skripsi')$$, 'dosen biasa buat token');
select pg_temp.harus_gagal($$select sipintas.jadwal_batch('skripsi','proposal','[{}]', false)$$, 'dosen biasa jadwal massal');
select pg_temp.sebagai('afiat@ugm.ac.id');                    -- admin tesis, bukan skripsi
select pg_temp.harus_gagal($$select sipintas.ta_impor_pendaftaran('skripsi','proposal','[]')$$, 'admin tesis ke skripsi');

-- ---------- 2. impor CSV (admin skripsi) + dedup ----------
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ declare r jsonb; begin
  r := sipintas.ta_impor_pendaftaran('skripsi', 'proposal', '[
    {"waktu":"2026-11-20T10:00:00+07:00","nim":"23/599001/TK/59001","nama":"Mahasiswa Uji Satu","judul":"Judul Uji 1","pembimbing":"Ir. Heri Sutanta, S.T., M.Sc., Ph.D","link_berkas":"https://drive.google.com/open?id=x"},
    {"waktu":"2026-11-21T10:00:00+07:00","nim":"23/599002/TK/59002","nama":"Mahasiswa Uji Dua","judul":"Judul Uji 2","pembimbing":"Waljiyanto","link_berkas":"bukan-tautan"},
    {"waktu":"2026-11-22T10:00:00+07:00","nim":"599003","nama":"Hanya NIU","judul":"Judul Uji 3","pembimbing":"CAR"},
    {"waktu":"bukan tanggal","nim":"23/599004/TK/59004"}]');
  assert (r ->> 'baru')::int = 3 and jsonb_array_length(r -> 'galat') = 1, 'impor: 3 baru, 1 galat ' || r::text;
  r := sipintas.ta_impor_pendaftaran('skripsi', 'proposal', '[{"waktu":"2026-11-20 10:00:00+07","nim":"23/599001/TK/59001","nama":"x"}]');
  assert (r ->> 'baru')::int = 0 and (r ->> 'ganda')::int = 1, 'respons sama tidak masuk dua kali';
  assert (select link_berkas from sipintas.pendaftaran where nim = '23/599002/TK/59002') is null, 'tautan non-https dibuang';
  assert (select pembimbing_id from sipintas.pendaftaran where nim = '23/599001/TK/59001') = pg_temp.dosen('HST'), 'pembimbing dikenali';
  raise notice 'OK  impor CSV, dedup NIM+waktu, pencocokan dosen';
end $$;

-- ---------- 3. pemantau baca, dosen biasa tidak ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
do $$ begin assert (select count(*) from sipintas.v_pendaftaran) = 3, 'pemantau skripsi melihat kotak masuk'; raise notice 'OK  pemantau membaca'; end $$;
select pg_temp.sebagai(pg_temp.email('RAN'));
do $$ begin assert (select count(*) from sipintas.pendaftaran) = 0, 'dosen biasa tidak melihat'; raise notice 'OK  dosen biasa tidak membaca'; end $$;

-- ---------- 4. proses: baru, galat (pembimbing / NIM), koreksi admin ----------
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ declare r jsonb; v_id2 uuid; v_id3 uuid; begin
  r := sipintas.ta_proses_pendaftaran(array(select id from sipintas.pendaftaran where status = 'baru'), '{}');
  assert (select count(*) from jsonb_array_elements(r) e where e ->> 'aksi' = 'dibuat') = 1, 'satu dibuat: ' || r::text;
  assert (select count(*) from jsonb_array_elements(r) e where e ->> 'aksi' = 'galat') = 2, 'dua galat (pembimbing tak dikenal, NIM tak lengkap)';
  assert (select t.status from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '23/599001/TK/59001') = 'seminar_proposal', 'status seminar_proposal';
  select id into v_id2 from sipintas.pendaftaran where nim_asli = '23/599002/TK/59002';
  select id into v_id3 from sipintas.pendaftaran where nim_asli = '599003';
  r := sipintas.ta_proses_pendaftaran(array[v_id2, v_id3],
         jsonb_build_object(v_id2::text, jsonb_build_object('pembimbing_id', pg_temp.dosen('YLK')),
                            v_id3::text, jsonb_build_object('nim', '23/599003/TK/59003')));
  assert (select count(*) from jsonb_array_elements(r) e where e ->> 'aksi' = 'dibuat') = 2, 'koreksi admin → dibuat: ' || r::text;
  assert (select count(*) from sipintas.pendaftaran where status = 'baru') = 0, 'kotak masuk kosong';
  raise notice 'OK  proses + koreksi admin';
end $$;

-- ---------- 5. webhook bertoken (anon) ----------
select sipintas.ta_buat_token_gform('skripsi') as tok \gset
set role anon;
select pg_temp.harus_gagal($$select gerbang.ta_pendaftaran('ta_salah', 'skripsi', 'akhir', '{"waktu":"2026-11-24T18:13:18Z","nim":"23/599001/TK/59001"}')$$, 'token salah');
select pg_temp.harus_gagal($$select * from sipintas.pendaftaran$$, 'anon membaca kotak masuk');
select gerbang.ta_pendaftaran(:'tok', 'skripsi', 'akhir',
  '{"waktu":"2026-11-24T18:13:18.123Z","nim":"23/599001/TK/59001","nama":"Mahasiswa Uji Satu","judul":"Judul Skripsi Final","pembimbing":"HST","pembimbing2":"Dr. Ir. Diyono, S.T., M.T.","link_berkas":"https://drive.google.com/open?id=draf"}') ->> 'status' as s1 \gset
select gerbang.ta_pendaftaran(:'tok', 'skripsi', 'akhir', '{"waktu":"2026-11-24T18:13:18Z","nim":"23/599001/TK/59001"}') ->> 'status' as s2 \gset
set role authenticated;
select pg_temp.sebagai('helmy@ugm.ac.id');
do $$ begin
  assert (select count(*) from sipintas.pendaftaran where tahap = 'akhir') = 1, 'webhook: satu respons (ganda dilewati)';
  raise notice 'OK  webhook bertoken + dedup (detik)';
end $$;
\echo webhook :s1 :s2

-- ---------- 6. proses seminar akhir → skripsi yang sama ----------
do $$ declare r jsonb; begin
  r := sipintas.ta_proses_pendaftaran(array(select id from sipintas.pendaftaran where tahap = 'akhir'), '{}');
  assert r -> 0 ->> 'aksi' = 'diperbarui', 'akhir memperbarui: ' || r::text;
  assert (select count(*) from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '23/599001/TK/59001') = 1, 'tetap satu skripsi';
  assert (select t.status || '|' || t.judul_akhir || '|' || t.link_naskah from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id
          where m.nim = '23/599001/TK/59001') = 'seminar_akhir|Judul Skripsi Final|https://drive.google.com/open?id=draf', 'status, judul, naskah';
  assert (select pb.orang_id from sipintas.pembimbing pb join sipintas.tugas_akhir t on t.id = pb.tugas_akhir_id join core.mahasiswa m on m.orang_id = t.mahasiswa_id
          where m.nim = '23/599001/TK/59001' and pb.urutan = 2) = pg_temp.dosen('DYN'), 'pendamping ditambahkan';
  raise notice 'OK  seminar akhir memperbarui skripsi yang sama';
end $$;

-- ---------- 7. jadwal massal ----------
do $$ declare r jsonb; t2 uuid; t3 uuid; begin
  select t.id into t2 from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '23/599002/TK/59002';
  select t.id into t3 from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '23/599003/TK/59003';
  r := sipintas.jadwal_batch('skripsi', 'proposal', jsonb_build_array(
         jsonb_build_object('tugas_akhir_id', t2, 'tanggal', '2026-12-03', 'penguji', jsonb_build_object('penguji1', pg_temp.dosen('YLK'), 'penguji2', pg_temp.dosen('RAN'))),
         jsonb_build_object('tugas_akhir_id', t3, 'tanggal', '2026-12-03', 'penguji', jsonb_build_object('penguji1', pg_temp.dosen('RAN'), 'penguji2', pg_temp.dosen('RAN')))), true);
  assert jsonb_array_length(r -> 'galat') = 2 and not (r ->> 'disimpan')::boolean, 'penguji = pembimbing & P1 = P2 ditolak: ' || r::text;
  assert (select count(*) from sipintas.ujian where tugas_akhir_id in (t2, t3)) = 0, 'tidak ada yang tersimpan saat galat';
  r := sipintas.jadwal_batch('skripsi', 'proposal', jsonb_build_array(
         jsonb_build_object('tugas_akhir_id', t2, 'tanggal', '2026-12-03', 'jam_mulai', '08:00', 'jam_selesai', '12:00', 'ruang', 'Ruang Sidang 1',
                            'penguji', jsonb_build_object('penguji1', pg_temp.dosen('CAR'), 'penguji2', pg_temp.dosen('RAN'))),
         jsonb_build_object('tugas_akhir_id', t3, 'tanggal', '2026-12-03', 'jam_mulai', '08:00', 'jam_selesai', '12:00', 'ruang', 'Ruang Sidang 1',
                            'penguji', jsonb_build_object('penguji1', pg_temp.dosen('YLK'), 'penguji2', pg_temp.dosen('RAN')))), true);
  assert (r ->> 'disimpan')::boolean and (r ->> 'baru')::int = 2, 'tersimpan: ' || r::text;
  assert (select count(*) from sipintas.penguji g join sipintas.ujian u on u.id = g.ujian_id where u.tugas_akhir_id in (t2, t3)) = 6, 'ketua otomatis + 2 penguji';
  -- tukar P1/P2 pada jadwal yang sama (ubah)
  r := sipintas.jadwal_batch('skripsi', 'proposal', jsonb_build_array(
         jsonb_build_object('tugas_akhir_id', t2, 'tanggal', '2026-12-04', 'penguji', jsonb_build_object('penguji1', pg_temp.dosen('RAN'), 'penguji2', pg_temp.dosen('CAR')))), true);
  assert (r ->> 'ubah')::int = 1, 'ubah jadwal';
  assert (select g.orang_id from sipintas.penguji g join sipintas.ujian u on u.id = g.ujian_id where u.tugas_akhir_id = t2 and g.peran = 'penguji1') = pg_temp.dosen('RAN'), 'P1/P2 bertukar';
  raise notice 'OK  jadwal massal (validasi, simpan, ubah)';
end $$;

-- ---------- 8. draf otomatis: sebagian boleh, final harus lengkap ----------
select pg_temp.sebagai(pg_temp.email('RAN'));
do $$ declare v_u uuid; r jsonb; begin
  select u.id into v_u from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id join core.mahasiswa m on m.orang_id = t.mahasiswa_id
  where m.nim = '23/599002/TK/59002' and u.tahap = 'proposal';
  r := sipintas.kirim_nilai(v_u, '{"1":80,"2":null}', false);
  assert r ->> 'nilai' is null and (r ->> 'butir_terisi')::int = 1, 'draf sebagian: ' || r::text;
  begin perform sipintas.kirim_nilai(v_u, '{"1":80,"2":120}', false); raise exception 'seharusnya ditolak';
  exception when others then if sqlerrm = 'seharusnya ditolak' then raise; end if; end;
  begin perform sipintas.kirim_nilai(v_u, '{"1":80}', true); raise exception 'seharusnya ditolak';
  exception when others then if sqlerrm = 'seharusnya ditolak' then raise; end if; end;
  r := sipintas.kirim_nilai(v_u, '{"1":80,"2":80,"3":80,"4":80,"5":80,"6":80,"7":80}', false);
  assert (r ->> 'nilai')::numeric = 80 and not (r ->> 'final')::boolean, 'draf lengkap terhitung';
  r := sipintas.kirim_nilai(v_u, '{"1":80,"2":80,"3":80,"4":80,"5":80,"6":80,"7":82}', true);
  assert (r ->> 'final')::boolean, 'kirim final';
  raise notice 'OK  draf sebagian/lengkap & kirim final';
end $$;
reset role;
\echo SEMUA UJI PENDAFTARAN LULUS
