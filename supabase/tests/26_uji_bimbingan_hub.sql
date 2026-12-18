-- =====================================================================
-- Uji SIPINTAS Skripsi · log bimbingan lewat Hub Mahasiswa (migrasi 20261208003100).
-- DB uji: db_lengkap.sh + migrasi 20261122* … 20261208*. Berhenti pada kegagalan pertama.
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
grant execute on all functions in schema pg_temp to authenticated;

-- ---------- persiapan: 2 mahasiswa uji; M1 punya skripsi dengan DPS HST + pendamping RAN; M2 belum punya pembimbing ----------
reset role;
insert into core.orang (email, nama) values ('mhs.bimbingan1@mail.ugm.ac.id', 'Mhs Bimbingan Satu'), ('mhs.bimbingan2@mail.ugm.ac.id', 'Mhs Bimbingan Dua'),
  ('mhs.bimbingan3@mail.ugm.ac.id', 'Mhs Tanpa Akses') on conflict (email) do nothing;
insert into core.mahasiswa (orang_id, nim)
select o.id, x.nim from core.orang o join (values ('mhs.bimbingan1@mail.ugm.ac.id', '23/577001/TK/57001'),
  ('mhs.bimbingan2@mail.ugm.ac.id', '23/577002/TK/57002'), ('mhs.bimbingan3@mail.ugm.ac.id', '23/577003/TK/57003')) x(e, nim) on o.email = x.e
on conflict do nothing;
insert into core.akses (orang_id, aplikasi_id, level)
select id, 'skripsilog', 'pengguna' from core.orang where email in ('mhs.bimbingan1@mail.ugm.ac.id', 'mhs.bimbingan2@mail.ugm.ac.id') on conflict do nothing;
insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal)
select 'f0000000-0000-0000-0000-000000000001', 'skripsi', id, 'bimbingan', 'Pemetaan Uji Bimbingan' from core.orang where email = 'mhs.bimbingan1@mail.ugm.ac.id';
insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal)
select 'f0000000-0000-0000-0000-000000000002', 'skripsi', id, 'bimbingan', 'Belum ada DPS' from core.orang where email = 'mhs.bimbingan2@mail.ugm.ac.id';
insert into sipintas.tugas_akhir (id, jenis, mahasiswa_id, status, judul_proposal)
select 'f0000000-0000-0000-0000-000000000003', 'skripsi', id, 'bimbingan', 'Tanpa akses hub' from core.orang where email = 'mhs.bimbingan3@mail.ugm.ac.id';
insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values
  ('f0000000-0000-0000-0000-000000000001', 1, pg_temp.dosen('HST')), ('f0000000-0000-0000-0000-000000000001', 2, pg_temp.dosen('RAN')),
  ('f0000000-0000-0000-0000-000000000003', 1, pg_temp.dosen('HST'));

-- ---------- 1. Hub: profil & akses ----------
set role authenticated;
select pg_temp.sebagai('mhs.bimbingan1@mail.ugm.ac.id');
do $$ declare p jsonb; r jsonb; begin
  p := sipintas.hub_mhs_saya();
  assert (p ->> 'skripsi')::boolean, 'tab skripsi terbuka: ' || p::text;
  r := sipintas.bimbingan_hub_saya();
  assert (r -> 'ta' ->> 'boleh_catat')::boolean and (r -> 'ta' ->> 'ke_berikut')::int = 1, r::text;
  assert jsonb_array_length(r -> 'ta' -> 'pembimbing') = 2, 'dua pembimbing';
  raise notice 'OK  Hub: tab Skripsi terbuka (akses skripsilog), DPS sudah ditetapkan → boleh mencatat';
end $$;
select pg_temp.sebagai('mhs.bimbingan3@mail.ugm.ac.id');
do $$ begin
  assert not (sipintas.hub_mhs_saya() ->> 'skripsi')::boolean, 'tanpa akses: tab tertutup';
  assert sipintas.bimbingan_hub_saya() is null, 'tanpa akses: null';
end $$;
select pg_temp.harus_gagal($$select sipintas.bimbingan_catat('{"ke":1,"tanggal":"2026-12-01","topik":"x"}')$$, 'mahasiswa tanpa akses jembatan mencatat');
select pg_temp.sebagai('mhs.bimbingan2@mail.ugm.ac.id');
select pg_temp.harus_gagal($$select sipintas.bimbingan_catat('{"ke":1,"tanggal":"2026-12-01","topik":"x"}')$$, 'sebelum DPS ditetapkan');

