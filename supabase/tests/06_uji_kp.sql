-- =====================================================================
-- Uji SIPINTAS Kerja Praktik (setelah migrasi 20261120000400 + impor 13).
-- DB uji berisi impor core (dosen asli; sigitm@ admin KK+PRGG+KP, cecep.pratama@ pemantau
-- skripsi+KK+PRGG+KP, helmy@ admin skripsi). Berhenti pada kegagalan pertama.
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
-- skor lengkap untuk semua anggota aktif sebuah penilaian: skor = dasar + no butir
create or replace function pg_temp.skor_lengkap(p_pen uuid, dasar int) returns jsonb language sql as $$
  select jsonb_object_agg(a.mahasiswa_id, (select jsonb_object_agg(b.id, dasar + b.no) from sipintas.kp_butir b
                                           where b.komponen_id = p.komponen_id))
  from sipintas.kp_penilaian p join sipintas.kp_anggota a on a.kelompok_id = p.kelompok_id and a.status = 'aktif'
  where p.id = p_pen $$;
create or replace function pg_temp.nama_instansi(p_pen uuid, nama text) returns jsonb language sql as $$
  select jsonb_object_agg(a.mahasiswa_id, jsonb_build_object('nama', nama, 'link_bukti', 'https://drive.google.com/bukti'))
  from sipintas.kp_penilaian p join sipintas.kp_anggota a on a.kelompok_id = p.kelompok_id and a.status = 'aktif'
  where p.id = p_pen $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
set role authenticated;

-- ---------- 0. Data impor ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.v_kp_rekap r join sipintas.kp_periode p on p.id = r.periode_id where p.kode = '2025/2026') = 128
              and (select count(nilai_akhir) from sipintas.v_kp_rekap r join sipintas.kp_periode p on p.id = r.periode_id where p.kode = '2025/2026') = 95
              and (select count(*) from sipintas.v_kp_rekap where nilai_akhir is not null and huruf is distinct from huruf_tercatat) = 0
              and (select max(abs(selisih_tercatat)) from sipintas.v_kp_rekap) <= 0.01
              and (select count(*) from sipintas.v_kp_kelompok v join sipintas.kp_periode p on p.id = v.periode_id where p.kode = '2025/2026') = 54,
       'impor 2025/2026: 54 kelompok, 128 anggota, 95 bernilai (Nicholas draf), huruf = sheet, selisih ≤ 0,01');
select pg_temp.cek((select count(*) from sipintas.v_kp_penilaian v join sipintas.kp_periode p on p.id = v.periode_id
                    where p.kode = '2025/2026' and v.status = 'final') = 83
              and (select count(*) from sipintas.v_kp_penilaian v join sipintas.kp_periode p on p.id = v.periode_id
                    where p.kode = '2025/2026' and v.status = 'draf' and v.kelompok_no = 11 and v.komponen_kode = 'pembimbing') = 1
              and (select count(*) from sipintas.v_kp_penilaian v join sipintas.kp_periode p on p.id = v.periode_id
                    where p.kode = '2025/2026' and v.status = 'belum') = 24,
       'status: 83 penilaian final, dosen kel. 11 draf (butir 5 kosong), 12 kelompok belum dinilai');
select pg_temp.cek((select count(*) from sipintas.v_kp_respon where mahasiswa_id is not null and kelompok_no = 1) = 2,
       'respons Google Form 2026/2027 cocok ke 2 anggota kelompok 1');
select pg_temp.cek((select durasi_hari from sipintas.v_kp_kelompok v join sipintas.kp_periode p on p.id = v.periode_id
                    where p.kode = '2025/2026' and v.no = 1) = 32,
       'tanggal pelaksanaan terurai: kelompok 1 = 32 hari (sama dengan kolom R)');

-- ---------- 1. Dosen hanya melihat kelompok bimbingannya ----------
select pg_temp.sebagai(pg_temp.email('ABS'));
select pg_temp.cek((select count(*) from sipintas.v_kp_kartu) = 5
              and (select count(*) from sipintas.kp_kelompok) = 5
              and (select count(*) from sipintas.kp_respon_instansi) = 0
              and (select count(distinct penilaian_id) from sipintas.kp_nilai) = 10,
       'ABS: 5 kartu/kelompok, hanya skor kelompoknya, tidak melihat respons form mahasiswa lain');
select pg_temp.harus_gagal(format($$select sipintas.kp_respon_kelompok(%L)$$,
       (select id from sipintas.kp_kelompok k where k.pembimbing_id = (select orang_id from core.dosen where kode_dosen = 'CLV') limit 1)),
       'ABS membaca respons kelompok dosen lain');

-- ---------- 2. Admin membuat periode baru (komponen & rubrik disalin, tertutup) ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_buat_periode('2027/2028', 'KP 2027/2028 (uji)', null, null, null, null, 'https://forms.gle/uji') as per \gset
select pg_temp.cek((select count(*) from sipintas.kp_komponen where periode_id = :'per') = 2
              and (select sum(bobot) from sipintas.kp_komponen where periode_id = :'per') = 100
              and (select string_agg(kode || ':' || jumlah_butir, ',' order by urutan) from sipintas.v_kp_komponen where periode_id = :'per') = 'pembimbing:6,instansi:8'
              and not (select bool_or(dibuka) from sipintas.kp_komponen where periode_id = :'per'),
       'periode baru: pembimbing 60 (6 butir) + instansi 40 (8 butir), tertutup');

-- ---------- 3. Impor CSV (kelompok, nim, nama, email): pratinjau dengan galat ----------
select sipintas.kp_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"25/998101/TK/98101","nama":"Uji Satu"},
  {"baris":3,"kelompok":"1","nim":"25/998102/TK/98102","nama":""},
  {"baris":4,"kelompok":"1","nim":"25-998103-TK","nama":"Format Salah"},
  {"baris":5,"kelompok":"x","nim":"25/998105/TK/98105","nama":"Kelompok Salah"},
  {"baris":6,"kelompok":"2","nim":"25/998106/TK/98106","nama":"Email Salah","email":"bukan-email"},
  {"baris":7,"kelompok":"2","nim":"25/998101/TK/98101","nama":"Uji Satu Dobel"},
  {"baris":8,"kelompok":"5","nim":"22/503360/TK/55010","nama":"Firsty Tisa Syahdilla"}
]$j$::jsonb, false) as hasil \gset
select pg_temp.cek(not (:'hasil'::jsonb ->> 'ok')::boolean and jsonb_array_length(:'hasil'::jsonb -> 'galat') = 6
              and (select count(*) from sipintas.kp_kelompok where periode_id = :'per') = 0,
       'pratinjau: 6 galat (nama wajib, format NIM, kelompok, email, NIM dobel, NIM mirip/salah ketik); tidak menyimpan');

