-- =====================================================================
-- MyDTGD v2.0 — SISTEM ASISTEN (23 Nov 2026)
-- Pendaftaran, seleksi, logbook & reviu asisten praktikum/tutor + logbook THL + tracker media
-- Departemen Teknik Geodesi FT UGM
--
-- Pengganti 9 GAS (Auth Dosen/Asisten/THL, Daftar MK, Asisten Daftar, Asisten Terpilih, Logbook Asisten,
-- Logbook THL, Tracker Media) — semuanya web app "ANYONE_ANONYMOUS" tanpa token: siapa pun yang tahu URL bisa
-- membaca seluruh data pendaftar (no. HP, NIM, nilai), mengubah status diterima/ditolak, atau menghapus logbook.
-- Spreadsheet: Daftar MK dan Kebutuhan Asisten, Daftar Pendaftar Asisten Tutor, Daftar Asisten Terpilih,
-- Log Book Asisten, Database Asisten (reviu), Log Book THL, Daftar THL Terpilih, Daftar Kebutuhan THL dan
-- Dosen PIC, Tracker Desain DTGD, + 3 spreadsheet autentifikasi.
--
-- Tabel:
--   periode            : semester (Gasal 26/27, …); satu aktif; pendaftaran buka/tutup (admin)
--   mata_kuliah        : katalog sementara (kode, nama, SKS). NANTI diganti tabel MK di schema siporto (satu sumber).
--   kelas + kelas_dosen: kebutuhan asisten/tutor per kelas per periode + dosen pengampu (diajukan dosen/admin)
--   pendaftaran        : 1 baris per mahasiswa per kelas (menggantikan Pendaftar + Terpilih: kolom status)
--   logbook            : logbook asisten per pertemuan (tidak bisa backdate)
--   reviu              : reviu dosen di akhir semester, melekat pada mahasiswa → tampil saat mendaftar lagi
--   thl_pekerjaan(+_dosen, _anggota), thl_profil, thl_logbook : THL
--   media_pesanan      : tracker media (pesanan desain → desain → copywriting → QC → publikasi)
--
-- Hak akses (keputusan Calvin 23 Nov 2026):
--   * Admin = superadmin + nuri_ana@ugm.ac.id (core.akses level admin): semua kelas, pendaftar, logbook, periode,
--     pengaturan, THL.
--   * Dosen: melihat semua kelas yang membuka asisten; mengajukan kelas MK yang diampunya; melihat pendaftar &
--     memutuskan (terima/tolak) HANYA kelas yang diampunya; memantau logbook + catatan; reviu akhir semester.
--   * Pemantau THL (calvin.wijaya@ via superadmin, cecep.pratama@ via core.akses peran_khusus "pemantau THL"):
--     Monitor THL + Tracker Media (+ kelola pekerjaan & anggota THL).
--   * Mahasiswa: mendaftar saat periode dibuka (maks. 2 MATA KULIAH berbeda per periode; beberapa kelas di MK yang
--     sama dihitung 1), ubah/batal selama menunggu & periode buka. Diterima → menu Logbook Asisten (hanya hari ini
--     atau ke depan). Periode DITUTUP: yang tidak punya pendaftaran diterima/menunggu tidak bisa membuka Sistem Asisten.
--     Saat periode ditutup, semua pendaftar yang masih menunggu keputusan → otomatis ditolak (revisi 0500).
--     Logbook yang tanggalnya sudah lewat tidak bisa diubah/dihapus asisten.
--   * THL: logbook harian per pekerjaan; anggota pekerjaan Media → Tracker Media.
--   * Tidak ada SELECT/INSERT/UPDATE/DELETE langsung dari browser: semua lewat RPC (diperiksa di database).
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `sistemasisten`.
-- Jalankan SETELAH 20261123000300_pesanruang_admin.sql, lalu _impor_lokal/17_impor_sistemasisten.sql.
-- Aman dijalankan ulang.
-- =====================================================================

create schema if not exists sistemasisten;

-- ---------------------------------------------------------------- pengaturan
create table if not exists sistemasisten.pengaturan (
  id                   boolean primary key default true check (id),
  maks_mk              smallint not null default 2 check (maks_mk between 1 and 5),
  grup_wa_url          text check (grup_wa_url is null or grup_wa_url ~ '^https://[^\s<>"]+$'),
  ketentuan_url        text check (ketentuan_url is null or ketentuan_url ~ '^https://[^\s<>"]+$'),
  target_media_bulan   smallint not null default 32 check (target_media_bulan between 0 and 1000),
  target_media_tahun   smallint not null default 384 check (target_media_tahun between 0 and 10000),
  diubah_oleh          uuid references core.orang(id),
  updated_at           timestamptz not null default now()
);
comment on column sistemasisten.pengaturan.maks_mk is 'Maks. mata kuliah berbeda yang boleh didaftar per periode (kelas di MK sama dihitung 1).';
insert into sistemasisten.pengaturan (id, grup_wa_url, ketentuan_url)
values (true, 'https://chat.whatsapp.com/KDNW42sVF5d8MVxUCOupwY',
        'https://drive.google.com/file/d/13e-e8LK46hjBtwxFHgGWjl_kQ2l5lmCp/view')
on conflict (id) do nothing;

-- ---------------------------------------------------------------- periode
create table if not exists sistemasisten.periode (
  id            uuid primary key default gen_random_uuid(),
  nama          text not null unique check (nama ~ '^(Gasal|Genap) [0-9]{2}/[0-9]{2}$'),
  urutan        int generated always as (
                  (2000 + substring(nama from 7 for 2)::int) * 2 + case when nama like 'Genap%' then 1 else 0 end) stored,
  aktif         boolean not null default false,
  pendaftaran   text not null default 'tutup' check (pendaftaran in ('buka','tutup')),
  dibuka_at     timestamptz,
  ditutup_at    timestamptz,
  diubah_oleh   uuid references core.orang(id),
  created_at    timestamptz not null default now()
);
create unique index if not exists periode_satu_aktif on sistemasisten.periode (aktif) where aktif;
comment on column sistemasisten.periode.urutan is 'Urutan kronologis: Gasal 26/27 > Genap 25/26 > Gasal 25/26.';

-- ---------------------------------------------------------------- katalog mata kuliah (sementara → siporto)
create table if not exists sistemasisten.mata_kuliah (
  kode        text primary key check (kode ~ '^[A-Z]{2,5}[0-9]{5,7}$'),
  nama        text not null check (btrim(nama) <> ''),
  sks         smallint check (sks between 0 and 12),
  semester    smallint check (semester between 1 and 14),
  updated_at  timestamptz not null default now()
);
comment on table sistemasisten.mata_kuliah is 'Katalog MK sementara. Rencana: diganti/di-sinkron dari schema siporto (sumber tunggal MK).';

-- ---------------------------------------------------------------- kelas (kebutuhan asisten)
create table if not exists sistemasisten.kelas (
  id             uuid primary key default gen_random_uuid(),
  periode_id     uuid not null references sistemasisten.periode(id) on delete restrict,
  kode_mk        text not null references sistemasisten.mata_kuliah(kode) on update cascade,
  nama_mk        text not null check (btrim(nama_mk) <> ''),
  kebutuhan      text not null default 'Asisten Praktikum' check (kebutuhan in ('Asisten Praktikum','Tutor')),
  kelas          text not null check (kelas ~ '^[A-Za-z0-9 ._-]{1,12}$'),
  hari           text check (hari in ('Senin','Selasa','Rabu','Kamis','Jumat','Sabtu','Minggu')),
  jam_mulai      time,
  jam_selesai    time,
  kuota_kelas    smallint check (kuota_kelas between 0 and 500),
  kuota_asisten  smallint not null default 1 check (kuota_asisten between 0 and 20),
  status         text not null default 'dibuka' check (status in ('dibuka','ditutup')),
  catatan        text,
  diajukan_oleh  uuid references core.orang(id),
  sumber         text not null default 'sistem',
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (periode_id, kode_mk, kelas),
  check ((jam_mulai is null) = (jam_selesai is null) and (jam_selesai is null or jam_selesai > jam_mulai))
);
create index if not exists kelas_periode_idx on sistemasisten.kelas (periode_id, kode_mk);

create table if not exists sistemasisten.kelas_dosen (
  kelas_id  uuid not null references sistemasisten.kelas(id) on delete cascade,
  orang_id  uuid not null references core.orang(id),
  urutan    smallint not null check (urutan between 1 and 5),
  primary key (kelas_id, orang_id),
  unique (kelas_id, urutan)
);
create index if not exists kelas_dosen_orang_idx on sistemasisten.kelas_dosen (orang_id);

-- ---------------------------------------------------------------- pendaftaran (pendaftar + terpilih)
create table if not exists sistemasisten.pendaftaran (
  id               uuid primary key default gen_random_uuid(),
  kelas_id         uuid not null references sistemasisten.kelas(id) on delete restrict,
  orang_id         uuid not null references core.orang(id),
  no_hp            text check (no_hp is null or no_hp ~ '^0[0-9]{8,14}$'),
  nilai_teori      text check (nilai_teori is null or nilai_teori in ('A','A-','A/B','B+','B','B-','B/C','C+','C')),
  nilai_praktikum  text check (nilai_praktikum is null or nilai_praktikum in ('A','A-','A/B','B+','B','B-','B/C','C+','C')),
  status           text not null default 'menunggu' check (status in ('menunggu','diterima','ditolak')),
  alasan           text,
  diputuskan_oleh  uuid references core.orang(id),
  diputuskan_at    timestamptz,
  sumber           text not null default 'sistem',
  reg_lama         text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (kelas_id, orang_id)
);
create index if not exists pendaftaran_orang_idx on sistemasisten.pendaftaran (orang_id);

-- ---------------------------------------------------------------- logbook asisten
create table if not exists sistemasisten.logbook (
  id                uuid primary key default gen_random_uuid(),
  pendaftaran_id    uuid not null references sistemasisten.pendaftaran(id) on delete cascade,
  tanggal           date not null,
  minggu_ke         smallint check (minggu_ke between 1 and 6),
  jam_mulai         time,
  jam_selesai       time,
  materi            text not null check (btrim(materi) <> ''),
  jenis             text not null default 'Praktikum' check (jenis in ('Praktikum','Tutor')),
  jumlah_hadir      smallint check (jumlah_hadir between 0 and 1000),
  link_dokumentasi  text,
  catatan_dosen     text,
  catatan_oleh      uuid references core.orang(id),
  catatan_at        timestamptz,
  sumber            text not null default 'sistem',
  log_lama          text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  check ((jam_mulai is null) = (jam_selesai is null) and (jam_selesai is null or jam_selesai > jam_mulai))
);
create index if not exists logbook_pendaftaran_idx on sistemasisten.logbook (pendaftaran_id, tanggal);
create unique index if not exists logbook_log_lama_idx on sistemasisten.logbook (log_lama) where log_lama is not null;

