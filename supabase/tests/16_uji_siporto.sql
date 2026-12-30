-- Uji SIPORTO (jalankan setelah tests/db_siporto.sh — data rekaan saja):
--   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/16_uji_siporto.sql
-- Setiap pemeriksaan mencetak NOTICE "OK …"; kegagalan menghentikan skrip.
-- Angka harapan dihitung manual dengan rumus SIPORTO lama (buatPorto.js / rekapPorto.js / rekapMahasiswa.js).
\set QUIET on
set client_min_messages = notice;

create or replace function public.uji_orang(p text) returns uuid language sql stable security definer as $$ select id from core.orang where email = p $$;
create or replace function public.uji_mk(p_kode text) returns uuid language sql stable security definer as $$ select id from siporto.mata_kuliah where kode = p_kode $$;
create or replace function public.uji_w(p_sem text, p_kode text) returns uuid language sql stable security definer as $$
  select w.id from siporto.penawaran w join siporto.mata_kuliah m on m.id = w.mk_id where w.semester = p_sem and m.kode = p_kode $$;
create or replace procedure public.sebagai(p_email text) language plpgsql as $$
begin perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false); end $$;
create or replace function public.harus_gagal(p_sql text, p_pesan text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm not ilike '%' || p_pesan || '%' then raise exception 'Pesan berbeda untuk [%]: % (diharapkan: %)', p_sql, sqlerrm, p_pesan; end if;
    raise notice 'OK ditolak: % → %', left(p_sql, 70), left(sqlerrm, 90);
    return;
  end;
  raise exception 'Seharusnya gagal: %', p_sql;
end $$;
drop routine if exists public.ok(boolean, text);
create or replace function public.ok(p boolean, p_teks text) returns void language plpgsql as $$
begin if not coalesce(p, false) then raise exception 'GAGAL: %', p_teks; end if; raise notice 'OK %', p_teks; end $$;
-- angka JSON (boleh null) dibandingkan dengan toleransi 0,005
create or replace function public.sama(p jsonb, p_v numeric) returns boolean language sql immutable as $$
  select p is not null and jsonb_typeof(p) = 'number' and abs((p #>> '{}')::numeric - p_v) < 0.005 $$;
grant execute on function public.uji_orang(text), public.uji_mk(text), public.uji_w(text, text), public.harus_gagal(text, text),
  public.ok(boolean, text), public.sama(jsonb, numeric) to authenticated, anon;
grant execute on procedure public.sebagai(text) to authenticated;

set role authenticated;

-- ======================================================== 1. profil & akses
call sebagai('calvin.wijaya@mail.ugm.ac.id');
select ok((select (s ->> 'superadmin')::boolean and (s ->> 'admin')::boolean and (s ->> 'dosen')::boolean from (select siporto.saya() s) x), 'calvin superadmin + dosen');
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select (s ->> 'admin')::boolean and not (s ->> 'superadmin')::boolean and s ->> 'kode_dosen' = 'CPT' from (select siporto.saya() s) x), 'cecep admin SIPORTO');
call sebagai('triasaditya@ugm.ac.id');
select ok((select not (s ->> 'admin')::boolean and (s ->> 'dosen')::boolean and s ->> 'level' = 'pengguna' from (select siporto.saya() s) x), 'trias dosen biasa');
call sebagai('tendik@ugm.ac.id');
select ok(siporto.saya() is null, 'tendik tidak punya akses SIPORTO');
select harus_gagal('select siporto.referensi()', 'tidak memiliki akses');
call sebagai('mhs1@mail.ugm.ac.id');
select ok(siporto.saya() is null, 'mahasiswa tidak punya akses SIPORTO');
select harus_gagal('select siporto.rekap_prodi(''S1'', 2025)', 'tidak memiliki akses');
call sebagai('triasaditya@ugm.ac.id');
select harus_gagal('select * from siporto.portofolio', 'permission denied');
select harus_gagal('select * from siporto.nilai_mahasiswa', 'permission denied');
select harus_gagal('select * from private.sp_mk_semester()', 'permission denied');

-- ======================================================== 2. referensi kurikulum
select ok((select jsonb_array_length(siporto.referensi() -> 'kurikulum')) = 4, 'referensi: 4 kurikulum (S1-2021, S1-2026, S2-2021, S3-2021)');
select ok((select jsonb_array_length(k -> 'cpl') = 11 from jsonb_array_elements(siporto.referensi() -> 'kurikulum') k where k ->> 'id' = 'S1-2021'), 'S1-2021: CPL a–k (11)');
select ok((select jsonb_array_length(k -> 'cpl') = 10 from jsonb_array_elements(siporto.referensi() -> 'kurikulum') k where k ->> 'id' = 'S1-2026'), 'S1-2026: CPL a–j (10)');
select ok(exists (select 1 from jsonb_array_elements(siporto.referensi() -> 'ekuivalen') e
                  where e ->> 'asal' = 'S1-2021' and e ->> 'pi_asal' = 'k1' and e ->> 'tujuan' = 'S1-2026' and e ->> 'pi_tujuan' = 'j1'), 'padanan PI K2021 k1 → K2026 j1');

-- ======================================================== 3. pengaturan (admin)
select harus_gagal($$select siporto.simpan_pengaturan('{"semester_aktif":"2026-1"}')$$, 'Hanya admin');
call sebagai('cecep.pratama@ugm.ac.id');
select harus_gagal($$select siporto.simpan_pengaturan('{"semester_aktif":"2026-3"}')$$, 'tidak valid');
select siporto.simpan_pengaturan('{"semester_aktif":"2026-1","standar":70}');
select ok(siporto.saya() ->> 'semester_aktif' = '2026-1' and siporto.saya() -> 'semester_buka' = '["2026-1"]', 'semester aktif 2026-1; default hanya semester aktif dibuka');
select harus_gagal($$select siporto.simpan_pengaturan('{"semester_aktif":"2026-1","semester_buka":["2025-3"]}')$$, 'tidak valid');
select harus_gagal($$select siporto.simpan_pengaturan('{"semester_aktif":"2026-1","semester_buka":["2025-2"]}')$$, 'harus ada di daftar semester');
-- semester: tambah, ubah (kode & tanggal), hapus
select ok(siporto.simpan_semester(null, '{"kode":"2025-2"}') = '2025-2', 'tambah semester Genap 2025/2026 (tanggal bawaan)');
select ok((select s ->> 'mulai' = '2026-01-01' and s ->> 'selesai' = '2026-07-31' from jsonb_array_elements(siporto.referensi() -> 'semester') s where s ->> 'kode' = '2025-2'),
  'tanggal bawaan Genap: Jan–Jul tahun berikutnya');
select harus_gagal($$select siporto.simpan_semester(null, '{"kode":"2025-2"}')$$, 'sudah ada');
select harus_gagal($$select siporto.simpan_semester(null, '{"kode":"2025-3"}')$$, 'tidak valid');
select siporto.simpan_semester(null, '{"kode":"2027-1"}');
select ok(siporto.simpan_semester('2027-1', '{"kode":"2027-2","mulai":"2028-02-01","selesai":"2028-07-15","catatan":"uji"}') = '2027-2', 'ubah kode & tanggal semester');
select harus_gagal($$select siporto.simpan_semester('2027-2', '{"kode":"2027-2","mulai":"2028-08-01","selesai":"2028-07-15"}')$$, 'sebelum tanggal mulai');
select siporto.hapus_semester('2027-2');
select harus_gagal($$select siporto.hapus_semester('2026-1')$$, 'semester aktif');
select siporto.simpan_pengaturan('{"semester_aktif":"2026-1","standar":70,"semester_buka":["2025-2","2026-1"]}');
select ok(siporto.saya() -> 'semester_buka' = '["2026-1","2025-2"]', 'admin membuka Genap 2025/2026 untuk pembuatan portofolio');

-- ======================================================== 4. katalog MK (admin), padanan & BoK
select ok(siporto.simpan_mk(null, '{"kurikulum_id":"S1-2021","kode":"uji211101","nama":"Uji Pengukuran","sks":3,"semester":1,"sifat":"W","jumlah_cpmk":2,
  "cpmk":[{"nomor":1,"pi":["a1"]},{"nomor":2,"pi":["k1"]}],"pi":[{"pi":"a1","tingkat":3}],"bok":[{"bidang":"Survei","sub":"Pengukuran","bobot":100}]}') is not null,
  'simpan MK K2021 (kode dinormalkan huruf besar)');
select ok((select m ->> 'kode' = 'UJI211101' and m -> 'cpl' = '["a","k"]' and jsonb_array_length(m -> 'bok') = 1
         from jsonb_array_elements(siporto.mk_admin('S1-2021')) m where m ->> 'kode' = 'UJI211101'), 'CPL MK diturunkan dari PI pemetaan');
select siporto.simpan_mk(null, '{"kurikulum_id":"S1-2021","kode":"UJI211102","nama":"Uji Dua","sks":2,"jumlah_cpmk":1,"cpmk":[{"nomor":1,"pi":["a2"]}]}');
select siporto.simpan_mk(null, '{"kurikulum_id":"S1-2021","kode":"UJI211103","nama":"Uji Tiga","sks":2,"jumlah_cpmk":1,"cpmk":[{"nomor":1,"pi":["a1"]}]}');
select harus_gagal($$select siporto.simpan_mk(null, '{"kurikulum_id":"S1-2021","kode":"UJI211109","nama":"Salah PI","cpmk":[{"nomor":1,"pi":["z9"]}]}')$$, 'tidak ada di kurikulum');
select harus_gagal($$select siporto.simpan_mk(null, '{"kurikulum_id":"S1-2021","kode":"UJI211109","nama":"Salah BoK","bok":[{"bidang":"X","sub":"","bobot":50}]}')$$, 'format BoK');
select harus_gagal($$select siporto.simpan_mk(null, '{"kurikulum_id":"S1-2021","kode":"UJI211109","nama":"uji dua"}')$$, 'sudah dipakai');
select harus_gagal($$select siporto.simpan_mk(null, '{"kurikulum_id":"S1-2021","kode":"U","nama":"Kode pendek"}')$$, 'tidak valid');
-- deskripsi CPMK lama dipertahankan saat pemetaan diubah tanpa deskripsi
reset role;
update siporto.mk_cpmk set deskripsi = 'Mampu mengukur' where mk_id = uji_mk('UJI211101') and nomor = 1;
set role authenticated;
select siporto.simpan_mk(uji_mk('UJI211101'), '{"kurikulum_id":"S1-2021","kode":"UJI211101","nama":"Uji Pengukuran","sks":3,"semester":1,"sifat":"W","jumlah_cpmk":2,
  "cpmk":[{"nomor":1,"pi":["a1"]},{"nomor":2,"pi":["k1","k2"]},{"nomor":2,"pi":["k1"]}],"pi":[{"pi":"a1","tingkat":3}],"bok":[{"bidang":"Survei","sub":"Pengukuran","bobot":100}]}');
select ok((select c -> 0 ->> 'deskripsi' = 'Mampu mengukur' and c -> 1 -> 'pi' = '["k1","k2"]'
         from (select m -> 'cpmk' c from jsonb_array_elements(siporto.mk_admin('S1-2021')) m where m ->> 'kode' = 'UJI211101') x),
  'deskripsi CPMK dipertahankan; nomor CPMK ganda digabung');
select siporto.simpan_mk(uji_mk('UJI211101'), '{"kurikulum_id":"S1-2021","kode":"UJI211101","nama":"Uji Pengukuran","sks":3,"semester":1,"sifat":"W","jumlah_cpmk":2,
  "cpmk":[{"nomor":1,"pi":["a1"]},{"nomor":2,"pi":["k1"]}],"pi":[{"pi":"a1","tingkat":3}],"bok":[{"bidang":"Survei","sub":"Pengukuran","bobot":100}]}');

-- impor batch Kurikulum 2026: pratinjau tidak menyimpan; baris galat dilaporkan per baris
select ok((select jsonb_array_length(r -> 'ok') = 1 and jsonb_array_length(r -> 'galat') = 3
         from (select siporto.impor_mk('S1-2026', '[
           {"kode":"UJI261101","nama":"Uji Pengukuran Baru","sks":3,"semester":1,"sifat":"W","pi":[{"pi":"a1","tingkat":3},{"pi":"j1","tingkat":2}],"kode_lama":["UJI211101"]},
           {"kode":"UJI261102","nama":"Uji Baru Dua","kode_lama":["TIDAKADA1"]},
           {"kode":"UJI261103","nama":"Uji CPL lama","cpl":["k"]},
           {"kode":"x","nama":"Kode salah"}]', false) r) x), 'impor MK: pratinjau 1 valid, 3 galat');
select ok((select count(*) from jsonb_array_elements(siporto.mk_admin('S1-2026'))) = 0, 'pratinjau tidak menyimpan apa pun');
select ok((select (r ->> 'disimpan')::boolean and jsonb_array_length(r -> 'ok') = 2
         from (select siporto.impor_mk('S1-2026', '[{"kode":"UJI261101","nama":"Uji Pengukuran Baru","sks":3,"semester":1,"sifat":"W","pi":[{"pi":"a1","tingkat":3},{"pi":"j1","tingkat":2}],"kode_lama":["UJI211101"]},
                                                 {"kode":"UJI261199","nama":"Uji Dihapus"}]', true) r) x), 'impor MK: simpan');
select ok((select m -> 'cpl' = '["a","j"]' and m -> 'lama' -> 0 ->> 'kode' = 'UJI211101'
         from jsonb_array_elements(siporto.mk_admin('S1-2026')) m where m ->> 'kode' = 'UJI261101'), 'MK K2026: CPL a,j + padanan MK lama UJI211101');
select ok((select m -> 'baru' -> 0 ->> 'kode' = 'UJI261101' from jsonb_array_elements(siporto.mk_admin('S1-2021')) m where m ->> 'kode' = 'UJI211101'), 'MK lama tahu MK penggantinya');
call sebagai('triasaditya@ugm.ac.id');
select harus_gagal($$select siporto.mk_admin('S1-2021')$$, 'Hanya admin');
select harus_gagal($$select siporto.impor_mk('S1-2026', '[{"kode":"AAA111","nama":"A"}]', true)$$, 'Hanya admin');

-- ======================================================== 5. penawaran & pengampu (2 dosen satu MK)
call sebagai('cecep.pratama@ugm.ac.id');
select siporto.simpan_penawaran(null, jsonb_build_object('semester', '2025-2', 'mk_id', uji_mk('UJI211101'),
                                                         'dosen', jsonb_build_array(uji_orang('calvin.wijaya@mail.ugm.ac.id'), uji_orang('triasaditya@ugm.ac.id'))));
select siporto.simpan_penawaran(null, jsonb_build_object('semester', '2026-1', 'mk_id', uji_mk('UJI261101'), 'dosen', jsonb_build_array(uji_orang('triasaditya@ugm.ac.id'))));
select siporto.simpan_penawaran(null, jsonb_build_object('semester', '2026-1', 'mk_id', uji_mk('UJI211103')));   -- tanpa pengampu
select ok((select jsonb_array_length(r -> 'ok') = 1 and jsonb_array_length(r -> 'galat') = 2
         from (select siporto.impor_penawaran('2026-1', '[{"kode_mk":"uji211102","dosen":["DLN"]},{"kode_mk":"TIDAKADA"},{"kode_mk":"UJI211101","dosen":["ZZZ"]}]', false) r) x),
  'impor penawaran: pratinjau 1 valid, 2 galat (kode MK & kode dosen)');
select siporto.impor_penawaran('2026-1', '[{"kode_mk":"UJI211102","dosen":["dosenlain@ugm.ac.id"]}]', true);
select ok((select count(*) from jsonb_array_elements(siporto.daftar_penawaran('2026-1'))) = 3, 'penawaran 2026-1: 3 MK');
call sebagai('triasaditya@ugm.ac.id');
select harus_gagal($$select siporto.daftar_penawaran('2026-1')$$, 'Hanya admin');

-- ======================================================== 6. hitung portofolio kelas (rumus lama)
-- item 1 (CPMK 1, a/a1, maks 100): 80, 60, kosong → 70;  item 2 (CPMK 2, k/k1, maks 50): 40, 25, 50 → 80, 50, 100 → 76,67
select set_config('uji.p', $j${"jumlah_cpmk":2,"cpl":["a","k","x"],"bobot_kategori":{"TUGAS":50,"UAS":50},
  "asesmen":[{"cpmk":1,"tipe":"tugas","deskripsi":"T1","bobot":50,"maks":100,"cpl":"a","pi":"a1"},
             {"cpmk":2,"tipe":"UAS","deskripsi":"UAS","bobot":50,"maks":50,"cpl":"K","pi":"k1"}],
  "mahasiswa":[{"nim":"21/000001/TK/00001","nama":"Mhs Satu","skor":{"1":80,"2":40}},
               {"nim":" 21/000002/tk/00002","nama":"Mhs Dua","skor":{"1":60,"2":25}},
               {"nim":"21/000003/TK/00003","nama":"Mhs Tiga","skor":{"1":null,"2":50}}]}$j$, false);
select ok((select sama(h -> 'cpl' -> 0 -> 'nilai', 70) and sama(h -> 'cpl' -> 1 -> 'nilai', 76.67) and sama(h -> 'pi' -> 1 -> 'nilai', 76.67)
            and sama(h -> 'cpmk' -> 0 -> 'nilai', 70) and sama(h -> 'cpmk' -> 0 -> 'bobot', 50) and sama(h -> 'item' -> 1 -> 'rata', 76.67)
            and sama(h -> 'mahasiswa' -> 2 -> 'pi' -> 'a1', 0) and sama(h -> 'mahasiswa' -> 2 -> 'pi' -> 'k1', 100)
            and h -> 'mahasiswa' -> 1 ->> 'nim' = '21/000002/TK/00002'
         from (select siporto.hitung_porto(uji_w('2025-2', 'UJI211101'), current_setting('uji.p')::jsonb) h) x),
  'hitung: CPL a 70, k 76,67; CPMK; PI mahasiswa tanpa nilai = 0; NIM dinormalkan');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), jsonb_set(current_setting('uji.p')::jsonb, '{asesmen,0,bobot}', '40'))$$, 'harus 100');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), jsonb_set(current_setting('uji.p')::jsonb, '{asesmen,1,deskripsi}', '"t1"'))$$, 'unik');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), jsonb_set(current_setting('uji.p')::jsonb, '{asesmen,1,deskripsi}', '"UAS, akhir"'))$$, 'koma');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), jsonb_set(current_setting('uji.p')::jsonb, '{asesmen,0,cpl}', '"b"'))$$, 'pasangan CPL');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), jsonb_set(current_setting('uji.p')::jsonb, '{mahasiswa,0,nim}', '"21000001"'))$$, 'NIM');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), jsonb_set(current_setting('uji.p')::jsonb, '{mahasiswa,0,skor,1}', '"A"'))$$, 'bukan angka');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), jsonb_set(current_setting('uji.p')::jsonb, '{mahasiswa,1,nim}', '"21/000001/TK/00001"'))$$, 'lebih dari sekali');
