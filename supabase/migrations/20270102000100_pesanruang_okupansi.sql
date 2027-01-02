-- =====================================================================
-- MyDTGD v2.0 - PESAN RUANG: DASHBOARD OKUPANSI RUANG (2 Jan 2027)
-- Permintaan Sekprodi S1 (Pak Cecep): bukti tingkat pemakaian tiap ruang, karena sering dikatakan "kehabisan ruang".
--
-- Okupansi = jam terpakai / jam tersedia. Jam tersedia sama untuk semua ruang: 07.00-19.00 (12 jam), Senin-Sabtu.
--   Jam, hari Sabtu, dan libur nasional bisa diubah di halamannya; semua hitungan dilakukan di browser
--   (pesanruang/js/okupansi-hitung.js). Database hanya mengirim pesanan apa adanya, jadi mengubah cara hitung tidak perlu migrasi.
--
-- Isi:
--   1. Aplikasi core 'okupansi' (akses dasar kosong). Superadmin MyDTGD otomatis; dwi.sapto@ dan hanifahdwi@ diberi admin.
--      Menambah atau mencabut orang: Pengguna & Akses -> orangnya -> Okupansi Ruang.
--      Admin = melihat + membetulkan kategori kegiatan. Pengguna/Pemantau = hanya melihat.
--      Admin Pesan Ruang dan pengelola Simulasi Jadwal TIDAK otomatis mendapat akses ini.
--   2. Tabel pesanruang.okupansi_kategori: kategori kegiatan yang dibetulkan manual. Selebihnya dikenali dari nama acaranya.
--   3. RPC pesanruang.okupansi(dari, sampai) dan pesanruang.okupansi_kategori_simpan(acara, kategori).
--   4. pesanruang.saya() + 'okupansi' (tombol di Pesan Ruang).
--
-- Jalankan SETELAH 20270101000100_pesanruang_jadwal.sql. Aman dijalankan ulang.
--   Bila 20270101000100 dijalankan ulang setelah ini, jalankan lagi berkas ini (saya() tertimpa).
-- Uji: supabase/tests/38_uji_okupansi.sql, uji_okupansi.js, uji_ui_okupansi.py (db_jadwal.sh).
-- =====================================================================

do $$
begin
  if to_regclass('pesanruang.jd_semester') is null then
    raise exception 'Jalankan dahulu 20270101000100_pesanruang_jadwal.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------- 1. aplikasi & akses
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('okupansi', 'Okupansi Ruang', './pesanruang/okupansi.html', '{}')
on conflict (id) do nothing;

insert into core.akses (orang_id, aplikasi_id, level, catatan)
select o.id, 'okupansi', 'admin', 'Dashboard okupansi ruang (keputusan 2 Jan 2027)'
from core.orang o where o.email in ('dwi.sapto@ugm.ac.id', 'hanifahdwi@ugm.ac.id')
on conflict (orang_id, aplikasi_id) do nothing;

-- ---------------------------------------------------------------- 2. kategori yang dibetulkan manual
create table if not exists pesanruang.okupansi_kategori (
  kunci        text primary key check (kunci <> '' and length(kunci) <= 500),
  kategori     text not null check (kategori in ('kuliah','praktikum','ujian','sidang','rapat','acara','bimbingan','lainnya')),
  diubah_oleh  uuid references core.orang(id) on delete set null,
  updated_at   timestamptz not null default now()
);
comment on table pesanruang.okupansi_kategori is 'Kategori kegiatan yang dibetulkan manual di dashboard okupansi. Kunci = nama acara huruf kecil, spasi dirapatkan. Yang tidak ada di sini dikenali otomatis dari namanya.';
alter table pesanruang.okupansi_kategori enable row level security;
revoke all on pesanruang.okupansi_kategori from public, anon, authenticated;
drop trigger if exists trg_audit on pesanruang.okupansi_kategori;
create trigger trg_audit after insert or update or delete on pesanruang.okupansi_kategori for each row execute function private.catat_audit('kunci');

create or replace function private.ok_kunci(p text)
returns text language sql immutable set search_path = '' as $$
  select lower(btrim(regexp_replace(coalesce(p, ''), '[[:space:]]+', ' ', 'g')))
$$;

create or replace function private.ok_cek(p_ubah boolean)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_lvl text := private.level_akses('okupansi');
begin
  if private.email_saya() is null then raise exception 'Silakan masuk lewat portal MyDTGD.' using errcode = '42501'; end if;
  if v_lvl is null then
    raise exception 'Dashboard okupansi ruang hanya untuk superadmin dan orang yang diberi akses Okupansi Ruang di Pengguna & Akses.' using errcode = '42501';
  end if;
  if p_ubah and v_lvl not in ('admin','superadmin') then
    raise exception 'Akses Anda hanya melihat. Mengubah kategori memerlukan level Admin di Okupansi Ruang.' using errcode = '42501';
  end if;
  return v_lvl;
end $$;

