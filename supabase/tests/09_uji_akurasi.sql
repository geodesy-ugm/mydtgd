-- Uji RLS & RPC AKURASI (DB uji tests/db_akurasi.sh: semua migrasi + impor 000900 + orang uji).
-- Orang uji: calvin (superadmin), cecep.pratama (dosen, admin AKURASI dari migrasi 000800), herisutanta (dosen biasa),
-- dosen.admin (dosen), mhs.satu (mahasiswa — tanpa akses), helmy (tendik — tanpa akses), tamu.luar (tamu).
\set ON_ERROR_STOP 1
\pset tuples_only on

create or replace function pg_temp.sebagai(p_email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.cek(ok boolean, pesan text) returns void language plpgsql as $$
begin if not ok then raise exception 'GAGAL: %', pesan; end if; raise notice 'OK  %', pesan; end $$;

-- 0. akses aplikasi
select pg_temp.cek((select akses_dasar from core.aplikasi where id = 'akurasi') = array['dosen'], 'akses dasar akurasi = dosen');

-- 1. anon ditolak
reset role; set role anon;
do $$ begin
  begin perform 1 from akurasi.lamtek; raise exception 'anon bisa membaca';
  exception when insufficient_privilege then raise notice 'OK  anon ditolak membaca lamtek'; end;
  begin perform akurasi.saya(); raise exception 'anon bisa memanggil saya()';
  exception when insufficient_privilege then raise notice 'OK  anon ditolak memanggil RPC'; end;
end $$;
reset role;

-- 2. dosen biasa: baca semua, simulasi boleh, kelola relasi/prioritas/tautan/status ditolak, tulis langsung ditolak
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select count(*) from akurasi.lamtek) = 173, 'dosen melihat 173 indikator LAMTEK');
select pg_temp.cek((select count(*) from akurasi.iabee) = 52, 'dosen melihat 52 item IABEE');
select pg_temp.cek((select count(*) from akurasi.relasi) = 7, 'dosen melihat 7 grup relasi');
select pg_temp.cek((select count(*) from akurasi.status_akreditasi) = 4, 'dosen melihat 4 status akreditasi');
select pg_temp.cek((select count(*) from akurasi.simulasi) = 4, 'dosen melihat 4 simulasi lama');
select pg_temp.cek((akurasi.saya() ->> 'admin')::boolean = false and akurasi.saya() ->> 'level' = 'pengguna', 'saya(): dosen pengguna, bukan admin');
select pg_temp.cek(akurasi.versi_relasi() is not null, 'dosen bisa membaca versi relasi');
do $$ begin
  begin perform akurasi.simpan_relasi('[]'::jsonb); raise exception 'dosen bisa menyimpan relasi';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak menyimpan relasi'; end;
  begin perform akurasi.atur_prioritas('LAMTEK_S1_0001', 'Ya'); raise exception 'dosen bisa atur prioritas';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak atur prioritas'; end;
  begin perform akurasi.simpan_tautan('LAMTEK_S1_0001', 'https://drive.google.com/x'); raise exception 'dosen bisa simpan tautan';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak simpan tautan'; end;
  begin perform akurasi.simpan_status(1, '{"prodi":"S1","lembaga":"IABEE","status":"X","tanggal_berakhir":"2030-01-01"}'); raise exception 'dosen bisa ubah status';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak ubah status'; end;
  begin perform akurasi.hapus_status(1); raise exception 'dosen bisa hapus status';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak hapus status'; end;
  begin insert into akurasi.relasi (topik) values ('Coba'); raise exception 'insert langsung lolos';
  exception when insufficient_privilege then raise notice 'OK  insert relasi langsung ditolak'; end;
  begin update akurasi.lamtek set rumus_indikator = 'return 4;'; raise exception 'update rumus lolos';
  exception when insufficient_privilege then raise notice 'OK  update rumus langsung ditolak'; end;
  begin delete from akurasi.simulasi; raise exception 'delete simulasi langsung lolos';
  exception when insufficient_privilege then raise notice 'OK  delete simulasi langsung ditolak'; end;
end $$;

