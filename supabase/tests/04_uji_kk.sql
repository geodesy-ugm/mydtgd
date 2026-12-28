-- =====================================================================
-- Uji SIPINTAS Kemah Kerja (setelah migrasi 20261120000100 + impor 11).
-- DB uji berisi impor core (dosen asli; sigitm@ admin KK, helmy@ admin skripsi).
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
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
grant execute on all functions in schema pg_temp to authenticated;
set role authenticated;

-- ---------- 1. Admin KK membuat periode baru (rubrik disalin) ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_buat_periode('2026/2027', 'Kemah Kerja 2026/2027 (uji)') as per \gset
do $$ begin
  assert (select count(*) from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027') = 6, 'komponen disalin';
  assert (select sum(k.bobot) from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027') = 100, 'bobot 100';
  assert (select count(*) from sipintas.kk_butir b join sipintas.kk_komponen k on k.id = b.komponen_id
          join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027') = 49, 'butir disalin';
  assert not (select bool_or(dibuka) from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027'),
         'komponen periode baru tertutup';
  raise notice 'OK  periode baru: 6 komponen, 49 butir, bobot 100, semua komponen tertutup';
end $$;

-- ---------- 2. Impor CSV (kelompok, nim, nama, email): pratinjau dengan galat ----------
select sipintas.kk_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"23/999101/TK/99101","nama":"Uji Satu"},
  {"baris":3,"kelompok":"1","nim":"23/999102/TK/99102","nama":""},
  {"baris":4,"kelompok":"1","nim":"23-999103-TK","nama":"Format Salah"},
  {"baris":5,"kelompok":"x","nim":"23/999104/TK/99104","nama":"Kelompok Salah"},
  {"baris":6,"kelompok":"2","nim":"23/999105/TK/99105","nama":"Uji Lima","email":"bukan-email"},
  {"baris":7,"kelompok":"2","nim":"23/999101/TK/99101","nama":"Dobel"}
]$j$::jsonb, false) as hasil \gset
select jsonb_array_length(:'hasil'::jsonb -> 'galat') as n_galat, (:'hasil'::jsonb ->> 'ok')::boolean as ok \gset
\if :ok
  \echo 'GAGAL: pratinjau seharusnya tidak ok'
  select 1/0;
\endif
do $$ begin
  assert (select count(*) from sipintas.kk_kelompok k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2026/2027') = 0,
         'pratinjau tidak menyimpan';
end $$;
select x ->> 'baris' as baris, x ->> 'pesan' as pesan from jsonb_array_elements(:'hasil'::jsonb -> 'galat') x;
select pg_temp.cek(:n_galat = 5, 'pratinjau menolak 5 masalah (nama wajib, format NIM, kelompok, email, NIM dobel) tanpa menyimpan');

-- ---------- 3. Impor CSV valid (1 mahasiswa lama + 4 baru), lalu atur penilai interaktif ----------
select m.nim as nim_lama from core.mahasiswa m where m.nim = '23/521212/TK/57490' \gset
select sipintas.kk_impor_kelompok(:'per', format($j$[
  {"baris":2,"kelompok":"1","nim":"%s","nama":""},
  {"baris":3,"kelompok":"1","nim":"23/999101/TK/99101","nama":"Uji Satu"},
  {"baris":4,"kelompok":"1","nim":"23/999102/TK/99102","nama":"Uji Dua","email":"uji.dua@mail.ugm.ac.id"},
  {"baris":5,"kelompok":"2","nim":"23/999103/TK/99103","nama":"Uji Tiga"},
  {"baris":6,"kelompok":"2","nim":"23/999104/TK/99104","nama":"Uji Empat"}
]$j$, :'nim_lama')::jsonb, true) as hasil \gset
select (:'hasil'::jsonb ->> 'ok')::boolean and (:'hasil'::jsonb ->> 'disimpan')::boolean as ok \gset
\if :ok
\else
  select :'hasil';
  select 1/0;
\endif
-- unggah pertama menetapkan tim polut (aturannya diuji di 04e); dilepas di sini supaya uji di bawah berlaku untuk kelompok biasa
select sipintas.kk_kelola_anggota(a.kelompok_id, 'polut', jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'polut', false)) from sipintas.kk_anggota a where a.periode_id = :'per' and a.polut \g /dev/null
select pg_temp.cek((:'hasil'::jsonb -> 'ringkasan' ->> 'tim_polut')::int = 2 and not exists (select 1 from sipintas.kk_anggota where periode_id = :'per' and polut), 'impor menetapkan 2 tim polut; keduanya dapat dilepas');
select sipintas.kk_atur_penilai(:'per', (
  select jsonb_agg(jsonb_build_object('kelompok_id', kl.id, 'komponen_id', k.id, 'penilai_id', d.orang_id))
  from sipintas.kk_kelompok kl join sipintas.kk_komponen k on k.periode_id = kl.periode_id
  join core.dosen d on d.kode_dosen = case
       when kl.no = 1 then (case k.kode when 'pretest' then 'DYN' when 'shift1' then 'DAT' when 'shift2' then 'DYN' when 'shift3' then 'LSH' else 'PBS' end)
       else 'MBS' end
  where kl.periode_id = :'per' and k.pengisi = 'penilai' and (kl.no = 1 or k.kode in ('pretest','shift1')))) ->> 'diubah' as diubah \gset
select pg_temp.cek(:diubah = 7, 'atur penilai interaktif: 7 penugasan (5 + 2) sekaligus');
do $$ begin
  assert (select count(*) from sipintas.v_kk_anggota a join sipintas.kk_periode p on p.id = a.periode_id where p.kode = '2026/2027') = 5, 'anggota';
  assert (select count(*) from core.mahasiswa where nim like '23/9991%') = 4, 'mahasiswa baru';
  assert (select count(*) from sipintas.v_kk_penilaian v join sipintas.kk_periode p on p.id = v.periode_id where p.kode = '2026/2027') = 7, 'penugasan 5+2';
  raise notice 'OK  impor CSV: 2 kelompok, 5 anggota (4 mahasiswa baru)';
end $$;
-- hapus penugasan (null) tanpa nilai → baris penilaian dihapus; set ulang
select (sipintas.kk_atur_penilai(:'per', jsonb_build_array(jsonb_build_object('kelompok_id', kl.id, 'komponen_id', k.id, 'penilai_id', null))) ->> 'diubah')::int = 1 as ok_hapus
from sipintas.kk_kelompok kl join sipintas.kk_komponen k on k.periode_id = kl.periode_id and k.kode = 'shift1' where kl.periode_id = :'per' and kl.no = 2 \gset
select pg_temp.cek(:'ok_hapus'::boolean and (select count(*) from sipintas.kk_penilaian p join sipintas.kk_kelompok kl on kl.id = p.kelompok_id where kl.periode_id = :'per') = 6,
       'penugasan dikosongkan → baris penilaian dihapus');
select sipintas.kk_atur_penilai(:'per', jsonb_build_array(jsonb_build_object('kelompok_id', kl.id, 'komponen_id', k.id, 'penilai_id', pg_temp.dosen('MBS'))))
from sipintas.kk_kelompok kl join sipintas.kk_komponen k on k.periode_id = kl.periode_id and k.kode = 'shift1' where kl.periode_id = :'per' and kl.no = 2 \gset x_

-- ---------- 3b. Lokasi: set poligon, pakai untuk periode, tetapkan ke kelompok ----------
select sipintas.kk_simpan_lokasi_set('Uji lokasi', '[{"fid":0,"kode":"Y","luas":100,"geom":{"type":"Polygon","coordinates":[[[110.1,-7.8],[110.2,-7.8],[110.2,-7.7],[110.1,-7.8]]]}},
  {"fid":1,"kode":"p","luas":200,"geom":{"type":"MultiPolygon","coordinates":[[[[110.3,-7.8],[110.4,-7.8],[110.4,-7.7],[110.3,-7.8]]]]}}]'::jsonb, 'uji.geojson', 'EPSG:4326', :'per') as lok \gset
select (:'lok'::jsonb ->> 'set_id') as set_id \gset
select pg_temp.harus_gagal($$select sipintas.kk_simpan_lokasi_set('UTM', '[{"fid":0,"kode":"A","geom":{"type":"Polygon","coordinates":[[[430000,9130000],[431000,9130000],[431000,9131000],[430000,9130000]]]}}]')$$,
       'set lokasi dengan koordinat UTM (bukan WGS84)');
select pg_temp.harus_gagal($$select sipintas.kk_simpan_lokasi_set('Ganda', '[{"fid":0,"kode":"A","geom":{"type":"Polygon","coordinates":[[[110,-7],[110.1,-7],[110.1,-7.1],[110,-7]]]}},{"fid":1,"kode":"a","geom":{"type":"Polygon","coordinates":[[[110,-7],[110.1,-7],[110.1,-7.1],[110,-7]]]}}]')$$,
       'kode lokasi ganda dalam satu set');
select id as lok_y from sipintas.kk_lokasi where set_id = :'set_id' and kode = 'Y' \gset
select id as lok_p from sipintas.kk_lokasi where set_id = :'set_id' and kode = 'P' \gset
select id as kel1 from sipintas.kk_kelompok where periode_id = :'per' and no = 1 \gset
select id as kel2 from sipintas.kk_kelompok where periode_id = :'per' and no = 2 \gset
select sipintas.kk_atur_lokasi(:'kel1', :lok_y) is not null as x \gset
select pg_temp.cek((select lokasi from sipintas.kk_kelompok where id = :'kel1') = 'Y', 'lokasi kelompok 1 = Y (teks ikut kode poligon)');
select pg_temp.harus_gagal(format($$select sipintas.kk_atur_lokasi(%L, %s)$$, :'kel2', :lok_y), 'lokasi yang sudah dipakai kelompok lain');
select (sipintas.kk_atur_lokasi(:'kel2', :lok_y, true) ->> 'dilepas_dari')::int = 1 as ok_pindah \gset
select pg_temp.cek(:'ok_pindah'::boolean and (select lokasi_id from sipintas.kk_kelompok where id = :'kel1') is null, 'pindah lokasi: Y dipindah ke kelompok 2, kelompok 1 kosong');
select sipintas.kk_atur_lokasi(:'kel1', :lok_p) is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.kk_hapus_lokasi_set(%L)$$, :'set_id'), 'hapus set lokasi yang masih dipakai periode');

