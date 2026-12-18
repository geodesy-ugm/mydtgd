-- =====================================================================
-- Uji SIPINTAS PRGG (setelah migrasi 20261120000300 + impor 12 + 20261122000300 + 20261124000100).
-- PRGG I & PRGG II (kelompok sama, nilai terpisah), CSV 5 kolom, atur penilai, rekap RPC,
-- hapus kelompok/periode, tautan per mata kuliah, kelola anggota tanpa CSV. DB uji berisi impor core (dosen asli; sigitm@ admin KK+PRGG,
-- cecep.pratama@ pemantau skripsi+KK+PRGG, helmy@ admin skripsi). Berhenti pada kegagalan pertama.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, false) $$;
create or replace function pg_temp.email(k text) returns text language sql as
$$ select o.email from core.dosen d join core.orang o on o.id = d.orang_id where d.kode_dosen = k $$;
create or replace function pg_temp.dosen(k text) returns uuid language sql as
$$ select d.orang_id from core.dosen d where d.kode_dosen = k $$;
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
-- skor JSON lengkap untuk semua anggota aktif sebuah penilaian: skor = dasar + no butir (butir mata kuliahnya)
create or replace function pg_temp.skor_lengkap(p_pen uuid, dasar int) returns jsonb language sql as $$
  select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, dasar + b.no) from sipintas.prgg_butir b
                                           join sipintas.prgg_komponen k on k.mk_id = b.mk_id where k.id = p.komponen_id))
  from sipintas.prgg_penilaian p join sipintas.prgg_anggota a on a.kelompok_id = p.kelompok_id and a.status = 'aktif'
  where p.id = p_pen $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set role authenticated;

-- ---------- 0. Data impor 2025/2026 (satu mata kuliah "PRGG", kurikulum lama) ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select m.id as mk_lama from sipintas.prgg_mk m join sipintas.prgg_periode p on p.id = m.periode_id where p.kode = '2025/2026' \gset
select pg_temp.cek((select count(*) from sipintas.prgg_mk m join sipintas.prgg_periode p on p.id = m.periode_id where p.kode = '2025/2026') = 1
              and (select nama from sipintas.prgg_mk where id = :mk_lama) = 'PRGG'
              and (select count(*) from sipintas.prgg_komponen where mk_id = :mk_lama) = 3
              and (select count(*) from sipintas.prgg_butir where mk_id = :mk_lama) = 11,
       'migrasi: 2025/2026 = satu mata kuliah "PRGG" (3 peran, 11 CPMK)');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap(:mk_lama)) = 136
              and (select count(nilai_akhir) from sipintas.prgg_rekap(:mk_lama)) = 135
              and (select count(*) from sipintas.prgg_rekap(:mk_lama) r join sipintas.prgg_anggota a on a.mahasiswa_id = r.mahasiswa_id and a.kelompok_id = r.kelompok_id
                   where r.status = 'aktif' and r.huruf is distinct from a.huruf_tercatat) = 0
              and (select count(*) from sipintas.prgg_rekap(:mk_lama) r join sipintas.prgg_anggota a on a.mahasiswa_id = r.mahasiswa_id and a.kelompok_id = r.kelompok_id
                   where abs(r.nilai_akhir - a.nilai_tercatat) > 0.01) = 0,
       'prgg_rekap 2025/2026: 136 anggota, 135 bernilai (1 mundur), huruf & nilai = sheet');
select pg_temp.cek((select count(*) from sipintas.prgg_capaian(:mk_lama)) = 135 * 11, 'prgg_capaian: 11 CPMK × 135 mahasiswa aktif');

-- ---------- 1. Admin PRGG membuat periode baru: PRGG I & PRGG II ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.prgg_buat_periode('2026/2027', 'PRGG 2026/2027 (uji)') as per \gset
select m.id as mk1 from sipintas.prgg_mk m where m.periode_id = :'per' and m.kode = 'prgg1' \gset
select m.id as mk2 from sipintas.prgg_mk m where m.periode_id = :'per' and m.kode = 'prgg2' \gset
select pg_temp.cek((select string_agg(nama || ':' || semester_ke, ',' order by urutan) from sipintas.prgg_mk where periode_id = :'per') = 'PRGG I:7,PRGG II:8'
              and (select count(*) from sipintas.prgg_komponen where mk_id = :mk1) = 3 and (select count(*) from sipintas.prgg_komponen where mk_id = :mk2) = 3
              and (select sum(bobot) from sipintas.prgg_komponen where mk_id = :mk1) = 100 and (select sum(bobot) from sipintas.prgg_komponen where mk_id = :mk2) = 100
              and (select count(*) from sipintas.prgg_butir where mk_id = :mk1) = 11 and (select count(*) from sipintas.prgg_butir where mk_id = :mk2) = 11
              and not (select bool_or(dibuka) from sipintas.prgg_komponen where periode_id = :'per'),
       'periode baru: PRGG I (sem. 7) & PRGG II (sem. 8), masing-masing 3 peran 50/25/25 & 11 CPMK (rubrik disalin), semua tertutup');
