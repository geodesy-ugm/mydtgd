-- =====================================================================
-- Uji email terima kasih penilaian dosen pembimbing KP + tanggal penilaian dosen di rekap
-- (migrasi 20261217000100_kp_email_penilaian.sql). DB uji: tests/db_kp_email.sh. Berhenti pada kegagalan pertama.
-- Mahasiswa uji fiktif 25/9977xx; periode uji 2033/2034.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, false) $$;
create or replace function pg_temp.email(k text) returns text language sql security definer as
$$ select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = k $$;
create or replace function pg_temp.harus_gagal(sql text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql; exception when others then raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return; end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
create or replace function pg_temp.skor_lengkap(p_pen uuid, dasar int) returns jsonb language sql as $$
  select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, dasar + b.no) from sipintas.kp_butir b
                                           where b.komponen_id = p.komponen_id))
  from sipintas.kp_penilaian p join sipintas.kp_anggota a on a.kelompok_id = p.kelompok_id and a.status = 'aktif'
  where p.id = p_pen $$;
create or replace function pg_temp.nama_instansi(p_pen uuid, nama text) returns jsonb language sql as $$
  select jsonb_object_agg(a.mahasiswa_id, jsonb_build_object('nama', nama))
  from sipintas.kp_penilaian p join sipintas.kp_anggota a on a.kelompok_id = p.kelompok_id and a.status = 'aktif'
  where p.id = p_pen $$;
-- nilai dosen yang diharapkan untuk skor_lengkap(dasar): rata-rata berbobot (dasar + no butir)
create or replace function pg_temp.nilai_harap(p_pen uuid, dasar int) returns numeric language sql as $$
  select round(sum(b.bobot * (dasar + b.no)) / sum(b.bobot), 2) from sipintas.kp_butir b
  where b.komponen_id = (select komponen_id from sipintas.kp_penilaian where id = p_pen) $$;
create or replace function pg_temp.n_antre(p_pen uuid, st text) returns int language sql security definer as $$
  select count(*)::int from sipintas.kp_email_antrean where penilaian_id = p_pen and status = st $$;
create or replace function pg_temp.terakhir(p_pen uuid) returns sipintas.kp_email_antrean language sql security definer as $$
  select * from sipintas.kp_email_antrean where penilaian_id = p_pen order by id desc limit 1 $$;
create or replace function pg_temp.id_status(st text) returns bigint language sql security definer as $$
  select min(id) from sipintas.kp_email_antrean where status = st $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
-- keadaan awal yang bersih (uji lain, mis. 06, bisa sudah mengisi antrean)
delete from sipintas.kp_email_antrean;
update sipintas.kp_email_pengaturan set aktif = false, cc = array['sigitm@ugm.ac.id'], balas_ke = 'sigitm@ugm.ac.id' where id = 1;
update private.kp_email_gerbang set token_hash = null, kontak_at = null, kuota_sisa = null, versi_gas = null, galat_terakhir = null where id = 1;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_hapus_periode(id, kode) from sipintas.kp_periode where kode = '2033/2034';

set role authenticated;

-- ---------- 1. Akses & bawaan ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.harus_gagal('select sipintas.kp_email_admin()', 'dosen biasa membuka pengaturan email KP');
select pg_temp.harus_gagal($$select sipintas.kp_email_atur('{"aktif":true}')$$, 'dosen biasa menyalakan email');
select pg_temp.harus_gagal('select sipintas.kp_email_buat_token()', 'dosen biasa membuat token GAS email');
select pg_temp.harus_gagal('select count(*) from sipintas.kp_email_antrean', 'dosen membaca tabel antrean langsung');
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.harus_gagal('select sipintas.kp_email_admin()', 'pemantau KP (bukan admin) membuka pengaturan email');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_email_admin() as adm \gset
select pg_temp.cek(not (:'adm'::jsonb #>> '{pengaturan,aktif}')::boolean
              and :'adm'::jsonb #> '{pengaturan,cc}' = '["sigitm@ugm.ac.id"]'::jsonb
              and :'adm'::jsonb #>> '{pengaturan,balas_ke}' = 'sigitm@ugm.ac.id'
              and not (:'adm'::jsonb #>> '{gerbang,ada_token}')::boolean,
       'admin KP: email bawaan MATI, CC & balas-ke sigitm@ugm.ac.id, token GAS belum ada');

-- ---------- 2. Data uji: periode, 2 kelompok, komponen dibuka ----------
select sipintas.kp_buat_periode('2033/2034', 'KP 2033/2034 (uji email)', null, null, null, null, null) as per \gset
select (sipintas.kp_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"25/997701/TK/97701","nama":"Ayu <b>Uji</b> Email","email":"uji.email1@mail.ugm.ac.id"},
  {"baris":3,"kelompok":"1","nim":"25/997702/TK/97702","nama":"Bima Uji Email"},
  {"baris":4,"kelompok":"1","nim":"25/997703/TK/97703","nama":"Citra Uji Email"},
  {"baris":5,"kelompok":"2","nim":"25/997704/TK/97704","nama":"Dodi Uji Email"}
]$j$::jsonb, true) ->> 'disimpan')::boolean as ok \gset
select pg_temp.cek(:'ok', 'impor 2 kelompok uji');
select sipintas.kp_atur_pembimbing(:'per', (select jsonb_agg(jsonb_build_object('kelompok_id', k.id, 'pembimbing_id',
         (select orang_id from core.dosen where kode_dosen = case k.no when 1 then 'DYN' else 'BKC' end)))
       from sipintas.kp_kelompok k where k.periode_id = :'per')) is not null as x \gset
