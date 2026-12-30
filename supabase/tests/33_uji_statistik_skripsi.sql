-- =====================================================================
-- Uji Statistik Skripsi (migrasi 20261230000400). Data rekaan, tanpa data pribadi.
-- DB uji: bash supabase/tests/db_statistik_skripsi.sh. Berhenti pada kegagalan pertama.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
\t on
\o /dev/null
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', case when e is null then '' else json_build_object('email', e)::text end, false) $$;
create or replace function pg_temp.harus_gagal(q text, pesan text, kode text default null) returns void language plpgsql as $$
begin
  begin execute q; exception when others then
    if kode is not null and sqlstate <> kode then raise exception 'GAGAL: % -> sqlstate % (%), seharusnya %', pesan, sqlstate, sqlerrm, kode; end if;
    raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return;
  end;
  raise exception 'GAGAL: seharusnya ditolak: %', pesan;
end $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;
create temp table id (k text primary key, v uuid);
grant all on id to authenticated, anon;
create or replace function pg_temp.id(p text) returns uuid language sql as $$ select v from id where k = p $$;
-- baris ss_data milik satu nama, dan jumlah barisnya
create or replace function pg_temp.brs(p text) returns jsonb language sql as $$ select x from jsonb_array_elements(sipintas.ss_data() -> 'baris') x where x ->> 'n' = p $$;
create or replace function pg_temp.byk(p text) returns bigint language sql as $$ select count(*) from jsonb_array_elements(sipintas.ss_data() -> 'baris') x where x ->> 'n' = p $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---------- data dasar ----------
update core.dosen set nip = '198001012005011001', lab = 'Laboratorium Kadaster' where kode_dosen = 'HST';
update core.dosen set nip = '197001011995011001', lab = 'Laboratorium Fotogrametri dan Penginderaan Jauh' where kode_dosen = 'TAD';
update core.dosen set nip = '111199001201701201' where kode_dosen = 'CLV';
insert into id select lower(d.kode_dosen), d.orang_id from core.dosen d where d.kode_dosen is not null;

-- mahasiswa rekaan: k = kunci, angkatan null = dibaca dari NIM
create or replace function pg_temp.mhs(k text, p_nama text, nim text, angk int, jenis text default 'skripsi', status text default 'selesai', pb text default 'hst') returns void language plpgsql as $$
declare o uuid; t uuid;
begin
  insert into core.orang (nama, email) values (p_nama, k || '@mail.ugm.ac.id') returning id into o;
  insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (o, nim, angk, case jenis when 'skripsi' then 'S1' else 'S2' end);
  insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, judul_akhir) values (jenis, o, status, 'Proposal ' || p_nama, case when k = 'gilang' then ' ' else 'Skripsi ' || p_nama end) returning id into t;
  insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (t, 1, pg_temp.id(pb));
  insert into id values (k, t);
end $$;
create or replace function pg_temp.uji(k text, p_percobaan int, tgl date, p_status text default 'selesai', ke text default 'hst', p1 text default 'tad', p2 text default 'clv') returns void language plpgsql as $$
declare u uuid;
begin
  insert into sipintas.ujian (tugas_akhir_id, tahap, percobaan, tanggal, status) values (pg_temp.id(k), 'akhir', p_percobaan, tgl, p_status) returning id into u;
  delete from sipintas.penguji where ujian_id = u;
  insert into sipintas.penguji (ujian_id, peran, orang_id) values (u, 'ketua', pg_temp.id(ke)), (u, 'penguji1', pg_temp.id(p1)), (u, 'penguji2', pg_temp.id(p2));
