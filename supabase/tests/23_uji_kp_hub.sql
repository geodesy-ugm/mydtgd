-- =====================================================================
-- Uji Hub Pendaftaran KP (jembatan mahasiswa, DRAF superadmin) — migrasi 20261208001000_kp_hub_pendaftaran.sql.
-- DB uji: tests/db_kp_hub.sh. Mahasiswa uji fiktif (25/9993xx) dibuat di sini; superadmin = calvin.wijaya@.
-- Berhenti pada kegagalan pertama.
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
$$ select m.orang_id from core.mahasiswa m where m.nim = '25/9993' || n || '/TK/993' || n $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- mahasiswa uji: 01..05 diberi akses kpdaftar; 06 tidak
do $$
declare i int; v uuid;
begin
  for i in 1..6 loop
    insert into core.orang (email, nama, catatan) values (format('hubkp%s@mail.ugm.ac.id', i), format('Hub KP Uji %s', i), 'uji hub KP')
    on conflict do nothing returning id into v;
    if v is null then select id into v from core.orang where email = format('hubkp%s@mail.ugm.ac.id', i); end if;
    insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v, format('25/9993%s/TK/993%s', lpad(i::text, 2, '0'), lpad(i::text, 2, '0')), 2025, 'S1')
    on conflict do nothing;
    if i <= 5 then insert into core.akses (orang_id, aplikasi_id, level) values (v, 'kpdaftar', 'pengguna') on conflict do nothing; end if;
  end loop;
end $$;
select pg_temp.mhs('01') as m1, pg_temp.mhs('02') as m2, pg_temp.mhs('03') as m3, pg_temp.mhs('04') as m4,
       pg_temp.mhs('05') as m5, pg_temp.mhs('06') as m6 \gset
select orang_id as dyn from core.dosen where kode_dosen = 'DYN' \gset
select orang_id as hst from core.dosen where kode_dosen = 'HST' \gset
set role authenticated;
-- periode KP terbuka (komponen & rubrik disalin) untuk tujuan persetujuan
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.kp_buat_periode('2030/2031', 'KP 2030/2031 (uji hub)', null, null, null, null, null) as per \gset

-- ---------- 1. Akses jembatan ----------
select pg_temp.sebagai('hubkp6@mail.ugm.ac.id');
select pg_temp.cek(sipintas.kp_hub_saya() is null, 'mahasiswa tanpa akses kpdaftar: hub null (draf belum dibuka untuk semua)');
select pg_temp.harus_gagal('select sipintas.kp_daftar_buat()', 'mahasiswa tanpa akses membuat pengajuan');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek(sipintas.kp_hub_saya() is null, 'dosen biasa tidak membuka hub');
select pg_temp.harus_gagal('select sipintas.kp_daftar_admin_list()', 'dosen biasa melihat antrean pendaftaran');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal('select sipintas.kp_daftar_admin_list()', 'admin KP (bukan superadmin) belum menjadi verifikator selama draf');
select pg_temp.sebagai('hubkp6@mail.ugm.ac.id');
select pg_temp.cek(not (core.portal_saya() -> 'apps') @? '$[*] ? (@.id == "kpdaftar")', 'portal: mahasiswa tanpa akses tidak melihat kartu Pendaftaran KP');
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select pg_temp.cek((core.portal_saya() -> 'apps') @? '$[*] ? (@.id == "kpdaftar")', 'portal: mahasiswa uji coba (akses per orang) melihat kartu Pendaftaran KP');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek(not (core.portal_saya() -> 'apps') @? '$[*] ? (@.id == "kpdaftar")', 'portal: dosen tidak melihat kartu Pendaftaran KP');
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((core.portal_saya() -> 'apps') @? '$[*] ? (@.id == "kpdaftar")', 'portal: superadmin melihat kartu Pendaftaran KP');
select pg_temp.cek((sipintas.kp_hub_saya() ->> 'verifikator')::boolean and sipintas.kp_daftar_admin_list() = '[]'::jsonb,
       'superadmin membuka hub (verifikator) dan antrean kosong');