select pg_temp.cek((select array_agg(uraian order by no) from sipintas.prgg_butir where mk_id = :mk1)
                   = (select array_agg(uraian order by no) from sipintas.prgg_butir where mk_id = :mk2)
              and not exists (select 1 from sipintas.prgg_butir a join sipintas.prgg_butir b on a.id = b.id where a.mk_id = :mk1 and b.mk_id = :mk2),
       'rubrik PRGG I & II sama isinya tetapi baris terpisah (PI/nilai sendiri)');

-- ---------- 2. Impor CSV 5 kolom: pratinjau dengan galat ----------
select sipintas.prgg_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"22/999101/TK/99101","nama":"Uji Satu","judul":"Topik A"},
  {"baris":3,"kelompok":"1","nim":"22/999102/TK/99102","nama":""},
  {"baris":4,"kelompok":"1","nim":"22-999103-TK","nama":"Format Salah"},
  {"baris":5,"kelompok":"x","nim":"22/999104/TK/99104","nama":"Kelompok Salah"},
  {"baris":6,"kelompok":"2","nim":"22/999105/TK/99105","nama":"Uji Lima","email":"bukan-email"},
  {"baris":7,"kelompok":"2","nim":"22/999101/TK/99101","nama":"Dobel"},
  {"baris":8,"kelompok":"3","nim":"22/498461/TK/54677","nama":"Salah Ketik"}
]$j$::jsonb, false) as hasil \gset
select pg_temp.cek(not (:'hasil'::jsonb ->> 'ok')::boolean and jsonb_array_length(:'hasil'::jsonb -> 'galat') = 6
              and (:'hasil'::jsonb -> 'galat')::text like '%mirip dengan 22/498460/TK/54677%'
              and (select count(*) from sipintas.prgg_kelompok where periode_id = :'per') = 0,
       'pratinjau: 6 galat (nama wajib, format NIM, kelompok, email, NIM dobel, NIM mirip = salah ketik); tidak menyimpan');

-- ---------- 3. Impor CSV valid: 2 kelompok, 1 mahasiswa lama + 4 baru; kolom penilai/tautan diabaikan ----------
select sipintas.prgg_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"22/498460/TK/54677","nama":"","judul":"Topik Satu","pembimbing":"DYN","link_proposal":"https://x"},
  {"baris":3,"kelompok":"1","nim":"22/999101/TK/99101","nama":"Uji Satu","email":"uji.satu@mail.ugm.ac.id"},
  {"baris":4,"kelompok":"1","nim":"22/999102/TK/99102","nama":"Uji Dua","judul":"Topik Lain"},
  {"baris":5,"kelompok":"2","nim":"22/999103/TK/99103","nama":"Uji Tiga","judul":"Topik Dua"},
  {"baris":6,"kelompok":"2","nim":"22/999104/TK/99104","nama":"Uji Empat"}
]$j$::jsonb, true) as hasil \gset
select pg_temp.cek((:'hasil'::jsonb ->> 'disimpan')::boolean
              and (:'hasil'::jsonb -> 'peringatan')::text like '%judul berbeda%'
              and (select count(*) from sipintas.prgg_kelompok where periode_id = :'per') = 2
              and (select count(*) from sipintas.prgg_anggota where periode_id = :'per') = 5
              and (select count(*) from core.mahasiswa where nim like '22/9991%') = 4
              and (select count(*) from sipintas.prgg_penilaian p join sipintas.prgg_kelompok k on k.id = p.kelompok_id where k.periode_id = :'per') = 0
              and (select judul = 'Topik Satu' from sipintas.prgg_kelompok where periode_id = :'per' and no = 1)
              and not exists (select 1 from sipintas.prgg_tautan where periode_id = :'per'),
       'CSV disimpan: 2 kelompok, 5 anggota (4 baru), judul (baris pertama), tanpa penugasan & tautan dari CSV');