select k.id as kel1 from sipintas.kp_kelompok k where k.periode_id = :'per' and k.no = 1 \gset
select k.id as kel2 from sipintas.kp_kelompok k where k.periode_id = :'per' and k.no = 2 \gset
select sipintas.kp_simpan_kelompok(:'kel1', $j${"instansi":"Balai Penyelidikan Kebencanaan Geologi","alamat_instansi":"Jl. Cendana 15, Yogyakarta",
  "tanggal_mulai":"2034-01-05","tanggal_selesai":"2034-02-05","judul_usulan":"Usulan A","judul_realisasi":"Pemantauan Sesar Opak"}$j$) is not null as x \gset
select sipintas.kp_atur_komponen(id, true) from sipintas.kp_komponen where periode_id = :'per';
select p.id as pen_d from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id where p.kelompok_id = :'kel1' and k.kode = 'pembimbing' \gset
select p.id as pen_i from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id where p.kelompok_id = :'kel1' and k.kode = 'instansi' \gset
select p.id as pen_d2 from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id where p.kelompok_id = :'kel2' and k.kode = 'pembimbing' \gset

-- ---------- 3. Sakelar mati → tidak ada email ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 70), true, '2034-03-01') ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'final' and pg_temp.n_antre(:'pen_d', 'antre') = 0, 'email mati: nilai dosen final tanpa antrean email');

-- ---------- 4. Admin menyalakan; validasi pengaturan ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal($$select sipintas.kp_email_atur('{"cc":["bukan-email"]}')$$, 'CC tidak valid');
select pg_temp.harus_gagal($$select sipintas.kp_email_atur('{"cc":"a@ugm.ac.id,b@ugm.ac.id,c@ugm.ac.id,d@ugm.ac.id,e@ugm.ac.id,f@ugm.ac.id"}')$$, 'CC lebih dari 5');
select pg_temp.harus_gagal($$select sipintas.kp_email_atur('{"balas_ke":"x@"}')$$, 'balas-ke tidak valid');
select pg_temp.harus_gagal($$select sipintas.kp_email_atur('{"url_aplikasi":"http://tidak-aman"}')$$, 'URL aplikasi bukan https');
select sipintas.kp_email_atur('{"cc":"SigitM@ugm.ac.id; kaprodi.uji@ugm.ac.id, sigitm@ugm.ac.id"}') -> 'cc' as cc \gset
select pg_temp.cek(:'cc'::jsonb = '["sigitm@ugm.ac.id","kaprodi.uji@ugm.ac.id"]'::jsonb, 'CC teks dipisah koma/titik koma, huruf kecil, tanpa dobel');
select sipintas.kp_email_atur('{"cc":["sigitm@ugm.ac.id"],"aktif":true}') ->> 'aktif' as akt \gset
select pg_temp.cek(:'akt'::boolean, 'admin KP menyalakan email terima kasih');
reset role;
select pg_temp.cek((select count(*) from core.audit_log where tabel = 'kp_email_pengaturan') >= 3, 'perubahan pengaturan tercatat di audit');
set role authenticated;