end $$;
select pg_temp.mhs('andi', 'Andi Satu', '22/500001/TK/10001', 2022);            select pg_temp.uji('andi', 1, '2026-06-10');
select pg_temp.mhs('budi', 'BUDI DUA', '22/500002/TK/10002', 2022);             select pg_temp.uji('budi', 1, '2026-03-02'); select pg_temp.uji('budi', 2, '2026-08-05', 'selesai', 'hst', 'clv', 'dyn');
select pg_temp.mhs('citra', 'Citra Tiga', '21/500003/TK/10003', 2021, 'skripsi', 'seminar_akhir'); select pg_temp.uji('citra', 1, '2026-04-07', 'dibatalkan');
select pg_temp.mhs('dewi', 'Dewi Empat', '22/500004/TK/10004', 2022, 'skripsi', 'batal'); select pg_temp.uji('dewi', 1, '2026-05-05');
select pg_temp.mhs('eka', 'Eka Lima', '22/500005/TK/10005', 2022, 'skripsi', 'seminar_akhir', 'tad'); select pg_temp.uji('eka', 1, (now() at time zone 'Asia/Jakarta')::date + 30, 'dijadwalkan', 'tad', 'hst', 'clv');
select pg_temp.mhs('fajar', 'Fajar Enam', '24/500006/PTK/10006', 2024, 'tesis'); insert into sipintas.ujian (tugas_akhir_id, tahap, tanggal, status) values (pg_temp.id('fajar'), 'akhir', '2026-06-11', 'selesai');
select pg_temp.mhs('gilang', 'Gilang Tujuh', '21/500007/TK/10007', null);       select pg_temp.uji('gilang', 1, '2026-06-30');
select pg_temp.mhs('hana', 'Hana Delapan', '22/500008/TK/10008', 2022, 'skripsi', 'seminar_akhir'); select pg_temp.uji('hana', 1, null, 'dijadwalkan');
select pg_temp.mhs('indra', 'Indra Sembilan', '22/500009/TK/10009', 2022);      select pg_temp.uji('indra', 1, '2026-07-01');
select pg_temp.mhs('joko', 'Joko Sepuluh', '22/500010/TK/10010', 2022);         select pg_temp.uji('joko', 1, '2026-07-02');

-- arsip Excel rekaan
insert into sipintas.ss_arsip (tahun, no_urut, bulan, tanggal, nama, angkatan, kbk, pembimbing_kode, pembimbing_id, penguji1_kode, penguji1_id, penguji2_kode, penguji2_id, judul) values
 (2026, 1, 5, '2026-05-20', 'Andi Satu', 2022, 'FPJ', 'HST', pg_temp.id('hst'), 'TAD', pg_temp.id('tad'), 'DYN', pg_temp.id('dyn'), 'Judul Excel Andi'),
 (2026, 2, 4, '2026-04-07', 'Citra Tiga', 2021, null, 'TAD', pg_temp.id('tad'), 'HST', pg_temp.id('hst'), 'CLV', pg_temp.id('clv'), 'Judul Excel Citra'),
 (2025, 1, 12, '2025-12-09', 'Budi, Dua', 2021, 'SP', 'HST', pg_temp.id('hst'), 'CLV', pg_temp.id('clv'), 'DYN', pg_temp.id('dyn'), 'Judul Excel Budi'),
 (2023, 1, 7, null, 'Indra Sembilan', 2019, 'HID', 'XYZ', null, 'HST', pg_temp.id('hst'), 'QQQ', null, 'Judul orang lain bernama sama'),
 (2022, 1, null, null, 'Kiki Sebelas', 2018, null, 'XYZ', null, 'HST', pg_temp.id('hst'), 'TAD', pg_temp.id('tad'), null),
 (2024, 1, 12, '2025-01-02', 'Lala Duabelas', 2020, 'GIIG', 'TAD', pg_temp.id('tad'), 'HST', pg_temp.id('hst'), 'CLV', pg_temp.id('clv'), 'Lewat tahun');
insert into sipintas.ss_arsip (tahun, no_urut, bulan, nama, angkatan, kbk, pembimbing_kode, penguji1_kode, penguji2_kode, tugas_akhir_id) values (2026, 3, 7, 'J. Sepuluh', 2022, 'GGGF', 'HST', 'TAD', 'CLV', pg_temp.id('joko'));
insert into sipintas.ss_rekap (tahun, angkatan, jumlah) values (2021, 2017, 64), (2021, 2016, 21);
insert into id select 'arsip_citra', id from sipintas.ss_arsip where nama = 'Citra Tiga';

