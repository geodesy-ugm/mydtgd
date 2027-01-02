-- Uji dashboard okupansi ruang (20270102000100). Jalankan lewat db_jadwal.sh; semua perubahan dibatalkan di akhir.
\set QUIET 1
\pset format unaligned
\pset tuples_only on
begin;
create temp table hasil (no serial, nama text, ok boolean);
create or replace function pg_temp.cek(p_nama text, p_ok boolean) returns void language sql as $$ insert into hasil (nama, ok) values (p_nama, coalesce(p_ok, false)) $$;
create or replace function pg_temp.masuk(p_email text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_email is null then '' else json_build_object('email', p_email, 'role', 'authenticated')::text end, true) $$;
create or replace function pg_temp.gagal(p_sql text, p_pola text) returns boolean language plpgsql as $$
begin execute p_sql; return false; exception when others then return sqlerrm ~* p_pola; end $$;

insert into core.orang (nama, email) select x.n, x.e from (values ('Uji Dwi Sapto', 'dwi.sapto@ugm.ac.id'), ('Uji Hanifah', 'hanifahdwi@ugm.ac.id'), ('Uji Sigit', 'sigitm@ugm.ac.id'), ('Uji Admin Ruang', 'uji.adminruang@ugm.ac.id'),
  ('Uji Super', 'uji.super@ugm.ac.id'), ('Uji Pemantau', 'uji.pemantau@ugm.ac.id')) x(n, e) where not exists (select 1 from core.orang o where o.email = x.e);
insert into core.akses (orang_id, aplikasi_id, level) select o.id, x.a, x.l from (values ('dwi.sapto@ugm.ac.id', 'okupansi', 'admin'), ('hanifahdwi@ugm.ac.id', 'okupansi', 'admin'), ('sigitm@ugm.ac.id', 'jadwal', 'admin'),
  ('uji.adminruang@ugm.ac.id', 'pesanruang', 'admin'), ('uji.super@ugm.ac.id', '*', 'superadmin'), ('uji.pemantau@ugm.ac.id', 'okupansi', 'pemantau')) x(e, a, l) join core.orang o on o.email = x.e on conflict do nothing;

-- 1. siapa yang melihat tombol
select pg_temp.masuk('dwi.sapto@ugm.ac.id');       select pg_temp.cek('dwi.sapto@ melihat tombol', (pesanruang.saya() ->> 'okupansi')::boolean);
select pg_temp.masuk('hanifahdwi@ugm.ac.id');      select pg_temp.cek('hanifahdwi@ melihat tombol', (pesanruang.saya() ->> 'okupansi')::boolean);
select pg_temp.masuk('uji.super@ugm.ac.id');       select pg_temp.cek('superadmin melihat tombol okupansi dan jadwal', (pesanruang.saya() ->> 'okupansi')::boolean and (pesanruang.saya() ->> 'jadwal')::boolean);
select pg_temp.masuk('sigitm@ugm.ac.id');          select pg_temp.cek('pengelola jadwal tidak melihat okupansi, tetap melihat jadwal', not (pesanruang.saya() ->> 'okupansi')::boolean and (pesanruang.saya() ->> 'jadwal')::boolean);
select pg_temp.masuk('uji.adminruang@ugm.ac.id');  select pg_temp.cek('admin Pesan Ruang saja tidak melihat okupansi', not (pesanruang.saya() ->> 'okupansi')::boolean and (pesanruang.saya() ->> 'admin')::boolean);
select pg_temp.cek('admin Pesan Ruang ditolak di RPC', pg_temp.gagal($q$select pesanruang.okupansi('2026-01-01','2026-01-31')$q$, 'hanya untuk superadmin'));
select pg_temp.masuk(null);                        select pg_temp.cek('tanpa login ditolak', pg_temp.gagal($q$select pesanruang.okupansi('2026-01-01','2026-01-31')$q$, 'masuk lewat portal'));
select pg_temp.cek('anon tidak punya hak panggil', not has_function_privilege('anon', 'pesanruang.okupansi(date,date)', 'execute') and not has_function_privilege('anon', 'pesanruang.okupansi_kategori_simpan(text,text)', 'execute')
  and not has_table_privilege('authenticated', 'pesanruang.okupansi_kategori', 'select'));

-- 2. isi data
delete from pesanruang.pesanan where tanggal between '2031-03-03' and '2031-03-09';
insert into pesanruang.pesanan (tanggal, mulai, selesai, ruang_kode, acara, pic, peserta, tipe) select '2031-03-04', x.a::time, x.z::time, x.r, x.n, 'PIC Rahasia', x.p, x.t from (values
  ('08:00', '10:00', 'III.1', 'Rapat  Uji', 20, 'harian'), ('13:00', '15:30', 'III.1', '3A Uji Coba', 60, 'berulang'), ('09:00', '11:00', 'Lainnya', 'Di luar', null, 'harian')) x(a, z, r, n, p, t);