-- ---------- 4. Impor CSV valid → atur pembimbing → data KP diisi di sistem ----------
select sipintas.kp_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"23/521212/TK/57490","nama":"","link_laporan":"https://diabaikan","no_hp":"0812"},
  {"baris":3,"kelompok":"1","nim":"25/998101/TK/98101","nama":"Uji Satu","email":"uji.satu.kp@mail.ugm.ac.id"},
  {"baris":4,"kelompok":"1","nim":"25/998102/TK/98102","nama":"Uji Dua"},
  {"baris":5,"kelompok":"2","nim":"25/998103/TK/98103","nama":"Uji Tiga"},
  {"baris":6,"kelompok":"2","nim":"25/998104/TK/98104","nama":"Uji Empat"}
]$j$::jsonb, true) as hasil \gset
select pg_temp.cek((:'hasil'::jsonb ->> 'disimpan')::boolean
              and (select count(*) from sipintas.kp_kelompok where periode_id = :'per') = 2
              and (select count(*) from sipintas.kp_anggota where periode_id = :'per') = 5
              and (select count(*) from core.mahasiswa where nim like '25/9981%') = 4
              and (select count(*) from sipintas.kp_penilaian p join sipintas.kp_kelompok k on k.id = p.kelompok_id where k.periode_id = :'per') = 4
              and (select bool_and(pembimbing_id is null and instansi is null) from sipintas.kp_kelompok where periode_id = :'per'),
       'impor CSV 4 kolom: 2 kelompok, 5 anggota (4 baru), status komponen otomatis; kolom tak dikenal diabaikan');
select sipintas.kp_atur_pembimbing(:'per', (select jsonb_agg(jsonb_build_object('kelompok_id', k.id, 'pembimbing_id',
         (select orang_id from core.dosen where kode_dosen = case k.no when 1 then 'DYN' else 'BKC' end)))
       from sipintas.kp_kelompok k where k.periode_id = :'per')) as ap \gset
select pg_temp.cek((:'ap'::jsonb ->> 'diubah')::int = 2
              and (select string_agg(pembimbing_kode, ',' order by no) from sipintas.v_kp_kelompok where periode_id = :'per') = 'DYN,BKC',
       'admin mengatur pembimbing 2 kelompok sekaligus (kp_atur_pembimbing)');
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.harus_gagal(format($$select sipintas.kp_atur_pembimbing(%L, '[]'::jsonb)$$, :'per'), 'dosen biasa mengatur pembimbing');
select pg_temp.harus_gagal(format($$select sipintas.kp_hapus_kelompok(%L)$$, (select id from sipintas.kp_kelompok where periode_id = :'per' and no = 2)), 'dosen biasa menghapus kelompok');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_simpan_kelompok((select id from sipintas.kp_kelompok where periode_id = :'per' and no = 1),
       $j${"instansi":"Badan Informasi Geospasial","tanggal_mulai":"4 Januari 2027","tanggal_selesai":"2027-02-12","judul_usulan":"Topik A",
           "link_proposal":"https://drive.google.com/a","keterangan":{}}$j$) is not null as x \gset
select sipintas.kp_simpan_kelompok((select id from sipintas.kp_kelompok where periode_id = :'per' and no = 2),
       $j${"instansi":"PT X","tanggal_mulai":"01/02/2027","tanggal_selesai":"15 Maret 2027"}$j$) is not null as x \gset
select sipintas.kp_simpan_kelompok((select id from sipintas.kp_kelompok where periode_id = :'per' and no = 1),
       jsonb_build_object('keterangan', jsonb_build_object((select orang_id::text from core.mahasiswa where nim = '25/998102/TK/98102'), 'masuk belakangan'))) is not null as x \gset
select pg_temp.cek((select instansi = 'Badan Informasi Geospasial' and tanggal_mulai = '2027-01-04' and tanggal_selesai = '2027-02-12'
                          and link_proposal = 'https://drive.google.com/a' and durasi_hari = 40
                   from sipintas.v_kp_kelompok where periode_id = :'per' and no = 1)
              and (select tanggal_mulai = '2027-02-01' and tanggal_selesai = '2027-03-15' from sipintas.v_kp_kelompok where periode_id = :'per' and no = 2)
              and (select keterangan from sipintas.v_kp_anggota where nim = '25/998102/TK/98102') = 'masuk belakangan',
       'admin mengisi instansi, tanggal (3 format), tautan, keterangan anggota di sistem');
select k.id as kel1 from sipintas.kp_kelompok k where k.periode_id = :'per' and k.no = 1 \gset
select k.id as kel2 from sipintas.kp_kelompok k where k.periode_id = :'per' and k.no = 2 \gset
select p.id as pen_d from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id where p.kelompok_id = :'kel1' and k.kode = 'pembimbing' \gset
select p.id as pen_i from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id where p.kelompok_id = :'kel1' and k.kode = 'instansi' \gset

-- ---------- 5. Komponen tertutup → kartu tidak tampil ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select count(*) from sipintas.v_kp_kartu where periode_id = :'per') = 0, 'komponen tertutup: kartu DYN belum tampil');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_d'), 'kirim nilai saat komponen tertutup');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_atur_komponen(id, true) from sipintas.kp_komponen where periode_id = :'per';

-- ---------- 6. Dosen pembimbing: kartu, draf, final ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.cek((select count(*) from sipintas.v_kp_kartu where periode_id = :'per') = 1
              and (select jsonb_array_length(anggota) from sipintas.v_kp_kartu where periode_id = :'per') = 3
              and (select jsonb_array_length(penilaian) from sipintas.v_kp_kartu where periode_id = :'per') = 2
              and (select link_form_instansi from sipintas.v_kp_kartu where periode_id = :'per') = 'https://forms.gle/uji'
              and (select count(*) from sipintas.kp_kelompok where periode_id = :'per') = 1,
       'kartu DYN: 1 kelompok, 3 anggota, 2 komponen, tautan form; kelompok lain tak terlihat');
select sipintas.kp_kirim_nilai(:'pen_d', (select jsonb_build_object(a.mahasiswa_id, jsonb_build_object(b.id, 85))
          from sipintas.kp_anggota a, sipintas.kp_butir b where a.kelompok_id = :'kel1' and b.komponen_id =
          (select komponen_id from sipintas.kp_penilaian where id = :'pen_d') and b.no = 1 limit 1)) ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'draf', 'draf tersimpan (1 skor)');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb, true)$$, :'pen_d'), 'final dengan skor belum lengkap');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, jsonb_build_object((select mahasiswa_id from sipintas.kp_anggota where kelompok_id = %L limit 1),
       jsonb_build_object((select b.id from sipintas.kp_butir b join sipintas.kp_komponen k on k.id = b.komponen_id where k.periode_id = %L and k.kode = 'instansi' and b.no = 1), 80)))$$,
       :'pen_d', :'kel1', :'per'), 'butir komponen instansi di formulir dosen');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, pg_temp.skor_lengkap(%L, 30), false, null, '{}'::jsonb)$$, :'pen_d', :'pen_d'),
       'data pembimbing instansi di komponen dosen');
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 70), true, '2027-03-01') ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'final', 'dosen final: 6 butir × 3 anggota');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_d'), 'ubah nilai yang sudah final');
select pg_temp.harus_gagal($$insert into sipintas.kp_nilai select penilaian_id, mahasiswa_id, butir_id, 99 from sipintas.kp_nilai limit 1$$, 'insert langsung ke kp_nilai');

