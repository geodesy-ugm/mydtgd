-- =====================================================================
-- MyDTGD v2.0 — SICAPAI (22 Nov 2026)
-- Sistem Informasi Capaian Kinerja: Target Capaian Kinerja (TCK) Departemen Teknik Geodesi FT UGM
--
-- Pengganti spreadsheet "Database TCK DTGD" (sheet Master, 2025, 2026, Definisi), 3 GAS (Get Database TCK,
-- Post Database TCK, GAS SICAPAI) dan login sendiri SICAPAI (ADMIN_EMAILS / PIC_OPTIONS di js/config.js).
--
-- * sicapai.periode   : 'master' (templat, = sheet Master) + satu baris per tahun ('2025', '2026', '2027' …).
--                       Tahun baru dibuat admin dengan menyalin Master atau tahun lain (sicapai.buat_periode).
-- * sicapai.indikator : satu baris per indikator per periode (kolom A–Q sheet). Capaian TCK (kolom L), persentase (M)
--                       dan status (N) DIHITUNG DATABASE (kolom generated), tidak bisa diisi tangan:
--                         cara_hitung 'jumlah' = TW1+TW2+TW3+TW4 (rumus =SUM)  ·  'maks' = nilai terbesar (=MAX)
--                         persen = capaian / target (target 0 → 100 %, sama dengan sheet)  ·  tercapai = persen ≥ 100 %
-- * sicapai.pic       : PIC per indikator (boleh lebih dari satu orang, biasanya tendik), merujuk core.orang.
-- * Bukti tetap berupa tautan (Google Drive) yang diisi PIC per indikator.
--
-- Hak akses (keputusan Calvin 22 Nov 2026):
--   * Baca (dashboard, timeseries, tabel TCK): pengguna aplikasi 'sicapai' (akses dasar dosen + tendik) dan setiap PIC.
--   * PIC: mengisi capaian TW1–TW4 + tautan bukti HANYA untuk indikator yang ditugaskan kepadanya (RPC simpan_capaian),
--     selama tahun belum dikunci.
--   * Admin 'sicapai' (fadilasobasita@) + superadmin: Assign PIC & Set Target, kelola indikator/definisi, tandai
--     "tidak mungkin tercapai", buka/kunci tahun, dan mengisi capaian semua indikator.
--   * Tidak ada INSERT/UPDATE/DELETE langsung dari browser: semua tulis lewat RPC (diperiksa di database).
-- * Semua perubahan tercatat di core.audit_log.
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `sicapai`.
-- Jalankan SETELAH 20261122000900_impor_akurasi.sql. Aman dijalankan ulang.
-- =====================================================================

create schema if not exists sicapai;
comment on schema sicapai is 'SICAPAI: Target Capaian Kinerja (TCK) per triwulan, PIC, target, bukti.';

-- ---------------------------------------------------------------- tabel
create table if not exists sicapai.bidang (
  kode    text primary key check (kode ~ '^[a-z_]{3,30}$'),
  nama    text not null unique,
  singkat text not null,
  warna   text not null check (warna ~ '^#[0-9a-fA-F]{6}$'),
  urutan  smallint not null default 0
);
comment on table sicapai.bidang is 'Bidang TCK (kolom B). Diubah superadmin lewat SQL Editor.';

insert into sicapai.bidang (kode, nama, singkat, warna, urutan) values
  ('pendidikan', 'Bidang Pendidikan dan Kemahasiswaan', 'Pendidikan & Kemahasiswaan', '#1b5fd1', 1),
  ('keuangan',   'Bidang Keuangan, Aset, dan SDM', 'Keuangan, Aset & SDM', '#b45309', 2),
  ('penelitian', 'Bidang Penelitian, Pengabdian kepada Masyarakat, dan Kerjasama', 'Penelitian, PkM & Kerja Sama', '#15803d', 3)
on conflict (kode) do nothing;