-- ---------------------------------------------------------------- reviu akhir semester
create table if not exists sistemasisten.reviu (
  pendaftaran_id  uuid primary key references sistemasisten.pendaftaran(id) on delete cascade,
  isi             text not null check (btrim(isi) <> ''),
  penilaian       text check (penilaian in ('Sangat baik','Baik','Cukup','Kurang')),
  dibuat_oleh     uuid references core.orang(id),
  sumber          text not null default 'sistem',
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

-- ---------------------------------------------------------------- THL
create table if not exists sistemasisten.thl_pekerjaan (
  id          uuid primary key default gen_random_uuid(),
  tahun       smallint not null check (tahun between 2020 and 2100),
  nama        text not null check (btrim(nama) <> ''),
  kebutuhan   smallint check (kebutuhan between 0 and 50),
  media       boolean not null default false,
  aktif       boolean not null default true,
  created_at  timestamptz not null default now(),
  unique (tahun, nama)
);
comment on column sistemasisten.thl_pekerjaan.media is 'Pekerjaan tim media → anggotanya membuka Tracker Media.';

create table if not exists sistemasisten.thl_pekerjaan_dosen (
  pekerjaan_id  uuid not null references sistemasisten.thl_pekerjaan(id) on delete cascade,
  orang_id      uuid not null references core.orang(id),
  urutan        smallint not null check (urutan between 1 and 5),
  primary key (pekerjaan_id, orang_id),
  unique (pekerjaan_id, urutan)
);
comment on column sistemasisten.thl_pekerjaan_dosen.urutan is '1 = Ketua Tim (penanda tangan daftar hadir THL).';

create table if not exists sistemasisten.thl_anggota (
  pekerjaan_id  uuid not null references sistemasisten.thl_pekerjaan(id) on delete cascade,
  orang_id      uuid not null references core.orang(id),
  created_at    timestamptz not null default now(),
  primary key (pekerjaan_id, orang_id)
);
create index if not exists thl_anggota_orang_idx on sistemasisten.thl_anggota (orang_id);

create table if not exists sistemasisten.thl_profil (
  orang_id        uuid primary key references core.orang(id) on delete cascade,
  nama_panggilan  text check (nama_panggilan is null or btrim(nama_panggilan) <> ''),
  no_hp           text check (no_hp is null or no_hp ~ '^0[0-9]{8,14}$')
);

create table if not exists sistemasisten.thl_logbook (
  id            uuid primary key default gen_random_uuid(),
  orang_id      uuid not null references core.orang(id),
  pekerjaan_id  uuid not null references sistemasisten.thl_pekerjaan(id) on delete restrict,
  tanggal       date not null,
  jam_masuk     time not null,
  jam_pulang    time not null,
  jumlah_jam    numeric(5,2) generated always as (round((extract(epoch from (jam_pulang - jam_masuk)) / 3600.0)::numeric, 2)) stored,
  aktivitas     text not null check (btrim(aktivitas) <> ''),
  sumber        text not null default 'sistem',
  log_lama      text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check (jam_pulang > jam_masuk)
);
create index if not exists thl_logbook_orang_idx on sistemasisten.thl_logbook (orang_id, tanggal);
create unique index if not exists thl_logbook_log_lama_idx on sistemasisten.thl_logbook (log_lama) where log_lama is not null;

-- ---------------------------------------------------------------- tracker media
create table if not exists sistemasisten.media_pesanan (
  id                uuid primary key default gen_random_uuid(),
  kode              text not null unique,
  tanggal           date not null default ((now() at time zone 'Asia/Jakarta')::date),
  pemberi           text not null check (btrim(pemberi) <> ''),        -- kode dosen (HST, CPT, …) atau nama unit
  jenis_konten      text not null check (btrim(jenis_konten) <> ''),
  judul             text not null check (btrim(judul) <> ''),
  detail            text,
  link_dokumentasi  text,
  link_desain       text,
  medsos            text[] not null default '{}',
  desainer          uuid[] not null default '{}',
  desainer_lama     text,                                               -- nama di sheet yang tidak cocok dengan THL
  copywriter        uuid[] not null default '{}',
  copywriter_lama   text,
  caption           text,
  reviewer          text,                                               -- kode dosen QC
  catatan_qc        text,
  jadwal_publikasi  date,
  link_post         text[] not null default '{}',
  status            text not null default 'request' check (status in
                    ('request','desain','tunggu_copy','copywrite','qc','publikasi','terbit','revisi_desain','revisi_caption','revisi')),
  dicatat_oleh      uuid references core.orang(id),
  sumber            text not null default 'sistem',
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index if not exists media_tanggal_idx on sistemasisten.media_pesanan (tanggal);

-- ---------------------------------------------------------------- updated_at + audit
do $$
declare t text;
begin
  foreach t in array array['kelas','pendaftaran','logbook','reviu','thl_logbook','media_pesanan','mata_kuliah'] loop
    execute format('drop trigger if exists trg_upd on sistemasisten.%I', t);
    execute format('create trigger trg_upd before update on sistemasisten.%I for each row execute function private.set_updated_at()', t);
  end loop;
  foreach t in array array['periode','kelas','pendaftaran','logbook','thl_pekerjaan','thl_logbook','media_pesanan'] loop
    execute format('drop trigger if exists trg_audit on sistemasisten.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sistemasisten.%I for each row execute function private.catat_audit()', t);
  end loop;
  foreach t in array array['reviu'] loop
    execute format('drop trigger if exists trg_audit on sistemasisten.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sistemasisten.%I for each row execute function private.catat_audit(''pendaftaran_id'')', t);
  end loop;
end $$;

-- ---------------------------------------------------------------- akses aplikasi
update core.aplikasi set akses_dasar = '{dosen,mahasiswa,thl}', url = './sistemasisten/' where id = 'sistemasisten';

-- Admin: nuri_ana@ (tendik). Superadmin otomatis admin.
insert into core.akses (orang_id, aplikasi_id, level, catatan)
select o.id, 'sistemasisten', 'admin', 'Admin Sistem Asisten — keputusan Calvin 23 Nov 2026'
from core.orang o where o.email = 'nuri_ana@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do update set level = 'admin'
  where core.akses.level <> 'cabut';
-- Pemantau THL: cecep.pratama@ (Monitor THL + Tracker Media). Calvin = superadmin.
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, catatan)
select o.id, 'sistemasisten', 'pengguna', 'pemantau THL', 'Monitor THL & Tracker Media — keputusan Calvin 23 Nov 2026'
from core.orang o where o.email = 'cecep.pratama@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do update
  set peran_khusus = case when core.akses.peran_khusus is null or core.akses.peran_khusus = '' then 'pemantau THL'
                          when core.akses.peran_khusus ~* 'pemantau\s*thl' then core.akses.peran_khusus
                          else core.akses.peran_khusus || ', pemantau THL' end;

-- =====================================================================
-- Fungsi bantu (private)
-- =====================================================================
create or replace function private.sa_hari_ini()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'Asia/Jakarta')::date
$$;

create or replace function private.sa_anggota_thl(p_orang uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sistemasisten.thl_anggota a join sistemasisten.thl_pekerjaan p on p.id = a.pekerjaan_id
                 where a.orang_id = p_orang and p.aktif)
$$;

-- Level di Sistem Asisten: akses core (dosen/mahasiswa/THL/akses per orang) ATAU anggota pekerjaan THL aktif
-- (mis. tendik media yang tercatat sebagai anggota tim media).
create or replace function private.sa_level()
returns text language plpgsql stable security definer set search_path = '' as $$
declare v text := private.level_akses('sistemasisten');
begin
  if v is not null then return v; end if;
  if private.orang_saya() is not null and private.sa_anggota_thl(private.orang_saya()) then
    -- akses dicabut eksplisit tetap menang
    if exists (select 1 from core.akses a where a.orang_id = private.orang_saya() and a.aplikasi_id = 'sistemasisten' and a.level = 'cabut') then
      return null;
    end if;
    return 'pengguna';
  end if;
  return null;
end $$;

create or replace function private.sa_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.sa_level() in ('admin','superadmin'), false)
$$;

create or replace function private.sa_dosen()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from core.dosen d where d.orang_id = private.orang_saya() and d.status in ('Aktif',''))
$$;

create or replace function private.sa_mhs()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from core.mahasiswa m where m.orang_id = private.orang_saya() and m.status in ('Aktif',''))
$$;

create or replace function private.sa_thl()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.orang_saya() is not null and (
    exists (select 1 from core.thl h where h.orang_id = private.orang_saya() and h.status in ('Aktif',''))
    or private.sa_anggota_thl(private.orang_saya()))
$$;

create or replace function private.sa_pemantau_thl()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.sa_admin() or exists (
    select 1 from core.akses a
    where a.orang_id = private.orang_saya() and a.aplikasi_id = 'sistemasisten' and a.level in ('pengguna','admin')
      and a.peran_khusus ~* 'pemantau\s*thl'
      and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date))
$$;

-- Anggota tim media (THL) — boleh mengerjakan desain/copywriting/publikasi.
create or replace function private.sa_tim_media()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sistemasisten.thl_anggota a join sistemasisten.thl_pekerjaan p on p.id = a.pekerjaan_id
                 where a.orang_id = private.orang_saya() and p.media and p.aktif)
$$;

create or replace function private.sa_media()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.sa_level() is not null and (private.sa_pemantau_thl() or private.sa_tim_media())
$$;

create or replace function private.sa_periode_aktif()
returns uuid language sql stable security definer set search_path = '' as $$
  select p.id from sistemasisten.periode p where p.aktif limit 1
$$;

create or replace function private.sa_pengampu(p_kelas uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = p_kelas and kd.orang_id = private.orang_saya())
$$;

create or replace function private.sa_cek_boleh()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or private.sa_level() is null then
    raise exception 'Anda tidak memiliki akses ke Sistem Asisten.' using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;

create or replace function private.sa_cek_admin(p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.sa_admin() then
    raise exception 'Hanya admin Sistem Asisten yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;

create or replace function private.sa_cek_kelola_kelas(p_kelas uuid, p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sa_cek_boleh();
  if not (private.sa_admin() or private.sa_pengampu(p_kelas)) then
    raise exception 'Hanya dosen pengampu kelas ini atau admin yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;

create or replace function private.sa_teks(p text, p_maks int)
returns text language sql immutable set search_path = '' as $$
  select nullif(left(btrim(regexp_replace(coalesce(p, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F]', '', 'g')), p_maks), '')
$$;

-- No. HP → 0xxxxxxxxx (dari 8…, 62…, +62…, 0…). Tidak valid → exception.
create or replace function private.sa_hp(p text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := regexp_replace(coalesce(p, ''), '\D', '', 'g');
begin
  if v = '' then return null; end if;
  if v like '62%' then v := '0' || substr(v, 3);
  elsif v like '8%' then v := '0' || v; end if;
  if v !~ '^0[0-9]{8,14}$' then raise exception 'Nomor HP "%" tidak valid. Contoh: 081234567890.', left(p, 30); end if;
  return v;
end $$;

create or replace function private.sa_url(p text, p_label text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := btrim(coalesce(p, ''));
begin
  if v = '' then return null; end if;
  if v !~ '^https?://[^\s<>"]+$' or length(v) > 1000 then raise exception '% harus berupa tautan https://… yang valid.', p_label; end if;
  return v;
end $$;

-- Status akses mahasiswa pada periode aktif.
create or replace function private.sa_status_mhs(p_orang uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with pr as (select * from sistemasisten.periode where aktif limit 1),
  s as (select count(*) filter (where d.status = 'diterima') dt, count(*) filter (where d.status = 'menunggu') mn,
               count(*) filter (where d.status = 'ditolak') dl
        from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
        where d.orang_id = p_orang and k.periode_id = (select id from pr))
  select jsonb_build_object(
    'periode', (select nama from pr), 'pendaftaran', coalesce((select pendaftaran from pr), 'tutup'),
    'diterima', s.dt, 'menunggu', s.mn, 'ditolak', s.dl, 'asisten', s.dt > 0,
    'boleh_masuk', coalesce((select pendaftaran from pr) = 'buka', false) or s.dt > 0 or s.mn > 0)
  from s
$$;

-- Tolak otomatis: periode TUTUP & MK (kode) sudah punya asisten diterima → pendaftar MK itu yang masih menunggu ditolak.
create or replace function private.sa_tolak_otomatis(p_periode uuid, p_kode text default null)
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  -- Keputusan 23 Nov 2026 (revisi): saat periode pendaftaran ditutup, SEMUA pendaftar yang masih menunggu keputusan
  -- ditolak (kelas lain di MK yang sama tetap bisa menunggu selama periode masih dibuka). p_kode dipertahankan untuk
  -- kompatibilitas; bila diisi hanya MK itu yang diproses.
  update sistemasisten.pendaftaran d
  set status = 'ditolak', alasan = 'Otomatis: periode pendaftaran ditutup tanpa keputusan dosen pengampu.',
      diputuskan_at = now(), diputuskan_oleh = null
  from sistemasisten.kelas k
  where d.kelas_id = k.id and k.periode_id = p_periode and d.status = 'menunggu'
    and (p_kode is null or k.kode_mk = p_kode);
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- RLS + grant (tanpa akses tabel langsung)
do $$
declare t text;
begin
  foreach t in array array['pengaturan','periode','mata_kuliah','kelas','kelas_dosen','pendaftaran','logbook','reviu',
                           'thl_pekerjaan','thl_pekerjaan_dosen','thl_anggota','thl_profil','thl_logbook','media_pesanan'] loop
    execute format('alter table sistemasisten.%I enable row level security', t);
  end loop;
end $$;
revoke all on schema sistemasisten from public, anon;
revoke all on all tables in schema sistemasisten from public, anon, authenticated;
revoke all on all functions in schema sistemasisten from public, anon, authenticated;
alter default privileges in schema sistemasisten revoke execute on functions from public;
alter default privileges in schema sistemasisten revoke all on tables from anon, authenticated;
grant usage on schema sistemasisten to authenticated;
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sa\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;

-- =====================================================================
-- RPC — umum
-- =====================================================================
create or replace function sistemasisten.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null then return null; end if;
  v_lvl := private.sa_level();
  if v_lvl is null then return null; end if;
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'level', v_lvl, 'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'dosen', d.orang_id is not null and d.status in ('Aktif',''), 'kode_dosen', d.kode_dosen,
      'mahasiswa', case when m.orang_id is not null and m.status in ('Aktif','') then jsonb_build_object('nim', m.nim, 'angkatan', m.angkatan, 'jenjang', m.jenjang) end,
      'thl', private.sa_thl(), 'tim_media', private.sa_tim_media(), 'pemantau_thl', private.sa_pemantau_thl(),
      'media', private.sa_media(),
      'periode', (select jsonb_build_object('id', p.id, 'nama', p.nama, 'pendaftaran', p.pendaftaran, 'dibuka_at', p.dibuka_at, 'ditutup_at', p.ditutup_at)
                  from sistemasisten.periode p where p.aktif),
      'status_mhs', case when m.orang_id is not null then private.sa_status_mhs(o.id) end,
      'hari_ini', private.sa_hari_ini())
    from core.orang o
    left join core.dosen d on d.orang_id = o.id
    left join core.mahasiswa m on m.orang_id = o.id
    where o.id = v_id);
end $$;

create or replace function sistemasisten.referensi()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g sistemasisten.pengaturan;
begin
  perform private.sa_cek_boleh();
  select * into g from sistemasisten.pengaturan where id;
  return jsonb_build_object(
    'periode', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'nama', p.nama, 'aktif', p.aktif, 'pendaftaran', p.pendaftaran,
                                  'dibuka_at', p.dibuka_at, 'ditutup_at', p.ditutup_at) order by p.urutan desc) from sistemasisten.periode p), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama), 'nama_pendek', o.nama)
                                order by o.nama)
                       from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and d.status in ('Aktif','')), '[]'),
    'mata_kuliah', coalesce((select jsonb_agg(jsonb_build_object('kode', mk.kode, 'nama', mk.nama, 'sks', mk.sks, 'semester', mk.semester) order by mk.kode)
                             from sistemasisten.mata_kuliah mk), '[]'),
    'pengaturan', jsonb_build_object('maks_mk', g.maks_mk, 'grup_wa_url', g.grup_wa_url,
                                     'ketentuan_url', g.ketentuan_url, 'target_media_bulan', g.target_media_bulan,
                                     'target_media_tahun', g.target_media_tahun, 'updated_at', g.updated_at));