-- ---------- 7. Data kelompok oleh pembimbing ----------
select sipintas.kp_simpan_kelompok(:'kel1', $j${"judul_realisasi":"Realisasi A","tanggal_mulai":"5 Januari 2027","tanggal_selesai":"2027-02-20",
       "keterangan":{}}$j$) ->> 'durasi_hari' as dur \gset
select pg_temp.cek(:'dur' = '47' and (select judul_realisasi from sipintas.kp_kelompok where id = :'kel1') = 'Realisasi A',
       'pembimbing menyimpan judul realisasi & tanggal (durasi 47 hari)');
select pg_temp.harus_gagal(format($$select sipintas.kp_simpan_kelompok(%L, '{"catatan":"x"}')$$, :'kel1'), 'pembimbing mengubah catatan admin');
select pg_temp.harus_gagal(format($$select sipintas.kp_simpan_kelompok(%L, '{"pembimbing_id":null}')$$, :'kel1'), 'pembimbing mengganti pembimbing');
select pg_temp.harus_gagal(format($$select sipintas.kp_simpan_kelompok(%L, '{"tanggal_mulai":"2027-03-01"}')$$, :'kel1'), 'tanggal mulai > selesai');
update sipintas.kp_kelompok set instansi = 'Diubah DYN' where id = :'kel1';
select pg_temp.cek((select instansi from sipintas.kp_kelompok where id = :'kel1') = 'Badan Informasi Geospasial', 'update langsung tabel oleh dosen tidak berefek (RLS)');
select pg_temp.sebagai(pg_temp.email('BKC'));
select pg_temp.harus_gagal(format($$select sipintas.kp_simpan_kelompok(%L, '{"judul_realisasi":"x"}')$$, :'kel1'), 'dosen lain mengubah kelompok');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_i'), 'dosen lain mengisi nilai instansi');

-- ---------- 8. Respons Google Form: unggah CSV admin + webhook ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_impor_respon($j$[
  {"baris":2,"waktu":"12/15/2026 09:10:00","email":"mentor@big.go.id","nama":"Arya","nim":"23/521212/TK/57490","nama_penilai":"Mentor BIG","skor":["8","9","7","8","9","9","8","10"]},
  {"baris":3,"waktu":"15/12/2026 10:00","email":"mentor@big.go.id","nama":"Uji Satu","nim":"998101","nama_penilai":"Mentor BIG","skor":["9","9","9","9","9","9","9","9"]},
  {"baris":4,"waktu":"12/15/2026 11:00","email":"x@y.z","nama":"Tak Dikenal","nim":"24/000000/TK/00000","skor":["8","8","8","8","8","8","8","8"]},
  {"baris":5,"waktu":"kemarin","nim":"23/521212/TK/57490","skor":["8"]},
  {"baris":6,"waktu":"12/15/2026 11:00","nim":"23/521212/TK/57490","skor":["delapan"]}
]$j$::jsonb, false) as hasil \gset
select pg_temp.cek((:'hasil'::jsonb -> 'ringkasan' ->> 'baru')::int = 3 and (:'hasil'::jsonb -> 'ringkasan' ->> 'cocok')::int = 2
              and jsonb_array_length(:'hasil'::jsonb -> 'galat') = 2 and jsonb_array_length(:'hasil'::jsonb -> 'peringatan') = 1
              and (select count(*) from sipintas.kp_respon_instansi) = 2,
       'pratinjau respons: 3 baru (2 cocok, termasuk NIU saja), 2 galat (waktu, skor), 1 tidak cocok; tidak menyimpan');
select sipintas.kp_impor_respon($j$[
  {"baris":2,"waktu":"12/15/2026 09:10:00","email":"mentor@big.go.id","nama":"Arya","nim":"23/521212/TK/57490","nama_penilai":"Mentor BIG","skor":["8","9","7","8","9","9","8","10"],"saran":"Teruskan"},
  {"baris":3,"waktu":"15/12/2026 10:00","email":"mentor@big.go.id","nama":"Uji Satu","nim":"998101","nama_penilai":"Mentor BIG","s1":"9","s2":"9","s3":"9","s4":"9","s5":"9","s6":"9","s7":"9","s8":"9"},
  {"baris":4,"waktu":"12/15/2026 11:00","email":"x@y.z","nama":"Tak Dikenal","nim":"24/000000/TK/00000","skor":["8","8","8","8","8","8","8","8"]}
]$j$::jsonb, true) as hasil \gset
select sipintas.kp_impor_respon($j$[
  {"baris":2,"waktu":"12/15/2026 09:10:00","email":"mentor@big.go.id","nama":"Arya","nim":"23/521212/TK/57490","skor":["8","9","7","8","9","9","8","10"]}
]$j$::jsonb, true) -> 'ringkasan' ->> 'sudah_ada' as ada \gset
select pg_temp.cek((select count(*) from sipintas.kp_respon_instansi) = 5 and :'ada' = '1'
              and (select dikirim_at = '2026-12-15 10:00+07' from sipintas.kp_respon_instansi where nama_mahasiswa = 'Uji Satu'),
       'respons tersimpan (5 total), unggahan ulang terdeteksi sudah ada, waktu D/M/Y dikenali (WIB)');
select id as resp_x from sipintas.kp_respon_instansi where nama_mahasiswa = 'Tak Dikenal' \gset
select sipintas.kp_tautkan_respon(:'resp_x', '25/998102/TK/98102');
select pg_temp.cek((select mahasiswa_id from sipintas.kp_respon_instansi where id = :'resp_x')
                   = (select orang_id from core.mahasiswa where nim = '25/998102/TK/98102'),
       'admin menautkan respons NIM salah ke mahasiswa yang benar');

-- webhook: token
select pg_temp.cek((sipintas.kp_status_token_gform() ->> 'ada')::boolean = false, 'belum ada token webhook');
select sipintas.kp_buat_token_gform() as token \gset
select pg_temp.cek(:'token' like 'kp\_%' and length(:'token') > 60 and (sipintas.kp_status_token_gform() ->> 'ada')::boolean,
       'admin membuat token webhook (disimpan sebagai hash)');