select k.id as kel1 from sipintas.prgg_kelompok k where k.periode_id = :'per' and k.no = 1 \gset
select k.id as kel2 from sipintas.prgg_kelompok k where k.periode_id = :'per' and k.no = 2 \gset
select (select id from sipintas.prgg_komponen where mk_id = :mk1 and kode = 'pembimbing') as k1pb,
       (select id from sipintas.prgg_komponen where mk_id = :mk1 and kode = 'penguji1') as k1p1,
       (select id from sipintas.prgg_komponen where mk_id = :mk1 and kode = 'penguji2') as k1p2,
       (select id from sipintas.prgg_komponen where mk_id = :mk2 and kode = 'pembimbing') as k2pb,
       (select id from sipintas.prgg_komponen where mk_id = :mk2 and kode = 'penguji1') as k2p1,
       (select id from sipintas.prgg_komponen where mk_id = :mk2 and kode = 'penguji2') as k2p2 \gset

-- ---------- 4. Atur penilai (banyak sekaligus) — PRGG I & II, pembimbing sama di keduanya ----------
select sipintas.prgg_atur_penilai(:'per', jsonb_build_array(
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k1pb, 'penilai_id', pg_temp.dosen('DYN')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k1p1, 'penilai_id', pg_temp.dosen('NRW')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k1p2, 'penilai_id', pg_temp.dosen('HST')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k2pb, 'penilai_id', pg_temp.dosen('DYN')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k2p1, 'penilai_id', pg_temp.dosen('HST')),
  jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k2p2, 'penilai_id', pg_temp.dosen('CAR')),
  jsonb_build_object('kelompok_id', :'kel2', 'komponen_id', :k1pb, 'penilai_id', pg_temp.dosen('BKC')),
  jsonb_build_object('kelompok_id', :'kel2', 'komponen_id', :k1p1, 'penilai_id', pg_temp.dosen('BLM'))
)) as hasil \gset
select pg_temp.cek((:'hasil'::jsonb ->> 'diubah')::int = 8 and jsonb_array_length(:'hasil'::jsonb -> 'galat') = 0
              and (select count(*) from sipintas.v_prgg_penilaian where kelompok_id = :'kel1') = 6
              and (select count(*) from sipintas.v_prgg_penilaian where kelompok_id = :'kel1' and penilai_kode = 'DYN') = 2,
       'atur penilai: 8 penugasan; DYN pembimbing PRGG I & II (boleh lintas mata kuliah)');
select sipintas.prgg_atur_penilai(:'per', jsonb_build_array(
  jsonb_build_object('kelompok_id', :'kel2', 'komponen_id', :k1pb, 'penilai_id', pg_temp.dosen('BLM')),
  jsonb_build_object('kelompok_id', :'kel2', 'komponen_id', :k1p1, 'penilai_id', pg_temp.dosen('BKC')))) as hasil \gset
select pg_temp.cek((select penilai_kode from sipintas.v_prgg_penilaian where kelompok_id = :'kel2' and komponen_id = :k1pb) = 'BLM'
              and (select penilai_kode from sipintas.v_prgg_penilaian where kelompok_id = :'kel2' and komponen_id = :k1p1) = 'BKC',
       'tukar peran BKC ⇄ BLM dalam satu panggilan');
select pg_temp.harus_gagal(format($$select sipintas.prgg_atur_penilai(%L, jsonb_build_array(jsonb_build_object('kelompok_id', %L, 'komponen_id', %s, 'penilai_id', %L)))$$,
       :'per', :'kel2', :k1p2, pg_temp.dosen('BLM')), 'satu dosen dua peran di kelompok yang sama (mata kuliah sama)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_atur_penilai(%L, jsonb_build_array(jsonb_build_object('kelompok_id', %L, 'komponen_id', %s, 'penilai_id', %L)))$$,
       :'per', :'kel1', :k1pb, (select orang_id from core.mahasiswa limit 1)), 'penilai bukan dosen/tamu');
select sipintas.prgg_atur_penilai(:'per', jsonb_build_array(jsonb_build_object('kelompok_id', :'kel2', 'komponen_id', :k1p1, 'penilai_id', null))) as hasil \gset
select pg_temp.cek((select count(*) from sipintas.prgg_penilaian where kelompok_id = :'kel2') = 1, 'penilai dikosongkan → penugasan tanpa nilai dihapus');

select id as pen_pb from sipintas.prgg_penilaian where kelompok_id = :'kel1' and komponen_id = :k1pb \gset
select id as pen_p1 from sipintas.prgg_penilaian where kelompok_id = :'kel1' and komponen_id = :k1p1 \gset
select id as pen_p2 from sipintas.prgg_penilaian where kelompok_id = :'kel1' and komponen_id = :k1p2 \gset
select id as pen2_pb from sipintas.prgg_penilaian where kelompok_id = :'kel1' and komponen_id = :k2pb \gset

