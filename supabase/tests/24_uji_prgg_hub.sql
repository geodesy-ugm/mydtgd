-- =====================================================================
-- Uji Pendaftaran PRGG lewat Hub Mahasiswa (jembatan, DRAF superadmin) — migrasi 20261208002000_prgg_hub_pendaftaran.sql.
-- DB uji: tests/db_prgg_hub.sh. Mahasiswa uji fiktif (25/9994xx) dibuat di sini; superadmin = calvin.wijaya@.
-- Alur: akses → pengaturan tahap → Tahap I (kelompok mandiri, undangan, ajukan, revisi, setujui + alihkan pembimbing →
-- kelompok PRGG I & II) → ganti anggota → tautan per mata kuliah → log bimbingan + periksa dosen → Tahap II (tema dosen,
-- bidding perorangan, tetapkan, batal) → konflik dengan unggah CSV → keamanan → audit. Berhenti pada kegagalan pertama.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, false) $$;
create or replace function pg_temp.email(k text) returns text language sql as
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
create or replace function pg_temp.mhs(n text) returns uuid language sql as
$$ select m.orang_id from core.mahasiswa m where m.nim = '25/9994' || n || '/TK/994' || n $$;
create or replace function pg_temp.nim(n text) returns text language sql as $$ select '25/9994' || n || '/TK/994' || n $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- mahasiswa uji: 01..12 diberi akses prggdaftar; 13 tidak
do $$
declare i int; v uuid;
begin
  for i in 1..13 loop
    insert into core.orang (email, nama, catatan) values (format('hubprgg%s@mail.ugm.ac.id', i), format('Hub PRGG Uji %s', i), 'uji hub PRGG')
    on conflict do nothing returning id into v;
    if v is null then select id into v from core.orang where email = format('hubprgg%s@mail.ugm.ac.id', i); end if;
    insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v, format('25/9994%s/TK/994%s', lpad(i::text, 2, '0'), lpad(i::text, 2, '0')), 2025, 'S1')
    on conflict do nothing;
    if i <= 12 then insert into core.akses (orang_id, aplikasi_id, level) values (v, 'prggdaftar', 'pengguna') on conflict do nothing; end if;
  end loop;
end $$;
select pg_temp.mhs('01') as m1, pg_temp.mhs('02') as m2, pg_temp.mhs('03') as m3, pg_temp.mhs('04') as m4, pg_temp.mhs('05') as m5,
       pg_temp.mhs('06') as m6, pg_temp.mhs('07') as m7, pg_temp.mhs('08') as m8, pg_temp.mhs('09') as m9, pg_temp.mhs('10') as m10,
       pg_temp.mhs('11') as m11, pg_temp.mhs('12') as m12, pg_temp.mhs('13') as m13 \gset
select orang_id as dyn from core.dosen where kode_dosen = 'DYN' \gset
select orang_id as hst from core.dosen where kode_dosen = 'HST' \gset
select orang_id as nrw from core.dosen where kode_dosen = 'NRW' \gset
set role authenticated;
-- periode PRGG baru (PRGG I & II, peran & rubrik disalin)
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_buat_periode('2030/2031', 'PRGG 2030/2031 (uji hub)', null, null, null, null) as per \gset
select (select id from sipintas.prgg_mk where periode_id = :'per' and kode = 'prgg1') as mk1,
       (select id from sipintas.prgg_mk where periode_id = :'per' and kode = 'prgg2') as mk2 \gset

-- ---------- 1. Akses jembatan ----------
select pg_temp.sebagai('hubprgg13@mail.ugm.ac.id');
select pg_temp.cek(sipintas.prgg_hub_saya() is null and (sipintas.hub_mhs_saya() ->> 'prgg')::boolean = false,
       'mahasiswa tanpa akses prggdaftar: hub PRGG null (draf belum dibuka untuk semua)');
select pg_temp.harus_gagal('select sipintas.prgg_daftar_buat()', 'mahasiswa tanpa akses membuat pengajuan');
select pg_temp.cek(not (core.portal_saya() -> 'apps') @? '$[*] ? (@.id == "prggdaftar")', 'portal: mahasiswa tanpa akses tidak mendapat prggdaftar');
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select pg_temp.cek((core.portal_saya() -> 'apps') @? '$[*] ? (@.id == "prggdaftar")'
              and (sipintas.hub_mhs_saya() ->> 'prgg')::boolean and not (sipintas.hub_mhs_saya() ->> 'kp')::boolean,
       'mahasiswa uji coba: akses PRGG saja (tab KP tidak tampil)');