reset role;
set role anon;
select pg_temp.harus_gagal($$select gerbang.kp_respon_instansi('salah', '{"nim":"25/998103/TK/98103","skor":[9,9,9,9,9,9,9,9]}')$$, 'webhook dengan token salah');
select gerbang.kp_respon_instansi(:'token', '{"waktu":"2026-12-16T08:00:00+07:00","email":"pt.x@contoh.co.id","nim":"25/998103/TK/98103","nama":"Uji Tiga","nama_penilai":"Mentor PT X","skor":[7,8,8,8,8,8,8,8]}') ->> 'status' as wh \gset
select pg_temp.cek(:'wh' = 'baru', 'webhook (anon + token) menyimpan respons baru');
select pg_temp.harus_gagal($$select count(*) from sipintas.kp_respon_instansi$$, 'anon membaca kp_respon_instansi');
select pg_temp.harus_gagal($$select sipintas.kp_impor_respon('[]', true)$$, 'anon memanggil RPC sipintas');
select pg_temp.harus_gagal($$select private.kp_simpan_respon('{}', 'webhook', true)$$, 'anon memanggil fungsi private');
reset role;
set role authenticated;

-- ---------- 9. Muat respons → nilai instansi ----------
select pg_temp.sebagai(pg_temp.email('DYN'));
select sipintas.kp_respon_kelompok(:'kel1') as rk \gset
select pg_temp.cek(jsonb_array_length(:'rk'::jsonb) = 3
              and (select (x -> 'respon' -> 0 -> 'skor' ->> (select b.id::text from sipintas.kp_butir b where b.komponen_id =
                     (select komponen_id from sipintas.kp_penilaian where id = :'pen_i') and b.no = 8))::numeric
                   from jsonb_array_elements(:'rk'::jsonb) x where x ->> 'nim' = '23/521212/TK/57490') = 100
              and (select jsonb_array_length(x -> 'respon') from jsonb_array_elements(:'rk'::jsonb) x where x ->> 'nim' = '23/521212/TK/57490') = 2,
       'respons kelompok: 3 anggota, skor form 10 → 100, Arya punya 2 respons (Sheet1 + baru)');
select (select jsonb_object_agg(x ->> 'mahasiswa_id', x -> 'respon' -> 0 -> 'skor') from jsonb_array_elements(:'rk'::jsonb) x
        where jsonb_array_length(x -> 'respon') > 0) as skor_form \gset
select sipintas.kp_kirim_nilai(:'pen_i', :'skor_form'::jsonb, false) ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'draf', 'skor dari form dimuat sebagai draf (3 anggota)');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb, true)$$, :'pen_i'), 'final instansi tanpa nama pembimbing instansi');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb, false, null,
       jsonb_build_object((select mahasiswa_id from sipintas.kp_anggota where kelompok_id = %L and mahasiswa_id <> (select mahasiswa_id from sipintas.kp_respon_instansi where id = %L) order by urutan limit 1), jsonb_build_object('respon_id', %L)))$$,
       :'pen_i', :'kel1', :'resp_x', :'resp_x'), 'respon_id milik mahasiswa lain');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb, false, null,
       jsonb_build_object((select mahasiswa_id from sipintas.kp_anggota where kelompok_id = %L limit 1), jsonb_build_object('link_bukti', 'drive/x')))$$,
       :'pen_i', :'kel1'), 'tautan bukti bukan http(s)');
select sipintas.kp_kirim_nilai(:'pen_i', '{}'::jsonb, true, '2027-03-02', pg_temp.nama_instansi(:'pen_i', 'Mentor BIG')) ->> 'status' as st \gset
select pg_temp.cek(:'st' = 'final' and (select count(*) from sipintas.kp_penilai_instansi where penilaian_id = :'pen_i' and nama = 'Mentor BIG') = 3,
       'nilai instansi final dengan nama & bukti pembimbing instansi per mahasiswa');

-- ---------- 10. Rekap 60/40 ----------
-- Arya: dosen rerata(71..76)=73,5; instansi (80,90,70,80,90,90,80,100) rerata 85 → 0,6·73,5 + 0,4·85 = 78,10 → A-
-- Uji Satu: instansi 90 → 0,6·73,5 + 0,4·90 = 80,10 → A
select pg_temp.cek((select nilai_akhir = 78.10 and huruf = 'A-' and semua_final from sipintas.v_kp_rekap where nim = '23/521212/TK/57490' and periode_id = :'per')
              and (select nilai_akhir = 80.10 and huruf = 'A' from sipintas.v_kp_rekap where nim = '25/998101/TK/98101'),
       'rekap: 0,6×73,5 + 0,4×85 = 78,10 (A-); 0,6×73,5 + 0,4×90 = 80,10 (A)');
select pg_temp.cek((select count(*) from sipintas.v_kp_pi where kelompok_id = :'kel1') = 3 * 14, 'v_kp_pi: 14 CPMK × 3 anggota');
select pg_temp.cek((select count(*) from sipintas.kp_rekap(:'per')) = 0, 'kp_rekap: dosen biasa tidak mendapat baris');

-- ---------- 11. Admin: buka kunci (alasan wajib), input atas nama, ganti pembimbing ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal($$update sipintas.kp_kelompok set pembimbing_id = (select orang_id from core.dosen where kode_dosen = 'HST') where no = 1 and periode_id = (select id from sipintas.kp_periode where kode = '2027/2028')$$,
       'ganti pembimbing saat nilai sudah final');
select pg_temp.harus_gagal(format($$select sipintas.kp_buka_kunci(%L, '')$$, :'pen_d'), 'buka kunci tanpa alasan');
select sipintas.kp_buka_kunci(:'pen_d', 'koreksi butir 2');
select sipintas.kp_kirim_nilai(:'pen_d', pg_temp.skor_lengkap(:'pen_d', 70), true) ->> 'sumber' as src \gset
select pg_temp.cek(:'src' = 'admin' and (select catatan like '%koreksi butir 2%' from sipintas.kp_penilaian where id = :'pen_d'),
       'admin membuka kunci (alasan tercatat) lalu input atas nama pembimbing (sumber=admin)');

-- ---------- 12. Anggota bernilai: tidak bisa dihapus/dipindah; mundur ----------
select pg_temp.harus_gagal(format($$delete from sipintas.kp_anggota where kelompok_id = %L and mahasiswa_id = (select orang_id from core.mahasiswa where nim = '25/998101/TK/98101')$$, :'kel1'),
       'hapus anggota yang sudah punya nilai');