end $$;

-- Daftar kelas yang membuka asisten pada satu periode (default: aktif). Semua pengguna.
create or replace function sistemasisten.daftar_kelas(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := private.sa_cek_boleh();
  v_p  uuid := coalesce(p_periode, private.sa_periode_aktif());
  v_adm boolean := private.sa_admin();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', k.id, 'periode_id', k.periode_id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'sks', mk.sks, 'kebutuhan', k.kebutuhan,
      'kelas', k.kelas, 'hari', k.hari, 'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'),
      'kuota_kelas', k.kuota_kelas, 'kuota_asisten', k.kuota_asisten, 'status', k.status, 'catatan', k.catatan,
      'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', dd.kode_dosen, 'nama', coalesce(dd.nama_gelar, o.nama), 'urutan', kd.urutan) order by kd.urutan)
                         from sistemasisten.kelas_dosen kd join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id
                         where kd.kelas_id = k.id), '[]'),
      'diterima', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status = 'diterima'),
      'pendaftar', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status <> 'ditolak'),
      'pengampu', exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me),
      'bisa_kelola', v_adm or exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me),
      'status_saya', (select d.status from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.orang_id = v_me),
      'updated_at', k.updated_at)
      order by k.nama_mk, k.kode_mk, k.kelas)
    from sistemasisten.kelas k left join sistemasisten.mata_kuliah mk on mk.kode = k.kode_mk
    where k.periode_id = v_p), '[]');
end $$;

-- =====================================================================
-- RPC — kelas (dosen pengampu / admin)
-- p = {kode_mk, nama_mk, kebutuhan, kelas, hari, jam_mulai, jam_selesai, kuota_kelas, kuota_asisten, status, catatan,
--      dosen:[orang_id …] (urutan sesuai larik)}. Dosen wajib menjadi salah satu pengampu.
-- =====================================================================
create or replace function sistemasisten.simpan_kelas(p_id uuid, p jsonb, p_versi timestamptz default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.sa_cek_boleh();
  v_adm   boolean := private.sa_admin();
  v_id    uuid := p_id;
  v_k     sistemasisten.kelas;
  v_p     uuid;
  v_kode  text := upper(regexp_replace(coalesce(p ->> 'kode_mk', ''), '\s', '', 'g'));
  v_nama  text := private.sa_teks(p ->> 'nama_mk', 160);
  v_dosen uuid[];
  v_jm    time; v_js time;
  i int;
begin
  if not (v_adm or private.sa_dosen()) then
    raise exception 'Hanya dosen atau admin yang dapat mengajukan kebutuhan asisten.' using errcode = '42501';
  end if;
  if v_id is not null then
    select * into v_k from sistemasisten.kelas where id = v_id for update;
    if not found then raise exception 'Kelas tidak ditemukan (mungkin sudah dihapus).'; end if;
    if not (v_adm or private.sa_pengampu(v_id)) then
      raise exception 'Hanya dosen pengampu kelas ini atau admin yang dapat mengubahnya.' using errcode = '42501';
    end if;
    if p_versi is not null and v_k.updated_at > p_versi + interval '1 second' then
      raise exception 'Data kelas ini baru saja diubah orang lain. Muat ulang lalu ulangi.' using errcode = '40001';
    end if;
    v_p := v_k.periode_id;
  else
    v_p := coalesce(nullif(p ->> 'periode_id', '')::uuid, private.sa_periode_aktif());
    if v_p is null then raise exception 'Belum ada periode aktif. Hubungi admin.'; end if;
  end if;
  if not v_adm and v_p is distinct from private.sa_periode_aktif() then
    raise exception 'Kelas periode sebelumnya hanya bisa diubah admin.' using errcode = '42501';
  end if;
  if v_kode !~ '^[A-Z]{2,5}[0-9]{5,7}$' then raise exception 'Kode mata kuliah "%" tidak valid (contoh: TKGD262505).', left(v_kode, 20); end if;
  if v_nama is null then raise exception 'Nama mata kuliah wajib diisi.'; end if;
  if coalesce(p ->> 'kebutuhan', '') not in ('Asisten Praktikum','Tutor') then raise exception 'Kebutuhan harus Asisten Praktikum atau Tutor.'; end if;
  if private.sa_teks(p ->> 'kelas', 12) is null then raise exception 'Kelas wajib diisi (mis. A, B, IUP).'; end if;
  v_jm := nullif(p ->> 'jam_mulai', '')::time; v_js := nullif(p ->> 'jam_selesai', '')::time;
  if (v_jm is null) <> (v_js is null) or (v_js is not null and v_js <= v_jm) then raise exception 'Jam selesai harus setelah jam mulai.'; end if;
  if p ->> 'kebutuhan' = 'Asisten Praktikum' and (v_jm is null or nullif(p ->> 'hari', '') is null) then
    raise exception 'Hari dan jam praktikum wajib diisi.';
  end if;

  select coalesce(array_agg(x::uuid order by n), '{}') into v_dosen
  from jsonb_array_elements_text(coalesce(p -> 'dosen', '[]')) with ordinality as t(x, n) where nullif(x, '') is not null;
  if cardinality(v_dosen) = 0 then raise exception 'Pilih minimal satu dosen pengampu.'; end if;
  if cardinality(v_dosen) > 5 then raise exception 'Maksimal 5 dosen pengampu.'; end if;
  if (select count(distinct x) from unnest(v_dosen) x) <> cardinality(v_dosen) then raise exception 'Dosen pengampu tidak boleh ganda.'; end if;
  if exists (select 1 from unnest(v_dosen) x where not exists (select 1 from core.dosen d where d.orang_id = x)) then
    raise exception 'Pengampu harus dosen yang terdaftar.';
  end if;
  if not v_adm and not (v_me = any (v_dosen)) then
    raise exception 'Anda harus tercantum sebagai salah satu dosen pengampu.';
  end if;

  -- katalog MK: tambahkan bila belum ada (nama katalog tidak ditimpa)
  insert into sistemasisten.mata_kuliah (kode, nama) values (v_kode, v_nama) on conflict (kode) do nothing;

  begin
    if v_id is null then
      insert into sistemasisten.kelas (periode_id, kode_mk, nama_mk, kebutuhan, kelas, hari, jam_mulai, jam_selesai, kuota_kelas,
                                       kuota_asisten, status, catatan, diajukan_oleh)
      values (v_p, v_kode, v_nama, p ->> 'kebutuhan', upper(private.sa_teks(p ->> 'kelas', 12)), nullif(p ->> 'hari', ''), v_jm, v_js,
              nullif(p ->> 'kuota_kelas', '')::smallint, coalesce(nullif(p ->> 'kuota_asisten', '')::smallint, 1),
              coalesce(nullif(p ->> 'status', ''), 'dibuka'), private.sa_teks(p ->> 'catatan', 500), v_me)
      returning id into v_id;
    else
      update sistemasisten.kelas set kode_mk = v_kode, nama_mk = v_nama, kebutuhan = p ->> 'kebutuhan',
        kelas = upper(private.sa_teks(p ->> 'kelas', 12)), hari = nullif(p ->> 'hari', ''), jam_mulai = v_jm, jam_selesai = v_js,
        kuota_kelas = nullif(p ->> 'kuota_kelas', '')::smallint, kuota_asisten = coalesce(nullif(p ->> 'kuota_asisten', '')::smallint, kuota_asisten),
        status = coalesce(nullif(p ->> 'status', ''), status), catatan = private.sa_teks(p ->> 'catatan', 500)
      where id = v_id;
    end if;
  exception
    when unique_violation then raise exception 'Kelas % untuk mata kuliah % sudah ada di periode ini.', upper(p ->> 'kelas'), v_kode;
    when check_violation then raise exception 'Isian kelas tidak valid (kuota asisten 0–20, kuota kelas 0–500, hari Senin–Minggu).';
  end;

  delete from sistemasisten.kelas_dosen where kelas_id = v_id;
  for i in 1 .. cardinality(v_dosen) loop
    insert into sistemasisten.kelas_dosen (kelas_id, orang_id, urutan) values (v_id, v_dosen[i], i);
  end loop;
  return v_id;
end $$;

create or replace function sistemasisten.hapus_kelas(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sa_cek_kelola_kelas(p_id, 'menghapus kelas');
  if exists (select 1 from sistemasisten.pendaftaran where kelas_id = p_id) then
    raise exception 'Kelas ini sudah memiliki pendaftar. Ubah status lowongan menjadi "ditutup" alih-alih menghapus.';
  end if;
  delete from sistemasisten.kelas where id = p_id;
  if not found then raise exception 'Kelas tidak ditemukan.'; end if;
end $$;

-- =====================================================================
-- RPC — mahasiswa: daftar, ubah, batal, status
-- p = {no_hp, nilai_teori, nilai_praktikum}
-- =====================================================================
create or replace function private.sa_cek_daftar(p_kelas uuid, p_orang uuid, p_mode text default 'baru')
returns void language plpgsql stable security definer set search_path = '' as $$
declare
  k   sistemasisten.kelas;
  pr  sistemasisten.periode;
  g   sistemasisten.pengaturan;
  v_mk text[];
  b   record;
begin
  select * into k from sistemasisten.kelas where id = p_kelas;
  if not found then raise exception 'Kelas tidak ditemukan.'; end if;
  select * into pr from sistemasisten.periode where id = k.periode_id;
  select * into g from sistemasisten.pengaturan where id;
  if not pr.aktif or pr.pendaftaran <> 'buka' then
    raise exception 'Periode pendaftaran asisten sudah ditutup.' using errcode = 'P0001', hint = 'periode_tutup';
  end if;
  if p_mode = 'batal' then return; end if;
  if p_mode = 'baru' then
    if k.status <> 'dibuka' then raise exception 'Lowongan asisten kelas ini sudah ditutup.'; end if;
    if (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status = 'diterima') >= k.kuota_asisten then
      raise exception 'Kuota asisten kelas ini sudah terpenuhi.';
    end if;
    if exists (select 1 from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.orang_id = p_orang) then
      raise exception 'Anda sudah mendaftar di kelas ini. Lihat menu Status Pendaftaran.';
    end if;
    -- maksimal N MATA KULIAH berbeda per periode (kelas lain di MK yang sama tidak menambah hitungan)
    select coalesce(array_agg(distinct k2.kode_mk), '{}') into v_mk
    from sistemasisten.pendaftaran d join sistemasisten.kelas k2 on k2.id = d.kelas_id
    where d.orang_id = p_orang and k2.periode_id = k.periode_id and d.status in ('menunggu','diterima');
    if not (k.kode_mk = any (v_mk)) and cardinality(v_mk) >= g.maks_mk then
      raise exception 'Anda sudah mendaftar di % mata kuliah berbeda (batas %). Batalkan salah satu di menu Status Pendaftaran untuk mendaftar mata kuliah lain.',
        cardinality(v_mk), g.maks_mk;
    end if;
  end if;
  -- jadwal bentrok dengan kelas lain yang didaftar
  if k.hari is not null and k.jam_mulai is not null then
    select k2.nama_mk, k2.kelas, k2.hari, to_char(k2.jam_mulai, 'HH24:MI') jm, to_char(k2.jam_selesai, 'HH24:MI') js into b
    from sistemasisten.pendaftaran d join sistemasisten.kelas k2 on k2.id = d.kelas_id
    where d.orang_id = p_orang and k2.periode_id = k.periode_id and d.status in ('menunggu','diterima') and k2.id <> k.id
      and k2.hari = k.hari and k2.jam_mulai is not null and k2.jam_mulai < k.jam_selesai and k.jam_mulai < k2.jam_selesai
    limit 1;
    if found then
      raise exception 'Jadwal bentrok dengan % kelas % (%, %–%).', b.nama_mk, b.kelas, b.hari, b.jm, b.js;
    end if;
  end if;
end $$;
revoke all on function private.sa_cek_daftar(uuid, uuid, text) from public, anon, authenticated;

create or replace function private.sa_nilai(p text)
returns text language sql immutable set search_path = '' as $$
  select nullif(nullif(upper(btrim(coalesce(p, ''))), '-'), '')
$$;

create or replace function sistemasisten.daftar(p_kelas uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.sa_cek_boleh();
  k    sistemasisten.kelas;
  v_id uuid;
  v_t  text := private.sa_nilai(p ->> 'nilai_teori');
  v_pr text := private.sa_nilai(p ->> 'nilai_praktikum');
  v_hp text := private.sa_hp(p ->> 'no_hp');
begin
  if not private.sa_mhs() then raise exception 'Pendaftaran asisten hanya untuk mahasiswa.' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('sa_daftar:' || v_me::text, 0));
  perform private.sa_cek_daftar(p_kelas, v_me);
  select * into k from sistemasisten.kelas where id = p_kelas;
  if v_hp is null then raise exception 'Nomor HP (WhatsApp) wajib diisi.'; end if;
  if v_t is null then raise exception 'Nilai mata kuliah sebelumnya wajib dipilih.'; end if;
  if k.nama_mk ilike '%praktikum%' and v_pr is null then raise exception 'Nilai praktikum sebelumnya wajib dipilih.'; end if;
  begin
    insert into sistemasisten.pendaftaran (kelas_id, orang_id, no_hp, nilai_teori, nilai_praktikum)
    values (p_kelas, v_me, v_hp, v_t, v_pr) returning id into v_id;
  exception when check_violation then raise exception 'Nilai yang dipilih tidak valid.';
  end;
  return v_id;
end $$;

create or replace function sistemasisten.ubah_pendaftaran(p_id uuid, p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.sa_cek_boleh();
  d    sistemasisten.pendaftaran;
  k    sistemasisten.kelas;
  v_t  text := private.sa_nilai(p ->> 'nilai_teori');
  v_pr text := private.sa_nilai(p ->> 'nilai_praktikum');
  v_hp text := private.sa_hp(p ->> 'no_hp');
begin
  select * into d from sistemasisten.pendaftaran where id = p_id for update;
  if not found or d.orang_id <> v_me then raise exception 'Pendaftaran tidak ditemukan.'; end if;
  if d.status <> 'menunggu' then raise exception 'Pendaftaran yang sudah diputuskan tidak bisa diubah.'; end if;
  perform private.sa_cek_daftar(d.kelas_id, v_me, 'ubah');
  select * into k from sistemasisten.kelas where id = d.kelas_id;
  if v_hp is null or v_t is null then raise exception 'Nomor HP dan nilai mata kuliah wajib diisi.'; end if;
  if k.nama_mk ilike '%praktikum%' and v_pr is null then raise exception 'Nilai praktikum sebelumnya wajib dipilih.'; end if;
  begin
    update sistemasisten.pendaftaran set no_hp = v_hp, nilai_teori = v_t, nilai_praktikum = v_pr where id = p_id;
  exception when check_violation then raise exception 'Nilai yang dipilih tidak valid.';
  end;
end $$;

create or replace function sistemasisten.batal_pendaftaran(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); d sistemasisten.pendaftaran;
begin
  select * into d from sistemasisten.pendaftaran where id = p_id for update;
  if not found or d.orang_id <> v_me then raise exception 'Pendaftaran tidak ditemukan.'; end if;
  if d.status <> 'menunggu' then raise exception 'Pendaftaran yang sudah diputuskan tidak bisa dibatalkan. Hubungi dosen pengampu.'; end if;
  perform private.sa_cek_daftar(d.kelas_id, v_me, 'batal');
  delete from sistemasisten.pendaftaran where id = p_id;
end $$;

-- Pendaftaran milik saya pada satu periode (default aktif).
create or replace function sistemasisten.pendaftaran_saya(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); v_p uuid := coalesce(p_periode, private.sa_periode_aktif());
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', d.id, 'kelas_id', k.id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan,
      'hari', k.hari, 'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'),
      'no_hp', d.no_hp, 'nilai_teori', d.nilai_teori, 'nilai_praktikum', d.nilai_praktikum, 'status', d.status, 'alasan', d.alasan,
      'diputuskan_at', d.diputuskan_at, 'created_at', d.created_at,
      'dosen', coalesce((select jsonb_agg(coalesce(dd.nama_gelar, o.nama) order by kd.urutan) from sistemasisten.kelas_dosen kd
                         join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id where kd.kelas_id = k.id), '[]'))
      order by k.nama_mk, k.kelas)
    from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
    where d.orang_id = v_me and k.periode_id = v_p), '[]');