select pg_temp.cek(sipintas.prgg_hub_saya() -> 'periode' = 'null'::jsonb, 'belum ada periode pendaftaran yang diatur');
select pg_temp.harus_gagal('select sipintas.prgg_daftar_buat()', 'membuat pengajuan saat belum ada periode pendaftaran');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek(sipintas.prgg_hub_saya() is null, 'dosen biasa tidak membuka hub PRGG');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_admin_data(%L)$$, :'per'), 'dosen biasa melihat data pendaftaran');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_atur_simpan(%L, '{"tahap1_buka":true}')$$, :'per'), 'dosen membuka tahap');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_admin_data(%L)$$, :'per'), 'admin PRGG (bukan superadmin) belum verifikator selama draf');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((sipintas.hub_mhs_saya() ->> 'prgg')::boolean and (sipintas.hub_mhs_saya() ->> 'kp')::boolean
              and (sipintas.hub_mhs_saya() ->> 'prgg_admin')::boolean, 'superadmin: kedua tab + verifikator');
select pg_temp.harus_gagal('select * from sipintas.prgg_daftar', 'tabel pendaftaran tidak bisa dibaca langsung');
select pg_temp.harus_gagal('select * from sipintas.prgg_tema', 'tabel tema tidak bisa dibaca langsung');
select pg_temp.harus_gagal('select * from sipintas.prgg_bid', 'tabel bid tidak bisa dibaca langsung');

-- ---------- 2. Pengaturan tahap ----------
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_atur_simpan(%L, '{"anggota_min":6,"anggota_maks":4}')$$, :'per'), 'anggota min > maks');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_atur_simpan(%L, '{"halo":1}')$$, :'per'), 'kolom tak dikenal');
select sipintas.prgg_daftar_atur_simpan(:'per', '{"tahap1_buka":true,"anggota_min":3,"anggota_maks":4,"bid_maks":2,"batas_tahap1":"2030-08-31"}') ->> 'tahap1_buka' as t1 \gset
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select pg_temp.cek(:'t1' = 'true' and sipintas.prgg_hub_saya() -> 'periode' ->> 'kode' = '2030/2031'
              and jsonb_array_length(sipintas.prgg_hub_saya() -> 'periode' -> 'mk') = 2
              and sipintas.prgg_hub_saya() ->> 'alasan_bid' like '%Tahap II%belum%',
       'periode pendaftaran tampil di hub (PRGG I & II, Tahap I buka, bidding belum)');

-- ---------- 3. Tahap I: kelompok mandiri ----------
select sipintas.prgg_daftar_buat() ->> 'id' as d1 \gset
select pg_temp.cek((select j ->> 'status' = 'draf' and (j -> 'anggota' -> 0 ->> 'ketua')::boolean from (select sipintas.prgg_hub_saya() -> 'aktif' j) x),
       'ketua membuat pengajuan (draf, ketua otomatis anggota)');
select pg_temp.harus_gagal('select sipintas.prgg_daftar_buat()', 'ketua membuat pengajuan kedua');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_undang(%L, '25-999402')$$, :'d1'), 'undang: format NIM salah');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_undang(%L, '25/888888/TK/88888')$$, :'d1'), 'undang: NIM belum terdaftar');
select sipintas.prgg_daftar_undang(:'d1', pg_temp.nim('02')) is not null as x \gset
select sipintas.prgg_daftar_undang(:'d1', ' ' || lower(pg_temp.nim('03')) || ' ') is not null as x \gset
select sipintas.prgg_daftar_undang(:'d1', pg_temp.nim('04')) is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_undang(%L, %L)$$, :'d1', pg_temp.nim('05')), 'undang melebihi maks. 4 anggota');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_undang(%L, %L)$$, :'d1', pg_temp.nim('02')), 'undang NIM yang sama dua kali');
select sipintas.prgg_daftar_simpan(:'d1', jsonb_build_object('judul', 'Pemetaan banjir   Kali Code', 'deskripsi', 'UAV + LiDAR',
       'calon_pembimbing_id', :'dyn')) ->> 'judul' as j \gset