select sipintas.kp_impor_kelompok(:'per', $j$[{"baris":2,"kelompok":"2","nim":"25/998101/TK/98101"}]$j$::jsonb, false) as hasil \gset
select pg_temp.cek(not (:'hasil'::jsonb ->> 'ok')::boolean, 'anggota yang sudah bernilai tidak bisa dipindah kelompok');
select sipintas.kp_impor_kelompok(:'per', $j$[
  {"baris":2,"kelompok":"1","nim":"23/521212/TK/57490"},{"baris":3,"kelompok":"1","nim":"25/998101/TK/98101"},
  {"baris":4,"kelompok":"2","nim":"25/998103/TK/98103"}]$j$::jsonb, true, true) -> 'ringkasan' as rk \gset
select pg_temp.cek((:'rk'::jsonb ->> 'mundur')::int = 1 and (:'rk'::jsonb ->> 'dikeluarkan')::int = 1
              and (select status from sipintas.v_kp_anggota where nim = '25/998102/TK/98102') = 'mundur'
              and not exists (select 1 from sipintas.kp_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id where m.nim = '25/998104/TK/98104')
              and (select nilai_akhir is null from sipintas.v_kp_rekap where nim = '25/998102/TK/98102'),
       'mode ganti: anggota bernilai → mundur (tanpa nilai akhir), anggota tanpa nilai → dikeluarkan');

-- ---------- 13. Pemantau ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.kp_rekap(:'per')) = 4
              and (select nilai_akhir = 78.10 and huruf = 'A-' and pembimbing_kode = 'DYN' and instansi = 'Badan Informasi Geospasial'
                   from sipintas.kp_rekap(:'per') where nim = '23/521212/TK/57490')
              and (select count(*) from sipintas.kp_rekap((select id from sipintas.kp_periode where kode = '2025/2026'))) = 128
              and (select count(nilai_akhir) from sipintas.kp_rekap((select id from sipintas.kp_periode where kode = '2025/2026'))) = 95,
       'kp_rekap (pemantau) = v_kp_rekap: 2027/2028 4 baris, 2025/2026 128 baris / 95 bernilai');
select pg_temp.cek((select count(*) from sipintas.v_kp_rekap where periode_id = :'per') = 4
              and (select count(*) from sipintas.kp_respon_instansi) = 6
              and (select count(*) from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id where p.kelompok_id = :'kel1') = 42,
       'pemantau KP melihat semua rekap, respons & skor');
select pg_temp.harus_gagal(format($$select sipintas.kp_buka_kunci(%L, 'x')$$, :'pen_d'), 'pemantau membuka kunci');
select pg_temp.harus_gagal($$select sipintas.kp_buat_token_gform()$$, 'pemantau membuat token webhook');
select pg_temp.harus_gagal(format($$select sipintas.kp_impor_kelompok(%L, '[{"kelompok":"1","nim":"23/521212/TK/57490"}]', true)$$, :'per'), 'pemantau mengimpor kelompok');
delete from sipintas.kp_respon_instansi;
select pg_temp.cek((select count(*) from sipintas.kp_respon_instansi) = 6, 'pemantau tidak bisa menghapus respons');

-- ---------- 14. Admin modul lain, mahasiswa, dosen biasa ----------
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.kp_kelompok) = 0 and (select count(*) from sipintas.v_kp_rekap) = 0
              and (select count(*) from sipintas.kp_respon_instansi) = 0,
       'admin skripsi tidak melihat KP');
select pg_temp.harus_gagal(format($$select sipintas.kp_kunci_periode(%L, true)$$, :'per'), 'admin skripsi mengunci periode KP');
select pg_temp.sebagai('uji.satu.kp@mail.ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.kp_kelompok) = 0 and (select count(*) from sipintas.kp_nilai) = 0
              and (select count(*) from sipintas.v_kp_rekap) = 0 and (select count(*) from sipintas.kp_respon_instansi) = 0,
       'mahasiswa peserta KP tidak melihat kelompok/nilai/respons');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_d'), 'mahasiswa mengirim nilai');
select pg_temp.harus_gagal(format($$select sipintas.kp_respon_kelompok(%L)$$, :'kel1'), 'mahasiswa membaca respons kelompok');

-- ---------- 15. Kunci periode ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_buka_kunci(:'pen_d', 'uji kunci periode');
select sipintas.kp_kunci_periode(:'per', true, 'selesai');
select pg_temp.harus_gagal(format($$select sipintas.kp_kirim_nilai(%L, '{}'::jsonb)$$, :'pen_d'), 'kirim nilai pada periode terkunci');
select pg_temp.harus_gagal(format($$select sipintas.kp_simpan_kelompok(%L, '{"judul_realisasi":"x"}')$$, :'kel1'), 'ubah kelompok pada periode terkunci');
select pg_temp.harus_gagal(format($$select sipintas.kp_impor_kelompok(%L, '[{"kelompok":"1","nim":"23/521212/TK/57490"}]', false)$$, :'per'), 'impor pada periode terkunci');
select pg_temp.harus_gagal(format($$select sipintas.kp_kunci_periode(%L, false)$$, :'per'), 'buka periode tanpa alasan');
select sipintas.kp_kunci_periode(:'per', false, 'uji');
select pg_temp.cek(not (select dikunci from sipintas.kp_periode where id = :'per'), 'periode dibuka kembali dengan alasan');

-- ---------- 15a. Kelola anggota tanpa unggah ulang (kp_kelola_anggota) ----------
-- keadaan awal: kel. 1 = 23/521212 & 998101 (bernilai), 998102 (mundur, bernilai); kel. 2 = 998103
select pg_temp.sebagai(pg_temp.email('DYN'));
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tambah', '{"nim":"25/998105/TK/98105","nama":"X"}')$$, :'kel2'), 'dosen biasa mengelola anggota');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_kelola_anggota(:'kel2', 'tambah', '{"nim":" 25/998105/tk/98105 ","nama":"Uji  Lima","email":"uji.lima.kp@mail.ugm.ac.id"}') as ka \gset
select pg_temp.cek((:'ka'::jsonb ->> 'pesan') like 'Mahasiswa baru 25/998105/TK/98105%'
              and (select count(*) from sipintas.kp_anggota where kelompok_id = :'kel2') = 2
              and (select data_kp and not ada_nilai and nama = 'Uji Lima' from sipintas.v_kp_anggota where nim = '25/998105/TK/98105'),
       'tambah mahasiswa baru (NIM dinormalkan, ditandai data KP)');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tambah', '{"nim":"25-998106","nama":"X"}')$$, :'kel2'), 'tambah: format NIM salah');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tambah', '{"nim":"25/998106/TK/98106"}')$$, :'kel2'), 'tambah: NIM baru tanpa nama');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tambah', '{"nim":"22/503360/TK/55010","nama":"Firsty"}')$$, :'kel2'), 'tambah: NIM mirip (salah ketik)');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tambah', '{"nim":"25/998103/TK/98103"}')$$, :'kel2'), 'tambah: sudah anggota kelompok ini');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tambah', '{"nim":"25/998101/TK/98101"}')$$, :'kel2'), 'tambah: anggota bernilai di kelompok lain');