call sebagai('herisutanta@ugm.ac.id');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), current_setting('uji.p')::jsonb)$$, 'tidak dapat membuat');

-- ======================================================== 7. simpan & progres (dua pengampu)
call sebagai('calvin.wijaya@mail.ugm.ac.id');
select ok((select r -> 0 ->> 'kode' = 'UJI211101' and not (r -> 0 ->> 'sudah')::boolean
         from (select siporto.beranda('2025-2', true) -> 'rows' r) x), 'beranda Calvin (tampilan dosen): UJI211101 belum');
call sebagai('triasaditya@ugm.ac.id');
select ok((select jsonb_array_length(b -> 'rows') = 1 and b ->> 'lingkup' = 'saya' from (select siporto.beranda('2025-2') b) x), 'beranda Trias 2025-2: 1 MK, lingkup saya');
select set_config('uji.pA', (siporto.simpan_porto(uji_w('2025-2', 'UJI211101'), 'a', current_setting('uji.p')::jsonb) ->> 'id'), false);
select harus_gagal($$select siporto.simpan_porto(uji_w('2025-2','UJI211101'), 'A', current_setting('uji.p')::jsonb)$$, 'sudah ada');
call sebagai('calvin.wijaya@mail.ugm.ac.id');
select ok((select (r -> 0 ->> 'sudah')::boolean and r -> 0 -> 'kelas' -> 0 ->> 'kelas' = 'A' from (select siporto.beranda('2025-2', true) -> 'rows' r) x),
  'portofolio dibuat Trias → di beranda Calvin (pengampu kedua) juga "sudah"');