-- ---------- 3c. Kelola anggota tanpa unggah ulang: tambah, ubah, pindah, tukar, keluarkan, hapus kelompok ----------
create or replace function pg_temp.mhs(n text) returns uuid language sql as $$ select orang_id from core.mahasiswa where nim = n $$;
create or replace function pg_temp.kel_no(n text, per uuid) returns int language sql as
$$ select kl.no::int from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
   where a.periode_id = per and a.mahasiswa_id = (select orang_id from core.mahasiswa where nim = n) $$;
grant execute on all functions in schema pg_temp to authenticated;
select m.nim as nim_induk from core.mahasiswa m join core.orang o on o.id = m.orang_id
 where coalesce(o.catatan, '') !~* '(kemah kerja|\mKK\M)'
   and not exists (select 1 from sipintas.kk_anggota a where a.mahasiswa_id = m.orang_id and a.periode_id = :'per') order by m.nim limit 1 \gset
select sipintas.kk_kelola_anggota(:'kel2', 'tambah', '{"nim":" 23/999105/tk/99105 ","nama":"Uji  Lima"}') ->> 'pesan' as p \gset
select pg_temp.cek(:'p' like 'Mahasiswa baru 23/999105/TK/99105 - Uji Lima%'
   and (select o.catatan from core.orang o where o.id = pg_temp.mhs('23/999105/TK/99105')) = 'Dibuat oleh admin Kemah Kerja'
   and pg_temp.kel_no('23/999105/TK/99105', :'per') = 2,
   'tambah mahasiswa baru ke kelompok 2 (NIM dinormalkan, ditandai dibuat admin KK)');
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'tambah', '{"nim":"23/999105/TK/99105"}')$$, :'kel2'), 'tambah anggota yang sudah di kelompok ini');
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'tambah', '{"nim":"23/999106/TK/99106"}')$$, :'kel2'), 'tambah NIM baru tanpa nama');
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'tambah', '{"nim":"23/999105/TK/99999","nama":"Salah Ketik"}')$$, :'kel2'), 'tambah NIM baru yang mirip NIM terdaftar');
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'tambah', '{"nim":"2399105"}')$$, :'kel2'), 'tambah NIM format salah');
-- NIM terdaftar di kelompok lain (belum bernilai) → dipindah; lalu kembali lewat aksi pindah
select sipintas.kk_kelola_anggota(:'kel2', 'tambah', '{"nim":"23/999101/TK/99101"}') ->> 'pesan' as p \gset
select pg_temp.cek(:'p' like '%dipindah dari kelompok 1 ke kelompok 2%' and pg_temp.kel_no('23/999101/TK/99101', :'per') = 2, 'tambah NIM anggota kelompok 1 → dipindah ke kelompok 2');
select sipintas.kk_kelola_anggota(:'kel2', 'pindah', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999101/TK/99101'), 'kelompok', '1')) is not null as x \gset
select pg_temp.cek(pg_temp.kel_no('23/999101/TK/99101', :'per') = 1, 'pindah kembali ke kelompok 1');
-- pindah ke kelompok yang belum ada → dibuat + peringatan
select sipintas.kk_kelola_anggota(:'kel2', 'pindah', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999105/TK/99105'), 'kelompok', '3')) as r \gset
select id as kel3 from sipintas.kk_kelompok where periode_id = :'per' and no = 3 \gset
select pg_temp.cek(:'r'::jsonb -> 'peringatan' -> 0 ->> 'pesan' like 'Kelompok 3 belum ada%' and pg_temp.kel_no('23/999105/TK/99105', :'per') = 3,
   'pindah ke kelompok 3 yang belum ada → kelompok dibuat, ada peringatan atur penilai');
-- tukar 99104 (kel 2) ⇄ 99105 (kel 3), lalu kembalikan
select urutan as urut_104 from sipintas.kk_anggota where mahasiswa_id = pg_temp.mhs('23/999104/TK/99104') \gset
select sipintas.kk_kelola_anggota(:'kel2', 'tukar', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999104/TK/99104'), 'dengan', pg_temp.mhs('23/999105/TK/99105'))) ->> 'pesan' as p \gset
select pg_temp.cek(:'p' like '%ditukar dengan%' and pg_temp.kel_no('23/999104/TK/99104', :'per') = 3 and pg_temp.kel_no('23/999105/TK/99105', :'per') = 2
   and (select urutan from sipintas.kk_anggota where mahasiswa_id = pg_temp.mhs('23/999105/TK/99105') and periode_id = :'per') = :urut_104,
   'tukar 99104 (kel. 2) ⇄ 99105 (kel. 3), urutan ikut bertukar');
select sipintas.kk_kelola_anggota(:'kel3', 'tukar', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999104/TK/99104'), 'dengan', pg_temp.mhs('23/999105/TK/99105'))) is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'tukar', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999104/TK/99104'), 'dengan', pg_temp.mhs('23/999103/TK/99103')))$$, :'kel2'),
   'tukar dengan anggota kelompok yang sama');