-- ---------- 2. mahasiswa mencatat; validasi ----------
select pg_temp.sebagai('mhs.bimbingan1@mail.ugm.ac.id');
select pg_temp.harus_gagal($$select sipintas.bimbingan_catat('{"ke":1,"tanggal":"2026-12-01","topik":""}')$$, 'topik kosong');
select pg_temp.harus_gagal($$select sipintas.bimbingan_catat('{"ke":1,"tanggal":"2099-01-01","topik":"x"}')$$, 'tanggal masa depan');
select pg_temp.harus_gagal($$select sipintas.bimbingan_catat('{"ke":1,"tanggal":"2026-12-01","topik":"x","progres":120}')$$, 'progres > 100');
select pg_temp.harus_gagal($$select sipintas.bimbingan_catat('{"ke":1,"tanggal":"2026-12-01","topik":"x","link":"javascript:alert(1)"}')$$, 'tautan bukan http');
do $$ declare r jsonb; begin
  r := sipintas.bimbingan_catat('{"ke":1,"tanggal":"2026-11-20","topik":"Diskusi rumusan masalah","catatan":"Disarankan mempersempit area studi.","link":"https://drive.google.com/x","progres":10}');
  r := sipintas.bimbingan_catat('{"ke":2,"tanggal":"2026-12-01","topik":"Metode & data","progres":25}');
  assert jsonb_array_length(r -> 'log') = 2 and (r -> 'log' -> 0 ->> 'ke')::int = 2, 'urut terbaru dulu: ' || r::text;
  assert (r -> 'ta' ->> 'ke_berikut')::int = 3, 'ke berikut';
  raise notice 'OK  mahasiswa mencatat bimbingan ke-1 & ke-2 (topik, catatan, tautan, progres)';
