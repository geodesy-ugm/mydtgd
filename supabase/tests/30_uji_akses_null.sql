-- =====================================================================
-- Uji perbaikan kontrol akses NULL (migrasi 20261219000100_perbaikan_akses_null.sql).
-- Serangan yang dibuktikan pada uji penetrasi 19 Des 2026:
--   A. akun Google tak terdaftar / nonaktif (orang_saya() NULL) bisa menghapus/mengubah data hub KP & PRGG
--      dan tema PRGG milik orang lain bila tahu UUID-nya;
--   B. dosen mana pun bisa menimpa narasi portofolio SIPORTO hasil impor (dibuat_oleh NULL).
-- DB uji: tests/db_kp_hub.sh + migrasi 20261218* + 20261219000100. Berhenti pada kegagalan pertama.
-- Semua data uji dibuat dalam transaksi dan di-rollback di akhir.
-- =====================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email', e)::text, true) $$;
create or replace function pg_temp.harus_gagal(sql text, pesan text) returns void language plpgsql as $$
begin
  begin execute sql; exception when insufficient_privilege then raise notice 'OK  ditolak: % (%)', pesan, sqlerrm; return; end;
  raise exception 'GAGAL: seharusnya ditolak (42501): %', pesan;
end $$;
create or replace function pg_temp.cek(b boolean, pesan text) returns void language plpgsql as $$
begin
  if b is distinct from true then raise exception 'GAGAL: %', pesan; end if;
  raise notice 'OK  %', pesan;
end $$;

-- ---------- data uji (sebagai postgres) ----------
create temp table u (k text primary key, v text) on commit drop;
grant all on u to authenticated;
insert into u
select 'mhs', o.id::text from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.aktif and m.status = 'Aktif' order by o.email limit 1;
insert into u
select 'mhs2', o.id::text from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.aktif and m.status = 'Aktif' order by o.email offset 1 limit 1;
insert into u select 'mhs_email', email from core.orang where id = (select v::uuid from u where k = 'mhs');
insert into u select 'dosen', o.id::text from core.orang o join core.dosen d on d.orang_id = o.id where o.aktif order by o.email limit 1;
insert into u select 'dosen_email', email from core.orang where id = (select v::uuid from u where k = 'dosen');
insert into u select 'dosen2_email', o.email from core.orang o join core.dosen d on d.orang_id = o.id
  where o.aktif and not exists (select 1 from core.akses a where a.orang_id = o.id) and o.id <> (select v::uuid from u where k = 'dosen')
  order by o.email limit 1;
insert into u select 'per', id::text from sipintas.prgg_periode order by id limit 1;
insert into u select 'ta', t.id::text from sipintas.tugas_akhir t where t.jenis = 'skripsi' order by t.id limit 1;

with x as (insert into sipintas.kp_daftar (ketua_id, status, kunci_anggota)
  values ((select v::uuid from u where k = 'mhs'), 'draf', false) returning id)
insert into u select 'kp', id::text from x;
insert into sipintas.kp_daftar_anggota (daftar_id, mahasiswa_id, status)
  values ((select v::uuid from u where k = 'kp'), (select v::uuid from u where k = 'mhs'), 'diterima'),
         ((select v::uuid from u where k = 'kp'), (select v::uuid from u where k = 'mhs2'), 'minta_keluar');
with x as (insert into sipintas.kp_logbook (daftar_id, mahasiswa_id, minggu_ke, kegiatan)
  values ((select v::uuid from u where k = 'kp'), (select v::uuid from u where k = 'mhs'), 1, 'asli') returning id)
insert into u select 'kplog', id::text from x;
with x as (insert into sipintas.prgg_daftar (periode_id, ketua_id, status, kunci_anggota)
  values ((select v::uuid from u where k = 'per'), (select v::uuid from u where k = 'mhs'), 'draf', false) returning id)