call sebagai('herisutanta@ugm.ac.id');
select ok(jsonb_array_length(siporto.beranda('2025-2') -> 'rows') = 0, 'beranda dosen lain: kosong');
select harus_gagal(format($$select siporto.porto_detail(%L)$$, current_setting('uji.pA')), 'hanya dapat melihat portofolio mata kuliah yang Anda ampu');
select ok(jsonb_array_length(siporto.daftar_porto()) = 0, 'daftar portofolio MK: dosen bukan pengampu tidak melihat apa pun');
select harus_gagal(format($$select siporto.simpan_narasi(%L, 'x', 'y')$$, current_setting('uji.pA')), 'Hanya pembuat');
call sebagai('triasaditya@ugm.ac.id');
select ok((select jsonb_array_length(d -> 'mahasiswa') = 3 and jsonb_array_length(d -> 'asesmen') = 2 and (d ->> 'boleh_ubah')::boolean and not (d ->> 'boleh_hapus')::boolean
         from (select siporto.porto_detail(current_setting('uji.pA')::uuid) d) x), 'pengampu: detail lengkap 3 mahasiswa');
select siporto.simpan_narasi(current_setting('uji.pA')::uuid, 'Evaluasi baik', 'Rencana: perbanyak latihan');
select harus_gagal(format($$select siporto.hapus_porto(%L)$$, current_setting('uji.pA')), 'Hanya admin');
-- dosen hanya semester aktif & satu sebelumnya
call sebagai('cecep.pratama@ugm.ac.id');
select siporto.simpan_penawaran(null, jsonb_build_object('semester', '2025-1', 'mk_id', uji_mk('UJI211102'), 'dosen', jsonb_build_array(uji_orang('triasaditya@ugm.ac.id'))));
call sebagai('triasaditya@ugm.ac.id');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-1','UJI211102'), current_setting('uji.p')::jsonb)$$, 'tidak dapat membuat');
select ok(jsonb_array_length(siporto.mk_pilihan('2025-1')) = 0, 'mk_pilihan semester yang tidak dibuka: kosong untuk dosen');
select harus_gagal($$select siporto.ambil_mk('2025-1', uji_mk('UJI211103'))$$, 'belum dibuka');