-- ---------- 5. Peran tertutup → kartu tidak tampil & kirim ditolak; buka PRGG I saja ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select count(*) from sipintas.v_prgg_kartu where periode_id = :'per') = 0, 'peran tertutup: kartu DYN belum tampil');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_pb'), 'kirim nilai saat peran tertutup');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.prgg_atur_komponen(id, true) from sipintas.prgg_komponen where mk_id = :mk1;

-- ---------- 6. Pembimbing: kartu PRGG I saja, draf, final ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select count(*) from sipintas.v_prgg_kartu where periode_id = :'per') = 1
              and (select mk_nama from sipintas.v_prgg_kartu where periode_id = :'per') = 'PRGG I'
              and (select jsonb_array_length(anggota) from sipintas.v_prgg_kartu where periode_id = :'per') = 3,
       'kartu DYN: hanya PRGG I (PRGG II belum dibuka), 3 anggota');
select pg_temp.cek((select count(*) from sipintas.prgg_penilaian where kelompok_id = :'kel1') = 6
              and (select count(*) from sipintas.prgg_kelompok where periode_id = :'per') = 1,
       'DYN melihat penugasan kelompoknya, tidak melihat kelompok lain');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kirim_nilai(%L, jsonb_build_object((select mahasiswa_id from sipintas.prgg_anggota where kelompok_id = %L limit 1),
       jsonb_build_object((select id from sipintas.prgg_butir where mk_id = %s and no = 1), 80)))$$, :'pen_pb', :'kel1', :mk2), 'butir PRGG II di formulir PRGG I');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kirim_nilai(%L, jsonb_build_object((select mahasiswa_id from sipintas.prgg_anggota where kelompok_id = %L limit 1),
       jsonb_build_object((select id from sipintas.prgg_butir where mk_id = %s and no = 1), 101)))$$, :'pen_pb', :'kel1', :mk1), 'skor 101');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kirim_nilai(%L, '{}'::jsonb, true)$$, :'pen_pb'), 'final dengan skor belum lengkap');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_p1'), 'DYN mengisi formulir Penguji 1');
select sipintas.prgg_kirim_nilai(:'pen_pb', pg_temp.skor_lengkap(:'pen_pb', 70), true, '2026-12-01') ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'final', 'pembimbing PRGG I final');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kirim_nilai(%L, '{}'::jsonb)$$, :'pen2_pb'), 'kirim PRGG II saat belum dibuka');
select pg_temp.harus_gagal($$insert into sipintas.prgg_nilai select penilaian_id, mahasiswa_id, butir_id, 99 from sipintas.prgg_nilai limit 1$$, 'insert langsung ke prgg_nilai');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap(:mk1)) = 0, 'dosen biasa: prgg_rekap kosong');

-- ---------- 7. Judul (satu untuk PRGG I & II) & tautan (per mata kuliah): pembimbing boleh, penguji tidak ----------
select sipintas.prgg_simpan_kelompok(:'kel1', '{"link_poster":"https://drive.google.com/poster","judul":"Topik Satu (rev)"}', :mk1) -> 'tautan' as tt \gset
select pg_temp.cek(jsonb_array_length(:'tt'::jsonb) = 1 and (:'tt'::jsonb -> 0 ->> 'link_poster') = 'https://drive.google.com/poster'
              and (:'tt'::jsonb -> 0 ->> 'mk_id')::int = :mk1
              and (select judul from sipintas.prgg_kelompok where id = :'kel1') = 'Topik Satu (rev)',
       'pembimbing menyimpan judul (bersama) & tautan poster PRGG I');
select pg_temp.cek((select link_poster from sipintas.v_prgg_kartu where kelompok_id = :'kel1' and mk_id = :mk1 limit 1) = 'https://drive.google.com/poster',
       'kartu PRGG I menampilkan tautan PRGG I');
select sipintas.prgg_simpan_kelompok(:'kel1', '{"link_poster":"https://drive.google.com/poster-2","link_produk":"https://github.com/x"}', :mk2);
select pg_temp.cek((select link_poster from sipintas.prgg_tautan where kelompok_id = :'kel1' and mk_id = :mk2) = 'https://drive.google.com/poster-2'
              and (select link_poster from sipintas.prgg_tautan where kelompok_id = :'kel1' and mk_id = :mk1) = 'https://drive.google.com/poster'
              and (select link_produk from sipintas.prgg_tautan where kelompok_id = :'kel1' and mk_id = :mk1) is null,
       'tautan PRGG II tersimpan terpisah dari PRGG I');
