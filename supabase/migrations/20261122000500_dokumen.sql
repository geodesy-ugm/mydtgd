-- =====================================================================
-- MyDTGD v2.0 — Dokumen Geodesi (22 Nov 2026)
--
-- Pengganti spreadsheet "Database Dokumen & Panduan Geodesi" + GAS Database
-- (doPost tanpa autentikasi: siapa pun bisa menambah/mengubah/menghapus baris).
--
-- * Berkas TIDAK disimpan di database/Supabase Storage: tetap di Google Drive
--   resmi Departemen. Database hanya menyimpan ID berkas Drive (atau URL untuk
--   tautan eksternal) + metadata.
-- * Kategori jadi data (dokumen.kategori). Kolom untuk_mahasiswa menggantikan
--   aturan lama di home.js: mahasiswa hanya melihat Panduan & Tautan.
-- * Baca: siapa pun yang punya akses aplikasi 'dokumengeodesi' (core.aplikasi:
--   dosen & mahasiswa; pengecualian lewat core.akses). Disaring RLS.
-- * Tulis: HANYA lewat RPC dokumen.simpan / dokumen.hapus / dokumen.hapus_riwayat,
--   dan hanya admin aplikasi 'dokumengeodesi' atau superadmin.
-- * Mengedit dengan "versi baru" memindahkan versi lama ke dokumen.riwayat_versi
--   (perilaku GAS lama: setiap edit menyalin baris lama ke Log_Riwayat_Versi).
-- * Semua perubahan tercatat di core.audit_log (termasuk baris yang dihapus).
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `dokumen`.
-- Jalankan SETELAH 20261122000400_eksekutif.sql. Aman dijalankan ulang.
-- =====================================================================

create schema if not exists dokumen;
comment on schema dokumen is 'Dokumen Geodesi: katalog dokumen, panduan & tautan departemen (berkas tetap di Google Drive).';

-- ---------------------------------------------------------------- tabel
create table if not exists dokumen.kategori (
  kode             text primary key check (kode ~ '^[a-z][a-z0-9_]{1,30}$'),
  nama             text not null check (length(btrim(nama)) between 2 and 60),
  prefix           text not null unique check (prefix ~ '^[A-Z][A-Z0-9 ]{1,29}$'),   -- awalan kode dokumen, mis. PANDUAN
  deskripsi        text check (length(deskripsi) <= 300),
  warna            text not null default '#2f74e6' check (warna ~ '^#[0-9a-fA-F]{6}$'),
  urutan           smallint not null default 0,
  untuk_mahasiswa  boolean not null default false,   -- mahasiswa (yang bukan admin) hanya melihat kategori ini
  aktif            boolean not null default true
);
comment on table dokumen.kategori is 'Kategori dokumen. untuk_mahasiswa = boleh dilihat mahasiswa. Diubah superadmin lewat SQL Editor.';