end $$;

-- =====================================================================
-- RPC — dosen/admin: pendaftar & keputusan
-- =====================================================================
create or replace function sistemasisten.pendaftar(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  v_p   uuid := coalesce(p_periode, private.sa_periode_aktif());
  v_adm boolean := private.sa_admin();
begin
  if not (v_adm or private.sa_dosen()) then raise exception 'Menu pendaftar hanya untuk dosen dan admin.' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', k.id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan, 'hari', k.hari,
      'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'), 'kuota_asisten', k.kuota_asisten,
      'status', k.status, 'pengampu', exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me),
      'dosen', coalesce((select jsonb_agg(jsonb_build_object('kode', dd.kode_dosen, 'nama', coalesce(dd.nama_gelar, o.nama)) order by kd.urutan)
                         from sistemasisten.kelas_dosen kd join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id
                         where kd.kelas_id = k.id), '[]'),
      'pendaftar', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', d.id, 'orang_id', o.id, 'nama', o.nama, 'email', o.email, 'nim', m.nim, 'angkatan', m.angkatan,
          'no_hp', d.no_hp, 'nilai_teori', d.nilai_teori, 'nilai_praktikum', d.nilai_praktikum, 'status', d.status, 'alasan', d.alasan,
          'diputuskan_oleh', (select x.nama from core.orang x where x.id = d.diputuskan_oleh), 'diputuskan_at', d.diputuskan_at,
          'created_at', d.created_at,
          'mk_lain', coalesce((select jsonb_agg(jsonb_build_object('nama_mk', k2.nama_mk, 'kelas', k2.kelas, 'status', d2.status) order by k2.nama_mk)
                               from sistemasisten.pendaftaran d2 join sistemasisten.kelas k2 on k2.id = d2.kelas_id
                               where d2.orang_id = d.orang_id and k2.periode_id = k.periode_id and d2.id <> d.id), '[]'),
          'riwayat', coalesce((select jsonb_agg(jsonb_build_object('periode', p3.nama, 'nama_mk', k3.nama_mk, 'kelas', k3.kelas,
                                       'isi', r.isi, 'penilaian', r.penilaian, 'oleh', (select x.nama from core.orang x where x.id = r.dibuat_oleh))
                                       order by p3.urutan desc, k3.nama_mk)
                               from sistemasisten.pendaftaran d3 join sistemasisten.kelas k3 on k3.id = d3.kelas_id
                               join sistemasisten.periode p3 on p3.id = k3.periode_id
                               join sistemasisten.reviu r on r.pendaftaran_id = d3.id
                               where d3.orang_id = d.orang_id and k3.periode_id <> k.periode_id), '[]'),
          'pernah_asisten', (select count(*) from sistemasisten.pendaftaran d4 join sistemasisten.kelas k4 on k4.id = d4.kelas_id
                             where d4.orang_id = d.orang_id and d4.status = 'diterima' and k4.periode_id <> k.periode_id))
          order by case d.status when 'diterima' then 0 when 'menunggu' then 1 else 2 end, d.created_at)
        from sistemasisten.pendaftaran d join core.orang o on o.id = d.orang_id left join core.mahasiswa m on m.orang_id = o.id
        where d.kelas_id = k.id), '[]'))
      order by k.nama_mk, k.kelas)
    from sistemasisten.kelas k
    where k.periode_id = v_p
      and (v_adm or exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me))), '[]');
end $$;