-- ubah status/keterangan & data mahasiswa
select sipintas.kk_kelola_anggota(:'kel3', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999105/TK/99105'), 'status', 'mundur', 'keterangan', ' izin sakit ')) is not null as x \gset
select sipintas.kk_kelola_anggota(:'kel3', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999105/TK/99105'), 'nama', 'Uji Lima Baru', 'email', 'Uji.Lima@mail.ugm.ac.id')) is not null as x \gset
select pg_temp.cek((select status = 'mundur' and catatan = 'izin sakit' and nama = 'Uji Lima Baru' and email = 'uji.lima@mail.ugm.ac.id' and data_kk and not ada_nilai
                    from sipintas.v_kk_anggota where nim = '23/999105/TK/99105'),
   'ubah status, keterangan, nama & email (mahasiswa dibuat KK)');
select pg_temp.cek((select data_kk from sipintas.v_kk_anggota where nim = '23/999104/TK/99104'), 'mahasiswa dari impor CSV KK ditandai data_kk');
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999105/TK/99105'), 'email', 'uji.dua@mail.ugm.ac.id'))$$, :'kel3'),
   'email yang sudah dipakai orang lain');
select sipintas.kk_kelola_anggota(:'kel2', 'tambah', jsonb_build_object('nim', :'nim_induk')) is not null as x \gset
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(%L), 'nama', 'Nama Diubah'))$$, :'kel2', :'nim_induk'),
   'ubah nama mahasiswa dari data induk MyDTGD');