select orang_id as m5 from core.mahasiswa where nim = '25/998105/TK/98105' \gset
select orang_id as m3 from core.mahasiswa where nim = '25/998103/TK/98103' \gset
select orang_id as m1 from core.mahasiswa where nim = '25/998101/TK/98101' \gset
select orang_id as m0 from core.mahasiswa where nim = '23/521212/TK/57490' \gset
select sipintas.kp_kelola_anggota(:'kel2', 'ubah', jsonb_build_object('mahasiswa_id', :'m5', 'nama', 'Uji Lima Baru', 'email', '', 'status', 'mundur', 'keterangan', 'cuti'));
select pg_temp.cek((select nama = 'Uji Lima Baru' and email is null and status = 'mundur' and keterangan = 'cuti' from sipintas.v_kp_anggota where mahasiswa_id = :'m5'),
       'ubah nama/email (data KP), status mundur, keterangan');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'ubah', jsonb_build_object('mahasiswa_id', %L, 'nama', 'Ganti'))$$, :'kel1', :'m0'),
       'ubah nama mahasiswa dari data induk MyDTGD');
-- pindah ke kelompok baru (dibuat otomatis, penilaian ikut dibuat), status & keterangan ikut
select sipintas.kp_kelola_anggota(:'kel2', 'pindah', jsonb_build_object('mahasiswa_id', :'m5', 'kelompok', '7')) as ka \gset
select id as kel7 from sipintas.kp_kelompok where periode_id = :'per' and no = 7 \gset
select pg_temp.cek((:'ka'::jsonb -> 'peringatan') @? '$[*].pesan ? (@ like_regex "Kelompok 7 belum ada")'
              and (select count(*) from sipintas.kp_penilaian where kelompok_id = :'kel7') = 2
              and (select kelompok_no = 7 and status = 'mundur' and keterangan = 'cuti' from sipintas.v_kp_anggota where mahasiswa_id = :'m5'),
       'pindah ke kelompok 7 (belum ada → dibuat), status & keterangan ikut');
-- tukar: data pembimbing instansi ikut berpindah
reset role;
insert into sipintas.kp_penilai_instansi (penilaian_id, mahasiswa_id, nama)
select p.id, :'m3', 'Mentor Uji' from sipintas.kp_penilaian p join sipintas.kp_komponen k on k.id = p.komponen_id where p.kelompok_id = :'kel2' and k.kode = 'instansi';
set role authenticated;
select sipintas.kp_kelola_anggota(:'kel2', 'tukar', jsonb_build_object('mahasiswa_id', :'m3', 'dengan', :'m5')) as ka \gset
select pg_temp.cek((select kelompok_no from sipintas.v_kp_anggota where mahasiswa_id = :'m3') = 7
              and (select kelompok_no from sipintas.v_kp_anggota where mahasiswa_id = :'m5') = 2
              and (select p.kelompok_id from sipintas.kp_penilai_instansi pi join sipintas.kp_penilaian p on p.id = pi.penilaian_id
                   where pi.mahasiswa_id = :'m3') = :'kel7',
       'tukar 998103 (kel. 2) ⇄ 998105 (kel. 7); data pembimbing instansi ikut');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tukar', jsonb_build_object('mahasiswa_id', %L, 'dengan', %L))$$, :'kel2', :'m5', :'m1'),
       'tukar dengan anggota yang sudah bernilai');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'pindah', jsonb_build_object('mahasiswa_id', %L, 'kelompok', '2'))$$, :'kel1', :'m1'),
       'pindah anggota yang sudah bernilai');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'keluarkan', jsonb_build_object('mahasiswa_id', %L))$$, :'kel1', :'m1'),
       'keluarkan anggota yang sudah bernilai');
-- masuk ke kelompok yang nilainya sudah final → peringatan buka kunci
select sipintas.kp_kelola_anggota(:'kel2', 'ubah', jsonb_build_object('mahasiswa_id', :'m5', 'status', 'aktif'));
select sipintas.kp_kelola_anggota(:'kel2', 'pindah', jsonb_build_object('mahasiswa_id', :'m5', 'kelompok', '1')) as ka \gset
select pg_temp.cek((:'ka'::jsonb -> 'peringatan') @? '$[*].pesan ? (@ like_regex "sudah final")'
              and (select lengkap from sipintas.kp_rekap(:'per') where mahasiswa_id = :'m5') is not true,
       'pindah ke kelompok bernilai final → peringatan buka kunci; anggota baru belum lengkap');
select sipintas.kp_kelola_anggota(:'kel1', 'keluarkan', jsonb_build_object('mahasiswa_id', :'m5'));
select pg_temp.cek(not exists (select 1 from sipintas.kp_anggota where mahasiswa_id = :'m5')
              and exists (select 1 from core.mahasiswa where orang_id = :'m5'),
       'keluarkan anggota tanpa nilai (data mahasiswa tetap ada)');
-- kembalikan: 998103 ke kel. 2, hapus kel. 7
select sipintas.kp_kelola_anggota(:'kel7', 'pindah', jsonb_build_object('mahasiswa_id', :'m3', 'kelompok', '2'));
select sipintas.kp_hapus_kelompok(:'kel7');
select pg_temp.cek((select string_agg(nim, ',') from sipintas.v_kp_anggota where kelompok_id = :'kel2') = '25/998103/TK/98103'
              and (select p.kelompok_id from sipintas.kp_penilai_instansi pi join sipintas.kp_penilaian p on p.id = pi.penilaian_id
                   where pi.mahasiswa_id = :'m3') = :'kel2'
              and (select count(*) from core.audit_log where tabel = 'kp_anggota' and waktu > now() - interval '1 hour') > 0,
       'anggota kembali ke kel. 2 (dengan data pembimbing instansinya); perubahan tercatat di audit');
select sipintas.kp_kunci_periode(:'per', true, 'uji kelola');
select pg_temp.harus_gagal(format($$select sipintas.kp_kelola_anggota(%L, 'tambah', '{"nim":"25/998105/TK/98105"}')$$, :'kel2'), 'kelola anggota saat periode dikunci');
select sipintas.kp_kunci_periode(:'per', false, 'uji kelola');