-- ---------- 1. Akses ----------
set role authenticated;
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sipintas.ss_data() -> 'baris') > 0, 'superadmin bisa membaca');
create or replace function pg_temp.semua_ditolak(siapa text) returns void language plpgsql as $$
declare s text;
begin
  foreach s in array array[$q$select sipintas.ss_data()$q$, $q$select sipintas.ss_atur_kbk(gen_random_uuid(), 'SP')$q$, $q$select sipintas.ss_atur_angkatan('[{"a":2022,"n":1}]')$q$] loop
    perform pg_temp.harus_gagal(s, siapa || ': ' || substr(s, 8, 32), '42501');
  end loop;
end $$;
select pg_temp.sebagai('triasaditya@ugm.ac.id');       select pg_temp.semua_ditolak('dosen biasa');
select pg_temp.sebagai('tendik@ugm.ac.id');            select pg_temp.semua_ditolak('tendik');
select pg_temp.sebagai('andi@mail.ugm.ac.id');         select pg_temp.semua_ditolak('mahasiswa');
select pg_temp.sebagai('orang.asing@gmail.com');       select pg_temp.semua_ditolak('akun tidak terdaftar');
reset role;
do $$ begin   -- core.eksekutif hanya ada di DB uji lengkap
  if to_regclass('core.eksekutif') is not null then
    execute $q$insert into core.eksekutif (email, jabatan, sumber) values ('herisutanta@ugm.ac.id', 'Ketua Program Studi S1', 'manual') on conflict do nothing$q$;
  end if;
end $$;
set role authenticated;
select pg_temp.sebagai('herisutanta@ugm.ac.id');       select pg_temp.semua_ditolak('pejabat (bukan superadmin)');
reset role; set role anon;
select pg_temp.sebagai(null);                          select pg_temp.semua_ditolak('anon');
reset role; set role authenticated;
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.harus_gagal('select * from sipintas.' || t, 'superadmin membaca tabel langsung: ' || t, '42501') from unnest(array['ss_arsip','ss_kbk','ss_angkatan','ss_rekap']) t;
select pg_temp.harus_gagal('update sipintas.ss_arsip set tahun = 2020', 'menulis tabel langsung', '42501');
select pg_temp.harus_gagal('select private.' || f, 'fungsi private: ' || f, '42501') from unnest(array['ss_cek()', $q$ss_kunci('a')$q$, $q$ss_kbk_lab('a')$q$, $q$ss_orang('a')$q$]) f;

-- ---------- 2. Baris dari SIPINTAS ----------
select pg_temp.cek(pg_temp.byk('Andi Satu') = 1 and pg_temp.brs('Andi Satu') ->> 's' = 'sipintas', 'mahasiswa yang ada di SIPINTAS dan Excel dihitung sekali, dari SIPINTAS');
select pg_temp.cek((select b ->> 't' = '2026-06-10' and b ->> 'th' = '2026' and b ->> 'bl' = '6' and b ->> 'j' = 'Skripsi Andi Satu' and b ->> 'a' = '2022' and b ->> 'pb' = pg_temp.id('hst')::text
  and b ->> 'p1' = pg_temp.id('tad')::text and b ->> 'p2' = pg_temp.id('clv')::text from (select pg_temp.brs('Andi Satu') b) x), 'tanggal, bulan, judul, angkatan, pembimbing, penguji dibaca dari SIPINTAS');
