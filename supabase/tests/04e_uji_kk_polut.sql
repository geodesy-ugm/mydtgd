-- =====================================================================
-- Uji tim polut (tim poligon utama) KK: migrasi 20261228002000_kk_tim_polut.sql dan 20261228003000_kk_polut_satu_penilai.sql
-- (satu penilai untuk seluruh tim polut di Shift 1; di Studio opsional dan nilainya dirata-rata dengan dosen kelompok).
-- Dijalankan oleh tests/uji_kk_db.sh, atau langsung di DB "t" lengkap yang bersih (db_semua.sh):
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/04e_uji_kk_polut.sql
-- Data uji (nama dan NIM fiktif) dibuat di dalam transaksi lalu di-rollback.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, true) $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
create or replace function pg_temp.harus_gagal(sql text, kode text, pesan text, memuat text default null) returns void language plpgsql as $$
begin
  begin execute sql;
  exception when others then
    if sqlstate <> kode then raise exception 'GAGAL: % ditolak dengan % (%), seharusnya %', pesan, sqlstate, sqlerrm, kode; end if;
    if memuat is not null and sqlerrm not ilike '%' || memuat || '%' then raise exception 'GAGAL: % - pesannya "%", seharusnya memuat "%"', pesan, sqlerrm, memuat; end if;
    raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return;
  end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;

-- ---------- persiapan: periode, dosen tanpa peran khusus, baris CSV ----------
select private.kk_hari_ini() as h \gset
create temp table ds as select row_number() over (order by o.email) as n, o.id, o.email, coalesce(d.nama_gelar, o.nama) as nama, d.kode_dosen
  from core.dosen d join core.orang o on o.id = d.orang_id
 where d.status in ('Aktif', '') and o.aktif and not exists (select 1 from core.akses a where a.orang_id = d.orang_id) order by o.email limit 6;
select max(email) filter (where n = 1) as d1, max(email) filter (where n = 2) as d2, max(email) filter (where n = 3) as dp,
       max(email) filter (where n = 4) as ds2, max(email) filter (where n = 5) as dp2, max(email) filter (where n = 6) as dst, max(nama) filter (where n = 3) as nama_dp,
       max(nama) filter (where n = 5) as nama_dp2, max(kode_dosen) filter (where n = 1) as kd1 from ds \gset
select o.email as superadmin from core.akses a join core.orang o on o.id = a.orang_id where a.level = 'superadmin' order by o.email limit 1 \gset
select md5(string_agg(r::text, '|' order by r.kelompok_no, r.nim)) as md5_lama
  from (select kelompok_no, nim, status, komponen, lengkap, semua_final, nilai_akhir, huruf from sipintas.v_kk_rekap
         where periode_id = (select id from sipintas.kk_periode where kode = '2025/2026')) r \gset
create or replace function pg_temp.nim(i int) returns text language sql immutable as $$ select '23/9997' || lpad(i::text, 2, '0') || '/TK/997' || lpad(i::text, 2, '0') $$;
create or replace function pg_temp.mhs(i int) returns uuid language sql stable security definer as $$ select orang_id from core.mahasiswa where nim = pg_temp.nim(i) $$;
create or replace function pg_temp.kel(per uuid, n int) returns uuid language sql stable security definer as $$ select id from sipintas.kk_kelompok where periode_id = per and no = n $$;
create or replace function pg_temp.komp(per uuid, k text) returns int language sql stable security definer as $$ select id from sipintas.kk_komponen where periode_id = per and kode = k $$;
create or replace function pg_temp.pen(per uuid, n int, k text, pol boolean default false) returns uuid language sql stable security definer as
$$ select p.id from sipintas.kk_penilaian p where p.kelompok_id = pg_temp.kel(per, n) and p.komponen_id = pg_temp.komp(per, k) and p.polut = pol $$;
-- polut per kelompok sebagai teks "1:1 2:5 ..." (nomor kelompok : nomor mahasiswa uji)
create or replace function pg_temp.polut(per uuid) returns text language sql stable security definer as $$
  select string_agg(k.no || ':' || right(m.nim, 2)::int, ' ' order by k.no) from sipintas.kk_anggota a join sipintas.kk_kelompok k on k.id = a.kelompok_id
    join core.mahasiswa m on m.orang_id = a.mahasiswa_id where a.periode_id = per and a.polut and a.status = 'aktif' $$;
-- baris CSV "kelompok" untuk daftar pasangan [kelompok, mahasiswa]
create or replace function pg_temp.csv(pasangan int[]) returns jsonb language sql stable as $$
  select jsonb_agg(jsonb_build_object('baris', i + 1, 'kelompok', pasangan[i][1]::text, 'nim', pg_temp.nim(pasangan[i][2]), 'nama', 'Uji Polut ' || pasangan[i][2]) order by i)
    from generate_subscripts(pasangan, 1) i $$;
-- skor lengkap satu nilai untuk semua butir komponen
create or replace function pg_temp.skor(per uuid, k text, mhs int[], v numeric) returns jsonb language sql stable security definer as $$
  select jsonb_object_agg(pg_temp.mhs(x), (select jsonb_object_agg(b.id, v) from sipintas.kk_butir b where b.komponen_id = pg_temp.komp(per, k))) from unnest(mhs) x $$;
create or replace function pg_temp.kosong(per uuid, k text, mhs int[]) returns jsonb language sql stable security definer as $$
  select jsonb_object_agg(pg_temp.mhs(x), (select jsonb_object_agg(b.id, null) from sipintas.kk_butir b where b.komponen_id = pg_temp.komp(per, k))) from unnest(mhs) x $$;
create or replace function pg_temp.n_skor(pen uuid, i int default null) returns int language sql stable security definer as
$$ select count(*)::int from sipintas.kk_nilai n where n.penilaian_id = pen and (i is null or n.mahasiswa_id = pg_temp.mhs(i)) $$;
-- penugasan tim polut (satu baris untuk semua kelompok): dosen uji ke-n, atau null untuk mengosongkan
create or replace function pg_temp.tim(per uuid, k text, dosen int, hapus boolean default null) returns jsonb language sql stable security definer as $$
  select jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('tim_polut', true, 'komponen_id', pg_temp.komp(per, k), 'hapus_nilai', hapus)) || jsonb_build_object('penilai_id', (select id from ds where n = dosen))) $$;
-- penugasan kelompok biasa untuk kelompok 1..sampai
create or replace function pg_temp.kelompok(per uuid, k text, dosen int, sampai int) returns jsonb language sql stable security definer as $$
  select jsonb_agg(jsonb_build_object('kelompok_id', x.id, 'komponen_id', pg_temp.komp(per, k), 'penilai_id', (select id from ds where n = dosen))) from sipintas.kk_kelompok x where x.periode_id = per and x.no <= sampai $$;
-- penilai semua baris tim polut suatu komponen: "jumlah baris/email"
create or replace function pg_temp.penilai_polut(per uuid, k text) returns text language sql stable security definer as $$
  select count(*) || '/' || coalesce(string_agg(distinct o.email, ','), '-') from sipintas.kk_penilaian p join sipintas.kk_kelompok x on x.id = p.kelompok_id left join core.orang o on o.id = p.penilai_id
   where x.periode_id = per and p.komponen_id = pg_temp.komp(per, k) and p.polut $$;
grant select on ds to authenticated;
grant execute on all functions in schema pg_temp to authenticated, anon;

set local role authenticated;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_buat_periode('2026/2027', 'Kemah Kerja 2026/2027 (uji)') as per \gset
select sipintas.kk_buat_periode('2027/2028', 'Kemah Kerja 2027/2028 (uji)') as per2 \gset
select sipintas.kk_atur_komponen(k.id, true) from sipintas.kk_komponen k where k.periode_id = :'per' and k.pengisi = 'penilai' \g /dev/null