insert into u select 'pg', id::text from x;
insert into sipintas.prgg_daftar_anggota (daftar_id, mahasiswa_id, status)
  values ((select v::uuid from u where k = 'pg'), (select v::uuid from u where k = 'mhs'), 'diterima');
with x as (insert into sipintas.prgg_bimbingan (daftar_id, mahasiswa_id, tanggal, topik)
  values ((select v::uuid from u where k = 'pg'), (select v::uuid from u where k = 'mhs'), current_date, 'asli') returning id)
insert into u select 'pgb', id::text from x;
with x as (insert into sipintas.prgg_tema (periode_id, dosen_id, judul)
  values ((select v::uuid from u where k = 'per'), (select v::uuid from u where k = 'dosen'), 'Tema asli') returning id)
insert into u select 'tema', id::text from x;
insert into sipintas.prgg_daftar_atur (periode_id, tema_buka) values ((select v::uuid from u where k = 'per'), true)
  on conflict (periode_id) do update set tema_buka = true;
-- portofolio "hasil impor" sintetis (dibuat_oleh NULL), mata kuliah uji UJI-NULL-01
with mk as (insert into siporto.mata_kuliah (kurikulum_id, kode, nama) values ((select id from siporto.kurikulum order by id limit 1), 'UJINULL01', 'MK Uji Akses NULL') returning id),
     w as (insert into siporto.penawaran (semester, mk_id) select '2033-1', id from mk returning id),
     p as (insert into siporto.portofolio (penawaran_id, kelas, sumber, evaluasi) select id, 'A', 'impor', 'narasi asli' from w returning id)
insert into u select 'porto', id::text from p;
insert into u select 'porto_narasi', coalesce(evaluasi, '') from siporto.portofolio where id = (select v::uuid from u where k = 'porto');
-- akun nonaktif: mahasiswa2 dinonaktifkan sementara (mis. sudah lulus) -> orang_saya() NULL
insert into u select 'nonaktif_email', email from core.orang where id = (select v::uuid from u where k = 'mhs2');
update core.orang set aktif = false where id = (select v::uuid from u where k = 'mhs2');

select pg_temp.cek((select count(*) from u) >= 15, 'data uji siap (' || (select count(*) from u) || ' kunci)');

-- ---------- A. akun tak terdaftar & nonaktif ----------
set local role authenticated;
do $$
declare e text; s text;
begin
  foreach e in array array['penyusup.uji@gmail.com', (select v from u where k = 'nonaktif_email')] loop
    perform pg_temp.sebagai(e);
    foreach s in array array[
      format('select sipintas.kp_logbook_hapus(%L)', (select v from u where k = 'kplog')),
      format('select sipintas.kp_logbook_simpan(%L, %L::jsonb)', (select v from u where k = 'kp'), jsonb_build_object('id', (select v from u where k = 'kplog'), 'minggu_ke', 1, 'kegiatan', 'DIUBAH')),
      format('select sipintas.kp_daftar_hapus(%L)', (select v from u where k = 'kp')),
      format('select sipintas.kp_daftar_simpan(%L, %L::jsonb)', (select v from u where k = 'kp'), '{"instansi":"DIUBAH"}'),
      format('select sipintas.kp_daftar_ajukan(%L)', (select v from u where k = 'kp')),
      format('select sipintas.kp_daftar_berangkat(%L)', (select v from u where k = 'kp')),
      format('select sipintas.kp_daftar_selesai(%L, %L::jsonb)', (select v from u where k = 'kp'), '{}'),
      format('select sipintas.kp_daftar_putus_keluar(%L, %L, true)', (select v from u where k = 'kp'), (select v from u where k = 'mhs2')),
      format('select sipintas.kp_daftar_undang(%L, %L)', (select v from u where k = 'kp'), '22/000000/TK/00000'),
      format('select sipintas.prgg_daftar_hapus(%L)', (select v from u where k = 'pg')),
      format('select sipintas.prgg_daftar_simpan(%L, %L::jsonb)', (select v from u where k = 'pg'), '{"judul":"DIUBAH"}'),
      format('select sipintas.prgg_daftar_ajukan(%L)', (select v from u where k = 'pg')),
      format('select sipintas.prgg_daftar_undang(%L, %L)', (select v from u where k = 'pg'), '22/000000/TK/00000'),
      format('select sipintas.prgg_bimbingan_hapus(%L)', (select v from u where k = 'pgb')),
      format('select sipintas.prgg_tema_hapus(%L)', (select v from u where k = 'tema')),
      format('select sipintas.prgg_tema_simpan(%L::jsonb)', jsonb_build_object('id', (select v from u where k = 'tema'), 'judul', 'DIUBAH'))
    ] loop
      perform pg_temp.harus_gagal(s, left(e, 14) || ': ' || substring(s from 'sipintas\.[a-z_]+'));
    end loop;
  end loop;