select pg_temp.cek((select count(*) from sipintas.kp_hub_dosen()) > 10, 'daftar dosen untuk calon pembimbing');
select pg_temp.harus_gagal('select * from sipintas.kp_daftar', 'tabel tidak bisa dibaca langsung (hanya RPC)');

-- ---------- 2. Pembentukan kelompok & undangan ----------
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select sipintas.kp_daftar_buat() ->> 'id' as d1 \gset
select pg_temp.cek((select (j -> 'anggota' -> 0 ->> 'ketua')::boolean and j ->> 'status' = 'draf' from (select sipintas.kp_hub_saya() -> 'aktif' j) x),
       'ketua membuat pengajuan (status draf, ketua otomatis anggota)');
select pg_temp.harus_gagal('select sipintas.kp_daftar_buat()', 'ketua membuat pengajuan kedua');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_undang(%L, '25-999302')$$, :'d1'), 'undang: format NIM salah');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_undang(%L, '25/888888/TK/88888')$$, :'d1'), 'undang: NIM belum terdaftar');
select sipintas.kp_daftar_undang(:'d1', '25/999302/TK/99302') is not null as x \gset
select sipintas.kp_daftar_undang(:'d1', ' 25/999303/tk/99303 ') is not null as x \gset
select sipintas.kp_daftar_undang(:'d1', '25/999304/TK/99304') is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_undang(%L, '25/999305/TK/99305')$$, :'d1'), 'undang anggota ke-5 (maks. 4 termasuk ketua)');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_undang(%L, '25/999302/TK/99302')$$, :'d1'), 'undang NIM yang sudah diundang');
-- mhs 5 membuat pengajuan sendiri lalu mengundang mhs 2 → mhs 2 punya dua undangan
select pg_temp.sebagai('hubkp5@mail.ugm.ac.id');
select sipintas.kp_daftar_buat() ->> 'id' as d5 \gset
select sipintas.kp_daftar_undang(:'d5', '25/999302/TK/99302') is not null as x \gset
select pg_temp.sebagai('hubkp2@mail.ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.kp_hub_saya() -> 'undangan') = 2 and sipintas.kp_hub_saya() -> 'aktif' = 'null'::jsonb,
       'mhs 2 melihat 2 undangan, belum punya pengajuan aktif');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_simpan(%L, '{"instansi":"X"}')$$, :'d1'), 'anggota (bukan ketua) mengubah data');
select sipintas.kp_daftar_respons(:'d1', true) is not null as x \gset
select pg_temp.cek(sipintas.kp_hub_saya() -> 'aktif' ->> 'id' = :'d1' and jsonb_array_length(sipintas.kp_hub_saya() -> 'undangan') = 0,
       'mhs 2 menerima undangan kel. 1; undangan lain otomatis ditolak');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_respons(%L, true)$$, :'d5'), 'menerima undangan kedua setelah bergabung');
select pg_temp.sebagai('hubkp3@mail.ugm.ac.id');
select sipintas.kp_daftar_respons(:'d1', true) is not null as x \gset
select pg_temp.sebagai('hubkp4@mail.ugm.ac.id');
select pg_temp.cek(sipintas.kp_daftar_respons(:'d1', false) is null, 'mhs 4 menolak undangan');
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select pg_temp.cek((select string_agg(e ->> 'status', ',' order by e ->> 'nim') from jsonb_array_elements(sipintas.kp_hub_saya() -> 'aktif' -> 'anggota') e)
                   = 'diterima,diterima,diterima,ditolak', 'ketua melihat status anggota (3 bergabung, 1 menolak)');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_batal_undang(%L, %L)$$, :'d1', :'m2'), 'batal undang anggota yang sudah bergabung');
select sipintas.kp_daftar_batal_undang(:'d1', :'m4') is not null as x \gset