select pg_temp.masuk('uji.pemantau@ugm.ac.id');
create temp table d as select pesanruang.okupansi('2031-03-03', '2031-03-09') v;
select pg_temp.cek('dua pesanan, ruang Lainnya tidak ikut', jsonb_array_length(v -> 'pesanan') = 2 and not (v -> 'ruang') @> '[["Lainnya"]]' and not v::text like '%Di luar%') from d;
select pg_temp.cek('hari, menit, peserta, dan tanda berulang benar', (v -> 'pesanan' -> 0) @> '[1,480,600,0,20]' and (v -> 'pesanan' -> 1 ->> 1)::int = 1 and (v -> 'pesanan' -> 1 ->> 2)::int = 780 and (v -> 'pesanan' -> 1 ->> 3)::int = 930 and (v -> 'pesanan' -> 1 ->> 5)::int = 1) from d;
select pg_temp.cek('nomor ruang dan acara menunjuk isi yang benar', v -> 'ruang' -> (v -> 'pesanan' -> 0 ->> 0)::int ->> 0 = 'III.1' and v -> 'acara' ->> (v -> 'pesanan' -> 0 ->> 4)::int = 'Rapat  Uji') from d;
select pg_temp.cek('tanpa PIC, email, atau nama pemesan', v::text not like '%PIC Rahasia%' and v::text not like '%@%') from d;
select pg_temp.cek('pemantau hanya melihat', not (v ->> 'ubah')::boolean) from d;
select pg_temp.cek('rentang terbalik dan terlalu panjang ditolak', pg_temp.gagal($q$select pesanruang.okupansi('2026-02-01','2026-01-01')$q$, 'tidak valid') and pg_temp.gagal($q$select pesanruang.okupansi('2024-01-01','2027-01-01')$q$, 'tidak valid'));

-- 3. kategori manual
select pg_temp.cek('pemantau tidak bisa mengubah kategori', pg_temp.gagal($q$select pesanruang.okupansi_kategori_simpan('Rapat Uji','acara')$q$, 'level Admin'));
select pg_temp.masuk('dwi.sapto@ugm.ac.id');
select pesanruang.okupansi_kategori_simpan('  Rapat   UJI ', 'acara');
select pg_temp.cek('kunci = huruf kecil, spasi dirapatkan', (pesanruang.okupansi('2031-03-03', '2031-03-09') -> 'kategori' ->> 'rapat uji') = 'acara');
select pesanruang.okupansi_kategori_simpan('Rapat Uji', 'sidang');
select pg_temp.cek('kategori bisa diganti, tidak ganda', (select count(*) = 1 and max(kategori) = 'sidang' from pesanruang.okupansi_kategori where kunci = 'rapat uji'));
select pesanruang.okupansi_kategori_simpan('Rapat Uji', null);
select pg_temp.cek('kosong = kembali otomatis', not exists (select 1 from pesanruang.okupansi_kategori where kunci = 'rapat uji'));
select pg_temp.cek('kategori asing dan nama kosong ditolak', pg_temp.gagal($q$select pesanruang.okupansi_kategori_simpan('X','pesta')$q$, 'tidak dikenal') and pg_temp.gagal($q$select pesanruang.okupansi_kategori_simpan('  ','acara')$q$, 'kosong'));

-- 4. mencabut akses lewat Pengguna & Akses
update core.akses set level = 'cabut' where aplikasi_id = 'okupansi' and orang_id = (select id from core.orang where email = 'dwi.sapto@ugm.ac.id');
select pg_temp.cek('akses dicabut = tombol dan data tertutup', not (pesanruang.saya() ->> 'okupansi')::boolean and pg_temp.gagal($q$select pesanruang.okupansi('2026-01-01','2026-01-31')$q$, 'hanya untuk superadmin'));
select pg_temp.cek('terdaftar sebagai aplikasi di Pengguna & Akses, tanpa akses bawaan', exists (select 1 from core.aplikasi where id = 'okupansi' and akses_dasar = '{}' and url = './pesanruang/okupansi.html'));

select case when ok then 'OK    ' else 'GAGAL ' end || nama from hasil order by no;
select count(*) filter (where ok) || ' OK, ' || count(*) filter (where not ok) || ' GAGAL' from hasil;
rollback;