-- p_status: diterima | ditolak | menunggu (batalkan keputusan). Kuota ditegakkan saat menerima.
create or replace function sistemasisten.putuskan(p_id uuid, p_status text, p_alasan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid;
  d    sistemasisten.pendaftaran;
  k    sistemasisten.kelas;
  pr   sistemasisten.periode;
  v_n  int := 0;
begin
  select * into d from sistemasisten.pendaftaran where id = p_id for update;
  if not found then raise exception 'Pendaftaran tidak ditemukan.'; end if;
  v_me := private.sa_cek_kelola_kelas(d.kelas_id, 'memutuskan pendaftar');
  if p_status not in ('diterima','ditolak','menunggu') then raise exception 'Status tidak dikenal.'; end if;
  select * into k from sistemasisten.kelas where id = d.kelas_id for update;
  select * into pr from sistemasisten.periode where id = k.periode_id;
  if not pr.aktif and not private.sa_admin() then
    raise exception 'Keputusan periode sebelumnya hanya bisa diubah admin.' using errcode = '42501';
  end if;
  if p_status = 'diterima' and d.status <> 'diterima'
     and (select count(*) from sistemasisten.pendaftaran x where x.kelas_id = k.id and x.status = 'diterima') >= k.kuota_asisten then
    raise exception 'Kuota asisten kelas ini (%) sudah terpenuhi. Naikkan kuota di Daftar MK bila memang perlu.', k.kuota_asisten;
  end if;
  if p_status = 'menunggu' and exists (select 1 from sistemasisten.logbook l where l.pendaftaran_id = d.id) then
    raise exception 'Asisten ini sudah mengisi logbook; keputusan tidak bisa dibatalkan.';
  end if;
  update sistemasisten.pendaftaran
  set status = p_status, alasan = case when p_status = 'ditolak' then private.sa_teks(p_alasan, 500) end,
      diputuskan_oleh = case when p_status = 'menunggu' then null else v_me end,
      diputuskan_at = case when p_status = 'menunggu' then null else now() end
  where id = p_id;
  return jsonb_build_object('status', p_status, 'ditolak_otomatis', v_n);
end $$;

-- Admin: hapus pendaftaran (salah input). Logbook ikut terhapus.
create or replace function sistemasisten.hapus_pendaftaran(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sa_cek_admin('menghapus pendaftaran');
  delete from sistemasisten.pendaftaran where id = p_id;
  if not found then raise exception 'Pendaftaran tidak ditemukan.'; end if;
end $$;

-- =====================================================================
-- RPC — logbook asisten
-- p = {tanggal, minggu_ke, jam_mulai, jam_selesai, materi, jenis, jumlah_hadir, link_dokumentasi}
-- =====================================================================
create or replace function private.sa_log_json(l sistemasisten.logbook)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', l.id, 'pendaftaran_id', l.pendaftaran_id, 'tanggal', l.tanggal, 'minggu_ke', l.minggu_ke,
    'jam_mulai', to_char(l.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(l.jam_selesai, 'HH24:MI'), 'materi', l.materi,
    'jenis', l.jenis, 'jumlah_hadir', l.jumlah_hadir, 'link_dokumentasi', l.link_dokumentasi, 'catatan_dosen', l.catatan_dosen,
    'catatan_oleh', (select o.nama from core.orang o where o.id = l.catatan_oleh), 'catatan_at', l.catatan_at,
    'sumber', l.sumber, 'created_at', l.created_at, 'updated_at', l.updated_at)
$$;

create or replace function sistemasisten.simpan_logbook(p_id uuid, p_pendaftaran uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me   uuid := private.sa_cek_boleh();
  v_hari date := private.sa_hari_ini();
  d      sistemasisten.pendaftaran;
  l      sistemasisten.logbook;
  pr     sistemasisten.periode;
  v_id   uuid := p_id;
  v_tgl  date;
  v_jm   time; v_js time;
  v_link text;
begin
  if v_id is not null then
    select * into l from sistemasisten.logbook where id = v_id for update;
    if not found then raise exception 'Logbook tidak ditemukan.'; end if;
    select * into d from sistemasisten.pendaftaran where id = l.pendaftaran_id;
  else
    select * into d from sistemasisten.pendaftaran where id = p_pendaftaran;
  end if;
  if d.id is null or d.orang_id <> v_me then raise exception 'Logbook hanya bisa diisi oleh asisten yang bersangkutan.' using errcode = '42501'; end if;
  if d.status <> 'diterima' then raise exception 'Logbook hanya untuk asisten yang sudah diterima.'; end if;
  select p.* into pr from sistemasisten.periode p join sistemasisten.kelas k on k.periode_id = p.id where k.id = d.kelas_id;
  if not pr.aktif then raise exception 'Logbook periode % sudah ditutup (hanya bisa dilihat).', pr.nama; end if;

  begin v_tgl := (p ->> 'tanggal')::date; exception when others then v_tgl := null; end;
  if v_tgl is null then raise exception 'Tanggal wajib diisi.'; end if;
  if v_id is null then
    if v_tgl < v_hari then
      raise exception 'Logbook tidak bisa dibuat untuk tanggal yang sudah lewat (%). Isi logbook di hari pertemuan (hari ini) atau untuk jadwal ke depan.',
        to_char(v_tgl, 'DD-MM-YYYY') using hint = 'backdate';
    end if;
  else
    if l.tanggal < v_hari then
      raise exception 'Logbook tanggal % sudah lewat dan tidak bisa diubah lagi.', to_char(l.tanggal, 'DD-MM-YYYY') using hint = 'backdate';
    end if;
    if v_tgl <> l.tanggal and v_tgl < v_hari then
      raise exception 'Tanggal logbook tidak bisa dipindah ke tanggal yang sudah lewat.' using hint = 'backdate';
    end if;
  end if;
  if v_tgl > v_hari + 180 then raise exception 'Tanggal terlalu jauh ke depan.'; end if;
  begin
    v_jm := nullif(p ->> 'jam_mulai', '')::time; v_js := nullif(p ->> 'jam_selesai', '')::time;
  exception when others then raise exception 'Format jam tidak valid (HH:MM).';
  end;
  if v_jm is null or v_js is null or v_js <= v_jm then raise exception 'Jam mulai & selesai wajib diisi, jam selesai setelah jam mulai.'; end if;
  if private.sa_teks(p ->> 'materi', 3000) is null then raise exception 'Materi/aktivitas wajib diisi.'; end if;
  v_link := private.sa_url(p ->> 'link_dokumentasi', 'Link dokumentasi');
  if v_link is null or v_link !~* '^https://(drive|docs)\.google\.com/' then
    raise exception 'Link dokumentasi wajib berupa tautan Google Drive (https://drive.google.com/…).';
  end if;
  begin
    if v_id is null then
      insert into sistemasisten.logbook (pendaftaran_id, tanggal, minggu_ke, jam_mulai, jam_selesai, materi, jenis, jumlah_hadir, link_dokumentasi)
      values (d.id, v_tgl, coalesce(nullif(p ->> 'minggu_ke', '')::smallint, ceil(extract(day from v_tgl) / 7.0)::smallint), v_jm, v_js, private.sa_teks(p ->> 'materi', 3000),
              coalesce(nullif(p ->> 'jenis', ''), 'Praktikum'), nullif(p ->> 'jumlah_hadir', '')::smallint, v_link)
      returning id into v_id;
    else
      update sistemasisten.logbook set tanggal = v_tgl, minggu_ke = nullif(p ->> 'minggu_ke', '')::smallint, jam_mulai = v_jm, jam_selesai = v_js,
        materi = private.sa_teks(p ->> 'materi', 3000), jenis = coalesce(nullif(p ->> 'jenis', ''), jenis),
        jumlah_hadir = nullif(p ->> 'jumlah_hadir', '')::smallint, link_dokumentasi = v_link
      where id = v_id;
    end if;
  exception when check_violation then raise exception 'Isian logbook tidak valid (minggu ke 1–6, jenis Praktikum/Tutor, jumlah hadir 0–1000).';
  end;
  return v_id;
end $$;

create or replace function sistemasisten.hapus_logbook(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); v_owner uuid; v_aktif boolean; v_tgl date;
begin
  select d.orang_id, p.aktif, l.tanggal into v_owner, v_aktif, v_tgl
  from sistemasisten.logbook l join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id
  join sistemasisten.kelas k on k.id = d.kelas_id join sistemasisten.periode p on p.id = k.periode_id where l.id = p_id;
  if v_owner is null then raise exception 'Logbook tidak ditemukan.'; end if;
  if private.sa_admin() then
    delete from sistemasisten.logbook where id = p_id;
    return;
  end if;
  if v_owner <> v_me or not v_aktif then
    raise exception 'Hanya asisten yang bersangkutan (periode aktif) atau admin yang dapat menghapus logbook.' using errcode = '42501';
  end if;
  if v_tgl < private.sa_hari_ini() then
    raise exception 'Logbook tanggal % sudah lewat dan tidak bisa dihapus.', to_char(v_tgl, 'DD-MM-YYYY');
  end if;
  delete from sistemasisten.logbook where id = p_id;
end $$;

-- Asisten (mahasiswa): kelas yang diterima + logbook. p_periode null = aktif.
create or replace function sistemasisten.asisten_saya(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); v_p uuid := coalesce(p_periode, private.sa_periode_aktif());
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'pendaftaran_id', d.id, 'kelas_id', k.id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan,
      'sks', mk.sks, 'hari', k.hari, 'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'),
      'periode', pr.nama, 'periode_aktif', pr.aktif,
      'dosen', coalesce((select jsonb_agg(jsonb_build_object('kode', dd.kode_dosen, 'nama', coalesce(dd.nama_gelar, o.nama)) order by kd.urutan)
                         from sistemasisten.kelas_dosen kd join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id
                         where kd.kelas_id = k.id), '[]'),
      'logbook', coalesce((select jsonb_agg(private.sa_log_json(l) order by l.tanggal, l.jam_mulai) from sistemasisten.logbook l where l.pendaftaran_id = d.id), '[]'))
      order by k.nama_mk, k.kelas)
    from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
    join sistemasisten.periode pr on pr.id = k.periode_id left join sistemasisten.mata_kuliah mk on mk.kode = k.kode_mk
    where d.orang_id = v_me and d.status = 'diterima' and k.periode_id = v_p), '[]');
end $$;

-- Dosen/admin: kelas yang diampu + asisten diterima + ringkasan logbook + reviu.
create or replace function sistemasisten.monitor(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  v_p   uuid := coalesce(p_periode, private.sa_periode_aktif());
  v_adm boolean := private.sa_admin();
begin
  if not (v_adm or private.sa_dosen()) then raise exception 'Menu monitor hanya untuk dosen dan admin.' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', k.id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'kebutuhan', k.kebutuhan, 'hari', k.hari,
      'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'), 'kuota_asisten', k.kuota_asisten,
      'pengampu', exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me),
      'dosen', coalesce((select jsonb_agg(jsonb_build_object('kode', dd.kode_dosen, 'nama', coalesce(dd.nama_gelar, o.nama)) order by kd.urutan)
                         from sistemasisten.kelas_dosen kd join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id
                         where kd.kelas_id = k.id), '[]'),
      'asisten', coalesce((
        select jsonb_agg(jsonb_build_object(
          'pendaftaran_id', d.id, 'nama', o.nama, 'email', o.email, 'nim', m.nim, 'no_hp', d.no_hp,
          'jumlah_log', (select count(*) from sistemasisten.logbook l where l.pendaftaran_id = d.id),
          'log_terakhir', (select max(l.tanggal) from sistemasisten.logbook l where l.pendaftaran_id = d.id),
          'log_tanpa_catatan', (select count(*) from sistemasisten.logbook l where l.pendaftaran_id = d.id and l.catatan_dosen is null),
          'reviu', (select jsonb_build_object('isi', r.isi, 'penilaian', r.penilaian, 'updated_at', r.updated_at,
                                              'oleh', (select x.nama from core.orang x where x.id = r.dibuat_oleh))
                    from sistemasisten.reviu r where r.pendaftaran_id = d.id))
          order by o.nama)
        from sistemasisten.pendaftaran d join core.orang o on o.id = d.orang_id left join core.mahasiswa m on m.orang_id = o.id
        where d.kelas_id = k.id and d.status = 'diterima'), '[]'))
      order by k.nama_mk, k.kelas)
    from sistemasisten.kelas k
    where k.periode_id = v_p
      and (v_adm or exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me))), '[]');
end $$;

-- Logbook satu asisten di satu kelas: pemilik, pengampu, atau admin.
create or replace function sistemasisten.logbook_asisten(p_pendaftaran uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); d sistemasisten.pendaftaran;
begin
  select * into d from sistemasisten.pendaftaran where id = p_pendaftaran;
  if not found then raise exception 'Data asisten tidak ditemukan.'; end if;
  if not (d.orang_id = v_me or private.sa_admin() or private.sa_pengampu(d.kelas_id)) then
    raise exception 'Anda tidak berhak melihat logbook ini.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'asisten', (select jsonb_build_object('nama', o.nama, 'nim', m.nim, 'email', o.email) from core.orang o
                left join core.mahasiswa m on m.orang_id = o.id where o.id = d.orang_id),
    'kelas', (select jsonb_build_object('kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'kelas', k.kelas, 'periode', p.nama, 'periode_aktif', p.aktif)
              from sistemasisten.kelas k join sistemasisten.periode p on p.id = k.periode_id where k.id = d.kelas_id),
    'bisa_catat', private.sa_admin() or private.sa_pengampu(d.kelas_id),
    'logbook', coalesce((select jsonb_agg(private.sa_log_json(l) order by l.tanggal, l.jam_mulai) from sistemasisten.logbook l where l.pendaftaran_id = d.id), '[]'));
end $$;