select pg_temp.cek(:'j' = 'Pemetaan banjir Kali Code', 'ketua menyimpan tema & calon pembimbing (spasi dirapikan)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_simpan(%L, '{"status":"disetujui"}')$$, :'d1'), 'ketua mengubah kolom terlarang');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_ajukan(%L)$$, :'d1'), 'ajukan saat undangan belum dijawab');
-- anggota
select pg_temp.sebagai('hubprgg2@mail.ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.prgg_hub_saya() -> 'undangan') = 1 and sipintas.prgg_hub_saya() -> 'aktif' = 'null'::jsonb,
       'anggota melihat undangan');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_simpan(%L, '{"judul":"x"}')$$, :'d1'), 'anggota (bukan ketua) mengubah pengajuan');
select sipintas.prgg_daftar_respons(:'d1', true) is not null as x \gset
select pg_temp.sebagai('hubprgg3@mail.ugm.ac.id');
select sipintas.prgg_daftar_respons(:'d1', true) is not null as x \gset
select pg_temp.sebagai('hubprgg4@mail.ugm.ac.id');
select sipintas.prgg_daftar_respons(:'d1', false) is null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_respons(%L, true)$$, :'d1'), 'menjawab undangan dua kali');
select pg_temp.sebagai('hubprgg2@mail.ugm.ac.id');
select pg_temp.harus_gagal('select sipintas.prgg_daftar_buat()', 'anggota yang sudah bergabung membuat pengajuan lain');
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select sipintas.prgg_daftar_ajukan(:'d1') ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'diajukan', 'ketua mengajukan (3 anggota ≥ minimal 3, 1 menolak)');
select sipintas.prgg_daftar_ajukan(:'d1', false) ->> 'status' as st \gset
select sipintas.prgg_daftar_ajukan(:'d1') ->> 'status' as st2 \gset
select pg_temp.cek(:'st' = 'draf' and :'st2' = 'diajukan', 'tarik lalu ajukan ulang');
-- kelompok kedua (kurang anggota)
select pg_temp.sebagai('hubprgg4@mail.ugm.ac.id');
select sipintas.prgg_daftar_buat() ->> 'id' as d2 \gset
select sipintas.prgg_daftar_simpan(:'d2', jsonb_build_object('judul', 'Deformasi jembatan', 'calon_pembimbing_id', :'dyn')) is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_ajukan(%L)$$, :'d2'), 'ajukan dengan anggota < minimal');
select sipintas.prgg_daftar_undang(:'d2', pg_temp.nim('05')) is not null as x \gset
select sipintas.prgg_daftar_undang(:'d2', pg_temp.nim('06')) is not null as x \gset
select pg_temp.sebagai('hubprgg5@mail.ugm.ac.id');
select sipintas.prgg_daftar_respons(:'d2', true) is not null as x \gset
select pg_temp.sebagai('hubprgg6@mail.ugm.ac.id');
select sipintas.prgg_daftar_respons(:'d2', true) is not null as x \gset
select pg_temp.sebagai('hubprgg4@mail.ugm.ac.id');
select sipintas.prgg_daftar_ajukan(:'d2') ->> 'status' as st \gset

-- ---------- 4. Keputusan verifikator: revisi, setujui (alihkan pembimbing) ----------
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((select count(*) from jsonb_array_elements(sipintas.prgg_daftar_admin_data(:'per') -> 'daftar') e where e ->> 'status' = 'diajukan') = 2,
       'verifikator melihat 2 usulan diajukan');