-- portofolio K2026 (Trias, 2026-1): a1 (60%) 90, 70 → 80; j1 (40%) 70, kosong → 70
select set_config('uji.pB', (siporto.simpan_porto(uji_w('2026-1', 'UJI261101'), 'A', $j${"jumlah_cpmk":2,"cpl":["a","j"],
  "asesmen":[{"cpmk":1,"tipe":"TUGAS","deskripsi":"Tugas","bobot":60,"maks":100,"cpl":"a","pi":"a1"},
             {"cpmk":2,"tipe":"UAS","deskripsi":"UAS","bobot":40,"maks":100,"cpl":"j","pi":"j1"}],
  "mahasiswa":[{"nim":"21/000001/TK/00001","nama":"Mhs Satu","skor":{"1":90,"2":70}},
               {"nim":"21/000002/TK/00002","nama":"Mhs Dua","skor":{"1":70}}]}$j$::jsonb) ->> 'id'), false);
select harus_gagal($$select siporto.hitung_porto(uji_w('2026-1','UJI261101'), current_setting('uji.p')::jsonb)$$, 'pasangan CPL');   -- PI k1 tidak ada di K2026

-- MK tanpa pengampu: dosen mana pun boleh, otomatis tercatat sebagai pengampu
call sebagai('herisutanta@ugm.ac.id');
select ok((select x ->> 'boleh' = 'tanpa_pengampu' from jsonb_array_elements(siporto.mk_pilihan('2026-1')) x where x ->> 'kode' = 'UJI211103'), 'mk_pilihan: MK tanpa pengampu bisa diisi');
select siporto.simpan_porto(uji_w('2026-1', 'UJI211103'), 'A', $j${"jumlah_cpmk":1,"cpl":["a"],
  "asesmen":[{"cpmk":1,"tipe":"KUIS","deskripsi":"Kuis","bobot":100,"maks":100,"cpl":"a","pi":"a1"}],
  "mahasiswa":[{"nim":"21/000001/TK/00001","nama":"Mhs Satu","skor":{"1":50}}]}$j$::jsonb);
select ok((select (r ->> 'saya')::boolean and (r ->> 'sudah')::boolean from jsonb_array_elements(siporto.beranda('2026-1') -> 'rows') r where r ->> 'kode' = 'UJI211103'),
  'pembuat portofolio MK tanpa pengampu menjadi pengampu');
-- ambil MK dari katalog
select ok(siporto.ambil_mk('2026-1', uji_mk('UJI211101')) is not null, 'dosen mengambil MK dari katalog (penawaran baru)');
call sebagai('triasaditya@ugm.ac.id');
select harus_gagal($$select siporto.ambil_mk('2026-1', uji_mk('UJI211101'))$$, 'sudah memiliki dosen pengampu');
select harus_gagal($$select siporto.ambil_mk('2024-1', uji_mk('UJI211101'))$$, 'belum dibuka');

-- kelas IUP tidak menjadikan MK "sudah"
call sebagai('dosenlain@ugm.ac.id');
select set_config('uji.pIUP', (siporto.simpan_porto(uji_w('2026-1', 'UJI211102'), 'IUP', $j${"jumlah_cpmk":1,"cpl":["a"],
  "asesmen":[{"cpmk":1,"tipe":"UTS","deskripsi":"UTS","bobot":100,"maks":100,"cpl":"a","pi":"a2"}],
  "mahasiswa":[{"nim":"21/000004/TK/00004","nama":"Mhs Empat","skor":{"1":88}}]}$j$::jsonb) ->> 'id'), false);
select ok((select not (r ->> 'sudah')::boolean from jsonb_array_elements(siporto.beranda('2026-1') -> 'rows') r where r ->> 'kode' = 'UJI211102'), 'hanya kelas IUP → belum');
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select b ->> 'lingkup' = 'departemen' and jsonb_array_length(b -> 'rows') = 4 from (select siporto.beranda('2026-1') b) x), 'beranda admin: semua MK departemen 2026-1');
select ok((select b ->> 'lingkup' = 'saya' and jsonb_array_length(b -> 'rows') = 0 from (select siporto.beranda('2026-1', true) b) x), 'admin "lihat sebagai dosen": hanya MK miliknya');
select siporto.hapus_porto(current_setting('uji.pIUP')::uuid);
select harus_gagal(format($$select siporto.hapus_penawaran(%L)$$, uji_w('2026-1', 'UJI261101')), 'sudah memiliki portofolio');

-- ======================================================== 8. rekap prodi, time series (lensa kurikulum)
call sebagai('dosenlain@ugm.ac.id');
select ok((select r ->> 'lensa' = 'S1-2021' and jsonb_array_length(r -> 'rows') = 1 and sama(r -> 'rata' -> 'cpl' -> 'a', 70) and sama(r -> 'rata' -> 'cpl' -> 'k', 76.67)
            and (r ->> 'n_konversi')::int = 0 from (select siporto.rekap_prodi('S1', 2025) r) x), 'rekap S1 2025/2026 (lensa otomatis K2021): a 70, k 76,67');
select ok((select sama(r -> 'rata' -> 'cpl' -> 'a', 70) and sama(r -> 'rata' -> 'cpl' -> 'j', 76.67) and r -> 'rata' -> 'cpl' -> 'k' is null and (r ->> 'n_konversi')::int = 1
         from (select siporto.rekap_prodi('S1', 2025, 'S1-2026') r) x), 'rekap 2025 lensa K2026: CPL k → j');
select ok((select r ->> 'lensa' = 'S1-2026' and jsonb_array_length(r -> 'rows') = 2 and sama(r -> 'rata' -> 'cpl' -> 'a', 65) and sama(r -> 'rata' -> 'cpl' -> 'j', 70)
         from (select siporto.rekap_prodi('S1', 2026) r) x), 'rekap 2026 (lensa K2026): a (80+50)/2 = 65, j 70');
select ok((select sama(t -> 0 -> 'cpl' -> 'a', 70) and sama(t -> 0 -> 'cpl' -> 'j', 76.67) and sama(t -> 1 -> 'cpl' -> 'a', 65) and (t -> 1 ->> 'kelas')::int = 2
            and t -> 0 ->> 'label' = '2025/2026'
         from (select siporto.tren_prodi('S1', 2025, 2026, 'S1-2026') -> 'periode' t) x), 'time series prodi per tahun 2025–2026 (lensa K2026)');