create or replace function sistemasisten.catatan_logbook(p_id uuid, p_catatan text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_kelas uuid; v_me uuid;
begin
  select d.kelas_id into v_kelas from sistemasisten.logbook l join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id where l.id = p_id;
  if v_kelas is null then raise exception 'Logbook tidak ditemukan.'; end if;
  v_me := private.sa_cek_kelola_kelas(v_kelas, 'memberi catatan logbook');
  update sistemasisten.logbook set catatan_dosen = private.sa_teks(p_catatan, 1000),
    catatan_oleh = case when private.sa_teks(p_catatan, 1000) is null then null else v_me end,
    catatan_at = case when private.sa_teks(p_catatan, 1000) is null then null else now() end
  where id = p_id;
end $$;

-- Reviu akhir semester (pengampu/admin). p_isi kosong = hapus reviu.
create or replace function sistemasisten.simpan_reviu(p_pendaftaran uuid, p_isi text, p_penilaian text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare d sistemasisten.pendaftaran; v_me uuid;
begin
  select * into d from sistemasisten.pendaftaran where id = p_pendaftaran;
  if not found then raise exception 'Data asisten tidak ditemukan.'; end if;
  v_me := private.sa_cek_kelola_kelas(d.kelas_id, 'memberi reviu');
  if d.status <> 'diterima' then raise exception 'Reviu hanya untuk asisten yang diterima.'; end if;
  if private.sa_teks(p_isi, 2000) is null then
    delete from sistemasisten.reviu where pendaftaran_id = p_pendaftaran;
    return;
  end if;
  if p_penilaian is not null and p_penilaian not in ('Sangat baik','Baik','Cukup','Kurang') then raise exception 'Penilaian tidak dikenal.'; end if;
  insert into sistemasisten.reviu (pendaftaran_id, isi, penilaian, dibuat_oleh)
  values (p_pendaftaran, private.sa_teks(p_isi, 2000), nullif(p_penilaian, ''), v_me)
  on conflict (pendaftaran_id) do update set isi = excluded.isi, penilaian = excluded.penilaian, dibuat_oleh = excluded.dibuat_oleh;
end $$;

-- =====================================================================
-- RPC — admin: periode, pengaturan, ringkasan
-- =====================================================================
-- p = {aksi: 'buat' | 'aktifkan' | 'buka' | 'tutup', nama?, id?}
create or replace function sistemasisten.atur_periode(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_admin('mengatur periode');
  v_id  uuid := nullif(p ->> 'id', '')::uuid;
  v_n   int := 0;
  v_nm  text := private.sa_teks(p ->> 'nama', 20);
begin
  if p ->> 'aksi' = 'buat' then
    if v_nm is null or v_nm !~ '^(Gasal|Genap) [0-9]{2}/[0-9]{2}$' then raise exception 'Nama periode harus seperti "Gasal 27/28" atau "Genap 26/27".'; end if;
    insert into sistemasisten.periode (nama, diubah_oleh) values (v_nm, v_me) on conflict (nama) do nothing returning id into v_id;
    if v_id is null then raise exception 'Periode % sudah ada.', v_nm; end if;
    return jsonb_build_object('id', v_id);
  end if;
  if v_id is null then v_id := private.sa_periode_aktif(); end if;
  if v_id is null then raise exception 'Periode tidak ditemukan.'; end if;
  if p ->> 'aksi' = 'aktifkan' then
    update sistemasisten.periode set aktif = false, pendaftaran = 'tutup', ditutup_at = coalesce(ditutup_at, now()), diubah_oleh = v_me
    where aktif and id <> v_id;
    update sistemasisten.periode set aktif = true, diubah_oleh = v_me where id = v_id;
  elsif p ->> 'aksi' = 'buka' then
    update sistemasisten.periode set pendaftaran = 'buka', dibuka_at = now(), diubah_oleh = v_me where id = v_id and aktif;
    if not found then raise exception 'Hanya periode aktif yang bisa dibuka pendaftarannya.'; end if;
  elsif p ->> 'aksi' = 'tutup' then
    update sistemasisten.periode set pendaftaran = 'tutup', ditutup_at = now(), diubah_oleh = v_me where id = v_id;
    v_n := private.sa_tolak_otomatis(v_id);
  else
    raise exception 'Aksi periode tidak dikenal.';
  end if;
  return jsonb_build_object('id', v_id, 'ditolak_otomatis', v_n);
end $$;

create or replace function sistemasisten.simpan_pengaturan(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v sistemasisten.pengaturan; v_me uuid := private.sa_cek_admin('mengubah pengaturan');
begin
  begin
    update sistemasisten.pengaturan set
      maks_mk = coalesce(nullif(p ->> 'maks_mk', '')::smallint, maks_mk),
      grup_wa_url = case when p ? 'grup_wa_url' then private.sa_url(p ->> 'grup_wa_url', 'Tautan grup WhatsApp') else grup_wa_url end,
      ketentuan_url = case when p ? 'ketentuan_url' then private.sa_url(p ->> 'ketentuan_url', 'Tautan ketentuan asisten') else ketentuan_url end,
      target_media_bulan = coalesce(nullif(p ->> 'target_media_bulan', '')::smallint, target_media_bulan),
      target_media_tahun = coalesce(nullif(p ->> 'target_media_tahun', '')::smallint, target_media_tahun),
      diubah_oleh = v_me, updated_at = now()
    where id returning * into v;
  exception when check_violation then
    raise exception 'Pengaturan tidak valid (maks. MK 1–5, tautan https://).';
  end;
  return to_jsonb(v);
end $$;

-- Ringkasan beranda (semua pengguna; angka per peran dihitung di sini).
create or replace function sistemasisten.ringkasan(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  v_p   uuid := coalesce(p_periode, private.sa_periode_aktif());
  v_adm boolean := private.sa_admin();
  v_hr  date := private.sa_hari_ini();
begin
  return jsonb_build_object(
    'kelas', (select count(*) from sistemasisten.kelas k where k.periode_id = v_p),
    'kelas_dibuka', (select count(*) from sistemasisten.kelas k where k.periode_id = v_p and k.status = 'dibuka'),
    'mk', (select count(distinct k.kode_mk) from sistemasisten.kelas k where k.periode_id = v_p),
    'kuota', (select coalesce(sum(k.kuota_asisten), 0) from sistemasisten.kelas k where k.periode_id = v_p),
    'pendaftar', case when v_adm then (select count(distinct d.orang_id) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = v_p) end,
    'diterima', (select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = v_p and d.status = 'diterima'),
    'menunggu', case when v_adm then (select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = v_p and d.status = 'menunggu') end,
    'logbook_minggu_ini', case when v_adm then (select count(*) from sistemasisten.logbook l join sistemasisten.pendaftaran d on d.id = l.pendaftaran_id
                                join sistemasisten.kelas k on k.id = d.kelas_id where k.periode_id = v_p and l.tanggal > v_hr - 7 and l.tanggal <= v_hr) end,
    'saya', case when private.sa_dosen() then jsonb_build_object(
        'kelas', (select count(*) from sistemasisten.kelas k join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id where k.periode_id = v_p and kd.orang_id = v_me),
        'menunggu', (select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
                     join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id where k.periode_id = v_p and kd.orang_id = v_me and d.status = 'menunggu'),
        'asisten', (select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
                    join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id where k.periode_id = v_p and kd.orang_id = v_me and d.status = 'diterima'),
        'tanpa_reviu', (select count(*) from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id
                    join sistemasisten.kelas_dosen kd on kd.kelas_id = k.id where k.periode_id = v_p and kd.orang_id = v_me and d.status = 'diterima'
                      and not exists (select 1 from sistemasisten.reviu r where r.pendaftaran_id = d.id))) end,
    'per_mk', case when v_adm then coalesce((select jsonb_agg(y.x order by y.x ->> 'nama_mk') from (
        select jsonb_build_object('kode_mk', k.kode_mk, 'nama_mk', min(k.nama_mk), 'kelas', count(*), 'kuota', sum(k.kuota_asisten),
               'diterima', sum(c.dt), 'menunggu', sum(c.mn), 'ditolak', sum(c.dl)) x
        from sistemasisten.kelas k
        cross join lateral (select count(*) filter (where d.status = 'diterima') dt, count(*) filter (where d.status = 'menunggu') mn,
                                   count(*) filter (where d.status = 'ditolak') dl
                            from sistemasisten.pendaftaran d where d.kelas_id = k.id) c
        where k.periode_id = v_p group by k.kode_mk) y), '[]') end);
end $$;

-- =====================================================================
-- RPC — THL
-- =====================================================================
create or replace function private.sa_pekerjaan_json(pk sistemasisten.thl_pekerjaan, p_nip boolean)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', pk.id, 'tahun', pk.tahun, 'nama', pk.nama, 'kebutuhan', pk.kebutuhan, 'media', pk.media, 'aktif', pk.aktif,
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama), 'urutan', pd.urutan,
                                     'nip', case when p_nip and pd.urutan = 1 then d.nip end) order by pd.urutan)
                       from sistemasisten.thl_pekerjaan_dosen pd join core.orang o on o.id = pd.orang_id left join core.dosen d on d.orang_id = o.id
                       where pd.pekerjaan_id = pk.id), '[]'))
$$;

-- THL: pekerjaan saya + logbook satu tahun.
create or replace function sistemasisten.thl_saya(p_tahun int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); v_th int := coalesce(p_tahun, extract(year from private.sa_hari_ini())::int);
begin
  return jsonb_build_object(
    'profil', (select jsonb_build_object('nama', o.nama, 'nama_panggilan', tp.nama_panggilan, 'no_hp', tp.no_hp)
               from core.orang o left join sistemasisten.thl_profil tp on tp.orang_id = o.id where o.id = v_me),
    'pekerjaan', coalesce((select jsonb_agg(private.sa_pekerjaan_json(pk, true) || jsonb_build_object('anggota_saya',
                                    exists (select 1 from sistemasisten.thl_anggota a where a.pekerjaan_id = pk.id and a.orang_id = v_me))
                                  order by pk.tahun desc, pk.nama)
                           from sistemasisten.thl_pekerjaan pk
                           where (exists (select 1 from sistemasisten.thl_anggota a where a.pekerjaan_id = pk.id and a.orang_id = v_me) and (pk.aktif or pk.tahun = v_th))
                              or exists (select 1 from sistemasisten.thl_logbook l where l.pekerjaan_id = pk.id and l.orang_id = v_me
                                         and extract(year from l.tanggal) = v_th)), '[]'),
    'logbook', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'pekerjaan_id', l.pekerjaan_id, 'tanggal', l.tanggal,
                                  'jam_masuk', to_char(l.jam_masuk, 'HH24:MI'), 'jam_pulang', to_char(l.jam_pulang, 'HH24:MI'),
                                  'jumlah_jam', l.jumlah_jam, 'aktivitas', l.aktivitas) order by l.tanggal, l.jam_masuk)
                         from sistemasisten.thl_logbook l where l.orang_id = v_me and extract(year from l.tanggal) = v_th), '[]'));
end $$;