-- ---------- 1. Unggah CSV pertama: orang pertama tiap kelompok otomatis menjadi tim polut ----------
-- kelompok 2 sengaja diawali mahasiswa 5, dan baris kelompok 1 dan 3 berselang-seling
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,1],[3,7],[1,2],[1,3],[2,5],[2,4],[2,6],[3,8],[3,9],[4,10],[4,11],[4,12],[5,13],[5,14],[5,15],[6,16],[6,17],[6,18]])) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'ok')::boolean and not (:'r'::jsonb ->> 'disimpan')::boolean
   and (select string_agg((x ->> 'kelompok') || ':' || right(x ->> 'nim', 2)::int, ' ' order by i) from jsonb_array_elements(:'r'::jsonb -> 'polut') with ordinality t(x, i)) = '1:1 2:5 3:7 4:10 5:13 6:16'
   and :'r'::jsonb -> 'polut' -> 1 ->> 'nama' = 'Uji Polut 5' and (:'r'::jsonb -> 'ringkasan' ->> 'tim_polut')::int = 6,
   'pratinjau CSV menyebut calon tim polut: orang pertama tiap kelompok menurut urutan file');
select pg_temp.cek(not exists (select 1 from sipintas.kk_kelompok where periode_id = :'per'), 'pratinjau tidak menyimpan apa pun');
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,1],[3,7],[1,2],[1,3],[2,5],[2,4],[2,6],[3,8],[3,9],[4,10],[4,11],[4,12],[5,13],[5,14],[5,15],[6,16],[6,17],[6,18]]), true) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'disimpan')::boolean and pg_temp.polut(:'per') = '1:1 2:5 3:7 4:10 5:13 6:16' and jsonb_array_length(:'r'::jsonb -> 'polut') = 6,
   'unggah pertama menetapkan satu tim polut per kelompok');
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,1],[3,7],[1,2],[1,3],[2,5],[2,4],[2,6],[3,8],[3,9]]), true) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:1 2:5 3:7 4:10 5:13 6:16' and jsonb_array_length(:'r'::jsonb -> 'polut') = 0 and (:'r'::jsonb -> 'peringatan')::text not ilike '%polut%',
   'unggah ulang file yang sama: tim polut tetap, tanpa catatan tambahan');

-- ---------- 2. Mengganti tim polut di dialog kelompok ----------
select pg_temp.kel(:'per', 1) as k1, pg_temp.kel(:'per', 2) as k2, pg_temp.kel(:'per', 3) as k3, pg_temp.kel(:'per', 4) as k4, pg_temp.kel(:'per', 5) as k5, pg_temp.kel(:'per', 6) as k6 \gset
select sipintas.kk_kelola_anggota(:'k2', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(4), 'polut', true)) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:1 2:4 3:7 4:10 5:13 6:16' and :'r'::jsonb ->> 'pesan' like '%Uji Polut 4%tim polut kelompok 2%menggantikan Uji Polut 5%'
   and coalesce((:'r'::jsonb ->> 'perlu_konfirmasi')::boolean, false) = false, 'admin mengganti tim polut kelompok 2; yang lama otomatis lepas');
select pg_temp.cek((:'r'::jsonb -> 'peringatan')::text ilike '%penilai tim polut belum ditentukan%', 'peringatan: penilai tim polut belum ditentukan');
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,1],[2,5],[2,4],[2,6]]), true) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:1 2:4 3:7 4:10 5:13 6:16' and (:'r'::jsonb -> 'peringatan')::text ilike '%tim polut%kelompok 2%tidak diubah%',
   'unggah ulang tidak menimpa pilihan admin, dan menyebut kelompok yang polutnya bukan orang pertama di file');
select sipintas.kk_kelola_anggota(:'k2', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(4), 'polut', false)) ->> 'pesan' as p \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:1 3:7 4:10 5:13 6:16' and :'p' ilike '%tidak lagi%tim polut%', 'tim polut dapat dilepas (kelompok tanpa polut)');
select sipintas.kk_kelola_anggota(:'k2', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(5), 'polut', true)) is not null as x \gset
select pg_temp.cek((select string_agg(nama || case when polut then '*' else '' end, ', ' order by urutan) from sipintas.v_kk_anggota where kelompok_id = :'k2') = 'Uji Polut 5*, Uji Polut 4, Uji Polut 6',
   'v_kk_anggota membawa penanda polut; urutan anggota tidak berubah');
select sipintas.kk_kelola_anggota(:'k6', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(18), 'status', 'mundur')) is not null as x \gset
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k6', jsonb_build_object('mahasiswa_id', pg_temp.mhs(18), 'polut', true)), '22023', 'mahasiswa mundur dijadikan tim polut');
select sipintas.kk_kelola_anggota(:'k6', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(18), 'status', 'aktif')) is not null as x \gset
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k6', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'polut', true)), 'P0002', 'anggota kelompok lain dijadikan tim polut');
select pg_temp.sebagai(:'d1');
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k1', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)), '42501', 'dosen mengganti tim polut');
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k1', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)), '42501', 'pemantau mengganti tim polut');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select pg_temp.harus_gagal(format('update sipintas.kk_anggota set polut = true where kelompok_id = %L', :'k1'), '42501', 'mengubah penanda polut langsung di tabel (admin sekalipun)');
reset role;
select pg_temp.harus_gagal(format('update sipintas.kk_anggota set polut = true where kelompok_id = %L', :'k1'), '23505', 'dua tim polut aktif dalam satu kelompok');
set local role authenticated;

-- ---------- 3. Pindah, tukar, keluarkan, mundur ----------
savepoint anggota;
select sipintas.kk_kelola_anggota(:'k1', 'pindah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'kelompok', '2')) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '2:5 3:7 4:10 5:13 6:16' and (:'r'::jsonb -> 'peringatan')::text ilike '%kelompok 1%tim polut%',
   'polut pindah ke kelompok yang sudah punya polut: menjadi anggota biasa, dan kelompok asalnya diingatkan');
rollback to savepoint anggota;
select sipintas.kk_kelola_anggota(:'k1', 'pindah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'kelompok', '9')) is not null as x \gset
select pg_temp.cek(pg_temp.polut(:'per') = '2:5 3:7 4:10 5:13 6:16 9:1', 'polut pindah ke kelompok tanpa polut: tetap tim polut');
rollback to savepoint anggota;
select sipintas.kk_kelola_anggota(:'k1', 'tukar', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'dengan', pg_temp.mhs(4))) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:4 2:5 3:7 4:10 5:13 6:16' and (:'r'::jsonb -> 'peringatan')::text ilike '%tim polut kelompok 1%Uji Polut 4%',
   'tukar polut dengan anggota biasa: penggantinya mengambil posisi tim polut, dan disebut di pesan');
rollback to savepoint anggota;
select sipintas.kk_kelola_anggota(:'k2', 'tukar', jsonb_build_object('mahasiswa_id', pg_temp.mhs(4), 'dengan', pg_temp.mhs(1))) is not null as x \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:4 2:5 3:7 4:10 5:13 6:16', 'tukar dari sisi anggota biasa: hasilnya sama');
rollback to savepoint anggota;
select sipintas.kk_kelola_anggota(:'k1', 'tukar', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'dengan', pg_temp.mhs(5))) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:5 2:1 3:7 4:10 5:13 6:16', 'tukar dua tim polut: keduanya tetap tim polut di kelompok barunya');
rollback to savepoint anggota;
select sipintas.kk_kelola_anggota(:'k1', 'keluarkan', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1))) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '2:5 3:7 4:10 5:13 6:16' and (:'r'::jsonb -> 'peringatan')::text ilike '%kelompok 1%tim polut%', 'polut dikeluarkan: kelompoknya diingatkan');
rollback to savepoint anggota;
select sipintas.kk_kelola_anggota(:'k1', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'status', 'mundur')) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '2:5 3:7 4:10 5:13 6:16' and (:'r'::jsonb -> 'peringatan')::text ilike '%kelompok 1%tim polut%', 'polut mundur: kelompoknya diingatkan');
select sipintas.kk_kelola_anggota(:'k1', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)) is not null as x \gset
select sipintas.kk_kelola_anggota(:'k1', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'status', 'aktif')) is not null as x \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:2 2:5 3:7 4:10 5:13 6:16', 'polut lama yang aktif kembali menjadi anggota biasa karena sudah ada penggantinya');
rollback to savepoint anggota;
select sipintas.kk_kelola_anggota(:'k6', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(18), 'status', 'mundur')) is not null as x \gset
select sipintas.kk_kelola_anggota(:'k1', 'tukar', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'dengan', pg_temp.mhs(18))) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '2:5 3:7 4:10 5:13 6:16' and (:'r'::jsonb -> 'peringatan')::text ilike '%kelompok 1 sekarang belum punya tim polut%' and (:'r'::jsonb -> 'peringatan')::text not ilike '%menggantikan%',
   'polut ditukar dengan mahasiswa mundur: posisinya tidak diwariskan, kelompok diingatkan');