select sipintas.kk_kelola_anggota(:'kel2', 'keluarkan', jsonb_build_object('mahasiswa_id', pg_temp.mhs(:'nim_induk'))) ->> 'pesan' as p \gset
select pg_temp.cek(:'p' like '%dikeluarkan dari kelompok 2%' and pg_temp.kel_no(:'nim_induk', :'per') is null and pg_temp.mhs(:'nim_induk') is not null,
   'keluarkan anggota (data mahasiswa tetap ada)');
-- kelompok 3 masih berisi 99105 → keluarkan, lalu hapus kelompok
select sipintas.kk_kelola_anggota(:'kel3', 'keluarkan', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999105/TK/99105'))) is not null as x \gset
select (sipintas.kk_hapus_kelompok(:'kel3') ->> 'kelompok')::int = 3 as ok_hapus \gset
select pg_temp.cek(:'ok_hapus'::boolean and not exists (select 1 from sipintas.kk_kelompok where id = :'kel3'), 'hapus kelompok 3 (tanpa nilai)');
select pg_temp.cek((select string_agg(kelompok_no || ':' || nim, ',' order by kelompok_no, nim) from sipintas.v_kk_anggota where periode_id = :'per')
   = format('1:%s,1:23/999101/TK/99101,1:23/999102/TK/99102,2:23/999103/TK/99103,2:23/999104/TK/99104', :'nim_lama'),
   'susunan anggota kembali seperti semula (kel. 1: 3, kel. 2: 2)');
-- koreksi satuan luas set lokasi (ha → m²)
select (sipintas.kk_koreksi_luas_set(:'set_id', 'ha') ->> 'jumlah')::int = 2 as ok_luas \gset
select pg_temp.cek(:'ok_luas'::boolean and (select luas from sipintas.kk_lokasi where id = :lok_y) = 1000000, 'koreksi luas set lokasi: ha → m² (×10.000)');
select pg_temp.harus_gagal(format($$select sipintas.kk_koreksi_luas_set(%L, 'm2')$$, :'set_id'), 'koreksi luas dengan satuan selain ha');
select pg_temp.sebagai(pg_temp.email('DAT'));
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'keluarkan', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999103/TK/99103')))$$, :'kel2'), 'dosen mengelola anggota');
select pg_temp.harus_gagal(format($$select sipintas.kk_hapus_kelompok(%L)$$, :'kel2'), 'dosen menghapus kelompok');
select pg_temp.sebagai('sigitm@ugm.ac.id');

select orang_id as mhs_lain from core.mahasiswa where nim = '23/999103/TK/99103' \gset

-- ---------- 4. Dosen: kartu periode baru langsung tampil (ditandai belum dibuka); nilai baru bisa dikirim setelah dibuka ----------
select pg_temp.sebagai(pg_temp.email('DAT'));
do $$ begin
  assert (select count(*) from sipintas.v_kk_kartu where periode_kode = '2026/2027') = 1, 'komponen tertutup → kartu tetap tampil';
  assert not (select dibuka from sipintas.v_kk_kartu where periode_kode = '2026/2027'), 'kartu ditandai belum dibuka';
  raise notice 'OK  komponen tertutup: kartu periode baru tampil dengan dibuka = false';
end $$;
select id as pen_s1 from sipintas.kk_penilaian p where p.penilai_id = pg_temp.dosen('DAT')
  and p.kelompok_id = (select id from sipintas.kk_kelompok k where k.periode_id = :'per' and k.no = 1) \gset
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_s1'), 'kirim nilai saat komponen tertutup');

select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_atur_komponen(k.id, true) from sipintas.kk_komponen k where k.periode_id = :'per';

select pg_temp.sebagai(pg_temp.email('DAT'));
do $$ begin
  assert (select count(*) from sipintas.v_kk_kartu where periode_kode = '2026/2027') = 1, 'kartu DAT';
  assert (select jsonb_array_length(anggota) from sipintas.v_kk_kartu where periode_kode = '2026/2027') = 3, 'anggota kartu';
  assert (select count(*) from sipintas.kk_kelompok k where k.periode_id = (select id from sipintas.kk_periode where kode = '2026/2027')) = 1,
         'DAT hanya melihat kelompoknya';
  assert (select count(*) from sipintas.v_kk_anggota a join sipintas.kk_periode p on p.id = a.periode_id where p.kode = '2026/2027') = 3,
         'DAT hanya melihat anggota kelompoknya';
  raise notice 'OK  DAT: 1 kartu (3 anggota), hanya kelompok 1 & anggotanya yang terlihat';
end $$;

-- draf sebagian lalu final tidak lengkap ditolak
select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, 80 + b.no) from sipintas.kk_butir b
          where b.komponen_id = p.komponen_id)) as skor_lengkap