select pg_temp.cek((select b -> 'x' ->> 't' = '2026-05-20' and b -> 'x' ->> 'bl' = '5' and b -> 'x' ->> 'p2' = pg_temp.id('dyn')::text and not b ? 'no' from (select pg_temp.brs('Andi Satu') b) x), 'isi Excel ikut dikirim sebagai pembanding');
select pg_temp.cek((select b ->> 'k' = 'FPJ' and not b ? 'kp' from (select pg_temp.brs('Andi Satu') b) x), 'Lab/KBK diambil dari Excel');
select pg_temp.cek((select b ->> 't' = '2026-08-05' and b ->> 'p1' = pg_temp.id('clv')::text and pg_temp.byk('BUDI DUA') = 1 from (select pg_temp.brs('BUDI DUA') b) x), 'ujian ulang: hanya percobaan terakhir, dengan pengujinya');
select pg_temp.cek((select b -> 'x' ->> 'th' = '2025' and b ->> 'th' = '2026' and b -> 'x' ->> 'a' = '2021' and pg_temp.byk('Budi, Dua') = 0 from (select pg_temp.brs('BUDI DUA') b) x), 'nama beda huruf besar/tanda baca dan angkatan selisih 1 tetap dikenali; tahun mengikuti SIPINTAS');
select pg_temp.cek((select b ->> 's' = 'arsip' and b ->> 't' = '2026-04-07' and b ->> 'no' = '2' and b ->> 'pb' = pg_temp.id('tad')::text from (select pg_temp.brs('Citra Tiga') b) x), 'seminar akhir dibatalkan -> masih memakai baris Excel');
select pg_temp.cek(pg_temp.byk('Dewi Empat') = 0 and pg_temp.byk('Fajar Enam') = 0 and pg_temp.byk('Hana Delapan') = 0, 'skripsi batal, tesis, dan ujian tanpa tanggal tidak ikut');
select pg_temp.cek((select (b ->> 't')::date > (d ->> 'hari_ini')::date and (d ->> 'hari_ini')::date = (now() at time zone 'Asia/Jakarta')::date from (select pg_temp.brs('Eka Lima') b, sipintas.ss_data() d) x), 'ujian yang baru terjadwal dikirim dengan tanggalnya; hari ini memakai WIB');
select pg_temp.cek((select b ->> 'a' = '2021' and b ->> 'j' = 'Proposal Gilang Tujuh' from (select pg_temp.brs('Gilang Tujuh') b) x), 'angkatan kosong -> dari NIM; judul akhir kosong -> judul proposal');
select pg_temp.cek((select b ->> 'kp' = 'GIIG' and not b ? 'k' and not b ? 'x' from (select pg_temp.brs('Gilang Tujuh') b) x), 'Lab/KBK belum diisi -> perkiraan dari lab pembimbing, ditandai terpisah');
select pg_temp.cek((select b ->> 's' = 'sipintas' and b ->> 'k' = 'GGGF' and pg_temp.byk('J. Sepuluh') = 0 from (select pg_temp.brs('Joko Sepuluh') b) x), 'tautan tersimpan dipakai walaupun namanya berbeda');

-- ---------- 3. Baris arsip ----------
select pg_temp.cek((select count(*) = 2 and count(*) filter (where x ->> 's' = 'arsip' and x ->> 'th' = '2023' and x ->> 'a' = '2019') = 1 from jsonb_array_elements(sipintas.ss_data() -> 'baris') x where x ->> 'n' = 'Indra Sembilan'),
  'nama sama tetapi angkatan jauh berbeda = dua orang');