-- ---------- 3. Rencana & pengajuan ----------
create or replace function pg_temp.galat_memuat(sql text, kata text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql; exception when others then
    if position(kata in sqlerrm) > 0 then raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return; end if;
    raise exception 'GAGAL: % — pesan salah: %', pesan, sqlerrm;
  end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
select pg_temp.galat_memuat(format($$select sipintas.kp_daftar_ajukan(%L)$$, :'d1'), 'lengkapi: instansi; tanggal mulai & selesai; calon dosen pembimbing; tautan proposal',
       'ajukan sebelum rencana lengkap (pesan menyebut isian yang kurang)');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_simpan(%L, '{"link_proposal":"drive.google.com/x"}')$$, :'d1'), 'tautan tanpa http(s)');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_simpan(%L, '{"tanggal_mulai":"2031-02-10","tanggal_selesai":"2031-01-10"}')$$, :'d1'), 'tanggal selesai sebelum mulai');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_simpan(%L, '{"nilai":"A"}')$$, :'d1'), 'kolom tak dikenal');
select sipintas.kp_daftar_simpan(:'d1', jsonb_build_object('instansi', 'Badan Uji Geospasial', 'alamat_instansi', 'Jl. Uji No. 1, Bogor',
       'kontak_instansi', 'Ibu Uji (0812-0000-0000)', 'lat', -6.4851, 'lng', 106.8492, 'tanggal_mulai', '2031-01-06', 'tanggal_selesai', '2031-02-14',
       'judul', 'Pemutakhiran Peta Uji', 'calon_pembimbing_id', :'dyn', 'link_proposal', 'https://drive.google.com/proposal-uji')) ->> 'instansi' as x \gset
select sipintas.kp_daftar_ajukan(:'d1') ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'diajukan', 'ketua mengajukan (rencana lengkap)');
select sipintas.kp_daftar_ajukan(:'d1', false) ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'draf', 'ketua menarik pengajuan (kembali draf)');
select sipintas.kp_daftar_simpan(:'d1', '{"lat":"-6.49","lng":"106.85"}') ->> 'lat' as x \gset
select sipintas.kp_daftar_ajukan(:'d1') ->> 'status' as st \gset

-- ---------- 4. Verifikator: revisi lalu setujui dengan dosen lain ----------
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.kp_daftar_admin_list()) = 2 and sipintas.kp_daftar_admin_list() -> 0 ->> 'status' = 'diajukan',
       'antrean: pengajuan diajukan di urutan teratas');
select pg_temp.cek((select pengajuan_menunggu from sipintas.kp_daftar_beban() where kode = 'DYN') = 1, 'beban dosen: DYN 1 pengajuan menunggu');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_putuskan(%L, 'revisi', '{}')$$, :'d1'), 'revisi tanpa catatan');
select sipintas.kp_daftar_putuskan(:'d1', 'revisi', '{"catatan":"Lampirkan surat kesediaan instansi"}') ->> 'status' as st \gset
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select pg_temp.cek(:'st' = 'revisi' and sipintas.kp_hub_saya() -> 'aktif' ->> 'catatan_admin' = 'Lampirkan surat kesediaan instansi',
       'mahasiswa melihat status revisi + catatan verifikator');
select sipintas.kp_daftar_simpan(:'d1', '{"link_surat":"https://drive.google.com/surat-uji"}') ->> 'link_surat' as x \gset
select sipintas.kp_daftar_ajukan(:'d1') ->> 'status' as st \gset
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select sipintas.kp_daftar_putuskan(:'d1', 'setujui', jsonb_build_object('pembimbing_id', :'hst', 'periode_id', :'per', 'catatan', 'Diarahkan ke HST (beban DYN penuh)')) as hasil \gset
select (:'hasil'::jsonb ->> 'kelompok_id') as kel \gset
select pg_temp.cek(:'hasil'::jsonb ->> 'status' = 'disetujui' and :'hasil'::jsonb -> 'pembimbing' ->> 'kode' = 'HST'
              and (:'hasil'::jsonb -> 'peringatan') @? '$[*].pesan ? (@ like_regex "diarahkan")',
       'disetujui & diarahkan ke dosen lain (HST)');