select pg_temp.cek((select usulan_menunggu from sipintas.prgg_daftar_beban(:'per') where orang_id = :'dyn') = 2, 'beban: DYN diusulkan 2 kelompok');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_putuskan(%L, 'revisi', '{}')$$, :'d1'), 'revisi tanpa catatan');
select sipintas.prgg_daftar_putuskan(:'d1', 'revisi', '{"catatan":"Perjelas lokasi studi."}') ->> 'status' as st \gset
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select pg_temp.cek(:'st' = 'revisi' and sipintas.prgg_hub_saya() -> 'aktif' ->> 'catatan_admin' = 'Perjelas lokasi studi.', 'revisi + catatan terlihat mahasiswa');
select sipintas.prgg_daftar_simpan(:'d1', '{"deskripsi":"Kali Code, Yogyakarta"}') is not null as x \gset
select sipintas.prgg_daftar_ajukan(:'d1') ->> 'status' as st \gset
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_daftar_putuskan(:'d1', 'setujui', '{"catatan":"OK"}') as r \gset
select pg_temp.cek(:'r'::jsonb ->> 'status' = 'disetujui' and (:'r'::jsonb ->> 'kelompok_no')::int = 1
              and jsonb_array_length(:'r'::jsonb -> 'pembimbing') = 2
              and (select bool_and(e ->> 'id' = :'dyn') from jsonb_array_elements(:'r'::jsonb -> 'pembimbing') e),
       'setujui: kelompok 1 dibuat, pembimbing DYN untuk PRGG I & II');
select (:'r'::jsonb ->> 'kelompok_id') as kel1 \gset
reset role;
select pg_temp.cek((select judul = 'Pemetaan banjir Kali Code' from sipintas.prgg_kelompok where id = :'kel1')
              and (select string_agg(m.nim, ',' order by a.urutan) from sipintas.prgg_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id
                    where a.kelompok_id = :'kel1') = pg_temp.nim('01') || ',' || pg_temp.nim('02') || ',' || pg_temp.nim('03')
              and (select count(*) from sipintas.prgg_penilaian where kelompok_id = :'kel1') = 2,
       'kelompok penilaian: judul, 3 anggota (ketua pertama), 2 penugasan pembimbing');
set role authenticated;
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_putuskan(%L, 'setujui', '{}')$$, :'d1'), 'menyetujui dua kali');
select sipintas.prgg_daftar_putuskan(:'d2', 'setujui', jsonb_build_object('pembimbing_id', :'hst')) as r2 \gset
select pg_temp.cek(:'r2'::jsonb -> 'peringatan' -> 0 ->> 'pesan' like '%dialihkan%' and :'r2'::jsonb -> 'pembimbing' -> 0 ->> 'id' = :'hst'
              and (:'r2'::jsonb ->> 'kelompok_no')::int = 2,
       'setujui dengan pembimbing dialihkan (DYN → HST) + peringatan');
select (:'r2'::jsonb ->> 'kelompok_id') as kel2 \gset
select pg_temp.cek((select kelompok_bimbingan from sipintas.prgg_daftar_beban(:'per') where orang_id = :'dyn') = 1
              and (select kelompok_bimbingan from sipintas.prgg_daftar_beban(:'per') where orang_id = :'hst') = 1, 'beban bimbingan terhitung');
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_simpan(%L, '{"judul":"Ganti"}')$$, :'d1'), 'judul tidak diubah dari hub setelah disetujui');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_hapus(%L)$$, :'d1'), 'hapus kelompok yang sudah disetujui');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_undang(%L, %L)$$, :'d1', pg_temp.nim('07')), 'undang setelah disetujui saat kunci anggota tertutup');

