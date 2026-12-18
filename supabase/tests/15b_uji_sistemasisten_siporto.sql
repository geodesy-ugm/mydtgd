-- Uji Sistem Asisten × SIPORTO (MK bersumber dari SIPORTO). Jalankan pada DB SEGAR setelah tests/db_sistemasisten.sh:
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/15b_uji_sistemasisten_siporto.sql
\set QUIET on
set client_min_messages = notice;

create or replace function public.uji_mk(p_kode text) returns uuid language sql stable security definer as $$
  select id from siporto.mata_kuliah where kurikulum_id = 'S1-2026' and kode = p_kode $$;
create or replace function public.uji_orang(p text) returns uuid language sql stable security definer as $$ select id from core.orang where email = p $$;
create or replace function public.uji_kelas(p_kode text, p_kelas text) returns sistemasisten.kelas language sql stable security definer as $$
  select k.* from sistemasisten.kelas k join sistemasisten.periode p on p.id = k.periode_id where p.aktif and k.kode_mk = p_kode and k.kelas = p_kelas $$;
create or replace function public.uji_periode(p text) returns uuid language sql stable security definer as $$ select id from sistemasisten.periode where nama = p $$;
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
grant execute on function public.uji_mk(text), public.uji_orang(text), public.uji_kelas(text, text), public.uji_periode(text),
  public.harus_gagal(text, text), public.ok(boolean, text) to authenticated;
grant execute on procedure public.sebagai(text) to authenticated;

-- ======================================================== 1. sinkron awal (dijalankan migrasi 1000)
select ok((select count(*) from sistemasisten.kelas k join sistemasisten.periode p on p.id = k.periode_id where p.aktif and k.mk_siporto is not null) = 7,
          'migrasi: 7 dari 8 kelas periode aktif terhubung ke SIPORTO');
select ok((uji_kelas('TKGD262505','B')).nama_mk = 'Praktikum Survei Hidrografi I', 'nama MK kelas disamakan dengan SIPORTO');
select ok((uji_kelas('TKGD262999','A')).mk_siporto is null, 'kelas yang MK-nya tidak ditawarkan SIPORTO tetap utuh (tidak terhubung)');
select ok(exists (select 1 from sistemasisten.mata_kuliah where kode = 'UNKU260001'), 'kode MK universitas (UNKU…) diterima salinan katalog');
select ok(private.sa_semester_siporto(uji_periode('Gasal 26/27')) = '2026-1' and private.sa_semester_siporto(uji_periode('Genap 25/26')) = '2025-2',
          'konversi periode → semester SIPORTO');

set role authenticated;

-- ======================================================== 2. daftar MK SIPORTO
call sebagai('dwilestari@ugm.ac.id');
select ok((select x ->> 'semester' = '2026-1' and jsonb_array_length(x -> 'mk') = 8 and x ->> 'nama_semester' = 'Gasal 2026/2027'
           from (select sistemasisten.mk_siporto() x) y), 'mk_siporto: 8 MK penawaran 2026-1');
select ok((select bool_and((m ->> 'diampu_saya')::boolean) from (select m from jsonb_array_elements(sistemasisten.mk_siporto() -> 'mk') with ordinality t(m, n) where n <= 3) z)
          and (select not (m ->> 'diampu_saya')::boolean from jsonb_array_elements(sistemasisten.mk_siporto() -> 'mk') with ordinality t(m, n) where n = 4),
          'MK yang diampu dosen (menurut SIPORTO) di urutan atas');
select ok((select (m ->> 'kelas')::int from jsonb_array_elements(sistemasisten.mk_siporto() -> 'mk') m where m ->> 'kode' = 'TKGD262101') = 3,
          'jumlah kelas yang sudah diajukan per MK');
select ok((select jsonb_array_length(sistemasisten.mk_siporto(uji_periode('Genap 25/26')) -> 'mk')) = 0, 'periode tanpa penawaran SIPORTO → daftar kosong');
select ok((select bool_and(k ? 'mk_siporto') from jsonb_array_elements(sistemasisten.daftar_kelas()) k), 'daftar_kelas memuat mk_siporto');
call sebagai('mhs.satu@mail.ugm.ac.id');
select harus_gagal('select sistemasisten.mk_siporto()', 'Hanya dosen atau admin');