create table if not exists sicapai.periode (
  id          text primary key check (id = 'master' or id ~ '^20[0-9]{2}$'),
  tahun       smallint generated always as (case when id = 'master' then null else id::smallint end) stored,
  terkunci    boolean not null default false,       -- true: PIC tidak bisa mengubah capaian (admin tetap bisa)
  catatan     text check (length(catatan) <= 1000),
  disalin_dari text,
  dibuat_oleh uuid references core.orang(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table sicapai.periode is 'master = templat indikator (sheet Master); lainnya = tahun TCK (sheet 2025, 2026, …).';

-- Rumus kolom L (Capaian TCK). IMMUTABLE agar bisa dipakai kolom generated.
create or replace function private.cap_capaian(p_cara text, a numeric, b numeric, c numeric, d numeric)
returns numeric language sql immutable parallel safe set search_path = '' as $$
  select case when p_cara = 'maks' then coalesce(greatest(a, b, c, d), 0)
              else coalesce(a, 0) + coalesce(b, 0) + coalesce(c, 0) + coalesce(d, 0) end
$$;
-- Rumus kolom M (rasio, 1 = 100 %). Target 0 → 1 (sheet: indikator 2b 2026 diisi 100 %).
create or replace function private.cap_persen(p_cara text, p_target numeric, a numeric, b numeric, c numeric, d numeric)
returns numeric language sql immutable parallel safe set search_path = '' as $$
  select case when coalesce(p_target, 0) > 0
              then round(private.cap_capaian(p_cara, a, b, c, d) / p_target, 6)
              else 1 end
$$;

create table if not exists sicapai.indikator (
  id            uuid primary key default gen_random_uuid(),
  periode       text not null references sicapai.periode(id) on delete cascade on update cascade,
  no            text not null check (no ~ '^[0-9]{1,3}[a-z]{0,2}[0-9]{0,2}$'),   -- kolom A: 1a, 8b1, 20 …
  urutan        smallint not null default 0,
  bidang        text not null references sicapai.bidang(kode),
  program       text check (length(program) <= 1000),                          -- kolom C Program Renstra
  nama          text not null check (length(btrim(nama)) between 3 and 1500),   -- kolom D Indikator Kinerja Program
  definisi      text check (length(definisi) <= 8000),                          -- sheet Definisi
  keterangan    text check (length(keterangan) <= 1000),                        -- kolom F (catatan admin)
  sumber        text check (length(sumber) <= 300),                             -- kolom Q Sumber UGM
  satuan        text not null default 'jumlah' check (satuan in ('jumlah','rupiah','persen')),
  cara_hitung   text not null default 'jumlah' check (cara_hitung in ('jumlah','maks')),
  target        numeric not null default 0 check (target >= 0 and target < 1e15),           -- kolom G
  tw1           numeric,                                                 -- kolom H–K (null = belum diisi)
  tw2           numeric,
  tw3           numeric,
  tw4           numeric,
  capaian       numeric generated always as (private.cap_capaian(cara_hitung, tw1, tw2, tw3, tw4)) stored,          -- L
  persen        numeric generated always as (private.cap_persen(cara_hitung, target, tw1, tw2, tw3, tw4)) stored,   -- M
  tercapai      boolean generated always as (private.cap_persen(cara_hitung, target, tw1, tw2, tw3, tw4) >= 1) stored, -- N
  tidak_mungkin boolean not null default false,                                 -- kolom P 2026 "Tidak Mungkin Tercapai"
  bukti_url     text check (bukti_url ~ '^https://[^\s<>"]+$' and length(bukti_url) <= 2000),   -- kolom O
  diisi_oleh    uuid references core.orang(id) on delete set null,             -- terakhir mengisi capaian/bukti
  diisi_pada    timestamptz,
  diubah_oleh   uuid references core.orang(id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (periode, no),
  check (periode <> 'master' or (tw1 is null and tw2 is null and tw3 is null and tw4 is null))
);
create index if not exists indikator_periode_idx on sicapai.indikator (periode, urutan);
comment on table sicapai.indikator is 'Indikator TCK per periode. capaian/persen/tercapai dihitung otomatis dari TW1–TW4, target, cara_hitung.';

create table if not exists sicapai.pic (
  indikator_id    uuid not null references sicapai.indikator(id) on delete cascade,
  orang_id        uuid not null references core.orang(id) on delete cascade,
  ditugaskan_oleh uuid references core.orang(id) on delete set null,
  created_at      timestamptz not null default now(),
  primary key (indikator_id, orang_id)
);
create index if not exists pic_orang_idx on sicapai.pic (orang_id);
comment on table sicapai.pic is 'PIC indikator (kolom E). Satu indikator boleh lebih dari satu PIC.';

-- ---------------------------------------------------------------- trigger
drop trigger if exists trg_upd on sicapai.periode;
create trigger trg_upd before update on sicapai.periode for each row execute function private.set_updated_at();
drop trigger if exists trg_upd on sicapai.indikator;
create trigger trg_upd before update on sicapai.indikator for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on sicapai.periode;
create trigger trg_audit after insert or update or delete on sicapai.periode for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sicapai.indikator;
create trigger trg_audit after insert or update or delete on sicapai.indikator for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sicapai.pic;
create trigger trg_audit after insert or update or delete on sicapai.pic for each row execute function private.catat_audit('indikator_id');

-- ---------------------------------------------------------------- akses aplikasi
-- Akses dasar SICAPAI = dosen + tendik (seed 20261119000400). Admin: fadilasobasita@ (keputusan 22 Nov 2026).
-- Daftar ADMIN_EMAILS lama (dwi.sapto@, i.hanun.azizi@, cecep.pratama@) TIDAK dijadikan admin; mereka tetap bisa membuka
-- SICAPAI sesuai jenisnya dan mengisi indikator yang ditugaskan kepadanya.
update core.aplikasi set akses_dasar = array['dosen','tendik'] where id = 'sicapai' and not (akses_dasar @> array['dosen','tendik']);
do $$
begin
  if exists (select 1 from core.orang o where o.email = 'fadilasobasita@mail.ugm.ac.id') then
    insert into core.akses (orang_id, aplikasi_id, level, catatan)
    select o.id, 'sicapai', 'admin', 'Admin SICAPAI (keputusan Calvin 22 Nov 2026)'
    from core.orang o where o.email = 'fadilasobasita@mail.ugm.ac.id'
    on conflict (orang_id, aplikasi_id) do update set level = 'admin', catatan = excluded.catatan
      where core.akses.level in ('pengguna','pemantau');
  else
    raise notice 'SICAPAI: fadilasobasita@mail.ugm.ac.id belum ada di core.orang — akses admin dilewati.';
  end if;
end $$;

-- ---------------------------------------------------------------- fungsi bantu (private)
create or replace function private.cap_level()
returns text language sql stable security definer set search_path = '' as $$
  select private.level_akses('sicapai')
$$;
create or replace function private.cap_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('sicapai') in ('admin','superadmin'), false)
$$;
-- Boleh membuka SICAPAI: punya akses aplikasi, atau ditugaskan sebagai PIC (mis. THL yang menjadi PIC).
create or replace function private.cap_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('sicapai') in ('pengguna','pemantau','admin','superadmin'), false)
      or exists (select 1 from sicapai.pic p where p.orang_id = private.orang_saya())
$$;
create or replace function private.cap_pic_saya(p_indikator uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sicapai.pic p where p.indikator_id = p_indikator and p.orang_id = private.orang_saya())
$$;
create or replace function private.cap_cek_admin(p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.cap_admin() then
    raise exception 'Hanya admin SICAPAI yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
-- Tautan bukti: kosong → null; selain itu wajib https:// tanpa spasi.
create or replace function private.cap_url(p text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p, '')), '');
begin
  if v is null then return null; end if;
  if v !~ '^https://[^\s<>"]+$' or length(v) > 2000 then
    raise exception 'Tautan bukti harus diawali https:// dan tanpa spasi (contoh: tautan folder Google Drive).';
  end if;
  return v;