-- ---------- 5. Ganti anggota (buka kunci → minta keluar → setujui) ----------
select pg_temp.sebagai('hubprgg3@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_minta_keluar(%L)$$, :'d1'), 'minta keluar saat kunci tertutup');
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select sipintas.prgg_daftar_kunci(:'d1', false) ->> 'kunci_anggota' as k \gset
select pg_temp.sebagai('hubprgg3@mail.ugm.ac.id');
select sipintas.prgg_daftar_minta_keluar(:'d1') is not null as x \gset
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select sipintas.prgg_daftar_putus_keluar(:'d1', :'m3', true) is not null as x \gset
select sipintas.prgg_daftar_undang(:'d1', pg_temp.nim('07')) is not null as x \gset
select pg_temp.sebagai('hubprgg7@mail.ugm.ac.id');
select sipintas.prgg_daftar_respons(:'d1', true) is not null as x \gset
reset role;
select pg_temp.cek(:'k' = 'false'
              and (select string_agg(m.nim, ',' order by a.urutan) from sipintas.prgg_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id
                    where a.kelompok_id = :'kel1') = pg_temp.nim('01') || ',' || pg_temp.nim('02') || ',' || pg_temp.nim('07'),
       'anggota 03 keluar, 07 bergabung → tersinkron ke kelompok penilaian');
set role authenticated;
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select sipintas.prgg_daftar_serah_ketua(:'d1', :'m2') is not null as x \gset
reset role;
select pg_temp.cek((select m.nim from sipintas.prgg_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id
                     where a.kelompok_id = :'kel1' and a.urutan = 1) = pg_temp.nim('02'), 'serah ketua: urutan kelompok penilaian ikut');
set role authenticated;
select pg_temp.sebagai('hubprgg2@mail.ugm.ac.id');
select sipintas.prgg_daftar_kunci(:'d1', true) ->> 'kunci_anggota' as k \gset

-- ---------- 6. Tautan per mata kuliah & log bimbingan ----------
select pg_temp.sebagai('hubprgg1@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_tautan(%L, %s, '{"link_proposal":"https://x"}')$$, :'d1', :mk1), 'bukan ketua lagi: kirim tautan');
select pg_temp.sebagai('hubprgg2@mail.ugm.ac.id');
select sipintas.prgg_daftar_tautan(:'d1', :mk1, '{"link_proposal":"https://drive.google.com/proposal","link_lap_pendahuluan":"https://drive.google.com/lp"}') -> 'tautan' as t \gset
select sipintas.prgg_daftar_tautan(:'d1', :mk2, '{"link_lap_akhir":"https://drive.google.com/akhir","link_poster":"https://drive.google.com/poster"}') -> 'tautan' as t2 \gset
select pg_temp.cek(jsonb_array_length(:'t2'::jsonb) = 2, 'tautan PRGG I & II tersimpan terpisah');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_tautan(%L, %s, '{"link_poster":"ftp://x"}')$$, :'d1', :mk2), 'tautan bukan http(s)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_tautan(%L, %s, '{"judul":"x"}')$$, :'d1', :mk2), 'kolom tautan tak dikenal');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select link_proposal from sipintas.v_prgg_kartu where kelompok_id = :'kel1' and mk_id = :mk1) = 'https://drive.google.com/proposal'
              or not exists (select 1 from sipintas.v_prgg_kartu where kelompok_id = :'kel1'),
       'kartu dosen membaca tautan dari prgg_tautan (bila peran sudah dibuka)');
select pg_temp.sebagai('hubprgg7@mail.ugm.ac.id');
select sipintas.prgg_bimbingan_simpan(:'d1', jsonb_build_object('tanggal', '2030-09-10', 'mk_id', :mk1, 'topik', 'Diskusi proposal', 'link', 'https://drive.google.com/n1')) as b \gset
select (:'b'::jsonb -> 0 ->> 'id') as b1 \gset
select pg_temp.harus_gagal(format($$select sipintas.prgg_bimbingan_simpan(%L, '{"tanggal":"","topik":"x"}')$$, :'d1'), 'log tanpa tanggal');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bimbingan_simpan(%L, jsonb_build_object('tanggal','2030-09-10','topik','x','mk_id',%s))$$, :'d1',
       (select min(id) from sipintas.prgg_mk where periode_id <> :'per')), 'log untuk mata kuliah periode lain');
select pg_temp.sebagai('hubprgg2@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bimbingan_simpan(%L, jsonb_build_object('id', %L, 'tanggal','2030-09-11','topik','ubah'))$$, :'d1', :'b1'),
       'mengubah log milik anggota lain');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bimbingan_periksa(%L)$$, :'b1'), 'mahasiswa memeriksa log');
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.harus_gagal(format($$select sipintas.prgg_bimbingan_periksa(%L)$$, :'b1'), 'dosen yang bukan pembimbing kelompok memeriksa log');
select pg_temp.cek(sipintas.prgg_bimbingan_kelompok(:'kel1') is null, 'dosen lain tidak melihat log kelompok');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((sipintas.prgg_bimbingan_kelompok(:'kel1') ->> 'boleh_periksa')::boolean
              and jsonb_array_length(sipintas.prgg_bimbingan_kelompok(:'kel1') -> 'bimbingan') = 1, 'pembimbing melihat log dari formulir SIPINTAS');