select ok((select jsonb_array_length(t) = 2 and t -> 0 ->> 'kode' = '2025-2' and t -> 0 ->> 'label' = 'Genap 2025/2026' and t -> 1 ->> 'kode' = '2026-1'
         from (select siporto.tren_prodi('S1', 2025, 2026, 'S1-2026', 'semester') -> 'periode' t) x), 'time series prodi per semester');
select ok((select jsonb_array_length(r -> 'rows') = 1 and r ->> 'label' = 'Genap 2025/2026' and sama(r -> 'rata' -> 'cpl' -> 'a', 70)
         from (select siporto.rekap_prodi('S1', null, null, '2025-2') r) x), 'rekap prodi per semester (Genap 2025/2026)');
select ok((select jsonb_array_length(r -> 'rows') = 0 from (select siporto.rekap_prodi('S1', null, null, '2025-1') r) x), 'rekap Gasal 2025/2026: kosong');
select ok((select jsonb_array_length(d -> 'mk') = 2 and d -> 'semester' -> 0 ->> 'semester' = '2025-2' and sama(d -> 'semester' -> 0 -> 'cpl' -> 'j', 76.67)
            and sama(d -> 'semester' -> 1 -> 'cpl' -> 'a', 80)
         from (select siporto.tren_mk(uji_mk('UJI261101'), 2024, 2026) d) x), 'time series MK K2026 memuat MK lama padanannya');
select ok(jsonb_array_length(siporto.daftar_porto('2026-1')) = 0, 'daftar portofolio dosen: hanya MK yang diampu (IUP sudah dihapus → 0)');
call sebagai('herisutanta@ugm.ac.id');
select ok(jsonb_array_length(siporto.daftar_porto('2026-1')) = 1, 'daftar portofolio dosen: MK yang ia ampu/buat saja');
call sebagai('cecep.pratama@ugm.ac.id');
select ok(jsonb_array_length(siporto.daftar_porto('2026-1')) = 2 and jsonb_array_length(siporto.daftar_porto('2026-1', null, true)) = 0,
  'admin: semua portofolio; pratinjau dosen: hanya miliknya');
call sebagai('dosenlain@ugm.ac.id');

-- ======================================================== 9. portofolio mahasiswa (lintas kurikulum) & ekspor CPL
select ok((select jsonb_array_length(x) = 3 and (select (m ->> 'mk')::int from jsonb_array_elements(x) m where m ->> 'nim' = '21/000001/TK/00001') = 3
         from (select siporto.daftar_mahasiswa('S1') x) q), 'daftar mahasiswa S1: 3 (mahasiswa kelas IUP yang dihapus tidak muncul)');
select ok((select d ->> 'lensa_default' = 'S1-2026' from (select siporto.portofolio_mahasiswa('21/000001/TK/00001') d) x), 'K2026 berlaku semua angkatan: lensa default S1-2026');
select ok((select d ->> 'lensa' = 'S1-2021' and jsonb_array_length(d -> 'rows') = 3
            and sama((select r -> 'pi' -> 'k1' from jsonb_array_elements(d -> 'rows') r where r ->> 'kode' = 'UJI261101'), 70)
         from (select siporto.portofolio_mahasiswa('21/000001/TK/00001', 'S1-2021') d) x), 'lensa K2021: nilai K2026 j1 → k1');
select ok((select jsonb_array_length(d -> 'bok') = 2 and exists (select 1 from jsonb_array_elements(d -> 'bok') b where (b ->> 'warisan')::boolean and sama(b -> 'bobot', 100))
         from (select siporto.portofolio_mahasiswa('21/000001/TK/00001') d) x), 'BoK: MK K2026 tanpa BoK mewarisi BoK MK lama');
-- CPL mahasiswa (lensa K2026) = rerata gabungan nilai PI: a = (80+90+50)/3 = 73,33; j = (80+70)/2 = 75
select ok((select sama(e -> 0 -> 'cpl' -> 'a', 73.33) and sama(e -> 0 -> 'cpl' -> 'j', 75) and sama(e -> 2 -> 'cpl' -> 'a', 0) and sama(e -> 2 -> 'cpl' -> 'j', 100)
         from (select siporto.ekspor_cpl(array['21/000001/TK/00001','21/000002/TK/00002','21/000003/TK/00003'], 'S1-2026') e) x), 'ekspor CPL (lensa K2026)');
select harus_gagal($$select siporto.portofolio_mahasiswa('99/999999/TK/99998')$$, 'tidak ditemukan');

-- ======================================================== 9b. nilai mencurigakan & koreksi
reset role;
update siporto.nilai_mahasiswa set nilai = 166.67 where nim = '21/000002/TK/00002' and pi = 'a1'
  and portofolio_id = (select p.id from siporto.portofolio p where p.penawaran_id = uji_w('2025-2', 'UJI211101'));
set role authenticated;
call sebagai('dosenlain@ugm.ac.id');
select harus_gagal('select siporto.nilai_curiga()', 'Hanya admin');
select ok((select (r ->> 'curiga')::int = 1 from jsonb_array_elements(siporto.rekap_prodi('S1', 2025) -> 'rows') r), 'rekap: kelas dengan nilai > 100 ditandai');
call sebagai('cecep.pratama@ugm.ac.id');
select ok((select jsonb_array_length(x) = 1 and x -> 0 ->> 'nim' = '21/000002/TK/00002' and sama(x -> 0 -> 'nilai', 166.67) from (select siporto.nilai_curiga('S1') x) q),
  'daftar nilai mencurigakan (> 100)');
select ok((select (r ->> 'dikoreksi')::int = 1 and jsonb_array_length(r -> 'galat') = 2
         from (select siporto.koreksi_nilai(jsonb_build_array(
           jsonb_build_object('portofolio_id', (select siporto.nilai_curiga() -> 0 ->> 'portofolio_id'), 'nim', '21/000002/TK/00002', 'kode', 'a1', 'nilai', '60,5'),
           jsonb_build_object('portofolio_id', (select siporto.nilai_curiga() -> 0 ->> 'portofolio_id'), 'nim', '21/000002/TK/00002', 'kode', 'a1', 'nilai', 120),
           jsonb_build_object('portofolio_id', (select siporto.nilai_curiga() -> 0 ->> 'portofolio_id'), 'nim', '21/000009/TK/00009', 'kode', 'a1', 'nilai', 50))) r) x),
  'koreksi nilai: 1 berhasil (koma desimal), > 100 & NIM tak ada ditolak');
select ok(jsonb_array_length(siporto.nilai_curiga()) = 0, 'setelah koreksi: tidak ada nilai mencurigakan');
reset role;
select ok((select nilai_lama = 166.67 and nilai_baru = 60.5 from siporto.koreksi_nilai), 'koreksi tercatat (nilai lama → baru)');
update siporto.nilai_mahasiswa set nilai = 60 where nim = '21/000002/TK/00002' and pi = 'a1'
  and portofolio_id = (select p.id from siporto.portofolio p where p.penawaran_id = uji_w('2025-2', 'UJI211101'));
set role authenticated;

-- ======================================================== 9c. periksa NIM saat unggah nilai (NIM belum dikenal tetapi mirip)
reset role;
select ok(private.sp_nama_mirip('Rangga Uji Pratama W', 'RANGGA UJI PRATAMA WIJAYA') and private.sp_nama_mirip('Siti Uji Azzahra', 'SITI UJI AZ ZAHRA')
  and private.sp_nama_mirip('R. Uji P. Wijaya', 'Rangga Uji Pratama Wijaya') and private.sp_nama_mirip('Muhammad Uji Rizki', 'Muh. Rizki')
  and private.sp_nama_mirip('Suparno', 'suparno') and private.sp_nama_mirip('Nu''man Uji', 'NUMAN UJI'),
  'nama dianggap sama: terpotong, beda spasi, disingkat, kata tengah hilang, tanda baca');
