-- =====================================================================
-- MyDTGD v2.0 — 01 · Schema CORE (orang, peran, akses, audit)
-- Project Supabase: mydtgd-core (akun geodesi@ugm.ac.id), region Singapore
-- Jalankan berurutan di SQL Editor: 01_core → 02_sipintas → 03_rls → 04_seed
-- =====================================================================

create schema if not exists core;      -- data bersama semua sistem
create schema if not exists private;   -- fungsi bantu keamanan (TIDAK diekspos ke API)

-- ---------------------------------------------------------------------
-- Orang: satu baris per manusia. Jenis ditentukan oleh tabel profil
-- (dosen / tendik / mahasiswa / thl / tamu); satu orang bisa >1 jenis.
-- ---------------------------------------------------------------------
create table core.orang (
  id          uuid primary key default gen_random_uuid(),
  email       text unique check (email = lower(btrim(email)) and email like '%@%'),
  nama        text not null check (btrim(nama) <> ''),
  aktif       boolean not null default true,
  catatan     text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table core.orang is 'Satu baris per orang. Email (huruf kecil) dipakai untuk login Google.';

create table core.dosen (
  orang_id        uuid primary key references core.orang(id) on delete cascade,
  kode_dosen      text unique check (kode_dosen ~ '^[A-Z]{3}$'),   -- pengganti DOSEN_MAP / rumus IF bertingkat
  nama_gelar      text,
  nip             text,
  kbk             text,
  lab             text,
  prodi_homebase  text,
  status          text not null default 'Aktif'
);

create table core.tendik (
  orang_id  uuid primary key references core.orang(id) on delete cascade,
  nip       text,
  jabatan   text,
  status    text not null default 'Aktif'
);

create table core.mahasiswa (
  orang_id  uuid primary key references core.orang(id) on delete cascade,
  nim       text not null unique check (nim ~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$'),
  niu       text generated always as (split_part(nim, '/', 2)) stored,
  angkatan  smallint,
  jenjang   text check (jenjang in ('S1','S2','S3')),
  prodi     text,
  status    text not null default 'Aktif'
);
create index on core.mahasiswa (niu);

create table core.thl (
  orang_id         uuid primary key references core.orang(id) on delete cascade,
  no_hp            text,
  unit             text,
  periode_kontrak  text,
  status           text not null default 'Aktif'
);

create table core.tamu (
  orang_id        uuid primary key references core.orang(id) on delete cascade,
  instansi        text,
  keperluan       text,             -- mis. "Penguji eksternal skripsi"
  berlaku_sampai  date
);

-- ---------------------------------------------------------------------
-- Katalog aplikasi + akses (sama dengan tab Aplikasi & Akses di
-- spreadsheet "Autentifikasi MyDTGD")
-- ---------------------------------------------------------------------
create table core.aplikasi (
  id           text primary key check (id ~ '^([a-z0-9_]+|\*)$'),
  nama         text not null,
  url          text,
  akses_dasar  text[] not null default '{}'
               check (akses_dasar <@ array['dosen','tendik','mahasiswa','thl','tamu']),
  aktif        boolean not null default true
);

create table core.akses (
  id              bigint generated always as identity primary key,
  orang_id        uuid not null references core.orang(id) on delete cascade,
  aplikasi_id     text not null references core.aplikasi(id) on update cascade,
  level           text not null check (level in ('pengguna','admin','cabut','superadmin')),
  peran_khusus    text,
  berlaku_sampai  date,
  catatan         text,
  diberikan_oleh  uuid references core.orang(id),
  created_at      timestamptz not null default now(),
  unique (orang_id, aplikasi_id),
  check (level <> 'superadmin' or aplikasi_id = '*')
);
create index on core.akses (aplikasi_id);

-- ---------------------------------------------------------------------
-- Audit: setiap perubahan pada tabel penting (siapa, kapan, lama→baru)
-- ---------------------------------------------------------------------
create table core.audit_log (
  id           bigint generated always as identity primary key,
  waktu        timestamptz not null default now(),
  aktor_email  text,
  aktor_id     uuid,
  skema        text not null,
  tabel        text not null,
  aksi         text not null,
  baris_id     text,
  data_lama    jsonb,
  data_baru    jsonb
);
create index on core.audit_log (skema, tabel, waktu desc);
create index on core.audit_log (baris_id);

-- =====================================================================
-- Fungsi bantu (schema private, SECURITY DEFINER, search_path kosong)
-- =====================================================================

create or replace function private.email_saya()
returns text language sql stable set search_path = '' as $$
  select lower(nullif(auth.jwt() ->> 'email', ''))
$$;

create or replace function private.orang_saya()
returns uuid language sql stable security definer set search_path = '' as $$
  select o.id from core.orang o
  where o.email = private.email_saya() and o.aktif
  limit 1
$$;

-- Jenis aktif milik pengguna yang sedang login (aturan sama dengan GAS Auth)
create or replace function private.jenis_saya()
returns text[] language sql stable security definer set search_path = '' as $$
  with me as (select private.orang_saya() as id)
  select coalesce(array_remove(array[
    (select 'dosen'     from core.dosen d,     me where d.orang_id = me.id and d.status in ('Aktif','')),
    (select 'tendik'    from core.tendik t,    me where t.orang_id = me.id and t.status in ('Aktif','')),
    (select 'mahasiswa' from core.mahasiswa m, me where m.orang_id = me.id and m.status in ('Aktif','')),
    (select 'thl'       from core.thl h,       me where h.orang_id = me.id and h.status in ('Aktif','')),
    (select 'tamu'      from core.tamu g,      me where g.orang_id = me.id
                          and (g.berlaku_sampai is null or g.berlaku_sampai >= current_date))
  ], null), '{}')
$$;

-- Level akses ke satu aplikasi: 'superadmin' | 'admin' | 'pengguna' | null
create or replace function private.level_akses(p_app text)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_id    uuid := private.orang_saya();
  v_lvl   text;
  v_dasar text[];
begin
  if v_id is null then return null; end if;

  if exists (select 1 from core.akses a
             where a.orang_id = v_id and a.aplikasi_id = '*' and a.level = 'superadmin'
               and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date)) then
    return 'superadmin';
  end if;

  select a.level into v_lvl from core.akses a
  where a.orang_id = v_id and a.aplikasi_id = p_app
    and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date);

  if v_lvl = 'cabut' then return null; end if;          -- cabut mengalahkan semua
  if v_lvl in ('admin','pengguna') then return v_lvl; end if;

  select ap.akses_dasar into v_dasar from core.aplikasi ap where ap.id = p_app and ap.aktif;
  if v_dasar && private.jenis_saya() then return 'pengguna'; end if;
  return null;