select sipintas.prgg_bimbingan_periksa(:'b1', 'Lanjutkan ke survei lapangan.') -> 0 ->> 'catatan_dosen' as cat \gset
select pg_temp.sebagai('hubprgg7@mail.ugm.ac.id');
select pg_temp.cek(:'cat' = 'Lanjutkan ke survei lapangan.' and (sipintas.prgg_bimbingan_daftar(:'d1') -> 0 ->> 'diperiksa_oleh') is not null,
       'pembimbing memeriksa + catatan terlihat mahasiswa');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bimbingan_hapus(%L)$$, :'b1'), 'menghapus log yang sudah diperiksa');

-- ---------- 7. Tahap II: tema dosen & bidding perorangan ----------
select pg_temp.sebagai(pg_temp.email('NRW'));
select pg_temp.harus_gagal('select sipintas.prgg_tema_simpan(''{"judul":"Tema NRW"}'')', 'dosen memasang tema saat pemasangan tema belum dibuka');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_daftar_atur_simpan(:'per', '{"tema_buka":true}') is not null as x \gset
select pg_temp.sebagai(pg_temp.email('NRW'));
select sipintas.prgg_tema_simpan('{"judul":"Survei hidrografi waduk","deskripsi":"Batimetri MBES","kbk":"Hidrografi","kuota":3}') ->> 'id' as t1 \gset
select sipintas.prgg_tema_simpan('{"judul":"Kadaster 3D gedung","kuota":4}') ->> 'id' as t2 \gset
select pg_temp.harus_gagal('select sipintas.prgg_tema_simpan(''{"judul":"Kuota besar","kuota":9}'')', 'kuota melebihi maks. anggota');
select pg_temp.harus_gagal('select sipintas.prgg_tema_simpan(''{"judul":"x"}'')', 'judul tema terlalu pendek');
select sipintas.prgg_tema_simpan(jsonb_build_object('judul','Atas nama lain','dosen_id', :'hst')) as tl \gset
select pg_temp.cek(:'tl'::jsonb ->> 'dosen_id' = :'nrw', 'dosen tidak bisa memasang tema atas nama dosen lain (dosen_id diabaikan)');
select sipintas.prgg_tema_hapus((:'tl'::jsonb ->> 'id')::uuid) is null as x \gset
select pg_temp.cek(jsonb_array_length(sipintas.prgg_tema_saya() -> 'tema') = 2, 'dosen melihat 2 temanya');
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.harus_gagal(format($$select sipintas.prgg_tema_simpan(jsonb_build_object('id', %L, 'judul', 'Rebut'))$$, :'t1'), 'dosen mengubah tema dosen lain');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_tema_simpan(jsonb_build_object('judul','Tema admin untuk HST','dosen_id', :'hst', 'kuota', 2)) ->> 'id' as t3 \gset
select pg_temp.sebagai('hubprgg8@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', %L)))$$, :'t1'), 'bidding saat Tahap II belum dibuka');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_daftar_atur_simpan(:'per', '{"tahap2_buka":true,"tema_buka":false}') is not null as x \gset
select pg_temp.sebagai('hubprgg8@mail.ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.prgg_hub_tema()) = 3 and (sipintas.prgg_hub_saya() ->> 'boleh_bid')::boolean, 'mahasiswa melihat 3 tema & boleh bidding');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', %L), jsonb_build_object('tema_id', %L), jsonb_build_object('tema_id', %L)))$$,
       :'t1', :'t2', :'t3'), 'pilihan melebihi bid_maks (2)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', %L), jsonb_build_object('tema_id', %L)))$$, :'t1', :'t1'),
       'tema sama dipilih dua kali');
select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', :'t1', 'alasan', 'Minat hidrografi'), jsonb_build_object('tema_id', :'t2'))) -> 'bid' as b \gset
select pg_temp.cek(jsonb_array_length(:'b'::jsonb) = 2 and :'b'::jsonb -> 0 ->> 'prioritas' = '1' and :'b'::jsonb -> 0 ->> 'alasan' = 'Minat hidrografi',
       'mahasiswa 8 memilih 2 tema berurutan');
