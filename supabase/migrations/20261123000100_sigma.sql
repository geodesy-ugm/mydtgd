-- =====================================================================
-- MyDTGD v2.0 — SIGMA (23 Nov 2026)
-- Sistem Informasi Geodesi Manajemen Broadcast & Angket · Departemen Teknik Geodesi FT UGM
--
-- Pengganti spreadsheet "00_Database SIGMA" (Alumni, Non-Alumni, User, DosenTendik, Antrean), "Log Broadcast",
-- "Data Ajuan UNSUBSCRIBE", "Data Sebaran Lokasi Alumni", "Autentifikasi SIGMA", file draf HTML di folder Drive
-- "Broadcast", dan 6 GAS (Auth, DB Alumni, DB Non-Alumni, Broadcast, Kirim Broadcast, Statistik) — semuanya web app
-- "ANYONE_ANONYMOUS" tanpa token: siapa pun yang tahu URL bisa mengunduh seluruh email alumni (getData), menambah/
-- mengubah/menghapus data (addCSV/edit/delete), atau mengirim email atas nama departemen (sendBroadcast).
--
-- * sigma.alumni / sigma.mitra (Non-Alumni) / sigma.pengguna_lulusan (User): daftar penerima.
-- * sigma.berhenti     : email yang berhenti berlangganan → tidak pernah dikirimi lagi (semua daftar) dan baris
--                        alumni/mitra/pengguna dengan email itu otomatis "Tidak aktif".
-- * sigma.newsletter   : draf newsletter (isian formulir + HTML hasil). Draf TIDAK lagi berupa file di Drive, jadi
--                        pratinjau langsung dari database.
-- * sigma.broadcast + sigma.kirim : satu baris per broadcast + satu baris per penerima (antrean). Penerima dihitung di
--                        database dari filter (tidak dikirim dari browser), lalu GAS pengirim di akun official
--                        geodesi@ugm.ac.id mengambil antrean lewat gerbang.sigma_ambil (bertoken), mengirim dengan
--                        MailApp sesuai sisa kuota harian, dan melapor lewat gerbang.sigma_lapor. Kuota habis →
--                        sisa antrean otomatis dilanjutkan pemicu berikutnya (tidak macet seperti Antrean lama).
-- * gerbang.sigma_berhenti : halaman publik berhenti berlangganan (tanpa login).
--
-- Hak akses (keputusan Calvin 23 Nov 2026):
--   * Admin = superadmin (Calvin): tambah/ubah/hapus/impor alumni, mitra, pengguna lulusan; berhenti berlangganan; milis.
--   * Pengguna (THL & pengguna SIGMA lama): melihat semua data, membuat/mengubah newsletter, mengirim broadcast,
--     melihat riwayat. Diberikan per orang lewat core.akses (aplikasi sigma, level pengguna) — bukan akses dasar THL.
--   * Pengaturan pengirim, token GAS: superadmin.
--   * Tidak ada INSERT/UPDATE/DELETE langsung dari browser: semua tulis lewat RPC (diperiksa di database).
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `sigma` (dan `gerbang` bila belum).
-- Jalankan SETELAH 20261122001500_laporgeodesi.sql, lalu _impor_lokal/15_impor_sigma.sql. Aman dijalankan ulang.
-- =====================================================================

create schema if not exists sigma;
create schema if not exists gerbang;

-- ---------------------------------------------------------------- pengaturan & referensi
create table if not exists sigma.pengaturan (
  id             boolean primary key default true check (id),
  url_publik     text not null default 'https://sms.ft.ugm.ac.id/dtgd/sigma/'
                 check (url_publik ~ '^https?://[^\s<>"]+/$'),
  nama_pengirim  text not null default 'Departemen Teknik Geodesi UGM',
  balas_ke       text default 'geodesi@ugm.ac.id',
  alamat_to      text not null default 'noreply-geodesi@ugm.ac.id',
  gas_url        text check (gas_url is null or gas_url ~ '^https://script\.google\.com/macros/s/[A-Za-z0-9_-]+/exec$'),
  ukuran_bcc     smallint not null default 50 check (ukuran_bcc between 1 and 100),
  diubah_oleh    uuid references core.orang(id),
  updated_at     timestamptz not null default now()
);
comment on column sigma.pengaturan.url_publik is 'Alamat folder sigma/ di server (gambar template & halaman berhenti berlangganan dipakai di email).';
comment on column sigma.pengaturan.alamat_to is 'Alamat "To" pada mode BCC (penerima asli hanya di BCC).';
comment on column sigma.pengaturan.gas_url is 'URL web app GAS SIGMA Pengirim (akun official): tombol "Kirim sekarang" & unggah gambar.';
insert into sigma.pengaturan (id) values (true) on conflict (id) do nothing;

create table if not exists sigma.provinsi (
  nama     text primary key,
  bujur    numeric(7,3) not null,
  lintang  numeric(6,3) not null,
  urutan   smallint not null
);
insert into sigma.provinsi (urutan, nama, bujur, lintang) values
  (1,'Aceh',96.912,4.226),(2,'Sumatera Utara',99.058,2.188),(3,'Sumatera Selatan',104.17,-3.213),(4,'Sumatera Barat',100.465,-0.849),
  (5,'Bengkulu',102.342,-3.556),(6,'Riau',101.815,0.509),(7,'Kepulauan Riau',105.405,1.481),(8,'Jambi',102.716,-1.699),
  (9,'Lampung',105.022,-4.917),(10,'Kepulauan Bangka Belitung',106.556,-2.45),(11,'Kalimantan Barat',111.121,-0.087),
  (12,'Kalimantan Tengah',113.416,-1.606),(13,'Kalimantan Selatan',115.44,-3.002),(14,'Kalimantan Timur',116.451,0.455),
  (15,'Kalimantan Utara',116.246,2.915),(16,'Banten',106.109,-6.456),(17,'DKI Jakarta',106.834,-6.199),(18,'Jawa Barat',107.603,-6.921),
  (19,'Jawa Tengah',110.201,-7.259),(20,'Daerah Istimewa Yogyakarta',110.446,-7.895),(21,'Jawa Timur',112.732,-7.719),
  (22,'Bali',115.132,-8.37),(23,'Nusa Tenggara Timur',122.182,-9.26),(24,'Nusa Tenggara Barat',117.508,-8.607),
  (25,'Gorontalo',122.376,0.686),(26,'Sulawesi Barat',119.347,-2.465),(27,'Sulawesi Tengah',121.207,-1.018),
  (28,'Sulawesi Utara',124.523,1.261),(29,'Sulawesi Tenggara',122.075,-4.136),(30,'Sulawesi Selatan',120.161,-3.734),
  (31,'Maluku',129.84,-4.738),(32,'Maluku Utara',127.542,0.212),(33,'Papua Barat',133.651,-2.656),(34,'Papua',138.533,-2.611),
  (35,'Papua Tengah',136.624,-3.911),(36,'Papua Pegunungan',139.454,-4.229),(37,'Papua Selatan',139.547,-6.68),
  (38,'Papua Barat Daya',131.954,-1.124)
on conflict (nama) do update set bujur = excluded.bujur, lintang = excluded.lintang, urutan = excluded.urutan;
comment on table sigma.provinsi is 'Centroid 38 provinsi (dari "Data Sebaran Lokasi Alumni" Sheet2) untuk peta sebaran.';