from sipintas.kk_penilaian p join sipintas.kk_anggota a on a.kelompok_id = p.kelompok_id where p.id = :'pen_s1' \gset
select sipintas.kk_kirim_nilai(:'pen_s1', (select jsonb_object_agg(key, value) from (select * from jsonb_each(:'skor_lengkap'::jsonb) limit 1) s), false) is not null as ok_draf;
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, true)$$, :'pen_s1'), 'final dengan skor belum lengkap');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, %L::jsonb)$$, :'pen_s1',
       (select jsonb_build_object(key, jsonb_build_object((select min(id) from sipintas.kk_butir where komponen_id = (select komponen_id from sipintas.kk_penilaian where id = :'pen_s1')), 101))
          from jsonb_each(:'skor_lengkap'::jsonb) limit 1)), 'skor 101');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, %L::jsonb)$$, :'pen_s1',
       jsonb_build_object(:'mhs_lain'::uuid,
                          jsonb_build_object((select min(id) from sipintas.kk_butir where komponen_id = (select komponen_id from sipintas.kk_penilaian where id = :'pen_s1')), 80))),
       'skor untuk mahasiswa kelompok lain');
select (sipintas.kk_kirim_nilai(:'pen_s1', :'skor_lengkap'::jsonb, true) ->> 'status') = 'final' as ok_final \gset
select pg_temp.cek(:'ok_final'::boolean, 'DAT: draf → final (12 butir × 3 anggota); skor >100 & mahasiswa kelompok lain ditolak');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, %L::jsonb, true)$$, :'pen_s1', :'skor_lengkap'), 'kirim ulang setelah final');
select pg_temp.harus_gagal($$insert into sipintas.kk_nilai select penilaian_id, mahasiswa_id, butir_id, 99 from sipintas.kk_nilai limit 1$$, 'insert langsung ke kk_nilai');
select pg_temp.harus_gagal(format($$update sipintas.kk_penilaian set dikunci = false where id = %L$$, :'pen_s1'), 'dosen membuka kunci sendiri');

-- ---------- 4b. Pre-test Alat: soal pilihan (opsional) per mahasiswa ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((select count(*) = 2 and bool_and(jsonb_array_length(b.pilihan) = 4)
                    from sipintas.kk_butir b join sipintas.kk_komponen k on k.id = b.komponen_id
                    where k.periode_id = :'per' and b.pilihan is not null)
   and (select string_agg(b.no::text, ',' order by b.no) from sipintas.kk_butir b join sipintas.kk_komponen k on k.id = b.komponen_id
        where k.periode_id = :'per' and k.kode = 'pretest' and b.pilihan is not null) = '2,3',
   'periode baru: daftar soal pilihan a-d ikut disalin ke butir 2 & 3 Pre-test');
select pg_temp.cek((select count(*) from sipintas.kk_butir b join sipintas.kk_komponen k on k.id = b.komponen_id
                    join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2025/2026' and b.pilihan is not null) = 2,
   'periode 2025/2026: butir soal pilihan Pre-test diberi daftar a-d');
select p.id as pen_pt, k.id as komp_pt from sipintas.kk_penilaian p join sipintas.kk_komponen k on k.id = p.komponen_id
 where k.periode_id = :'per' and k.kode = 'pretest' and p.kelompok_id = :'kel1' \gset
select id as bt1 from sipintas.kk_butir where komponen_id = :komp_pt and no = 1 \gset
select id as bt2 from sipintas.kk_butir where komponen_id = :komp_pt and no = 2 \gset
select id as bt3 from sipintas.kk_butir where komponen_id = :komp_pt and no = 3 \gset
select pg_temp.mhs('23/999101/TK/99101') as m1, pg_temp.mhs('23/999102/TK/99102') as m2 \gset
select pg_temp.sebagai(pg_temp.email('DYN'));
-- draf: skor satu mahasiswa + soal pilihan (kode dinormalkan ke huruf kecil)
select sipintas.kk_kirim_nilai(:'pen_pt', jsonb_build_object(:'m1', jsonb_build_object(:bt1, 85, :bt2, 80)), false, null,
       jsonb_build_object(:'m1', jsonb_build_object(:bt2, 'a', :bt3, ' C '))) is not null as x \gset
select pg_temp.cek((select string_agg(kode, ',' order by butir_id) from sipintas.kk_pilihan where penilaian_id = :'pen_pt' and mahasiswa_id = :'m1') = 'a,c',
   'penguji mencatat soal pilihan a (soal 1) dan c (soal 2) untuk mahasiswa 1');
-- pemanggilan lama tanpa p_pilihan tidak mengubah pilihan tersimpan
select sipintas.kk_kirim_nilai(:'pen_pt', jsonb_build_object(:'m1', jsonb_build_object(:bt3, 75)), false) is not null as x \gset
select pg_temp.cek((select count(*) from sipintas.kk_pilihan where penilaian_id = :'pen_pt') = 2, 'kirim tanpa p_pilihan: pilihan tersimpan tetap');
-- pilihan tanpa skor boleh (opsional, dicatat lebih dulu)
select sipintas.kk_kirim_nilai(:'pen_pt', '{}'::jsonb, false, null, jsonb_build_object(:'m2', jsonb_build_object(:bt2, 'b'))) is not null as x \gset
select pg_temp.cek((select kode from sipintas.kk_pilihan where penilaian_id = :'pen_pt' and mahasiswa_id = :'m2') = 'b', 'soal pilihan dapat dicatat sebelum skor diisi');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, false, null, jsonb_build_object(%L, jsonb_build_object(%s, 'b')))$$, :'pen_pt', :'m2', :bt3),
   'soal pilihan yang sama di soal 1 dan soal 2 untuk satu mahasiswa');