rollback to savepoint anggota;
-- unggah ulang yang mengubah susunan
select sipintas.kk_kelola_anggota(:'k1', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(1), 'status', 'mundur')) is not null as x \gset
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,2],[1,3]]), false) as r \gset
select pg_temp.cek((select string_agg((x ->> 'kelompok') || ':' || right(x ->> 'nim', 2)::int, ' ') from jsonb_array_elements(:'r'::jsonb -> 'polut') x) = '1:2', 'polut mundur dan tidak ada di file: orang pertama di file menggantikan');
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,2],[1,3],[1,1]]), true) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:1 2:5 3:7 4:10 5:13 6:16' and jsonb_array_length(:'r'::jsonb -> 'polut') = 0, 'polut mundur yang ada lagi di file aktif kembali sebagai tim polut');
rollback to savepoint anggota;
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,2],[1,3],[2,1],[2,5],[2,4],[2,6]]), true) as r \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:2 2:5 3:7 4:10 5:13 6:16', 'CSV memindahkan polut kelompok 1 ke kelompok 2: orang pertama kelompok 1 di file menggantikan, polut kelompok 2 tetap');
rollback to savepoint anggota;
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,3],[1,2],[2,5],[2,4],[2,6]]), false, true) as r \gset
select pg_temp.cek((select string_agg((x ->> 'kelompok') || ':' || right(x ->> 'nim', 2)::int, ' ') from jsonb_array_elements(:'r'::jsonb -> 'polut') x) = '1:3', 'pratinjau mode ganti: polut yang tidak ada di file akan diganti orang pertama di file');
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[1,3],[1,2],[2,5],[2,4],[2,6]]), true, true) is not null as x \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:3 2:5', 'mode ganti: polut baru kelompok 1 ditetapkan');
rollback to savepoint anggota;

-- ---------- 4. Atur penilai: satu dosen untuk seluruh tim polut ----------
select pg_temp.cek((sipintas.kk_atur_penilai(:'per', (select jsonb_agg(jsonb_build_object('kelompok_id', k.id, 'komponen_id', pg_temp.komp(:'per', 'shift1'),
     'penilai_id', (select id from ds where n = case when k.no <= 3 then 1 else 2 end))) from sipintas.kk_kelompok k where k.periode_id = :'per')) ->> 'diubah')::int = 6,
   'penilai Shift 1 kelompok seperti biasa');
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'shift1', 3)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 1 and :'r'::jsonb -> 'galat' = '[]' and :'r'::jsonb -> 'konfirmasi' = '[]' and pg_temp.penilai_polut(:'per', 'shift1') = '6/' || :'dp'
   and (select count(*) from sipintas.v_kk_penilaian v where v.periode_id = :'per' and v.komponen_kode = 'shift1') = 12,
   'sekali pilih, satu dosen menjadi penilai seluruh tim polut: 6 penilaian polut di samping 6 penilaian kelompok');
select pg_temp.cek((select string_agg(kode || '=' || coalesce((select n::text from ds where id = penilai_polut_id), '-'), ' ' order by urutan) from sipintas.v_kk_komponen where periode_id = :'per') = 'elok=- pretest=- shift1=3 shift2=- shift3=- studio=-',
   'v_kk_komponen memuat penilai tim polut per komponen');
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'shift1', 3)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 0, 'memilih dosen yang sama: tidak ada yang berubah');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_penilai(%L, %L)', :'per', jsonb_build_array(jsonb_build_object('kelompok_id', :'k6', 'komponen_id', pg_temp.komp(:'per', 'shift1'), 'polut', true,
     'penilai_id', (select id from ds where n = 5)))), '22023', 'penilai tim polut per kelompok (halaman lama)', 'satu dosen untuk semua kelompok');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_penilai(%L, %L)', :'per', pg_temp.tim(:'per', 'shift2', 3)), '22023', 'penilai tim polut di Shift 2', 'Shift 1 dan Studio');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_penilai(%L, %L)', :'per2', pg_temp.tim(:'per', 'shift1', 3)), '22023', 'komponen milik periode lain');
select pg_temp.harus_gagal(format('insert into sipintas.kk_penilaian (kelompok_id, komponen_id, polut) values (%L, %s, true)', :'k1', pg_temp.komp(:'per', 'shift2')), '23514', 'baris penilaian tim polut di Shift 2');
select pg_temp.harus_gagal(format('insert into sipintas.kk_penilaian (kelompok_id, komponen_id, polut, penilai_id) values (%L, %s, true, %L)', :'k1', pg_temp.komp(:'per', 'studio'), (select id from ds where n = 5)), '23514', 'baris polut Studio dengan penilai yang tidak ditetapkan', 'satu dosen');
select pg_temp.harus_gagal(format('update sipintas.kk_penilaian set penilai_id = %L where id = %L', (select id from ds where n = 5), pg_temp.pen(:'per', 6, 'shift1', true)), '23514', 'mengganti penilai satu orang tim polut saja', 'satu dosen');
reset role;
select pg_temp.harus_gagal(format('update sipintas.kk_komponen set penilai_polut_id = %L where id = %s', (select id from ds where n = 5), pg_temp.komp(:'per', 'shift2')), '23514', 'penilai tim polut di komponen lain, langsung di tabel');
set local role authenticated;
select sipintas.kk_atur_penilai(:'per2', pg_temp.tim(:'per2', 'shift1', 3)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 0 and :'r'::jsonb -> 'galat' -> 0 ->> 'pesan' ilike '%belum ada tim polut%', 'periode tanpa tim polut: penilai polut belum dapat dipilih');
savepoint tugas;
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'shift1', 5)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 1 and pg_temp.penilai_polut(:'per', 'shift1') = '6/' || :'dp2'
   and (select penilai_email from sipintas.v_kk_penilaian where id = pg_temp.pen(:'per', 6, 'shift1')) = :'d2', 'mengganti dosennya berlaku untuk semua kelompok, tanpa mengubah penilai kelompok');
rollback to savepoint tugas;
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'shift1', null)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 1 and pg_temp.penilai_polut(:'per', 'shift1') = '0/-' and pg_temp.pen(:'per', 1, 'shift1') is not null, 'mengosongkan penilai polut menghapus penugasan polutnya saja');
rollback to savepoint tugas;
select sipintas.kk_kelola_anggota(:'k1', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)) as r \gset
select pg_temp.cek((select v.jumlah_anggota = 1 and v.penilai_email = :'dp' from sipintas.v_kk_penilaian v where v.id = pg_temp.pen(:'per', 1, 'shift1', true)) and :'r'::jsonb -> 'peringatan' = '[]',
   'orang tim polut diganti: penilainya tetap dosen yang sama, tanpa mengatur ulang');
rollback to savepoint tugas;
select sipintas.kk_impor_kelompok(:'per', pg_temp.csv(array[[7,19],[7,20],[7,21]]), true) is not null as x \gset
select pg_temp.cek((select v.jumlah_anggota = 1 and v.penilai_email = :'dp' from sipintas.v_kk_penilaian v where v.id = pg_temp.pen(:'per', 7, 'shift1', true)) and pg_temp.penilai_polut(:'per', 'shift1') = '7/' || :'dp',
   'kelompok yang diunggah belakangan: tim polutnya langsung mendapat penilai yang sama');
rollback to savepoint tugas;
select pg_temp.sebagai(:'d1');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_penilai(%L, %L)', :'per', pg_temp.tim(:'per', 'shift1', 1)), '42501', 'dosen mengatur penilai tim polut');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_atur_penilai(:'per', pg_temp.kelompok(:'per', 'shift2', 4, 2)) ->> 'diubah' as x \gset