create table if not exists dokumen.dokumen (
  id              uuid primary key default gen_random_uuid(),
  kode            text not null unique check (kode ~ '^[A-Z][A-Z0-9 ]{1,29}-[0-9]{3,6}$'),  -- mis. PANDUAN-005 (kode lama dipertahankan)
  kategori        text not null references dokumen.kategori(kode) on update cascade,
  judul           text not null check (length(btrim(judul)) between 3 and 300),
  deskripsi       text check (length(deskripsi) <= 2000),
  versi           text check (length(versi) <= 30),
  drive_id        text check (drive_id ~ '^[A-Za-z0-9_-]{25,200}$'),          -- berkas di Google Drive
  url             text check (url ~ '^https://[^\s<>"]+$' and length(url) <= 2000), -- tautan eksternal
  thumbnail_id    text check (thumbnail_id ~ '^[A-Za-z0-9_-]{25,200}$'),       -- gambar sampul (ID Drive)
  tanggal_update  date,
  tag             text[] not null default '{}',
  catatan_versi   text check (length(catatan_versi) <= 500),
  dibuat_oleh     uuid references core.orang(id) on delete set null,
  diubah_oleh     uuid references core.orang(id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint dokumen_satu_sumber check ((drive_id is null) <> (url is null))
);
create index if not exists dokumen_kategori_idx on dokumen.dokumen (kategori);
create index if not exists dokumen_tag_idx on dokumen.dokumen using gin (tag);
comment on column dokumen.dokumen.drive_id is 'ID berkas Google Drive (Drive resmi Departemen). Berkas tidak disimpan di server.';
comment on column dokumen.dokumen.url is 'Tautan eksternal (https). Diisi bila bukan berkas Drive.';

create table if not exists dokumen.riwayat_versi (
  id               bigint generated always as identity primary key,
  dokumen_id       uuid not null references dokumen.dokumen(id) on delete cascade,
  versi            text check (length(versi) <= 30),
  drive_id         text check (drive_id ~ '^[A-Za-z0-9_-]{25,200}$'),
  url              text check (url ~ '^https://[^\s<>"]+$' and length(url) <= 2000),
  tanggal_rilis    date,
  catatan          text check (length(catatan) <= 500),
  diarsipkan_oleh  uuid references core.orang(id) on delete set null,
  created_at       timestamptz not null default now(),
  constraint riwayat_satu_sumber check ((drive_id is null) <> (url is null))
);
create index if not exists riwayat_dokumen_idx on dokumen.riwayat_versi (dokumen_id, tanggal_rilis desc);

drop trigger if exists trg_upd on dokumen.dokumen;
create trigger trg_upd before update on dokumen.dokumen for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on dokumen.dokumen;
create trigger trg_audit after insert or update or delete on dokumen.dokumen for each row execute function private.catat_audit();
drop trigger if exists trg_audit on dokumen.riwayat_versi;
create trigger trg_audit after insert or update or delete on dokumen.riwayat_versi for each row execute function private.catat_audit();
drop trigger if exists trg_audit on dokumen.kategori;
create trigger trg_audit after insert or update or delete on dokumen.kategori for each row execute function private.catat_audit('kode');

-- ---------------------------------------------------------------- referensi
insert into dokumen.kategori (kode, nama, prefix, deskripsi, warna, urutan, untuk_mahasiswa) values
  ('panduan',      'Panduan',          'PANDUAN',      'Buku panduan akademik, tugas akhir, KP, KK, PRGG', '#1b5fd1', 1, true),
  ('jaminan_mutu', 'Jaminan Mutu',     'JAMINAN MUTU', 'Akreditasi, sertifikat, naskah akademik kurikulum', '#0f8a7e', 2, false),
  ('peraturan',    'Peraturan',        'PERATURAN',    'Peraturan universitas, fakultas, dan departemen',   '#b45309', 3, false),
  ('link',         'Tautan Eksternal', 'LINK',         'Dasbor dan situs pendukung',                        '#6d4ac7', 4, true)
on conflict (kode) do update set nama = excluded.nama, prefix = excluded.prefix, deskripsi = excluded.deskripsi,
  warna = excluded.warna, urutan = excluded.urutan, untuk_mahasiswa = excluded.untuk_mahasiswa;

-- Akses khusus: Calvin = superadmin (otomatis admin). cecep.pratama@ = pemantau → lihat 20261122000700_dokumen_pemantau.sql.
-- Tiga THL di daftar ADMIN lama (config.js) sengaja tidak dijadikan admin (keputusan 22 Nov 2026).

-- ---------------------------------------------------------------- fungsi bantu (private)
-- Kategori yang boleh dilihat pengguna yang sedang login (dihitung sekali per query).
create or replace function private.dok_kategori_terlihat()
returns setof text language sql stable security definer set search_path = '' as $$
  with me as (
    select private.level_akses('dokumengeodesi') as lvl, private.jenis_saya() as jenis
  )
  select k.kode from dokumen.kategori k, me
  where me.lvl is not null
    and (me.lvl in ('admin','superadmin')
         or (k.aktif and (k.untuk_mahasiswa or not (me.jenis <@ array['mahasiswa']::text[]))))
$$;

-- Ekstrak ID berkas dari tautan Google Drive/Docs; null bila bukan tautan Drive.
create or replace function private.dok_drive_id(p text)
returns text language sql immutable set search_path = '' as $$
  select coalesce(
    substring(btrim(p) from '^https://(?:drive|docs)\.google\.com/(?:[a-z]+/)*d/([A-Za-z0-9_-]{25,200})'),
    substring(btrim(p) from '^https://(?:drive|docs)\.google\.com/.*[?&]id=([A-Za-z0-9_-]{25,200})'),
    case when btrim(p) ~ '^[A-Za-z0-9_-]{25,200}$' then btrim(p) end)
$$;

-- Normalisasi tag: huruf kecil, tanpa '#', unik, maks 20 tag @ 40 karakter.
create or replace function private.dok_tag(p jsonb)
returns text[] language sql immutable set search_path = '' as $$
  with raw as (
    select x from jsonb_array_elements_text(case jsonb_typeof(p) when 'array' then p else '[]'::jsonb end) x
    union all
    select x from regexp_split_to_table(case jsonb_typeof(p) when 'string' then p #>> '{}' else '' end, '[\s,;]+') x
  ), bersih as (
    select distinct lower(regexp_replace(btrim(x), '^#+', '')) t from raw
  )
  select coalesce(array_agg(t order by t), '{}') from (
    select t from bersih where t ~ '^[a-z0-9][a-z0-9_.\-]{0,39}$' order by t limit 20) s
$$;

-- ---------------------------------------------------------------- RLS + grant
alter table dokumen.kategori      enable row level security;
alter table dokumen.dokumen       enable row level security;
alter table dokumen.riwayat_versi enable row level security;

drop policy if exists kategori_baca on dokumen.kategori;
create policy kategori_baca on dokumen.kategori for select to authenticated
  using (kode in (select private.dok_kategori_terlihat()));
drop policy if exists dokumen_baca on dokumen.dokumen;
create policy dokumen_baca on dokumen.dokumen for select to authenticated
  using (kategori in (select private.dok_kategori_terlihat()));
drop policy if exists riwayat_baca on dokumen.riwayat_versi;
create policy riwayat_baca on dokumen.riwayat_versi for select to authenticated
  using (dokumen_id in (select d.id from dokumen.dokumen d
                        where d.kategori in (select private.dok_kategori_terlihat())));

revoke all on schema dokumen from public, anon;
revoke all on all tables in schema dokumen from public, anon, authenticated;
revoke all on all functions in schema dokumen from public, anon, authenticated;
alter default privileges in schema dokumen revoke execute on functions from public;
alter default privileges in schema dokumen revoke all on tables from anon, authenticated;
grant usage on schema dokumen to authenticated;
grant select on dokumen.kategori, dokumen.dokumen, dokumen.riwayat_versi to authenticated;  -- tulis hanya lewat RPC
revoke all on function private.dok_kategori_terlihat(), private.dok_drive_id(text), private.dok_tag(jsonb) from public, anon;
grant execute on function private.dok_kategori_terlihat() to authenticated;

-- ---------------------------------------------------------------- RPC
-- Profil & hak pengguna untuk Dokumen Geodesi; null bila tidak punya akses.
create or replace function dokumen.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
  v_jen text[];
begin
  if v_id is null then return null; end if;
  v_lvl := private.level_akses('dokumengeodesi');
  if v_lvl is null then return null; end if;
  v_jen := private.jenis_saya();
  return (
    select jsonb_build_object(
      'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'jenis', to_jsonb(v_jen), 'level', v_lvl,
      'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'mahasiswa_saja', v_jen <@ array['mahasiswa']::text[] and v_lvl not in ('admin','superadmin'))
    from core.orang o left join core.dosen d on d.orang_id = o.id
    where o.id = v_id);
end $$;

-- Tambah (p_id null) atau ubah dokumen. p_versi_baru = true: versi lama dipindah ke riwayat.
-- p berisi: kategori, judul, deskripsi, versi, sumber (tautan/ID Drive atau URL https), thumbnail
-- (tautan/ID Drive, opsional), tanggal_update (YYYY-MM-DD), tag (array atau teks), catatan_versi, kode (opsional saat tambah).
create or replace function dokumen.simpan(p_id uuid, p jsonb, p_versi_baru boolean default false)
returns dokumen.dokumen language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me     uuid := private.orang_saya();
  v_lama   dokumen.dokumen;
  v_baru   dokumen.dokumen;
  v_kat    dokumen.kategori;
  v_sumber text := nullif(btrim(p ->> 'sumber'), '');
  v_thumb  text := nullif(btrim(p ->> 'thumbnail'), '');
  v_drive  text;
  v_url    text;
  v_th     text;
  v_kode   text := nullif(upper(btrim(p ->> 'kode')), '');
  v_tgl    date;
begin
  if not private.is_admin('dokumengeodesi') then
    raise exception 'Hanya admin Dokumen Geodesi yang dapat menyimpan dokumen.' using errcode = '42501';
  end if;

  select * into v_kat from dokumen.kategori where kode = p ->> 'kategori';
  if v_kat.kode is null then raise exception 'Kategori tidak dikenal.'; end if;
  if coalesce(length(btrim(p ->> 'judul')), 0) < 3 then raise exception 'Judul wajib diisi (minimal 3 karakter).'; end if;
  if v_sumber is null then raise exception 'Tautan Google Drive atau URL wajib diisi.'; end if;

  v_drive := private.dok_drive_id(v_sumber);
  if v_drive is null then
    if v_sumber !~ '^https://' then
      raise exception 'Sumber harus tautan/ID berkas Google Drive atau URL yang diawali https://';
    end if;
    v_url := v_sumber;
  end if;
  if v_thumb is not null then
    v_th := private.dok_drive_id(v_thumb);
    if v_th is null then raise exception 'Sampul harus tautan atau ID berkas gambar di Google Drive.'; end if;
  end if;
  v_th := coalesce(v_th, v_drive);   -- berkas Drive (PDF) dipakai sebagai sampulnya sendiri

  begin
    v_tgl := nullif(p ->> 'tanggal_update', '')::date;
  exception when others then
    raise exception 'Format tanggal tidak valid (YYYY-MM-DD).';
  end;
  v_tgl := coalesce(v_tgl, current_date);

  if p_id is null then
    -- kode otomatis: <PREFIX>-<nomor berikutnya, 3 digit> (sama dengan home.js lama)
    perform pg_advisory_xact_lock(hashtext('dokumen.kode.' || v_kat.kode));
    if v_kode is null then
      select v_kat.prefix || '-' || lpad((coalesce(max(substring(d.kode from '-([0-9]+)$')::int), 0) + 1)::text, 3, '0')
        into v_kode
      from dokumen.dokumen d where d.kode like v_kat.prefix || '-%';
    end if;
    insert into dokumen.dokumen (kode, kategori, judul, deskripsi, versi, drive_id, url, thumbnail_id,
                                 tanggal_update, tag, catatan_versi, dibuat_oleh, diubah_oleh)
    values (v_kode, v_kat.kode, btrim(p ->> 'judul'), nullif(btrim(p ->> 'deskripsi'), ''), nullif(btrim(p ->> 'versi'), ''),
            v_drive, v_url, v_th, v_tgl, private.dok_tag(p -> 'tag'), nullif(btrim(p ->> 'catatan_versi'), ''), v_me, v_me)
    returning * into v_baru;
    return v_baru;
  end if;

  select * into v_lama from dokumen.dokumen where id = p_id for update;
  if v_lama.id is null then raise exception 'Dokumen tidak ditemukan (mungkin sudah dihapus).'; end if;

  if p_versi_baru then
    if coalesce(nullif(btrim(p ->> 'versi'), ''), '') = coalesce(v_lama.versi, '')
       and v_drive is not distinct from v_lama.drive_id and v_url is not distinct from v_lama.url then
      raise exception 'Versi baru harus memiliki nomor versi atau berkas yang berbeda dari versi saat ini.';
    end if;
    insert into dokumen.riwayat_versi (dokumen_id, versi, drive_id, url, tanggal_rilis, catatan, diarsipkan_oleh)
    values (v_lama.id, v_lama.versi, v_lama.drive_id, v_lama.url, v_lama.tanggal_update, v_lama.catatan_versi, v_me);
  end if;

  update dokumen.dokumen set
    kategori = v_kat.kode, judul = btrim(p ->> 'judul'), deskripsi = nullif(btrim(p ->> 'deskripsi'), ''),
    versi = nullif(btrim(p ->> 'versi'), ''), drive_id = v_drive, url = v_url, thumbnail_id = v_th,
    tanggal_update = v_tgl, tag = private.dok_tag(p -> 'tag'), catatan_versi = nullif(btrim(p ->> 'catatan_versi'), ''),
    diubah_oleh = v_me
  where id = p_id
  returning * into v_baru;
  return v_baru;
end $$;

-- Hapus dokumen (beserta riwayat versinya) dari katalog. Berkas di Google Drive TIDAK ikut terhapus.
-- p_konfirmasi harus sama dengan kode dokumen (diketik admin). Baris yang dihapus tetap tersimpan di core.audit_log.
create or replace function dokumen.hapus(p_id uuid, p_konfirmasi text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_kode text;
begin
  if not private.is_admin('dokumengeodesi') then
    raise exception 'Hanya admin Dokumen Geodesi yang dapat menghapus dokumen.' using errcode = '42501';
  end if;
  select kode into v_kode from dokumen.dokumen where id = p_id;
  if v_kode is null then raise exception 'Dokumen tidak ditemukan (mungkin sudah dihapus).'; end if;
  if upper(btrim(coalesce(p_konfirmasi, ''))) <> v_kode then
    raise exception 'Konfirmasi tidak cocok. Ketik kode dokumen % untuk menghapus.', v_kode;
  end if;
  delete from dokumen.dokumen where id = p_id;
  return v_kode;
end $$;

-- Hapus satu entri riwayat versi (mis. salah unggah).
create or replace function dokumen.hapus_riwayat(p_id bigint)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.is_admin('dokumengeodesi') then
    raise exception 'Hanya admin Dokumen Geodesi yang dapat menghapus riwayat versi.' using errcode = '42501';
  end if;
  delete from dokumen.riwayat_versi where id = p_id;
  if not found then raise exception 'Riwayat versi tidak ditemukan.'; end if;
end $$;

revoke all on function dokumen.saya(), dokumen.simpan(uuid, jsonb, boolean), dokumen.hapus(uuid, text),
  dokumen.hapus_riwayat(bigint) from public, anon;
grant execute on function dokumen.saya(), dokumen.simpan(uuid, jsonb, boolean), dokumen.hapus(uuid, text),
  dokumen.hapus_riwayat(bigint) to authenticated;