end $$;
-- Angka dari jsonb (number atau teks angka); kosong → null.
create or replace function private.cap_angka(p jsonb, p_label text)
returns numeric language plpgsql immutable set search_path = '' as $$
declare v numeric;
begin
  if p is null or jsonb_typeof(p) = 'null' or (jsonb_typeof(p) = 'string' and btrim(p #>> '{}') = '') then return null; end if;
  begin
    v := (p #>> '{}')::numeric;
  exception when others then
    raise exception '% harus berupa angka.', p_label;
  end;
  if abs(v) >= 1e15 then raise exception '% terlalu besar.', p_label; end if;
  return v;
end $$;

-- ---------------------------------------------------------------- RLS + grant
alter table sicapai.bidang    enable row level security;
alter table sicapai.periode   enable row level security;
alter table sicapai.indikator enable row level security;
alter table sicapai.pic       enable row level security;
do $$
declare t text;
begin
  foreach t in array array['bidang','periode','indikator','pic'] loop
    execute format('drop policy if exists baca on sicapai.%I', t);
    execute format('create policy baca on sicapai.%I for select to authenticated using ((select private.cap_boleh()))', t);
  end loop;
end $$;

revoke all on schema sicapai from public, anon;
revoke all on all tables in schema sicapai from public, anon, authenticated;
revoke all on all functions in schema sicapai from public, anon, authenticated;
alter default privileges in schema sicapai revoke execute on functions from public;
alter default privileges in schema sicapai revoke all on tables from anon, authenticated;
grant usage on schema sicapai to authenticated;
grant select on sicapai.bidang, sicapai.periode, sicapai.indikator, sicapai.pic to authenticated;   -- tulis hanya lewat RPC
revoke all on function private.cap_level(), private.cap_admin(), private.cap_boleh(), private.cap_pic_saya(uuid),
  private.cap_cek_admin(text), private.cap_url(text), private.cap_angka(jsonb, text) from public, anon;
grant execute on function private.cap_level(), private.cap_admin(), private.cap_boleh(), private.cap_pic_saya(uuid)
  to authenticated;
grant execute on function private.cap_capaian(text, numeric, numeric, numeric, numeric),
  private.cap_persen(text, numeric, numeric, numeric, numeric, numeric) to authenticated;

-- ---------------------------------------------------------------- RPC baca
-- Profil & hak pengguna untuk SICAPAI; null bila tidak punya akses.
create or replace function sicapai.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null or not private.cap_boleh() then return null; end if;
  v_lvl := coalesce(private.cap_level(), 'pic');
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'jenis', to_jsonb(private.jenis_saya()), 'level', v_lvl,
      'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'jumlah_pic', (select count(*) from sicapai.pic p join sicapai.indikator i on i.id = p.indikator_id
                     where p.orang_id = v_id and i.periode <> 'master'))
    from core.orang o left join core.dosen d on d.orang_id = o.id
    where o.id = v_id);