select pg_temp.harus_gagal('select sipintas.prgg_daftar_buat()', 'yang sedang bidding membuat kelompok mandiri (tarik pilihan dulu)');
-- 9, 10, 11 bidding
select pg_temp.sebagai('hubprgg9@mail.ugm.ac.id');
select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', :'t1'), jsonb_build_object('tema_id', :'t3'))) is not null as x \gset
select pg_temp.sebagai('hubprgg10@mail.ugm.ac.id');
select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', :'t1'))) is not null as x \gset
select pg_temp.sebagai('hubprgg11@mail.ugm.ac.id');
select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', :'t3'))) is not null as x \gset
select sipintas.prgg_bid_simpan('[]') -> 'bid' as b \gset
select pg_temp.cek(:'b'::jsonb = '[]'::jsonb, 'tarik semua pilihan');
select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', :'t3'))) is not null as x \gset
select pg_temp.sebagai('hubprgg2@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', %L)))$$, :'t1'),
       'anggota kelompok yang disetujui ikut bidding');
select pg_temp.sebagai(pg_temp.email('NRW'));
select pg_temp.cek((select jsonb_array_length(e -> 'peminat') from jsonb_array_elements(sipintas.prgg_tema_saya() -> 'tema') e where e ->> 'id' = :'t1') = 3,
       'dosen melihat 3 peminat temanya');
select pg_temp.harus_gagal(format($$select sipintas.prgg_tema_hapus(%L)$$, :'t1'), 'dosen menghapus tema yang sudah dipilih mahasiswa');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_daftar_admin_data(:'per') as ad \gset
select pg_temp.cek(jsonb_array_length(:'ad'::jsonb -> 'tema') = 3 and jsonb_array_length(:'ad'::jsonb -> 'peserta') = 4,
       'verifikator: 3 tema, 4 mahasiswa ber-bid');
select pg_temp.harus_gagal(format($$select sipintas.prgg_tema_tetapkan(%L, jsonb_build_object('mahasiswa', jsonb_build_array(%L)))$$, :'t1', :'m2'),
       'menetapkan mahasiswa yang sudah berkelompok');
select pg_temp.harus_gagal(format($$select sipintas.prgg_tema_tetapkan(%L, jsonb_build_object('mahasiswa', '[]'::jsonb))$$, :'t1'), 'tetapkan tanpa mahasiswa');
select sipintas.prgg_tema_tetapkan(:'t1', jsonb_build_object('mahasiswa', jsonb_build_array(:'m8', :'m9', :'m10', :'m12'), 'ketua_id', :'m9')) as r3 \gset
select pg_temp.cek(:'r3'::jsonb ->> 'sumber' = 'tema' and :'r3'::jsonb -> 'ketua' ->> 'id' = :'m9' and (:'r3'::jsonb ->> 'kelompok_no')::int = 3
              and :'r3'::jsonb -> 'peringatan' -> 0 ->> 'pesan' like '%melebihi kuota%' and :'r3'::jsonb -> 'pembimbing' -> 0 ->> 'id' = :'nrw',
       'tetapkan tema 1: kelompok 3, ketua 09, pembimbing = pengusul, peringatan kuota (4 > 3) + mahasiswa tanpa bid (12) bisa ditempatkan');
reset role;
select pg_temp.cek((select status from sipintas.prgg_bid where tema_id = :'t1' and mahasiswa_id = :'m8') = 'diterima'
              and (select status from sipintas.prgg_bid where tema_id = :'t2' and mahasiswa_id = :'m8') = 'tidak'
              and (select status from sipintas.prgg_bid where tema_id = :'t3' and mahasiswa_id = :'m9') = 'tidak'
              and (select status from sipintas.prgg_bid where tema_id = :'t3' and mahasiswa_id = :'m11') = 'menunggu'
              and (select judul from sipintas.prgg_kelompok where id = (:'r3'::jsonb ->> 'kelompok_id')::uuid) = 'Survei hidrografi waduk',
       'status bid: terpilih diterima, pilihan lain tidak, yang lain tetap menunggu; judul kelompok = judul tema');