-- ---------- 5. Dosen kirim ulang setelah buka kunci → email masuk antrean dengan isi lengkap ----------
select sipintas.kp_buka_kunci(:'pen_d', 'uji email');
select pg_temp.sebagai(pg_temp.email('DYN'));
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 75), true, '2034-03-05') ->> 'status' as st \gset
select (pg_temp.terakhir(:'pen_d')).* \gset e_
select pg_temp.cek(:'st' = 'final' and :'e_status' = 'antre' and :'e_jenis' = 'baru'
              and :'e_kepada' = pg_temp.email('DYN') and :'e_cc' = '{sigitm@ugm.ac.id}' and :'e_balas_ke' = 'sigitm@ugm.ac.id',
       'dosen mengirim nilai → 1 email antre ke dosen, CC & balas-ke sigitm@');
select pg_temp.cek(:'e_data'::jsonb ->> 'tanggal_penilaian' = '2034-03-05'
              and :'e_data'::jsonb ->> 'instansi' = 'Balai Penyelidikan Kebencanaan Geologi'
              and :'e_data'::jsonb ->> 'alamat_instansi' = 'Jl. Cendana 15, Yogyakarta'
              and :'e_data'::jsonb ->> 'judul_realisasi' = 'Pemantauan Sesar Opak'
              and :'e_data'::jsonb ->> 'periode' = '2033/2034' and (:'e_data'::jsonb ->> 'kelompok_no')::int = 1
              and :'e_data'::jsonb ->> 'tanggal_mulai' = '2034-01-05' and (:'e_data'::jsonb ->> 'bobot')::numeric = 60
              and :'e_data'::jsonb #>> '{dosen,kode}' = 'DYN' and :'e_data'::jsonb ->> 'url' like 'https://%',
       'isi email: periode, kelompok, instansi + alamat, pelaksanaan, judul realisasi, tanggal penilaian, dosen');
select pg_temp.cek(jsonb_array_length(:'e_data'::jsonb -> 'mahasiswa') = 3
              and (select bool_and((x ->> 'nilai')::numeric = pg_temp.nilai_harap(:'pen_d', 75)) from jsonb_array_elements(:'e_data'::jsonb -> 'mahasiswa') x)
              and :'e_data'::jsonb #>> '{mahasiswa,0,nim}' = '25/997701/TK/97701',
       'isi email: 3 mahasiswa (urut), nilai dosen pembimbing per mahasiswa = rata-rata berbobot butir');
select pg_temp.cek((sipintas.kp_email_status_penilaian(:'pen_d') ->> 'antre')::boolean
              and sipintas.kp_email_status_penilaian(:'pen_d') ->> 'kepada' = pg_temp.email('DYN'),
       'formulir: dosen melihat bahwa email terima kasih untuk penilaiannya sudah diantrekan');
select pg_temp.sebagai(pg_temp.email('BKC'));
select pg_temp.cek(not (sipintas.kp_email_status_penilaian(:'pen_d') ->> 'antre')::boolean, 'dosen lain tidak melihat status email penilaian DYN');
select pg_temp.sebagai(pg_temp.email('DYN'));

-- ---------- 6. Yang TIDAK memicu email ----------
select sipintas.kp_kirim_nilai(:'pen_i', pg_temp.skor_lengkap(:'pen_i', 80), true, '2034-03-20', pg_temp.nama_instansi(:'pen_i', 'Mentor')) ->> 'status' as st \gset
select pg_temp.cek(pg_temp.n_antre(:'pen_i', 'antre') = 0, 'nilai instansi final → tidak ada email');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_kirim_nilai(:'pen_d2', pg_temp.skor_lengkap(:'pen_d2', 70), true) ->> 'sumber' as src \gset
select pg_temp.cek(:'src' = 'admin' and pg_temp.n_antre(:'pen_d2', 'antre') = 0, 'nilai dosen dikirim admin atas nama dosen → tidak ada email');

-- ---------- 7. Rekap: tanggal penilaian = tanggal dosen pembimbing ----------
select pg_temp.cek((select bool_and(tanggal_penilaian = '2034-03-05') from sipintas.kp_rekap(:'per') where kelompok_id = :'kel1'),
       'kp_rekap: tanggal penilaian kelompok 1 = tanggal dosen (5 Mar), bukan tanggal instansi (20 Mar)');