-- ---------------------------------------------------------------- 3. data dashboard
-- pesanan = [no ruang, hari ke- sejak p_dari, menit mulai, menit selesai, no acara, berulang (0/1), peserta].
-- "Lainnya" (ruang tanpa cek bentrok) bukan ruang sungguhan, jadi tidak ikut. Tanpa nama pemesan, email, atau PIC.
create or replace function pesanruang.okupansi(p_dari date, p_sampai date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lvl text := private.ok_cek(false); v jsonb;
begin
  if p_dari is null or p_sampai is null or p_sampai < p_dari or p_sampai - p_dari > 800 then
    raise exception 'Rentang tanggal tidak valid (paling panjang 800 hari).';
  end if;
  with b as materialized (
    select p.id, p.ruang_kode, p.tanggal, p.mulai, p.selesai, p.acara, p.tipe, p.peserta
    from pesanruang.pesanan p join pesanruang.ruang r on r.kode = p.ruang_kode and r.cek_bentrok
    where p.tanggal between p_dari and p_sampai
  ), ra as materialized (
    select r.kode, r.nama, r.kelompok, r.kapasitas, r.aktif, (row_number() over (order by r.urutan, r.kode) - 1)::int as i
    from pesanruang.ruang r where r.cek_bentrok and (r.aktif or exists (select 1 from b where b.ruang_kode = r.kode))
  ), ac as materialized (
    select x.acara, (row_number() over (order by x.acara) - 1)::int as i from (select distinct b.acara from b) x
  )
  select jsonb_build_object(
    'ruang', (select coalesce(jsonb_agg(jsonb_build_array(ra.kode, ra.nama, ra.kelompok, ra.kapasitas, ra.aktif) order by ra.i), '[]') from ra),
    'acara', (select coalesce(jsonb_agg(ac.acara order by ac.i), '[]') from ac),
    'pesanan', (select coalesce(jsonb_agg(jsonb_build_array(ra.i, b.tanggal - p_dari, (extract(epoch from b.mulai) / 60)::int, (extract(epoch from b.selesai) / 60)::int,
                  ac.i, case when b.tipe = 'berulang' then 1 else 0 end, b.peserta) order by b.tanggal, b.mulai, b.id), '[]')
                from b join ra on ra.kode = b.ruang_kode join ac on ac.acara = b.acara))
  into v;
  return v || jsonb_build_object(
    'dari', p_dari, 'sampai', p_sampai, 'hari_ini', private.pr_hari_ini(),
    'ubah', v_lvl in ('admin','superadmin'),
    'jadwal', private.level_akses('jadwal') is not null,
    'nama', (select o.nama from core.orang o where o.id = private.orang_saya()),
    -- bulan pertama yang datanya sudah lengkap (bukan satu-dua pesanan uji coba)
    'data_mulai', (select min(x.m) from (select date_trunc('month', p.tanggal)::date as m from pesanruang.pesanan p group by 1 having count(*) >= 20) x),
    'data_akhir', (select max(p.tanggal) from pesanruang.pesanan p),
    'kategori', (select coalesce(jsonb_object_agg(k.kunci, k.kategori), '{}') from pesanruang.okupansi_kategori k));
end $$;

-- p_kategori kosong = kembali ke pengenalan otomatis.
create or replace function pesanruang.okupansi_kategori_simpan(p_acara text, p_kategori text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_kunci text := private.ok_kunci(p_acara);
begin
  perform private.ok_cek(true);
  if v_kunci = '' then raise exception 'Nama acara kosong.'; end if;
  if nullif(btrim(p_kategori), '') is null then
    delete from pesanruang.okupansi_kategori where kunci = v_kunci;
  elsif p_kategori not in ('kuliah','praktikum','ujian','sidang','rapat','acara','bimbingan','lainnya') then
    raise exception 'Kategori tidak dikenal: %', p_kategori;
  else
    insert into pesanruang.okupansi_kategori (kunci, kategori, diubah_oleh) values (v_kunci, p_kategori, private.orang_saya())
    on conflict (kunci) do update set kategori = excluded.kategori, diubah_oleh = excluded.diubah_oleh, updated_at = now();
  end if;
end $$;

-- ---------------------------------------------------------------- 4. Pesan Ruang: tombol "Okupansi Ruang"
create or replace function pesanruang.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.orang_saya(); v_lvl text := private.pr_level();
begin
  return jsonb_build_object(
    'email', private.email_saya(),
    'terdaftar', v_id is not null,
    'nama', (select o.nama from core.orang o where o.id = v_id),
    'nama_gelar', (select d.nama_gelar from core.dosen d where d.orang_id = v_id),
    'jenis', to_jsonb(private.jenis_saya()),
    'level', v_lvl,
    'boleh_pesan', v_lvl is not null,
    'admin', coalesce(v_lvl in ('admin','superadmin'), false),
    'superadmin', coalesce(v_lvl = 'superadmin', false),
    'jadwal', private.level_akses('jadwal') is not null,
    'okupansi', private.level_akses('okupansi') is not null);
end $$;

-- ---------------------------------------------------------------- 5. hak panggil
revoke all on function private.ok_kunci(text), private.ok_cek(boolean) from public, anon, authenticated;
revoke all on function pesanruang.okupansi(date, date), pesanruang.okupansi_kategori_simpan(text, text), pesanruang.saya() from public, anon;
grant execute on function pesanruang.okupansi(date, date), pesanruang.okupansi_kategori_simpan(text, text), pesanruang.saya() to authenticated, service_role;

notify pgrst, 'reload schema';

-- Yang melihat tombol "Okupansi Ruang" (hasil ini tampil di SQL Editor; periksa daftarnya).
select o.nama, o.email, a.level, case a.aplikasi_id when '*' then 'superadmin MyDTGD' else 'akses Okupansi Ruang' end as dari
from core.akses a join core.orang o on o.id = a.orang_id where a.aplikasi_id in ('*', 'okupansi') order by a.aplikasi_id, o.nama;