-- ---------- 5. Dosen Shift 1 biasa: hanya menilai anggota selain polut ----------
select pg_temp.pen(:'per', 1, 'shift1') as p1, pg_temp.pen(:'per', 1, 'shift1', true) as q1, pg_temp.pen(:'per', 2, 'shift1') as p2, pg_temp.pen(:'per', 2, 'shift1', true) as q2,
       pg_temp.pen(:'per', 3, 'shift1', true) as q3, pg_temp.pen(:'per', 4, 'shift1', true) as q4, pg_temp.pen(:'per', 5, 'shift1', true) as q5, pg_temp.pen(:'per', 6, 'shift1', true) as q6,
       pg_temp.pen(:'per', 1, 'shift2') as s1 \gset
select pg_temp.sebagai(:'d1');
select pg_temp.cek((select jumlah_anggota = 2 and not polut and penilai_polut = :'nama_dp' and komponen_nama not ilike '%polut%' from sipintas.v_kk_penilaian where id = :'p1'),
   'penilaian kelompok: 2 dari 3 anggota, dan nama penilai tim polut terbaca');
select pg_temp.cek((select string_agg((x ->> 'nama') || case when (x ->> 'polut')::boolean then '*' else '' end, ', ' order by i) from sipintas.v_kk_kartu k, jsonb_array_elements(k.anggota) with ordinality t(x, i) where k.id = :'p1')
   = 'Uji Polut 1*, Uji Polut 2, Uji Polut 3' and (select count(*) from sipintas.v_kk_kartu where periode_id = :'per') = 3, 'kartu dosen Shift 1: ketiga anggota tampil dan polut ditandai');
select pg_temp.cek((select count(*) from sipintas.v_kk_penilaian where periode_id = :'per' and polut) = 0, 'dosen kelompok tidak melihat baris penilaian tim polut');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_nilai(%L, %L)', :'p1', pg_temp.skor(:'per', 'shift1', array[1,2,3], 80)), '22023', 'dosen kelompok mengirim skor untuk polut', 'Uji Polut 1 adalah tim polut');
select pg_temp.cek(pg_temp.n_skor(:'p1') = 0, 'penolakan membatalkan seluruh kiriman');
select sipintas.kk_kirim_nilai(:'p1', pg_temp.skor(:'per', 'shift1', array[2], 80) || pg_temp.kosong(:'per', 'shift1', array[1])) as r \gset
select pg_temp.cek(:'r'::jsonb ->> 'status' = 'draf' and pg_temp.n_skor(:'p1') = 12, 'formulir lama yang masih memuat kolom polut kosong tetap dapat disimpan');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_nilai(%L, %L, true)', :'p1', '{}'), '22023', 'final saat anggota ke-3 belum dinilai', '12 skor kosong');
select sipintas.kk_kirim_nilai(:'p1', pg_temp.skor(:'per', 'shift1', array[2,3], 80), true) as r \gset
select pg_temp.cek(:'r'::jsonb ->> 'status' = 'final' and (select jumlah_terisi = 24 from sipintas.v_kk_penilaian where id = :'p1'),
   'final cukup dengan skor anggota selain polut (2 x 12 butir)');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_nilai(%L, %L)', :'q1', pg_temp.skor(:'per', 'shift1', array[1], 80)), '42501', 'dosen kelompok mengisi penilaian tim polut');

-- ---------- 6. Penilai tim polut: satu kartu, dikirim per beberapa orang ----------
select pg_temp.sebagai(:'dp');
select pg_temp.cek((select count(*) = 1 and bool_and(polut and jumlah_anggota = 6 and jumlah_butir = 12 and jumlah_terisi = 0 and status = 'belum' and kelompok_no is null and komponen_kode = 'shift1' and dibuka) from sipintas.v_kk_kartu where periode_id = :'per'),
   'penilai tim polut melihat satu kartu berisi 6 mahasiswa');
select pg_temp.cek((select string_agg((x ->> 'kelompok_no') || ':' || (x ->> 'nama'), ', ' order by i) from sipintas.v_kk_kartu k, jsonb_array_elements(k.anggota) with ordinality t(x, i) where k.periode_id = :'per')
   = '1:Uji Polut 1, 2:Uji Polut 5, 3:Uji Polut 7, 4:Uji Polut 10, 5:Uji Polut 13, 6:Uji Polut 16', 'isi kartu: seluruh tim polut, urut nomor kelompok');
select pg_temp.cek((core.ringkasan_saya() -> 'penilaian' -> 'rincian' ->> 'kk')::int = 1, 'pengingat portal menghitung tim polut sebagai satu penilaian');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L)', jsonb_build_array(jsonb_build_object('penilaian_id', :'q1', 'skor', pg_temp.skor(:'per', 'shift1', array[2], 80)))), '22023', 'penilai polut mengirim skor anggota biasa', 'Uji Polut 2 bukan tim polut');
select sipintas.kk_kirim_polut(jsonb_build_array(jsonb_build_object('penilaian_id', :'q1', 'skor', pg_temp.skor(:'per', 'shift1', array[1], 90)), jsonb_build_object('penilaian_id', :'q2', 'skor', '{}'::jsonb))) as r \gset
select pg_temp.cek(jsonb_array_length(:'r'::jsonb) = 2 and (select status = 'draf' and jumlah_terisi = 12 and (anggota -> 0 ->> 'terisi')::int = 12 and not (anggota -> 0 ->> 'final')::boolean and (anggota -> 1 ->> 'terisi')::int = 0 from sipintas.v_kk_kartu where periode_id = :'per'),
   'draf untuk dua orang sekaligus; kemajuan per orang terbaca di kartu');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L, true)', jsonb_build_array(jsonb_build_object('penilaian_id', :'q1', 'skor', '{}'::jsonb), jsonb_build_object('penilaian_id', :'q2', 'skor', '{}'::jsonb))), '22023', 'mengunci dua orang saat satu belum dinilai', '12 skor kosong');
select pg_temp.cek((select count(*) from sipintas.v_kk_penilaian where polut and dikunci) = 0, 'tidak ada yang terkunci sebagian');
select sipintas.kk_kirim_polut(jsonb_build_array(jsonb_build_object('penilaian_id', :'q1', 'skor', pg_temp.skor(:'per', 'shift1', array[1], 90)), jsonb_build_object('penilaian_id', :'q2', 'skor', pg_temp.skor(:'per', 'shift1', array[5], 70))), true, :'h'::date - 1) is not null as x \gset
select pg_temp.cek((select count(*) filter (where dikunci) = 2 and bool_and(case when dikunci then tanggal = :'h'::date - 1 and sumber = 'sipintas' else true end) from sipintas.v_kk_penilaian where polut)
   and (select status = 'draf' and jumlah_terisi = 24 from sipintas.v_kk_kartu where periode_id = :'per'), 'dua orang terkunci dengan tanggal yang sama; kartu belum final karena empat orang lagi');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L)', jsonb_build_array(jsonb_build_object('penilaian_id', :'q1', 'skor', pg_temp.skor(:'per', 'shift1', array[1], 50)))), '55000', 'mengubah skor polut setelah final');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L)', jsonb_build_array(jsonb_build_object('penilaian_id', gen_random_uuid(), 'skor', '{}'::jsonb))), 'P0002', 'penilaian yang sudah tidak ada', 'muat ulang');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L)', jsonb_build_array(jsonb_build_object('penilaian_id', :'p1', 'skor', '{}'::jsonb))), '22023', 'kk_kirim_polut untuk penilaian kelompok');
select pg_temp.harus_gagal('select sipintas.kk_kirim_polut(''[]'')', '22023', 'kiriman kosong');
select sipintas.kk_kirim_polut(jsonb_build_array(jsonb_build_object('penilaian_id', :'q3', 'skor', pg_temp.skor(:'per', 'shift1', array[7], 75)), jsonb_build_object('penilaian_id', :'q4', 'skor', pg_temp.skor(:'per', 'shift1', array[10], 75)),
   jsonb_build_object('penilaian_id', :'q5', 'skor', pg_temp.skor(:'per', 'shift1', array[13], 75))), true) is not null as x \gset
select pg_temp.cek((select status = 'draf' and jumlah_terisi = 60 from sipintas.v_kk_kartu where periode_id = :'per'), 'lima dari enam orang terkirim: kartu belum final');
select pg_temp.sebagai(:'dp2');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L)', jsonb_build_array(jsonb_build_object('penilaian_id', :'q6', 'skor', '{}'::jsonb))), '42501', 'dosen lain mengisi nilai tim polut');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'shift1', 5)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 0 and :'r'::jsonb -> 'galat' -> 0 ->> 'pesan' ilike '%Shift 1%kelompok 1, 2, 3, 4, 5 sudah final%buka kunci%' and pg_temp.penilai_polut(:'per', 'shift1') = '6/' || :'dp',
   'penilai tim polut tidak dapat diganti selama ada nilai yang sudah final; kelompoknya disebutkan');