-- simulasi LAMTEK oleh dosen: ID asing dibuang, nilai > 4 → 0, vars non-angka dibuang, link non-URL ditolak
create temp table if not exists t_sim (id uuid, kode text);
grant all on t_sim to authenticated;
insert into t_sim select id, kode from akurasi.simpan_simulasi(jsonb_build_object(
  'nama', 'Uji dosen S1', 'instrumen', 'LAMTEK', 'jenjang', 'S1', 'total_skor', 321.456, 'hasil', 'TERAKREDITASI',
  'parameter', jsonb_build_object('NDTPS', 12, 'NM', 300, 'X', 1),
  'detail', jsonb_build_object(
    'LAMTEK_S1_0001', jsonb_build_object('nilai', 3.5, 'link', 'https://drive.google.com/a', 'vars', '{}'::jsonb),
    'LAMTEK_S1_0008', jsonb_build_object('nilai', 3, 'link', '', 'vars', jsonb_build_object('N1', 10, 'N2', 10, 'N3', 10, 'NDTPS', 10, 'jahat', '<x>')),
    'LAMTEK_S1_0002', jsonb_build_object('nilai', 9, 'link', ''),
    'LAMTEK_S2_0001', jsonb_build_object('nilai', 4, 'link', ''),
    'BUKAN_ID', jsonb_build_object('nilai', 4))));
select pg_temp.cek((select count(*) from akurasi.simulasi s join t_sim t using (id)) = 1, 'dosen menyimpan simulasi');
select pg_temp.cek((select kode ~ '^SIM-[0-9]{14}$' from t_sim), 'kode simulasi SIM-YYYYMMDDHHMMSS');
select pg_temp.cek((select s.detail ?& array['LAMTEK_S1_0001','LAMTEK_S1_0008','LAMTEK_S1_0002'] and not s.detail ? 'LAMTEK_S2_0001'
                    and not s.detail ? 'BUKAN_ID' from akurasi.simulasi s join t_sim t using (id)), 'ID jenjang lain & ID asing dibuang');
select pg_temp.cek((select (s.detail -> 'LAMTEK_S1_0002' ->> 'nilai')::numeric = 0 from akurasi.simulasi s join t_sim t using (id)), 'nilai di luar 0–4 → 0');
select pg_temp.cek((select not (s.detail -> 'LAMTEK_S1_0008' -> 'vars') ? 'jahat' and (s.detail -> 'LAMTEK_S1_0008' -> 'vars' ->> 'N1')::int = 10
                    from akurasi.simulasi s join t_sim t using (id)), 'vars non-angka dibuang, angka disimpan');
select pg_temp.cek((select s.parameter = '{"NM": 300, "NDTPS": 12}'::jsonb and s.total_skor = 321.46 from akurasi.simulasi s join t_sim t using (id)), 'parameter disaring, skor dibulatkan 2 desimal');
select pg_temp.cek((select s.email_pembuat = 'herisutanta@ugm.ac.id' and s.dibuat_oleh is not null from akurasi.simulasi s join t_sim t using (id)), 'pembuat tercatat dari sesi (bukan dari isi request)');
do $$ begin
  begin perform akurasi.simpan_simulasi('{"nama":"x","instrumen":"LAMTEK","jenjang":"S1","detail":{"LAMTEK_S1_0001":{"nilai":1,"link":"javascript:alert(1)"}}}'); raise exception 'link berbahaya lolos';
  exception when raise_exception then raise notice 'OK  link bukti non-URL ditolak'; end;
  begin perform akurasi.simpan_simulasi('{"nama":"x","instrumen":"AMI","jenjang":"S1","detail":{}}'); raise exception 'instrumen asing lolos';
  exception when raise_exception then raise notice 'OK  instrumen asing ditolak'; end;
  begin perform akurasi.simpan_simulasi('{"nama":"","instrumen":"LAMTEK","jenjang":"S1","detail":{}}'); raise exception 'nama kosong lolos';
  exception when raise_exception then raise notice 'OK  nama kosong ditolak'; end;