select ok(not private.sp_nama_mirip('Mhs Satu', 'Mhs Dua') and not private.sp_nama_mirip('Budi Abdi Aji Arta', 'Budi Faisal Cahya A.S.')
  and not private.sp_nama_mirip('Dewi', 'Dewi Uji') and not private.sp_nama_mirip('', '') and not private.sp_nama_mirip(null, 'Mhs Satu') and not private.sp_nama_mirip('-', '-'),
  'nama berbeda, satu kata, atau kosong tidak dianggap sama');
insert into siporto.mahasiswa (nim, nama, jenjang) values ('23/111222/TK/33344', 'RANGGA UJI PRATAMA WIJAYA', 'S1'), ('23/111333/TK/33355', 'Rangga Uji Pratama', 'S1');
insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)   -- 33344: satu kelas; 33355 (nama hampir sama): dua kelas
select p.id, v.nim, 'a1', 80 from siporto.portofolio p
join (values ('UJI211103', '23/111222/TK/33344'), ('UJI211103', '23/111333/TK/33355'), ('UJI261101', '23/111333/TK/33355')) v(kode, nim) on p.penawaran_id = uji_w('2026-1', v.kode);
create or replace function public.cek1(p_nim text, p_nama text) returns jsonb language sql as $$
  select siporto.cek_nim(public.uji_w('2026-1', 'UJI261101'), jsonb_build_array(jsonb_build_object('nim', p_nim, 'nama', p_nama))) $$;