select pg_temp.cek((select b ->> 'pb' = 'x:XYZ' and not b ? 'bl' and not b ? 't' and not b ? 'k' and not b ? 'kp' and not b ? 'j' from (select pg_temp.brs('Kiki Sebelas') b) x), 'kode dosen tak dikenal, bulan, dan judul kosong tetap terbaca');
select pg_temp.cek((select b ->> 'th' = '2024' and b ->> 'bl' = '12' and b ->> 't' = '2025-01-02' from (select pg_temp.brs('Lala Duabelas') b) x), 'tahun & bulan statistik arsip mengikuti lembar Excel, bukan tanggalnya');
select pg_temp.cek((select count(*) filter (where x ->> 's' = 'sipintas') = 6 and count(*) filter (where x ->> 's' = 'arsip') = 4 from jsonb_array_elements(sipintas.ss_data() -> 'baris') x), 'jumlah baris: 6 dari SIPINTAS + 4 arsip');
select pg_temp.cek((select sum((x ->> 'n')::int) = 85 and count(*) = 2 from jsonb_array_elements(sipintas.ss_data() -> 'rekap') x), 'rekap tahun tanpa daftar nama');
select pg_temp.cek((select bool_and(x ? 'kode' and x ? 'gelar' and x ? 'status') and min(ord) filter (where x ->> 'kode' = 'TAD') < min(ord) filter (where x ->> 'kode' = 'HST') and min(ord) filter (where x ->> 'kode' = 'HST') < min(ord) filter (where x ->> 'kode' = 'CLV')
  from jsonb_array_elements(sipintas.ss_data() -> 'dosen') with ordinality y(x, ord)), 'daftar dosen urut masa kerja');
select pg_temp.cek((select not exists (select 1 from jsonb_array_elements(sipintas.ss_data() -> 'baris') x, jsonb_object_keys(x) k where k not in ('id','s','n','a','t','th','bl','j','pb','p1','p2','k','kp','no','x'))), 'tidak ada nilai atau data lain yang ikut terkirim');

-- ---------- 4. Menetapkan Lab/KBK ----------
select sipintas.ss_atur_kbk(pg_temp.id('gilang'), 'hid');
select pg_temp.cek((select b ->> 'k' = 'HID' and not b ? 'kp' from (select pg_temp.brs('Gilang Tujuh') b) x), 'Lab/KBK skripsi SIPINTAS ditetapkan (huruf kecil diterima)');
select sipintas.ss_atur_kbk(pg_temp.id('andi'), 'SP');
select pg_temp.cek(pg_temp.brs('Andi Satu') ->> 'k' = 'SP', 'yang ditetapkan di sini mengalahkan isi Excel');
select sipintas.ss_atur_kbk(pg_temp.id('andi'), '');
select pg_temp.cek(pg_temp.brs('Andi Satu') ->> 'k' = 'FPJ', 'dikosongkan -> kembali ke isi Excel');
select sipintas.ss_atur_kbk(pg_temp.id('arsip_citra'), 'GIIG');
select pg_temp.cek((select b ->> 'k' = 'GIIG' and b ->> 's' = 'arsip' from (select pg_temp.brs('Citra Tiga') b) x), 'Lab/KBK baris arsip ditetapkan');
select pg_temp.harus_gagal($$select sipintas.ss_atur_kbk(pg_temp.id('andi'), 'ABC')$$, 'Lab/KBK tidak dikenal', '22023');
select pg_temp.harus_gagal($$select sipintas.ss_atur_kbk(gen_random_uuid(), 'SP')$$, 'baris tidak ada', 'P0002');
select pg_temp.harus_gagal($$select sipintas.ss_atur_kbk(pg_temp.id('fajar'), 'SP')$$, 'tesis bukan skripsi', 'P0002');
select pg_temp.harus_gagal($$select sipintas.ss_atur_kbk(null, 'SP')$$, 'tanpa id', 'P0002');

-- ---------- 5. Jumlah mahasiswa per angkatan ----------
select pg_temp.cek(sipintas.ss_atur_angkatan('[{"a":2022,"n":"135","c":"  149 - 14  "},{"a":2021,"n":123}]') = 2, 'simpan dua angkatan sekaligus');
select pg_temp.cek((select sipintas.ss_data() -> 'angkatan' = '[{"a":2021,"n":123,"c":null},{"a":2022,"n":135,"c":"149 - 14"}]'::jsonb), 'jumlah & catatan tersimpan, urut angkatan');
select pg_temp.harus_gagal('select sipintas.ss_atur_angkatan(' || quote_literal(v) || ')', 'ditolak: ' || v, '22023')
  from unnest(array['[{"a":2020,"n":100},{"a":2022,"n":"banyak"}]', '[{"a":2020,"n":0}]', '[{"a":2020,"n":2001}]', '[{"a":2020,"n":-5}]', '[{"a":20,"n":5}]', '[{"n":5}]', '[]', '{}']) v;