end $$;
-- simulasi IABEE: jenjang dipaksa S1, nilai selain A/C/W/D → kosong
insert into t_sim select id, kode from akurasi.simpan_simulasi('{"nama":"Uji IABEE","instrumen":"IABEE","jenjang":"S3","hasil":"ACCREDITED","detail":{"IABEE_S1_0001":{"nilai":"A","deskripsi":"ok","link":""},"IABEE_S1_0002":{"nilai":"Z","link":""}}}');
select pg_temp.cek((select s.jenjang = 'S1' and s.total_skor is null and s.detail -> 'IABEE_S1_0002' ->> 'nilai' = '' and s.detail -> 'IABEE_S1_0001' ->> 'deskripsi' = 'ok'
                    from akurasi.simulasi s join t_sim t using (id) where s.instrumen = 'IABEE'), 'IABEE: jenjang S1, nilai tak dikenal → kosong');
select pg_temp.cek((select count(*) from t_sim) = 2, 'dua simulasi tersimpan');
-- dosen tidak bisa menghapus simulasi orang lain
do $$ begin
  begin perform akurasi.hapus_simulasi((select id from akurasi.simulasi where kode = 'SIM-20260501193457')); raise exception 'dosen menghapus simulasi orang lain';
  exception when insufficient_privilege then raise notice 'OK  dosen ditolak menghapus simulasi orang lain'; end;
end $$;
select pg_temp.cek(akurasi.hapus_simulasi((select id from t_sim where kode in (select kode from akurasi.simulasi where instrumen = 'IABEE'))) like 'SIM-%', 'dosen menghapus simulasinya sendiri');
reset role;

-- 3. mahasiswa, tendik, tamu, email asing: tanpa akses
select pg_temp.sebagai('mhs.satu@mail.ugm.ac.id');
select pg_temp.cek((select count(*) from akurasi.lamtek) = 0 and (select count(*) from akurasi.simulasi) = 0 and akurasi.saya() is null, 'mahasiswa: kosong, saya() null');
do $$ begin
  begin perform akurasi.simpan_simulasi('{"nama":"x","instrumen":"LAMTEK","jenjang":"S1","detail":{}}'); raise exception 'mahasiswa bisa simulasi';
  exception when insufficient_privilege then raise notice 'OK  mahasiswa ditolak menyimpan simulasi'; end;
end $$;
reset role;
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek((select count(*) from akurasi.iabee) = 0 and akurasi.saya() is null, 'tendik tanpa akses: kosong');
reset role;
select pg_temp.sebagai('orang.asing@gmail.com');
select pg_temp.cek((select count(*) from akurasi.relasi) = 0 and akurasi.saya() is null and akurasi.versi_relasi() is null, 'email tak terdaftar: kosong');
reset role;
-- tendik diberi akses pengguna lewat core.akses → boleh baca & simulasi; dosen dicabut → tidak
insert into core.akses (orang_id, aplikasi_id, level) select id, 'akurasi', 'pengguna' from core.orang where email = 'helmy@ugm.ac.id' on conflict do nothing;
insert into core.akses (orang_id, aplikasi_id, level) select id, 'akurasi', 'cabut' from core.orang where email = 'dosen.admin@ugm.ac.id' on conflict do nothing;
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek((select count(*) from akurasi.lamtek) = 173 and akurasi.saya() ->> 'level' = 'pengguna', 'tendik + akses pengguna: bisa membaca');
reset role;
select pg_temp.sebagai('dosen.admin@ugm.ac.id');
select pg_temp.cek((select count(*) from akurasi.lamtek) = 0 and akurasi.saya() is null, 'dosen dengan akses cabut: kosong');
reset role;
delete from core.akses where aplikasi_id = 'akurasi' and orang_id in (select id from core.orang where email in ('helmy@ugm.ac.id','dosen.admin@ugm.ac.id'));