end $$;
reset role;
select pg_temp.cek((select count(*) from sipintas.kp_logbook where id = (select v::uuid from u where k = 'kplog') and kegiatan = 'asli') = 1, 'logbook KP utuh');
select pg_temp.cek((select count(*) from sipintas.kp_daftar where id = (select v::uuid from u where k = 'kp') and status = 'draf') = 1, 'pengajuan KP utuh');
select pg_temp.cek((select count(*) from sipintas.prgg_daftar where id = (select v::uuid from u where k = 'pg') and judul is null) = 1, 'pengajuan PRGG utuh');
select pg_temp.cek((select count(*) from sipintas.prgg_bimbingan where id = (select v::uuid from u where k = 'pgb')) = 1, 'bimbingan PRGG utuh');
select pg_temp.cek((select count(*) from sipintas.prgg_tema where id = (select v::uuid from u where k = 'tema') and judul = 'Tema asli') = 1, 'tema PRGG utuh');

-- ---------- pemilik sah tetap bisa (perilaku normal tidak berubah) ----------
set local role authenticated;
select pg_temp.sebagai((select v from u where k = 'mhs_email'));
select pg_temp.cek((sipintas.kp_daftar_simpan((select v::uuid from u where k = 'kp'), '{"instansi":"PT Uji"}'::jsonb)) is not null, 'ketua KP tetap bisa menyimpan pengajuan');
select sipintas.kp_logbook_hapus((select v::uuid from u where k = 'kplog'));
select sipintas.prgg_bimbingan_hapus((select v::uuid from u where k = 'pgb'));
select pg_temp.sebagai((select v from u where k = 'dosen_email'));
select sipintas.prgg_tema_hapus((select v::uuid from u where k = 'tema'));
reset role;
select pg_temp.cek((select count(*) from sipintas.kp_logbook where id = (select v::uuid from u where k = 'kplog')) = 0, 'mahasiswa penulis tetap bisa menghapus logbook KP miliknya');
select pg_temp.cek((select count(*) from sipintas.prgg_bimbingan where id = (select v::uuid from u where k = 'pgb')) = 0, 'mahasiswa pencatat tetap bisa menghapus bimbingan PRGG miliknya');
select pg_temp.cek((select count(*) from sipintas.prgg_tema where id = (select v::uuid from u where k = 'tema')) = 0, 'dosen pengusul tetap bisa menghapus temanya');

-- ---------- B. narasi portofolio SIPORTO hasil impor ----------
set local role authenticated;
select pg_temp.sebagai((select v from u where k = 'dosen2_email'));
select pg_temp.harus_gagal(format('select siporto.simpan_narasi(%L, %L, %L)', (select v from u where k = 'porto'), 'DIUBAH ORANG LAIN', 'x'),
  'dosen tak terkait menimpa narasi portofolio impor');
reset role;
select pg_temp.cek((select coalesce(evaluasi, '') from siporto.portofolio where id = (select v::uuid from u where k = 'porto')) = (select v from u where k = 'porto_narasi'),
  'narasi portofolio impor utuh');

rollback;
\echo 'SELESAI: 30_uji_akses_null semua lulus'