select pg_temp.cek((select count(*) from sipintas.kk_pilihan where penilaian_id = :'pen_pt' and mahasiswa_id = :'m2') = 1, 'penolakan membatalkan seluruh kiriman');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, false, null, jsonb_build_object(%L, jsonb_build_object(%s, 'e')))$$, :'pen_pt', :'m2', :bt3),
   'kode soal pilihan di luar a-d');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, false, null, jsonb_build_object(%L, jsonb_build_object(%s, 'a')))$$, :'pen_pt', :'m2', :bt1),
   'soal pilihan pada butir tanpa daftar pilihan (sentering)');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, false, null, jsonb_build_object(%L, jsonb_build_object(%s, 'a')))$$, :'pen_pt', :'mhs_lain', :bt2),
   'soal pilihan untuk mahasiswa kelompok lain');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, false, null, '[1]'::jsonb)$$, :'pen_pt'), 'format soal pilihan bukan objek');
select pg_temp.harus_gagal($$insert into sipintas.kk_pilihan select penilaian_id, mahasiswa_id, butir_id, 'd' from sipintas.kk_pilihan limit 1$$, 'insert langsung ke kk_pilihan');
-- hapus pilihan dengan null
select sipintas.kk_kirim_nilai(:'pen_pt', '{}'::jsonb, false, null, jsonb_build_object(:'m2', jsonb_build_object(:bt2, null))) is not null as x \gset
select pg_temp.cek(not exists (select 1 from sipintas.kk_pilihan where penilaian_id = :'pen_pt' and mahasiswa_id = :'m2'), 'pilihan dihapus dengan null');
-- dosen lain tidak melihat; admin & pemantau melihat
select pg_temp.sebagai(pg_temp.email('DAT'));
select pg_temp.cek((select count(*) from sipintas.kk_pilihan) = 0, 'dosen lain tidak melihat soal pilihan penilaian Pre-test');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, false, null, jsonb_build_object(%L, jsonb_build_object(%s, 'd')))$$, :'pen_pt', :'m2', :bt2),
   'dosen lain mencatat soal pilihan');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.kk_pilihan where penilaian_id = :'pen_pt') = 2, 'pemantau KK melihat soal pilihan');
-- pilihan mahasiswa ikut terhapus bila ia dikeluarkan dari kelompok (belum bernilai): kelompok 2, penguji MBS
select pg_temp.sebagai('sigitm@ugm.ac.id');
select p.id as pen_pt2 from sipintas.kk_penilaian p where p.kelompok_id = :'kel2' and p.komponen_id = :komp_pt \gset
select pg_temp.sebagai(pg_temp.email('MBS'));
select sipintas.kk_kirim_nilai(:'pen_pt2', '{}'::jsonb, false, null, jsonb_build_object(:'mhs_lain', jsonb_build_object(:bt3, 'd'))) is not null as x \gset
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.kk_pilihan where penilaian_id = :'pen_pt2') = 1, 'MBS mencatat soal pilihan d untuk anggota kelompok 2');
select sipintas.kk_kelola_anggota(:'kel2', 'keluarkan', jsonb_build_object('mahasiswa_id', :'mhs_lain')) is not null as x \gset
select pg_temp.cek(not exists (select 1 from sipintas.kk_pilihan where mahasiswa_id = :'mhs_lain'), 'anggota dikeluarkan: catatan soal pilihannya ikut dihapus');
select sipintas.kk_kelola_anggota(:'kel2', 'tambah', '{"nim":"23/999103/TK/99103"}') is not null as x \gset
select pg_temp.cek(pg_temp.kel_no('23/999103/TK/99103', :'per') = 2, 'anggota dikembalikan ke kelompok 2');
-- final: skor lengkap wajib, soal pilihan tetap opsional
select pg_temp.sebagai(pg_temp.email('DYN'));
select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, 70 + b.no) from sipintas.kk_butir b where b.komponen_id = :komp_pt)) as skor_pt
  from sipintas.kk_anggota a where a.kelompok_id = :'kel1' \gset
select (sipintas.kk_kirim_nilai(:'pen_pt', :'skor_pt'::jsonb, true) ->> 'status') = 'final' as ok_pt \gset
select pg_temp.cek(:'ok_pt'::boolean and (select count(*) from sipintas.kk_pilihan where penilaian_id = :'pen_pt') = 2,
   'Pre-test final dengan soal pilihan hanya tercatat untuk 1 dari 3 mahasiswa (opsional)');
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb, false, null, jsonb_build_object(%L, jsonb_build_object(%s, 'd')))$$, :'pen_pt', :'m1', :bt2),
   'ubah soal pilihan setelah nilai final');