-- ---------- 7. Shift 2: seluruh anggota kembali dinilai bersama ----------
select pg_temp.sebagai(:'ds2');
select pg_temp.cek((select jumlah_anggota = 3 and penilai_polut is null and (anggota -> 0 ->> 'polut')::boolean from sipintas.v_kk_kartu where id = :'s1'), 'Shift 2: tiga anggota dinilai, polut tetap ditandai');
select pg_temp.cek((sipintas.kk_kirim_nilai(:'s1', pg_temp.skor(:'per', 'shift2', array[1,2,3], 85), true) ->> 'status') = 'final', 'dosen Shift 2 menilai semua anggota termasuk polut');

-- ---------- 8. Rekap: nilai Shift 1 polut berasal dari penilainya sendiri ----------
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select string_agg(nama || case when polut then '*' else '' end || '=' || (komponen -> 'shift1' ->> 'nilai') || '/' || (komponen -> 'shift1' ->> 'final') || '/' || (komponen -> 'shift2' ->> 'nilai'), ', ' order by nama)
     from sipintas.kk_rekap(:'per') where kelompok_no = 1) = 'Uji Polut 1*=90.00/true/85.00, Uji Polut 2=80.00/true/85.00, Uji Polut 3=80.00/true/85.00', 'rekap: Shift 1 polut dari penilai tim polut, anggota lain dari dosen kelompok');
select pg_temp.cek((select count(*) = 18 and count(*) filter (where polut) = 6 and count(distinct mahasiswa_id) = 18 from sipintas.kk_rekap(:'per')), 'rekap: satu baris per mahasiswa');
select pg_temp.cek(not exists (select nim, polut, komponen, nilai_akhir from sipintas.kk_rekap(:'per') except select nim, polut, komponen, nilai_akhir from sipintas.v_kk_rekap where periode_id = :'per')
   and (select count(*) from sipintas.v_kk_rekap where periode_id = :'per') = 18, 'v_kk_rekap sama dengan kk_rekap');
select pg_temp.cek((select md5(string_agg(r::text, '|' order by r.kelompok_no, r.nim)) from (select kelompok_no, nim, status, komponen, lengkap, semua_final, nilai_akhir, huruf from sipintas.v_kk_rekap
     where periode_id = (select id from sipintas.kk_periode where kode = '2025/2026')) r) = :'md5_lama'
   and (select count(*) = 149 and count(*) filter (where polut) = 0 from sipintas.kk_rekap((select id from sipintas.kk_periode where kode = '2025/2026'))), 'periode 2025/2026 tanpa tim polut: rekap tidak berubah');

-- ---------- 9. Impor nilai per NIM oleh admin memilih penilaian yang benar ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_impor_nilai(:'per', 'shift1', (select jsonb_agg(jsonb_build_object('nim', pg_temp.nim(i)) || (select jsonb_object_agg(b.no::text, '77') from sipintas.kk_butir b where b.komponen_id = pg_temp.komp(:'per', 'shift1'))) from generate_series(16, 18) i), true, true) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'ok')::boolean and pg_temp.n_skor(:'q6', 16) = 12 and pg_temp.n_skor(:'q6') = 12 and pg_temp.n_skor(pg_temp.pen(:'per', 6, 'shift1')) = 24
   and (select count(*) = 2 and bool_and(dikunci) from sipintas.v_kk_penilaian where kelompok_id = :'k6' and komponen_kode = 'shift1'), 'impor nilai Shift 1: polut dan anggota biasa masuk ke penilaian masing-masing');
select sipintas.kk_impor_nilai(:'per', 'shift1', jsonb_build_array(jsonb_build_object('nim', pg_temp.nim(8), '1', '60'), jsonb_build_object('nim', pg_temp.nim(7), '1', '60')), false, false) as r \gset
select pg_temp.cek(jsonb_array_length(:'r'::jsonb -> 'galat') = 1 and :'r'::jsonb -> 'galat' -> 0 ->> 'pesan' like pg_temp.nim(7) || '%sudah final%', 'impor menolak hanya polut yang penilaiannya sudah final');

select pg_temp.sebagai(:'dp');
select pg_temp.cek((select status = 'final' and dikunci from sipintas.v_kk_kartu where periode_id = :'per') and core.ringkasan_saya() -> 'penilaian' -> 'rincian' ->> 'kk' is null, 'keenam orang terkirim: kartu final dan pengingat portal hilang');

-- ---------- 10. Studio: dosen kelompok menilai semua anggota; penilai tim polut opsional dan nilainya dirata-rata ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select (select count(*)::int from sipintas.kk_butir where komponen_id = pg_temp.komp(:'per', 'studio')) as nb \gset
select sipintas.kk_atur_penilai(:'per', pg_temp.kelompok(:'per', 'studio', 6, 2)) ->> 'diubah' as x \gset
select sipintas.kk_atur_penilai(:'per', pg_temp.kelompok(:'per', 'pretest', 6, 1) || pg_temp.kelompok(:'per', 'shift3', 6, 1)) ->> 'diubah' as x \gset
select pg_temp.pen(:'per', 1, 'studio') as t1, pg_temp.pen(:'per', 2, 'studio') as t2 \gset
select pg_temp.sebagai(:'dst');
select pg_temp.cek((select jumlah_anggota = 3 and penilai_polut is null and status = 'belum' from sipintas.v_kk_kartu where id = :'t1') and (select count(*) from sipintas.v_kk_kartu where periode_id = :'per' and komponen_kode = 'studio') = 2,
   'Studio tanpa penilai tim polut: dosen kelompok menilai ketiga anggota');
select pg_temp.cek((sipintas.kk_kirim_nilai(:'t1', pg_temp.skor(:'per', 'studio', array[1,2,3], 80), true) ->> 'status') = 'final', 'dosen Studio mengirim nilai semua anggota termasuk polut');
select sipintas.kk_kirim_nilai(pg_temp.pen(:'per', 1, 'pretest'), pg_temp.skor(:'per', 'pretest', array[1,2,3], 60), true) is not null as x \gset
select sipintas.kk_kirim_nilai(pg_temp.pen(:'per', 1, 'shift3'), pg_temp.skor(:'per', 'shift3', array[1,2,3], 70), true) is not null as x \gset
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_impor_nilai(:'per', 'elok', (select jsonb_agg(jsonb_build_object('nim', pg_temp.nim(i), 'skor', '100')) from generate_series(1, 3) i), true, true) is not null as x \gset
create temp table harap as   -- nilai akhir yang dihitung terpisah dari bobot komponen: polut 90 di Shift 1, anggota lain 80
  select x.i, x.studio, (select round(sum(k.bobot * case k.kode when 'elok' then 100 when 'pretest' then 60 when 'shift1' then case when x.i = 1 then 90 else 80 end when 'shift2' then 85 when 'shift3' then 70 else x.studio end) / 100, 2)
                           from sipintas.kk_komponen k where k.periode_id = :'per') as akhir from (values (1, 80::numeric), (1, 85), (2, 80), (3, 80)) x(i, studio);
select pg_temp.cek((select string_agg(nama || '=' || nilai_akhir, ', ' order by nama) from sipintas.kk_rekap(:'per') where kelompok_no = 1)
   = (select string_agg('Uji Polut ' || i || '=' || akhir, ', ' order by i) from harap where studio = 80) and (select bool_and(semua_final and lengkap and not (komponen -> 'studio') ? 'bagian') from sipintas.kk_rekap(:'per') where kelompok_no = 1),
   'tanpa penilai Studio tim polut: nilai Studio polut murni dari dosen kelompok, nilai akhir lengkap');
select md5(string_agg(r::text, '|' order by r.nim)) as md5_tanpa from (select nim, komponen, lengkap, semua_final, nilai_akhir, huruf from sipintas.kk_rekap(:'per')) r \gset