-- p = {pekerjaan_id, tanggal, jam_masuk, jam_pulang, aktivitas}
create or replace function sistemasisten.simpan_logbook_thl(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  v_id  uuid := p_id;
  v_pk  uuid := nullif(p ->> 'pekerjaan_id', '')::uuid;
  v_tgl date; v_jm time; v_jp time;
  v_own uuid;
begin
  if v_id is not null then
    select orang_id into v_own from sistemasisten.thl_logbook where id = v_id for update;
    if v_own is null or v_own <> v_me then raise exception 'Logbook tidak ditemukan.'; end if;
  end if;
  if not exists (select 1 from sistemasisten.thl_anggota a join sistemasisten.thl_pekerjaan pk on pk.id = a.pekerjaan_id
                 where a.orang_id = v_me and a.pekerjaan_id = v_pk) then
    raise exception 'Anda tidak terdaftar pada pekerjaan THL ini.' using errcode = '42501';
  end if;
  begin
    v_tgl := (p ->> 'tanggal')::date; v_jm := (p ->> 'jam_masuk')::time; v_jp := (p ->> 'jam_pulang')::time;
  exception when others then raise exception 'Tanggal/jam tidak valid.';
  end;
  if v_tgl is null or v_jm is null or v_jp is null then raise exception 'Tanggal, jam masuk, dan jam pulang wajib diisi.'; end if;
  if v_jp <= v_jm then raise exception 'Jam pulang harus lebih besar dari jam masuk.'; end if;
  if v_tgl > private.sa_hari_ini() + 1 then raise exception 'Logbook THL tidak bisa diisi untuk tanggal yang belum terjadi.'; end if;
  if private.sa_teks(p ->> 'aktivitas', 3000) is null then raise exception 'Aktivitas wajib diisi.'; end if;
  if v_id is null then
    insert into sistemasisten.thl_logbook (orang_id, pekerjaan_id, tanggal, jam_masuk, jam_pulang, aktivitas)
    values (v_me, v_pk, v_tgl, v_jm, v_jp, private.sa_teks(p ->> 'aktivitas', 3000)) returning id into v_id;
  else
    update sistemasisten.thl_logbook set pekerjaan_id = v_pk, tanggal = v_tgl, jam_masuk = v_jm, jam_pulang = v_jp,
      aktivitas = private.sa_teks(p ->> 'aktivitas', 3000) where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function sistemasisten.hapus_logbook_thl(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh();
begin
  delete from sistemasisten.thl_logbook where id = p_id and (orang_id = v_me or private.sa_admin());
  if not found then raise exception 'Logbook tidak ditemukan.'; end if;
end $$;

create or replace function sistemasisten.simpan_profil_thl(p_nama_panggilan text, p_no_hp text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh();
begin
  if not private.sa_thl() then raise exception 'Profil THL hanya untuk THL.' using errcode = '42501'; end if;
  insert into sistemasisten.thl_profil (orang_id, nama_panggilan, no_hp)
  values (v_me, private.sa_teks(p_nama_panggilan, 40), private.sa_hp(p_no_hp))
  on conflict (orang_id) do update set nama_panggilan = excluded.nama_panggilan, no_hp = excluded.no_hp;
end $$;

-- Pemantau THL: semua THL + pekerjaan + logbook satu bulan ('YYYY-MM') + rekap per bulan dalam tahun itu.
create or replace function sistemasisten.thl_monitor(p_bulan text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_b  text := coalesce(nullif(p_bulan, ''), to_char(private.sa_hari_ini(), 'YYYY-MM'));
  v_dr date; v_sp date;
begin
  perform private.sa_cek_boleh();
  if not private.sa_pemantau_thl() then raise exception 'Monitor THL hanya untuk pemantau THL dan admin.' using errcode = '42501'; end if;
  if v_b !~ '^\d{4}-\d{2}$' then raise exception 'Bulan tidak valid.'; end if;
  v_dr := (v_b || '-01')::date; v_sp := (v_dr + interval '1 month')::date;
  return jsonb_build_object('bulan', v_b,
    'pekerjaan', coalesce((select jsonb_agg(private.sa_pekerjaan_json(pk, false) || jsonb_build_object(
                             'anggota', coalesce((select jsonb_agg(a.orang_id) from sistemasisten.thl_anggota a where a.pekerjaan_id = pk.id), '[]'))
                           order by pk.tahun desc, pk.nama) from sistemasisten.thl_pekerjaan pk), '[]'),
    'thl', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'nama', o.nama, 'email', o.email, 'nama_panggilan', tp.nama_panggilan,
                           'no_hp', tp.no_hp, 'aktif', o.aktif,
                           'pekerjaan', coalesce((select jsonb_agg(a.pekerjaan_id) from sistemasisten.thl_anggota a where a.orang_id = o.id), '[]'),
                           'rekap', coalesce((select jsonb_object_agg(x.bln, jsonb_build_object('hari', x.hari, 'jam', x.jam)) from (
                                select to_char(l.tanggal, 'YYYY-MM') bln, count(distinct l.tanggal) hari, sum(l.jumlah_jam) jam
                                from sistemasisten.thl_logbook l where l.orang_id = o.id and extract(year from l.tanggal) = extract(year from v_dr)
                                group by 1) x), '{}'))
                         order by o.nama)
                     from core.orang o left join sistemasisten.thl_profil tp on tp.orang_id = o.id
                     where exists (select 1 from sistemasisten.thl_anggota a where a.orang_id = o.id)
                        or exists (select 1 from sistemasisten.thl_logbook l where l.orang_id = o.id and l.tanggal >= v_dr and l.tanggal < v_sp)), '[]'),
    'logbook', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'orang_id', l.orang_id, 'pekerjaan_id', l.pekerjaan_id, 'tanggal', l.tanggal,
                               'jam_masuk', to_char(l.jam_masuk, 'HH24:MI'), 'jam_pulang', to_char(l.jam_pulang, 'HH24:MI'),
                               'jumlah_jam', l.jumlah_jam, 'aktivitas', l.aktivitas) order by l.tanggal, l.jam_masuk)
                         from sistemasisten.thl_logbook l where l.tanggal >= v_dr and l.tanggal < v_sp), '[]'));
end $$;

-- Kelola pekerjaan THL (pemantau/admin). p = {tahun, nama, kebutuhan, media, aktif, dosen:[orang_id…]}
create or replace function sistemasisten.simpan_pekerjaan(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid := p_id; v_dosen uuid[]; i int;
begin
  perform private.sa_cek_boleh();
  if not private.sa_pemantau_thl() then raise exception 'Hanya pemantau THL atau admin.' using errcode = '42501'; end if;
  if private.sa_teks(p ->> 'nama', 160) is null then raise exception 'Nama pekerjaan wajib diisi.'; end if;
  select coalesce(array_agg(x::uuid order by n), '{}') into v_dosen
  from jsonb_array_elements_text(coalesce(p -> 'dosen', '[]')) with ordinality as t(x, n) where nullif(x, '') is not null;
  if cardinality(v_dosen) > 5 then raise exception 'Maksimal 5 dosen PIC.'; end if;
  begin
    if v_id is null then
      insert into sistemasisten.thl_pekerjaan (tahun, nama, kebutuhan, media, aktif)
      values (coalesce(nullif(p ->> 'tahun', '')::smallint, extract(year from private.sa_hari_ini())::smallint), private.sa_teks(p ->> 'nama', 160),
              nullif(p ->> 'kebutuhan', '')::smallint, coalesce((p ->> 'media')::boolean, false), coalesce((p ->> 'aktif')::boolean, true))
      returning id into v_id;
    else
      update sistemasisten.thl_pekerjaan set tahun = coalesce(nullif(p ->> 'tahun', '')::smallint, tahun), nama = private.sa_teks(p ->> 'nama', 160),
        kebutuhan = nullif(p ->> 'kebutuhan', '')::smallint, media = coalesce((p ->> 'media')::boolean, media),
        aktif = coalesce((p ->> 'aktif')::boolean, aktif)
      where id = v_id;
      if not found then raise exception 'Pekerjaan tidak ditemukan.'; end if;
    end if;
  exception
    when unique_violation then raise exception 'Pekerjaan "%" tahun ini sudah ada.', p ->> 'nama';
    when check_violation then raise exception 'Isian pekerjaan tidak valid.';
  end;
  delete from sistemasisten.thl_pekerjaan_dosen where pekerjaan_id = v_id;
  for i in 1 .. coalesce(cardinality(v_dosen), 0) loop
    insert into sistemasisten.thl_pekerjaan_dosen (pekerjaan_id, orang_id, urutan) values (v_id, v_dosen[i], i);
  end loop;
  return v_id;
end $$;

create or replace function sistemasisten.hapus_pekerjaan(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sa_cek_boleh();
  if not private.sa_pemantau_thl() then raise exception 'Hanya pemantau THL atau admin.' using errcode = '42501'; end if;
  if exists (select 1 from sistemasisten.thl_logbook where pekerjaan_id = p_id) then
    raise exception 'Pekerjaan ini sudah memiliki logbook. Nonaktifkan saja (centang "aktif" dimatikan).';
  end if;
  delete from sistemasisten.thl_pekerjaan where id = p_id;
end $$;

-- Tambah/keluarkan anggota THL. Email belum terdaftar → dibuat orang + THL (bisa masuk lewat portal).
create or replace function sistemasisten.atur_anggota_thl(p_pekerjaan uuid, p_email text, p_tambah boolean, p_nama text default null,
                                                         p_panggilan text default null, p_no_hp text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_email text := lower(btrim(coalesce(p_email, ''))); v_id uuid;
begin
  perform private.sa_cek_boleh();
  if not private.sa_pemantau_thl() then raise exception 'Hanya pemantau THL atau admin.' using errcode = '42501'; end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Email tidak valid.'; end if;
  select id into v_id from core.orang where email = v_email;
  if not p_tambah then
    delete from sistemasisten.thl_anggota where pekerjaan_id = p_pekerjaan and orang_id = v_id;
    return;
  end if;
  if v_id is null then
    if private.sa_teks(p_nama, 120) is null then raise exception 'Email belum terdaftar di MyDTGD: isi nama lengkap untuk mendaftarkannya sebagai THL.'; end if;
    insert into core.orang (email, nama, catatan) values (v_email, private.sa_teks(p_nama, 120), 'Ditambahkan sebagai THL lewat Sistem Asisten')
    returning id into v_id;
  end if;
  if not exists (select 1 from core.dosen where orang_id = v_id) and not exists (select 1 from core.tendik where orang_id = v_id)
     and not exists (select 1 from core.mahasiswa where orang_id = v_id and status in ('Aktif','')) then
    insert into core.thl (orang_id, unit, status) values (v_id, 'Sistem Asisten (THL)', 'Aktif') on conflict (orang_id) do update set status = 'Aktif';
  end if;
  insert into sistemasisten.thl_anggota (pekerjaan_id, orang_id) values (p_pekerjaan, v_id) on conflict do nothing;
  if private.sa_teks(p_panggilan, 40) is not null or nullif(btrim(coalesce(p_no_hp, '')), '') is not null then
    insert into sistemasisten.thl_profil (orang_id, nama_panggilan, no_hp) values (v_id, private.sa_teks(p_panggilan, 40), private.sa_hp(p_no_hp))
    on conflict (orang_id) do update set nama_panggilan = coalesce(excluded.nama_panggilan, sistemasisten.thl_profil.nama_panggilan),
                                         no_hp = coalesce(excluded.no_hp, sistemasisten.thl_profil.no_hp);
  end if;
end $$;

-- =====================================================================
-- RPC — tracker media (tim media THL + pemantau + admin)
-- =====================================================================
create or replace function private.sa_media_json(m sistemasisten.media_pesanan)
returns jsonb language sql stable security definer set search_path = '' as $$
  select to_jsonb(m) - 'desainer' - 'copywriter' || jsonb_build_object(
    'desainer', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'nama', coalesce(tp.nama_panggilan, split_part(o.nama, ' ', 1))))
                          from unnest(m.desainer) with ordinality u(x, n) join core.orang o on o.id = u.x
                          left join sistemasisten.thl_profil tp on tp.orang_id = o.id), '[]'),
    'copywriter', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'nama', coalesce(tp.nama_panggilan, split_part(o.nama, ' ', 1))))
                            from unnest(m.copywriter) with ordinality u(x, n) join core.orang o on o.id = u.x
                            left join sistemasisten.thl_profil tp on tp.orang_id = o.id), '[]'),
    'pencatat', (select o.nama from core.orang o where o.id = m.dicatat_oleh))
$$;

