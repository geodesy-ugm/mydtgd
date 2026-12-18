-- Uji Dashboard Eksekutif Sistem Asisten + pemeriksa logbook. Jalankan pada DB SEGAR:
--   bash supabase/tests/db_sistemasisten.sh
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/data_sistemasisten/eksekutif_uji.sql
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/15c_uji_sistemasisten_eksekutif.sql
\set QUIET on
set client_min_messages = notice;

create or replace procedure public.sebagai(p_email text) language plpgsql as $$
begin perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false); end $$;
create or replace function public.harus_gagal(p_sql text, p_pesan text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm not ilike '%' || p_pesan || '%' then raise exception 'Pesan berbeda untuk [%]: % (diharapkan: %)', p_sql, sqlerrm, p_pesan; end if;
    raise notice 'OK ditolak: % → %', left(p_sql, 70), left(sqlerrm, 110);
    return;
  end;
  raise exception 'Seharusnya gagal: %', p_sql;
end $$;
drop routine if exists public.ok(boolean, text);
create or replace function public.ok(p boolean, p_teks text) returns void language plpgsql as $$
begin if not coalesce(p, false) then raise exception 'GAGAL: %', p_teks; end if; raise notice 'OK %', p_teks; end $$;
create or replace function public.uji_pid(p_email text, p_kode text default null) returns uuid language sql stable security definer as $$
  select d.id from sistemasisten.pendaftaran d join core.orang o on o.id = d.orang_id join sistemasisten.kelas k on k.id = d.kelas_id
  join sistemasisten.periode p on p.id = k.periode_id and p.aktif where o.email = p_email and d.status = 'diterima'
  and (p_kode is null or k.kode_mk = p_kode) limit 1 $$;
create or replace function public.uji_periode(p text) returns uuid language sql stable security definer as $$ select id from sistemasisten.periode where nama = p $$;
grant execute on function public.harus_gagal(text, text), public.ok(boolean, text), public.uji_pid(text, text), public.uji_periode(text) to authenticated;
grant execute on procedure public.sebagai(text) to authenticated;

-- ======================================================== 1. masa kuliah & target
select ok((select kuliah_mulai = date '2026-02-09' and kuliah_selesai = date '2026-06-05' from sistemasisten.periode where nama = 'Genap 25/26'),
          'masa kuliah Genap 25/26 = 9 Feb – 5 Jun 2026');
insert into sistemasisten.periode (nama) values ('Gasal 27/28');
select ok((select kuliah_mulai = date '2027-08-18' and kuliah_selesai = date '2027-12-04' from sistemasisten.periode where nama = 'Gasal 27/28'),
          'periode baru otomatis berisi masa kuliah bawaan (18 Agu – 4 Des)');
delete from sistemasisten.periode where nama = 'Gasal 27/28';
select ok((select target_pertemuan from sistemasisten.pengaturan) = 14, 'target pertemuan bawaan 14');

set role authenticated;

-- ======================================================== 2. hak akses
call sebagai('herisutanta@ugm.ac.id');
select ok(not (sistemasisten.saya() ->> 'eksekutif')::boolean, 'dosen biasa: bukan pejabat');
select harus_gagal('select sistemasisten.eks_data()', 'hanya untuk superadmin dan pejabat');
select harus_gagal(format('select sistemasisten.eks_logbook(%L)', uji_pid('eks.a2@mail.ugm.ac.id')), 'hanya untuk superadmin dan pejabat');
select harus_gagal(format($$select sistemasisten.eks_catat(%L, 'wajar')$$, uji_pid('eks.a2@mail.ugm.ac.id')), 'hanya untuk superadmin dan pejabat');
select harus_gagal(format($$select sistemasisten.atur_masa_kuliah(%L, '2026-08-18', '2026-12-04')$$, uji_periode('Gasal 26/27')), 'Hanya admin Sistem Asisten atau pejabat');
call sebagai('nuri_ana@ugm.ac.id');
select harus_gagal('select sistemasisten.eks_data()', 'hanya untuk superadmin dan pejabat');
call sebagai('mhs.satu@mail.ugm.ac.id');
select harus_gagal('select sistemasisten.eks_data()', 'hanya untuk superadmin dan pejabat');
call sebagai('ruliandaru@ugm.ac.id');
select harus_gagal('select sistemasisten.eks_data()', 'hanya untuk superadmin dan pejabat');   -- masa jabatan sudah berakhir
call sebagai('tendik.lain@ugm.ac.id');
select ok((select x ->> 'level' = 'pengguna' and (x ->> 'eksekutif')::boolean and x ->> 'jabatan' = 'Kepala Tata Usaha (uji)' from (select sistemasisten.saya() x) y),
          'pejabat tanpa akses lain tetap bisa membuka Sistem Asisten (level pengguna)');
select ok(jsonb_typeof(sistemasisten.eks_data() -> 'asisten') = 'array', 'pejabat non-dosen membuka dashboard');
call sebagai('calvin.wijaya@mail.ugm.ac.id');
select ok((sistemasisten.saya() ->> 'eksekutif')::boolean, 'superadmin = pejabat');

-- ======================================================== 3. ringkasan kebutuhan & pendaftaran
call sebagai('dwilestari@ugm.ac.id');
select ok((sistemasisten.saya() ->> 'jabatan') = 'Sekretaris Departemen', 'saya(): jabatan pejabat');
select set_config('uji.d', sistemasisten.eks_data()::text, false);
select ok((current_setting('uji.d')::jsonb -> 'periode' ->> 'nama') = 'Gasal 26/27' and (current_setting('uji.d')::jsonb -> 'periode' ->> 'minggu_berjalan')::int = 15
          and (current_setting('uji.d')::jsonb -> 'periode' ->> 'minggu_total')::int = 16, 'konteks periode: minggu ke-15 dari 16');
select ok(jsonb_array_length(current_setting('uji.d')::jsonb -> 'kelas') = 12, 'kelas periode aktif: 8 + 4 rekaan');
select ok((select (k ->> 'diterima')::int = 4 and (k ->> 'ditolak')::int = 1 from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'kelas') k
           where k ->> 'kode_mk' = 'TKGD262301' and k ->> 'kelas' = 'A'), 'per kelas: diterima & ditolak');