select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'studio', 5)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 1 and pg_temp.penilai_polut(:'per', 'studio') = '6/' || :'dp2' and pg_temp.penilai_polut(:'per', 'shift1') = '6/' || :'dp'
   and (select status = 'final' and jumlah_anggota = 3 from sipintas.v_kk_penilaian where id = :'t1'), 'penilai Studio tim polut ditambahkan: penilaian kelompok yang sudah final tidak terusik');
select pg_temp.pen(:'per', 1, 'studio', true) as u1, pg_temp.pen(:'per', 2, 'studio', true) as u2 \gset
select pg_temp.cek((select string_agg(nama || ':' || (komponen -> 'studio' ->> 'nilai') || '/' || (komponen -> 'studio' ->> 'terisi') || '/' || (komponen -> 'studio' ->> 'final') || '/' || lengkap, ', ' order by nama) from sipintas.kk_rekap(:'per') where kelompok_no = 1)
   = format('Uji Polut 1:80.00/%s/false/false, Uji Polut 2:80.00/%s/true/true, Uji Polut 3:80.00/%s/true/true', :nb, :nb, :nb) and (select nilai_akhir is null from sipintas.kk_rekap(:'per') where nim = pg_temp.nim(1)),
   'selama penilai tim polut belum mengirim: nilai Studio polut sementara, nilai akhirnya belum lengkap; anggota lain tidak terpengaruh');
select pg_temp.sebagai(:'dst');
select pg_temp.cek((select jumlah_anggota = 3 and jumlah_terisi = 3 * :nb and penilai_polut = :'nama_dp2' and komponen_nama not ilike '%polut%' from sipintas.v_kk_penilaian where id = :'t1')
   and (select count(*) from sipintas.v_kk_penilaian where periode_id = :'per' and polut) = 0, 'dosen Studio tetap menilai ketiga anggota, tahu siapa penilai tim polutnya, dan tidak melihat nilainya');
select pg_temp.sebagai(:'dp2');
select pg_temp.cek((select count(*) = 1 and bool_and(polut and komponen_kode = 'studio' and jumlah_anggota = 6 and jumlah_butir = :nb and komponen_nama ilike '%(Tim Polut)') from sipintas.v_kk_kartu where periode_id = :'per')
   and (core.ringkasan_saya() -> 'penilaian' -> 'rincian' ->> 'kk')::int = 1, 'penilai Studio tim polut: satu kartu berisi 6 mahasiswa, satu pengingat');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L)', jsonb_build_array(jsonb_build_object('penilaian_id', :'u1', 'skor', pg_temp.skor(:'per', 'studio', array[2], 80)))), '22023', 'penilai Studio tim polut menilai anggota biasa', 'Uji Polut 2 bukan tim polut');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_nilai(%L, %L)', :'t1', '{}'), '42501', 'penilai Studio tim polut membuka penilaian kelompok');
select sipintas.kk_kirim_polut((select jsonb_agg(jsonb_build_object('penilaian_id', pg_temp.pen(:'per', x.k, 'studio', true), 'skor', pg_temp.skor(:'per', 'studio', array[x.m], x.v))) from (values (1, 1, 90), (2, 5, 70)) x(k, m, v)), true) is not null as x \gset
select sipintas.kk_kirim_polut((select jsonb_agg(jsonb_build_object('penilaian_id', pg_temp.pen(:'per', x.k, 'studio', true), 'skor', pg_temp.skor(:'per', 'studio', array[x.m], x.v))) from (values (3, 7, 66), (4, 10, 66)) x(k, m, v))) is not null as x \gset
savepoint tanpa_dosen;   -- kelompok 5 belum punya dosen Studio
select sipintas.kk_kirim_polut(jsonb_build_array(jsonb_build_object('penilaian_id', pg_temp.pen(:'per', 5, 'studio', true), 'skor', pg_temp.skor(:'per', 'studio', array[13], 66))), true) is not null as x \gset
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select komponen -> 'studio' ->> 'nilai' = '66.00' and (komponen -> 'studio' ->> 'terisi')::int = :nb and (komponen -> 'studio' ->> 'jumlah_butir')::int = 2 * :nb and not (komponen -> 'studio' ->> 'final')::boolean
     and komponen -> 'studio' -> 'bagian' -> 0 = jsonb_build_object('polut', false, 'nilai', null, 'terisi', 0, 'jumlah_butir', :nb, 'final', false) from sipintas.kk_rekap(:'per') where nim = pg_temp.nim(13))
   and (select (komponen -> 'studio' ->> 'terisi')::int = :nb and (komponen -> 'studio' ->> 'jumlah_butir')::int = 2 * :nb and not (komponen -> 'studio' ->> 'final')::boolean from sipintas.v_kk_rekap where nim = pg_temp.nim(13)),
   'dosen Studio kelompok belum ditugaskan: nilai dari penilai tim polut saja tidak dianggap lengkap');
rollback to savepoint tanpa_dosen;
select pg_temp.sebagai('herisutanta@ugm.ac.id');
select pg_temp.cek((select string_agg(nama || ':' || (komponen -> 'studio' ->> 'nilai') || '/' || (komponen -> 'studio' ->> 'terisi') || '/' || (komponen -> 'studio' ->> 'final'), ', ' order by nama) from sipintas.kk_rekap(:'per') where kelompok_no = 1)
   = format('Uji Polut 1:85.00/%s/true, Uji Polut 2:80.00/%s/true, Uji Polut 3:80.00/%s/true', 2 * :nb, :nb, :nb), 'rekap: Studio polut = rata-rata dosen kelompok (80) dan penilai tim polut (90); anggota lain tetap');
select pg_temp.cek((select komponen -> 'studio' -> 'bagian' from sipintas.kk_rekap(:'per') where nim = pg_temp.nim(1))
   = jsonb_build_array(jsonb_build_object('polut', false, 'nilai', 80.00, 'terisi', :nb, 'jumlah_butir', :nb, 'final', true), jsonb_build_object('polut', true, 'nilai', 90.00, 'terisi', :nb, 'jumlah_butir', :nb, 'final', true)), 'rekap memuat rincian nilai kedua penilai');
select pg_temp.cek((select string_agg(nama || '=' || nilai_akhir || '/' || lengkap || '/' || semua_final, ', ' order by nama) from sipintas.kk_rekap(:'per') where kelompok_no = 1)
   = (select string_agg('Uji Polut ' || i || '=' || akhir || '/true/true', ', ' order by i) from harap where (i, studio) in ((1, 85), (2, 80), (3, 80))), 'nilai akhir polut memakai rata-rata Studio; hitungan terpisah memberi angka yang sama');