create or replace function sistemasisten.media_data(p_tahun int default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_th int := coalesce(p_tahun, extract(year from private.sa_hari_ini())::int);
begin
  perform private.sa_cek_boleh();
  if not private.sa_media() then raise exception 'Tracker Media hanya untuk tim media, pemantau THL, dan admin.' using errcode = '42501'; end if;
  return jsonb_build_object('tahun', v_th,
    'pesanan', coalesce((select jsonb_agg(private.sa_media_json(m) order by m.tanggal desc, m.kode desc)
                         from sistemasisten.media_pesanan m where extract(year from m.tanggal) = v_th), '[]'),
    'tim', coalesce((select jsonb_agg(distinct jsonb_build_object('id', o.id, 'nama', o.nama, 'panggilan', coalesce(tp.nama_panggilan, split_part(o.nama, ' ', 1))))
                     from sistemasisten.thl_anggota a join sistemasisten.thl_pekerjaan pk on pk.id = a.pekerjaan_id and pk.media
                     join core.orang o on o.id = a.orang_id left join sistemasisten.thl_profil tp on tp.orang_id = o.id), '[]'),
    'tahun_ada', coalesce((select jsonb_agg(distinct extract(year from m.tanggal)::int) from sistemasisten.media_pesanan m), '[]'));
end $$;

-- Buat/ubah pesanan (data pesanan saja). p = {tanggal, pemberi, jenis_konten, judul, detail, link_dokumentasi, medsos[]}
create or replace function sistemasisten.media_simpan(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.sa_cek_boleh();
  v_id uuid := p_id;
  m    sistemasisten.media_pesanan;
  v_ms text[];
begin
  if not private.sa_media() then raise exception 'Tracker Media hanya untuk tim media, pemantau THL, dan admin.' using errcode = '42501'; end if;
  if private.sa_teks(p ->> 'judul', 300) is null or private.sa_teks(p ->> 'jenis_konten', 60) is null or private.sa_teks(p ->> 'pemberi', 60) is null then
    raise exception 'Pemberi tugas, jenis konten, dan judul wajib diisi.';
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_ms from jsonb_array_elements_text(coalesce(p -> 'medsos', '[]')) x
  where x in ('IG','YT','FB','Tiktok','Website','Cetak','E-Mail');
  if v_id is null then
    insert into sistemasisten.media_pesanan (kode, tanggal, pemberi, jenis_konten, judul, detail, link_dokumentasi, medsos, dicatat_oleh)
    values ('MED-' || to_char(now() at time zone 'Asia/Jakarta', 'YYMMDD-HH24MISS') || '-' || substr(md5(random()::text), 1, 4),
            coalesce(nullif(p ->> 'tanggal', '')::date, private.sa_hari_ini()), upper(private.sa_teks(p ->> 'pemberi', 60)),
            private.sa_teks(p ->> 'jenis_konten', 60), private.sa_teks(p ->> 'judul', 300), private.sa_teks(p ->> 'detail', 5000),
            private.sa_url(p ->> 'link_dokumentasi', 'Link dokumentasi'), v_ms, v_me)
    returning id into v_id;
  else
    select * into m from sistemasisten.media_pesanan where id = v_id for update;
    if not found then raise exception 'Pesanan tidak ditemukan.'; end if;
    if m.status = 'terbit' and not private.sa_pemantau_thl() then raise exception 'Konten yang sudah terbit tidak bisa diubah.'; end if;
    update sistemasisten.media_pesanan set tanggal = coalesce(nullif(p ->> 'tanggal', '')::date, tanggal), pemberi = upper(private.sa_teks(p ->> 'pemberi', 60)),
      jenis_konten = private.sa_teks(p ->> 'jenis_konten', 60), judul = private.sa_teks(p ->> 'judul', 300), detail = private.sa_teks(p ->> 'detail', 5000),
      link_dokumentasi = private.sa_url(p ->> 'link_dokumentasi', 'Link dokumentasi'),
      medsos = case when p ? 'medsos' then v_ms else medsos end
    where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function sistemasisten.media_hapus(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sa_cek_boleh(); m sistemasisten.media_pesanan;
begin
  select * into m from sistemasisten.media_pesanan where id = p_id for update;
  if not found then raise exception 'Pesanan tidak ditemukan.'; end if;
  if not (private.sa_pemantau_thl() or (m.dicatat_oleh = v_me and m.status = 'request')) then
    raise exception 'Hanya pencatat (selama masih Request) atau pemantau/admin yang dapat menghapus pesanan.' using errcode = '42501';
  end if;
  delete from sistemasisten.media_pesanan where id = p_id;
end $$;

-- Alur kerja. p_aksi:
--   ambil_desain              request/desain/revisi_desain/revisi → desain (saya jadi desainer; status request → desain)
--   kirim_desain {link_desain, medsos[], reviewer}   desain → tunggu_copy · revisi_desain → qc · revisi → copywrite
--   ambil_copy                tunggu_copy/copywrite/revisi_caption → copywrite (saya jadi copywriter)
--   kirim_caption {caption}   copywrite/revisi_caption → qc
--   qc {hasil: lulus|revisi_desain|revisi_caption|revisi, catatan}   qc → publikasi | revisi_*
--   terbitkan {link_post[], jadwal_publikasi}   publikasi → terbit
--   ubah_hasil {link_desain?, medsos?, caption?}  perbaiki isian tanpa mengubah status
create or replace function sistemasisten.media_aksi(p_id uuid, p_aksi text, p jsonb default '{}')
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  m     sistemasisten.media_pesanan;
  v_ms  text[];
  v_lk  text[];
  v_st  text;
  v_tim boolean := private.sa_tim_media();
  v_pem boolean := private.sa_pemantau_thl();
begin
  if not private.sa_media() then raise exception 'Tracker Media hanya untuk tim media, pemantau THL, dan admin.' using errcode = '42501'; end if;
  select * into m from sistemasisten.media_pesanan where id = p_id for update;
  if not found then raise exception 'Pesanan tidak ditemukan.'; end if;
  if p ? 'medsos' then
    select coalesce(array_agg(distinct x), '{}') into v_ms from jsonb_array_elements_text(coalesce(p -> 'medsos', '[]')) x
    where x in ('IG','YT','FB','Tiktok','Website','Cetak','E-Mail');
  end if;

  if p_aksi = 'ambil_desain' then
    if not v_tim then raise exception 'Hanya anggota tim media yang dapat mengambil tugas desain.' using errcode = '42501'; end if;
    if m.status not in ('request','desain','revisi_desain','revisi') then raise exception 'Tugas desain tidak sedang dibuka.'; end if;
    update sistemasisten.media_pesanan set desainer = case when v_me = any (desainer) then desainer else desainer || v_me end,
      status = case when status = 'request' then 'desain' else status end where id = p_id returning status into v_st;
  elsif p_aksi = 'kirim_desain' then
    if not (v_me = any (m.desainer) or v_pem) then raise exception 'Hanya desainer pesanan ini yang dapat mengunggah desain.' using errcode = '42501'; end if;
    if m.status not in ('desain','revisi_desain','revisi') then raise exception 'Pesanan tidak sedang di tahap desain.'; end if;
    if private.sa_url(p ->> 'link_desain', 'Link desain') is null then raise exception 'Link desain wajib diisi.'; end if;
    if cardinality(coalesce(v_ms, '{}')) = 0 then raise exception 'Pilih minimal satu platform publikasi.'; end if;
    update sistemasisten.media_pesanan set link_desain = private.sa_url(p ->> 'link_desain', 'Link desain'), medsos = v_ms,
      reviewer = coalesce(upper(private.sa_teks(p ->> 'reviewer', 60)), reviewer, pemberi),
      status = case m.status when 'desain' then 'tunggu_copy' when 'revisi_desain' then 'qc' else 'copywrite' end
    where id = p_id returning status into v_st;
  elsif p_aksi = 'ambil_copy' then
    if not v_tim then raise exception 'Hanya anggota tim media yang dapat mengambil tugas copywriting.' using errcode = '42501'; end if;
    if m.status not in ('tunggu_copy','copywrite','revisi_caption') then raise exception 'Tugas copywriting tidak sedang dibuka.'; end if;
    update sistemasisten.media_pesanan set copywriter = case when v_me = any (copywriter) then copywriter else copywriter || v_me end,
      status = case when status = 'tunggu_copy' then 'copywrite' else status end where id = p_id returning status into v_st;
  elsif p_aksi = 'kirim_caption' then
    if not (v_me = any (m.copywriter) or v_pem) then raise exception 'Hanya copywriter pesanan ini yang dapat mengunggah caption.' using errcode = '42501'; end if;
    if m.status not in ('copywrite','revisi_caption') then raise exception 'Pesanan tidak sedang di tahap copywriting.'; end if;
    if private.sa_teks(p ->> 'caption', 10000) is null then raise exception 'Caption wajib diisi.'; end if;
    update sistemasisten.media_pesanan set caption = private.sa_teks(p ->> 'caption', 10000), status = 'qc' where id = p_id returning status into v_st;
  elsif p_aksi = 'qc' then
    if m.status <> 'qc' then raise exception 'Pesanan tidak sedang menunggu QC.'; end if;
    if coalesce(p ->> 'hasil', '') not in ('lulus','revisi_desain','revisi_caption','revisi') then raise exception 'Hasil QC tidak dikenal.'; end if;
    if p ->> 'hasil' <> 'lulus' and private.sa_teks(p ->> 'catatan', 2000) is null then raise exception 'Catatan wajib diisi bila meminta revisi.'; end if;
    update sistemasisten.media_pesanan set catatan_qc = coalesce(private.sa_teks(p ->> 'catatan', 2000), catatan_qc),
      status = case p ->> 'hasil' when 'lulus' then 'publikasi' else p ->> 'hasil' end where id = p_id returning status into v_st;
  elsif p_aksi = 'terbitkan' then
    if m.status <> 'publikasi' then raise exception 'Pesanan belum lolos QC.'; end if;
    select coalesce(array_agg(private.sa_url(x, 'Link publikasi') order by n), '{}') into v_lk
    from jsonb_array_elements_text(coalesce(p -> 'link_post', '[]')) with ordinality t(x, n) where btrim(x) <> '';
    if cardinality(v_lk) = 0 and not ('E-Mail' = any (m.medsos)) then raise exception 'Isi minimal satu link publikasi.'; end if;
    update sistemasisten.media_pesanan set link_post = v_lk,
      jadwal_publikasi = coalesce(nullif(p ->> 'jadwal_publikasi', '')::date, private.sa_hari_ini()), status = 'terbit'
    where id = p_id returning status into v_st;
  elsif p_aksi = 'ubah_hasil' then
    if m.status = 'terbit' and not v_pem then raise exception 'Konten yang sudah terbit tidak bisa diubah.'; end if;
    if not (v_me = any (m.desainer) or v_me = any (m.copywriter) or v_pem) then
      raise exception 'Hanya desainer/copywriter pesanan ini atau pemantau yang dapat mengubah hasil.' using errcode = '42501';
    end if;
    update sistemasisten.media_pesanan set
      link_desain = case when p ? 'link_desain' and (v_me = any (desainer) or v_pem) then private.sa_url(p ->> 'link_desain', 'Link desain') else link_desain end,
      medsos = case when p ? 'medsos' and (v_me = any (desainer) or v_pem) then v_ms else medsos end,
      caption = case when p ? 'caption' and (v_me = any (copywriter) or v_pem) then private.sa_teks(p ->> 'caption', 10000) else caption end
    where id = p_id returning status into v_st;
  else
    raise exception 'Aksi tidak dikenal.';
  end if;
  return v_st;
end $$;

-- ---------------------------------------------------------------- grant RPC
grant execute on function sistemasisten.saya(), sistemasisten.referensi(), sistemasisten.daftar_kelas(uuid),
  sistemasisten.simpan_kelas(uuid, jsonb, timestamptz), sistemasisten.hapus_kelas(uuid),
  sistemasisten.daftar(uuid, jsonb), sistemasisten.ubah_pendaftaran(uuid, jsonb), sistemasisten.batal_pendaftaran(uuid),
  sistemasisten.pendaftaran_saya(uuid), sistemasisten.pendaftar(uuid), sistemasisten.putuskan(uuid, text, text),
  sistemasisten.hapus_pendaftaran(uuid), sistemasisten.simpan_logbook(uuid, uuid, jsonb), sistemasisten.hapus_logbook(uuid),
  sistemasisten.asisten_saya(uuid), sistemasisten.monitor(uuid), sistemasisten.logbook_asisten(uuid),
  sistemasisten.catatan_logbook(uuid, text), sistemasisten.simpan_reviu(uuid, text, text),
  sistemasisten.atur_periode(jsonb), sistemasisten.simpan_pengaturan(jsonb), sistemasisten.ringkasan(uuid),
  sistemasisten.thl_saya(int), sistemasisten.simpan_logbook_thl(uuid, jsonb), sistemasisten.hapus_logbook_thl(uuid),
  sistemasisten.simpan_profil_thl(text, text), sistemasisten.thl_monitor(text), sistemasisten.simpan_pekerjaan(uuid, jsonb),
  sistemasisten.hapus_pekerjaan(uuid), sistemasisten.atur_anggota_thl(uuid, text, boolean, text, text, text),
  sistemasisten.media_data(int), sistemasisten.media_simpan(uuid, jsonb), sistemasisten.media_hapus(uuid),
  sistemasisten.media_aksi(uuid, text, jsonb)
  to authenticated;
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sa\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on all functions in schema sistemasisten to service_role;

notify pgrst, 'reload schema';