select ok((select (k ->> 'ditolak_otomatis')::int = 1 from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'kelas') k
           where k ->> 'kode_mk' = 'TKGD262301' and k ->> 'kelas' = 'B'), 'per kelas: ditolak otomatis dipisah');
select ok((select (k ->> 'diterima')::int + (k ->> 'menunggu')::int + (k ->> 'ditolak')::int = 0 from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'kelas') k
           where k ->> 'kode_mk' = 'UNKU260001'), 'MK tanpa pendaftar terdeteksi');
select ok((current_setting('uji.d')::jsonb ->> 'pendaftar_unik')::int > (current_setting('uji.d')::jsonb ->> 'diterima_unik')::int, 'pendaftar unik > diterima unik');
select ok(jsonb_array_length(current_setting('uji.d')::jsonb -> 'asisten') = 13, '13 asisten diterima dianalisis');

-- ======================================================== 4. pemeriksa logbook
create or replace function pg_temp.a(p_nama text) returns jsonb language sql as $$
  select x from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'asisten') x where x ->> 'nama' = p_nama $$;
create or replace function pg_temp.punya(p_nama text, p_kode text) returns boolean language sql as $$
  select exists (select 1 from jsonb_array_elements(pg_temp.a(p_nama) -> 'temuan') t where t ->> 'kode' = p_kode) $$;
create or replace function pg_temp.bobot(p_nama text, p_kode text) returns int language sql as $$
  select (t ->> 'bobot')::int from jsonb_array_elements(pg_temp.a(p_nama) -> 'temuan') t where t ->> 'kode' = p_kode $$;
