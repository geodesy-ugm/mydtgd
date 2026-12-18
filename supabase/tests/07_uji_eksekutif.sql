-- =====================================================================
-- Uji Dashboard Eksekutif + status bimbingan + impor bimbingan (migrasi 20261122000400).
-- DB uji: db_lengkap.sh + migrasi 1122_0100..0300 + 1122_0400. Berhenti pada kegagalan pertama.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', case when e is null then '' else json_build_object('email', e)::text end, false) $$;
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
grant execute on all functions in schema pg_temp to authenticated, anon;

-- token webhook dibuat superadmin (tabel tes untuk menyimpan token polos)
create temp table tok (t text);
grant all on tok to authenticated, anon;
set role authenticated;

-- ---------- 1. Token & sinkron ----------
select pg_temp.sebagai('triasaditya@ugm.ac.id');
select pg_temp.harus_gagal('select sipintas.eks_buat_token()', 'non-superadmin membuat token');
select pg_temp.harus_gagal('select sipintas.eks_status()', 'non-superadmin melihat status sinkron');
select pg_temp.harus_gagal('select sipintas.eks_data()', 'dosen belum eksekutif membuka data dashboard');
select pg_temp.cek((sipintas.saya() ->> 'eksekutif')::boolean = false, 'saya(): eksekutif=false sebelum sinkron');

select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
insert into tok select sipintas.eks_buat_token();
select pg_temp.cek((sipintas.saya() ->> 'eksekutif')::boolean and sipintas.saya() ->> 'jabatan' = 'Superadmin', 'superadmin otomatis eksekutif');
select pg_temp.cek((sipintas.eks_status() ->> 'token_ada')::boolean, 'status: token ada');

reset role; set role anon;
select pg_temp.sebagai(null);
select pg_temp.harus_gagal($$select gerbang.eks_sinkron('eks_salah', '[]')$$, 'token salah');
select pg_temp.harus_gagal($$select gerbang.eks_sinkron((select t from tok), '{"a":1}')$$, 'daftar bukan array');
select pg_temp.harus_gagal('select count(*) from core.eksekutif', 'anon membaca core.eksekutif');
select pg_temp.cek((
  select r ->> 'jumlah' = '8' and r ->> 'ditambah' = '8' and r -> 'tidak_terdaftar' = '["bukan.dosen@ugm.ac.id"]'::jsonb
     and jsonb_array_length(r -> 'peringatan') = 2
  from (select gerbang.eks_sinkron((select t from tok), $j$[
    {"email":"TriasAditya@ugm.ac.id ","jabatan":"Ketua Departemen","berlaku_sampai":"2026-12-31"},
    {"email":"ruliandaru@ugm.ac.id","jabatan":"Ketua Departemen (mulai Des 2026)","berlaku_sampai":""},
    {"email":"dwilestari@ugm.ac.id","jabatan":"Sekretaris Departemen"},
    {"email":"herisutanta@ugm.ac.id","jabatan":"Ketua Program Studi S1"},
    {"email":"cecep.pratama@ugm.ac.id","jabatan":"Sekretaris Program Studi S1"},
    {"email":"madeandi@ugm.ac.id","jabatan":"Ketua Program Studi S2","berlaku_sampai":"31/12/2030"},
    {"email":"purnamabs@ugm.ac.id","jabatan":"Ketua Program Studi S3"},
    {"email":"bukan.dosen@ugm.ac.id","jabatan":"Uji"},
    {"email":"bukan-email","jabatan":"x"}]$j$::jsonb) r) s),
  'sinkron: 8 pejabat (email dinormalkan), 1 tidak terdaftar, email & tanggal salah jadi peringatan');
select pg_temp.cek((select (r ->> 'ditambah')::int + (r ->> 'diubah')::int + (r ->> 'dihapus')::int = 0
  from (select gerbang.eks_sinkron((select t from tok), $j$[
    {"email":"triasaditya@ugm.ac.id","jabatan":"Ketua Departemen","berlaku_sampai":"2026-12-31"},
    {"email":"ruliandaru@ugm.ac.id","jabatan":"Ketua Departemen (mulai Des 2026)"},
    {"email":"dwilestari@ugm.ac.id","jabatan":"Sekretaris Departemen"},
    {"email":"herisutanta@ugm.ac.id","jabatan":"Ketua Program Studi S1"},
    {"email":"cecep.pratama@ugm.ac.id","jabatan":"Sekretaris Program Studi S1"},
    {"email":"madeandi@ugm.ac.id","jabatan":"Ketua Program Studi S2"},
    {"email":"purnamabs@ugm.ac.id","jabatan":"Ketua Program Studi S3"},
    {"email":"bukan.dosen@ugm.ac.id","jabatan":"Uji"}]$j$::jsonb) r) s),
  'sinkron ulang tanpa perubahan: tidak ada baris tersentuh (audit tidak bising)');