-- ======================================================== 3. ajukan kelas: hanya MK SIPORTO
call sebagai('dwilestari@ugm.ac.id');
select set_config('uji.k1', sistemasisten.simpan_kelas(null, jsonb_build_object('mk_id', uji_mk('TKGD262199'), 'nama_mk', 'diabaikan', 'kebutuhan','Tutor','kelas','a',
  'kuota_asisten',1,'dosen', jsonb_build_array(uji_orang('dwilestari@ugm.ac.id'))))::text, false);
select ok((select k.id = current_setting('uji.k1')::uuid and k.nama_mk = 'MK Uji SIPORTO' and k.mk_siporto = uji_mk('TKGD262199')
           from uji_kelas('TKGD262199','A') k), 'kelas baru: kode & nama dari SIPORTO, mk_siporto tersimpan');
select harus_gagal(format($$select sistemasisten.simpan_kelas(null, jsonb_build_object('mk_id', %L, 'kebutuhan','Tutor','kelas','A','dosen', jsonb_build_array(%L)))$$,
                   uji_mk('TKGD262401'), uji_orang('dwilestari@ugm.ac.id')), 'diampu oleh HST');
select sistemasisten.simpan_kelas(null, jsonb_build_object('mk_id', uji_mk('TKGD262301'), 'kebutuhan','Tutor','kelas','A','kuota_asisten',1,
  'dosen', jsonb_build_array(uji_orang('dwilestari@ugm.ac.id'))));
select ok((uji_kelas('TKGD262301','A')).nama_mk = 'Fotogrametri Dasar', 'MK SIPORTO tanpa pengampu: dosen boleh mengajukan');
select harus_gagal(format($$select sistemasisten.simpan_kelas(null, jsonb_build_object('kode_mk','TKGD262777','nama_mk','x','kebutuhan','Tutor','kelas','A','dosen', jsonb_build_array(%L)))$$,
                   uji_orang('dwilestari@ugm.ac.id')), 'tidak ada di penawaran SIPORTO semester Gasal 2026/2027');
select harus_gagal(format($$select sistemasisten.simpan_kelas(null, jsonb_build_object('kode_mk','TKGD269999','nama_mk','MK ketik sendiri','kebutuhan','Tutor','kelas','A','dosen', jsonb_build_array(%L)))$$,
                   uji_orang('dwilestari@ugm.ac.id')), 'Minta admin SIPORTO');
select harus_gagal(format($$select sistemasisten.simpan_kelas(null, jsonb_build_object('kebutuhan','Tutor','kelas','A','dosen', jsonb_build_array(%L)))$$,
                   uji_orang('dwilestari@ugm.ac.id')), 'Pilih mata kuliah');
select harus_gagal(format($$select sistemasisten.simpan_kelas(null, jsonb_build_object('mk_id','bukan-uuid','kebutuhan','Tutor','kelas','A','dosen', jsonb_build_array(%L)))$$,
                   uji_orang('dwilestari@ugm.ac.id')), 'tidak valid');
-- ubah kelas sendiri (MK yang ia ampu) tetap boleh
select sistemasisten.simpan_kelas(current_setting('uji.k1')::uuid, jsonb_build_object('mk_id', uji_mk('TKGD262199'), 'kebutuhan','Tutor','kelas','A','kuota_asisten',2,
  'dosen', jsonb_build_array(uji_orang('dwilestari@ugm.ac.id'))));
select ok((uji_kelas('TKGD262199','A')).kuota_asisten = 2, 'pengampu mengubah kelasnya');
-- pengampu kelas yang bukan pengampu SIPORTO tidak bisa memindah kelasnya ke MK orang lain
select harus_gagal(format($$select sistemasisten.simpan_kelas(%L, jsonb_build_object('mk_id', %L, 'kebutuhan','Tutor','kelas','A','dosen', jsonb_build_array(%L)))$$,
                   current_setting('uji.k1'), uji_mk('TKGD262401'), uji_orang('dwilestari@ugm.ac.id')), 'diampu oleh HST');