select sipintas.prgg_simpan_kelompok(:'kel1', '{"link_poster":"","link_produk":""}', :mk2);
select pg_temp.cek(not exists (select 1 from sipintas.prgg_tautan where kelompok_id = :'kel1' and mk_id = :mk2), 'mengosongkan semua tautan menghapus barisnya');
select pg_temp.harus_gagal(format($$select sipintas.prgg_simpan_kelompok(%L, '{"link_produk":"ftp://x"}', %s)$$, :'kel1', :mk1), 'tautan bukan http(s)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_simpan_kelompok(%L, '{"link_produk":"https://x"}')$$, :'kel1'), 'tautan tanpa mata kuliah');
select pg_temp.harus_gagal(format($$select sipintas.prgg_simpan_kelompok(%L, '{"link_produk":"https://x"}', %s)$$, :'kel1', :mk_lama), 'tautan untuk mata kuliah periode lain');
select pg_temp.sebagai(pg_temp.email('BLM'));
select sipintas.prgg_simpan_kelompok(:'kel2', '{"link_proposal":"https://drive.google.com/p2"}', :mk1);
select pg_temp.harus_gagal(format($$select sipintas.prgg_simpan_kelompok(%L, '{"link_proposal":"https://x"}', %s)$$, :'kel2', :mk2),
       'pembimbing PRGG I mengubah tautan PRGG II (bukan pembimbingnya)');
select pg_temp.sebagai(pg_temp.email('NRW'));
select pg_temp.harus_gagal(format($$select sipintas.prgg_simpan_kelompok(%L, '{"judul":"x"}')$$, :'kel1'), 'penguji mengubah judul');
select pg_temp.harus_gagal(format($$select sipintas.prgg_simpan_kelompok(%L, '{"link_poster":"https://x"}', %s)$$, :'kel1', :mk1), 'penguji mengubah tautan');
select pg_temp.harus_gagal(format($$insert into sipintas.prgg_tautan (kelompok_id, mk_id, periode_id) values (%L, %s, %L)$$, :'kel1', :mk2, :'per'),
       'insert langsung ke prgg_tautan');
select pg_temp.cek((select count(*) from sipintas.prgg_nilai where penilaian_id = :'pen_pb') = 0, 'penguji 1 tidak melihat skor pembimbing');
select sipintas.prgg_kirim_nilai(:'pen_p1', pg_temp.skor_lengkap(:'pen_p1', 75), true) ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'final', 'penguji 1 PRGG I final');

-- ---------- 8. Admin: buka kunci (alasan wajib), input atas nama penguji 2 ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_buka_kunci(%L, '')$$, :'pen_p1'), 'buka kunci tanpa alasan');
select sipintas.prgg_buka_kunci(:'pen_p1', 'koreksi butir 3');
select sipintas.prgg_kirim_nilai(:'pen_p1', pg_temp.skor_lengkap(:'pen_p1', 75), true) ->> 'sumber' as src \gset
select sipintas.prgg_kirim_nilai(:'pen_p2', pg_temp.skor_lengkap(:'pen_p2', 80), true) ->> 'sumber' as src2 \gset
select pg_temp.cek(:'src' = 'admin' and :'src2' = 'admin', 'admin buka kunci lalu input atas nama penguji (sumber=admin)');
select (sipintas.prgg_atur_penilai(:'per', jsonb_build_array(jsonb_build_object('kelompok_id', :'kel1', 'komponen_id', :k1pb, 'penilai_id', pg_temp.dosen('CAR'))))
        -> 'galat')::text as g \gset
select pg_temp.cek(:'g' like '%sudah final%', 'penilai yang nilainya final tidak bisa diganti (galat, bukan diam-diam)');

-- ---------- 9. Rekap PRGG I terpisah dari PRGG II ----------
-- pembimbing: rerata(70+1..70+11)=76; penguji1: 81; penguji2: 86 → 0,5·76 + 0,25·81 + 0,25·86 = 79,75 → A-
select pg_temp.cek((select bool_and(nilai_akhir = 79.75 and huruf = 'A-' and semua_final) from sipintas.prgg_rekap(:mk1) where kelompok_id = :'kel1')
              and (select count(*) from sipintas.prgg_rekap(:mk1) where kelompok_id = :'kel1') = 3
              and (select pembimbing_kode from sipintas.prgg_rekap(:mk1) where kelompok_id = :'kel1' limit 1) = 'DYN',
       'rekap PRGG I kelompok 1: 79,75 (A-), pembimbing DYN');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap(:mk2)) = 5 and (select count(nilai_akhir) from sipintas.prgg_rekap(:mk2)) = 0,
       'rekap PRGG II: anggota sama (5), belum ada nilai — tidak tercampur PRGG I');