grant execute on function public.cek1(text, text) to authenticated;
set role authenticated;
call sebagai('triasaditya@ugm.ac.id');
select ok(siporto.cek_nim(uji_w('2026-1', 'UJI261101'), '[{"nim":"21/000001/TK/00001","nama":"Mhs Satu"},{"nim":" 21/000002/tk/00002","nama":"Mhs Dua"},
  {"nim":"22/999999/TK/99999","nama":"Mahasiswa Satu"}]') = '[]', 'NIM yang sudah punya nilai atau ada di data induk: tidak diperingatkan (huruf kecil & spasi dinormalkan)');
select ok(cek1('26/700001/TK/70001', 'Orang Baru') = '[]', 'mahasiswa baru yang tidak mirip siapa pun: tidak diperingatkan');
select ok((select jsonb_array_length(x) = 1 and x -> 0 -> 'mirip' = '[{"mk": 3, "nim": "21/000001/TK/00001", "nama": "Mhs Satu", "induk": false, "nama_sama": true}]'
         from (select cek1('22/000001/TK/00001', 'Mhs Satu') x) q), 'angkatan salah (NIU sama): NIM tercatat + jumlah kelasnya');
select ok(cek1('21/000002/TL/00002', 'Mhs Dua') -> 0 -> 'mirip' -> 0 ->> 'nim' = '21/000002/TK/00002', 'kode fakultas salah: terdeteksi lewat NIU');
select ok(cek1('21/000093/TK/00003', 'Mhs Tiga') -> 0 -> 'mirip' -> 0 ->> 'nim' = '21/000003/TK/00003', 'NIU salah: terdeteksi lewat nomor fakultas');
select ok(cek1('21/000093/PTK/00003', 'Mhs Lain') = '[]', 'nomor fakultas sama tetapi kode fakultas berbeda: bukan mirip');
select ok(cek1('23/11122/TK/33999', 'Rangga Uji Pratama W') -> 0 -> 'mirip' @> '[{"nim":"23/111222/TK/33344"}]', 'NIU & nomor fakultas salah: terdeteksi lewat nama (terpotong) seangkatan');
select ok((select x -> 0 ->> 'nim' = '23/111222/TK/33344' and x -> 1 ->> 'nim' = '23/111333/TK/33355' and jsonb_array_length(x) = 2
         from (select cek1('23/111229/TK/33344', 'Rangga Uji Pratama Wijaya') -> 0 -> 'mirip' x) q), 'dua orang bernama hampir sama: yang nomor fakultasnya sama ditampilkan lebih dulu');
select ok(cek1('26/800001/PTK/80001', 'Rangga Uji Pratama Wijaya') = '[]', 'nama sama tetapi angkatan berbeda (mis. S1 lanjut S2): tidak diperingatkan');
select ok(cek1('22/999989/TK/99999', 'Mahasiswa Satu') -> 0 -> 'mirip' = '[{"mk": 0, "nim": "22/999999/TK/99999", "nama": "Mahasiswa Satu", "induk": true, "nama_sama": true}]',
  'mirip mahasiswa yang hanya ada di data induk');
select ok(cek1('21/000014/TK/00004', 'Mhs Empat') = '[]', 'sisa data tanpa nilai (portofolionya sudah dihapus) tidak dijadikan acuan');
select ok((select jsonb_array_length(x -> 0 -> 'mirip') = 1 and x -> 0 -> 'mirip' -> 0 ->> 'nim' = '21/000001/TK/00001' from (select cek1('21/000001/TK/00002', 'Mhs Satu') x) q),
  'NIU milik A, nomor fakultas milik B: yang namanya cocok saja yang ditampilkan');
select ok((select jsonb_array_length(x -> 0 -> 'mirip') = 2 and not (x -> 0 -> 'mirip' -> 0 ->> 'nama_sama')::boolean and x -> 0 -> 'mirip' -> 0 ->> 'nim' = '21/000001/TK/00001'
         from (select cek1('21/000001/TK/00002', 'Nama Lain Sekali') x) q), 'tidak ada nama yang cocok: semua NIM mirip ditampilkan, NIU sama lebih dulu');
select ok((select jsonb_array_length(x) = 2 and x -> 0 ->> 'i' = '1' and x -> 0 ->> 'nim' = '22/000001/TK/00001' and x -> 0 ->> 'nama' = 'Mhs Satu' and x -> 1 ->> 'i' = '4'
         from (select siporto.cek_nim(uji_w('2026-1', 'UJI261101'), '[{"nim":"21/000002/TK/00002","nama":"Mhs Dua"},{"nim":"22/000001/tk/00001 ","nama":"Mhs Satu"},
           {"nim":"abc","nama":"x"},{"nama":"tanpa nim"},{"nim":"21/000093/TK/00003","nama":null}]') x) q), 'nomor urut baris benar; NIM kosong/salah format dilewati (ditolak saat dihitung)');
select ok(siporto.cek_nim(uji_w('2026-1', 'UJI261101'), '[]') = '[]' and siporto.cek_nim(uji_w('2026-1', 'UJI261101'), null) = '[]', 'daftar kosong');
select harus_gagal($$select siporto.cek_nim(uji_w('2026-1','UJI261101'), (select jsonb_agg('{}'::jsonb) from generate_series(1, 1001)))$$, 'Maksimal 1000');
call sebagai('herisutanta@ugm.ac.id');
select harus_gagal($$select cek1('22/000001/TK/00001', 'Mhs Satu')$$, 'tidak dapat membuat');
call sebagai('mhs1@mail.ugm.ac.id');
select harus_gagal($$select cek1('22/000001/TK/00001', 'Mhs Satu')$$, 'tidak memiliki akses');
select harus_gagal($$select private.sp_nama_mirip('a', 'b')$$, 'permission denied');
reset role;
delete from siporto.nilai_mahasiswa where nim like '23/111%'; delete from siporto.mahasiswa where nim like '23/111%';
drop function public.cek1(text, text);
set role authenticated;

-- ======================================================== 9d. NIM sudah dikenal tetapi namanya di file berbeda
reset role;
select ok(private.sp_nama_cocok('Rangga Uji Pratma', 'RANGGA UJI PRATAMA') and private.sp_nama_cocok('Shifa Uji Rizki', 'Syifa Uji Rizqi') and private.sp_nama_cocok('Rangga', 'Rangga Uji Pratama')
  and private.sp_nama_cocok('Pratama, Rangga Uji', 'Rangga Uji Pratama') and private.sp_nama_cocok('R. Uji P.', 'Rangga Uji Pratama'),
  'NIM sama: salah ketik nama, beda ejaan, satu kata, dibalik, disingkat dianggap orang yang sama');
select ok(not private.sp_nama_cocok('Mhs Satu', 'Mhs Dua') and not private.sp_nama_cocok('Muhammad Uji Fauzan', 'Muhammad Rizki Akbar')
  and not private.sp_nama_cocok('', 'Mhs Satu') and not private.sp_nama_cocok(null, null) and not private.sp_nama_cocok('A', 'B'), 'NIM sama: orang yang berbeda tetap terdeteksi');
insert into siporto.mahasiswa (nim, nama, jenjang) values ('23/111222/TK/33344', 'RANGGA UJI PRATAMA WIJAYA', 'S1'), ('23/111333/TK/33355', 'Rangga Uji Pratama', 'S1'), ('23/111444/PTK/33366', 'Magister Rekaan', 'S2');
insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
select p.id, m.nim, 'a1', 80 from siporto.portofolio p join siporto.mahasiswa m on m.nim like '23/111%' where p.penawaran_id = uji_w('2026-1', 'UJI211103');
create or replace function public.cek2(p_nim text, p_nama text) returns jsonb language sql as $$
  select siporto.cek_nama(public.uji_w('2026-1', 'UJI261101'), jsonb_build_array(jsonb_build_object('nim', p_nim, 'nama', p_nama))) $$;
grant execute on function public.cek2(text, text) to authenticated;
set role authenticated;
call sebagai('triasaditya@ugm.ac.id');
select ok(siporto.cek_nama(uji_w('2026-1', 'UJI261101'), '[{"nim":"21/000001/TK/00001","nama":"MHS  SATU"},{"nim":" 21/000002/tk/00002","nama":"Mhs Dua."},{"nim":"22/999999/TK/99999","nama":"Mahasiswa S."},
  {"nim":"26/700001/TK/70001","nama":"Orang Baru"},{"nim":"21/000003/TK/00003","nama":"-"},{"nim":"21/000003/TK/00003"},{"nim":"abc","nama":"x"},{"nama":"tanpa nim"}]') = '[]',
  'nama cocok, NIM belum dikenal, atau nama kosong: tidak diperingatkan');
select ok(cek2('21/000001/TK/00001', 'Mhs Dua') = '[{"i":0,"nim":"21/000001/TK/00001","nama":"Mhs Dua","tercatat":"Mhs Satu","mk":3,"induk":false,
  "mirip":[{"nim":"21/000002/TK/00002","nama":"Mhs Dua","mk":2,"induk":false}]}]', 'NIM milik orang lain: nama tercatat + NIM pemilik nama itu');
select ok(cek2('22/999999/TK/99999', 'Orang Lain') = '[{"i":0,"nim":"22/999999/TK/99999","nama":"Orang Lain","tercatat":"Mahasiswa Satu","mk":0,"induk":true,"mirip":[]}]',
  'NIM yang hanya ada di data induk juga dicek; nama tidak dikenal → tanpa saran NIM');
select ok((select jsonb_agg(m -> 'nim') = '["23/111333/TK/33355"]' from jsonb_array_elements(cek2('21/000001/TK/00001', 'RANGGA UJI PRATAMA') -> 0 -> 'mirip') m), 'saran NIM: bila ada nama yang persis sama, hanya itu');
select ok((select jsonb_agg(m -> 'nim' order by m -> 'nim') = '["23/111222/TK/33344", "23/111333/TK/33355"]' from jsonb_array_elements(cek2('21/000001/TK/00001', 'R. Uji Pratama') -> 0 -> 'mirip') m), 'saran NIM: nama disingkat → semua yang mungkin');
select ok(cek2('23/111333/TK/33355', 'Rangga Uji Pratama Wijaya') -> 0 -> 'mirip' -> 0 ->> 'nim' = '23/111222/TK/33344' and cek2('23/111222/TK/33344', 'Rangga Uji Pratama') -> 0 -> 'mirip' -> 0 ->> 'nim' = '23/111333/TK/33355'
  and cek2('23/111222/TK/33344', 'Rangga Uji P. Wijaya') = '[]', 'dua orang bernama hampir sama: tetap ditanyakan bila nama di file persis milik yang lain, tidak bila hanya disingkat');
select ok(cek2('23/111444/PTK/33366', 'Mhs Dua') -> 0 -> 'mirip' = '[]', 'saran NIM hanya dari kode fakultas yang sama (S2 tidak disarankan NIM S1)');
select ok((select jsonb_agg(x -> 'i') = '[1, 2]' from jsonb_array_elements(siporto.cek_nama(uji_w('2026-1', 'UJI261101'), '[{"nim":"21/000003/TK/00003","nama":"Mhs Tiga"},{"nim":"21/000001/tk/00001","nama":"Mhs Dua"},
  {"nim":"21/000002/TK/00002","nama":"Mhs Satu"}]')) x), 'dua nama tertukar: keduanya disebut dengan urutan baris yang benar');
select ok(siporto.cek_nama(uji_w('2026-1', 'UJI261101'), '[]') = '[]' and siporto.cek_nama(uji_w('2026-1', 'UJI261101'), null) = '[]', 'cek nama: daftar kosong');
select harus_gagal($$select siporto.cek_nama(uji_w('2026-1','UJI261101'), (select jsonb_agg('{}'::jsonb) from generate_series(1, 1001)))$$, 'Maksimal 1000');
call sebagai('herisutanta@ugm.ac.id');
select harus_gagal($$select cek2('21/000001/TK/00001', 'Mhs Dua')$$, 'tidak dapat membuat');
call sebagai('mhs1@mail.ugm.ac.id');
select harus_gagal($$select cek2('21/000001/TK/00001', 'Mhs Dua')$$, 'tidak memiliki akses');
reset role;
delete from siporto.nilai_mahasiswa where nim like '23/111%'; delete from siporto.mahasiswa where nim like '23/111%';

-- menyimpan: nama tercatat tidak ditimpa nama di file, kecuali lebih lengkap atau dosen memilihnya (ganti_nama)
create or replace function public.simpan_nama(p_nim text, p_nama text, p_ganti_nama jsonb default null) returns text language plpgsql security definer as $$
begin
  perform siporto.simpan_porto(public.uji_w('2026-1', 'UJI211103'), 'Z', jsonb_build_object('jumlah_cpmk', 1, 'cpl', '["a"]'::jsonb, 'ganti_nama', p_ganti_nama,
    'asesmen', '[{"cpmk":1,"tipe":"KUIS","deskripsi":"Kuis","bobot":100,"maks":100,"cpl":"a","pi":"a1"}]'::jsonb,
    'mahasiswa', jsonb_build_array(jsonb_build_object('nim', p_nim, 'nama', p_nama, 'skor', '{"1":60}'::jsonb))), true);
  return (select nama from siporto.mahasiswa where nim = p_nim);
end $$;
grant execute on function public.simpan_nama(text, text, jsonb) to authenticated;
set role authenticated;
call sebagai('herisutanta@ugm.ac.id');
select ok(simpan_nama('21/000001/TK/00001', 'Nama Keliru') = 'Mhs Satu', 'simpan: nama orang lain di file tidak menimpa nama tercatat');
select ok(simpan_nama('21/000001/TK/00001', 'Mhs Rekaan Lain Satu') = 'Mhs Satu', 'simpan: nama lebih panjang yang menyisipkan kata lain (bisa jadi orang lain) tidak dipakai');
select ok(simpan_nama('21/000001/TK/00001', 'Mhs Satu Lengkap') = 'Mhs Satu Lengkap', 'simpan: nama yang lebih lengkap melengkapi nama tercatat');
select ok(simpan_nama('21/000001/TK/00001', 'Mhs Satu') = 'Mhs Satu Lengkap', 'simpan: nama yang disingkat tidak memendekkan nama tercatat');
select ok(simpan_nama('21/000001/TK/00001', 'Mhs Satu', '["21/000002/TK/00002"]') = 'Mhs Satu Lengkap' and simpan_nama('21/000001/TK/00001', 'Mhs Satu', '"21/000001/TK/00001"') = 'Mhs Satu Lengkap',
  'simpan: ganti_nama untuk NIM lain atau berformat salah tidak berpengaruh');
select ok(simpan_nama('21/000001/TK/00001', 'Mhs Satu', '["21/000001/TK/00001"]') = 'Mhs Satu', 'simpan: dosen memilih memperbarui nama tercatat');
select ok(simpan_nama('26/700009/TK/70009', 'Orang Keliru') = 'Orang Keliru' and simpan_nama('26/700009/TK/70009', 'Nama Benar') = 'Nama Benar',
  'simpan: mahasiswa yang nilainya hanya di kelas ini mengikuti nama pada unggahan terakhir');
reset role;
select ok(private.sp_nama_lebih_lengkap('Rangga Uji Pratama', 'R. Uji P.') and private.sp_nama_lebih_lengkap('Rangga Uji Pratama', 'RANGGA UJI') and private.sp_nama_lebih_lengkap('Rangga', '-')
  and not private.sp_nama_lebih_lengkap('RANGGA UJI', 'Rangga Uji') and not private.sp_nama_lebih_lengkap('R. Uji Pratama', 'Rangga Uji P.') and not private.sp_nama_lebih_lengkap('-', 'Rangga'), 'nama lebih lengkap: terusan atau kepanjangan singkatan, bukan sekadar beda huruf besar');
delete from siporto.portofolio where penawaran_id = uji_w('2026-1', 'UJI211103') and kelas = 'Z'; delete from siporto.mahasiswa where nim = '26/700009/TK/70009';
drop function public.simpan_nama(text, text, jsonb); drop function public.cek2(text, text);
-- perbaikan akses 19 Des tetap ada: portofolio impor (pembuat kosong) pada MK tanpa pengampu tidak bisa ditimpa dosen lain
insert into siporto.penawaran (semester, mk_id) values ('2025-2', uji_mk('UJI211103'));
insert into siporto.portofolio (penawaran_id, kelas, sumber) values (uji_w('2025-2', 'UJI211103'), 'A', 'impor');
set role authenticated;
call sebagai('dosenlain@ugm.ac.id');
select harus_gagal($$select siporto.simpan_porto(uji_w('2025-2', 'UJI211103'), 'A', '{"jumlah_cpmk":1,"cpl":["a"],"asesmen":[{"cpmk":1,"tipe":"KUIS","deskripsi":"Kuis","bobot":100,"maks":100,"cpl":"a","pi":"a1"}],
  "mahasiswa":[{"nim":"21/000001/TK/00001","nama":"Mhs Satu","skor":{"1":50}}]}'::jsonb, true)$$, 'Hanya pembuat');
reset role;
delete from siporto.portofolio where penawaran_id = uji_w('2025-2', 'UJI211103'); delete from siporto.penawaran where id = uji_w('2025-2', 'UJI211103');
set role authenticated;

-- ======================================================== 10. hapus MK, kurikulum & padanan
call sebagai('cecep.pratama@ugm.ac.id');
select ok(siporto.hapus_mk(uji_mk('UJI211101')) = 'nonaktif', 'MK yang sudah dipakai hanya dinonaktifkan');
select ok(siporto.hapus_mk(uji_mk('UJI261199')) = 'dihapus', 'MK yang belum dipakai dihapus');
select ok(siporto.simpan_kurikulum('{"jenjang":"S2","tahun":2026,"nama":"Kurikulum 2026 S2","angkatan_mulai":2026,
  "cpl":[{"kode":"a","deskripsi":"CPL a"},{"kode":"b","deskripsi":"CPL b"}],"pi":[{"kode":"a1","deskripsi":"PI a1"},{"kode":"b1"}]}') = 'S2-2026', 'tambah kurikulum S2-2026');
select harus_gagal($$select siporto.simpan_kurikulum('{"jenjang":"S2","tahun":2026,"pi":[{"kode":"c1"}]}')$$, 'tidak punya CPL');
select ok(siporto.simpan_ekuivalen('S2-2021', 'S2-2026', '[{"asal":"a1","tujuan":"a1"},{"asal":"b1","tujuan":"b1"},{"asal":"","tujuan":"a1"}]') = 2, 'padanan PI S2-2021 → S2-2026');
select harus_gagal($$select siporto.simpan_ekuivalen('S1-2021', 'S2-2026', '[]')$$, 'jenjang yang sama');
call sebagai('triasaditya@ugm.ac.id');
select harus_gagal($$select siporto.simpan_kurikulum('{"jenjang":"S3","tahun":2030}')$$, 'Hanya admin');

call sebagai('cecep.pratama@ugm.ac.id');
select siporto.simpan_pengaturan('{"semester_aktif":"2026-1","semester_buka":[]}');
call sebagai('triasaditya@ugm.ac.id');
select ok(jsonb_array_length(siporto.mk_pilihan('2025-2')) = 0, 'semester ditutup admin → dosen tidak bisa membuat/ganti portofolio');
select harus_gagal($$select siporto.hitung_porto(uji_w('2025-2','UJI211101'), current_setting('uji.p')::jsonb)$$, 'tidak dapat membuat');

-- ======================================================== 11. daftar MK semester untuk sistem lain (private.sp_mk_semester)
reset role;
select ok((select count(*) from private.sp_mk_semester()) = 4, 'sp_mk_semester(): 4 MK semester aktif 2026-1');
select ok((select jsonb_array_length(pengampu) from private.sp_mk_semester('2025-2') where kode = 'UJI211101') = 2, 'sp_mk_semester: dua pengampu berurutan');

-- ======================================================== 12. anon tidak punya akses
set role anon;
select harus_gagal('select siporto.saya()', 'permission denied');
reset role;
select count(*) as audit_siporto from core.audit_log where skema = 'siporto';
\echo 'SEMUA UJI SIPORTO LULUS'