-- hapus: ruliandaru & bukan.dosen keluar dari daftar
select pg_temp.cek((select (r ->> 'dihapus')::int = 2
  from (select gerbang.eks_sinkron((select t from tok), $j$[
    {"email":"triasaditya@ugm.ac.id","jabatan":"Ketua Departemen","berlaku_sampai":"2026-12-31"},
    {"email":"dwilestari@ugm.ac.id","jabatan":"Sekretaris Departemen"},
    {"email":"herisutanta@ugm.ac.id","jabatan":"Ketua Program Studi S1"},
    {"email":"cecep.pratama@ugm.ac.id","jabatan":"Sekretaris Program Studi S1"},
    {"email":"madeandi@ugm.ac.id","jabatan":"Ketua Program Studi S2"},
    {"email":"purnamabs@ugm.ac.id","jabatan":"Ketua Program Studi S3"}]$j$::jsonb) r) s),
  'baris yang dihapus dari sheet ikut terhapus');

reset role; set role authenticated;
select pg_temp.sebagai('triasaditya@ugm.ac.id');
select pg_temp.cek((sipintas.saya() ->> 'eksekutif')::boolean and sipintas.saya() ->> 'jabatan' = 'Ketua Departemen', 'Ketua Departemen: eksekutif + jabatan');
select pg_temp.cek((select count(*) from core.eksekutif) = 0, 'eksekutif biasa tidak membaca tabel core.eksekutif (superadmin saja)');
select pg_temp.cek(jsonb_array_length(sipintas.eks_data() -> 'ta') = 218, 'eks_data: semua 218 tugas akhir (156 skripsi + 61 tesis + 1 disertasi), walau RLS dosen biasa membatasi');
select pg_temp.cek(not exists (select 1 from jsonb_array_elements(sipintas.eks_data() -> 'ta') e where e ? 'nilai' or e ? 'nilai_akhir'),
  'eks_data tanpa nilai');
select pg_temp.cek(jsonb_array_length(sipintas.eks_data() -> 'kp') = 55 and jsonb_array_length(sipintas.eks_data() -> 'prgg') > 0
              and jsonb_array_length(sipintas.eks_data() -> 'kk') > 0, 'eks_data memuat KP (55 kelompok berpembimbing), PRGG, KK');
-- penguji: ketua skripsi (= pembimbing) tidak dihitung sebagai beban menguji
select pg_temp.cek((select max(jsonb_array_length(u -> 'g')) from jsonb_array_elements(sipintas.eks_data() -> 'uji') u
                    where u ->> 'j' = 'skripsi') <= 2, 'menguji skripsi: maks. 2 penguji (ketua/pembimbing tidak ikut dihitung)');
select pg_temp.cek((select e ->> 'm' = '2026-01-19' and e ->> 's' = '2026-02-19' from jsonb_array_elements(sipintas.eks_data() -> 'kp') e
                    where e ->> 'pid' = '2025/2026' and e ->> 'k' = '1'), 'KP: rentang dari tanggal kelompok (kel. 1: 19 Jan – 19 Feb 2026)');
select pg_temp.cek((select bool_and(e ->> 'm' = '2025-08-01' and e ->> 's' = '2026-01-31') from jsonb_array_elements(sipintas.eks_data() -> 'prgg') e
                    where e ->> 'pid' = '2025/2026'), 'PRGG 2025/2026 (semester gasal) → 1 Agu 2025 – 31 Jan 2026');
select pg_temp.cek((select bool_and(e ->> 'm' = '2025-08-01' and e ->> 's' = '2026-01-31') from jsonb_array_elements(sipintas.eks_data() -> 'kk') e
                    where e ->> 'pid' = '2025/2026'), 'KK 2025/2026 (mulai 24 Des 2025) → semester gasal saja');