select pg_temp.cek((select (komponen -> 'studio' ->> 'nilai')::numeric = 70 and not (komponen -> 'studio' ->> 'final')::boolean and not lengkap from sipintas.kk_rekap(:'per') where nim = pg_temp.nim(5)), 'polut yang baru dinilai penilai tim polut: nilainya sementara sampai dosen kelompok juga menilai');
select pg_temp.cek(not exists (select nim, polut, komponen #- '{studio,bagian}', lengkap, semua_final, nilai_akhir from sipintas.kk_rekap(:'per') except select nim, polut, komponen, lengkap, semua_final, nilai_akhir from sipintas.v_kk_rekap where periode_id = :'per')
   and (select count(*) = 18 and count(distinct mahasiswa_id) = 18 from sipintas.v_kk_rekap where periode_id = :'per'), 'v_kk_rekap memberi angka yang sama dengan kk_rekap (tanpa rincian kedua penilai), tetap satu baris per mahasiswa');
select pg_temp.sebagai(:'superadmin');
select pg_temp.cek((select string_agg((e ->> 'k') || ':' || (e ->> 'n'), ' ' order by (e ->> 'k')::int) from jsonb_array_elements(sipintas.eks_data() -> 'kk') e where e ->> 'pid' = '2026/2027' and e ->> 'g' = (select id::text from ds where n = 5)) = '1:1 2:1 3:1 4:1 5:1 6:1'
   and (select string_agg((e ->> 'k') || ':' || (e ->> 'n'), ' ' order by (e ->> 'k')::int) from jsonb_array_elements(sipintas.eks_data() -> 'kk') e where e ->> 'pid' = '2026/2027' and e ->> 'g' = (select id::text from ds where n = 6)) = '1:3 2:3',
   'eks_data: penilai Studio tim polut 1 mahasiswa per kelompok, dosen Studio semua anggota');

-- mengganti, lalu mengosongkan penilai Studio tim polut
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_impor_nilai(:'per', 'studio', (select jsonb_agg(jsonb_build_object('nim', pg_temp.nim(i)) || (select jsonb_object_agg(b.no::text, '77') from sipintas.kk_butir b where b.komponen_id = pg_temp.komp(:'per', 'studio'))) from generate_series(7, 9) i), true, true) is not null as x \gset
select pg_temp.cek(pg_temp.n_skor(pg_temp.pen(:'per', 3, 'studio')) = 3 * :nb and pg_temp.n_skor(pg_temp.pen(:'per', 3, 'studio', true)) = :nb
   and (select dikunci from sipintas.kk_penilaian where id = pg_temp.pen(:'per', 3, 'studio')), 'impor nilai Studio oleh admin masuk ke penilaian kelompok untuk semua anggota, bukan ke penilaian tim polut');
savepoint studio;
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'studio', null)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 0 and :'r'::jsonb -> 'galat' -> 0 ->> 'pesan' ilike '%Studio%kelompok 1, 2 sudah final%', 'penilai Studio tim polut tidak dapat dikosongkan selama ada nilai final');
select sipintas.kk_buka_kunci(:'u1', 'uji') is null as x \gset
select sipintas.kk_buka_kunci(:'u2', 'uji') is null as x \gset
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'studio', 2)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 1 and pg_temp.penilai_polut(:'per', 'studio') = '6/' || :'d2' and pg_temp.n_skor(:'u1') = :nb, 'mengganti penilai Studio tim polut: draf yang sudah ada diteruskan penggantinya');
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'studio', null)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 0 and :'r'::jsonb -> 'galat' = '[]' and (:'r'::jsonb -> 'konfirmasi' -> 0 ->> 'komponen_id')::int = pg_temp.komp(:'per', 'studio')
   and :'r'::jsonb -> 'konfirmasi' -> 0 ->> 'pesan' like format('%%Studio%%%s draf skor%%4 mahasiswa%%', 4 * :nb) and pg_temp.penilai_polut(:'per', 'studio') = '6/' || :'d2', 'mengosongkan saat ada draf: disebutkan dulu, belum ada yang berubah');
select sipintas.kk_atur_penilai(:'per', pg_temp.tim(:'per', 'studio', null, true)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'diubah')::int = 1 and pg_temp.penilai_polut(:'per', 'studio') = '0/-' and pg_temp.n_skor(:'t1') = 3 * :nb, 'setelah disetujui: draf dan penugasan tim polut di Studio hilang, nilai dosen kelompok utuh');
select pg_temp.cek((select md5(string_agg(r::text, '|' order by r.nim)) from (select nim, komponen, lengkap, semua_final, nilai_akhir, huruf from sipintas.kk_rekap(:'per') where kelompok_no <> 3) r)
   = (select md5(string_agg(r::text, '|' order by r.nim)) from (select nim, komponen, lengkap, semua_final, nilai_akhir, huruf from sipintas.v_kk_rekap where periode_id = :'per' and kelompok_no <> 3) r)
   and (select nilai_akhir = (select akhir from harap where i = 1 and studio = 80) and not (komponen -> 'studio') ? 'bagian' from sipintas.kk_rekap(:'per') where nim = pg_temp.nim(1)), 'nilai Studio polut kembali murni dari dosen kelompok');
rollback to savepoint studio;

-- ---------- 11. Mengganti polut setelah ada nilai ----------
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k1', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)), '55000', 'mengganti polut saat nilai Shift 1 sudah final', 'buka kunci');
select sipintas.kk_buka_kunci(:'p1', 'uji') is null as x \gset
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k1', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)), '55000', 'penilaian tim polutnya masih final', 'tim polut');
select sipintas.kk_buka_kunci(:'q1', 'uji') is null as x \gset
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k1', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)), '55000', 'nilai Studio tim polutnya masih final', 'Studio (tim polut)');
select sipintas.kk_buka_kunci(:'u1', 'uji') is null as x \gset
select sipintas.kk_kelola_anggota(:'k1', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true)) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'perlu_konfirmasi')::boolean and :'r'::jsonb ->> 'pesan' like format('%%Uji Polut 1 (12 skor Shift 1 dari penilai tim polut)%%Uji Polut 1 (%s skor Studio dari penilai tim polut)%%Uji Polut 2 (12 skor Shift 1 dari dosen kelompok)%%', :nb)
   and pg_temp.n_skor(:'q1') = 12 and pg_temp.n_skor(:'p1') = 24 and pg_temp.n_skor(:'u1') = :nb and pg_temp.polut(:'per') like '1:1 %',
   'draf yang akan terhapus disebutkan dulu (Shift 1 dan Studio), belum ada yang berubah');
select sipintas.kk_kelola_anggota(:'k1', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(2), 'polut', true, 'hapus_nilai', true)) ->> 'pesan' as p \gset
select pg_temp.cek(pg_temp.polut(:'per') like '1:2 %' and pg_temp.n_skor(:'q1') = 0 and pg_temp.n_skor(:'u1') = 0 and pg_temp.n_skor(:'p1', 2) = 0 and pg_temp.n_skor(:'p1', 3) = 12 and pg_temp.n_skor(:'s1') = 3 * (select count(*)::int from sipintas.kk_butir where komponen_id = pg_temp.komp(:'per', 'shift2'))
   and pg_temp.n_skor(:'t1') = 3 * :nb, 'setelah disetujui: draf Shift 1 keduanya dan draf Studio polut lama dihapus; nilai anggota lain, Shift 2, dan nilai Studio dari dosen kelompok utuh');
select pg_temp.cek((select jumlah_anggota = 2 and jumlah_terisi = 12 and status = 'draf' from sipintas.v_kk_penilaian where id = :'p1') and (select jumlah_anggota = 1 and jumlah_terisi = 0 and status = 'belum' from sipintas.v_kk_penilaian where id = :'q1'),
   'hitungan kedua penilaian mengikuti polut baru');
reset role;
select pg_temp.harus_gagal(format('update sipintas.kk_anggota set polut = false where kelompok_id = %L and polut', :'k2'), '23503', 'melepas polut yang sudah punya nilai langsung di tabel');
select pg_temp.harus_gagal(format('update sipintas.kk_penilaian set polut = false where id = %L', :'q1'), '23514', 'mengubah jenis baris penilaian');
set local role authenticated;
-- polut mundur setelah dinilai: nilainya tetap tersimpan, penggantinya dinilai di baris yang sama
select sipintas.kk_kelola_anggota(:'k3', 'ubah', jsonb_build_object('mahasiswa_id', pg_temp.mhs(7), 'status', 'mundur')) is not null as x \gset
select pg_temp.cek((select jumlah_anggota = 0 from sipintas.v_kk_penilaian where id = :'q3'), 'polut mundur: tidak ada lagi yang dinilai di baris polut kelompok 3');
select sipintas.kk_buka_kunci(:'q3', 'uji') is null as x \gset
select pg_temp.sebagai(:'dp');
select pg_temp.cek((select jumlah_anggota = 5 and not exists (select 1 from jsonb_array_elements(anggota) x where x ->> 'kelompok_no' = '3') from sipintas.v_kk_kartu where periode_id = :'per'), 'kelompok tanpa polut aktif tidak muncul di kartu penilai');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L, true)', jsonb_build_array(jsonb_build_object('penilaian_id', :'q3', 'skor', '{}'::jsonb))), '22023', 'mengunci penilaian polut tanpa mahasiswa');
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_kelola_anggota(:'k3', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(8), 'polut', true)) is not null as x \gset
select pg_temp.cek(pg_temp.polut(:'per') = '1:2 2:5 3:8 4:10 5:13 6:16' and pg_temp.n_skor(:'q3', 7) = 12, 'pengganti polut yang mundur ditetapkan; nilai lama tidak hilang');
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''ubah'', %L)', :'k3', jsonb_build_object('mahasiswa_id', pg_temp.mhs(7), 'status', 'aktif')), '23503', 'mengaktifkan kembali polut lama yang sudah punya nilai polut', 'tim polut');