select pg_temp.cek((select bool_and(skor = 73.75 + butir_no) from sipintas.prgg_capaian(:mk1) where kelompok_no = 1)
              and (select count(*) from sipintas.prgg_capaian(:mk2)) = 0,
       'prgg_capaian PRGG I = rerata berbobot peran; PRGG II kosong');

-- ---------- 10. Anggota bernilai: tidak bisa dihapus/dipindah; mundur ----------
select pg_temp.harus_gagal(format($$delete from sipintas.prgg_anggota where kelompok_id = %L and mahasiswa_id = (select orang_id from core.mahasiswa where nim = '22/999101/TK/99101')$$, :'kel1'),
       'hapus anggota yang sudah punya nilai');
select sipintas.prgg_impor_kelompok(:'per', $j$[{"baris":2,"kelompok":"2","nim":"22/999101/TK/99101"}]$j$::jsonb, false) as hasil \gset
select pg_temp.cek(not (:'hasil'::jsonb ->> 'ok')::boolean, 'anggota yang sudah bernilai tidak bisa dipindah kelompok');
update sipintas.prgg_anggota set status = 'mundur' where kelompok_id = :'kel1' and mahasiswa_id = (select orang_id from core.mahasiswa where nim = '22/999101/TK/99101');
select pg_temp.cek((select nilai_akhir is null and not lengkap from sipintas.prgg_rekap(:mk1) r where r.nim = '22/999101/TK/99101'),
       'anggota mundur tidak mendapat nilai akhir');
update sipintas.prgg_anggota set status = 'aktif' where kelompok_id = :'kel1' and mahasiswa_id = (select orang_id from core.mahasiswa where nim = '22/999101/TK/99101');

-- ---------- 11. Pemantau ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.prgg_rekap(:mk1)) = 5
              and (select count(*) from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id where p.kelompok_id = :'kel1') = 99,
       'pemantau PRGG melihat semua rekap & skor');
select pg_temp.harus_gagal(format($$select sipintas.prgg_buka_kunci(%L, 'x')$$, :'pen_pb'), 'pemantau membuka kunci');
select pg_temp.harus_gagal(format($$select sipintas.prgg_atur_penilai(%L, '[]')$$, :'per'), 'pemantau mengatur penilai');
select pg_temp.harus_gagal(format($$select sipintas.prgg_hapus_kelompok(%L, 'HAPUS')$$, :'kel2'), 'pemantau menghapus kelompok');
update sipintas.prgg_kelompok set judul = 'Diubah pemantau' where id = :'kel1';
select pg_temp.cek((select judul from sipintas.prgg_kelompok where id = :'kel1') = 'Topik Satu (rev)', 'pemantau tidak bisa mengubah data PRGG');

-- ---------- 12. Admin modul lain, mahasiswa, anon ----------
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.prgg_kelompok) = 0 and (select count(*) from sipintas.prgg_rekap(:mk_lama)) = 0,
       'admin skripsi tidak melihat PRGG');
select pg_temp.harus_gagal(format($$select sipintas.prgg_hapus_periode(%L, '2026/2027')$$, :'per'), 'admin skripsi menghapus periode PRGG');
select pg_temp.sebagai((select o.email from core.orang o join sipintas.prgg_anggota a on a.mahasiswa_id = o.id where o.email is not null limit 1));
select pg_temp.cek((select count(*) from sipintas.prgg_kelompok) = 0 and (select count(*) from sipintas.prgg_nilai) = 0
              and (select count(*) from sipintas.prgg_capaian(:mk_lama)) = 0,
       'mahasiswa peserta PRGG tidak melihat kelompok/nilai');
reset role;
set role anon;
select pg_temp.harus_gagal($$select count(*) from sipintas.prgg_nilai$$, 'anon membaca prgg_nilai');
select pg_temp.harus_gagal($$select * from sipintas.prgg_rekap(1)$$, 'anon memanggil prgg_rekap');
reset role;
set role authenticated;