-- 4. admin AKURASI (cecep): kelola relasi, prioritas, tautan, status, hapus simulasi siapa pun
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((akurasi.saya() ->> 'admin')::boolean and akurasi.saya() ->> 'level' = 'admin', 'cecep = admin AKURASI');
create temp table if not exists t_v (v text);
grant all on t_v to authenticated;
insert into t_v select akurasi.versi_relasi();
-- ubah: hapus grup 7, ganti nama grup 1 + tambah S1, tambah grup baru
select pg_temp.cek(akurasi.simpan_relasi((
  select jsonb_agg(x order by o) from (
    select r.urutan o, jsonb_build_object('id', r.id, 'topik', case when r.urutan = 1 then 'Kerja Sama (diubah)' else r.topik end,
      'iabee', to_jsonb(r.iabee), 'lamtek_s1', case when r.urutan = 1 then '["LAMTEK_S1_0008","LAMTEK_S1_0009"]'::jsonb else to_jsonb(r.lamtek_s1) end,
      'lamtek_s2', to_jsonb(r.lamtek_s2), 'lamtek_s3', to_jsonb(r.lamtek_s3), 'tipe_dukungan', r.tipe_dukungan) x
    from akurasi.relasi r where r.urutan <> 7
    union all select 99, '{"id":null,"topik":"Grup Baru Uji","iabee":["IABEE_S1_0010"],"lamtek_s3":["LAMTEK_S3_0001"],"tipe_dukungan":"Kualitatif","keterangan":"uji"}'::jsonb
  ) s), (select v from t_v)) is not null, 'admin menyimpan relasi');
select pg_temp.cek((select count(*) from akurasi.relasi) = 7 and exists (select 1 from akurasi.relasi where topik = 'Kerja Sama (diubah)' and lamtek_s1 = array['LAMTEK_S1_0008','LAMTEK_S1_0009'])
                   and exists (select 1 from akurasi.relasi where topik = 'Grup Baru Uji' and urutan = 7 and tipe_dukungan = 'Kualitatif')
                   and not exists (select 1 from akurasi.relasi where topik = 'Kinerja dan Evaluasi Lulusan'), 'relasi: ubah, tambah, hapus tersimpan');
select pg_temp.cek((select diubah_oleh = private.orang_saya() from akurasi.relasi where topik = 'Kerja Sama (diubah)'), 'diubah_oleh tercatat');
do $$ begin
  -- versi lama → konflik
  begin perform akurasi.simpan_relasi('[]'::jsonb, (select v from t_v)); raise exception 'versi lama lolos';
  exception when serialization_failure then raise notice 'OK  simpan dengan versi kedaluwarsa ditolak'; end;
  begin perform akurasi.simpan_relasi('[{"topik":"Uji","lamtek_s1":["LAMTEK_S2_0001"]}]'::jsonb); raise exception 'ID salah kolom lolos';
  exception when foreign_key_violation then raise notice 'OK  ID LAMTEK S2 di kolom S1 ditolak'; end;
  begin perform akurasi.simpan_relasi('[{"topik":"Uji","iabee":["IABEE_S1_0001","IABEE_S1_0001"]}]'::jsonb); raise exception 'ID ganda lolos';
  exception when raise_exception then raise notice 'OK  ID ganda dalam grup ditolak'; end;
  begin perform akurasi.simpan_relasi('[{"topik":" "}]'::jsonb); raise exception 'topik kosong lolos';
  exception when raise_exception then raise notice 'OK  topik kosong ditolak'; end;
end $$;
select pg_temp.cek((select count(*) from akurasi.relasi) = 7, 'relasi utuh setelah penyimpanan yang gagal');
-- prioritas
select pg_temp.cek(akurasi.atur_prioritas('LAMTEK_S1_0001', 'Ya') = 'Ya', 'admin: atur prioritas LAMTEK');
select pg_temp.cek((select prioritas from akurasi.lamtek where id = 'LAMTEK_S1_0001'), 'admin: prioritas LAMTEK Ya tersimpan');
select pg_temp.cek(akurasi.atur_prioritas('IABEE_S1_0002', 'Tinggi') = 'Tinggi', 'admin: atur IABEE');
select pg_temp.cek((select bobot_perhatian from akurasi.iabee where id = 'IABEE_S1_0002') = 'Tinggi', 'admin: IABEE Tinggi tersimpan');
select pg_temp.cek(akurasi.atur_prioritas('IABEE_S1_0002', '') = '', 'admin: kosongkan IABEE');
select pg_temp.cek((select bobot_perhatian from akurasi.iabee where id = 'IABEE_S1_0002') is null, 'admin: IABEE dikosongkan tersimpan');
do $$ begin
  begin perform akurasi.atur_prioritas('LAMTEK_S1_0001', 'Tinggi'); raise exception 'nilai salah lolos';
  exception when raise_exception then raise notice 'OK  prioritas LAMTEK selain Ya/Tidak ditolak'; end;
  begin perform akurasi.atur_prioritas('LAMTEK_S1_9999', 'Ya'); raise exception 'ID tak ada lolos';
  exception when raise_exception then raise notice 'OK  komponen tak dikenal ditolak'; end;