-- ---------- 8. Gerbang GAS ----------
reset role; set role anon;
select pg_temp.harus_gagal($$select gerbang.kp_email_ambil('kpe_x', 100)$$, 'ambil antrean sebelum ada token');
select pg_temp.harus_gagal('select sipintas.kp_email_admin()', 'anon membuka pengaturan email');
reset role; set role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_email_buat_token() as tok \gset
select pg_temp.cek(:'tok' like 'kpe\_%' and (sipintas.kp_email_admin() #>> '{gerbang,ada_token}')::boolean, 'admin membuat token GAS (kpe_…)');
reset role; set role anon;
select pg_temp.harus_gagal($$select gerbang.kp_email_ambil('kpe_salah', 100)$$, 'token salah');
select gerbang.kp_email_ambil(:'tok', 1, 20, 'uji-1') as amb \gset
select pg_temp.cek(not (:'amb'::jsonb ->> 'ada')::boolean and :'amb'::jsonb ->> 'alasan' = 'kuota tidak cukup',
       'kuota 1 < 2 penerima (To + CC) → tidak diambil');
select gerbang.kp_email_ambil(:'tok', 100, 20, 'uji-1') as amb \gset
select pg_temp.cek((:'amb'::jsonb ->> 'ada')::boolean and jsonb_array_length(:'amb'::jsonb -> 'email') = 1
              and :'amb'::jsonb #>> '{email,0,kepada}' = pg_temp.email('DYN')
              and :'amb'::jsonb #>> '{pengaturan,nama_pengirim}' = 'Departemen Teknik Geodesi UGM'
              and pg_temp.n_antre(:'pen_d', 'proses') = 1,
       'GAS mengambil 1 email (status proses) + nama pengirim');
select gerbang.kp_email_ambil(:'tok', 100) ->> 'alasan' as al \gset
select pg_temp.cek(:'al' = 'antrean kosong', 'email yang sedang diproses tidak diambil dua kali');
select gerbang.kp_email_lapor(:'tok', jsonb_build_array(jsonb_build_object('id', (:'amb'::jsonb #>> '{email,0,id}')::bigint, 'ok', true)), 99) as lap \gset
select pg_temp.cek((:'lap'::jsonb ->> 'terkirim')::int = 1 and pg_temp.n_antre(:'pen_d', 'terkirim') = 1, 'GAS melapor terkirim');
reset role; set role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_email_admin() as adm \gset
select pg_temp.cek(:'adm'::jsonb #>> '{gerbang,versi_gas}' = 'uji-1' and (:'adm'::jsonb #>> '{gerbang,kuota_sisa}')::int = 99
              and (:'adm'::jsonb #>> '{jumlah,terkirim}')::int = 1 and :'adm'::jsonb #>> '{antrean,0,dosen}' is not null
              and (:'adm'::jsonb #>> '{antrean,0,jumlah_mhs}')::int = 3,
       'admin melihat status GAS (versi, sisa kuota) dan riwayat email');

-- ---------- 9. Pembaruan, penggantian antrean, gagal, kirim ulang, batal ----------
select sipintas.kp_buka_kunci(:'pen_d', 'koreksi');
select pg_temp.sebagai(pg_temp.email('DYN'));
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 72), true, '2034-03-07') is not null as x \gset
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_buka_kunci(:'pen_d', 'koreksi lagi');
select pg_temp.sebagai(pg_temp.email('DYN'));
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 74), true, '2034-03-08') is not null as x \gset
select (pg_temp.terakhir(:'pen_d')).* \gset e_
select pg_temp.cek(:'e_jenis' = 'pembaruan' and pg_temp.n_antre(:'pen_d', 'antre') = 1 and pg_temp.n_antre(:'pen_d', 'batal') = 1
              and :'e_data'::jsonb ->> 'tanggal_penilaian' = '2034-03-08'
              and (:'e_data'::jsonb #>> '{mahasiswa,0,nilai}')::numeric = pg_temp.nilai_harap(:'pen_d', 74),
       'kirim ulang setelah buka kunci → email "pembaruan"; email lama yang belum terkirim diganti (batal)');
reset role; set role anon;
select gerbang.kp_email_ambil(:'tok', 100) #>> '{email,0,id}' as eid \gset
select gerbang.kp_email_lapor(:'tok', jsonb_build_array(jsonb_build_object('id', :'eid'::bigint, 'ok', false, 'galat', 'Invalid email'))) is not null as x \gset
select gerbang.kp_email_ambil(:'tok', 100) #>> '{email,0,id}' as eid2 \gset
select gerbang.kp_email_lapor(:'tok', jsonb_build_array(jsonb_build_object('id', :'eid'::bigint, 'ok', false, 'galat', 'Invalid email'))) is not null as x \gset
select gerbang.kp_email_ambil(:'tok', 100) #>> '{email,0,id}' as eid3 \gset
select gerbang.kp_email_lapor(:'tok', jsonb_build_array(jsonb_build_object('id', :'eid'::bigint, 'ok', false, 'galat', 'Invalid email')), null, 'Uji galat GAS') is not null as x \gset
select pg_temp.cek(:'eid' = :'eid2' and :'eid' = :'eid3' and pg_temp.n_antre(:'pen_d', 'gagal') = 1
              and (pg_temp.terakhir(:'pen_d')).galat = 'Invalid email',
       'gagal dikirim: dicoba ulang otomatis, setelah 3 percobaan berstatus gagal (pesan galat tersimpan)');
reset role; set role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek(sipintas.kp_email_admin() #>> '{gerbang,galat_terakhir}' like 'Uji galat GAS (%', 'galat GAS terakhir tampil di admin');
select pg_temp.harus_gagal('select sipintas.kp_email_kirim_ulang(999999999)', 'kirim ulang email yang tidak ada');
select sipintas.kp_email_kirim_ulang(:'eid'::bigint) as baru \gset
select pg_temp.cek((select x.status = 'antre' and x.jenis = 'pembaruan'
                    from jsonb_to_recordset(sipintas.kp_email_admin(500) -> 'antrean') as x(id bigint, status text, jenis text) where x.id = :'baru'::bigint),
       'admin mengirim ulang email gagal → antrean baru');
select pg_temp.harus_gagal(format('select sipintas.kp_email_kirim_ulang(%s)', :'baru'), 'kirim ulang email yang masih antre');
select sipintas.kp_email_batal(:'baru'::bigint);
select pg_temp.cek(pg_temp.n_antre(:'pen_d', 'antre') = 0, 'admin membatalkan email yang masih antre');
select pg_temp.harus_gagal(format('select sipintas.kp_email_batal(%s)', pg_temp.id_status('terkirim')),
       'membatalkan email yang sudah terkirim');

-- ---------- 10. Email mati lagi → kirim ulang nilai tidak mengirim email ----------
select sipintas.kp_email_atur('{"aktif":false}') is not null as x \gset
select sipintas.kp_buka_kunci(:'pen_d', 'tanpa email');
select pg_temp.sebagai(pg_temp.email('DYN'));
select count(*) as sebelum from sipintas.kp_kelompok where id = :'kel1' \gset
reset role;
select count(*) as n0 from sipintas.kp_email_antrean \gset
set role authenticated;
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 74), true) is not null as x \gset
reset role;
select pg_temp.cek((select count(*) from sipintas.kp_email_antrean) = :n0, 'email dimatikan admin → pengiriman nilai berikutnya tanpa email');

-- ---------- 11. Kegagalan menyusun email tidak menggagalkan nilai ----------
update sipintas.kp_email_pengaturan set aktif = true where id = 1;
alter table sipintas.kp_email_antrean add constraint uji_tolak_semua check (false) not valid;
select sipintas.kp_buka_kunci(:'pen_d', 'uji galat') from (select pg_temp.sebagai('sigitm@ugm.ac.id')) s;
set role authenticated;
select pg_temp.sebagai(pg_temp.email('DYN'));
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 74), true) ->> 'status' as st \gset
reset role;
select pg_temp.cek(:'st' = 'final' and (select count(*) from sipintas.kp_email_antrean) = :n0,
       'antrean email gagal dibuat → nilai tetap final (hanya peringatan)');
alter table sipintas.kp_email_antrean drop constraint uji_tolak_semua;

-- ---------- 12. Bersihkan data uji ----------
delete from sipintas.kp_email_antrean where data ->> 'periode' = '2033/2034';
update sipintas.kp_email_pengaturan set aktif = false, cc = array['sigitm@ugm.ac.id'], balas_ke = 'sigitm@ugm.ac.id' where id = 1;
update private.kp_email_gerbang set token_hash = null, kontak_at = null, kuota_sisa = null, versi_gas = null, galat_terakhir = null where id = 1;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select (sipintas.kp_hapus_periode(:'per', '2033/2034') ->> 'kelompok')::int as nk \gset
\echo LULUS: uji email penilaian KP