select pg_temp.harus_gagal('select sipintas.ss_atur_angkatan(null)', 'tanpa isi', '22023');
select pg_temp.cek((select jsonb_array_length(sipintas.ss_data() -> 'angkatan') = 2), 'satu baris salah -> tidak ada yang tersimpan');
select sipintas.ss_atur_angkatan('[{"a":2022,"n":136},{"a":2021,"n":null}]');
select pg_temp.cek((select sipintas.ss_data() -> 'angkatan' = '[{"a":2022,"n":136,"c":null}]'::jsonb), 'ubah dan hapus angkatan');

-- ---------- 6. Perubahan di SIPINTAS langsung terbaca ----------
reset role;
update sipintas.ujian set status = 'selesai', tanggal = '2026-09-09' where tugas_akhir_id = pg_temp.id('citra');
update core.orang set nama = 'Andi Satu Baru' where nama = 'Andi Satu';
update sipintas.ss_arsip set tugas_akhir_id = pg_temp.id('andi') where nama = 'Andi Satu';
set role authenticated;
select pg_temp.cek((select b ->> 's' = 'sipintas' and b ->> 'bl' = '9' and b ->> 'k' = 'GIIG' and pg_temp.byk('Citra Tiga') = 1 from (select pg_temp.brs('Citra Tiga') b) x), 'begitu seminar akhir bertanggal di SIPINTAS, baris Excel digantikan; Lab/KBK-nya terbawa');
select pg_temp.cek((select b ->> 'k' = 'FPJ' and b -> 'x' ->> 'bl' = '5' from (select pg_temp.brs('Andi Satu Baru') b) x), 'nama diganti di SIPINTAS -> tetap terhubung lewat tautan');
reset role;
delete from sipintas.tugas_akhir where id = pg_temp.id('gilang');
select pg_temp.cek((select count(*) = 0 from sipintas.ss_kbk where tugas_akhir_id = pg_temp.id('gilang')), 'skripsi dihapus -> Lab/KBK-nya ikut terhapus');
delete from sipintas.tugas_akhir where id = pg_temp.id('joko');
set role authenticated;
select pg_temp.cek((select b ->> 's' = 'arsip' from (select pg_temp.brs('J. Sepuluh') b) x), 'skripsi dihapus -> baris Excel dipakai lagi');

reset role;
with o as (insert into core.orang (nama, aktif) values ('Xaverius Yusuf Zain', false) returning id) insert into core.dosen (orang_id, kode_dosen, nama_gelar, status) select id, 'XYZ', 'Ir. Xaverius Yusuf Zain', 'Pensiun' from o;
set role authenticated;
select pg_temp.cek((select x ->> 'nama' = 'Xaverius Yusuf Zain' and x ->> 'status' = 'Pensiun' from jsonb_array_elements(sipintas.ss_data() -> 'dosen') x where x ->> 'id' = pg_temp.brs('Kiki Sebelas') ->> 'pb'),
  'dosen dengan kode itu ditambahkan di Pengguna & Akses -> arsip langsung menampilkan namanya');

-- ---------- 7. Audit ----------
reset role;
select pg_temp.cek((select count(*) >= 3 and bool_and(aktor_email = 'calvin.wijaya@mail.ugm.ac.id') from core.audit_log where skema = 'sipintas' and tabel in ('ss_kbk', 'ss_angkatan') and aksi in ('INSERT', 'UPDATE')), 'perubahan Lab/KBK & jumlah mahasiswa tercatat di audit beserta pelakunya');
select pg_temp.cek((select count(*) = 1 from core.audit_log where tabel = 'ss_arsip' and aksi = 'UPDATE' and data_baru ->> 'kbk' = 'GIIG'), 'perubahan Lab/KBK arsip tercatat di audit');
\o
\echo LULUS