select pg_temp.sebagai('ruliandaru@ugm.ac.id');
select pg_temp.harus_gagal('select sipintas.eks_data()', 'pejabat yang sudah dihapus dari sheet');
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.harus_gagal('select sipintas.eks_data()', 'admin skripsi (bukan pejabat)');
reset role;
update core.eksekutif set berlaku_sampai = current_date - 1 where email = 'dwilestari@ugm.ac.id';
set role authenticated;
select pg_temp.sebagai('dwilestari@ugm.ac.id');
select pg_temp.harus_gagal('select sipintas.eks_data()', 'masa jabatan sudah berakhir (berlaku_sampai lewat)');
select pg_temp.cek((sipintas.saya() ->> 'eksekutif')::boolean = false, 'saya(): eksekutif=false setelah berlaku_sampai lewat');
reset role;
update core.eksekutif set berlaku_sampai = null where email = 'dwilestari@ugm.ac.id';
set role authenticated;

select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((select jsonb_array_length(s -> 'daftar') = 6 and (s ->> 'jumlah')::int = 6 and s ->> 'terakhir_at' is not null
                    from (select sipintas.eks_status() s) x), 'status sinkron: 6 pejabat, waktu sinkron tercatat');

-- ---------- 2. Status bimbingan & tanggal otomatis ----------
select pg_temp.sebagai('helmy@ugm.ac.id');
select pg_temp.cek((select count(*) from sipintas.tugas_akhir where tanggal_mulai is null) = 0
              and (select count(*) from sipintas.tugas_akhir where status = 'selesai' and tanggal_selesai is null) = 0,
  'isi data lama: semua punya tanggal_mulai, semua selesai punya tanggal_selesai');

-- impor bimbingan: pratinjau dengan galat
select pg_temp.cek((select jsonb_array_length(r -> 'galat') = 5 and not (r ->> 'disimpan')::boolean
  from (select sipintas.impor_bimbingan('skripsi', $j$[
    {"nim":"23/512345/TK/56001","nama":"Mhs Uji Satu","email":"mhs.uji1@mail.ugm.ac.id","pembimbing1":"TAD","pembimbing2":"hst","judul":"Judul A","tanggal_mulai":"2026-09-01"},
    {"nim":"23512346TK56002","nama":"Mhs Uji Dua","pembimbing1":"herisutanta@ugm.ac.id"},
    {"nim":"23/512345/TK/56001","nama":"Dobel","pembimbing1":"TAD"},
    {"nim":"bukan nim","pembimbing1":"TAD"},
    {"nim":"23/512347/TK/56003","nama":"Tanpa Pembimbing"},
    {"nim":"23/512348/TK/56004","nama":"Kode Salah","pembimbing1":"ZZZ"},
    {"nim":"23/512349/TK/56005","nama":"Tanggal Salah","pembimbing1":"TAD","tanggal_mulai":"2026-13-40"}]$j$::jsonb, true) r) s),
  'impor bimbingan: 5 galat (NIM dobel, NIM tidak valid, tanpa pembimbing, kode salah, tanggal salah) → tidak disimpan');
select pg_temp.cek((select count(*) from core.mahasiswa where nim like '23/51234_/TK/5600_') = 0, 'tidak ada yang tersimpan saat ada galat');
select pg_temp.harus_gagal($$select sipintas.impor_bimbingan('tesis', '[{"nim":"24/512345/PTK/16001","nama":"x","pembimbing1":"TAD"}]', true)$$,
  'admin skripsi mengimpor bimbingan tesis');

select pg_temp.cek((select (r ->> 'disimpan')::boolean and r -> 'ringkasan' ->> 'baru' = '2' and r -> 'ringkasan' ->> 'mahasiswa_baru' = '2'
  from (select sipintas.impor_bimbingan('skripsi', $j$[
    {"nim":"23/512345/TK/56001","nama":"Mhs Uji Satu","email":"mhs.uji1@mail.ugm.ac.id","pembimbing1":"TAD","pembimbing2":"hst","judul":"Judul A","tanggal_mulai":"2026-09-01"},
    {"nim":"23512346TK56002","nama":"Mhs Uji Dua","pembimbing1":"herisutanta@ugm.ac.id"}]$j$::jsonb, true) r) s),
  'impor bimbingan: 2 skripsi baru (status bimbingan) + 2 mahasiswa baru');
select pg_temp.cek((select t.status = 'bimbingan' and t.tanggal_mulai = '2026-09-01' and t.judul_proposal = 'Judul A'
                      and (select count(*) from sipintas.pembimbing p where p.tugas_akhir_id = t.id) = 2
                    from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '23/512345/TK/56001'),
  'bimbingan tersimpan: status, tanggal mulai, judul, 2 pembimbing');