-- ======================================================== 4. admin
call sebagai('nuri_ana@ugm.ac.id');
select sistemasisten.simpan_kelas(null, jsonb_build_object('mk_id', uji_mk('TKGD262401'), 'kebutuhan','Tutor','kelas','A','kuota_asisten',1,
  'dosen', jsonb_build_array(uji_orang('herisutanta@ugm.ac.id'))));
select ok((uji_kelas('TKGD262401','A')).mk_siporto = uji_mk('TKGD262401'), 'admin mengajukan untuk MK mana pun di SIPORTO');
select sistemasisten.simpan_kelas(null, jsonb_build_object('mk_id', uji_mk('UNKU260001'), 'kebutuhan','Tutor','kelas','A','kuota_asisten',1,
  'dosen', jsonb_build_array(uji_orang('herisutanta@ugm.ac.id'))));
select ok((uji_kelas('UNKU260001','A')).nama_mk = 'Pendidikan Agama Islam', 'kode UNKU… dari SIPORTO bisa dipakai');
-- kelas lama (tidak ada di SIPORTO): isian lain boleh diubah selama MK tidak diganti
select sistemasisten.simpan_kelas((uji_kelas('TKGD262999','A')).id, jsonb_build_object('kode_mk','TKGD262999','kebutuhan','Tutor','kelas','A','kuota_asisten',3,
  'dosen', jsonb_build_array(uji_orang('herisutanta@ugm.ac.id'))));
select ok((uji_kelas('TKGD262999','A')).kuota_asisten = 3 and (uji_kelas('TKGD262999','A')).mk_siporto is null, 'kelas lama tetap bisa diubah tanpa mengganti MK');
select harus_gagal(format($$select sistemasisten.simpan_kelas(%L, jsonb_build_object('kode_mk','TKGD269999','kebutuhan','Tutor','kelas','A','dosen', jsonb_build_array(%L)))$$,
                   (uji_kelas('TKGD262999','A')).id, uji_orang('herisutanta@ugm.ac.id')), 'tidak ada di penawaran SIPORTO');
-- kelas lama dipindah ke MK SIPORTO → terhubung
select sistemasisten.simpan_kelas((uji_kelas('TKGD262999','A')).id, jsonb_build_object('mk_id', uji_mk('TKGD262102'), 'kebutuhan','Tutor','kelas','Z','kuota_asisten',1,
  'dosen', jsonb_build_array(uji_orang('dwilestari@ugm.ac.id'))));
select ok((uji_kelas('TKGD262102','Z')).mk_siporto = uji_mk('TKGD262102') and (uji_kelas('TKGD262102','Z')).nama_mk = 'Statistika I', 'kelas lama dihubungkan ke MK SIPORTO');

-- ======================================================== 5. sinkron ulang
call sebagai('dwilestari@ugm.ac.id');
select harus_gagal('select sistemasisten.sinkron_mk_siporto()', 'Hanya admin');
reset role;
update siporto.mata_kuliah set nama = 'Aljabar Linear Geodesi' where kurikulum_id = 'S1-2026' and kode = 'TKGD262101';
set role authenticated;
call sebagai('nuri_ana@ugm.ac.id');
select ok((select (x ->> 'terhubung')::int = 12 and (x ->> 'kelas')::int = 12 and (x ->> 'diperbarui')::int = 3 and jsonb_array_length(x -> 'tidak_ada') = 0
           from (select sistemasisten.sinkron_mk_siporto() x) y), 'sinkron admin: semua kelas terhubung, 3 kelas Aljabar diganti namanya');
select ok((uji_kelas('TKGD262101','IUP')).nama_mk = 'Aljabar Linear Geodesi', 'perubahan nama di SIPORTO terbawa ke kelas');
select ok((select (sistemasisten.sinkron_mk_siporto() ->> 'diperbarui')::int) = 0, 'sinkron kedua tidak mengubah apa pun');
call sebagai('calvin.wijaya@mail.ugm.ac.id');
select ok((select jsonb_array_length(sistemasisten.mk_siporto() -> 'mk')) = 8, 'superadmin melihat daftar MK SIPORTO');
reset role;
select ok(not has_function_privilege('authenticated', 'private.sa_sinkron_siporto(uuid)', 'execute')
          and not has_function_privilege('authenticated', 'private.sp_mk_semester(text)', 'execute'), 'helper private tidak bisa dipanggil langsung');