set role authenticated;
select pg_temp.harus_gagal(format($$select sipintas.prgg_tema_tetapkan(%L, jsonb_build_object('mahasiswa', jsonb_build_array(%L)))$$, :'t1', :'m11'),
       'tema yang sudah ditetapkan ditetapkan lagi');
select pg_temp.sebagai('hubprgg8@mail.ugm.ac.id');
select pg_temp.cek(sipintas.prgg_hub_saya() -> 'aktif' ->> 'sumber' = 'tema' and not (sipintas.prgg_hub_saya() ->> 'boleh_bid')::boolean
              and (select (e ->> 'terisi')::boolean from jsonb_array_elements(sipintas.prgg_hub_tema()) e where e ->> 'id' = :'t1'),
       'mahasiswa terpilih melihat kelompoknya; bidding terkunci; tema tampil "terisi"');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', %L)))$$, :'t2'), 'mengubah pilihan setelah ditempatkan');
select pg_temp.sebagai('hubprgg11@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bid_simpan(jsonb_build_array(jsonb_build_object('tema_id', %L)))$$, :'t1'), 'memilih tema yang sudah terisi');
-- batal penetapan
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_tema_batal(:'t1') ->> 'mahasiswa' as n \gset
reset role;
select pg_temp.cek(:'n' = '4' and not exists (select 1 from sipintas.prgg_kelompok where id = (:'r3'::jsonb ->> 'kelompok_id')::uuid)
              and (select status from sipintas.prgg_bid where tema_id = :'t2' and mahasiswa_id = :'m8') = 'menunggu',
       'batal penetapan: kelompok dihapus, pilihan kembali menunggu');
set role authenticated;
select sipintas.prgg_tema_tetapkan(:'t1', jsonb_build_object('mahasiswa', jsonb_build_array(:'m8', :'m9', :'m10'))) ->> 'kelompok_no' as no3 \gset
select pg_temp.cek(:'no3' = '3', 'tetapkan ulang (3 mahasiswa, ketua = pertama)');

-- ---------- 8. Konflik dengan unggah CSV / admin & kunci periode ----------
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_kelola_anggota((select id from sipintas.prgg_kelompok where periode_id = :'per' and no = 3), 'tambah',
       jsonb_build_object('nim', pg_temp.nim('11'))) is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.prgg_tema_tetapkan(%L, jsonb_build_object('mahasiswa', jsonb_build_array(%L)))$$, :'t3', :'m11'),
       'menetapkan mahasiswa yang sudah ditambahkan admin ke kelompok lain');
select pg_temp.sebagai('hubprgg11@mail.ugm.ac.id');
select pg_temp.cek((sipintas.prgg_hub_saya() ->> 'kelompok_lain')::int = 3 and not (sipintas.prgg_hub_saya() ->> 'boleh_bid')::boolean,
       'hub memberi tahu mahasiswa yang sudah berkelompok lewat admin/CSV');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_kunci_periode(:'per', true, null) is not null as x \gset
select pg_temp.sebagai('hubprgg2@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_daftar_tautan(%L, %s, '{"link_produk":"https://x"}')$$, :'d1', :mk2), 'tautan saat periode dikunci');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.prgg_kunci_periode(:'per', false, 'uji') is not null as x \gset

-- ---------- 9. Admin PRGG reguler & audit ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek(sipintas.prgg_bimbingan_kelompok(:'kel1') is not null, 'pemantau PRGG melihat log bimbingan (hanya baca)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_bimbingan_periksa(%L, null, false)$$, :'b1'), 'pemantau membatalkan periksa');
reset role;
select pg_temp.cek((select count(*) from core.audit_log where tabel = 'prgg_daftar') > 5
              and (select count(*) from core.audit_log where tabel = 'prgg_daftar_anggota') > 5
              and (select count(*) from core.audit_log where tabel = 'prgg_tema') >= 3
              and (select count(*) from core.audit_log where tabel = 'prgg_bid') >= 5
              and (select count(*) from core.audit_log where tabel = 'prgg_bimbingan') >= 2
              and (select count(*) from core.audit_log where tabel = 'prgg_daftar_atur') >= 2,
       'semua perubahan pendaftaran, anggota, tema, bid, bimbingan, pengaturan tercatat di core.audit_log');
select 'SEMUA UJI HUB PRGG LULUS' as hasil;