create table if not exists sigma.milis (
  email   text primary key check (email = lower(btrim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  label   text not null check (btrim(label) <> ''),
  urutan  smallint not null default 50,
  aktif   boolean not null default true
);
insert into sigma.milis (email, label, urutan) values
  ('dosen.dtgd@ugm.ac.id', 'Dosen', 1),
  ('tendik.dtgd@ugm.ac.id', 'Tendik', 2),
  ('mahasiswas1.dtgd@ugm.ac.id', 'Mahasiswa S1', 3),
  ('mahasiswapasca.dtgd@ugm.ac.id', 'Mahasiswa S2 & S3', 4),
  ('alumni.dtgd@ugm.ac.id', 'Alumni', 5)
on conflict (email) do nothing;

-- ---------------------------------------------------------------- daftar penerima
create table if not exists sigma.alumni (
  id           uuid primary key default gen_random_uuid(),
  no_lama      integer,
  niu          text check (niu is null or niu ~ '^[0-9]{3,7}$'),
  nama         text not null check (btrim(nama) <> ''),
  angkatan     smallint check (angkatan between 1940 and 2100),     -- tahun masuk
  tahun_lulus  smallint check (tahun_lulus between 1940 and 2100),
  email        text check (email is null or (email = lower(btrim(email)) and email <> '')),
  lokasi       text,                                                  -- provinsi (nama baku sigma.provinsi) / negara / kota
  instansi     text,
  aktif        boolean not null default true,                         -- false = tidak dikirimi broadcast
  catatan      text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
-- NIU TIDAK unik: data lama memuat 10 NIU yang dipakai dua alumni berbeda (mis. 8299 Tri Pangarso & Sunu Riyadi).
create index if not exists alumni_niu_idx on sigma.alumni (niu);
create index if not exists alumni_email_idx on sigma.alumni (email);
create index if not exists alumni_angkatan_idx on sigma.alumni (angkatan);

create table if not exists sigma.mitra (
  id           uuid primary key default gen_random_uuid(),
  no_lama      integer,
  kategori     text not null default 'Lainnya',
  nama         text not null check (btrim(nama) <> ''),
  email        text check (email is null or (email = lower(btrim(email)) and email <> '')),
  lingkup      text not null default 'Dalam Negeri' check (lingkup in ('Dalam Negeri','Luar Negeri')),
  lokasi       text,
  program      text,                                                   -- rekomendasi program (S1/S2/S3/IUP …)
  pic_nama     text,
  pic_jabatan  text,
  aktif        boolean not null default true,
  catatan      text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
comment on table sigma.mitra is 'Non-alumni: sekolah, PT, instansi, swasta, lembaga beasiswa (sheet "Non-Alumni").';
create index if not exists mitra_email_idx on sigma.mitra (email);

create table if not exists sigma.pengguna_lulusan (
  id           uuid primary key default gen_random_uuid(),
  no_lama      integer,
  nama         text not null check (btrim(nama) <> ''),
  angkatan     smallint check (angkatan between 1940 and 2100),
  email        text check (email is null or (email = lower(btrim(email)) and email <> '')),
  instansi     text,
  lokasi       text,
  kelompok     text,                                                   -- segmen survei, mis. "S1 - Kepuasan User"
  aktif        boolean not null default true,
  catatan      text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
alter table sigma.pengguna_lulusan add column if not exists kelompok text;
comment on column sigma.pengguna_lulusan.kelompok is 'Segmen sasaran survei (dulu ditulis di kolom Lokasi sheet User: S1/S2/S3 - Kepuasan User / Tracer Study / Mitra).';
comment on table sigma.pengguna_lulusan is 'Pengguna lulusan / atasan alumni di instansi (sheet "User") — sasaran survei pengguna lulusan.';
create index if not exists pengguna_email_idx on sigma.pengguna_lulusan (email);

create table if not exists sigma.berhenti (
  email         text primary key check (email = lower(btrim(email)) and email <> ''),
  alasan        text,
  sumber        text not null default 'admin' check (sumber in ('tautan','formulir','admin','impor')),
  dicatat_oleh  uuid references core.orang(id),
  created_at    timestamptz not null default now()
);
comment on table sigma.berhenti is 'Berhenti berlangganan. Email di sini tidak pernah dikirimi broadcast (mode personal/BCC).';

-- ---------------------------------------------------------------- newsletter & broadcast
create table if not exists sigma.newsletter (
  id              uuid primary key default gen_random_uuid(),
  judul           text not null check (btrim(judul) <> '' and length(judul) <= 200),  -- = subjek email
  template        text not null default 'pengumuman'
                  check (template in ('pengumuman','informasi','survei','undangan','profil','promosi','lama')),
  isian           jsonb not null default '{}'::jsonb check (jsonb_typeof(isian) = 'object' and length(isian::text) <= 200000),
  html            text not null check (length(html) <= 300000),
  personalisasi   boolean not null default false,
  sumber          text not null default 'sigma' check (sumber in ('sigma','impor_drive')),
  drive_file_id   text unique,
  dibuat_oleh     uuid references core.orang(id),
  diubah_oleh     uuid references core.orang(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index if not exists newsletter_upd_idx on sigma.newsletter (updated_at desc);

create table if not exists sigma.broadcast (
  id              uuid primary key default gen_random_uuid(),
  no_lama         integer unique,
  newsletter_id   uuid references sigma.newsletter(id) on delete set null,
  subjek          text not null,
  html            text,                                          -- salinan saat dikirim (null untuk log lama)
  mode            text not null check (mode in ('personal','bcc','milis')),
  sasaran         jsonb not null default '{}'::jsonb,
  ringkasan       text,                                           -- deskripsi sasaran yang dibaca manusia
  jumlah          integer not null default 0,
  jadwal          timestamptz not null default now(),
  status          text not null default 'antre' check (status in ('antre','dikirim','selesai','dibatalkan','arsip')),
  status_lama     text,                                           -- teks status dari "Log Broadcast" (impor)
  gagal_lama      text[],                                         -- daftar email gagal dari log lama
  dibuat_oleh     uuid references core.orang(id),
  dibatalkan_oleh uuid references core.orang(id),
  created_at      timestamptz not null default now(),
  mulai_at        timestamptz,
  selesai_at      timestamptz
);
create index if not exists broadcast_waktu_idx on sigma.broadcast (created_at desc);
create index if not exists broadcast_antre_idx on sigma.broadcast (jadwal) where status in ('antre','dikirim');

create table if not exists sigma.kirim (
  id            bigint generated always as identity primary key,
  broadcast_id  uuid not null references sigma.broadcast(id) on delete cascade,
  email         text not null,
  nama          text,
  sumber        text,
  status        text not null default 'antre' check (status in ('antre','proses','terkirim','gagal','dibatalkan')),
  token         uuid not null default gen_random_uuid(),         -- tautan berhenti berlangganan (mode personal)
  percobaan     smallint not null default 0,
  galat         text,
  diklaim_at    timestamptz,
  dikirim_at    timestamptz,
  unique (broadcast_id, email)
);
create index if not exists kirim_antre_idx on sigma.kirim (broadcast_id, id) where status in ('antre','proses');
create index if not exists kirim_status_idx on sigma.kirim (broadcast_id, status);
create unique index if not exists kirim_token_uq on sigma.kirim (token);

-- Token GAS pengirim + detak terakhir (kuota). Tidak diekspos.
create table if not exists private.sigma_gerbang (
  id                 smallint primary key default 1 check (id = 1),
  token_hash         text,
  token_dibuat_at    timestamptz,
  token_dibuat_oleh  text,
  kontak_at          timestamptz,
  kuota_sisa         integer,
  versi_gas          text,
  galat_terakhir     text
);
insert into private.sigma_gerbang (id) values (1) on conflict (id) do nothing;
revoke all on private.sigma_gerbang from public, anon, authenticated;

-- ---------------------------------------------------------------- trigger
do $$
declare t text;
begin
  foreach t in array array['alumni','mitra','pengguna_lulusan','newsletter'] loop
    execute format('drop trigger if exists trg_upd on sigma.%I', t);
    execute format('create trigger trg_upd before update on sigma.%I for each row execute function private.set_updated_at()', t);
  end loop;
  foreach t in array array['alumni','mitra','pengguna_lulusan','berhenti','milis'] loop
    execute format('drop trigger if exists trg_audit on sigma.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sigma.%I for each row execute function private.catat_audit(%L)',
                   t, case when t in ('berhenti','milis') then 'email' else 'id' end);
  end loop;
end $$;
drop trigger if exists trg_audit on sigma.pengaturan;
create trigger trg_audit after update on sigma.pengaturan for each row execute function private.catat_audit('url_publik');

-- Berhenti berlangganan → baris dengan email yang sama otomatis tidak aktif.
create or replace function private.sg_berhenti_nonaktif()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v text := 'Berhenti berlangganan ' || to_char(now() at time zone 'Asia/Jakarta', 'DD-MM-YYYY');
begin
  update sigma.alumni set aktif = false, catatan = concat_ws(' · ', nullif(catatan, ''), v) where email = new.email and aktif;
  update sigma.mitra set aktif = false, catatan = concat_ws(' · ', nullif(catatan, ''), v) where email = new.email and aktif;
  update sigma.pengguna_lulusan set aktif = false, catatan = concat_ws(' · ', nullif(catatan, ''), v) where email = new.email and aktif;
  return new;
end $$;
drop trigger if exists trg_nonaktif on sigma.berhenti;
create trigger trg_nonaktif after insert on sigma.berhenti for each row execute function private.sg_berhenti_nonaktif();

-- ---------------------------------------------------------------- akses aplikasi
update core.aplikasi set akses_dasar = '{}', url = './sigma/' where id = 'sigma';

-- Pengguna SIGMA lama (tab "Autentifikasi SIGMA"): THL + dosen + akun official → level pengguna.
-- THL yang belum ada di core dicatat sebagai orang + THL (unit Humas/SIGMA) agar bisa masuk lewat portal.
-- (Tanpa temp table: SQL Editor Supabase tidak selalu menjaga temp table antar-pernyataan.)
insert into core.orang (email, nama)
select l.email, l.nama
from (values
    ('geodesi@ugm.ac.id', 'Official Geodesi UGM', 'akun'),
    ('cecep.pratama@ugm.ac.id', 'Cecep Pratama', 'dosen'),
    ('hilmiyatiulinnuha01@mail.ugm.ac.id', 'Hilmiyati Ulinnuha', 'dosen'),
    ('krishna.dut2002@mail.ugm.ac.id', 'Krishna Duta Wibisono', 'thl'),
    ('natasha.dev2003@mail.ugm.ac.id', 'Natasha Devy Larasati', 'thl'),
    ('muhammad.rakha1803@mail.ugm.ac.id', 'Muhammad Rakha Fadhila', 'thl'),
    ('davinamarsya@mail.ugm.ac.id', 'Davina Marsya', 'thl'),
    ('nabilaarinurhasanah@mail.ugm.ac.id', 'Nabila Ari Nur Hasanah', 'thl'),
    ('lkyudhistira@mail.ugm.ac.id', 'Yudhistira Lukman', 'thl')) as l(email, nama, jenis)
where not exists (select 1 from core.orang x where x.email = l.email);
-- THL dicatat di core.thl kecuali yang masih mahasiswa aktif (sudah bisa masuk sebagai mahasiswa).
insert into core.thl (orang_id, unit, status)
select x.id, 'SIGMA (broadcast)', 'Aktif'
from (values
    ('geodesi@ugm.ac.id', 'Official Geodesi UGM', 'akun'),
    ('cecep.pratama@ugm.ac.id', 'Cecep Pratama', 'dosen'),
    ('hilmiyatiulinnuha01@mail.ugm.ac.id', 'Hilmiyati Ulinnuha', 'dosen'),
    ('krishna.dut2002@mail.ugm.ac.id', 'Krishna Duta Wibisono', 'thl'),
    ('natasha.dev2003@mail.ugm.ac.id', 'Natasha Devy Larasati', 'thl'),
    ('muhammad.rakha1803@mail.ugm.ac.id', 'Muhammad Rakha Fadhila', 'thl'),
    ('davinamarsya@mail.ugm.ac.id', 'Davina Marsya', 'thl'),
    ('nabilaarinurhasanah@mail.ugm.ac.id', 'Nabila Ari Nur Hasanah', 'thl'),
    ('lkyudhistira@mail.ugm.ac.id', 'Yudhistira Lukman', 'thl')) as l(email, nama, jenis)
join core.orang x on x.email = l.email
where l.jenis = 'thl'
  and not exists (select 1 from core.mahasiswa m where m.orang_id = x.id and m.status in ('Aktif',''))
on conflict (orang_id) do nothing;

insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, catatan)
select o.id, 'sigma', 'pengguna', 'pengirim broadcast', 'Pengguna SIGMA lama (Autentifikasi SIGMA) — keputusan Calvin 23 Nov 2026'
from core.orang o
join (values
    ('geodesi@ugm.ac.id', 'Official Geodesi UGM', 'akun'),
    ('cecep.pratama@ugm.ac.id', 'Cecep Pratama', 'dosen'),
    ('hilmiyatiulinnuha01@mail.ugm.ac.id', 'Hilmiyati Ulinnuha', 'dosen'),
    ('krishna.dut2002@mail.ugm.ac.id', 'Krishna Duta Wibisono', 'thl'),
    ('natasha.dev2003@mail.ugm.ac.id', 'Natasha Devy Larasati', 'thl'),
    ('muhammad.rakha1803@mail.ugm.ac.id', 'Muhammad Rakha Fadhila', 'thl'),
    ('davinamarsya@mail.ugm.ac.id', 'Davina Marsya', 'thl'),
    ('nabilaarinurhasanah@mail.ugm.ac.id', 'Nabila Ari Nur Hasanah', 'thl'),
    ('lkyudhistira@mail.ugm.ac.id', 'Yudhistira Lukman', 'thl')) as l(email, nama, jenis) on l.email = o.email
on conflict (orang_id, aplikasi_id) do nothing;

-- ---------------------------------------------------------------- fungsi bantu (private)
create or replace function private.sg_level()
returns text language sql stable security definer set search_path = '' as $$
  select private.level_akses('sigma')
$$;
create or replace function private.sg_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('sigma') in ('pengguna','pemantau','admin','superadmin'), false)
$$;
create or replace function private.sg_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('sigma') in ('admin','superadmin'), false)
$$;
create or replace function private.sg_cek_boleh()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or not private.sg_boleh() then
    raise exception 'Akun Anda tidak memiliki akses SIGMA.' using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
create or replace function private.sg_cek_admin(p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.sg_admin() then
    raise exception 'Hanya admin SIGMA yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
create or replace function private.sg_teks(p text, p_maks int)
returns text language sql immutable set search_path = '' as $$
  select left(nullif(btrim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g')), ''), p_maks)
$$;
-- Email "bisa dikirim": satu alamat, huruf kecil, domain ber-TLD (menolak "gmail,com", "x@gmail", spasi, dua @).
create or replace function private.sg_email_ok(p text)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce(p ~ '^[a-z0-9!#$%&''*+/=?^_`{|}~-]+(\.[a-z0-9!#$%&''*+/=?^_`{|}~-]+)*@([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,24}$'
                  and length(p) <= 254, false)
$$;
create or replace function private.sg_email(p text)
returns text language sql immutable set search_path = '' as $$
  select nullif(lower(regexp_replace(coalesce(p, ''), '\s+', '', 'g')), '')
$$;
create or replace function private.sg_tahun(p text)
returns smallint language plpgsql immutable set search_path = '' as $$
declare v text := btrim(coalesce(p, ''));
begin
  if v = '' then return null; end if;
  if v !~ '^[0-9]{4}$' or v::int not between 1940 and 2100 then raise exception 'Tahun "%" tidak valid (4 digit).', left(v, 12); end if;
  return v::smallint;
end $$;
-- Nama provinsi baku bila cocok (tidak peka huruf, singkatan DIY/DKI/Jogja); selain itu teks apa adanya.
create or replace function private.sg_lokasi(p text)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v text := private.sg_teks(p, 120);
  k text;
  r text;
begin
  if v is null or v = '-' then return null; end if;
  k := lower(v);
  k := case
    when k in ('diy','yogyakarta','jogja','jogjakarta','yogya','d.i. yogyakarta','di yogyakarta','daerah istimewa yogyakarta') then 'daerah istimewa yogyakarta'
    when k in ('dki','jakarta','dki jakarta','jakarta raya') then 'dki jakarta'
    when k in ('nad','aceh','nanggroe aceh darussalam','nangroe aceh darussalam') then 'aceh'
    when k in ('babel','bangka belitung','kep. bangka belitung','kepulauan bangka belitung') then 'kepulauan bangka belitung'
    when k in ('kepri','kep. riau') then 'kepulauan riau'
    when k in ('jabar') then 'jawa barat' when k in ('jateng') then 'jawa tengah' when k in ('jatim') then 'jawa timur'
    when k in ('ntb') then 'nusa tenggara barat' when k in ('ntt') then 'nusa tenggara timur'
    when k in ('sulsel') then 'sulawesi selatan' when k in ('sumut') then 'sumatera utara' when k in ('sumsel') then 'sumatera selatan'
    when k in ('kaltim') then 'kalimantan timur' when k in ('kalsel') then 'kalimantan selatan'
    else k end;
  select pr.nama into r from sigma.provinsi pr where lower(pr.nama) = k;
  return coalesce(r, v);
end $$;
-- Penyaring LIKE aman
create or replace function private.sg_like(p text)
returns text language sql immutable set search_path = '' as $$
  select '%' || replace(replace(replace(btrim(coalesce(p, '')), '\', '\\'), '%', '\%'), '_', '\_') || '%'
$$;

-- ---------------------------------------------------------------- RLS + grant
alter table sigma.pengaturan        enable row level security;
alter table sigma.provinsi          enable row level security;
alter table sigma.milis             enable row level security;
alter table sigma.alumni            enable row level security;
alter table sigma.mitra             enable row level security;
alter table sigma.pengguna_lulusan  enable row level security;
alter table sigma.berhenti          enable row level security;
alter table sigma.newsletter        enable row level security;
alter table sigma.broadcast         enable row level security;
alter table sigma.kirim             enable row level security;
do $$
declare t text;
begin
  foreach t in array array['pengaturan','provinsi','milis','alumni','mitra','pengguna_lulusan','berhenti','newsletter'] loop
    execute format('drop policy if exists baca on sigma.%I', t);
    execute format('create policy baca on sigma.%I for select to authenticated using ((select private.sg_boleh()))', t);
  end loop;
end $$;
-- broadcast & kirim: TANPA policy select → hanya lewat RPC (riwayat berhalaman).

revoke all on schema sigma from public, anon;
revoke all on all tables in schema sigma from public, anon, authenticated;
revoke all on all functions in schema sigma from public, anon, authenticated;
alter default privileges in schema sigma revoke execute on functions from public;
alter default privileges in schema sigma revoke all on tables from anon, authenticated;
grant usage on schema sigma to authenticated;
grant select on sigma.pengaturan, sigma.provinsi, sigma.milis, sigma.alumni, sigma.mitra, sigma.pengguna_lulusan,
  sigma.berhenti, sigma.newsletter to authenticated;
grant usage on schema gerbang to anon, authenticated, service_role;
revoke all on function private.sg_level(), private.sg_boleh(), private.sg_admin(), private.sg_cek_boleh(), private.sg_cek_admin(text),
  private.sg_teks(text, int), private.sg_email_ok(text), private.sg_email(text), private.sg_tahun(text), private.sg_lokasi(text),
  private.sg_like(text), private.sg_berhenti_nonaktif() from public, anon;
grant execute on function private.sg_boleh(), private.sg_email_ok(text) to authenticated;

-- =====================================================================
-- RPC — profil, statistik
-- =====================================================================

create or replace function sigma.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null or not private.sg_boleh() then return null; end if;
  v_lvl := private.sg_level();
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'jenis', to_jsonb(private.jenis_saya()), 'level', v_lvl,
      'dosen', d.orang_id is not null, 'tendik', t.orang_id is not null, 'thl', h.orang_id is not null,
      'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin')
    from core.orang o
    left join core.dosen d on d.orang_id = o.id
    left join core.tendik t on t.orang_id = o.id
    left join core.thl h on h.orang_id = o.id
    where o.id = v_id);
end $$;

-- Ringkasan Beranda (satu paket).
create or replace function sigma.statistik()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  g private.sigma_gerbang;
begin
  perform private.sg_cek_boleh();
  select * into g from private.sigma_gerbang where id = 1;
  return jsonb_build_object(
    'alumni', (select jsonb_build_object(
        'total', count(*),
        'aktif', count(*) filter (where a.aktif),
        'berhenti', count(*) filter (where b.email is not null),
        'bisa_dikirim', count(*) filter (where a.aktif and b.email is null and private.sg_email_ok(a.email)),
        'tanpa_email', count(*) filter (where a.email is null),
        'email_bermasalah', count(*) filter (where a.email is not null and not private.sg_email_ok(a.email)),
        'tanpa_lokasi', count(*) filter (where a.lokasi is null),
        'angkatan_min', min(a.angkatan), 'angkatan_maks', max(a.angkatan),
        'lulus_min', min(a.tahun_lulus), 'lulus_maks', max(a.tahun_lulus))
      from sigma.alumni a left join sigma.berhenti b on b.email = a.email),
    'per_lokasi', coalesce((select jsonb_agg(jsonb_build_object('lokasi', x.lokasi, 'jumlah', x.n, 'provinsi', x.prov,
                                  'bujur', x.bujur, 'lintang', x.lintang) order by x.n desc, x.lokasi)
      from (select a.lokasi, count(*) n, pr.nama is not null prov, pr.bujur, pr.lintang
            from sigma.alumni a left join sigma.provinsi pr on pr.nama = a.lokasi
            where a.lokasi is not null group by a.lokasi, pr.nama, pr.bujur, pr.lintang) x), '[]'),
    'per_dekade', coalesce((select jsonb_agg(jsonb_build_object('dekade', x.dk, 'masuk', x.n) order by x.dk)
      from (select (a.angkatan / 10) * 10 dk, count(*) n from sigma.alumni a where a.angkatan is not null group by 1) x), '[]'),
    'per_lulus', coalesce((select jsonb_agg(jsonb_build_object('tahun', x.th, 'jumlah', x.n) order by x.th)
      from (select a.tahun_lulus th, count(*) n from sigma.alumni a where a.tahun_lulus is not null group by 1) x), '[]'),
    'mitra', (select jsonb_build_object('total', count(*), 'aktif', count(*) filter (where m.aktif),
                'bisa_dikirim', count(*) filter (where m.aktif and private.sg_email_ok(m.email)
                                                   and not exists (select 1 from sigma.berhenti b where b.email = m.email)),
                'per_kategori', coalesce((select jsonb_object_agg(k.kategori, k.n) from (select kategori, count(*) n from sigma.mitra group by 1) k), '{}'))
              from sigma.mitra m),
    'pengguna', (select jsonb_build_object('total', count(*), 'aktif', count(*) filter (where p.aktif),
                   'bisa_dikirim', count(*) filter (where p.aktif and private.sg_email_ok(p.email)
                                                      and not exists (select 1 from sigma.berhenti b where b.email = p.email)))
                 from sigma.pengguna_lulusan p),
    'berhenti', (select count(*) from sigma.berhenti),
    'newsletter', (select count(*) from sigma.newsletter),
    'broadcast', (select jsonb_build_object(
        'total', count(*) filter (where b.status <> 'dibatalkan'),
        'bulan_ini', count(*) filter (where b.status <> 'dibatalkan' and b.created_at >= date_trunc('month', now() at time zone 'Asia/Jakarta') at time zone 'Asia/Jakarta'),
        'berjalan', count(*) filter (where b.status in ('antre','dikirim')))
      from sigma.broadcast b),
    'antre', (select count(*) from sigma.kirim k join sigma.broadcast b on b.id = k.broadcast_id
              where k.status in ('antre','proses') and b.status in ('antre','dikirim')),
    'gas', jsonb_build_object('kontak_at', g.kontak_at, 'kuota_sisa', g.kuota_sisa, 'token_ada', g.token_hash is not null,
                              'galat', g.galat_terakhir, 'versi', g.versi_gas));
end $$;

-- =====================================================================
-- RPC — data penerima (admin)
-- =====================================================================

-- p_jenis: alumni | mitra | pengguna. p_id null = tambah. p_versi = updated_at saat formulir dibuka (cek bentrok).
create or replace function sigma.simpan_kontak(p_jenis text, p_id uuid, p jsonb, p_versi timestamptz default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id    uuid := p_id;
  v_email text := private.sg_email(p ->> 'email');
  v_nama  text := private.sg_teks(p ->> 'nama', 200);
  v_upd   timestamptz;
begin
  perform private.sg_cek_admin('mengubah data penerima');
  if v_nama is null then raise exception 'Nama wajib diisi.'; end if;
  if v_email is not null and not private.sg_email_ok(v_email) then
    raise exception 'Format email "%" tidak valid.', left(v_email, 80);
  end if;
  begin
    if p_jenis = 'alumni' then
      if v_id is not null then
        select updated_at into v_upd from sigma.alumni where id = v_id for update;
        if not found then raise exception 'Data alumni tidak ditemukan.'; end if;
      end if;
      if v_id is not null and p_versi is not null and v_upd > p_versi + interval '1 second' then
        raise exception 'Data ini baru saja diubah orang lain. Muat ulang lalu ulangi.' using errcode = '40001';
      end if;
      if v_id is null then
        insert into sigma.alumni (niu, nama, angkatan, tahun_lulus, email, lokasi, instansi, aktif, catatan)
        values (nullif(btrim(p ->> 'niu'), ''), v_nama, private.sg_tahun(p ->> 'angkatan'), private.sg_tahun(p ->> 'tahun_lulus'), v_email,
                private.sg_lokasi(p ->> 'lokasi'), private.sg_teks(p ->> 'instansi', 200), coalesce((p ->> 'aktif')::boolean, true),
                private.sg_teks(p ->> 'catatan', 1000))
        returning id into v_id;
      else
        update sigma.alumni set niu = nullif(btrim(p ->> 'niu'), ''), nama = v_nama, angkatan = private.sg_tahun(p ->> 'angkatan'),
          tahun_lulus = private.sg_tahun(p ->> 'tahun_lulus'), email = v_email, lokasi = private.sg_lokasi(p ->> 'lokasi'),
          instansi = private.sg_teks(p ->> 'instansi', 200), aktif = coalesce((p ->> 'aktif')::boolean, aktif),
          catatan = private.sg_teks(p ->> 'catatan', 1000)
        where id = v_id;
      end if;
    elsif p_jenis = 'mitra' then
      if v_id is not null then
        select updated_at into v_upd from sigma.mitra where id = v_id for update;
        if not found then raise exception 'Data mitra tidak ditemukan.'; end if;
      end if;
      if v_id is not null and p_versi is not null and v_upd > p_versi + interval '1 second' then
        raise exception 'Data ini baru saja diubah orang lain. Muat ulang lalu ulangi.' using errcode = '40001';
      end if;
      if v_id is null then
        insert into sigma.mitra (kategori, nama, email, lingkup, lokasi, program, pic_nama, pic_jabatan, aktif, catatan)
        values (coalesce(private.sg_teks(p ->> 'kategori', 80), 'Lainnya'), v_nama, v_email, coalesce(nullif(p ->> 'lingkup', ''), 'Dalam Negeri'),
                private.sg_lokasi(p ->> 'lokasi'), private.sg_teks(p ->> 'program', 80), private.sg_teks(p ->> 'pic_nama', 120),
                private.sg_teks(p ->> 'pic_jabatan', 160), coalesce((p ->> 'aktif')::boolean, true), private.sg_teks(p ->> 'catatan', 1000))
        returning id into v_id;
      else
        update sigma.mitra set kategori = coalesce(private.sg_teks(p ->> 'kategori', 80), 'Lainnya'), nama = v_nama, email = v_email,
          lingkup = coalesce(nullif(p ->> 'lingkup', ''), 'Dalam Negeri'), lokasi = private.sg_lokasi(p ->> 'lokasi'),
          program = private.sg_teks(p ->> 'program', 80), pic_nama = private.sg_teks(p ->> 'pic_nama', 120),
          pic_jabatan = private.sg_teks(p ->> 'pic_jabatan', 160), aktif = coalesce((p ->> 'aktif')::boolean, aktif),
          catatan = private.sg_teks(p ->> 'catatan', 1000)
        where id = v_id;
      end if;
    elsif p_jenis = 'pengguna' then
      if v_id is not null then
        select updated_at into v_upd from sigma.pengguna_lulusan where id = v_id for update;
        if not found then raise exception 'Data pengguna lulusan tidak ditemukan.'; end if;
      end if;
      if v_id is not null and p_versi is not null and v_upd > p_versi + interval '1 second' then
        raise exception 'Data ini baru saja diubah orang lain. Muat ulang lalu ulangi.' using errcode = '40001';
      end if;
      if v_id is null then
        insert into sigma.pengguna_lulusan (nama, angkatan, email, instansi, lokasi, kelompok, aktif, catatan)
        values (v_nama, private.sg_tahun(p ->> 'angkatan'), v_email, private.sg_teks(p ->> 'instansi', 200), private.sg_lokasi(p ->> 'lokasi'),
                private.sg_teks(p ->> 'kelompok', 80), coalesce((p ->> 'aktif')::boolean, true), private.sg_teks(p ->> 'catatan', 1000))
        returning id into v_id;
      else
        update sigma.pengguna_lulusan set nama = v_nama, angkatan = private.sg_tahun(p ->> 'angkatan'), email = v_email,
          instansi = private.sg_teks(p ->> 'instansi', 200), lokasi = private.sg_lokasi(p ->> 'lokasi'),
          kelompok = private.sg_teks(p ->> 'kelompok', 80),
          aktif = coalesce((p ->> 'aktif')::boolean, aktif), catatan = private.sg_teks(p ->> 'catatan', 1000)
        where id = v_id;
      end if;
    else
      raise exception 'Jenis data tidak dikenal.';
    end if;
  exception
    when check_violation then raise exception 'Isian tidak valid (NIU 3–7 digit, tahun 4 digit, lingkup Dalam/Luar Negeri).';
  end;
  return v_id;
end $$;

create or replace function sigma.hapus_kontak(p_jenis text, p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sg_cek_admin('menghapus data penerima');
  if p_jenis = 'alumni' then delete from sigma.alumni where id = p_id;
  elsif p_jenis = 'mitra' then delete from sigma.mitra where id = p_id;
  elsif p_jenis = 'pengguna' then delete from sigma.pengguna_lulusan where id = p_id;
  else raise exception 'Jenis data tidak dikenal.'; end if;
  if not found then raise exception 'Data tidak ditemukan (mungkin sudah dihapus).'; end if;
end $$;

-- Impor CSV (admin). p_baris = [{niu,nama,angkatan,tahun_lulus,email,lokasi,…}] (maks. 5000 baris per panggilan).
-- Alumni dicocokkan dengan NIU + nama yang sama, atau email; mitra & pengguna dengan email (atau nama bila email kosong).
-- p_timpa = true: baris cocok diperbarui (kolom kosong di CSV tidak menimpa); false: baris cocok dilewati.
create or replace function sigma.impor_kontak(p_jenis text, p_baris jsonb, p_timpa boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  x jsonb; i int := 0; v_tambah int := 0; v_ubah int := 0; v_lewat int := 0;
  v_galat text[] := '{}'; v_id uuid; v_email text; v_nama text; v_niu text;
begin
  perform private.sg_cek_admin('mengimpor data penerima');
  if p_jenis not in ('alumni','mitra','pengguna') then raise exception 'Jenis data tidak dikenal.'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) > 5000 then
    raise exception 'Data impor harus berupa daftar (maks. 5000 baris).';
  end if;
  for x in select * from jsonb_array_elements(p_baris) loop
    i := i + 1;
    begin
      v_nama := private.sg_teks(x ->> 'nama', 200);
      v_email := private.sg_email(x ->> 'email');
      v_niu := nullif(regexp_replace(coalesce(x ->> 'niu', ''), '\D', '', 'g'), '');
      if v_nama is null then raise exception 'nama kosong'; end if;
      if v_email is not null and not private.sg_email_ok(v_email) then
        v_galat := v_galat || format('Baris %s (%s): email "%s" tidak valid — tetap disimpan, tidak akan dikirimi.', i, left(v_nama, 40), left(v_email, 60));
      end if;
      v_id := null;
      if p_jenis = 'alumni' then
        select a.id into v_id from sigma.alumni a
        where (v_niu is not null and a.niu = v_niu and lower(a.nama) = lower(v_nama))
           or (v_email is not null and a.email = v_email) limit 1;
        if v_id is null then
          insert into sigma.alumni (niu, nama, angkatan, tahun_lulus, email, lokasi, instansi, catatan)
          values (v_niu, v_nama, private.sg_tahun(x ->> 'angkatan'), private.sg_tahun(x ->> 'tahun_lulus'), v_email,
                  private.sg_lokasi(x ->> 'lokasi'), private.sg_teks(x ->> 'instansi', 200), private.sg_teks(x ->> 'catatan', 1000));
          v_tambah := v_tambah + 1;
        elsif p_timpa then
          update sigma.alumni set nama = v_nama, angkatan = coalesce(private.sg_tahun(x ->> 'angkatan'), angkatan),
            tahun_lulus = coalesce(private.sg_tahun(x ->> 'tahun_lulus'), tahun_lulus), email = coalesce(v_email, email),
            lokasi = coalesce(private.sg_lokasi(x ->> 'lokasi'), lokasi), instansi = coalesce(private.sg_teks(x ->> 'instansi', 200), instansi)
          where id = v_id;
          v_ubah := v_ubah + 1;
        else v_lewat := v_lewat + 1; end if;
      elsif p_jenis = 'mitra' then
        select m.id into v_id from sigma.mitra m
        where (v_email is not null and m.email = v_email) or (v_email is null and lower(m.nama) = lower(v_nama)) limit 1;
        if v_id is null then
          insert into sigma.mitra (kategori, nama, email, lingkup, lokasi, program, pic_nama, pic_jabatan)
          values (coalesce(private.sg_teks(x ->> 'kategori', 80), 'Lainnya'), v_nama, v_email,
                  case when x ->> 'lingkup' ilike 'luar%' then 'Luar Negeri' else 'Dalam Negeri' end,
                  private.sg_lokasi(x ->> 'lokasi'), private.sg_teks(x ->> 'program', 80), private.sg_teks(x ->> 'pic_nama', 120),
                  private.sg_teks(x ->> 'pic_jabatan', 160));
          v_tambah := v_tambah + 1;
        elsif p_timpa then
          update sigma.mitra set nama = v_nama, kategori = coalesce(private.sg_teks(x ->> 'kategori', 80), kategori),
            email = coalesce(v_email, email), lokasi = coalesce(private.sg_lokasi(x ->> 'lokasi'), lokasi),
            program = coalesce(private.sg_teks(x ->> 'program', 80), program), pic_nama = coalesce(private.sg_teks(x ->> 'pic_nama', 120), pic_nama),
            pic_jabatan = coalesce(private.sg_teks(x ->> 'pic_jabatan', 160), pic_jabatan)
          where id = v_id;
          v_ubah := v_ubah + 1;
        else v_lewat := v_lewat + 1; end if;
      else
        select p.id into v_id from sigma.pengguna_lulusan p
        where (v_email is not null and p.email = v_email) or (v_email is null and lower(p.nama) = lower(v_nama)) limit 1;
        if v_id is null then
          insert into sigma.pengguna_lulusan (nama, angkatan, email, instansi, lokasi, kelompok)
          values (v_nama, private.sg_tahun(x ->> 'angkatan'), v_email, private.sg_teks(x ->> 'instansi', 200), private.sg_lokasi(x ->> 'lokasi'),
                  private.sg_teks(x ->> 'kelompok', 80));
          v_tambah := v_tambah + 1;
        elsif p_timpa then
          update sigma.pengguna_lulusan set nama = v_nama, angkatan = coalesce(private.sg_tahun(x ->> 'angkatan'), angkatan),
            email = coalesce(v_email, email), instansi = coalesce(private.sg_teks(x ->> 'instansi', 200), instansi),
            lokasi = coalesce(private.sg_lokasi(x ->> 'lokasi'), lokasi), kelompok = coalesce(private.sg_teks(x ->> 'kelompok', 80), kelompok)
          where id = v_id;
          v_ubah := v_ubah + 1;
        else v_lewat := v_lewat + 1; end if;
      end if;
    exception when others then
      v_galat := v_galat || format('Baris %s: %s — dilewati.', i, sqlerrm);
      v_lewat := v_lewat + 1;
    end;
  end loop;
  return jsonb_build_object('ditambah', v_tambah, 'diperbarui', v_ubah, 'dilewati', v_lewat, 'catatan', to_jsonb(v_galat[1:200]),
                            'jumlah_catatan', coalesce(array_length(v_galat, 1), 0));
end $$;

-- Berhenti / kembali berlangganan (admin).
create or replace function sigma.atur_berhenti(p_email text, p_berhenti boolean, p_alasan text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v text := private.sg_email(p_email);
begin
  perform private.sg_cek_admin('mengatur berhenti berlangganan');
  if v is null then raise exception 'Email wajib diisi.'; end if;
  if p_berhenti then
    insert into sigma.berhenti (email, alasan, sumber, dicatat_oleh)
    values (v, private.sg_teks(p_alasan, 500), 'admin', private.orang_saya()) on conflict (email) do nothing;
  else
    delete from sigma.berhenti where email = v;
  end if;
end $$;

-- Milis (admin): simpan / hapus.
create or replace function sigma.simpan_milis(p_email text, p_label text, p_urutan smallint default 50, p_aktif boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare v text := private.sg_email(p_email);
begin
  perform private.sg_cek_admin('mengubah daftar milis');
  if v is null or not private.sg_email_ok(v) then raise exception 'Email milis tidak valid.'; end if;
  if private.sg_teks(p_label, 80) is null then raise exception 'Label milis wajib diisi.'; end if;
  insert into sigma.milis (email, label, urutan, aktif) values (v, private.sg_teks(p_label, 80), coalesce(p_urutan, 50), coalesce(p_aktif, true))
  on conflict (email) do update set label = excluded.label, urutan = excluded.urutan, aktif = excluded.aktif;
end $$;
create or replace function sigma.hapus_milis(p_email text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sg_cek_admin('mengubah daftar milis');
  delete from sigma.milis where email = private.sg_email(p_email);
end $$;

-- =====================================================================
-- RPC — newsletter (semua pengguna SIGMA)
-- =====================================================================

-- p = {judul, template, isian, html, personalisasi}. p_versi = updated_at saat dibuka (cek bentrok penyuntingan).
create or replace function sigma.simpan_newsletter(p_id uuid, p jsonb, p_versi timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sg_cek_boleh();
  v_n   sigma.newsletter;
  v_html text := coalesce(p ->> 'html', '');
begin
  if private.sg_teks(p ->> 'judul', 200) is null then raise exception 'Judul (subjek email) wajib diisi.'; end if;
  if length(v_html) < 50 then raise exception 'Isi newsletter kosong.'; end if;
  if length(v_html) > 300000 then raise exception 'Newsletter terlalu besar (> 300 KB). Kurangi gambar tersisip/teks tempelan.'; end if;
  if v_html ~* '<script|javascript:|\son[a-z]+\s*=' then raise exception 'Newsletter memuat skrip yang tidak diizinkan.'; end if;
  if coalesce(p ->> 'template', '') not in ('pengumuman','informasi','survei','undangan','profil','promosi','lama') then
    raise exception 'Template tidak dikenal.';
  end if;
  if p_id is null then
    insert into sigma.newsletter (judul, template, isian, html, personalisasi, dibuat_oleh, diubah_oleh)
    values (private.sg_teks(p ->> 'judul', 200), p ->> 'template', coalesce(p -> 'isian', '{}'), v_html,
            coalesce((p ->> 'personalisasi')::boolean, false), v_me, v_me)
    returning * into v_n;
  else
    select * into v_n from sigma.newsletter where id = p_id for update;
    if not found then raise exception 'Newsletter tidak ditemukan (mungkin sudah dihapus).'; end if;
    if p_versi is not null and v_n.updated_at > p_versi + interval '1 second' then
      raise exception 'Newsletter ini baru saja diubah orang lain. Simpan sebagai salinan atau muat ulang.' using errcode = '40001';
    end if;
    update sigma.newsletter set judul = private.sg_teks(p ->> 'judul', 200), template = p ->> 'template',
      isian = coalesce(p -> 'isian', '{}'), html = v_html, personalisasi = coalesce((p ->> 'personalisasi')::boolean, false), diubah_oleh = v_me
    where id = p_id returning * into v_n;
  end if;
  return jsonb_build_object('id', v_n.id, 'updated_at', v_n.updated_at);
end $$;

-- Hapus: pembuat atau admin. Broadcast yang sudah memakai newsletter tetap menyimpan salinan HTML-nya.
create or replace function sigma.hapus_newsletter(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sg_cek_boleh(); v_oleh uuid;
begin
  select dibuat_oleh into v_oleh from sigma.newsletter where id = p_id;
  if not found then raise exception 'Newsletter tidak ditemukan.'; end if;
  if v_oleh is distinct from v_me and not private.sg_admin() then
    raise exception 'Hanya pembuat newsletter atau admin yang dapat menghapusnya.' using errcode = '42501';
  end if;
  delete from sigma.newsletter where id = p_id;
end $$;

-- Daftar newsletter tanpa HTML (ringan) + nama pembuat/pengubah + jumlah broadcast.
create or replace function sigma.daftar_newsletter()
returns table (id uuid, judul text, template text, personalisasi boolean, sumber text, dibuat_oleh uuid, pembuat text, pengubah text,
               created_at timestamptz, updated_at timestamptz, ukuran int, dikirim int, terakhir_dikirim timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sg_cek_boleh();
  return query
  select n.id, n.judul, n.template, n.personalisasi, n.sumber, n.dibuat_oleh, o1.nama, o2.nama, n.created_at, n.updated_at, length(n.html),
         (select count(*)::int from sigma.broadcast b where b.newsletter_id = n.id and b.status <> 'dibatalkan'),
         (select max(b.created_at) from sigma.broadcast b where b.newsletter_id = n.id and b.status <> 'dibatalkan')
  from sigma.newsletter n
  left join core.orang o1 on o1.id = n.dibuat_oleh
  left join core.orang o2 on o2.id = n.diubah_oleh
  order by n.updated_at desc;
end $$;

-- =====================================================================
-- RPC — sasaran & broadcast
-- =====================================================================
-- Sasaran (jsonb):
--   {"kelompok":"alumni", "angkatan_dari":1990, "angkatan_sampai":2010, "lulus_dari":…, "lulus_sampai":…, "lokasi":["DKI Jakarta"], "kosong_lokasi":false}
--   {"kelompok":"mitra", "kategori":["Sekolah"], "lingkup":["Dalam Negeri"], "lokasi":[…], "program":[…]}
--   {"kelompok":"pengguna", "angkatan_dari":…, "angkatan_sampai":…, "lokasi":[…], "kelompok_survei":["S1 - Tracer Study"]}
--   {"kelompok":"internal", "jenis":["dosen","tendik"]}           -- dari core (status aktif)
--   {"kelompok":"manual", "email":["a@b.c", …]}                    -- maks. 50 (kirim uji / daftar kecil)
--   {"kelompok":"milis", "milis":["alumni.dtgd@ugm.ac.id"]}         -- hanya mode milis
-- Hasil: semua kandidat dengan alasan (kirim | berhenti | nonaktif | email_bermasalah | tanpa_email | duplikat).

create or replace function private.sg_kandidat(p jsonb)
returns table (email text, nama text, sumber text, alasan text)
language plpgsql stable security definer set search_path = '' as $$
declare
  k     text := coalesce(p ->> 'kelompok', '');
  a_dr  int := nullif(p ->> 'angkatan_dari', '')::int;
  a_sp  int := nullif(p ->> 'angkatan_sampai', '')::int;
  l_dr  int := nullif(p ->> 'lulus_dari', '')::int;
  l_sp  int := nullif(p ->> 'lulus_sampai', '')::int;
  lok   text[] := (select coalesce(array_agg(btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p -> 'lokasi', '[]')) x where btrim(x) <> '');
  kat   text[] := (select coalesce(array_agg(btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p -> 'kategori', '[]')) x where btrim(x) <> '');
  lin   text[] := (select coalesce(array_agg(btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p -> 'lingkup', '[]')) x where btrim(x) <> '');
  prg   text[] := (select coalesce(array_agg(btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p -> 'program', '[]')) x where btrim(x) <> '');
  kel   text[] := (select coalesce(array_agg(btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p -> 'kelompok_survei', '[]')) x where btrim(x) <> '');
  jns   text[] := (select coalesce(array_agg(btrim(x)), '{}') from jsonb_array_elements_text(coalesce(p -> 'jenis', '[]')) x where btrim(x) <> '');
  tanpa_lok boolean := coalesce((p ->> 'kosong_lokasi')::boolean, false);
begin
  if k = 'alumni' then
    return query
    select a.email, a.nama, 'alumni'::text,
           case when a.email is null then 'tanpa_email' when not private.sg_email_ok(a.email) then 'email_bermasalah'
                when exists (select 1 from sigma.berhenti b where b.email = a.email) then 'berhenti'
                when not a.aktif then 'nonaktif' else 'kirim' end
    from sigma.alumni a
    where (a_dr is null or a.angkatan >= a_dr) and (a_sp is null or a.angkatan <= a_sp)
      and (l_dr is null or a.tahun_lulus >= l_dr) and (l_sp is null or a.tahun_lulus <= l_sp)
      and ((cardinality(lok) = 0 and not tanpa_lok) or a.lokasi = any (lok) or (tanpa_lok and a.lokasi is null));
  elsif k = 'mitra' then
    return query
    select m.email, coalesce(m.pic_nama, m.nama), 'mitra'::text,
           case when m.email is null then 'tanpa_email' when not private.sg_email_ok(m.email) then 'email_bermasalah'
                when exists (select 1 from sigma.berhenti b where b.email = m.email) then 'berhenti'
                when not m.aktif then 'nonaktif' else 'kirim' end
    from sigma.mitra m
    where (cardinality(kat) = 0 or m.kategori = any (kat)) and (cardinality(lin) = 0 or m.lingkup = any (lin))
      and (cardinality(lok) = 0 or m.lokasi = any (lok)) and (cardinality(prg) = 0 or m.program = any (prg));
  elsif k = 'pengguna' then
    return query
    select pl.email, pl.nama, 'pengguna'::text,
           case when pl.email is null then 'tanpa_email' when not private.sg_email_ok(pl.email) then 'email_bermasalah'
                when exists (select 1 from sigma.berhenti b where b.email = pl.email) then 'berhenti'
                when not pl.aktif then 'nonaktif' else 'kirim' end
    from sigma.pengguna_lulusan pl
    where (a_dr is null or pl.angkatan >= a_dr) and (a_sp is null or pl.angkatan <= a_sp)
      and (cardinality(lok) = 0 or pl.lokasi = any (lok)) and (cardinality(kel) = 0 or pl.kelompok = any (kel));
  elsif k = 'internal' then
    return query
    select o.email, coalesce(d.nama_gelar, o.nama), case when d.orang_id is not null then 'dosen' else 'tendik' end,
           case when not private.sg_email_ok(o.email) then 'email_bermasalah'
                when exists (select 1 from sigma.berhenti b where b.email = o.email) then 'berhenti' else 'kirim' end
    from core.orang o
    left join core.dosen d on d.orang_id = o.id and d.status in ('Aktif','')
    left join core.tendik t on t.orang_id = o.id and t.status in ('Aktif','')
    where o.aktif and o.email is not null
      and ((d.orang_id is not null and (cardinality(jns) = 0 or 'dosen' = any (jns)))
        or (t.orang_id is not null and (cardinality(jns) = 0 or 'tendik' = any (jns))));
  elsif k = 'manual' then
    if jsonb_array_length(coalesce(p -> 'email', '[]')) > 50 then raise exception 'Daftar email manual maksimal 50 alamat.'; end if;
    return query
    select e.v, coalesce((select a.nama from sigma.alumni a where a.email = e.v limit 1),
                         (select o.nama from core.orang o where o.email = e.v limit 1)), 'manual'::text,
           case when not private.sg_email_ok(e.v) then 'email_bermasalah'
                when exists (select 1 from sigma.berhenti b where b.email = e.v) then 'berhenti' else 'kirim' end
    from (select distinct private.sg_email(x) v from jsonb_array_elements_text(coalesce(p -> 'email', '[]')) x) e
    where e.v is not null;
  elsif k = 'milis' then
    return query
    select ml.email, ml.label, 'milis'::text, 'kirim'::text
    from sigma.milis ml
    where ml.aktif and ml.email in (select private.sg_email(x) from jsonb_array_elements_text(coalesce(p -> 'milis', '[]')) x);
  else
    raise exception 'Kelompok sasaran tidak dikenal.';
  end if;
end $$;

-- Pratinjau jumlah penerima sebelum mengirim.
create or replace function sigma.hitung_sasaran(p_sasaran jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  perform private.sg_cek_boleh();
  with k as (select * from private.sg_kandidat(p_sasaran)),
  u as (select distinct on (k.email) k.* from k where k.alasan = 'kirim' order by k.email, k.nama nulls last)
  select jsonb_build_object(
    'kandidat', (select count(*) from k),
    'kirim', (select count(*) from u),
    'berhenti', (select count(*) from k where alasan = 'berhenti'),
    'nonaktif', (select count(*) from k where alasan = 'nonaktif'),
    'email_bermasalah', (select count(*) from k where alasan = 'email_bermasalah'),
    'tanpa_email', (select count(*) from k where alasan = 'tanpa_email'),
    'duplikat', (select count(*) from k where alasan = 'kirim') - (select count(*) from u),
    'contoh', coalesce((select jsonb_agg(jsonb_build_object('email', x.email, 'nama', x.nama)) from (select * from u order by u.nama nulls last limit 8) x), '[]'),
    'bermasalah', coalesce((select jsonb_agg(jsonb_build_object('email', x.email, 'nama', x.nama)) from (select * from k where k.alasan = 'email_bermasalah' order by k.nama limit 20) x), '[]'))
  into r;
  return r;
end $$;

-- Buat broadcast: salin HTML newsletter, hitung penerima di DB, masukkan antrean.
-- p_jadwal null = sekarang. Mode milis hanya untuk sasaran milis; sasaran milis hanya untuk mode milis.
create or replace function sigma.buat_broadcast(p_newsletter uuid, p_mode text, p_sasaran jsonb, p_jadwal timestamptz default null,
                                                p_ringkasan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sg_cek_boleh();
  v_n   sigma.newsletter;
  v_b   sigma.broadcast;
  v_jml int;
  v_kel text := coalesce(p_sasaran ->> 'kelompok', '');
begin
  if p_mode not in ('personal','bcc','milis') then raise exception 'Mode pengiriman tidak dikenal.'; end if;
  if (p_mode = 'milis') <> (v_kel = 'milis') then raise exception 'Mode milis hanya untuk sasaran milis (dan sebaliknya).'; end if;
  select * into v_n from sigma.newsletter where id = p_newsletter;
  if not found then raise exception 'Newsletter tidak ditemukan.'; end if;
  if p_jadwal is not null and p_jadwal < now() - interval '5 minutes' then raise exception 'Jadwal tidak boleh di masa lalu.'; end if;
  if p_jadwal is not null and p_jadwal > now() + interval '90 days' then raise exception 'Jadwal paling lambat 90 hari ke depan.'; end if;
  -- cegah klik ganda: broadcast sama (newsletter + sasaran + mode) dalam 2 menit terakhir oleh orang yang sama
  if exists (select 1 from sigma.broadcast b where b.newsletter_id = p_newsletter and b.mode = p_mode and b.sasaran = p_sasaran
             and b.dibuat_oleh = v_me and b.status <> 'dibatalkan' and b.created_at > now() - interval '2 minutes') then
    raise exception 'Broadcast yang sama baru saja dibuat. Lihat Riwayat sebelum mengirim ulang.';
  end if;

  insert into sigma.broadcast (newsletter_id, subjek, html, mode, sasaran, ringkasan, jadwal, status, dibuat_oleh)
  values (v_n.id, v_n.judul, v_n.html, p_mode, coalesce(p_sasaran, '{}'), private.sg_teks(p_ringkasan, 500), coalesce(p_jadwal, now()), 'antre', v_me)
  returning * into v_b;

  insert into sigma.kirim (broadcast_id, email, nama, sumber)
  select distinct on (k.email) v_b.id, k.email, private.sg_teks(k.nama, 200), k.sumber
  from private.sg_kandidat(p_sasaran) k where k.alasan = 'kirim'
  order by k.email, k.nama nulls last;
  get diagnostics v_jml = row_count;
  if v_jml = 0 then raise exception 'Tidak ada penerima yang bisa dikirimi dengan filter ini.'; end if;
  if v_jml > 20000 then raise exception 'Penerima terlalu banyak (% > 20.000).', v_jml; end if;
  update sigma.broadcast set jumlah = v_jml where id = v_b.id;
  return jsonb_build_object('id', v_b.id, 'jumlah', v_jml, 'jadwal', v_b.jadwal,
    'gas_url', (select g.gas_url from sigma.pengaturan g where g.id));
end $$;

-- Batalkan sisa antrean (pembuat atau admin).
create or replace function sigma.batalkan_broadcast(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sg_cek_boleh(); v_b sigma.broadcast; v_n int;
begin
  select * into v_b from sigma.broadcast where id = p_id for update;
  if not found then raise exception 'Broadcast tidak ditemukan.'; end if;
  if v_b.dibuat_oleh is distinct from v_me and not private.sg_admin() then
    raise exception 'Hanya pembuat broadcast atau admin yang dapat membatalkannya.' using errcode = '42501';
  end if;
  if v_b.status not in ('antre','dikirim') then raise exception 'Broadcast ini sudah tidak berjalan.'; end if;
  update sigma.kirim set status = 'dibatalkan' where broadcast_id = p_id and status = 'antre';
  get diagnostics v_n = row_count;
  update sigma.broadcast set
    status = case when exists (select 1 from sigma.kirim k where k.broadcast_id = p_id and k.status in ('terkirim','gagal','proses')) then 'selesai' else 'dibatalkan' end,
    dibatalkan_oleh = v_me, selesai_at = now()
  where id = p_id;
  return jsonb_build_object('dibatalkan', v_n);
end $$;

-- Kirim ulang penerima yang gagal (pembuat atau admin). Email yang kini berhenti/bermasalah tidak diantrekan ulang.
create or replace function sigma.kirim_ulang_gagal(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sg_cek_boleh(); v_b sigma.broadcast; v_n int;
begin
  select * into v_b from sigma.broadcast where id = p_id for update;
  if not found then raise exception 'Broadcast tidak ditemukan.'; end if;
  if v_b.dibuat_oleh is distinct from v_me and not private.sg_admin() then
    raise exception 'Hanya pembuat broadcast atau admin yang dapat mengirim ulang.' using errcode = '42501';
  end if;
  if v_b.html is null then raise exception 'Log lama (impor) tidak dapat dikirim ulang.'; end if;
  update sigma.kirim k set status = 'antre', galat = null, diklaim_at = null
  where k.broadcast_id = p_id and k.status = 'gagal' and private.sg_email_ok(k.email)
    and not exists (select 1 from sigma.berhenti b where b.email = k.email);
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Tidak ada penerima gagal yang bisa dikirim ulang.'; end if;
  update sigma.broadcast set status = 'antre', selesai_at = null, jadwal = least(jadwal, now()) where id = p_id;
  return jsonb_build_object('diantrekan', v_n, 'gas_url', (select g.gas_url from sigma.pengaturan g where g.id));
end $$;

-- Riwayat broadcast BERHALAMAN (server-side). p_status: '' | berjalan | selesai | gagal | dibatalkan | arsip.
-- p_bulan: 'YYYY-MM' atau ''. Mengembalikan {total, halaman, ukuran, baris:[…]}.
create or replace function sigma.riwayat(p_halaman int default 1, p_ukuran int default 20, p_cari text default '',
                                         p_status text default '', p_bulan text default '')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_uk  int := least(greatest(coalesce(p_ukuran, 20), 5), 100);
  v_hal int := greatest(coalesce(p_halaman, 1), 1);
  v_dr  timestamptz; v_sp timestamptz;
  r jsonb;
begin
  perform private.sg_cek_boleh();
  if coalesce(p_bulan, '') ~ '^\d{4}-\d{2}$' then
    v_dr := (p_bulan || '-01')::date::timestamp at time zone 'Asia/Jakarta';
    v_sp := ((p_bulan || '-01')::date + interval '1 month')::timestamp at time zone 'Asia/Jakarta';
  end if;
  with h as (
    select b.*, o.nama pembuat,
           count(k.id) filter (where k.status = 'terkirim') n_terkirim,
           count(k.id) filter (where k.status = 'gagal') n_gagal,
           count(k.id) filter (where k.status in ('antre','proses')) n_antre,
           count(k.id) filter (where k.status = 'dibatalkan') n_batal
    from sigma.broadcast b
    left join core.orang o on o.id = b.dibuat_oleh
    left join sigma.kirim k on k.broadcast_id = b.id
    where (coalesce(p_cari, '') = '' or b.subjek ilike private.sg_like(p_cari) or b.ringkasan ilike private.sg_like(p_cari))
      and (v_dr is null or (b.created_at >= v_dr and b.created_at < v_sp))
    group by b.id, o.nama
  ), f as (
    select * from h
    where coalesce(p_status, '') = ''
       or (p_status = 'berjalan' and h.status in ('antre','dikirim'))
       or (p_status = 'selesai' and h.status in ('selesai','arsip'))
       or (p_status = 'gagal' and (h.n_gagal > 0 or coalesce(cardinality(h.gagal_lama), 0) > 0 or h.status_lama ilike '%gagal%'))
       or (p_status = h.status)
  )
  select jsonb_build_object('total', (select count(*) from f), 'halaman', v_hal, 'ukuran', v_uk,
    'baris', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'no_lama', x.no_lama, 'subjek', x.subjek, 'mode', x.mode, 'ringkasan', x.ringkasan, 'jumlah', x.jumlah,
        'jadwal', x.jadwal, 'status', x.status, 'status_lama', x.status_lama, 'jumlah_gagal_lama', coalesce(cardinality(x.gagal_lama), 0),
        'pembuat', x.pembuat, 'dibuat_oleh', x.dibuat_oleh, 'created_at', x.created_at, 'mulai_at', x.mulai_at, 'selesai_at', x.selesai_at,
        'newsletter_id', x.newsletter_id, 'ada_html', x.html is not null,
        'terkirim', x.n_terkirim, 'gagal', x.n_gagal, 'antre', x.n_antre, 'dibatalkan', x.n_batal) order by x.created_at desc)
      from (select * from f order by f.created_at desc offset (v_hal - 1) * v_uk limit v_uk) x), '[]'))
  into r;
  return r;
end $$;

-- Rincian satu broadcast: HTML salinan + penerima berhalaman (cari/status).
create or replace function sigma.rincian_broadcast(p_id uuid, p_halaman int default 1, p_ukuran int default 50,
                                                   p_status text default '', p_cari text default '')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_uk  int := least(greatest(coalesce(p_ukuran, 50), 10), 200);
  v_hal int := greatest(coalesce(p_halaman, 1), 1);
  v_b   sigma.broadcast;
begin
  perform private.sg_cek_boleh();
  select * into v_b from sigma.broadcast where id = p_id;
  if not found then raise exception 'Broadcast tidak ditemukan.'; end if;
  return jsonb_build_object(
    'html', v_b.html, 'sasaran', v_b.sasaran, 'gagal_lama', to_jsonb(coalesce(v_b.gagal_lama, '{}')), 'status_lama', v_b.status_lama,
    'total', (select count(*) from sigma.kirim k where k.broadcast_id = p_id
              and (coalesce(p_status, '') = '' or k.status = p_status or (p_status = 'antre' and k.status = 'proses'))
              and (coalesce(p_cari, '') = '' or k.email ilike private.sg_like(p_cari) or k.nama ilike private.sg_like(p_cari))),
    'penerima', coalesce((select jsonb_agg(jsonb_build_object('email', x.email, 'nama', x.nama, 'sumber', x.sumber, 'status', x.status,
                                   'galat', x.galat, 'dikirim_at', x.dikirim_at, 'percobaan', x.percobaan) order by x.id)
      from (select * from sigma.kirim k where k.broadcast_id = p_id
              and (coalesce(p_status, '') = '' or k.status = p_status or (p_status = 'antre' and k.status = 'proses'))
              and (coalesce(p_cari, '') = '' or k.email ilike private.sg_like(p_cari) or k.nama ilike private.sg_like(p_cari))
            order by k.id offset (v_hal - 1) * v_uk limit v_uk) x), '[]'));
end $$;

-- =====================================================================
-- RPC — pengaturan & token GAS (superadmin)
-- =====================================================================
create or replace function sigma.simpan_pengaturan(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v sigma.pengaturan; v_url text := btrim(coalesce(p ->> 'url_publik', ''));
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin yang dapat mengubah pengaturan pengirim.' using errcode = '42501'; end if;
  if v_url <> '' and right(v_url, 1) <> '/' then v_url := v_url || '/'; end if;
  if p ? 'balas_ke' and private.sg_email(p ->> 'balas_ke') is not null and not private.sg_email_ok(private.sg_email(p ->> 'balas_ke')) then
    raise exception 'Alamat balasan (reply-to) tidak valid.';
  end if;
  if p ? 'alamat_to' and not private.sg_email_ok(private.sg_email(p ->> 'alamat_to')) then raise exception 'Alamat "To" mode BCC tidak valid.'; end if;
  begin
    update sigma.pengaturan set
      url_publik = coalesce(nullif(v_url, ''), url_publik),
      nama_pengirim = coalesce(private.sg_teks(p ->> 'nama_pengirim', 120), nama_pengirim),
      balas_ke = case when p ? 'balas_ke' then private.sg_email(p ->> 'balas_ke') else balas_ke end,
      alamat_to = coalesce(private.sg_email(p ->> 'alamat_to'), alamat_to),
      gas_url = case when p ? 'gas_url' then nullif(btrim(p ->> 'gas_url'), '') else gas_url end,
      ukuran_bcc = coalesce(nullif(p ->> 'ukuran_bcc', '')::smallint, ukuran_bcc),
      diubah_oleh = private.orang_saya(), updated_at = now()
    where id returning * into v;
  exception when check_violation then
    raise exception 'Pengaturan tidak valid: URL publik harus https://…/, URL GAS harus https://script.google.com/macros/s/…/exec, ukuran BCC 1–100.';
  end;
  return to_jsonb(v);
end $$;

create or replace function sigma.buat_token_gas()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_token text;
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin.' using errcode = '42501'; end if;
  v_token := 'sgm_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  update private.sigma_gerbang set token_hash = encode(sha256(convert_to(v_token, 'UTF8')), 'hex'),
         token_dibuat_at = now(), token_dibuat_oleh = private.email_saya() where id = 1;
  return v_token;
end $$;

create or replace function sigma.status_gas()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g private.sigma_gerbang;
begin
  perform private.sg_cek_boleh();
  select * into g from private.sigma_gerbang where id = 1;
  return jsonb_build_object('token_ada', g.token_hash is not null, 'token_dibuat_at', g.token_dibuat_at, 'token_dibuat_oleh',
    case when private.is_superadmin() then g.token_dibuat_oleh end, 'kontak_at', g.kontak_at, 'kuota_sisa', g.kuota_sisa,
    'versi', g.versi_gas, 'galat', g.galat_terakhir);
end $$;

-- =====================================================================
-- GERBANG (anon) — dipanggil GAS pengirim (bertoken) & halaman berhenti berlangganan
-- =====================================================================
create or replace function private.sg_cek_token(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_hash text;
begin
  select token_hash into v_hash from private.sigma_gerbang where id = 1;
  if v_hash is null or p_token is null or length(p_token) > 200
     or encode(sha256(convert_to(p_token, 'UTF8')), 'hex') <> v_hash then
    raise exception 'Token tidak valid.' using errcode = '42501';
  end if;
end $$;
revoke all on function private.sg_cek_token(text) from public, anon, authenticated;

-- Ambil satu batch antrean. p_kuota = MailApp.getRemainingDailyQuota(); p_maks = batas per eksekusi (waktu GAS ≤ 6 menit).
-- Mode BCC memakai kuota per penerima (sama dengan MailApp). Penerima "proses" > 20 menit dikembalikan ke antrean.
create or replace function gerbang.sigma_ambil(p_token text, p_kuota int, p_maks int default 100, p_versi text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_b   sigma.broadcast;
  v_n   int;
  v_pen jsonb;
  g     sigma.pengaturan;
begin
  perform private.sg_cek_token(p_token);
  update private.sigma_gerbang set kontak_at = now(), kuota_sisa = p_kuota, versi_gas = coalesce(left(p_versi, 40), versi_gas) where id = 1;
  update sigma.kirim set status = 'antre' where status = 'proses' and diklaim_at < now() - interval '20 minutes';

  select b.* into v_b from sigma.broadcast b
  where b.status in ('antre','dikirim') and b.jadwal <= now()
    and exists (select 1 from sigma.kirim k where k.broadcast_id = b.id and k.status = 'antre')
  order by b.jadwal, b.created_at
  limit 1 for update skip locked;
  if not found then
    -- broadcast tanpa sisa antrean → selesai
    update sigma.broadcast b set status = 'selesai', selesai_at = coalesce(b.selesai_at, now())
    where b.status in ('antre','dikirim') and b.jadwal <= now()
      and not exists (select 1 from sigma.kirim k where k.broadcast_id = b.id and k.status in ('antre','proses'));
    return jsonb_build_object('ada', false, 'alasan', 'antrean kosong');
  end if;

  v_n := case when v_b.mode = 'milis' then 20 else least(greatest(coalesce(p_kuota, 0), 0), least(greatest(coalesce(p_maks, 100), 1), 2000)) end;
  if v_n <= 0 then return jsonb_build_object('ada', false, 'alasan', 'kuota harian habis'); end if;

  with c as (
    select k.id from sigma.kirim k where k.broadcast_id = v_b.id and k.status = 'antre' order by k.id limit v_n for update skip locked
  ), u as (
    update sigma.kirim k set status = 'proses', diklaim_at = now(), percobaan = k.percobaan + 1
    from c where k.id = c.id
    returning k.id, k.email, k.nama, k.token
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'email', u.email, 'nama', u.nama, 'token', u.token) order by u.id), '[]') into v_pen from u;

  update sigma.broadcast set status = 'dikirim', mulai_at = coalesce(mulai_at, now()) where id = v_b.id;
  select * into g from sigma.pengaturan where id;
  return jsonb_build_object('ada', true,
    'broadcast', jsonb_build_object('id', v_b.id, 'subjek', v_b.subjek, 'html', v_b.html, 'mode', v_b.mode),
    'pengaturan', jsonb_build_object('nama_pengirim', g.nama_pengirim, 'balas_ke', g.balas_ke, 'alamat_to', g.alamat_to,
                                     'ukuran_bcc', g.ukuran_bcc, 'url_berhenti', g.url_publik || 'berhenti.html'),
    'penerima', v_pen);
end $$;

-- Lapor hasil: p_hasil = [{id, ok:true|false, galat:"…"}]. Hanya baris berstatus "proses" yang diubah.
create or replace function gerbang.sigma_lapor(p_token text, p_hasil jsonb, p_kuota int default null, p_galat text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ok int; v_gagal int;
begin
  perform private.sg_cek_token(p_token);
  if p_hasil is null or jsonb_typeof(p_hasil) <> 'array' or jsonb_array_length(p_hasil) > 5000 then
    raise exception 'Hasil tidak valid.' using errcode = '22023';
  end if;
  with h as (select (x ->> 'id')::bigint id, coalesce((x ->> 'ok')::boolean, false) ok, left(x ->> 'galat', 500) galat
             from jsonb_array_elements(p_hasil) x),
  u as (update sigma.kirim k set status = case when h.ok then 'terkirim' else 'gagal' end,
          galat = case when h.ok then null else coalesce(h.galat, 'Gagal dikirim') end,
          dikirim_at = case when h.ok then now() else k.dikirim_at end
        from h where k.id = h.id and k.status = 'proses' returning k.broadcast_id, h.ok)
  select count(*) filter (where ok), count(*) filter (where not ok) into v_ok, v_gagal from u;
  update sigma.broadcast b set status = 'selesai', selesai_at = now()
  where b.status in ('antre','dikirim')
    and not exists (select 1 from sigma.kirim k where k.broadcast_id = b.id and k.status in ('antre','proses'))
    and exists (select 1 from sigma.kirim k where k.broadcast_id = b.id);
  update private.sigma_gerbang set kontak_at = now(), kuota_sisa = coalesce(p_kuota, kuota_sisa),
         galat_terakhir = case when p_galat is not null then left(p_galat, 500) || ' (' || to_char(now() at time zone 'Asia/Jakarta', 'DD-MM HH24:MI') || ')' else galat_terakhir end
  where id = 1;
  return jsonb_build_object('terkirim', v_ok, 'gagal', v_gagal);
end $$;

-- Impor draf HTML lama dari folder Drive "Broadcast" (dijalankan sekali dari GAS akun official).
-- p_daftar = [{drive_file_id, judul, html, isian (objek data-json bila ada), dibuat (ISO)}]
create or replace function gerbang.sigma_impor_draf(p_token text, p_daftar jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare x jsonb; v_n int := 0; v_lewat int := 0; v_t text; v_tgl timestamptz;
begin
  perform private.sg_cek_token(p_token);
  if p_daftar is null or jsonb_typeof(p_daftar) <> 'array' or jsonb_array_length(p_daftar) > 200 then
    raise exception 'Daftar tidak valid (maks. 200).' using errcode = '22023';
  end if;
  for x in select * from jsonb_array_elements(p_daftar) loop
    if coalesce(x ->> 'drive_file_id', '') !~ '^[A-Za-z0-9_-]{10,100}$' or length(coalesce(x ->> 'html', '')) not between 50 and 300000
       or (x ->> 'html') ~* '<script|javascript:' then
      v_lewat := v_lewat + 1; continue;
    end if;
    v_t := coalesce(x -> 'isian' ->> 'templateType', 'lama');
    if v_t not in ('pengumuman','informasi','survei','undangan','profil','promosi') then v_t := 'lama'; end if;
    begin v_tgl := (x ->> 'dibuat')::timestamptz; exception when others then v_tgl := now(); end;
    insert into sigma.newsletter (judul, template, isian, html, personalisasi, sumber, drive_file_id, created_at, updated_at)
    values (coalesce(private.sg_teks(x ->> 'judul', 200), 'Draf lama'), v_t,
            case when jsonb_typeof(x -> 'isian') = 'object' then x -> 'isian' else '{}'::jsonb end,
            -- gambar template dari github.io pribadi → server departemen; tautan Google Form unsubscribe → halaman berhenti SIGMA
            replace(replace(x ->> 'html', 'https://calvinwijaya.github.io/sigma/template/', (select g.url_publik from sigma.pengaturan g where g.id) || 'template/'),
                    'http://ugm.id/UnsubscribeGeodesi', '{{TAUTAN_BERHENTI}}'), coalesce((x -> 'isian' ->> 'usePersonalisasi')::boolean, false), 'impor_drive', x ->> 'drive_file_id',
            coalesce(v_tgl, now()), coalesce(v_tgl, now()))
    on conflict (drive_file_id) do nothing;
    if found then v_n := v_n + 1; else v_lewat := v_lewat + 1; end if;
  end loop;
  return jsonb_build_object('diimpor', v_n, 'dilewati', v_lewat);
end $$;

-- Berhenti berlangganan (publik, tanpa login). p_kunci = token dari tautan email (mode personal) ATAU alamat email
-- (formulir). Batas: 200 permintaan formulir per jam (seluruh sistem) agar tidak disalahgunakan massal.
create or replace function gerbang.sigma_berhenti(p_kunci text, p_alasan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kunci text := btrim(coalesce(p_kunci, ''));
  v_email text;
  v_sumber text;
begin
  if v_kunci ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select k.email into v_email from sigma.kirim k where k.token = v_kunci::uuid;
    if v_email is null then raise exception 'Tautan berhenti berlangganan tidak dikenal atau sudah kedaluwarsa. Gunakan formulir dengan alamat email Anda.'; end if;
    v_sumber := 'tautan';
  else
    v_email := private.sg_email(v_kunci);
    if v_email is null or not private.sg_email_ok(v_email) then raise exception 'Alamat email tidak valid.'; end if;
    if (select count(*) from sigma.berhenti b where b.sumber = 'formulir' and b.created_at > now() - interval '1 hour') >= 200 then
      raise exception 'Terlalu banyak permintaan. Silakan coba lagi nanti.';
    end if;
    v_sumber := 'formulir';
  end if;
  insert into sigma.berhenti (email, alasan, sumber) values (v_email, private.sg_teks(p_alasan, 500), v_sumber)
  on conflict (email) do nothing;
  return jsonb_build_object('ok', true,
    'email', regexp_replace(v_email, '^(.{1,2})[^@]*(@.*)$', '\1•••\2'));   -- disamarkan
end $$;

-- ---------------------------------------------------------------- grant RPC
grant execute on function sigma.saya(), sigma.statistik(), sigma.simpan_kontak(text, uuid, jsonb, timestamptz),
  sigma.hapus_kontak(text, uuid), sigma.impor_kontak(text, jsonb, boolean), sigma.atur_berhenti(text, boolean, text),
  sigma.simpan_milis(text, text, smallint, boolean), sigma.hapus_milis(text),
  sigma.simpan_newsletter(uuid, jsonb, timestamptz), sigma.hapus_newsletter(uuid), sigma.daftar_newsletter(),
  sigma.hitung_sasaran(jsonb), sigma.buat_broadcast(uuid, text, jsonb, timestamptz, text), sigma.batalkan_broadcast(uuid),
  sigma.kirim_ulang_gagal(uuid), sigma.riwayat(int, int, text, text, text), sigma.rincian_broadcast(uuid, int, int, text, text),
  sigma.simpan_pengaturan(jsonb), sigma.buat_token_gas(), sigma.status_gas()
  to authenticated;
revoke all on function private.sg_kandidat(jsonb) from public, anon, authenticated;
revoke execute on function gerbang.sigma_ambil(text, int, int, text), gerbang.sigma_lapor(text, jsonb, int, text),
  gerbang.sigma_impor_draf(text, jsonb), gerbang.sigma_berhenti(text, text) from public;
grant execute on function gerbang.sigma_ambil(text, int, int, text), gerbang.sigma_lapor(text, jsonb, int, text),
  gerbang.sigma_impor_draf(text, jsonb), gerbang.sigma_berhenti(text, text) to anon, authenticated, service_role;
grant execute on all functions in schema sigma, gerbang to service_role;

notify pgrst, 'reload schema';