-- ---------- 15c. Impor format pendaftaran Google Form + atribut opsional (periode tersendiri) ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_buat_periode('2028/2029', 'KP 2028/2029 (uji pendaftaran)', null, null, null, null, null) as per2 \gset
-- baris form 2: 3 mahasiswa (1 baru), atribut lengkap; baris form 3: 1 mahasiswa, pembimbing tak dikenal & tanggal salah
select sipintas.kp_impor_kelompok(:'per2', $j$[
  {"baris":2,"grup":"2","nim":"25/998201/TK/98201","nama":"Daftar Satu","email":"daftar.satu@mail.ugm.ac.id",
   "instansi":"PT Pertamina Hulu Rokan","alamat_instansi":"Rumbai, Pekanbaru","kontak_instansi":"M Dariz (+62 823-0000-0000)",
   "judul_usulan":"Proses Pengadaan Tanah pada Land Operation","pembimbing":"Prof. Ir. Nurrohmat Widjajanti, M.T., Ph.D., IPU., ASEAN Eng., APEC-ER",
   "tanggal_mulai":"5 Oktober 2026","tanggal_selesai":"4 Desember 2026"},
  {"baris":2,"grup":"2","nim":"25/998202/TK/98202","nama":"Daftar Dua"},
  {"baris":2,"grup":"2","nim":"25/998101/TK/98101","nama":"Uji Satu"},
  {"baris":3,"grup":"3","nim":"25/998203/TK/98203","nama":"Daftar Tiga","pembimbing":"Bapak Entah Siapa","tanggal_mulai":"awal Oktober"},
  {"baris":4,"grup":"4","nim":"","nama":"Tanpa NIM"}
]$j$::jsonb, false) as h \gset
select pg_temp.cek(not (:'h'::jsonb ->> 'ok')::boolean and jsonb_array_length(:'h'::jsonb -> 'galat') = 1
              and :'h'::jsonb -> 'galat' -> 0 ->> 'pesan' like 'NIM kosong untuk "Tanpa NIM"%',
       'format pendaftaran: anggota tanpa NIM = galat');
select sipintas.kp_impor_kelompok(:'per2', $j$[
  {"baris":2,"grup":"2","nim":"25/998201/TK/98201","nama":"Daftar Satu","email":"daftar.satu@mail.ugm.ac.id",
   "instansi":"PT Pertamina Hulu Rokan","alamat_instansi":"Rumbai, Pekanbaru","kontak_instansi":"M Dariz (+62 823-0000-0000)",
   "judul_usulan":"Proses Pengadaan Tanah pada Land Operation","pembimbing":"Prof. Ir. Nurrohmat Widjajanti, M.T., Ph.D., IPU., ASEAN Eng., APEC-ER",
   "tanggal_mulai":"5 Oktober 2026","tanggal_selesai":"4 Desember 2026"},
  {"baris":2,"grup":"2","nim":"25/998202/TK/98202","nama":"Daftar Dua"},
  {"baris":2,"grup":"2","nim":"25/998101/TK/98101","nama":"Uji Satu"},
  {"baris":3,"grup":"3","nim":"25/998203/TK/98203","nama":"Daftar Tiga","pembimbing":"Bapak Entah Siapa","tanggal_mulai":"awal Oktober"}
]$j$::jsonb, false) as h \gset
select pg_temp.cek((:'h'::jsonb ->> 'ok')::boolean and (:'h'::jsonb -> 'ringkasan' ->> 'kelompok')::int = 2
              and (:'h'::jsonb -> 'ringkasan' ->> 'pembimbing')::int = 1 and (:'h'::jsonb -> 'ringkasan' ->> 'data_kp')::int = 1
              and :'h'::jsonb -> 'kelompok' -> 0 ->> 'no' = '1' and :'h'::jsonb -> 'kelompok' -> 1 ->> 'no' = '2'
              and (:'h'::jsonb -> 'kelompok' -> 0 ->> 'pembimbing') like 'NRW · %'
              and (:'h'::jsonb -> 'kelompok' -> 1 ->> 'pembimbing') = '⚠ Bapak Entah Siapa'
              and (:'h'::jsonb -> 'peringatan') @? '$[*].pesan ? (@ like_regex "tidak dikenali; atur di tab")'
              and (:'h'::jsonb -> 'peringatan') @? '$[*].pesan ? (@ like_regex "Tanggal mulai \"awal Oktober\" tidak dikenali")',
       'pratinjau pendaftaran: nomor otomatis 1 & 2, pembimbing dari nama bergelar (NRW), yang tak dikenal/tanggal salah = catatan');
select sipintas.kp_impor_kelompok(:'per2', $j$[
  {"baris":2,"grup":"2","nim":"25/998201/TK/98201","nama":"Daftar Satu","email":"daftar.satu@mail.ugm.ac.id",
   "instansi":"PT Pertamina Hulu Rokan","alamat_instansi":"Rumbai, Pekanbaru","kontak_instansi":"M Dariz (+62 823-0000-0000)",
   "judul_usulan":"Proses Pengadaan Tanah pada Land Operation","pembimbing":"Prof. Ir. Nurrohmat Widjajanti, M.T., Ph.D., IPU., ASEAN Eng., APEC-ER",
   "tanggal_mulai":"5 Oktober 2026","tanggal_selesai":"4 Desember 2026"},
  {"baris":2,"grup":"2","nim":"25/998202/TK/98202","nama":"Daftar Dua"},
  {"baris":2,"grup":"2","nim":"25/998101/TK/98101","nama":"Uji Satu"},
  {"baris":3,"grup":"3","nim":"25/998203/TK/98203","nama":"Daftar Tiga","pembimbing":"Bapak Entah Siapa","tanggal_mulai":"awal Oktober"}
]$j$::jsonb, true) as h \gset
select pg_temp.cek((:'h'::jsonb ->> 'disimpan')::boolean
              and (select instansi = 'PT Pertamina Hulu Rokan' and kontak_instansi = 'M Dariz (+62 823-0000-0000)' and alamat_instansi = 'Rumbai, Pekanbaru'
                          and judul_usulan like 'Proses Pengadaan%' and pembimbing_kode = 'NRW' and tanggal_mulai = '2026-10-05'
                          and tanggal_selesai = '2026-12-04' and jumlah_anggota = 3
                   from sipintas.v_kp_kelompok where periode_id = :'per2' and no = 1)
              and (select pembimbing_id is null and tanggal_mulai is null and jumlah_anggota = 1
                   from sipintas.v_kp_kelompok where periode_id = :'per2' and no = 2)
              and (select count(*) from sipintas.kp_penilaian p join sipintas.kp_kelompok k on k.id = p.kelompok_id where k.periode_id = :'per2') = 4,
       'simpan: kel. 1 lengkap (instansi, alamat, kontak, judul, NRW, 5 Okt–4 Des), kel. 2 tanpa pembimbing; penilaian dibuat');