select ok((current_setting('uji.d')::jsonb -> 'periode' ->> 'harapan')::int = 12 and (current_setting('uji.d')::jsonb -> 'periode' ->> 'minggu_kuliah_lewat')::int = 12,
          'minggu 15: 12 minggu kuliah sudah lewat (UTS minggu 8–9 tidak dihitung) → harapan 12');
select ok(pg_temp.a('Asisten Rajin') ->> 'status' = 'wajar' and pg_temp.a('Asisten Rajin') ->> 'kelengkapan' = 'sesuai'
          and pg_temp.a('Asisten Rajin') ->> 'ketertiban' = 'tertib' and (pg_temp.a('Asisten Rajin') ->> 'minggu_tertib')::int = 12
          and jsonb_array_length(pg_temp.a('Asisten Rajin') -> 'temuan') = 0,
          'praktikum tiap minggu kuliah, diisi tepat waktu → wajar, tertib 12/12, sesuai target');
select ok(pg_temp.a('Asisten Tumpuk Tengah') ->> 'status' = 'wajar' and pg_temp.bobot('Asisten Tumpuk Tengah', 'menumpuk_tengah') = 0
          and pg_temp.a('Asisten Tumpuk Tengah') ->> 'ketertiban' = 'tertib' and (pg_temp.a('Asisten Tumpuk Tengah') ->> 'minggu_tertib')::int = 10,
          'pertemuan 3–5 diisi di minggu 5 lalu tertib → diperbolehkan (catatan saja), tertib 10/12');
select ok(pg_temp.a('Asisten Kumpul Sehari') ->> 'status' = 'mencurigakan' and pg_temp.bobot('Asisten Kumpul Sehari', 'menumpuk_akhir') = 3
          and (pg_temp.a('Asisten Kumpul Sehari') ->> 'tumpuk_akhir')::int = 4 and pg_temp.a('Asisten Kumpul Sehari') ->> 'ketertiban' = 'kurang'
          and pg_temp.a('Asisten Kumpul Sehari') ->> 'kelengkapan' = 'sangat_kurang',
          '5 log satu tanggal di akhir semester (pola gambar) → menumpuk di akhir, mencurigakan');
select ok(pg_temp.a('Asisten Sistem Lama') ->> 'status' = 'mencurigakan' and pg_temp.bobot('Asisten Sistem Lama', 'menumpuk_akhir') = 3
          and (pg_temp.a('Asisten Sistem Lama') ->> 'tumpuk_akhir')::int >= 11 and (pg_temp.a('Asisten Sistem Lama') ->> 'waktu_isi_diketahui')::int = 12,
          'data impor: Log-ID bercap waktu → log susulan di akhir semester terdeteksi');
select ok(pg_temp.a('Asisten Isi Di Muka') ->> 'status' = 'mencurigakan' and pg_temp.bobot('Asisten Isi Di Muka', 'diisi_di_muka') = 3
          and (pg_temp.a('Asisten Isi Di Muka') ->> 'di_muka')::int = 5 and pg_temp.a('Asisten Isi Di Muka') ->> 'ketertiban' = 'cukup',
          'mengisi pertemuan yang belum terjadi → mencurigakan; log di muka tidak dihitung tertib');
select ok(pg_temp.a('Tutor Fleksibel') ->> 'status' = 'wajar' and pg_temp.a('Tutor Fleksibel') ->> 'ketertiban' = 'tertib',
          'tutor beberapa kali seminggu → wajar & tertib');
select ok(pg_temp.a('Asisten Jarak Rapat') ->> 'status' = 'wajar' and pg_temp.bobot('Asisten Jarak Rapat', 'jarak_rapat') = 0
          and pg_temp.bobot('Asisten Jarak Rapat', 'jeda_panjang') = 0 and pg_temp.a('Asisten Jarak Rapat') ->> 'ketertiban' = 'cukup'
          and pg_temp.a('Asisten Jarak Rapat') ->> 'kelengkapan' = 'kurang',
          'jarak rapat & jeda hanya catatan; ketertiban cukup (8/12)');