end $$;
select pg_temp.harus_gagal($$select sipintas.bimbingan_catat('{"ke":2,"tanggal":"2026-12-02","topik":"duplikat"}')$$, 'bimbingan ke- ganda');
select id as b1 from sipintas.bimbingan_hub_saya() r, jsonb_to_recordset(r -> 'log') x(id uuid, ke int) where ke = 1 \gset
select pg_temp.harus_gagal(format($$select sipintas.bimbingan_ubah(%L, '{"ke":1,"tanggal":"2026-11-20","topik":"diubah mhs"}')$$, :'b1'), 'mahasiswa mengubah entri');
select pg_temp.harus_gagal(format($$select sipintas.bimbingan_hapus(%L)$$, :'b1'), 'mahasiswa menghapus entri');
select pg_temp.harus_gagal(format($$select sipintas.bimbingan_tanggapi(%L, 'oke')$$, :'b1'), 'mahasiswa memberi tanggapan dosen');
select pg_temp.harus_gagal($$select sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000003')$$, 'mahasiswa membuka log orang lain');

-- ---------- 3. dosen pembimbing: tanggapan, ubah, hapus ----------
select pg_temp.sebagai(pg_temp.email('HST'));
do $$ declare r jsonb; b uuid; begin
  r := sipintas.bimbingan_daftar('skripsi', 'saya');
  assert exists (select 1 from jsonb_array_elements(r) e where e ->> 'id' = 'f0000000-0000-0000-0000-000000000001'
                 and (e ->> 'jumlah')::int = 2 and (e ->> 'progres')::int = 25 and (e ->> 'belum_ditanggapi')::int = 2), 'daftar dosen: ' || r::text;
  select (e ->> 'id')::uuid into b from jsonb_array_elements(sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001') -> 'log') e where (e ->> 'ke')::int = 1;
  r := sipintas.bimbingan_tanggapi(b, 'Setuju, lanjutkan ke kajian pustaka.');
  assert (r ->> 'boleh_ubah')::boolean and jsonb_array_length(r -> 'log' -> 1 -> 'tanggapan') = 1, r::text;
  r := sipintas.bimbingan_ubah(b, '{"ke":1,"tanggal":"2026-11-21","topik":"Diskusi rumusan masalah (dikoreksi DPS)","progres":12}');
  assert exists (select 1 from jsonb_array_elements(r -> 'log') e where e ->> 'id' = b::text and e ->> 'tanggal' = '2026-11-21'
                 and (e ->> 'progres')::int = 12 and e ->> 'diubah_oleh' is not null), 'diubah DPS: ' || r::text;
  raise notice 'OK  DPS: daftar mahasiswa bimbingan (jumlah, progres, belum ditanggapi), memberi tanggapan, mengubah entri';
end $$;
select pg_temp.sebagai(pg_temp.email('RAN'));    -- pembimbing pendamping
do $$ declare r jsonb; b uuid; c uuid; begin
  select (e ->> 'id')::uuid into b from jsonb_array_elements(sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001') -> 'log') e where (e ->> 'ke')::int = 1;
  r := sipintas.bimbingan_tanggapi(b, 'Tambahkan dua referensi jurnal terbaru.');
  select (t ->> 'id')::uuid into c from jsonb_array_elements(r -> 'log' -> 1 -> 'tanggapan') t where (t ->> 'milik_saya')::boolean;
  r := sipintas.bimbingan_tanggapi(b, 'Tambahkan tiga referensi jurnal terbaru.', c);
  assert exists (select 1 from jsonb_array_elements(r -> 'log' -> 1 -> 'tanggapan') t where t ->> 'id' = c::text and t ->> 'isi' like 'Tambahkan tiga%'), 'ubah tanggapan sendiri';
  raise notice 'OK  pembimbing pendamping: memberi & mengubah tanggapannya sendiri';
end $$;
select (t ->> 'id') as c_hst from jsonb_array_elements(sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001') -> 'log' -> 1 -> 'tanggapan') t
 where t ->> 'isi' like 'Setuju%' \gset
select (e ->> 'id') as b1x from jsonb_array_elements(sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001') -> 'log') e where (e ->> 'ke')::int = 1 \gset
select pg_temp.harus_gagal(format($$select sipintas.bimbingan_tanggapi(%L, 'ubah punya orang', %L)$$, :'b1x', :'c_hst'),
  'mengubah tanggapan dosen lain');
select pg_temp.harus_gagal(format($$select sipintas.bimbingan_tanggapan_hapus(%L)$$, :'c_hst'), 'menghapus tanggapan dosen lain');
select pg_temp.sebagai(pg_temp.email('YLK'));    -- dosen lain (bukan pembimbing)
select pg_temp.harus_gagal($$select sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001')$$, 'dosen non-pembimbing membuka log');
select pg_temp.harus_gagal($$select sipintas.bimbingan_daftar('skripsi', 'semua')$$, 'dosen biasa memantau semua');
select pg_temp.sebagai(pg_temp.email('HST'));
do $$ declare r jsonb; b uuid; begin
  select (e ->> 'id')::uuid into b from jsonb_array_elements(sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001') -> 'log') e where (e ->> 'ke')::int = 2;
  r := sipintas.bimbingan_hapus(b);
  assert jsonb_array_length(r -> 'log') = 1, 'satu tersisa';
  raise notice 'OK  DPS menghapus entri';
end $$;

-- ---------- 4. pemantau / pejabat / admin: baca saja ----------
select pg_temp.sebagai('cecep.pratama@ugm.ac.id');     -- pemantau skripsi + Sekprodi
do $$ declare r jsonb; begin
  r := sipintas.bimbingan_daftar('skripsi', 'semua');
  assert exists (select 1 from jsonb_array_elements(r) e where e ->> 'id' = 'f0000000-0000-0000-0000-000000000001'), 'pemantau melihat semua';
  r := sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001');
  assert r ->> 'peran' = 'pantau' and not (r ->> 'boleh_ubah')::boolean, r::text;
end $$;
select pg_temp.harus_gagal(format($$select sipintas.bimbingan_ubah(%L, '{"ke":1,"tanggal":"2026-11-21","topik":"x"}')$$, :'b1x'), 'pemantau mengubah');
select pg_temp.sebagai('helmy@ugm.ac.id');             -- admin skripsi
do $$ begin assert (sipintas.bimbingan_log('f0000000-0000-0000-0000-000000000001') ->> 'peran') = 'pantau'; end $$;
reset role;
insert into core.eksekutif (email, jabatan) values ('triasaditya@ugm.ac.id', 'Ketua Departemen') on conflict do nothing;
set role authenticated;
select pg_temp.sebagai('triasaditya@ugm.ac.id');
do $$ declare r jsonb; begin
  if exists (select 1 from core.orang where email = 'triasaditya@ugm.ac.id') then
    r := sipintas.bimbingan_daftar('skripsi', 'semua');
    assert jsonb_array_length(r) >= 1, 'pejabat memantau';
    raise notice 'OK  admin, pemantau, dan pejabat (eksekutif) memantau seluruh log (baca saja)';
  end if;
end $$;
reset role;
-- audit tercatat
do $$ begin
  assert (select count(*) from core.audit_log where tabel in ('ta_bimbingan','ta_bimbingan_catatan')) >= 6, 'audit';
  raise notice 'OK  semua perubahan tercatat di core.audit_log';
end $$;
\echo SELESAI 26_uji_bimbingan_hub: semua lulus