select pg_temp.cek((select t.tanggal_mulai = current_date and m.angkatan = 2023 from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id
                    where m.nim = '23/512346/TK/56002'), 'tanpa tanggal mulai → hari ini; NIM tanpa garis miring dinormalkan; angkatan dari NIM');
-- impor ulang: perbarui pembimbing
select pg_temp.cek((select jsonb_array_length(r -> 'galat') = 1 from (select sipintas.impor_bimbingan('skripsi',
    '[{"nim":"23/512346/TK/56002","pembimbing1":"PBS","tanggal_mulai":"15/08/2026"}]'::jsonb, false) r) s),
  'server hanya menerima tanggal ISO (frontend mengubah DD/MM/YYYY ke ISO)');
select pg_temp.cek((select r -> 'ringkasan' ->> 'diperbarui' = '1' and (r ->> 'disimpan')::boolean from (select sipintas.impor_bimbingan('skripsi',
    '[{"nim":"23/512346/TK/56002","pembimbing1":"PBS","tanggal_mulai":"2026-08-15"}]'::jsonb, true) r) s),
  'impor ulang bimbingan yang belum ujian → pembimbing & tanggal diperbarui');
select pg_temp.cek((select p.orang_id = (select orang_id from core.dosen where kode_dosen = 'PBS') from sipintas.pembimbing p
                    join sipintas.tugas_akhir t on t.id = p.tugas_akhir_id join core.mahasiswa m on m.orang_id = t.mahasiswa_id
                    where m.nim = '23/512346/TK/56002' and p.urutan = 1), 'pembimbing utama diganti PBS');

-- ujian pertama → status maju ke seminar_proposal; tanggal ujian lebih awal menggeser tanggal_mulai
insert into sipintas.ujian (tugas_akhir_id, tahap, tanggal)
select t.id, 'proposal', date '2026-08-20' from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '23/512345/TK/56001';
select pg_temp.cek((select t.status = 'seminar_proposal' and t.tanggal_mulai = '2026-08-20' from sipintas.tugas_akhir t
                    join core.mahasiswa m on m.orang_id = t.mahasiswa_id where m.nim = '23/512345/TK/56001'),
  'jadwal proposal dibuat → status bimbingan maju ke Seminar Proposal; tanggal_mulai ikut tanggal ujian (lebih awal)');
select pg_temp.cek((select r -> 'ringkasan' ->> 'dilewati' = '1' from (select sipintas.impor_bimbingan('skripsi',
    '[{"nim":"23/512345/TK/56001","pembimbing1":"PBS"}]'::jsonb, true) r) s),
  'impor bimbingan untuk skripsi yang sudah berjalan → dilewati');
-- selesai → tanggal_selesai otomatis; kembali berjalan → dikosongkan
update sipintas.tugas_akhir t set status = 'selesai' from core.mahasiswa m where m.orang_id = t.mahasiswa_id and m.nim = '23/512345/TK/56001';
select pg_temp.cek((select t.tanggal_selesai = '2026-08-20' from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id
                    where m.nim = '23/512345/TK/56001'), 'status selesai → tanggal_selesai = tanggal ujian terakhir');
update sipintas.tugas_akhir t set status = 'revisi_proposal' from core.mahasiswa m where m.orang_id = t.mahasiswa_id and m.nim = '23/512345/TK/56001';
select pg_temp.cek((select t.tanggal_selesai is null from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id
                    where m.nim = '23/512345/TK/56001'), 'kembali berjalan → tanggal_selesai dikosongkan');
select pg_temp.harus_gagal($$update sipintas.tugas_akhir t set tanggal_selesai = '2020-01-01', status = 'selesai' from core.mahasiswa m
  where m.orang_id = t.mahasiswa_id and m.nim = '23/512345/TK/56001'$$, 'tanggal selesai sebelum tanggal mulai');
select pg_temp.cek((select count(*) from sipintas.v_ta where status = 'bimbingan') = 1
              and (select tanggal_mulai from sipintas.v_ta where nim = '23/512346/TK/56002') = '2026-08-15',
  'v_ta memuat status bimbingan & tanggal_mulai');
-- disertasi boleh bimbingan; tesis/skripsi tidak boleh status disertasi
select pg_temp.harus_gagal($$update sipintas.tugas_akhir t set status = 'komprehensif' from core.mahasiswa m
  where m.orang_id = t.mahasiswa_id and m.nim = '23/512346/TK/56002'$$, 'status disertasi pada skripsi');

reset role;
\echo LULUS uji eksekutif