reset role;
select pg_temp.cek((select instansi = 'Badan Uji Geospasial' and kontak_instansi = 'Ibu Uji (0812-0000-0000)' and tanggal_mulai = '2031-01-06'
                          and judul_usulan = 'Pemutakhiran Peta Uji' and link_proposal = 'https://drive.google.com/proposal-uji' and no = 1
                     from sipintas.v_kp_kelompok where id = :'kel')
              and (select pembimbing_kode from sipintas.v_kp_kelompok where id = :'kel') = 'HST'
              and (select string_agg(nim, ',' order by urutan) from sipintas.v_kp_anggota where kelompok_id = :'kel')
                  = '25/999301/TK/99301,25/999302/TK/99302,25/999303/TK/99303'
              and (select count(*) from sipintas.kp_penilaian where kelompok_id = :'kel') = 2,
       'masuk penilaian: kelompok 1 periode uji, HST, 3 anggota (ketua pertama), data KP, penilaian dibuat');
set role authenticated;
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.cek((select count(*) from sipintas.v_kp_kelompok where id = :'kel') = 1, 'HST melihat kelompok bimbingannya di SIPINTAS');

-- ---------- 5. Setelah disetujui: lokasi/tanggal tersinkron; ganti anggota lewat buka kunci ----------
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_simpan(%L, jsonb_build_object('calon_pembimbing_id', %L))$$, :'d1', :'dyn'), 'ganti calon pembimbing setelah disetujui');
select sipintas.kp_daftar_simpan(:'d1', '{"instansi":"Badan Uji Geospasial (Cibinong)","tanggal_mulai":"2031-01-13","tanggal_selesai":"2031-02-21"}') is not null as x \gset
reset role;
select pg_temp.cek((select instansi = 'Badan Uji Geospasial (Cibinong)' and tanggal_mulai = '2031-01-13' from sipintas.kp_kelompok where id = :'kel'),
       'ganti lokasi & tanggal setelah disetujui → tersinkron ke penilaian');
set role authenticated;
select pg_temp.sebagai('hubkp3@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_minta_keluar(%L)$$, :'d1'), 'minta keluar saat anggota masih dikunci');
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select sipintas.kp_daftar_kunci(:'d1', false) ->> 'kunci_anggota' as k \gset
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_minta_keluar(%L)$$, :'d1'), 'ketua mengajukan keluar');
select pg_temp.sebagai('hubkp3@mail.ugm.ac.id');
select sipintas.kp_daftar_minta_keluar(:'d1') is not null as x \gset
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select sipintas.kp_daftar_putus_keluar(:'d1', :'m3', true) is not null as x \gset
select sipintas.kp_daftar_undang(:'d1', '25/999304/TK/99304') is not null as x \gset
select pg_temp.sebagai('hubkp4@mail.ugm.ac.id');
select sipintas.kp_daftar_respons(:'d1', true) is not null as x \gset
reset role;
select pg_temp.cek((select string_agg(nim, ',' order by urutan) from sipintas.v_kp_anggota where kelompok_id = :'kel')
                   = '25/999301/TK/99301,25/999302/TK/99302,25/999304/TK/99304',
       'anggota 3 keluar (disetujui ketua), anggota 4 bergabung → penilaian ikut berubah');
set role authenticated;
select pg_temp.sebagai('hubkp3@mail.ugm.ac.id');
select pg_temp.cek(sipintas.kp_hub_saya() -> 'aktif' = 'null'::jsonb, 'mhs 3 bebas lagi (tanpa pengajuan aktif)');

-- ---------- 6. Logbook mingguan ----------
select pg_temp.sebagai('hubkp2@mail.ugm.ac.id');
select sipintas.kp_logbook_simpan(:'d1', '{"minggu_ke":1,"tanggal":"2031-01-13","kegiatan":"Orientasi & pengenalan alat","link":"https://drive.google.com/lb1"}') is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.kp_logbook_simpan(%L, '{"minggu_ke":1,"kegiatan":"dobel"}')$$, :'d1'), 'logbook minggu yang sama dua kali');
select pg_temp.harus_gagal(format($$select sipintas.kp_logbook_simpan(%L, '{"minggu_ke":2,"kegiatan":" "}')$$, :'d1'), 'logbook tanpa kegiatan');
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select sipintas.kp_logbook_simpan(:'d1', '{"minggu_ke":1,"kegiatan":"Orientasi & koordinasi pembimbing lapangan"}') is not null as x \gset
select (select e ->> 'id' from jsonb_array_elements(sipintas.kp_logbook_daftar(:'d1')) e where e ->> 'nim' = '25/999302/TK/99302') as lb2 \gset
select pg_temp.harus_gagal(format($$select sipintas.kp_logbook_simpan(%L, jsonb_build_object('id', %L, 'minggu_ke', 1, 'kegiatan', 'ubah milik orang'))$$, :'d1', :'lb2'),
       'mengubah logbook milik anggota lain');