-- ---------- 12b. Kelola anggota tanpa unggah ulang CSV ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22/999106/TK/99106","nama":"X"}')$$, :'kel2'), 'dosen menambah anggota');
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22/999106/TK/99106","nama":"X"}')$$, :'kel2'), 'pemantau menambah anggota');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.prgg_kelola_anggota(:'kel2', 'tambah', '{"nim":" 22/999106/tk/99106 ","nama":"Uji  Enam","email":"uji.enam@mail.ugm.ac.id"}') as h \gset
select pg_temp.cek((:'h'::jsonb ->> 'pesan') like 'Mahasiswa baru 22/999106/TK/99106%'
              and (select count(*) from sipintas.prgg_anggota where kelompok_id = :'kel2') = 3
              and (select o.nama from core.orang o join core.mahasiswa m on m.orang_id = o.id where m.nim = '22/999106/TK/99106') = 'Uji Enam'
              and (select max(urutan) from sipintas.prgg_anggota where kelompok_id = :'kel2') = 3,
       'tambah anggota: mahasiswa baru dibuat (NIM dirapikan, urutan terakhir)');
select sipintas.prgg_kelola_anggota(:'kel2', 'tambah', '{"nim":"22/503460/TK/55010"}') ->> 'pesan' as p \gset
select pg_temp.cek(:'p' ilike '%Firsty%ditambahkan ke kelompok 2%' and (select count(*) from sipintas.prgg_anggota where kelompok_id = :'kel2') = 4,
       'tambah anggota: mahasiswa lama cukup NIM');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22/503460/TK/55010"}')$$, :'kel2'), 'NIM sudah anggota kelompok ini');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22/503461/TK/55010","nama":"Salah Ketik"}')$$, :'kel2'), 'NIM mirip (salah ketik)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22-999107","nama":"X"}')$$, :'kel2'), 'format NIM salah');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22/999107/TK/99107"}')$$, :'kel2'), 'NIM baru tanpa nama');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22/999107/TK/99107","nama":"X","email":"uji.enam@mail.ugm.ac.id"}')$$, :'kel2'), 'email dipakai orang lain');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'tambah', '{"nim":"22/999101/TK/99101"}')$$, :'kel2'), 'tambah = pindah anggota yang sudah bernilai');
select sipintas.prgg_kelola_anggota(:'kel1', 'tambah', '{"nim":"22/999107/TK/99107","nama":"Uji Tujuh"}') as h \gset
select pg_temp.cek((:'h'::jsonb -> 'peringatan')::text like '%buka kuncinya%',
       'tambah ke kelompok yang penilaiannya final: peringatan buka kunci');
select pg_temp.cek((select nilai_akhir is null from sipintas.prgg_rekap(:mk1) where nim = '22/999107/TK/99107'), 'anggota baru belum bernilai di rekap');
select sipintas.prgg_kelola_anggota(:'kel1', 'keluarkan', jsonb_build_object('mahasiswa_id', :'h'::jsonb ->> 'mahasiswa_id'));
select pg_temp.cek(not exists (select 1 from sipintas.prgg_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id where m.nim = '22/999107/TK/99107')
              and exists (select 1 from core.mahasiswa where nim = '22/999107/TK/99107'),
       'keluarkan anggota tanpa nilai; data mahasiswa tetap ada');
select orang_id as m6 from core.mahasiswa where nim = '22/999106/TK/99106' \gset
select orang_id as m55 from core.mahasiswa where nim = '22/503460/TK/55010' \gset
select orang_id as m01 from core.mahasiswa where nim = '22/999101/TK/99101' \gset
select sipintas.prgg_kelola_anggota(:'kel2', 'ubah', jsonb_build_object('mahasiswa_id', :'m6', 'nama', 'Uji Enam Baru', 'email', ''));
select pg_temp.cek((select nama = 'Uji Enam Baru' and email is null from core.orang where id = :'m6'), 'ubah nama & kosongkan email mahasiswa buatan PRGG');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'ubah', jsonb_build_object('mahasiswa_id', %L, 'nama', 'Nama Lain'))$$, :'kel2', :'m55'),
       'ubah nama data induk (bukan buatan PRGG)');
select sipintas.prgg_kelola_anggota(:'kel2', 'ubah', jsonb_build_object('mahasiswa_id', :'m55', 'status', 'mundur'));
select pg_temp.cek((select status from sipintas.prgg_anggota where kelompok_id = :'kel2' and mahasiswa_id = :'m55') = 'mundur', 'ubah status → mundur');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'ubah', jsonb_build_object('mahasiswa_id', %L, 'status', 'lulus'))$$, :'kel2', :'m55'), 'status tidak dikenal');
select sipintas.prgg_kelola_anggota(:'kel2', 'pindah', jsonb_build_object('mahasiswa_id', :'m6', 'kelompok', '3')) as h \gset
select pg_temp.cek((:'h'::jsonb -> 'peringatan')::text like '%telah dibuat%'
              and (select k.no from sipintas.prgg_anggota a join sipintas.prgg_kelompok k on k.id = a.kelompok_id where a.mahasiswa_id = :'m6' and a.periode_id = :'per') = 3,
       'pindah ke kelompok 3 (kelompok baru dibuat)');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'pindah', jsonb_build_object('mahasiswa_id', %L, 'kelompok', '2'))$$, :'kel1', :'m01'), 'pindah anggota bernilai');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'keluarkan', jsonb_build_object('mahasiswa_id', %L))$$, :'kel1', :'m01'), 'keluarkan anggota bernilai');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'keluarkan', jsonb_build_object('mahasiswa_id', %L))$$, :'kel1', :'m55'), 'keluarkan yang bukan anggota kelompok itu');