select pg_temp.sebagai('sigitm@ugm.ac.id');

-- ---------- 5. Dosen lain tidak bisa mengirim / melihat ----------
select pg_temp.sebagai(pg_temp.email('LSH'));
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_s1'), 'LSH mengirim nilai shift 1 milik DAT');
do $$ begin
  assert (select count(*) from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
          join sipintas.kk_kelompok k on k.id = p.kelompok_id join sipintas.kk_periode pr on pr.id = k.periode_id
          where pr.kode = '2026/2027') = 0, 'LSH tidak melihat nilai DAT';
  assert (select count(*) from sipintas.v_kk_kartu where periode_kode = '2026/2027') = 1, 'kartu shift3 LSH';
  assert (select count(*) from sipintas.kk_rekap((select id from sipintas.kk_periode where kode = '2025/2026'))) = 0, 'RPC kk_rekap kosong untuk dosen';
  raise notice 'OK  LSH: tidak bisa mengirim/melihat nilai shift 1; hanya kartu shift 3 miliknya';
end $$;
-- LSH tidak melihat nilai 2025/2026 dari penilai lain, tapi melihat miliknya
do $$ begin
  assert (select count(distinct p.penilai_id) from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id) = 1, 'hanya nilai milik LSH';
  raise notice 'OK  LSH hanya melihat skor dari penilaiannya sendiri (data impor 2025/2026)';
end $$;

-- ---------- 6. Admin skripsi & mahasiswa & anon ----------
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kk_impor_kelompok(%L, '[{"kelompok":"3","nim":"23/999109/TK/99109","nama":"X"}]', true)$$, :'per'),
                           'admin skripsi mengimpor kelompok KK');
do $$ begin
  assert (select count(*) from sipintas.kk_nilai) = 0, 'admin skripsi tidak melihat nilai KK';
  raise notice 'OK  admin skripsi: tidak bisa impor KK & tidak melihat nilai KK';
end $$;
select pg_temp.sebagai('sigitm@ugm.ac.id');
do $$ begin
  assert (select count(*) from sipintas.tugas_akhir) = 0, 'admin KK tidak melihat skripsi/tesis';
  assert (select count(*) from sipintas.kk_nilai) > 7000, 'admin KK melihat semua nilai KK';
  raise notice 'OK  admin KK: melihat semua nilai KK, tidak melihat tugas akhir';
end $$;
select pg_temp.sebagai((select o.email from core.orang o join sipintas.kk_anggota a on a.mahasiswa_id = o.id where o.email is not null limit 1));
do $$ begin
  assert (select count(*) from sipintas.kk_nilai) = 0 and (select count(*) from sipintas.kk_anggota) = 0
     and (select count(*) from sipintas.v_kk_rekap) = 0, 'mahasiswa tidak melihat apa pun';
  raise notice 'OK  mahasiswa peserta KK tidak melihat kelompok/nilai';
end $$;
reset role;
set role anon;
select pg_temp.harus_gagal($$select count(*) from sipintas.kk_nilai$$, 'anon membaca kk_nilai');
reset role;
set role authenticated;

-- ---------- 7. Impor nilai eLOK oleh admin + rekap ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_impor_nilai(:'per', 'elok', format($j$[{"nim":"%s","skor":"81,5"},{"nim":"23/999101/TK/99101","skor":77},
  {"nim":"23/999102/TK/99102","skor":90},{"nim":"23/999103/TK/99103","skor":60},{"nim":"23/999104/TK/99104","skor":70}]$j$, :'nim_lama')::jsonb,
  true, true) ->> 'ok' as ok_elok \gset
select pg_temp.harus_gagal(format($$select 1/((sipintas.kk_impor_nilai(%L, 'elok', '[{"nim":"23/000000/TK/00000","skor":1}]', true, true) ->> 'ok')::boolean::int)$$, :'per'),
                           'impor nilai NIM bukan peserta');
do $$ begin
  assert (select count(*) from sipintas.v_kk_penilaian v join sipintas.kk_periode p on p.id = v.periode_id
          where p.kode = '2026/2027' and v.komponen_kode = 'elok' and v.status = 'final') = 2, 'eLOK final 2 kelompok';
  assert (select (komponen -> 'elok' ->> 'nilai')::numeric from sipintas.v_kk_rekap where nim = '23/521212/TK/57490'
          and periode_id = (select id from sipintas.kk_periode where kode = '2026/2027')) = 81.5, 'koma desimal';
  raise notice 'OK  impor eLOK per NIM (koma desimal diterima) → final per kelompok';
end $$;

-- ---------- 8. Buka kunci, input atas nama, pindah kelompok, kunci periode ----------
select pg_temp.harus_gagal(format($$select sipintas.kk_buka_kunci(%L, '')$$, :'pen_s1'), 'buka kunci tanpa alasan');
select sipintas.kk_buka_kunci(:'pen_s1', 'Salah input butir c3');
select (sipintas.kk_kirim_nilai(:'pen_s1', :'skor_lengkap'::jsonb, true) ->> 'sumber') = 'admin' as ok_admin \gset
select pg_temp.cek(:'ok_admin'::boolean, 'admin membuka kunci (alasan wajib) lalu input atas nama penguji (sumber=admin)');
select pg_temp.harus_gagal($$delete from sipintas.kk_anggota where mahasiswa_id = (select orang_id from core.mahasiswa where nim = '23/999101/TK/99101')$$,
                           'hapus anggota yang sudah punya nilai');