select pg_temp.harus_gagal(format($$select sipintas.kp_logbook_periksa(%L, 'ok')$$, :'lb2'), 'mahasiswa memeriksa logbook');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.harus_gagal(format($$select sipintas.kp_logbook_periksa(%L, 'ok')$$, :'lb2'), 'dosen lain (bukan pembimbing) memeriksa logbook');
select pg_temp.cek(sipintas.kp_logbook_kelompok(:'kel') is null, 'dosen lain tidak melihat logbook');
select pg_temp.sebagai(pg_temp.email('HST'));
select pg_temp.cek(jsonb_array_length(sipintas.kp_logbook_kelompok(:'kel') -> 'logbook') = 2, 'pembimbing (HST) melihat 2 entri logbook dari formulir SIPINTAS');
select sipintas.kp_logbook_periksa(:'lb2', 'Bagus, lanjutkan dokumentasi') is not null as x \gset
select pg_temp.sebagai('hubkp2@mail.ugm.ac.id');
select pg_temp.cek((select e ->> 'catatan_dosen' from jsonb_array_elements(sipintas.kp_logbook_daftar(:'d1')) e where e ->> 'id' = :'lb2')
                   = 'Bagus, lanjutkan dokumentasi', 'mahasiswa melihat catatan dosen');
select pg_temp.harus_gagal(format($$select sipintas.kp_logbook_simpan(%L, jsonb_build_object('id', %L, 'minggu_ke', 1, 'kegiatan', 'ubah'))$$, :'d1', :'lb2'),
       'mengubah logbook yang sudah diperiksa');
select pg_temp.harus_gagal(format($$select sipintas.kp_logbook_hapus(%L)$$, :'lb2'), 'menghapus logbook yang sudah diperiksa');

-- ---------- 7. Siap berangkat (terkunci) → selesai ----------
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_selesai(%L, '{"link_laporan":"https://drive.google.com/lap","link_poster":"https://drive.google.com/pos"}')$$, :'d1'),
       'kirim laporan sebelum siap berangkat');
select sipintas.kp_daftar_berangkat(:'d1') ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'berangkat', 'ketua menekan siap berangkat');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_simpan(%L, '{"instansi":"Pindah"}')$$, :'d1'), 'ubah lokasi setelah siap berangkat');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_kunci(%L, false)$$, :'d1'), 'buka kunci anggota setelah siap berangkat');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_hapus(%L)$$, :'d1'), 'hapus pengajuan yang sudah disetujui');
select sipintas.kp_daftar_simpan(:'d1', '{"link_proposal":"https://drive.google.com/proposal-revisi"}') ->> 'link_proposal' as x \gset
select pg_temp.cek(:'x' = 'https://drive.google.com/proposal-revisi', 'tautan proposal tetap bisa diperbarui setelah berangkat');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_selesai(%L, '{"link_laporan":"https://drive.google.com/lap"}')$$, :'d1'), 'selesai tanpa poster');
select sipintas.kp_daftar_selesai(:'d1', '{"link_laporan":"https://drive.google.com/lap","link_poster":"https://drive.google.com/pos"}') ->> 'status' as st \gset
reset role;
select pg_temp.cek(:'st' = 'selesai' and (select link_laporan = 'https://drive.google.com/lap' and link_poster = 'https://drive.google.com/pos'
                                            and link_proposal = 'https://drive.google.com/proposal-revisi'
                                          from sipintas.kp_kelompok where id = :'kel'),
       'selesai: tautan laporan, poster, proposal tersalin ke kelompok penilaian');