select ok(pg_temp.a('Tutor Materi Sama') ->> 'status' = 'perlu_dicek' and pg_temp.bobot('Tutor Materi Sama', 'isian_berulang') = 1,
          'materi & tautan dokumentasi sama → isian berulang (perlu dicek)');
select ok(pg_temp.a('Asisten Belum Mengisi') ->> 'status' = 'belum' and pg_temp.a('Asisten Belum Mengisi') ->> 'ketertiban' = 'belum', 'tanpa log → belum mengisi');
select ok((select (x ->> 'skor')::int from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'asisten') with ordinality t(x, n) where n = 1)
          = (select max((x ->> 'skor')::int) from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'asisten') x), 'asisten diurutkan dari skor tertinggi');
select ok((select sum((w ->> 'kegiatan')::int) from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'mingguan') w)
          = (select sum((x ->> 'jumlah_log')::int) from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'asisten') x),
          'grafik mingguan: total log per tanggal kegiatan = total log asisten');
select ok((select (w ->> 'diisi')::int from jsonb_array_elements(current_setting('uji.d')::jsonb -> 'mingguan') w where (w ->> 'minggu')::int = 15) >= 17,
          'grafik mingguan: lonjakan pengisian di minggu ke-15');
select ok(jsonb_array_length(current_setting('uji.d')::jsonb -> 'tren') = 2, 'tren antar-periode');

-- ======================================================== 5. rincian logbook bertanda
select ok((select count(*) filter (where l -> 'tanda' ? 'menumpuk_akhir') = 4 and count(*) = 5
           from jsonb_array_elements(sistemasisten.eks_logbook(uji_pid('eks.a2@mail.ugm.ac.id')) -> 'logbook') l), 'rincian: 4 dari 5 log ditandai susulan akhir semester');
select ok((select count(*) filter (where l -> 'tanda' ? 'menumpuk_tengah') = 2 and count(*) filter (where l -> 'tanda' ? 'menumpuk_akhir') = 0
           from jsonb_array_elements(sistemasisten.eks_logbook(uji_pid('eks.a11@mail.ugm.ac.id')) -> 'logbook') l), 'rincian: susulan tengah semester ditandai catatan');
select ok((select count(*) filter (where l -> 'tanda' ? 'diisi_di_muka') = 5 from jsonb_array_elements(sistemasisten.eks_logbook(uji_pid('eks.a3@mail.ugm.ac.id')) -> 'logbook') l),
          'rincian: 5 log diisi di muka');
select ok((select bool_and(jsonb_array_length(l -> 'tanda') = 0) from jsonb_array_elements(sistemasisten.eks_logbook(uji_pid('eks.a1@mail.ugm.ac.id')) -> 'logbook') l),
          'rincian: log asisten wajar tanpa tanda');
select ok((sistemasisten.eks_logbook(uji_pid('eks.a2@mail.ugm.ac.id')) -> 'hasil' ->> 'status') = 'mencurigakan', 'rincian: hasil pemeriksa ikut');

-- ======================================================== 6. catatan tindak lanjut
select ok((sistemasisten.eks_catat(uji_pid('eks.a2@mail.ugm.ac.id'), 'dikonfirmasi', 'Sudah dipanggil Sekprodi') ->> 'status') = 'dikonfirmasi', 'catat: dikonfirmasi');
select ok((select x -> 'catatan' ->> 'oleh' = 'Dwi Lestari' from jsonb_array_elements(sistemasisten.eks_data() -> 'asisten') x where x ->> 'nama' = 'Asisten Kumpul Sehari'),
          'catatan tampil di dashboard beserta pencatat');