end $$;
-- tautan bukti
select pg_temp.cek(akurasi.simpan_tautan('LAMTEK_S1_0001', ' https://drive.google.com/drive/folders/abc ') = 'https://drive.google.com/drive/folders/abc', 'admin menyimpan tautan bukti');
select pg_temp.cek(akurasi.simpan_tautan('LAMTEK_S1_0001', '') is null, 'tautan kosong');
select pg_temp.cek(not exists (select 1 from akurasi.tautan_bukti), 'tautan kosong = terhapus');
do $$ begin
  begin perform akurasi.simpan_tautan('LAMTEK_S1_0001', 'javascript:alert(1)'); raise exception 'tautan berbahaya lolos';
  exception when raise_exception then raise notice 'OK  tautan non-https ditolak'; end;
end $$;
-- status akreditasi
select pg_temp.cek((akurasi.simpan_status(1, '{"prodi":"S1","lembaga":"IABEE","status":"Accredited","tanggal_diperoleh":"2024-04-01","tanggal_berakhir":"2029-03-31","sertifikat":"https://drive.google.com/file/d/1vfG4IvQuk62ylqJgUmEtz1HOWiqfpkYi/view?usp=sharing"}')).sertifikat_drive_id = '1vfG4IvQuk62ylqJgUmEtz1HOWiqfpkYi', 'admin mengubah status (ID Drive diekstrak)');
do $$ begin
  begin perform akurasi.simpan_status(null, '{"prodi":"S1","lembaga":"IABEE","status":"Uji","tanggal_berakhir":"2030-01-01"}'); raise exception 'duplikat prodi+lembaga lolos';
  exception when raise_exception then raise notice 'OK  status ganda prodi+lembaga ditolak'; end;
  begin perform akurasi.simpan_status(2, '{"prodi":"S1","lembaga":"LAM Teknik","status":"Unggul","tanggal_berakhir":"","sertifikat":""}'); raise exception 'tanggal kosong lolos';
  exception when raise_exception then raise notice 'OK  tanggal berakhir wajib'; end;
  begin perform akurasi.simpan_status(2, '{"prodi":"S1","lembaga":"LAM Teknik","status":"Unggul","tanggal_berakhir":"2029-12-20","sertifikat":"https://example.com/x"}'); raise exception 'sertifikat non-Drive lolos';
  exception when raise_exception then raise notice 'OK  sertifikat bukan Drive ditolak'; end;
end $$;
-- admin boleh menghapus simulasi siapa pun
select pg_temp.cek(akurasi.hapus_simulasi((select id from t_sim t where exists (select 1 from akurasi.simulasi s where s.id = t.id))) like 'SIM-%', 'admin menghapus simulasi dosen lain');
reset role;

-- 5. superadmin (calvin) = admin AKURASI
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((akurasi.saya() ->> 'superadmin')::boolean and (akurasi.saya() ->> 'admin')::boolean, 'calvin superadmin');
select pg_temp.cek(akurasi.atur_prioritas('LAMTEK_S1_0001', 'Tidak') = 'Tidak', 'superadmin mengubah prioritas');
reset role;

-- 6. audit
select pg_temp.cek((select count(*) from core.audit_log where skema = 'akurasi' and tabel = 'relasi' and aksi = 'DELETE') >= 1, 'audit: grup relasi terhapus tercatat');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'akurasi' and tabel = 'simulasi' and aksi = 'DELETE' and aktor_email = 'cecep.pratama@ugm.ac.id') = 1, 'audit: hapus simulasi oleh admin tercatat');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'akurasi' and tabel = 'lamtek' and aksi = 'UPDATE' and aktor_email = 'calvin.wijaya@mail.ugm.ac.id') >= 1, 'audit: perubahan prioritas tercatat');
select 'SEMUA UJI AKURASI LULUS';