end $$;

create or replace function private.is_admin(p_app text)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(private.level_akses(p_app) in ('admin','superadmin'), false)
$$;

create or replace function private.is_superadmin()
returns boolean language sql stable set search_path = '' as $$
  select coalesce(private.level_akses('*') = 'superadmin', false)
$$;

-- updated_at otomatis
create or replace function private.set_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;

-- Audit generik. Argumen trigger (opsional) = nama kolom kunci, default 'id'.
create or replace function private.catat_audit()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  k text := coalesce(tg_argv[0], 'id');
begin
  insert into core.audit_log (aktor_email, aktor_id, skema, tabel, aksi, baris_id, data_lama, data_baru)
  values (private.email_saya(), private.orang_saya(), tg_table_schema, tg_table_name, tg_op,
          coalesce(to_jsonb(new) ->> k, to_jsonb(old) ->> k),
          case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) end,
          case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) end);
  return coalesce(new, old);
end $$;

create trigger trg_upd before update on core.orang for each row execute function private.set_updated_at();
create trigger trg_audit after insert or update or delete on core.orang     for each row execute function private.catat_audit();
create trigger trg_audit after insert or update or delete on core.akses     for each row execute function private.catat_audit();
create trigger trg_audit after insert or update or delete on core.mahasiswa for each row execute function private.catat_audit('orang_id');
create trigger trg_audit after insert or update or delete on core.dosen     for each row execute function private.catat_audit('orang_id');

-- =====================================================================
-- Hook "Before User Created" (opsional tapi disarankan):
-- hanya email yang terdaftar & aktif di core.orang yang bisa membuat
-- akun Supabase Auth. Aktifkan di Authentication → Hooks.
-- =====================================================================
create or replace function public.hook_cek_pengguna_mydtgd(event jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(event -> 'user' ->> 'email');
begin
  if exists (select 1 from core.orang o where o.email = v_email and o.aktif) then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('error', jsonb_build_object(
    'http_code', 403,
    'message', 'Email ini belum terdaftar di MyDTGD. Hubungi admin Departemen Teknik Geodesi.'));
end $$;
revoke execute on function public.hook_cek_pengguna_mydtgd(jsonb) from public, anon, authenticated;
grant  execute on function public.hook_cek_pengguna_mydtgd(jsonb) to supabase_auth_admin;