select (sipintas.kk_impor_kelompok(:'per', $j$[{"kelompok":"2","nim":"23/999101/TK/99101"}]$j$, false) ->> 'ok')::boolean as ok_pindah \gset
select pg_temp.cek(not :'ok_pindah'::boolean, 'anggota yang sudah bernilai tidak bisa dipindah kelompok');
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'pindah', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999101/TK/99101'), 'kelompok', '2'))$$, :'kel1'),
   'pindah (dialog) anggota yang sudah bernilai');
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'keluarkan', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999101/TK/99101')))$$, :'kel1'),
   'keluarkan anggota yang sudah bernilai');
select pg_temp.harus_gagal(format($$select sipintas.kk_hapus_kelompok(%L)$$, :'kel1'), 'hapus kelompok yang sudah punya nilai');
select sipintas.kk_kelola_anggota(:'kel2', 'tambah', '{"nim":"23/999107/TK/99107","nama":"Uji Tujuh"}') -> 'peringatan' as w \gset
select pg_temp.cek(:'w'::text like '%sudah final%', 'tambah anggota ke kelompok yang penilaiannya final → peringatan buka kunci');
select sipintas.kk_kelola_anggota(:'kel2', 'keluarkan', jsonb_build_object('mahasiswa_id', pg_temp.mhs('23/999107/TK/99107'))) is not null as x \gset
select sipintas.kk_kunci_periode(:'per', true);
select pg_temp.harus_gagal(format($$select sipintas.kk_kelola_anggota(%L, 'tambah', '{"nim":"23/999107/TK/99107"}')$$, :'kel2'), 'kelola anggota pada periode terkunci');
select pg_temp.sebagai(pg_temp.email('MBS'));
select pg_temp.harus_gagal(format($$select sipintas.kk_kirim_nilai(id, '{}'::jsonb) from sipintas.kk_penilaian where penilai_id = %L
                                   and kelompok_id in (select id from sipintas.kk_kelompok where periode_id = %L) limit 1$$, pg_temp.dosen('MBS'), :'per'),
                           'kirim nilai pada periode terkunci');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kk_kunci_periode(%L, false)$$, :'per'), 'buka periode tanpa alasan');
select pg_temp.harus_gagal(format($$update sipintas.kk_kelompok set lokasi = 'Z' where periode_id = %L$$, :'per'), 'ubah kelompok pada periode terkunci');
update sipintas.kk_komponen set bobot = 50 where kode = 'studio';   -- RLS: 0 baris untuk admin KK
do $$ begin
  assert (select bobot from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id where p.kode = '2025/2026' and k.kode = 'studio') = 30,
         'bobot tidak berubah';
  raise notice 'OK  periode terkunci menolak perubahan; bobot rubrik hanya superadmin';
end $$;

-- ---------- 8b. Pemantau KK (herisutanta@): lihat semua, tidak bisa mengubah ----------
select pg_temp.sebagai('herisutanta@ugm.ac.id');
do $$ begin
  assert (select count(*) from sipintas.kk_nilai) > 7000, 'pemantau melihat semua nilai KK';
  assert (select count(*) from sipintas.v_kk_rekap where nilai_akhir is not null) >= 144, 'pemantau melihat rekap';
  assert (sipintas.saya() -> 'akses' ->> 'kk') = 'pemantau', 'level pemantau kk';
  assert (select count(*) from sipintas.kk_rekap((select id from sipintas.kk_periode where kode = '2025/2026'))) = 149, 'RPC kk_rekap pemantau';
  raise notice 'OK  pemantau KK melihat semua nilai & rekap';
end $$;
select pg_temp.harus_gagal(format($$select sipintas.kk_buka_kunci(%L, 'coba')$$, :'pen_s1'), 'pemantau membuka kunci');
select pg_temp.harus_gagal(format($$select sipintas.kk_impor_nilai(%L, 'elok', '[]', false, true)$$, :'per'), 'pemantau mengimpor nilai');
update sipintas.kk_kelompok set lokasi = 'UJI-PEMANTAU';   -- RLS: 0 baris untuk pemantau
reset role;
do $$ begin assert not exists (select 1 from sipintas.kk_kelompok where lokasi = 'UJI-PEMANTAU'), 'pemantau tidak mengubah kelompok';
  raise notice 'OK  pemantau tidak bisa mengubah data KK'; end $$;
set role authenticated;

-- ---------- 9. Audit ----------
reset role;
do $$ begin
  assert (select count(*) from core.audit_log where tabel = 'kk_penilaian' and aktor_email = 'sigitm@ugm.ac.id') > 0, 'audit admin';
  assert exists (select 1 from core.audit_log where tabel = 'kk_nilai' and aktor_email = (select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = 'DAT')),
         'audit dosen';
  raise notice 'OK  semua perubahan tercatat di core.audit_log';
end $$;
\echo 'SEMUA UJI KK LULUS'