select sipintas.prgg_kelola_anggota(:'kel2', 'keluarkan', jsonb_build_object('mahasiswa_id', :'m55'));
select pg_temp.cek((select count(*) from sipintas.prgg_anggota where kelompok_id = :'kel2') = 2, 'kelompok 2 kembali 2 anggota');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kelola_anggota(%L, 'hapus', '{}')$$, :'kel2'), 'aksi tidak dikenal');

-- ---------- 13. Hapus kelompok ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.prgg_hapus_kelompok(:'kel2') ->> 'anggota' as n \gset
select pg_temp.cek(:'n' = '2' and not exists (select 1 from sipintas.prgg_kelompok where id = :'kel2')
              and exists (select 1 from core.mahasiswa where nim = '22/999103/TK/99103'),
       'hapus kelompok tanpa nilai (2 anggota); data mahasiswa tetap ada');
select pg_temp.harus_gagal(format($$select sipintas.prgg_hapus_kelompok(%L)$$, :'kel1'), 'hapus kelompok bernilai tanpa ketik HAPUS');

-- ---------- 14. Kunci & hapus periode ----------
select sipintas.prgg_kunci_periode(:'per', true, 'selesai');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_pb'), 'kirim nilai pada periode terkunci');
select pg_temp.harus_gagal(format($$select sipintas.prgg_hapus_kelompok(%L, 'HAPUS')$$, :'kel1'), 'hapus kelompok pada periode terkunci');
select pg_temp.harus_gagal(format($$select sipintas.prgg_hapus_periode(%L, '2026/2027')$$, :'per'), 'hapus periode terkunci');
select pg_temp.harus_gagal(format($$select sipintas.prgg_kunci_periode(%L, false)$$, :'per'), 'buka periode tanpa alasan');
select sipintas.prgg_kunci_periode(:'per', false, 'uji hapus');
select pg_temp.harus_gagal(format($$select sipintas.prgg_hapus_periode(%L, 'salah')$$, :'per'), 'hapus periode tanpa ketik kode');
select pg_temp.cek((sipintas.prgg_hapus_kelompok(:'kel1', 'HAPUS') ->> 'skor')::int = 99, 'hapus kelompok bernilai dengan ketik HAPUS (99 skor)');
select sipintas.prgg_hapus_periode(:'per', '2026/2027') ->> 'periode' as hp \gset
select pg_temp.cek(:'hp' = '2026/2027' and not exists (select 1 from sipintas.prgg_periode where id = :'per')
              and not exists (select 1 from sipintas.prgg_mk where periode_id = :'per')
              and (select count(*) from sipintas.prgg_rekap(:mk_lama)) = 136,
       'hapus periode 2026/2027 (mata kuliah, peran, rubrik ikut); 2025/2026 utuh');

-- ---------- 15. Rubrik hanya superadmin; audit ----------
update sipintas.prgg_butir set bobot = 2 where mk_id = :mk_lama and no = 1;
select pg_temp.cek((select bobot from sipintas.prgg_butir where mk_id = :mk_lama and no = 1) = 1, 'admin PRGG tidak bisa mengubah rubrik (superadmin saja)');
reset role;
select pg_temp.cek((select count(*) from core.audit_log where tabel = 'prgg_penilaian' and aktor_email = 'sigitm@ugm.ac.id') > 0
              and (select count(*) from core.audit_log where tabel = 'prgg_nilai' and aktor_email = pg_temp.email('DYN')) > 0
              and (select count(*) from core.audit_log where tabel = 'prgg_periode' and aksi = 'DELETE') > 0
              and (select count(*) from core.audit_log where tabel = 'prgg_tautan' and aktor_email = pg_temp.email('DYN')) > 0
              and (select count(*) from core.audit_log where tabel = 'orang' and aksi = 'UPDATE' and aktor_email = 'sigitm@ugm.ac.id') > 0,
       'semua perubahan (tautan, data mahasiswa, hapus periode) tercatat di core.audit_log');
\echo 'SEMUA UJI PRGG LULUS'