set role authenticated;
select pg_temp.sebagai('hubkp1@mail.ugm.ac.id');
select pg_temp.cek(sipintas.kp_hub_saya() -> 'aktif' ->> 'status' = 'selesai' and jsonb_array_length(sipintas.kp_hub_saya() -> 'riwayat') = 0,
       'setelah selesai: KP terakhir tetap tampil (logbook & tautan) dan tidak dihitung pengajuan aktif');
select sipintas.kp_daftar_buat() ->> 'id' as d9 \gset
select pg_temp.cek(sipintas.kp_hub_saya() -> 'aktif' ->> 'id' = :'d9' and jsonb_array_length(sipintas.kp_hub_saya() -> 'riwayat') = 1,
       'setelah selesai ketua boleh membuat pengajuan baru; KP lama masuk riwayat');
select sipintas.kp_daftar_hapus(:'d9');

-- ---------- 8. Tolak, hapus, konflik impor CSV ----------
select pg_temp.sebagai('hubkp5@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_hapus(%L)$$, :'d1'), 'menghapus pengajuan orang lain');
select sipintas.kp_daftar_simpan(:'d5', jsonb_build_object('instansi', 'PT Uji', 'tanggal_mulai', '2031-03-01', 'tanggal_selesai', '2031-04-01',
       'calon_pembimbing_id', :'dyn', 'link_proposal', 'https://drive.google.com/p5')) is not null as x \gset
select sipintas.kp_daftar_undang(:'d5', '25/999303/TK/99303') is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_ajukan(%L)$$, :'d5'), 'ajukan saat masih ada undangan menunggu');
select sipintas.kp_daftar_batal_undang(:'d5', :'m3') is not null as x \gset
select sipintas.kp_daftar_batal_undang(:'d5', :'m2') is not null as x \gset
select sipintas.kp_daftar_ajukan(:'d5') ->> 'status' as st \gset
-- mhs 5 sudah masuk kelompok lewat impor CSV di periode uji → persetujuan ditolak dengan pesan jelas
reset role;
insert into sipintas.kp_kelompok (periode_id, no) values (:'per', 9);
insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
select id, :'m5', :'per', 1 from sipintas.kp_kelompok where periode_id = :'per' and no = 9;
set role authenticated;
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kp_daftar_putuskan(%L, 'setujui', jsonb_build_object('periode_id', %L))$$, :'d5', :'per'),
       'setujui saat anggota sudah di kelompok lain (impor CSV) → pesan keluarkan dulu');
select pg_temp.cek((select count(*) from jsonb_array_elements(sipintas.kp_daftar_admin_list()) e where e ->> 'id' = :'d5' and e ->> 'status' = 'diajukan') = 1,
       'persetujuan yang gagal tidak mengubah apa pun');
select sipintas.kp_daftar_putuskan(:'d5', 'tolak', '{"catatan":"Sudah terdaftar lewat Google Form"}') ->> 'status' as st \gset
select pg_temp.sebagai('hubkp5@mail.ugm.ac.id');
select pg_temp.cek(:'st' = 'ditolak' and sipintas.kp_hub_saya() -> 'aktif' = 'null'::jsonb
              and sipintas.kp_hub_saya() -> 'riwayat' -> 0 ->> 'catatan_admin' = 'Sudah terdaftar lewat Google Form',
       'ditolak: masuk riwayat dengan alasan; mahasiswa bisa mengajukan lagi');
select sipintas.kp_daftar_buat() ->> 'id' as d6 \gset
select sipintas.kp_daftar_hapus(:'d6');
select pg_temp.cek(sipintas.kp_hub_saya() -> 'aktif' = 'null'::jsonb, 'ketua menghapus pengajuan draf');

-- ---------- 9. Audit ----------
reset role;
select pg_temp.cek((select count(*) from core.audit_log where tabel = 'kp_daftar') > 5
              and (select count(*) from core.audit_log where tabel = 'kp_daftar_anggota') > 5
              and (select count(*) from core.audit_log where tabel = 'kp_logbook') >= 2,
       'semua perubahan pendaftaran, anggota, logbook tercatat di core.audit_log');
select 'SEMUA UJI HUB KP LULUS' as hasil;