-- unggah ulang: tidak menggandakan; atribut kosong tidak menimpa; anggota baru di baris lama ikut kelompoknya; baris baru = kel. 3
select sipintas.kp_impor_kelompok(:'per2', $j$[
  {"baris":2,"grup":"2","nim":"25/998202/TK/98202","nama":"Daftar Dua","instansi":""},
  {"baris":2,"grup":"2","nim":"25/998204/TK/98204","nama":"Daftar Empat"},
  {"baris":3,"grup":"3","nim":"25/998203/TK/98203","nama":"Daftar Tiga","pembimbing":"hst","kontak_instansi":"Bu Rina 0274-000000"},
  {"baris":5,"grup":"5","nim":"25/998205/TK/98205","nama":"Daftar Lima"}
]$j$::jsonb, true) as h \gset
select pg_temp.cek((select count(*) from sipintas.kp_kelompok where periode_id = :'per2') = 3
              and (select instansi from sipintas.v_kp_kelompok where periode_id = :'per2' and no = 1) = 'PT Pertamina Hulu Rokan'
              and (select string_agg(nim, ',' order by urutan) from sipintas.v_kp_anggota where periode_id = :'per2' and kelompok_no = 1)
                  = '25/998201/TK/98201,25/998202/TK/98202,25/998101/TK/98101,25/998204/TK/98204'
              and (select pembimbing_kode = 'HST' and kontak_instansi = 'Bu Rina 0274-000000' from sipintas.v_kp_kelompok where periode_id = :'per2' and no = 2)
              and (select string_agg(nim, ',') from sipintas.v_kp_anggota where periode_id = :'per2' and kelompok_no = 3) = '25/998205/TK/98205',
       'unggah ulang: kelompok dipakai lagi (tidak ganda), data lama tidak tertimpa, baris baru → kel. 3');
-- format daftar kelompok (bernomor) dengan kolom opsional; kode pembimbing salah → catatan, bukan galat
select sipintas.kp_impor_kelompok(:'per2', $j$[
  {"baris":2,"kelompok":"7","nim":"25/998206/TK/98206","nama":"Daftar Enam","pembimbing":"XYZ","tanggal_mulai":"2026-11-01","tanggal_selesai":"2026-10-01"}
]$j$::jsonb, true) as h \gset
select pg_temp.cek((:'h'::jsonb ->> 'disimpan')::boolean
              and (select pembimbing_id is null and tanggal_mulai is null and tanggal_selesai is null from sipintas.v_kp_kelompok where periode_id = :'per2' and no = 7)
              and (:'h'::jsonb -> 'peringatan') @? '$[*].pesan ? (@ like_regex "tanggal selesai sebelum tanggal mulai")',
       'format bernomor + opsional: kode pembimbing salah & tanggal terbalik dilewati dengan catatan');
select sipintas.kp_simpan_kelompok((select id from sipintas.kp_kelompok where periode_id = :'per2' and no = 7), '{"kontak_instansi":"Pak Budi 0811"}') is not null as x \gset
select pg_temp.cek((select kontak_instansi from sipintas.v_kp_kelompok where periode_id = :'per2' and no = 7) = 'Pak Budi 0811',
       'kp_simpan_kelompok menyimpan kontak instansi');
select sipintas.kp_hapus_periode(:'per2', '2028/2029') is not null as x \gset

-- ---------- 15b. Hapus kelompok & periode ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');
select pg_temp.harus_gagal(format($$select sipintas.kp_hapus_kelompok(%L)$$, :'kel2'), 'pemantau menghapus kelompok');
select pg_temp.harus_gagal(format($$select sipintas.kp_hapus_periode(%L, '2027/2028')$$, :'per'), 'pemantau menghapus periode');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kp_hapus_kelompok(:'kel2') ->> 'anggota' as hk \gset
select pg_temp.cek(:'hk' = '1' and not exists (select 1 from sipintas.kp_kelompok where id = :'kel2')
              and exists (select 1 from core.mahasiswa where nim = '25/998103/TK/98103'),
       'admin menghapus kelompok tanpa nilai (mahasiswa tetap ada)');
select pg_temp.harus_gagal(format($$select sipintas.kp_hapus_kelompok(%L)$$, :'kel1'), 'hapus kelompok bernilai tanpa konfirmasi HAPUS');
select sipintas.kp_atur_pembimbing(:'per', jsonb_build_array(jsonb_build_object('kelompok_id', :'kel1', 'pembimbing_id',
       (select orang_id from core.dosen where kode_dosen = 'BKC')))) as ap2 \gset
select pg_temp.cek((:'ap2'::jsonb ->> 'diubah')::int = 0 and jsonb_array_length(:'ap2'::jsonb -> 'galat') = 1
              and (select pembimbing_kode from sipintas.v_kp_kelompok where id = :'kel1') = 'DYN',
       'pembimbing kelompok yang nilainya sudah final tidak bisa diganti (dicatat sebagai galat)');
select pg_temp.harus_gagal(format($$select sipintas.kp_hapus_periode(%L, 'salah')$$, :'per'), 'hapus periode dengan kode konfirmasi salah');
select sipintas.kp_kunci_periode(:'per', true, 'uji hapus');
select pg_temp.harus_gagal(format($$select sipintas.kp_hapus_periode(%L, '2027/2028')$$, :'per'), 'hapus periode yang dikunci');
select sipintas.kp_kunci_periode(:'per', false, 'uji hapus');
select sipintas.kp_hapus_periode(:'per', '2027/2028') as hp \gset
select pg_temp.cek((:'hp'::jsonb ->> 'kelompok')::int = 1 and (:'hp'::jsonb ->> 'skor')::int = 42
              and not exists (select 1 from sipintas.kp_periode where id = :'per')
              and not exists (select 1 from sipintas.kp_komponen where periode_id = :'per')
              and (select count(*) from sipintas.kp_respon_instansi) = 6
              and (select count(*) from sipintas.kp_rekap((select id from sipintas.kp_periode where kode = '2025/2026'))) = 128,
       'admin menghapus periode 2027/2028 (1 kelompok, 42 skor, komponen & rubrik); respons form & periode lain utuh');

-- ---------- 16. Rubrik hanya superadmin; audit ----------
update sipintas.kp_butir set bobot = 2 where komponen_id in (select k.id from sipintas.kp_komponen k join sipintas.kp_periode p on p.id = k.periode_id where p.kode = '2025/2026') and no = 1;
select pg_temp.cek((select bool_and(bobot = 1) from sipintas.kp_butir where komponen_id in (select k.id from sipintas.kp_komponen k join sipintas.kp_periode p on p.id = k.periode_id where p.kode = '2025/2026')),
       'admin KP tidak bisa mengubah rubrik (superadmin saja)');
reset role;
select pg_temp.cek((select count(*) from core.audit_log where tabel = 'kp_penilaian' and aktor_email = 'sigitm@ugm.ac.id') > 0
              and (select count(*) from core.audit_log where tabel = 'kp_nilai' and aktor_email = pg_temp.email('DYN')) > 0
              and (select count(*) from core.audit_log where tabel = 'kp_respon_instansi') > 0
              and (select count(*) from core.audit_log where tabel = 'kp_periode' and aksi = 'DELETE') = 2,
       'semua perubahan (termasuk hapus periode) tercatat di core.audit_log');
\echo 'SEMUA UJI KP LULUS'