select ok((sistemasisten.eks_catat(uji_pid('eks.a2@mail.ugm.ac.id'), 'ditindaklanjuti', null) ->> 'catatan') is null, 'catat: ubah status');
select harus_gagal(format($$select sistemasisten.eks_catat(%L, 'bohong')$$, uji_pid('eks.a2@mail.ugm.ac.id')), 'tidak dikenal');
select sistemasisten.eks_catat(uji_pid('eks.a2@mail.ugm.ac.id'), null);
select ok((sistemasisten.eks_logbook(uji_pid('eks.a2@mail.ugm.ac.id')) -> 'catatan') = 'null'::jsonb, 'catat: hapus');

-- ======================================================== 7. masa kuliah & target
select harus_gagal(format($$select sistemasisten.atur_masa_kuliah(%L, '2026-08-18', '2026-08-30')$$, uji_periode('Genap 25/26')), '4–30 minggu');
select ok((sistemasisten.atur_masa_kuliah(uji_periode('Genap 25/26'), '2026-02-09', '2026-06-05') ->> 'minggu_total')::int = 17, 'pejabat mengubah masa kuliah');
call sebagai('nuri_ana@ugm.ac.id');
select ok((sistemasisten.atur_masa_kuliah(uji_periode('Genap 25/26'), '2026-02-09', '2026-06-05') ->> 'selesai')::boolean, 'admin Sistem Asisten mengubah masa kuliah');
select ok((sistemasisten.simpan_pengaturan('{"target_pertemuan": 10}') ->> 'target_pertemuan')::int = 10, 'admin mengubah target pertemuan');
select ok((select x ->> 'minggu_uts' = '[8, 9]' and (x ->> 'minggu_akhir')::int = 3
           from (select sistemasisten.simpan_pengaturan('{"minggu_uts": "9, 8", "minggu_akhir": 3}') x) y), 'admin mengatur minggu UTS & jendela akhir');
select harus_gagal($$select sistemasisten.simpan_pengaturan('{"minggu_akhir": 9}')$$, 'akhir semester 1–6 minggu');
select ok((sistemasisten.referensi() -> 'pengaturan' ->> 'target_pertemuan')::int = 10 and (sistemasisten.referensi() -> 'pengaturan' ->> 'minggu_uts') = '8, 9',
          'referensi: target pertemuan & minggu UTS');
select harus_gagal($$select sistemasisten.simpan_pengaturan('{"target_pertemuan": 0}')$$, 'target pertemuan 1–30');
select ok((select (p ->> 'kuliah_mulai') is not null from jsonb_array_elements(sistemasisten.referensi() -> 'periode') p limit 1), 'referensi: masa kuliah per periode');
call sebagai('dwilestari@ugm.ac.id');
select ok((select (x ->> 'harapan')::int = 10 from jsonb_array_elements(sistemasisten.eks_data() -> 'asisten') x where x ->> 'nama' = 'Asisten Rajin'),
          'target 10 → harapan dibatasi target');
select ok((select x ->> 'status' = 'mencurigakan' and (x ->> 'tumpuk_akhir')::int = 4 from jsonb_array_elements(sistemasisten.eks_data() -> 'asisten') x
           where x ->> 'nama' = 'Asisten Kumpul Sehari'), 'jendela akhir 3 minggu tetap menangkap penumpukan akhir');
select ok(jsonb_array_length(sistemasisten.eks_data(uji_periode('Genap 25/26')) -> 'asisten') = 2, 'dashboard periode lain');

reset role;
select ok(not has_function_privilege('authenticated', 'private.sa_disiplin(uuid, date, date, date, integer)', 'execute')
          and not has_table_privilege('authenticated', 'sistemasisten.catatan_disiplin', 'select'), 'helper & tabel tidak bisa diakses langsung');
select ok((select count(*) from core.audit_log where tabel = 'catatan_disiplin') >= 3, 'catatan tercatat di audit log');