end $$;

-- Nama PIC (core.orang tidak terbaca langsung oleh tendik/dosen). p_periode null = semua periode.
create or replace function sicapai.daftar_pic(p_periode text default null)
returns table (indikator_id uuid, orang_id uuid, nama text, email text)
language sql stable security definer set search_path = '' as $$
  select p.indikator_id, o.id, o.nama, o.email
  from sicapai.pic p
  join sicapai.indikator i on i.id = p.indikator_id
  join core.orang o on o.id = p.orang_id
  where private.cap_boleh() and (p_periode is null or i.periode = p_periode)
  order by i.periode, i.urutan, o.nama
$$;

-- Calon PIC untuk admin: orang aktif berjenis tendik/THL/dosen (tendik di atas).
create or replace function sicapai.calon_pic()
returns table (id uuid, nama text, email text, jenis text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.cap_cek_admin('melihat daftar calon PIC');
  return query
  select o.id, o.nama, o.email,
         case when t.orang_id is not null then 'tendik' when h.orang_id is not null then 'thl' else 'dosen' end
  from core.orang o
  left join core.tendik t on t.orang_id = o.id and t.status in ('Aktif','')
  left join core.thl h    on h.orang_id = o.id and h.status in ('Aktif','')
  left join core.dosen d  on d.orang_id = o.id and d.status in ('Aktif','')
  where o.aktif and (t.orang_id is not null or h.orang_id is not null or d.orang_id is not null)
  order by case when t.orang_id is not null then 0 when h.orang_id is not null then 1 else 2 end, o.nama;
end $$;

-- ---------------------------------------------------------------- RPC tulis: PIC
-- Isi capaian TW1–TW4 (null = belum diisi) + tautan bukti. PIC indikator tsb. (tahun belum dikunci) atau admin.
-- p_versi = updated_at saat data dimuat; ditolak bila orang lain sudah mengubah indikator ini (null = lewati cek).
create or replace function sicapai.simpan_capaian(p_id uuid, p_tw1 numeric, p_tw2 numeric, p_tw3 numeric, p_tw4 numeric,
                                                  p_bukti text, p_versi timestamptz default null)
returns sicapai.indikator language plpgsql volatile security definer set search_path = '' as $$
declare
  v    sicapai.indikator;
  v_pr sicapai.periode;
  v_me uuid := private.orang_saya();
  v_adm boolean := private.cap_admin();
begin
  select * into v from sicapai.indikator where id = p_id for update;
  if v.id is null then raise exception 'Indikator tidak ditemukan (mungkin sudah dihapus).'; end if;
  if not (v_adm or private.cap_pic_saya(p_id)) then
    raise exception 'Anda bukan PIC indikator %. Hubungi admin SICAPAI bila penugasan perlu diubah.', v.no using errcode = '42501';
  end if;
  select * into v_pr from sicapai.periode where id = v.periode;
  if v_pr.id = 'master' then raise exception 'Templat Master tidak memiliki capaian. Buka tahun TCK terlebih dahulu.'; end if;
  if v_pr.terkunci and not v_adm then
    raise exception 'TCK % sudah dikunci admin. Hubungi admin SICAPAI bila perlu koreksi.', v_pr.id using errcode = '42501';
  end if;
  if p_versi is not null and date_trunc('milliseconds', v.updated_at) <> date_trunc('milliseconds', p_versi) then
    raise exception 'Indikator % sudah diubah orang lain sejak halaman dibuka. Muat ulang lalu isi kembali.', v.no using errcode = '40001';
  end if;
  if greatest(abs(p_tw1), abs(p_tw2), abs(p_tw3), abs(p_tw4)) >= 1e15 then raise exception 'Nilai capaian terlalu besar.'; end if;

  update sicapai.indikator set
    tw1 = p_tw1, tw2 = p_tw2, tw3 = p_tw3, tw4 = p_tw4, bukti_url = private.cap_url(p_bukti),
    diisi_oleh = v_me, diisi_pada = now(), diubah_oleh = v_me
  where id = p_id
  returning * into v;
  return v;
end $$;

-- ---------------------------------------------------------------- RPC tulis: admin
-- Assign PIC & Set Target (simpan sekaligus satu tabel). p = [{id, target, keterangan, sumber, pic:[orang_id…]}, …].
-- Hanya kunci yang ada di objek yang diubah. Mengembalikan jumlah indikator yang berubah.
create or replace function sicapai.simpan_penugasan(p_periode text, p jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me  uuid := private.cap_cek_admin('mengubah PIC dan target');
  v_el  jsonb;
  v_id  uuid;
  v_no  text;
  v_pic uuid[];
  v_n   int := 0;
  v_ubah boolean;
  v_x   int;
begin
  if not exists (select 1 from sicapai.periode where id = p_periode) then raise exception 'Periode % tidak ditemukan.', p_periode; end if;
  if jsonb_typeof(p) is distinct from 'array' then raise exception 'Data penugasan harus berupa daftar.'; end if;
  for v_el in select value from jsonb_array_elements(p) loop
    v_id := nullif(v_el ->> 'id', '')::uuid;
    select no into v_no from sicapai.indikator where id = v_id and periode = p_periode;
    if v_no is null then raise exception 'Indikator tidak ditemukan di periode %.', p_periode; end if;
    v_ubah := false;

    if v_el ? 'target' then
      update sicapai.indikator set target = coalesce(private.cap_angka(v_el -> 'target', 'Target ' || v_no), 0), diubah_oleh = v_me
      where id = v_id and target is distinct from coalesce(private.cap_angka(v_el -> 'target', 'Target ' || v_no), 0);
      v_ubah := v_ubah or found;
    end if;
    if v_el ? 'keterangan' then
      update sicapai.indikator set keterangan = left(nullif(btrim(v_el ->> 'keterangan'), ''), 1000), diubah_oleh = v_me
      where id = v_id and keterangan is distinct from left(nullif(btrim(v_el ->> 'keterangan'), ''), 1000);
      v_ubah := v_ubah or found;
    end if;
    if v_el ? 'sumber' then
      update sicapai.indikator set sumber = left(nullif(btrim(v_el ->> 'sumber'), ''), 300), diubah_oleh = v_me
      where id = v_id and sumber is distinct from left(nullif(btrim(v_el ->> 'sumber'), ''), 300);
      v_ubah := v_ubah or found;
    end if;
    if v_el ? 'pic' then
      if jsonb_typeof(v_el -> 'pic') <> 'array' then raise exception 'PIC indikator % harus berupa daftar.', v_no; end if;
      v_pic := array(select distinct x::uuid from jsonb_array_elements_text(v_el -> 'pic') x);
      if cardinality(v_pic) > 10 then raise exception 'Maksimal 10 PIC per indikator (%).', v_no; end if;
      if exists (select 1 from unnest(v_pic) x where not exists (select 1 from core.orang o where o.id = x and o.aktif)) then
        raise exception 'PIC indikator % tidak dikenal atau tidak aktif.', v_no;
      end if;
      delete from sicapai.pic where indikator_id = v_id and not (orang_id = any (v_pic));
      get diagnostics v_x = row_count;
      v_ubah := v_ubah or v_x > 0;
      insert into sicapai.pic (indikator_id, orang_id, ditugaskan_oleh)
      select v_id, x, v_me from unnest(v_pic) x on conflict do nothing;
      get diagnostics v_x = row_count;
      v_ubah := v_ubah or v_x > 0;
    end if;
    if v_ubah then v_n := v_n + 1; end if;
  end loop;
  return v_n;
end $$;

-- Tambah (p_id null) / ubah indikator. p: no, urutan, bidang, program, nama, definisi, keterangan, sumber, satuan,
-- cara_hitung, target. Kunci yang tidak ada di p tidak diubah (saat menambah: nilai bawaan).
create or replace function sicapai.simpan_indikator(p_id uuid, p_periode text, p jsonb)
returns sicapai.indikator language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := private.cap_cek_admin('mengelola indikator');
  v    sicapai.indikator;
  v_no text := lower(btrim(coalesce(p ->> 'no', '')));
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Data indikator tidak valid.'; end if;
  if p ? 'no' and v_no !~ '^[0-9]{1,3}[a-z]{0,2}[0-9]{0,2}$' then
    raise exception 'Nomor indikator harus seperti 1, 1a, atau 8b1.';
  end if;
  if p ? 'bidang' and not exists (select 1 from sicapai.bidang b where b.kode = p ->> 'bidang') then raise exception 'Bidang tidak dikenal.'; end if;
  if p ? 'nama' and length(btrim(coalesce(p ->> 'nama', ''))) < 3 then raise exception 'Nama indikator wajib diisi.'; end if;
  if p ? 'satuan' and coalesce(p ->> 'satuan', '') not in ('jumlah','rupiah','persen') then raise exception 'Satuan harus jumlah, rupiah, atau persen.'; end if;
  if p ? 'cara_hitung' and coalesce(p ->> 'cara_hitung', '') not in ('jumlah','maks') then
    raise exception 'Cara hitung harus jumlah (TW1+…+TW4) atau maks (nilai terbesar).';
  end if;
  if p_id is null then
    if not exists (select 1 from sicapai.periode where id = p_periode) then raise exception 'Periode % tidak ditemukan.', p_periode; end if;
    if not (p ? 'no') or not (p ? 'nama') or not (p ? 'bidang') then raise exception 'Nomor, bidang, dan nama indikator wajib diisi.'; end if;
    insert into sicapai.indikator (periode, no, urutan, bidang, program, nama, definisi, keterangan, sumber, satuan, cara_hitung, target, diubah_oleh)
    values (p_periode, v_no,
            coalesce(nullif(p ->> 'urutan', '')::smallint, (select coalesce(max(urutan), 0) + 1 from sicapai.indikator where periode = p_periode)),
            p ->> 'bidang', nullif(btrim(p ->> 'program'), ''), btrim(p ->> 'nama'), nullif(btrim(p ->> 'definisi'), ''),
            nullif(btrim(p ->> 'keterangan'), ''), nullif(btrim(p ->> 'sumber'), ''),
            coalesce(nullif(p ->> 'satuan', ''), 'jumlah'), coalesce(nullif(p ->> 'cara_hitung', ''), 'jumlah'),
            coalesce(private.cap_angka(p -> 'target', 'Target'), 0), v_me)
    returning * into v;
  else
    update sicapai.indikator set
      no          = case when p ? 'no' then v_no else no end,
      urutan      = case when p ? 'urutan' then coalesce(nullif(p ->> 'urutan', '')::smallint, urutan) else urutan end,
      bidang      = case when p ? 'bidang' then p ->> 'bidang' else bidang end,
      program     = case when p ? 'program' then nullif(btrim(p ->> 'program'), '') else program end,
      nama        = case when p ? 'nama' then btrim(p ->> 'nama') else nama end,
      definisi    = case when p ? 'definisi' then nullif(btrim(p ->> 'definisi'), '') else definisi end,
      keterangan  = case when p ? 'keterangan' then nullif(btrim(p ->> 'keterangan'), '') else keterangan end,
      sumber      = case when p ? 'sumber' then nullif(btrim(p ->> 'sumber'), '') else sumber end,
      satuan      = case when p ? 'satuan' then p ->> 'satuan' else satuan end,
      cara_hitung = case when p ? 'cara_hitung' then p ->> 'cara_hitung' else cara_hitung end,
      target      = case when p ? 'target' then coalesce(private.cap_angka(p -> 'target', 'Target'), 0) else target end,
      diubah_oleh = v_me
    where id = p_id returning * into v;
    if v.id is null then raise exception 'Indikator tidak ditemukan.'; end if;
  end if;
  return v;
exception when unique_violation then
  raise exception 'Nomor indikator % sudah dipakai di periode ini.', v_no;
end $$;

create or replace function sicapai.hapus_indikator(p_id uuid)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v sicapai.indikator;
begin
  perform private.cap_cek_admin('menghapus indikator');
  delete from sicapai.indikator where id = p_id returning * into v;
  if v.id is null then raise exception 'Indikator tidak ditemukan (mungkin sudah dihapus).'; end if;
  return v.no;
end $$;

-- Tandai / batalkan "Tidak mungkin tercapai tahun ini" (kolom P sheet 2026).
create or replace function sicapai.tandai_tidak_mungkin(p_id uuid, p_nilai boolean)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
declare v_me uuid := private.cap_cek_admin('menandai indikator tidak mungkin tercapai');
begin
  update sicapai.indikator set tidak_mungkin = coalesce(p_nilai, false), diubah_oleh = v_me
  where id = p_id and periode <> 'master';
  if not found then raise exception 'Indikator tidak ditemukan.'; end if;
  return coalesce(p_nilai, false);
end $$;

-- Buka tahun TCK baru dengan menyalin indikator dari Master (bawaan) atau tahun lain.
-- p_opsi: {"pic": true, "target": false, "bukti": false, "keterangan": true}. Capaian selalu kosong.
create or replace function sicapai.buat_periode(p_tahun int, p_sumber text default 'master', p_opsi jsonb default '{}')
returns int language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me  uuid := private.cap_cek_admin('membuka tahun TCK baru');
  v_id  text := p_tahun::text;
  v_src text := coalesce(nullif(p_sumber, ''), 'master');
  v_n   int;
  o_pic boolean := coalesce((p_opsi ->> 'pic')::boolean, true);
  o_tgt boolean := coalesce((p_opsi ->> 'target')::boolean, false);
  o_bkt boolean := coalesce((p_opsi ->> 'bukti')::boolean, false);
  o_ket boolean := coalesce((p_opsi ->> 'keterangan')::boolean, true);
begin
  if p_tahun is null or p_tahun not between 2020 and 2099 then raise exception 'Tahun harus antara 2020 dan 2099.'; end if;
  if exists (select 1 from sicapai.periode where id = v_id) then raise exception 'TCK % sudah ada.', v_id; end if;
  if not exists (select 1 from sicapai.periode where id = v_src) then raise exception 'Sumber salinan % tidak ditemukan.', v_src; end if;
  insert into sicapai.periode (id, disalin_dari, dibuat_oleh) values (v_id, v_src, v_me);

  create temp table _peta on commit drop as
  select i.id as lama, gen_random_uuid() as baru from sicapai.indikator i where i.periode = v_src;

  insert into sicapai.indikator (id, periode, no, urutan, bidang, program, nama, definisi, keterangan, sumber, satuan, cara_hitung,
                                 target, bukti_url, diubah_oleh)
  select m.baru, v_id, i.no, i.urutan, i.bidang, i.program, i.nama, i.definisi,
         case when o_ket then i.keterangan end, i.sumber, i.satuan, i.cara_hitung,
         case when o_tgt then i.target else 0 end, case when o_bkt then i.bukti_url end, v_me
  from sicapai.indikator i join _peta m on m.lama = i.id;
  get diagnostics v_n = row_count;

  if o_pic then
    insert into sicapai.pic (indikator_id, orang_id, ditugaskan_oleh)
    select m.baru, p.orang_id, v_me from sicapai.pic p join _peta m on m.lama = p.indikator_id
    join core.orang o on o.id = p.orang_id and o.aktif;
  end if;
  return v_n;
end $$;

create or replace function sicapai.kunci_periode(p_periode text, p_kunci boolean)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.cap_cek_admin('mengunci/membuka TCK');
  if p_periode = 'master' then raise exception 'Templat Master tidak perlu dikunci.'; end if;
  update sicapai.periode set terkunci = coalesce(p_kunci, false) where id = p_periode;
  if not found then raise exception 'Periode % tidak ditemukan.', p_periode; end if;
  return coalesce(p_kunci, false);
end $$;

-- Hapus satu tahun TCK beserta seluruh capaiannya: hanya superadmin.
create or replace function sicapai.hapus_periode(p_periode text)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare v_n int;
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin yang dapat menghapus satu tahun TCK.' using errcode = '42501'; end if;
  if p_periode = 'master' then raise exception 'Templat Master tidak dapat dihapus.'; end if;
  select count(*) into v_n from sicapai.indikator where periode = p_periode;
  delete from sicapai.periode where id = p_periode;
  if not found then raise exception 'Periode % tidak ditemukan.', p_periode; end if;
  return v_n;
end $$;

revoke all on function sicapai.saya(), sicapai.daftar_pic(text), sicapai.calon_pic(),
  sicapai.simpan_capaian(uuid, numeric, numeric, numeric, numeric, text, timestamptz),
  sicapai.simpan_penugasan(text, jsonb), sicapai.simpan_indikator(uuid, text, jsonb), sicapai.hapus_indikator(uuid),
  sicapai.tandai_tidak_mungkin(uuid, boolean), sicapai.buat_periode(int, text, jsonb), sicapai.kunci_periode(text, boolean),
  sicapai.hapus_periode(text) from public, anon;
grant execute on function sicapai.saya(), sicapai.daftar_pic(text), sicapai.calon_pic(),
  sicapai.simpan_capaian(uuid, numeric, numeric, numeric, numeric, text, timestamptz),
  sicapai.simpan_penugasan(text, jsonb), sicapai.simpan_indikator(uuid, text, jsonb), sicapai.hapus_indikator(uuid),
  sicapai.tandai_tidak_mungkin(uuid, boolean), sicapai.buat_periode(int, text, jsonb), sicapai.kunci_periode(text, boolean),
  sicapai.hapus_periode(text) to authenticated;