-- ---------- 12. Unggah ulang tidak menyentuh kelompok yang sudah punya nilai Shift 1 ----------
select sipintas.kk_impor_kelompok((select id from sipintas.kk_periode where kode = '2025/2026'), (select jsonb_agg(jsonb_build_object('kelompok', kelompok_no::text, 'nim', nim)) from sipintas.v_kk_anggota
   where periode_id = (select id from sipintas.kk_periode where kode = '2025/2026') and kelompok_no <= 3 and status = 'aktif'), true) as r \gset
select pg_temp.cek((:'r'::jsonb ->> 'disimpan')::boolean and jsonb_array_length(:'r'::jsonb -> 'polut') = 0 and pg_temp.polut((select id from sipintas.kk_periode where kode = '2025/2026')) is null, 'periode lama yang sudah dinilai tidak diberi tim polut');

-- ---------- 13. Monitoring dan presensi ----------
select sipintas.kk_atur_jadwal(:'per', jsonb_build_array(jsonb_build_object('shift', 1, 'mulai', :'h'::date - 1, 'selesai', :'h'::date + 1), jsonb_build_object('shift', 2, 'mulai', :'h'::date + 1, 'selesai', :'h'::date + 3),
   jsonb_build_object('shift', 3, 'mulai', :'h'::date + 3, 'selesai', :'h'::date + 5))) is not null as x \gset
select pg_temp.sebagai(:'dp');
select pg_temp.cek((select x -> 'shift_saya' = '[1]' and x -> 'kelompok' -> 0 -> 'dosen' -> '1' ->> 'kode' = :'kd1' and not (x -> 'kelompok' -> 0 -> 'dosen' -> '1' ->> 'saya')::boolean from sipintas.kk_monitoring(:'per') x),
   'monitoring: kode dosen Shift 1 tetap dosen kelompok; penilai polut dikenali bertugas di Shift 1');
select pg_temp.harus_gagal(format('select sipintas.kk_simpan_progres(%L, ''kerangka'', %L, %L)', :'k1', :'h', '{"titik_poligon":9}'), '42501', 'penilai polut mengisi progres kelompok');
select pg_temp.cek((select x -> 'shift_saya' = '[]' and (select string_agg((a ->> 'nama') || case when (a ->> 'polut')::boolean then '*' else '' end, ', ' order by a ->> 'nama') from jsonb_array_elements(x -> 'anggota') a) = 'Uji Polut 1, Uji Polut 2*, Uji Polut 3'
   from sipintas.kk_monitoring_kelompok(:'k1') x), 'halaman kelompok: polut ditandai, penilai polut hanya melihat');
select pg_temp.cek(sipintas.kk_simpan_presensi(:'per', :'h', jsonb_build_object(pg_temp.mhs(2), 'H', pg_temp.mhs(3), 'H')) ->> pg_temp.mhs(2)::text = 'H', 'penilai polut dapat mengisi presensi pada tanggal Shift 1');
select pg_temp.cek((select count(*) filter (where (a ->> 'polut')::boolean) = 6 from sipintas.kk_presensi(:'per') p, jsonb_array_elements(p -> 'kelompok') k, jsonb_array_elements(k -> 'anggota') a), 'presensi: penanda polut di daftar anggota');
select pg_temp.sebagai(:'d1');
select pg_temp.cek(sipintas.kk_simpan_progres(:'k1', 'kerangka', :'h', '{"titik_poligon":9,"kkh_poligon":3}') is not null, 'dosen Shift 1 kelompok tetap mengisi progres seperti biasa');

-- ---------- 14. Dashboard Eksekutif: beban KK dihitung per mahasiswa yang benar-benar dinilai ----------
savepoint lepas;
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_buka_kunci(p.id, 'uji') from sipintas.kk_penilaian p where p.kelompok_id = :'k4' and p.polut and p.dikunci \g /dev/null
select sipintas.kk_kelola_anggota(:'k4', 'polut', jsonb_build_object('mahasiswa_id', pg_temp.mhs(10), 'polut', false, 'hapus_nilai', true)) is not null as x \gset
select pg_temp.sebagai(:'superadmin');
select pg_temp.cek((select string_agg(e ->> 'k', ' ' order by (e ->> 'k')::int) from jsonb_array_elements(sipintas.eks_data() -> 'kk') e where e ->> 'pid' = '2026/2027' and e ->> 'g' = (select id::text from ds where n = 3)) = '1 2 3 5 6', 'eks_data: kelompok yang tim polutnya dilepas tidak dihitung sebagai beban penilai tim polut');
rollback to savepoint lepas;
select pg_temp.sebagai(:'superadmin');
select pg_temp.cek((select string_agg((e ->> 'k') || ':' || (e ->> 'n'), ' ' order by (e ->> 'k')::int) from jsonb_array_elements(sipintas.eks_data() -> 'kk') e where e ->> 'pid' = '2026/2027' and e ->> 'g' = (select id::text from ds where n = 3)) = '1:1 2:1 3:1 4:1 5:1 6:1'
   and (select string_agg((e ->> 'k') || ':' || (e ->> 'n'), ' ' order by (e ->> 'k')::int) from jsonb_array_elements(sipintas.eks_data() -> 'kk') e where e ->> 'pid' = '2026/2027' and e ->> 'g' = (select id::text from ds where n = 1)) = '1:2 2:2 3:1'
   and (select string_agg((e ->> 'k') || ':' || (e ->> 'n'), ' ' order by (e ->> 'k')::int) from jsonb_array_elements(sipintas.eks_data() -> 'kk') e where e ->> 'pid' = '2026/2027' and e ->> 'g' = (select id::text from ds where n = 4)) = '1:3 2:3',
   'eks_data: penilai polut 1 mahasiswa per kelompok, dosen Shift 1 tanpa polut, dosen Shift 2 semua anggota');

-- ---------- 15. Periode terkunci, dan periode berikutnya ----------
select pg_temp.sebagai('sigitm@ugm.ac.id');
select sipintas.kk_buat_periode('2028/2029', 'Kemah Kerja 2028/2029 (uji)', :'per') as per3 \gset
select pg_temp.cek((select count(*) = 6 and count(penilai_polut_id) = 0 from sipintas.v_kk_komponen where periode_id = :'per3') and (select count(penilai_polut_id) = 2 from sipintas.v_kk_komponen where periode_id = :'per'), 'periode baru menyalin komponen tanpa penilai tim polutnya');
select sipintas.kk_kunci_periode(:'per', true) \g /dev/null
select pg_temp.harus_gagal(format('select sipintas.kk_kelola_anggota(%L, ''polut'', %L)', :'k1', jsonb_build_object('mahasiswa_id', pg_temp.mhs(3), 'polut', true)), '55000', 'mengganti polut pada periode terkunci');
select pg_temp.harus_gagal(format('select sipintas.kk_atur_penilai(%L, %L)', :'per', pg_temp.tim(:'per', 'studio', 2)), '55000', 'mengganti penilai tim polut pada periode terkunci');
select pg_temp.sebagai(:'dp');
select pg_temp.harus_gagal(format('select sipintas.kk_kirim_polut(%L)', jsonb_build_array(jsonb_build_object('penilaian_id', :'q1', 'skor', '{}'::jsonb))), '55000', 'mengisi nilai polut pada periode terkunci');
reset role;
set local role anon;
select pg_temp.harus_gagal('select sipintas.kk_kirim_polut(''[]'')', '42501', 'pengunjung tanpa masuk memanggil kk_kirim_polut');
reset role;
select pg_temp.cek(exists (select 1 from core.audit_log where tabel = 'kk_anggota' and aksi = 'UPDATE' and aktor_email = 'sigitm@ugm.ac.id' and data_lama ->> 'polut' = 'false' and data_baru ->> 'polut' = 'true')
   and exists (select 1 from core.audit_log where tabel = 'kk_nilai' and aksi = 'DELETE' and aktor_email = 'sigitm@ugm.ac.id'), 'pergantian polut dan draf yang dihapus tercatat di audit');
select pg_temp.cek((select count(*) >= 2 from core.audit_log where tabel = 'kk_komponen' and aksi = 'UPDATE' and aktor_email = 'sigitm@ugm.ac.id' and data_baru ->> 'penilai_polut_id' is not null), 'penugasan penilai tim polut tercatat di audit');
rollback;
\echo SEMUA UJI TIM POLUT KK LULUS
