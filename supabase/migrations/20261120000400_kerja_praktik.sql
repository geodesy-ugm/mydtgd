-- =====================================================================
-- MyDTGD v2.0 — 13 · SIPINTAS Kerja Praktik (KP)
--   Pengganti spreadsheet "Penilaian KP" (Sheet1/Sheet2), GAS "Upload Nilai KP",
--   "Upload Nilai KP (Instansi)", "Get Nilai KP", dan pembacaan Google Form
--   "Form Penilaian oleh Instansi Kerja Praktik".
--   * Satu KELOMPOK = mahasiswa yang KP di instansi & periode yang sama, dengan
--     SATU dosen pembimbing (kp_kelompok.pembimbing_id, pengganti kode kolom N +
--     rumus IF email kolom AU).
--   * Dua komponen nilai (bobot periode 2025/2026, sheet AR = 60%·AC + 40%·AO):
--       pembimbing  60%  — dosen pembimbing Departemen, 6 CPMK, skor 0–100
--       instansi    40%  — pembimbing lapangan di instansi, 8 CPMK. Diisi lewat
--                          Google Form (skala 1–10 → ×10) atau dari dokumen bukti;
--                          dosen pembimbing/admin memeriksa lalu mengirimnya.
--       nilai komponen = Σ(bobot_butir × skor) / Σ bobot_butir   (sheet: SUM/6, SUM/8)
--       nilai akhir    = Σ bobot_komponen × nilai komponen / 100 (hanya bila lengkap)
--   * Penilai instansi dicatat PER MAHASISWA (nama, email, tanggal, tautan bukti),
--     karena Google Form & bukti diisi per mahasiswa.
--   * Respons Google Form masuk ke kp_respon_instansi lewat (a) unggah CSV oleh admin,
--     atau (b) webhook GAS onFormSubmit dengan token rahasia (schema `gerbang`).
--     Respons TIDAK langsung menjadi nilai: pembimbing menekan "Muat dari Google Form",
--     memeriksa, lalu menyimpan/mengirim.
--   * Entry data admin lewat RPC impor CSV (kp_impor_kelompok). Nilai hanya lewat RPC.
--   * Pola sama dengan KK/PRGG (tabel kp_* terpisah).
-- Jalankan SETELAH migrasi 01–12 (termasuk 20261120000300_prgg.sql). Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Skala huruf KP (= rumus IF kolom AS sheet, sama dengan modul lain)
--    Cakupan akses 'kp' sudah disiapkan migrasi KK.
-- ---------------------------------------------------------------------
insert into sipintas.skala_huruf (jenis, huruf, batas_bawah) values
  ('kp','A',80), ('kp','A-',77.5), ('kp','A/B',75), ('kp','B+',72.5), ('kp','B',70), ('kp','B-',67.5),
  ('kp','B/C',65), ('kp','C+',62.5), ('kp','C',60), ('kp','C-',57.5), ('kp','C/D',55), ('kp','D+',52.5),
  ('kp','D',50), ('kp','E',0)
on conflict (jenis, huruf) do update set batas_bawah = excluded.batas_bawah;

-- ---------------------------------------------------------------------
-- 2. Tabel
-- ---------------------------------------------------------------------
create table if not exists sipintas.kp_periode (
  id               uuid primary key default gen_random_uuid(),
  kode             text not null unique check (kode ~ '^[0-9]{4}/[0-9]{4}( [A-Za-z0-9-]+)?$'),  -- mis. 2025/2026
  nama             text not null check (btrim(nama) <> ''),
  semester         text check (semester in ('gasal','genap','antara')),
  tanggal_mulai    date,
  tanggal_selesai  date,
  status           text not null default 'persiapan' check (status in ('persiapan','berjalan','selesai')),
  dikunci          boolean not null default false,
  link_form_instansi text check (link_form_instansi ~* '^https://'),   -- tautan Google Form untuk pembimbing instansi
  catatan          text,
  sumber           text not null default 'sipintas' check (sumber in ('sipintas','impor_sheet')),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  check (tanggal_selesai is null or tanggal_mulai is null or tanggal_selesai >= tanggal_mulai)
);
comment on table sipintas.kp_periode is 'Satu baris per angkatan/tahun pelaksanaan Kerja Praktik.';

create table if not exists sipintas.kp_komponen (
  id             integer generated always as identity primary key,
  periode_id     uuid not null references sipintas.kp_periode(id) on delete cascade,
  kode           text not null check (kode in ('pembimbing','instansi')),
  nama           text not null,
  urutan         smallint not null,
  bobot          numeric(6,3) not null check (bobot > 0 and bobot <= 100),
  peran_penilai  text,                  -- label: Dosen Pembimbing / Pembimbing Instansi
  skala_respon   numeric(6,2) not null default 10 check (skala_respon > 0),  -- skor maks. Google Form (instansi)
  dibuka         boolean not null default true,
  petunjuk       text,
  unique (periode_id, kode),
  unique (periode_id, urutan)
);
comment on column sipintas.kp_komponen.skala_respon is
  'Skor maksimum per butir di Google Form instansi; skor tersimpan = skor form × 100 / skala_respon.';

create table if not exists sipintas.kp_butir (
  id           integer generated always as identity primary key,
  komponen_id  integer not null references sipintas.kp_komponen(id) on delete cascade,
  no           smallint not null check (no > 0),
  pi           text,                    -- SO / performance indicator, mis. "g2, j1"
  clo          text,                    -- "CPMK-1: …"
  uraian       text not null,
  rubrik       text[],                  -- [Sangat baik 80–100, Baik 70–79, Cukup 60–69, Kurang <60]
  label_form   text,                    -- judul pertanyaan di Google Form (instansi)
  bobot        numeric(8,4) not null default 1 check (bobot > 0),
  unique (komponen_id, no)
);

create table if not exists sipintas.kp_kelompok (
  id               uuid primary key default gen_random_uuid(),
  periode_id       uuid not null references sipintas.kp_periode(id) on delete cascade,
  no               smallint not null check (no > 0),
  pembimbing_id    uuid references core.orang(id),          -- dosen pembimbing (penilai kedua komponen)
  instansi         text,
  alamat_instansi  text,
  tanggal_mulai    date,
  tanggal_selesai  date,
  judul_usulan     text,
  judul_realisasi  text,
  link_proposal    text check (link_proposal ~* '^https?://'),
  link_laporan     text check (link_laporan  ~* '^https?://'),
  link_poster      text check (link_poster   ~* '^https?://'),
  catatan          text,
  updated_at       timestamptz not null default now(),
  unique (periode_id, no),
  check (tanggal_selesai is null or tanggal_mulai is null or tanggal_selesai >= tanggal_mulai)
);
create index if not exists kp_kelompok_pembimbing on sipintas.kp_kelompok (pembimbing_id);

create table if not exists sipintas.kp_anggota (
  kelompok_id      uuid not null references sipintas.kp_kelompok(id) on delete cascade,
  mahasiswa_id     uuid not null references core.orang(id),
  periode_id       uuid not null references sipintas.kp_periode(id),   -- diisi trigger
  urutan           smallint,
  status           text not null default 'aktif' check (status in ('aktif','mundur')),
  keterangan       text,            -- kolom L sheet ("Pindah tempat KP", …)
  nilai_tercatat   numeric(6,2),    -- nilai akhir yang DILAPORKAN sheet (kolom AR, pembanding)
  huruf_tercatat   text,            -- kolom AS
  primary key (kelompok_id, mahasiswa_id),
  unique (periode_id, mahasiswa_id)
);
create index if not exists kp_anggota_mhs on sipintas.kp_anggota (mahasiswa_id);

-- Status per kelompok × komponen (penilainya selalu pembimbing kelompok / admin)
create table if not exists sipintas.kp_penilaian (
  id           uuid primary key default gen_random_uuid(),
  kelompok_id  uuid not null references sipintas.kp_kelompok(id) on delete cascade,
  komponen_id  integer not null references sipintas.kp_komponen(id) on delete cascade,
  tanggal      date,
  dikunci      boolean not null default false,
  dikirim_at   timestamptz,
  diisi_oleh   uuid references core.orang(id),
  sumber       text not null default 'sipintas' check (sumber in ('sipintas','admin','impor_sheet')),
  catatan      text,
  updated_at   timestamptz not null default now(),
  unique (kelompok_id, komponen_id)
);

create table if not exists sipintas.kp_nilai (
  penilaian_id  uuid not null references sipintas.kp_penilaian(id) on delete restrict,
  mahasiswa_id  uuid not null references core.orang(id),
  butir_id      integer not null references sipintas.kp_butir(id),
  skor          numeric(5,2) not null check (skor between 0 and 100),
  primary key (penilaian_id, mahasiswa_id, butir_id)
);
create index if not exists kp_nilai_mhs on sipintas.kp_nilai (mahasiswa_id);

-- Respons Google Form instansi (mentah). Dicocokkan ke mahasiswa lewat NIM/NIU.
create table if not exists sipintas.kp_respon_instansi (
  id                   uuid primary key default gen_random_uuid(),
  kunci                text not null unique,     -- sidik respons (waktu|email|nim) → cegah duplikat
  dikirim_at           timestamptz,              -- Timestamp Google Form
  email_penilai        text,
  nama_penilai         text,
  nim_teks             text not null,            -- NIM sebagaimana diketik di form
  nama_mahasiswa       text,
  mahasiswa_id         uuid references core.orang(id),
  pelaksanaan          text,
  judul_laporan        text,
  skor                 numeric[] not null,       -- skor asli form (urut butir instansi)
  keterampilan_khusus  text,
  saran                text,
  sumber               text not null default 'csv' check (sumber in ('csv','webhook','impor_sheet')),
  diterima_at          timestamptz not null default now(),
  check (cardinality(skor) between 1 and 30)
);
create index if not exists kp_respon_mhs on sipintas.kp_respon_instansi (mahasiswa_id);

-- Penilai instansi per mahasiswa (pengganti kolom AE/AF/AP sheet)
create table if not exists sipintas.kp_penilai_instansi (
  penilaian_id  uuid not null references sipintas.kp_penilaian(id) on delete cascade,
  mahasiswa_id  uuid not null references core.orang(id),
  nama          text,
  email         text check (email is null or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  jabatan       text,
  tanggal       date,
  link_bukti    text check (link_bukti ~* '^https?://'),
  respon_id     uuid references sipintas.kp_respon_instansi(id) on delete set null,
  catatan       text,
  primary key (penilaian_id, mahasiswa_id)
);

-- Token webhook Google Form (hanya hash yang disimpan)
create table if not exists private.kp_token_gform (
  id          smallint primary key default 1 check (id = 1),
  token_hash  text not null,
  dibuat_at   timestamptz not null default now(),
  dibuat_oleh text
);

-- ---------------------------------------------------------------------
-- 3. Fungsi bantu umum
-- ---------------------------------------------------------------------
create or replace function private.kp_hari_ini()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'Asia/Jakarta')::date
$$;

-- Tanggal dari teks: "2026-01-19", "19/01/2026", "19-1-2026", "19 Januari 2026", "1 Desember2025"
create or replace function private.kp_tanggal(p text)
returns date language plpgsql immutable set search_path = '' as $$
declare
  t text := lower(btrim(coalesce(p, '')));
  m text[];
  bln int;
begin
  if t = '' then return null; end if;
  if t ~ '^\d{4}-\d{1,2}-\d{1,2}$' then return t::date; end if;
  m := regexp_match(t, '^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$');
  if m is not null then return make_date(m[3]::int, m[2]::int, m[1]::int); end if;
  m := regexp_match(t, '^(\d{1,2})\s*([a-z]+)\.?\s*(\d{4})$');
  if m is not null then
    bln := case left(m[2], 3)
      when 'jan' then 1 when 'feb' then 2 when 'peb' then 2 when 'mar' then 3 when 'apr' then 4 when 'mei' then 5 when 'may' then 5
      when 'jun' then 6 when 'jul' then 7 when 'agu' then 8 when 'agt' then 8 when 'aug' then 8 when 'sep' then 9
      when 'okt' then 10 when 'oct' then 10 when 'nov' then 11 when 'nop' then 11 when 'des' then 12 when 'dec' then 12 end;
    if bln is not null then return make_date(m[3]::int, bln, m[1]::int); end if;
  end if;
  raise exception 'Tanggal "%" tidak dikenali (pakai 2026-01-19, 19/01/2026, atau 19 Januari 2026)', p using errcode = '22007';
exception when datetime_field_overflow or invalid_datetime_format then
  raise exception 'Tanggal "%" tidak valid', p using errcode = '22007';
end $$;

-- "19 Januari 2026 s.d. 19 Februari 2026" → {mulai, selesai}
create or replace function private.kp_rentang(p text)
returns date[] language plpgsql immutable set search_path = '' as $$
declare a text[];
begin
  if coalesce(btrim(p), '') = '' then return array[null, null]::date[]; end if;
  a := regexp_split_to_array(btrim(p), '\s*(s\.?\s?d\.?|s/d|sampai( dengan)?|–|—|\s-\s)\s*', 'i');
  if array_length(a, 1) <> 2 then
    raise exception 'Tanggal pelaksanaan "%" harus berbentuk "<mulai> s.d. <selesai>"', p using errcode = '22007';
  end if;
  return array[private.kp_tanggal(a[1]), private.kp_tanggal(a[2])];
end $$;

-- Cocokkan NIM yang diketik bebas (form instansi) → orang_id mahasiswa
create or replace function private.kp_cocok_nim(p text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare
  t text := upper(regexp_replace(coalesce(p, ''), '\s', '', 'g'));
  v uuid;
  v_niu text;
begin
  t := regexp_replace(t, '[\\.-]', '/', 'g');
  select m.orang_id into v from core.mahasiswa m where m.nim = t;
  if v is not null then return v; end if;
  v_niu := (regexp_match(t, '^[0-9]{2}/?([0-9]{6})'))[1];
  if v_niu is null then v_niu := (regexp_match(t, '^([0-9]{6})$'))[1]; end if;
  if v_niu is null then return null; end if;
  if (select count(*) from core.mahasiswa m where m.niu = v_niu) = 1 then
    select m.orang_id into v from core.mahasiswa m where m.niu = v_niu;
  end if;
  return v;   -- tidak ketemu / NIU ganda → null (tautkan manual)
end $$;

-- Penilai: kode dosen 3 huruf atau email dosen/tamu (sama dengan KK/PRGG)
create or replace function private.kp_cari_dosen(p_teks text)
returns uuid language sql stable security definer set search_path = '' as $$
  select private.kk_cari_penilai(p_teks)
$$;

-- ---------------------------------------------------------------------
-- 4. Trigger: konsistensi & periode terkunci
-- ---------------------------------------------------------------------
create or replace function private.kp_periode_kelompok(p_kelompok uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select k.periode_id from sipintas.kp_kelompok k where k.id = p_kelompok
$$;

create or replace function private.kp_periode_terkunci(p_periode uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select p.dikunci from sipintas.kp_periode p where p.id = p_periode), false)
$$;

create or replace function private.kp_cek_terbuka()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_per uuid; j jsonb := to_jsonb(coalesce(new, old));
begin
  if tg_table_name = 'kp_kelompok' then
    v_per := (j ->> 'periode_id')::uuid;
  elsif tg_table_name = 'kp_butir' then
    select k.periode_id into v_per from sipintas.kp_komponen k where k.id = (j ->> 'komponen_id')::int;
  elsif tg_table_name in ('kp_anggota', 'kp_penilaian') then
    v_per := private.kp_periode_kelompok((j ->> 'kelompok_id')::uuid);
  else  -- kp_nilai, kp_penilai_instansi
    select private.kp_periode_kelompok(p.kelompok_id) into v_per
    from sipintas.kp_penilaian p where p.id = (j ->> 'penilaian_id')::uuid;
  end if;
  if private.kp_periode_terkunci(v_per) and current_setting('mydtgd.kp_buka', true) is distinct from 'ya' then
    raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000';
  end if;
  return coalesce(new, old);
end $$;

create or replace function private.kp_isi_anggota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.periode_id := private.kp_periode_kelompok(new.kelompok_id);
  if not exists (select 1 from core.mahasiswa m where m.orang_id = new.mahasiswa_id) then
    raise exception 'Anggota kelompok harus mahasiswa terdaftar.' using errcode = '23514';
  end if;
  return new;
end $$;

create or replace function private.kp_cek_hapus_anggota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
             where p.kelompok_id = old.kelompok_id and n.mahasiswa_id = old.mahasiswa_id) then
    raise exception 'Mahasiswa ini sudah punya nilai di kelompok tersebut; ubah statusnya menjadi "mundur", jangan dihapus.'
      using errcode = '23503';
  end if;
  return old;
end $$;

create or replace function private.kp_cek_kelompok()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.pembimbing_id is not null and not exists (select 1 from core.dosen d where d.orang_id = new.pembimbing_id) then
    raise exception 'Pembimbing KP harus dosen terdaftar.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' and new.pembimbing_id is distinct from old.pembimbing_id
     and exists (select 1 from sipintas.kp_penilaian p where p.kelompok_id = new.id and p.dikunci) then
    raise exception 'Nilai kelompok ini sudah final; buka kunci dulu sebelum mengganti pembimbing.' using errcode = '55000';
  end if;
  return new;
end $$;

create or replace function private.kp_cek_penilaian()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from sipintas.kp_komponen k
                 where k.id = new.komponen_id and k.periode_id = private.kp_periode_kelompok(new.kelompok_id)) then
    raise exception 'Komponen tidak termasuk periode kelompok ini.' using errcode = '23514';
  end if;
  new.updated_at := now();
  return new;
end $$;

create or replace function private.kp_cek_nilai()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from sipintas.kp_butir b join sipintas.kp_penilaian p on p.komponen_id = b.komponen_id
                 where b.id = new.butir_id and p.id = new.penilaian_id) then
    raise exception 'Butir tidak termasuk komponen penilaian ini.' using errcode = '23514';
  end if;
  return new;
end $$;

drop trigger if exists trg_kp_anggota_isi on sipintas.kp_anggota;
create trigger trg_kp_anggota_isi before insert or update on sipintas.kp_anggota
  for each row execute function private.kp_isi_anggota();
drop trigger if exists trg_kp_anggota_hapus on sipintas.kp_anggota;
create trigger trg_kp_anggota_hapus before delete on sipintas.kp_anggota
  for each row execute function private.kp_cek_hapus_anggota();
drop trigger if exists trg_kp_kelompok_cek on sipintas.kp_kelompok;
create trigger trg_kp_kelompok_cek before insert or update on sipintas.kp_kelompok
  for each row execute function private.kp_cek_kelompok();
drop trigger if exists trg_kp_penilaian_cek on sipintas.kp_penilaian;
create trigger trg_kp_penilaian_cek before insert or update on sipintas.kp_penilaian
  for each row execute function private.kp_cek_penilaian();
drop trigger if exists trg_kp_nilai_cek on sipintas.kp_nilai;
create trigger trg_kp_nilai_cek before insert or update on sipintas.kp_nilai
  for each row execute function private.kp_cek_nilai();

do $$
declare t text;
begin
  foreach t in array array['kp_kelompok','kp_anggota','kp_penilaian','kp_nilai','kp_butir','kp_penilai_instansi'] loop
    execute format('drop trigger if exists trg_kp_terbuka on sipintas.%I', t);
    execute format('create trigger trg_kp_terbuka before insert or update or delete on sipintas.%I '
                   'for each row execute function private.kp_cek_terbuka()', t);
  end loop;
end $$;

drop trigger if exists trg_upd on sipintas.kp_periode;
create trigger trg_upd before update on sipintas.kp_periode  for each row execute function private.set_updated_at();
drop trigger if exists trg_upd on sipintas.kp_kelompok;
create trigger trg_upd before update on sipintas.kp_kelompok for each row execute function private.set_updated_at();

drop trigger if exists trg_audit on sipintas.kp_periode;
create trigger trg_audit after insert or update or delete on sipintas.kp_periode   for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kp_komponen;
create trigger trg_audit after insert or update or delete on sipintas.kp_komponen  for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kp_butir;
create trigger trg_audit after insert or update or delete on sipintas.kp_butir     for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kp_kelompok;
create trigger trg_audit after insert or update or delete on sipintas.kp_kelompok  for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kp_anggota;
create trigger trg_audit after insert or update or delete on sipintas.kp_anggota   for each row execute function private.catat_audit('kelompok_id');
drop trigger if exists trg_audit on sipintas.kp_penilaian;
create trigger trg_audit after insert or update or delete on sipintas.kp_penilaian for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kp_nilai;
create trigger trg_audit after insert or update or delete on sipintas.kp_nilai     for each row execute function private.catat_audit('penilaian_id');
drop trigger if exists trg_audit on sipintas.kp_penilai_instansi;
create trigger trg_audit after insert or update or delete on sipintas.kp_penilai_instansi for each row execute function private.catat_audit('penilaian_id');
drop trigger if exists trg_audit on sipintas.kp_respon_instansi;
create trigger trg_audit after insert or update or delete on sipintas.kp_respon_instansi for each row execute function private.catat_audit();

-- ---------------------------------------------------------------------
-- 5. Fungsi bantu keamanan
-- ---------------------------------------------------------------------
create or replace function private.kp_admin()
returns boolean language sql stable set search_path = '' as $$
  select private.admin_sipintas('kp')
$$;

create or replace function private.kp_pantau()
returns boolean language sql stable set search_path = '' as $$
  select private.pantau_sipintas('kp')
$$;

create or replace function private.kp_pembimbing_kelompok(p_kelompok uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.kp_kelompok k
                 where k.id = p_kelompok and k.pembimbing_id = private.orang_saya())
$$;

create or replace function private.kp_boleh_lihat_kelompok(p_kelompok uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.kp_pantau() or private.kp_pembimbing_kelompok(p_kelompok)
$$;

create or replace function private.kp_boleh_lihat_penilaian(p_penilaian uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.kp_pantau()
      or exists (select 1 from sipintas.kp_penilaian p join sipintas.kp_kelompok k on k.id = p.kelompok_id
                 where p.id = p_penilaian and k.pembimbing_id = private.orang_saya())
$$;

-- Respons form: pemantau/admin KP, atau pembimbing mahasiswa itu (anggota aktif kelompoknya)
create or replace function private.kp_boleh_lihat_respon(p_mhs uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.kp_pantau()
      or (p_mhs is not null and exists (
            select 1 from sipintas.kp_anggota a join sipintas.kp_kelompok k on k.id = a.kelompok_id
            where a.mahasiswa_id = p_mhs and k.pembimbing_id = private.orang_saya()))
$$;

-- Nama/NIM mahasiswa boleh dilihat pembimbing KP-nya (versi KK + PRGG + KP)
create or replace function private.boleh_lihat_orang(p_orang uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_orang = private.orang_saya()
      or (private.orang_saya() is not null and (
            exists (select 1 from core.dosen  d where d.orang_id = p_orang)
         or exists (select 1 from core.tendik t where t.orang_id = p_orang)
         or exists (select 1 from core.tamu   g where g.orang_id = p_orang)
         or exists (select 1 from core.thl    h where h.orang_id = p_orang)))
      or private.bisa_lihat_semua('sipintas')
      or exists (select 1 from sipintas.tugas_akhir t
                 where t.mahasiswa_id = p_orang and private.terlibat_ta(t.id))
      or exists (select 1 from sipintas.kk_anggota a
                 where a.mahasiswa_id = p_orang and private.kk_penilai_kelompok(a.kelompok_id))
      or exists (select 1 from sipintas.prgg_anggota a
                 where a.mahasiswa_id = p_orang and private.prgg_penilai_kelompok(a.kelompok_id))
      or exists (select 1 from sipintas.kp_anggota a
                 where a.mahasiswa_id = p_orang and private.kp_pembimbing_kelompok(a.kelompok_id))
$$;

-- Profil & hak saya (versi + kp)
create or replace function sipintas.saya()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.orang_saya() is null then null else jsonb_build_object(
    'orang_id',   o.id,
    'email',      o.email,
    'nama',       o.nama,
    'nama_gelar', coalesce(d.nama_gelar, g.nama_gelar),
    'jenis',      to_jsonb(private.jenis_saya()),
    'tamu',       'tamu' = any (private.jenis_saya()),
    'instansi',   g.instansi,
    'superadmin', private.is_superadmin(),
    'akses', jsonb_build_object(
       'skripsi',   private.level_sipintas('skripsi'),
       'tesis',     private.level_sipintas('tesis'),
       'disertasi', private.level_sipintas('disertasi'),
       'kk',        private.level_sipintas('kk'),
       'kp',        private.level_sipintas('kp'),
       'prgg',      private.level_sipintas('prgg'))
  ) end
  from core.orang o
  left join core.dosen d on d.orang_id = o.id
  left join core.tamu g  on g.orang_id = o.id
  where o.id = private.orang_saya()
$$;

-- Setiap kelompok otomatis punya baris status untuk tiap komponen periodenya
create or replace function private.kp_buat_penilaian()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into sipintas.kp_penilaian (kelompok_id, komponen_id)
  select new.id, k.id from sipintas.kp_komponen k where k.periode_id = new.periode_id
  on conflict (kelompok_id, komponen_id) do nothing;
  return null;
end $$;
drop trigger if exists trg_kp_kelompok_penilaian on sipintas.kp_kelompok;
create trigger trg_kp_kelompok_penilaian after insert on sipintas.kp_kelompok
  for each row execute function private.kp_buat_penilaian();

-- ---------------------------------------------------------------------
-- 6. View (security_invoker: RLS tetap berlaku)
-- ---------------------------------------------------------------------
create or replace view sipintas.v_kp_komponen with (security_invoker = true) as
select k.id, k.periode_id, k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, k.skala_respon, k.dibuka, k.petunjuk,
       (select count(*) from sipintas.kp_butir b where b.komponen_id = k.id)::int as jumlah_butir,
       (select sum(x.bobot) from sipintas.kp_komponen x where x.periode_id = k.periode_id) as total_bobot_periode
from sipintas.kp_komponen k;

create or replace view sipintas.v_kp_anggota with (security_invoker = true) as
select a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.instansi, a.mahasiswa_id, m.nim, m.niu, o.nama, o.email,
       a.urutan, a.status, a.keterangan, a.nilai_tercatat, a.huruf_tercatat
from sipintas.kp_anggota a
join sipintas.kp_kelompok kl on kl.id = a.kelompok_id
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id;

create or replace view sipintas.v_kp_penilaian with (security_invoker = true) as
select p.id, kl.periode_id, p.kelompok_id, kl.no as kelompok_no, kl.instansi,
       p.komponen_id, k.kode as komponen_kode, k.nama as komponen_nama, k.urutan as komponen_urutan,
       k.peran_penilai, k.dibuka, k.bobot,
       kl.pembimbing_id, coalesce(d.nama_gelar, o.nama) as pembimbing_nama, d.kode_dosen as pembimbing_kode,
       p.tanggal, p.dikunci, p.dikirim_at, p.diisi_oleh, p.sumber, p.catatan, p.updated_at,
       (select count(*) from sipintas.kp_anggota a where a.kelompok_id = p.kelompok_id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.kp_butir b where b.komponen_id = k.id)::int as jumlah_butir,
       (select count(*) from sipintas.kp_nilai n
          join sipintas.kp_anggota a on a.kelompok_id = p.kelompok_id and a.mahasiswa_id = n.mahasiswa_id and a.status = 'aktif'
         where n.penilaian_id = p.id)::int as jumlah_terisi,
       case when p.dikunci then 'final'
            when exists (select 1 from sipintas.kp_nilai n where n.penilaian_id = p.id) then 'draf'
            else 'belum' end as status
from sipintas.kp_penilaian p
join sipintas.kp_kelompok kl on kl.id = p.kelompok_id
join sipintas.kp_komponen k on k.id = p.komponen_id
left join core.orang o on o.id = kl.pembimbing_id
left join core.dosen d on d.orang_id = kl.pembimbing_id;

-- Respons form + mahasiswa & kelompok KP yang cocok
create or replace view sipintas.v_kp_respon with (security_invoker = true) as
select r.id, r.dikirim_at, r.email_penilai, r.nama_penilai, r.nim_teks, r.nama_mahasiswa, r.mahasiswa_id,
       m.nim, o.nama as nama_terdaftar, r.pelaksanaan, r.judul_laporan, r.skor, r.keterampilan_khusus, r.saran,
       r.sumber, r.diterima_at,
       a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.instansi,
       (select coalesce(d.nama_gelar, x.nama) from core.orang x left join core.dosen d on d.orang_id = x.id
         where x.id = kl.pembimbing_id) as pembimbing_nama,
       exists (select 1 from sipintas.kp_penilai_instansi pi where pi.respon_id = r.id) as dipakai
from sipintas.kp_respon_instansi r
left join core.mahasiswa m on m.orang_id = r.mahasiswa_id
left join core.orang o on o.id = r.mahasiswa_id
left join lateral (select a.* from sipintas.kp_anggota a join sipintas.kp_periode pr on pr.id = a.periode_id
                   where a.mahasiswa_id = r.mahasiswa_id
                   order by pr.dikunci, coalesce(pr.tanggal_mulai, pr.created_at::date) desc limit 1) a on true
left join sipintas.kp_kelompok kl on kl.id = a.kelompok_id;

-- Kelompok + pembimbing + status komponen (daftar admin, kartu dosen)
create or replace view sipintas.v_kp_kelompok with (security_invoker = true) as
select kl.id, kl.periode_id, kl.no, kl.pembimbing_id,
       coalesce(d.nama_gelar, o.nama) as pembimbing_nama, d.kode_dosen as pembimbing_kode, o.email as pembimbing_email,
       kl.instansi, kl.alamat_instansi, kl.tanggal_mulai, kl.tanggal_selesai,
       case when kl.tanggal_selesai is not null and kl.tanggal_mulai is not null
            then kl.tanggal_selesai - kl.tanggal_mulai + 1 end as durasi_hari,
       kl.judul_usulan, kl.judul_realisasi, kl.link_proposal, kl.link_laporan, kl.link_poster, kl.catatan, kl.updated_at,
       (select jsonb_agg(jsonb_build_object('penilaian_id', v.id, 'komponen', v.komponen_kode, 'nama', v.komponen_nama,
                                            'peran', v.peran_penilai, 'dibuka', v.dibuka, 'status', v.status,
                                            'tanggal', v.tanggal, 'terisi', v.jumlah_terisi,
                                            'perlu', v.jumlah_anggota * v.jumlah_butir) order by v.komponen_urutan)
          from sipintas.v_kp_penilaian v where v.kelompok_id = kl.id) as penilaian,
       (select count(*) from sipintas.kp_anggota a where a.kelompok_id = kl.id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.kp_anggota a where a.kelompok_id = kl.id and a.status = 'mundur')::int as jumlah_mundur,
       (select count(distinct a.mahasiswa_id) from sipintas.kp_anggota a
          join sipintas.kp_respon_instansi r on r.mahasiswa_id = a.mahasiswa_id
         where a.kelompok_id = kl.id and a.status = 'aktif')::int as jumlah_respon_form
from sipintas.kp_kelompok kl
left join core.orang o on o.id = kl.pembimbing_id
left join core.dosen d on d.orang_id = kl.pembimbing_id;

-- Kartu dashboard dosen: kelompok yang saya bimbing (minimal satu komponen dibuka)
create or replace view sipintas.v_kp_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       per.link_form_instansi,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama,
                                            'status', a.status, 'keterangan', a.keterangan,
                                            'respon_form', exists (select 1 from sipintas.kp_respon_instansi r
                                                                   where r.mahasiswa_id = a.mahasiswa_id))
                         order by a.urutan nulls last, o.nama)
          from sipintas.kp_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.id) as anggota
from sipintas.v_kp_kelompok v
join sipintas.kp_periode per on per.id = v.periode_id
where v.pembimbing_id = private.orang_saya()
  and exists (select 1 from sipintas.kp_komponen k where k.periode_id = v.periode_id and k.dibuka);

-- Nilai per mahasiswa per komponen
create or replace view sipintas.v_kp_nilai_komponen with (security_invoker = true) as
select a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id as komponen_id, k.kode as komponen_kode, k.bobot,
       p.id as penilaian_id, p.dikunci as final,
       count(n.skor)::int as terisi,
       (select count(*) from sipintas.kp_butir b where b.komponen_id = k.id)::int as jumlah_butir,
       round(sum(b.bobot * n.skor) / nullif(sum(b.bobot) filter (where n.skor is not null), 0), 2) as nilai,
       sum(b.bobot * n.skor) / nullif((select sum(x.bobot) from sipintas.kp_butir x where x.komponen_id = k.id), 0)
         * k.bobot / 100 as kontribusi
from sipintas.kp_anggota a
join sipintas.kp_komponen k on k.periode_id = a.periode_id
left join sipintas.kp_penilaian p on p.kelompok_id = a.kelompok_id and p.komponen_id = k.id
left join sipintas.kp_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
left join sipintas.kp_butir b on b.id = n.butir_id
group by a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id, k.kode, k.bobot, p.id, p.dikunci;

-- Rekap per mahasiswa (nilai akhir hanya bila semua komponen lengkap & anggota aktif)
create or replace view sipintas.v_kp_rekap with (security_invoker = true) as
with x as (
  select nk.periode_id, nk.kelompok_id, nk.mahasiswa_id,
         jsonb_object_agg(nk.komponen_kode, jsonb_build_object(
            'nilai', nk.nilai, 'kontribusi', round(nk.kontribusi, 4), 'terisi', nk.terisi,
            'jumlah_butir', nk.jumlah_butir, 'final', coalesce(nk.final, false))) as komponen,
         bool_and(nk.terisi = nk.jumlah_butir) as lengkap,
         bool_and(coalesce(nk.final, false)) as semua_final,
         sum(nk.kontribusi) as total
  from sipintas.v_kp_nilai_komponen nk
  group by nk.periode_id, nk.kelompok_id, nk.mahasiswa_id
)
select a.periode_id, a.kelompok_no, a.instansi, a.kelompok_id, a.mahasiswa_id, a.nim, a.nama, a.status, a.keterangan,
       kl.pembimbing_nama, kl.pembimbing_kode, kl.judul_realisasi, kl.tanggal_mulai, kl.tanggal_selesai,
       (select max(p.tanggal) from sipintas.kp_penilaian p where p.kelompok_id = a.kelompok_id) as tanggal_penilaian,
       x.komponen, x.lengkap and a.status = 'aktif' as lengkap, x.semua_final,
       case when x.lengkap and a.status = 'aktif' then round(x.total, 2) end as nilai_akhir,
       case when x.lengkap and a.status = 'aktif' then sipintas.huruf(x.total, 'kp') end as huruf,
       a.nilai_tercatat, a.huruf_tercatat,
       case when x.lengkap and a.status = 'aktif' and a.nilai_tercatat is not null then round(x.total, 2) - a.nilai_tercatat end as selisih_tercatat
from sipintas.v_kp_anggota a
join sipintas.v_kp_kelompok kl on kl.id = a.kelompok_id
join x on x.kelompok_id = a.kelompok_id and x.mahasiswa_id = a.mahasiswa_id;

-- Capaian per butir (CPMK/PI) per mahasiswa → untuk SIPORTO
create or replace view sipintas.v_kp_pi with (security_invoker = true) as
select a.periode_id, a.kelompok_id, a.mahasiswa_id, k.kode as komponen_kode, b.no as butir_no, b.pi, b.clo, n.skor
from sipintas.kp_anggota a
join sipintas.kp_penilaian p on p.kelompok_id = a.kelompok_id
join sipintas.kp_komponen k on k.id = p.komponen_id
join sipintas.kp_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
join sipintas.kp_butir b on b.id = n.butir_id
where a.status = 'aktif';

-- ---------------------------------------------------------------------
-- 7. RPC penilaian
-- ---------------------------------------------------------------------
-- Simpan draf / kirim final nilai satu kelompok untuk satu komponen.
--   p_skor    = { "<mahasiswa_id>": { "<butir_id>": 85, "<butir_id>": null, … }, … }   (null/"" = hapus)
--   p_penilai = (komponen instansi saja) { "<mahasiswa_id>": { "nama": "…", "email": "…", "jabatan": "…",
--               "tanggal": "2026-07-15", "link_bukti": "https://…", "respon_id": "<uuid>", "catatan": "…" } }
--               kunci yang dikirim menimpa nilai lama ("" = kosongkan).
--   p_final = true → semua anggota aktif × butir wajib terisi (instansi: + nama pembimbing instansi), lalu dikunci.
create or replace function sipintas.kp_kirim_nilai(
  p_penilaian_id uuid, p_skor jsonb, p_final boolean default false, p_tanggal date default null,
  p_penilai jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_admin boolean := private.kp_admin();
  v       record;
  m       record;
  b       record;
  f       record;
  v_mhs   uuid;
  v_butir integer;
  v_skor  numeric;
  v_kurang integer;
  v_teks  text;
begin
  if v_me is null then raise exception 'Belum login.' using errcode = '42501'; end if;

  select p.*, k.kode as komponen_kode, k.dibuka, k.periode_id, kl.pembimbing_id, per.dikunci as per_dikunci
    into v
  from sipintas.kp_penilaian p
  join sipintas.kp_komponen k on k.id = p.komponen_id
  join sipintas.kp_kelompok kl on kl.id = p.kelompok_id
  join sipintas.kp_periode per on per.id = k.periode_id
  where p.id = p_penilaian_id
  for update of p;
  if not found then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;

  if not v_admin then
    if v.pembimbing_id is distinct from v_me then
      raise exception 'Anda bukan dosen pembimbing kelompok ini.' using errcode = '42501';
    end if;
    if not v.dibuka then raise exception 'Penilaian komponen ini belum/tidak dibuka.' using errcode = '55000'; end if;
  end if;
  if v.per_dikunci then raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000'; end if;
  if v.dikunci then raise exception 'Nilai sudah final. Minta admin KP membuka kunci bila perlu diubah.' using errcode = '55000'; end if;
  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;
  if p_penilai is not null and (jsonb_typeof(p_penilai) <> 'object' or v.komponen_kode <> 'instansi') then
    raise exception 'Data pembimbing instansi hanya untuk komponen instansi.' using errcode = '22023';
  end if;

  for m in select key, value from jsonb_each(p_skor) loop
    begin v_mhs := m.key::uuid;
    exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
    if not exists (select 1 from sipintas.kp_anggota a
                   where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
      raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
    end if;
    if jsonb_typeof(m.value) <> 'object' then raise exception 'Format skor tidak valid.' using errcode = '22023'; end if;
    for b in select key, value from jsonb_each(m.value) loop
      begin v_butir := b.key::integer;
      exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.kp_butir x where x.id = v_butir and x.komponen_id = v.komponen_id) then
        raise exception 'Butir % bukan bagian rubrik komponen ini.', b.key using errcode = '22023';
      end if;
      if b.value is null or jsonb_typeof(b.value) = 'null' or (jsonb_typeof(b.value) = 'string' and btrim(b.value #>> '{}') = '') then
        delete from sipintas.kp_nilai n where n.penilaian_id = v.id and n.mahasiswa_id = v_mhs and n.butir_id = v_butir;
        continue;
      end if;
      begin v_skor := replace(b.value #>> '{}', ',', '.')::numeric;
      exception when others then raise exception 'Skor harus angka 0–100.' using errcode = '22023'; end;
      if v_skor < 0 or v_skor > 100 then raise exception 'Skor harus 0–100 (ditemukan %).', v_skor using errcode = '22023'; end if;
      insert into sipintas.kp_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
      values (v.id, v_mhs, v_butir, round(v_skor, 2))
      on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    end loop;
  end loop;

  -- Data pembimbing instansi per mahasiswa
  if p_penilai is not null then
    for m in select key, value from jsonb_each(p_penilai) loop
      begin v_mhs := m.key::uuid;
      exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.kp_anggota a
                     where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
        raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
      end if;
      if jsonb_typeof(m.value) <> 'object' then raise exception 'Format data pembimbing instansi tidak valid.' using errcode = '22023'; end if;
      insert into sipintas.kp_penilai_instansi (penilaian_id, mahasiswa_id) values (v.id, v_mhs)
      on conflict (penilaian_id, mahasiswa_id) do nothing;
      for f in select key, value #>> '{}' as val from jsonb_each(m.value) loop
        v_teks := nullif(btrim(coalesce(f.val, '')), '');
        case f.key
          when 'nama'    then update sipintas.kp_penilai_instansi set nama = v_teks where penilaian_id = v.id and mahasiswa_id = v_mhs;
          when 'jabatan' then update sipintas.kp_penilai_instansi set jabatan = v_teks where penilaian_id = v.id and mahasiswa_id = v_mhs;
          when 'catatan' then update sipintas.kp_penilai_instansi set catatan = v_teks where penilaian_id = v.id and mahasiswa_id = v_mhs;
          when 'email' then
            if v_teks is not null and lower(v_teks) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
              raise exception 'Email pembimbing instansi "%" tidak valid.', v_teks using errcode = '22023';
            end if;
            update sipintas.kp_penilai_instansi set email = lower(v_teks) where penilaian_id = v.id and mahasiswa_id = v_mhs;
          when 'tanggal' then
            update sipintas.kp_penilai_instansi set tanggal = private.kp_tanggal(v_teks) where penilaian_id = v.id and mahasiswa_id = v_mhs;
          when 'link_bukti' then
            if v_teks is not null and v_teks !~* '^https?://' then
              raise exception 'Tautan bukti harus diawali http:// atau https://' using errcode = '22023';
            end if;
            update sipintas.kp_penilai_instansi set link_bukti = v_teks where penilaian_id = v.id and mahasiswa_id = v_mhs;
          when 'respon_id' then
            if v_teks is not null and not exists (select 1 from sipintas.kp_respon_instansi r
                                                  where r.id = v_teks::uuid and r.mahasiswa_id = v_mhs) then
              raise exception 'Respons Google Form tidak cocok dengan mahasiswa ini.' using errcode = '22023';
            end if;
            update sipintas.kp_penilai_instansi set respon_id = v_teks::uuid where penilaian_id = v.id and mahasiswa_id = v_mhs;
          else
            raise exception 'Kolom pembimbing instansi "%" tidak dikenal.', f.key using errcode = '22023';
        end case;
      end loop;
    end loop;
  end if;

  if p_final then
    select count(*) into v_kurang
    from sipintas.kp_anggota a
    cross join sipintas.kp_butir bt
    where a.kelompok_id = v.kelompok_id and a.status = 'aktif' and bt.komponen_id = v.komponen_id
      and not exists (select 1 from sipintas.kp_nilai n
                      where n.penilaian_id = v.id and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bt.id);
    if v_kurang > 0 then
      raise exception 'Masih ada % skor kosong. Lengkapi semua butir untuk semua anggota sebelum mengirim.', v_kurang
        using errcode = '22023';
    end if;
    if v.komponen_kode = 'instansi' and exists (
         select 1 from sipintas.kp_anggota a
         where a.kelompok_id = v.kelompok_id and a.status = 'aktif'
           and not exists (select 1 from sipintas.kp_penilai_instansi pi
                           where pi.penilaian_id = v.id and pi.mahasiswa_id = a.mahasiswa_id and pi.nama is not null)) then
      raise exception 'Nama pembimbing instansi wajib diisi untuk setiap mahasiswa sebelum mengirim.' using errcode = '22023';
    end if;
  end if;

  update sipintas.kp_penilaian set
    dikunci    = p_final,
    dikirim_at = case when p_final then now() else dikirim_at end,
    tanggal    = case when p_final then coalesce(p_tanggal, tanggal, private.kp_hari_ini()) else coalesce(p_tanggal, tanggal) end,
    diisi_oleh = v_me,
    sumber     = case when v.pembimbing_id = v_me then 'sipintas' else 'admin' end
  where id = v.id;

  return (select to_jsonb(x) from sipintas.v_kp_penilaian x where x.id = v.id);
end $$;

-- Respons Google Form untuk anggota aktif sebuah kelompok, skor sudah dikonversi ke 0–100
-- dan dipetakan ke butir komponen instansi. Dipakai tombol "Muat dari Google Form".
create or replace function sipintas.kp_respon_kelompok(p_kelompok_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_kom record;
begin
  if not private.kp_boleh_lihat_kelompok(p_kelompok_id) then
    raise exception 'Tidak berhak melihat kelompok ini.' using errcode = '42501';
  end if;
  select k.* into v_kom from sipintas.kp_komponen k join sipintas.kp_kelompok kl on kl.periode_id = k.periode_id
  where kl.id = p_kelompok_id and k.kode = 'instansi';
  if not found then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama,
             'respon', coalesce((
               select jsonb_agg(jsonb_build_object(
                        'id', r.id, 'dikirim_at', r.dikirim_at, 'nama_penilai', r.nama_penilai,
                        'email_penilai', r.email_penilai, 'pelaksanaan', r.pelaksanaan, 'judul_laporan', r.judul_laporan,
                        'keterampilan_khusus', r.keterampilan_khusus, 'saran', r.saran, 'skor_asli', to_jsonb(r.skor),
                        'skor', (select jsonb_object_agg(b.id, round(r.skor[b.no] * 100 / v_kom.skala_respon, 2))
                                   from sipintas.kp_butir b where b.komponen_id = v_kom.id and b.no <= cardinality(r.skor)
                                    and r.skor[b.no] is not null),
                        'lengkap', cardinality(r.skor) >= (select count(*) from sipintas.kp_butir b where b.komponen_id = v_kom.id))
                      order by r.dikirim_at desc nulls last, r.diterima_at desc)
               from sipintas.kp_respon_instansi r where r.mahasiswa_id = a.mahasiswa_id), '[]'::jsonb))
           order by a.urutan nulls last, o.nama)
    from sipintas.kp_anggota a
    join core.orang o on o.id = a.mahasiswa_id
    join core.mahasiswa m on m.orang_id = a.mahasiswa_id
    where a.kelompok_id = p_kelompok_id and a.status = 'aktif'), '[]'::jsonb);
end $$;

create or replace function sipintas.kp_buka_kunci(p_penilaian_id uuid, p_alasan text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan wajib diisi.' using errcode = '22023'; end if;
  update sipintas.kp_penilaian
     set dikunci = false,
         catatan = concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI')
                             || ' buka kunci oleh ' || private.email_saya() || ': ' || btrim(p_alasan))
   where id = p_penilaian_id and dikunci;
  if not found then raise exception 'Penilaian tidak ditemukan atau belum final.' using errcode = 'P0002'; end if;
end $$;

create or replace function sipintas.kp_atur_komponen(p_komponen_id integer, p_dibuka boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  update sipintas.kp_komponen set dibuka = p_dibuka where id = p_komponen_id;
  if not found then raise exception 'Komponen tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

create or replace function sipintas.kp_kunci_periode(p_periode_id uuid, p_kunci boolean, p_alasan text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if not p_kunci and coalesce(btrim(p_alasan), '') = '' then
    raise exception 'Alasan wajib diisi untuk membuka periode.' using errcode = '22023';
  end if;
  update sipintas.kp_periode
     set dikunci = p_kunci,
         status  = case when p_kunci then 'selesai' else status end,
         catatan = case when p_alasan is null then catatan
                        else concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI')
                             || case when p_kunci then ' dikunci' else ' dibuka' end || ' oleh ' || private.email_saya() || ': ' || btrim(p_alasan)) end
   where id = p_periode_id;
  if not found then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Periode baru; komponen & rubrik disalin dari periode lain (default: periode terbaru)
create or replace function sipintas.kp_buat_periode(
  p_kode text, p_nama text, p_salin_dari uuid default null, p_semester text default null,
  p_tanggal_mulai date default null, p_tanggal_selesai date default null, p_link_form text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_src uuid := p_salin_dari; k record; v_kid integer;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  insert into sipintas.kp_periode (kode, nama, semester, tanggal_mulai, tanggal_selesai, link_form_instansi)
  values (btrim(p_kode), btrim(p_nama), p_semester, p_tanggal_mulai, p_tanggal_selesai, nullif(btrim(coalesce(p_link_form, '')), ''))
  returning id into v_id;
  if v_src is null then
    select p.id into v_src from sipintas.kp_periode p where p.id <> v_id
      and exists (select 1 from sipintas.kp_komponen x where x.periode_id = p.id)
    order by coalesce(p.tanggal_mulai, p.created_at::date) desc, p.created_at desc limit 1;
  end if;
  for k in select * from sipintas.kp_komponen where periode_id = v_src order by urutan loop
    insert into sipintas.kp_komponen (periode_id, kode, nama, urutan, bobot, peran_penilai, skala_respon, dibuka, petunjuk)
    values (v_id, k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, k.skala_respon, false, k.petunjuk)
    returning id into v_kid;
    insert into sipintas.kp_butir (komponen_id, no, pi, clo, uraian, rubrik, label_form, bobot)
    select v_kid, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.label_form, b.bobot from sipintas.kp_butir b where b.komponen_id = k.id;
  end loop;
  return v_id;
end $$;

-- Data kelompok: admin KP atau pembimbing kelompok itu.
--   p_data = { "instansi": "…", "alamat_instansi": "…", "tanggal_mulai": "2026-01-05", "tanggal_selesai": "…",
--              "judul_usulan": "…", "judul_realisasi": "…", "link_proposal": "https://…", "link_laporan": "…",
--              "link_poster": "…", "catatan": "…" (admin), "keterangan": { "<mahasiswa_id>": "…" } }
--   Kunci yang tidak dikirim tidak diubah; "" = kosongkan. Pembimbing diganti admin lewat tabel/CSV.
create or replace function sipintas.kp_simpan_kelompok(p_kelompok_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kol  text;
  v_admin boolean := private.kp_admin();
  m      record;
  d      jsonb := '{}';
begin
  if private.orang_saya() is null then raise exception 'Belum login.' using errcode = '42501'; end if;
  if not (v_admin or private.kp_pembimbing_kelompok(p_kelompok_id)) then
    raise exception 'Hanya admin KP atau dosen pembimbing kelompok ini.' using errcode = '42501';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for v_kol in select jsonb_object_keys(p_data) loop
    if v_kol not in ('instansi','alamat_instansi','tanggal_mulai','tanggal_selesai','judul_usulan','judul_realisasi',
                     'link_proposal','link_laporan','link_poster','catatan','keterangan') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_kol using errcode = '22023';
    end if;
    if v_kol = 'catatan' and not v_admin then raise exception 'Catatan kelompok hanya diubah admin KP.' using errcode = '42501'; end if;
    if v_kol <> 'keterangan' then
      d := d || jsonb_build_object(v_kol, nullif(btrim(coalesce(p_data ->> v_kol, '')), ''));
      if v_kol like 'link\_%' and d ->> v_kol is not null and d ->> v_kol !~* '^https?://' then
        raise exception 'Tautan % harus diawali http:// atau https://', v_kol using errcode = '22023';
      end if;
    end if;
  end loop;
  update sipintas.kp_kelompok k set
    instansi        = case when d ? 'instansi'        then d ->> 'instansi'        else k.instansi end,
    alamat_instansi = case when d ? 'alamat_instansi' then d ->> 'alamat_instansi' else k.alamat_instansi end,
    tanggal_mulai   = case when d ? 'tanggal_mulai'   then private.kp_tanggal(d ->> 'tanggal_mulai')   else k.tanggal_mulai end,
    tanggal_selesai = case when d ? 'tanggal_selesai' then private.kp_tanggal(d ->> 'tanggal_selesai') else k.tanggal_selesai end,
    judul_usulan    = case when d ? 'judul_usulan'    then d ->> 'judul_usulan'    else k.judul_usulan end,
    judul_realisasi = case when d ? 'judul_realisasi' then d ->> 'judul_realisasi' else k.judul_realisasi end,
    link_proposal   = case when d ? 'link_proposal'   then d ->> 'link_proposal'   else k.link_proposal end,
    link_laporan    = case when d ? 'link_laporan'    then d ->> 'link_laporan'    else k.link_laporan end,
    link_poster     = case when d ? 'link_poster'     then d ->> 'link_poster'     else k.link_poster end,
    catatan         = case when d ? 'catatan'         then d ->> 'catatan'         else k.catatan end
  where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if p_data ? 'keterangan' then
    if jsonb_typeof(p_data -> 'keterangan') <> 'object' then raise exception 'Format keterangan tidak valid.' using errcode = '22023'; end if;
    for m in select key, value #>> '{}' as val from jsonb_each(p_data -> 'keterangan') loop
      update sipintas.kp_anggota set keterangan = nullif(btrim(coalesce(m.val, '')), '')
       where kelompok_id = p_kelompok_id and mahasiswa_id = m.key::uuid;
      if not found then raise exception 'Mahasiswa % bukan anggota kelompok ini.', m.key using errcode = '22023'; end if;
    end loop;
  end if;
  return (select to_jsonb(x) from sipintas.v_kp_kelompok x where x.id = p_kelompok_id);
end $$;

-- ---------------------------------------------------------------------
-- 8. Impor kelompok dari CSV (frontend mengurai CSV "," / ";" / tab menjadi JSON).
--   p_baris = [ { "baris": 2, "kelompok": "1", "nim": "23/521212/TK/57490", "nama": "…", "email": "…",
--                 "pembimbing": "CLV", "instansi": "…", "alamat_instansi": "…",
--                 "tanggal_mulai": "2026-10-01", "tanggal_selesai": "2026-10-31"
--                 (atau "tanggal_pelaksanaan": "1 Oktober 2026 s.d. 31 Oktober 2026"),
--                 "judul_usulan": "…", "judul_realisasi": "…", "link_proposal": "https://…",
--                 "link_laporan": "…", "link_poster": "…", "keterangan": "…" }, … ]
--   Data kelompok (pembimbing, instansi, tanggal, judul, tautan) cukup di salah satu baris kelompok.
--   Kolom kosong = data lama dipertahankan. p_simpan = false → pratinjau saja.
--   p_ganti = true → anggota periode yang tidak ada di file dikeluarkan (atau "mundur" bila sudah bernilai).
-- ---------------------------------------------------------------------
create or replace function sipintas.kp_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c_teks    constant text[] := array['instansi','alamat_instansi','judul_usulan','judul_realisasi','link_proposal','link_laporan','link_poster'];
  c_link    constant text[] := array['link_proposal','link_laporan','link_poster'];
  r         jsonb;
  i         integer := 0;
  v_baris   integer;
  v_kel     integer;
  v_nim     text;
  v_nama    text;
  v_email   text;
  v_mhs     uuid;
  v_ada     record;
  v_teks    text;
  v_pen     uuid;
  v_kol     text;
  v_vals    text[];
  v_tgl     date[];
  galat     jsonb := '[]';
  warn      jsonb := '[]';
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0;
  n_pemb int := 0; n_respon int := 0;
  v_kid     uuid;
  g         record;
  tg        record;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kp_periode where id = p_periode_id) then
    raise exception 'Periode tidak ditemukan.' using errcode = 'P0002';
  end if;
  if private.kp_periode_terkunci(p_periode_id) then raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists kp_imp (
    baris int, kelompok int, nim text, nama text, email text, mahasiswa_id uuid,
    pembimbing uuid, mulai date, selesai date, data jsonb
  ) on commit drop;
  truncate pg_temp.kp_imp;

  -- ---- 1. Validasi per baris
  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    if jsonb_typeof(r) <> 'object' then
      galat := galat || jsonb_build_object('baris', i + 1, 'pesan', 'Baris tidak valid'); continue;
    end if;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1–999)', v_teks));
      continue;
    end if;
    v_kel := v_teks::int;
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 23/521212/TK/57490', r ->> 'nim'));
      continue;
    end if;
    if exists (select 1 from pg_temp.kp_imp t where t.nim = v_nim) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali di file', v_nim));
      continue;
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(r ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(r ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email "%s" tidak valid', v_email));
      continue;
    end if;
    select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
    if v_mhs is null then
      if v_nama is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s belum terdaftar; kolom nama wajib diisi', v_nim));
        continue;
      end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email %s sudah dipakai orang lain', v_email));
        continue;
      end if;
      -- NIM mirip (NIU sama, atau angkatan + nomor fakultas sama) → kemungkinan salah ketik
      v_teks := (select string_agg(m.nim, ', ') from core.mahasiswa m
                 where m.niu = split_part(v_nim, '/', 2)
                    or (split_part(m.nim, '/', 1) = split_part(v_nim, '/', 1) and split_part(m.nim, '/', 3) = split_part(v_nim, '/', 3)
                        and split_part(m.nim, '/', 4) = split_part(v_nim, '/', 4)));
      if v_teks is not null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan',
                   format('NIM %s belum terdaftar, tetapi mirip dengan %s — kemungkinan salah ketik NIM', v_nim, v_teks));
        continue;
      end if;
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Mahasiswa baru akan dibuat: %s – %s', v_nim, v_nama));
    elsif v_nama is not null and lower(v_nama) <> lower((select o.nama from core.orang o where o.id = v_mhs)) then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan',
                format('Nama di file "%s" berbeda dengan data "%s" (dipakai data yang ada)', v_nama, (select o.nama from core.orang o where o.id = v_mhs)));
    end if;
    -- pembimbing
    v_teks := nullif(btrim(coalesce(r ->> 'pembimbing', '')), '');
    v_pen := null;
    if v_teks is not null then
      v_pen := private.kp_cari_dosen(v_teks);
      if v_pen is null or not exists (select 1 from core.dosen d where d.orang_id = v_pen) then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Pembimbing "%s" tidak dikenal (pakai kode dosen 3 huruf atau email dosen)', v_teks));
        continue;
      end if;
    end if;
    -- tanggal
    begin
      if nullif(btrim(coalesce(r ->> 'tanggal_pelaksanaan', '')), '') is not null then
        v_tgl := private.kp_rentang(r ->> 'tanggal_pelaksanaan');
      else
        v_tgl := array[private.kp_tanggal(r ->> 'tanggal_mulai'), private.kp_tanggal(r ->> 'tanggal_selesai')];
      end if;
      if v_tgl[1] is not null and v_tgl[2] is not null and v_tgl[2] < v_tgl[1] then
        raise exception 'tanggal selesai (%) sebelum tanggal mulai (%)', v_tgl[2], v_tgl[1] using errcode = '22007';
      end if;
    exception when sqlstate '22007' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', sqlerrm);
      continue;
    end;
    -- tautan
    foreach v_kol in array c_link loop
      v_teks := nullif(btrim(coalesce(r ->> v_kol, '')), '');
      if v_teks is not null and v_teks !~* '^https?://' then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s "%s" harus diawali http:// atau https://', v_kol, v_teks));
      end if;
    end loop;
    insert into pg_temp.kp_imp values (v_baris, v_kel, v_nim, v_nama, v_email, v_mhs, v_pen, v_tgl[1], v_tgl[2], r);
  end loop;

  -- ---- 2. Validasi per kelompok
  for g in select distinct t.kelompok from pg_temp.kp_imp t order by 1 loop
    if (select count(distinct t.pembimbing) from pg_temp.kp_imp t where t.kelompok = g.kelompok) > 1 then
      galat := galat || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: pembimbing berbeda antar baris (satu kelompok satu pembimbing)', g.kelompok));
      continue;
    end if;
    foreach v_kol in array c_teks loop
      select array_agg(distinct btrim(t.data ->> v_kol)) into v_vals from pg_temp.kp_imp t
      where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.data ->> v_kol, '')), '') is not null;
      if coalesce(array_length(v_vals, 1), 0) > 1 then
        warn := warn || jsonb_build_object('baris', null, 'pesan',
                  format('Kelompok %s: %s berbeda antar baris; dipakai isian baris pertama', g.kelompok, v_kol));
      end if;
    end loop;
    if (select count(distinct (t.mulai, t.selesai)) from pg_temp.kp_imp t
        where t.kelompok = g.kelompok and (t.mulai is not null or t.selesai is not null)) > 1 then
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: tanggal pelaksanaan berbeda antar baris; dipakai baris pertama', g.kelompok));
    end if;
    v_pen := (select t.pembimbing from pg_temp.kp_imp t where t.kelompok = g.kelompok and t.pembimbing is not null limit 1);
    select kl.* into v_ada from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    if coalesce(v_pen, v_ada.pembimbing_id) is null then
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: dosen pembimbing belum ditentukan', g.kelompok));
    elsif v_ada.id is not null and v_pen is not null and v_ada.pembimbing_id is distinct from v_pen then
      if exists (select 1 from sipintas.kp_penilaian p where p.kelompok_id = v_ada.id and p.dikunci) then
        galat := galat || jsonb_build_object('baris', null, 'pesan',
                   format('Kelompok %s: pembimbing tidak bisa diganti karena nilainya sudah final (buka kunci dulu)', g.kelompok));
      elsif v_ada.pembimbing_id is not null then
        warn := warn || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: pembimbing diganti', g.kelompok));
      end if;
    end if;
  end loop;

  -- ---- 3. Pindah kelompok / keluar
  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.kp_imp t
           join sipintas.kp_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.kp_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
               join core.mahasiswa m on m.orang_id = n.mahasiswa_id
               where p.kelompok_id = g.kelompok_id and m.nim = g.nim) then
      galat := galat || jsonb_build_object('baris', g.baris, 'pesan',
                 format('%s sudah punya nilai di kelompok %s; tidak bisa dipindah ke kelompok %s', g.nim, g.no_lama, g.kelompok));
    else
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan', format('%s dipindah dari kelompok %s ke %s', g.nim, g.no_lama, g.kelompok));
    end if;
  end loop;

  if p_ganti then
    for g in select kl.no, m.nim,
                    exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kp_anggota a join sipintas.kp_kelompok kl on kl.id = a.kelompok_id
             join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kp_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan',
                format('%s (kelompok %s) tidak ada di file → %s', g.nim, g.no,
                       case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object(
         'baris', (select count(*) from pg_temp.kp_imp),
         'kelompok', (select count(distinct kelompok) from pg_temp.kp_imp),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.kp_imp t
                           where not exists (select 1 from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.kp_imp where mahasiswa_id is null)),
      'galat', galat, 'peringatan', warn);
  end if;

  -- ---- 4. Simpan kelompok (data kelompok dari baris pertama yang terisi)
  for g in select distinct t.kelompok from pg_temp.kp_imp t order by 1 loop
    select kl.id into v_kid from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    if v_kid is null then
      insert into sipintas.kp_kelompok (periode_id, no) values (p_periode_id, g.kelompok) returning id into v_kid;
      n_kel_baru := n_kel_baru + 1;
    end if;
    foreach v_kol in array c_teks loop
      v_teks := (select btrim(t.data ->> v_kol) from pg_temp.kp_imp t
                 where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.data ->> v_kol, '')), '') is not null
                 order by t.baris limit 1);
      if v_teks is not null then
        execute format('update sipintas.kp_kelompok set %I = $1 where id = $2 and %I is distinct from $1', v_kol, v_kol)
          using v_teks, v_kid;
      end if;
    end loop;
    select t.mulai, t.selesai into tg from pg_temp.kp_imp t
    where t.kelompok = g.kelompok and (t.mulai is not null or t.selesai is not null) order by t.baris limit 1;
    if found then
      -- satu UPDATE agar pemeriksaan selesai ≥ mulai memakai pasangan baru
      update sipintas.kp_kelompok set tanggal_mulai = coalesce(tg.mulai, tanggal_mulai), tanggal_selesai = coalesce(tg.selesai, tanggal_selesai) where id = v_kid;
    end if;
    v_pen := (select t.pembimbing from pg_temp.kp_imp t
              where t.kelompok = g.kelompok and t.pembimbing is not null order by t.baris limit 1);
    if v_pen is not null then
      update sipintas.kp_kelompok set pembimbing_id = v_pen where id = v_kid and pembimbing_id is distinct from v_pen;
      if found then n_pemb := n_pemb + 1; end if;
    end if;
  end loop;

  for g in select * from pg_temp.kp_imp t order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama, catatan) values (g.email, g.nama, 'Dibuat oleh impor kelompok KP')
      returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    select kl.id into v_kid from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    select a.* into v_ada from sipintas.kp_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kp_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      delete from sipintas.kp_anggota a where a.kelompok_id = v_ada.kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kp_anggota a where a.kelompok_id = v_kid));
      n_pindah := n_pindah + 1;
    elsif v_ada.status <> 'aktif' then
      update sipintas.kp_anggota set status = 'aktif' where kelompok_id = v_kid and mahasiswa_id = v_mhs;
    end if;
    v_teks := nullif(btrim(coalesce(g.data ->> 'keterangan', '')), '');
    if v_teks is not null then
      update sipintas.kp_anggota set keterangan = v_teks where kelompok_id = v_kid and mahasiswa_id = v_mhs;
    end if;
    update pg_temp.kp_imp set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;

  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kp_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kp_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      if g.ada_nilai then
        update sipintas.kp_anggota set status = 'mundur' where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id and status <> 'mundur';
        n_mundur := n_mundur + 1;
      else
        delete from sipintas.kp_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;

  -- respons form yang belum cocok mungkin kini cocok (mahasiswa baru)
  update sipintas.kp_respon_instansi r set mahasiswa_id = private.kp_cocok_nim(r.nim_teks)
   where r.mahasiswa_id is null and private.kp_cocok_nim(r.nim_teks) is not null;
  get diagnostics n_respon = row_count;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kp_imp), 'kelompok', (select count(distinct kelompok) from pg_temp.kp_imp),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur, 'pembimbing_berubah', n_pemb, 'respon_form_tercocok', n_respon),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------------
-- 9. Respons Google Form pembimbing instansi
-- ---------------------------------------------------------------------
-- Waktu dari Google Form/Sheets: ISO 8601, atau "11/19/2026 14:52:19" (M/D/Y; D/M/Y bila angka pertama > 12), WIB
create or replace function private.kp_waktu(p text)
returns timestamptz language plpgsql stable set search_path = '' as $$
declare t text := btrim(coalesce(p, '')); m text[];
begin
  if t = '' then return null; end if;
  if t ~ '^\d{4}-\d{2}-\d{2}' then return t::timestamptz; end if;
  m := regexp_match(t, '^(\d{1,2})/(\d{1,2})/(\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$');
  if m is null then raise exception 'Waktu "%" tidak dikenali', p using errcode = '22007'; end if;
  return make_timestamptz(m[3]::int,
                          case when m[1]::int > 12 then m[2]::int else m[1]::int end,
                          case when m[1]::int > 12 then m[1]::int else m[2]::int end,
                          coalesce(m[4], '0')::int, coalesce(m[5], '0')::int, coalesce(m[6], '0')::double precision,
                          'Asia/Jakarta');
exception when datetime_field_overflow or invalid_datetime_format then
  raise exception 'Waktu "%" tidak valid', p using errcode = '22007';
end $$;

-- Simpan satu respons (dipakai unggah CSV & webhook). Mengembalikan {status: baru|ada|galat, pesan, cocok}.
--   r = { "waktu": "…", "email": "…", "nama_penilai": "…", "nim": "…", "nama": "…", "pelaksanaan": "…",
--         "judul_laporan": "…", "skor": [9, 8, …] (atau "s1": 9, "s2": 8, …), "keterampilan_khusus": "…", "saran": "…" }
create or replace function private.kp_simpan_respon(r jsonb, p_sumber text, p_simpan boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_waktu timestamptz;
  v_nim   text;
  v_email text;
  v_skor  numeric[] := '{}';
  v_x     text;
  v_n     numeric;
  v_kunci text;
  v_mhs   uuid;
  v_id    uuid;
  j       int;
begin
  if r is null or jsonb_typeof(r) <> 'object' then return jsonb_build_object('status', 'galat', 'pesan', 'Baris tidak valid'); end if;
  begin v_waktu := private.kp_waktu(r ->> 'waktu');
  exception when sqlstate '22007' then return jsonb_build_object('status', 'galat', 'pesan', sqlerrm); end;
  v_nim := nullif(btrim(coalesce(r ->> 'nim', '')), '');
  if v_nim is null then return jsonb_build_object('status', 'galat', 'pesan', 'NIM kosong'); end if;
  if length(v_nim) > 60 then return jsonb_build_object('status', 'galat', 'pesan', 'NIM terlalu panjang'); end if;
  v_email := nullif(lower(btrim(coalesce(r ->> 'email', ''))), '');
  -- skor: array "skor" atau kolom s1..s30
  if jsonb_typeof(r -> 'skor') = 'array' then
    for v_x in select jsonb_array_elements_text(r -> 'skor') loop
      v_x := nullif(btrim(replace(coalesce(v_x, ''), ',', '.')), '');
      begin v_n := v_x::numeric; exception when others then
        return jsonb_build_object('status', 'galat', 'pesan', format('Skor "%s" bukan angka', v_x)); end;
      v_skor := v_skor || v_n;
    end loop;
  else
    for j in 1..30 loop
      exit when not (r ? ('s' || j));
      v_x := nullif(btrim(replace(coalesce(r ->> ('s' || j), ''), ',', '.')), '');
      begin v_n := v_x::numeric; exception when others then
        return jsonb_build_object('status', 'galat', 'pesan', format('Skor butir %s "%s" bukan angka', j, v_x)); end;
      v_skor := v_skor || v_n;
    end loop;
  end if;
  if cardinality(v_skor) = 0 or cardinality(v_skor) > 30 then
    return jsonb_build_object('status', 'galat', 'pesan', 'Skor butir tidak ditemukan');
  end if;
  if exists (select 1 from unnest(v_skor) x where x < 0 or x > 100) then
    return jsonb_build_object('status', 'galat', 'pesan', 'Skor harus 0–100');
  end if;
  v_mhs := private.kp_cocok_nim(v_nim);
  v_kunci := md5(coalesce(v_waktu::text, array_to_string(v_skor, ',')) || '|' || coalesce(v_email, '') || '|'
                 || upper(regexp_replace(v_nim, '\s', '', 'g')));
  if exists (select 1 from sipintas.kp_respon_instansi x where x.kunci = v_kunci) then
    return jsonb_build_object('status', 'ada', 'cocok', v_mhs is not null);
  end if;
  if p_simpan then
    insert into sipintas.kp_respon_instansi (kunci, dikirim_at, email_penilai, nama_penilai, nim_teks, nama_mahasiswa, mahasiswa_id,
                                             pelaksanaan, judul_laporan, skor, keterampilan_khusus, saran, sumber)
    values (v_kunci, v_waktu, v_email, nullif(btrim(r ->> 'nama_penilai'), ''), v_nim, nullif(btrim(r ->> 'nama'), ''), v_mhs,
            nullif(btrim(r ->> 'pelaksanaan'), ''), nullif(btrim(r ->> 'judul_laporan'), ''), v_skor,
            nullif(btrim(r ->> 'keterampilan_khusus'), ''), nullif(btrim(r ->> 'saran'), ''), p_sumber)
    returning id into v_id;
  end if;
  return jsonb_build_object('status', 'baru', 'id', v_id, 'cocok', v_mhs is not null,
                            'nim', (select m.nim from core.mahasiswa m where m.orang_id = v_mhs));
end $$;

-- Unggah CSV respons (ekspor tab "Form Responses 1"). Admin KP. p_simpan = false → pratinjau.
create or replace function sipintas.kp_impor_respon(p_baris jsonb, p_simpan boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; i int := 0; h jsonb;
  galat jsonb := '[]'; warn jsonb := '[]';
  n_baru int := 0; n_ada int := 0; n_cocok int := 0;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;
  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    h := private.kp_simpan_respon(r, 'csv', p_simpan);
    case h ->> 'status'
      when 'galat' then galat := galat || jsonb_build_object('baris', coalesce((r ->> 'baris')::int, i + 1), 'pesan', h ->> 'pesan');
      when 'ada'   then n_ada := n_ada + 1;
      else
        n_baru := n_baru + 1;
        if (h ->> 'cocok')::boolean then n_cocok := n_cocok + 1;
        else warn := warn || jsonb_build_object('baris', coalesce((r ->> 'baris')::int, i + 1),
                       'pesan', format('NIM "%s" (%s) tidak cocok dengan mahasiswa terdaftar; tautkan manual di daftar respons', r ->> 'nim', r ->> 'nama'));
        end if;
    end case;
  end loop;
  return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', p_simpan,
    'ringkasan', jsonb_build_object('baris', i, 'baru', n_baru, 'sudah_ada', n_ada, 'cocok', n_cocok, 'galat', jsonb_array_length(galat)),
    'galat', galat, 'peringatan', warn);
end $$;

-- Tautkan respons ke mahasiswa secara manual (NIM di form salah ketik). Admin KP.
create or replace function sipintas.kp_tautkan_respon(p_respon_id uuid, p_nim text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mhs uuid;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if nullif(btrim(coalesce(p_nim, '')), '') is not null then
    select m.orang_id into v_mhs from core.mahasiswa m where m.nim = upper(regexp_replace(p_nim, '\s', '', 'g'));
    if v_mhs is null then raise exception 'NIM % tidak terdaftar.', p_nim using errcode = 'P0002'; end if;
  end if;
  update sipintas.kp_respon_instansi set mahasiswa_id = v_mhs where id = p_respon_id;
  if not found then raise exception 'Respons tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Token webhook baru (hanya ditampilkan sekali; token lama langsung tidak berlaku). Admin KP.
create or replace function sipintas.kp_buat_token_gform()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_token text;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  v_token := 'kp_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into private.kp_token_gform (id, token_hash, dibuat_at, dibuat_oleh)
  values (1, encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), now(), private.email_saya())
  on conflict (id) do update set token_hash = excluded.token_hash, dibuat_at = excluded.dibuat_at, dibuat_oleh = excluded.dibuat_oleh;
  return v_token;
end $$;

create or replace function sipintas.kp_status_token_gform()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.kp_admin() then
    coalesce((select jsonb_build_object('ada', true, 'dibuat_at', t.dibuat_at, 'dibuat_oleh', t.dibuat_oleh)
              from private.kp_token_gform t), jsonb_build_object('ada', false)) end
$$;

-- Webhook untuk Google Apps Script onFormSubmit (schema khusus `gerbang`, satu-satunya yang boleh dipanggil anon).
create schema if not exists gerbang;
comment on schema gerbang is 'Pintu masuk tanpa login (webhook) — hanya fungsi bertoken. Tambahkan ke Data API → Exposed schemas.';
revoke all on schema gerbang from public;
grant usage on schema gerbang to anon, authenticated, service_role;
alter default privileges in schema gerbang revoke execute on functions from public;

create or replace function gerbang.kp_respon_instansi(p_token text, p_respon jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_hash text; h jsonb;
begin
  select t.token_hash into v_hash from private.kp_token_gform t where t.id = 1;
  if v_hash is null or p_token is null or length(p_token) > 200
     or encode(sha256(convert_to(p_token, 'UTF8')), 'hex') <> v_hash then
    raise exception 'Token tidak valid.' using errcode = '42501';
  end if;
  if p_respon is null or length(p_respon::text) > 20000 then
    raise exception 'Data respons tidak valid.' using errcode = '22023';
  end if;
  h := private.kp_simpan_respon(p_respon, 'webhook', true);
  if h ->> 'status' = 'galat' then raise exception '%', h ->> 'pesan' using errcode = '22023'; end if;
  return jsonb_build_object('status', h ->> 'status', 'cocok', h -> 'cocok');
end $$;

-- ---------------------------------------------------------------------
-- 10. RLS + GRANT
-- ---------------------------------------------------------------------
alter table sipintas.kp_periode          enable row level security;
alter table sipintas.kp_komponen         enable row level security;
alter table sipintas.kp_butir            enable row level security;
alter table sipintas.kp_kelompok         enable row level security;
alter table sipintas.kp_anggota          enable row level security;
alter table sipintas.kp_penilaian        enable row level security;
alter table sipintas.kp_nilai            enable row level security;
alter table sipintas.kp_respon_instansi  enable row level security;
alter table sipintas.kp_penilai_instansi enable row level security;
alter table private.kp_token_gform       enable row level security;   -- tanpa policy: hanya fungsi definer

do $$
declare t text; p text;
begin
  foreach t in array array['kp_periode','kp_komponen','kp_butir','kp_kelompok','kp_anggota','kp_penilaian','kp_nilai',
                           'kp_respon_instansi','kp_penilai_instansi'] loop
    for p in select policyname from pg_policies where schemaname = 'sipintas' and tablename = t loop
      execute format('drop policy %I on sipintas.%I', p, t);
    end loop;
  end loop;
end $$;

-- Referensi: dibaca semua pengguna terdaftar
create policy kp_periode_baca  on sipintas.kp_periode  for select to authenticated using ((select private.orang_saya()) is not null);
create policy kp_komponen_baca on sipintas.kp_komponen for select to authenticated using ((select private.orang_saya()) is not null);
create policy kp_butir_baca    on sipintas.kp_butir    for select to authenticated using ((select private.orang_saya()) is not null);
create policy kp_periode_ubah  on sipintas.kp_periode  for update to authenticated
  using ((select private.kp_admin())) with check ((select private.kp_admin()));
-- Rubrik & bobot: superadmin saja
create policy kp_komponen_tulis on sipintas.kp_komponen for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));
create policy kp_butir_tulis    on sipintas.kp_butir    for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

-- Kelompok & anggota: pemantau/admin KP, atau dosen pembimbing kelompok itu
create policy kp_kelompok_baca  on sipintas.kp_kelompok for select to authenticated using (private.kp_boleh_lihat_kelompok(id));
create policy kp_kelompok_tulis on sipintas.kp_kelompok for all to authenticated
  using ((select private.kp_admin())) with check ((select private.kp_admin()));
create policy kp_anggota_baca   on sipintas.kp_anggota  for select to authenticated using (private.kp_boleh_lihat_kelompok(kelompok_id));
create policy kp_anggota_tulis  on sipintas.kp_anggota  for all to authenticated
  using ((select private.kp_admin())) with check ((select private.kp_admin()));

-- Status penilaian: pemantau/admin KP atau pembimbing kelompok; perubahan tanggal/catatan oleh admin
create policy kp_penilaian_baca  on sipintas.kp_penilaian for select to authenticated using (private.kp_boleh_lihat_kelompok(kelompok_id));
create policy kp_penilaian_tulis on sipintas.kp_penilaian for update to authenticated
  using ((select private.kp_admin())) with check ((select private.kp_admin()));

-- Skor & penilai instansi: baca terbatas, TIDAK ADA policy tulis (hanya lewat RPC)
create policy kp_nilai_baca on sipintas.kp_nilai for select to authenticated
  using (private.kp_boleh_lihat_penilaian(penilaian_id));
create policy kp_penilai_instansi_baca on sipintas.kp_penilai_instansi for select to authenticated
  using (private.kp_boleh_lihat_penilaian(penilaian_id));

-- Respons Google Form: pemantau/admin KP, atau pembimbing mahasiswa tsb.; admin boleh menghapus (spam/ganda)
create policy kp_respon_baca  on sipintas.kp_respon_instansi for select to authenticated using (private.kp_boleh_lihat_respon(mahasiswa_id));
create policy kp_respon_hapus on sipintas.kp_respon_instansi for delete to authenticated using ((select private.kp_admin()));

revoke all on sipintas.kp_periode, sipintas.kp_komponen, sipintas.kp_butir, sipintas.kp_kelompok, sipintas.kp_anggota,
  sipintas.kp_penilaian, sipintas.kp_nilai, sipintas.kp_respon_instansi, sipintas.kp_penilai_instansi from public, anon, authenticated;
revoke all on private.kp_token_gform from public, anon, authenticated;
grant select on sipintas.kp_periode, sipintas.kp_komponen, sipintas.kp_butir, sipintas.kp_kelompok, sipintas.kp_anggota,
  sipintas.kp_penilaian, sipintas.kp_nilai, sipintas.kp_respon_instansi, sipintas.kp_penilai_instansi to authenticated;
grant update (nama, semester, tanggal_mulai, tanggal_selesai, status, link_form_instansi, catatan) on sipintas.kp_periode to authenticated;
grant insert, update, delete on sipintas.kp_komponen, sipintas.kp_butir to authenticated;                  -- RLS: superadmin
grant insert (periode_id, no, pembimbing_id, instansi, alamat_instansi, tanggal_mulai, tanggal_selesai, judul_usulan, judul_realisasi,
              link_proposal, link_laporan, link_poster, catatan),
      update (no, pembimbing_id, instansi, alamat_instansi, tanggal_mulai, tanggal_selesai, judul_usulan, judul_realisasi,
              link_proposal, link_laporan, link_poster, catatan),
      delete on sipintas.kp_kelompok to authenticated;                                                         -- RLS: admin KP
grant insert (kelompok_id, mahasiswa_id, urutan, status, keterangan),
      update (urutan, status, keterangan), delete on sipintas.kp_anggota to authenticated;                  -- RLS: admin KP
grant update (tanggal, catatan) on sipintas.kp_penilaian to authenticated;                                -- RLS: admin KP
grant delete on sipintas.kp_respon_instansi to authenticated;                                              -- RLS: admin KP
grant select on sipintas.v_kp_komponen, sipintas.v_kp_anggota, sipintas.v_kp_penilaian, sipintas.v_kp_respon,
  sipintas.v_kp_kelompok, sipintas.v_kp_kartu, sipintas.v_kp_nilai_komponen, sipintas.v_kp_rekap, sipintas.v_kp_pi to authenticated;
grant all on sipintas.kp_periode, sipintas.kp_komponen, sipintas.kp_butir, sipintas.kp_kelompok, sipintas.kp_anggota,
  sipintas.kp_penilaian, sipintas.kp_nilai, sipintas.kp_respon_instansi, sipintas.kp_penilai_instansi to service_role;

revoke execute on function
  sipintas.kp_kirim_nilai(uuid, jsonb, boolean, date, jsonb), sipintas.kp_respon_kelompok(uuid),
  sipintas.kp_buka_kunci(uuid, text), sipintas.kp_atur_komponen(integer, boolean),
  sipintas.kp_kunci_periode(uuid, boolean, text), sipintas.kp_buat_periode(text, text, uuid, text, date, date, text),
  sipintas.kp_simpan_kelompok(uuid, jsonb), sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean),
  sipintas.kp_impor_respon(jsonb, boolean), sipintas.kp_tautkan_respon(uuid, text),
  sipintas.kp_buat_token_gform(), sipintas.kp_status_token_gform()
from public, anon;
grant execute on function
  sipintas.kp_kirim_nilai(uuid, jsonb, boolean, date, jsonb), sipintas.kp_respon_kelompok(uuid),
  sipintas.kp_buka_kunci(uuid, text), sipintas.kp_atur_komponen(integer, boolean),
  sipintas.kp_kunci_periode(uuid, boolean, text), sipintas.kp_buat_periode(text, text, uuid, text, date, date, text),
  sipintas.kp_simpan_kelompok(uuid, jsonb), sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean),
  sipintas.kp_impor_respon(jsonb, boolean), sipintas.kp_tautkan_respon(uuid, text),
  sipintas.kp_buat_token_gform(), sipintas.kp_status_token_gform()
to authenticated;
revoke execute on function gerbang.kp_respon_instansi(text, jsonb) from public;
grant execute on function gerbang.kp_respon_instansi(text, jsonb) to anon, authenticated, service_role;
revoke execute on all functions in schema private from public, anon;
grant execute on function
  private.kp_admin(), private.kp_pantau(), private.kp_pembimbing_kelompok(uuid), private.kp_boleh_lihat_kelompok(uuid),
  private.kp_boleh_lihat_penilaian(uuid), private.kp_boleh_lihat_respon(uuid), private.kp_periode_kelompok(uuid),
  private.kp_periode_terkunci(uuid), private.boleh_lihat_orang(uuid)
to authenticated;
grant execute on all functions in schema sipintas, private to service_role;

-- ---------------------------------------------------------------------
-- 11. Periode 2025/2026 + komponen + rubrik (formulir lama page_penilaiankp.html)
-- ---------------------------------------------------------------------
insert into sipintas.kp_periode (kode, nama, tanggal_mulai, tanggal_selesai, status, sumber, catatan)
values ('2025/2026', 'Kerja Praktik 2025/2026', '2025-11-28', '2026-07-20', 'berjalan', 'impor_sheet',
        'Diimpor dari spreadsheet "Penilaian KP" (Sheet2), angkatan 2022. Pelaksanaan KP 28 Nov 2025 – 20 Jul 2026.')
on conflict (kode) do nothing;

do $$
declare v_per uuid := (select id from sipintas.kp_periode where kode = '2025/2026'); v_p int; v_i int;
begin
  if exists (select 1 from sipintas.kp_komponen where periode_id = v_per) then return; end if;
  insert into sipintas.kp_komponen (periode_id, kode, nama, urutan, bobot, peran_penilai, skala_respon, petunjuk) values
    (v_per, 'pembimbing', 'Penilaian Dosen Pembimbing', 1, 60, 'Dosen Pembimbing', 100,
     'Skor 0–100 per mahasiswa untuk setiap CPMK.')
    returning id into v_p;
  insert into sipintas.kp_komponen (periode_id, kode, nama, urutan, bobot, peran_penilai, skala_respon, petunjuk) values
    (v_per, 'instansi', 'Penilaian Pembimbing Instansi', 2, 40, 'Pembimbing Instansi KP', 10,
     'Diisi pembimbing lapangan lewat Google Form (skala 1–10, dikonversi ×10) atau dari dokumen penilaian instansi (0–100). '
     || 'Dosen pembimbing memeriksa lalu mengirimkan.')
    returning id into v_i;
  insert into sipintas.kp_butir (komponen_id, no, pi, clo, uraian, rubrik, label_form)
  select v_p, v.* from (values
    (1, 'g2, j1', 'CPMK-1', 'Mahasiswa mampu membuat proposal sesuai topik yang diambil', array['Menghasilkan proposal KP yang mengkaji topik komtemporer , sangat terkait dengan bidang geodesi menggunakan Bahasa Indonesia yang baik dan benar', 'Menghasilkan proposal KP, tetapi topik KP sudah relatif komtemporer di bidang geodesi dan geomatika, dan menggunakan bahasa Indonesia yang baik', 'Menghasilkan proposal KP, tetapi topik KP sudah relatif tidak komtemporer di bidang geodesi dan geomatika', 'Tidak mampu membuat/ menghasilkan Proposal KP'], null),
    (2, 'e1', 'CPMK-2', 'Mahasiswa mampu membuat perencanaan, aplikasi teori dalam pekerjaan', array['Laporan KP mencerminkan mahasiswa mampu merencanakan, merumuskan masalah, mengaplikasikan teori dan praktek dan menyelesaikan permasalahan dalam pekerjaan terkait geospasial dengan sangat baik', 'Laporan KP mencerminkan mahasiswa mampu merencanakan, merumuskan masalah, mengaplikasikan teori dan praktek dan menyelesaikan permasalahan pekerjaan terkait geospasial dengan baik', 'Dalam laporan KP tercermin mahasiswa mampu merencanakan, merumuskan masalah, mengaplikasikan teori dan praktek dan menyelesaikan permasalahan dalam pekerjaan terkait geospasial dengan sederhana', 'Tidak mampu membuat/ menghasilkan Laporan KP'], null),
    (3, 'e3', 'CPMK-3', 'Mahasiswa mampu melakukan analisis hasil pekerjaan', array['Dalam laporan KP dan wawancara tercermin mahasiswa mampu menganalisis penyelesaian masalah/pekerjaan dan justifikasi hasilnya dengan sangat baik', 'Dalam laporan KP dan wawancara tercermin mahasiswa mampu menganalisis penyelesaian masalah/pekerjaan dan justifikasi hasilnya dengan hasil baik', 'Dalam laporan KP dan wawancara tercermin mahasiswa mampu menganalisis penyelesaian masalah/pekerjaan dan justifikasi hasilnya dengan hasil cukup', 'Dalam laporan KP dan wawancara, hasil KP tidak dibahas dan dianalisis'], null),
    (4, 'g2', 'CPMK-4', 'Mahasiswa mampu membuat laporan tulis sesuai pekerjaan', array['Mahasiswa mampu membuat laporan tertulis KP dengan cakupan bahasan yang komprehensif dan menggunakan Bahasa Indonesia yang baik dan benar', 'Mahasiswa mampu membuat laporan tertulis KP dengan cakupan bahasan yang komprehensif dan menggunakan Bahasa Indonesia yang baik', 'Mahasiswa mampu membuat laporan tertulis KP dengan cakupan bahasan yang cukup dan menggunakan Bahasa Indonesia yang baik', 'Tidak mampu membuat/ menghasilkan Laporan KP'], null),
    (5, 'd1', 'CPMK-5', 'Komunikasi dan networking', array['Mahasiswa memiliki kemampuan yang sangat baik untuk berkomunikasi dalam tim dan networking dengan instansi tempat melaksanakan KP atau institusi terkait dengan geospasial', 'Mahasiswa memiliki kemampuan untuk berkomunikasi dalam tim dan networking dengan instansi tempat melaksanakan KP atau institusi terkait dengan geospasial', 'Mahasiswa memiliki salah satu saja dari kemampuan untuk berkomunikasi dalam tim atau networking dengan instansi tempat melaksanakan KP atau institusi terkait dengan geospasial', 'Mahasiswa tidak bisa bekerja dalam Tim, berkomunikasi dengan pegawai tempat KP'], null),
    (6, 'k1', 'CPMK-6', 'Mahasiswa mampu beradaptasi di dunia kerja, profesional, kerja tim, disiplin', array['Mahasiswa mempunyai kemampuan beradaptasi di dunia kerja, bekerja profesional secara individu maupun tim, disiplin dan bertanggung jawab terhadap jadwal dan hasil yang dicapai', 'Mahasiswa mempunyai kemampuan beradaptasi di dunia kerja, bekerja secara individu maupun tim, baik dalam aspek disiplin dan bertanggung jawab terhadap skedule dan hasil yang dicapai', 'Mahasiswa mempunyai kemampuan beradaptasi di dunia kerja, bekerja secara individu maupun tim, cukup disiplin dan cukup bertanggung jawab terhadap skedule dan hasil yang dicapai', 'Mahasiswa tidak bisa beradaptasi dengan tempat KP, bekerja secara profesional, disiplin, dan bertang-gung jawab'], null)
  ) as v(no, pi, clo, uraian, rubrik, label_form);
  insert into sipintas.kp_butir (komponen_id, no, pi, clo, uraian, rubrik, label_form)
  select v_i, v.* from (values
    (1, 'd', 'CPMK-1', 'Etos Kerja, kerajinan, dan kedisiplinan', array['Tiga komponen yaitu: Etos kerja, kerajinan, dan kedisiplinan sangat baik', 'Tiga komponen yaitu: Etos kerja, kerajinan, dan kedisiplinan bernilai baik', 'Dua komponen dari aspek: etos kerja, kerajinan, dan kedisiplinan yang baik', 'Etos kerja rendah, kerajinan, dan kedisiplinan kurang baik'], 'Materi Penilaian: Kerajinan, kedisiplinan'),
    (2, 'i', 'CPMK-2', 'Daya tangkap terhadap pekerjaan', array['Cepat dan responsif dalam memahami permasalahan', 'Mampu memahami permasalahan dengan cukup cepat, tetapi kurang responsif.', 'Mampu memahami permasalahan, tetapi lambat', 'Tidak mampu memahami permasalahan'], 'Materi Penilaian: Daya tangkap terhadap pekerjaan'),
    (3, 'e', 'CPMK-3', 'Kemampuan menyelesaikan pekerjaan/Responsi', array['Cepat menyelesaikan semua pekerjaan (100%) dengan hasil baik', 'Hanya mampu menyelesaikan sekitar 70 - ≤ 100 % dari semua pekerjaan', 'Hanya mampu menyelesaikan sekitar 60 – ≤ 70 % dari semua pekerjaan', 'Tidak mampu menyelesaikan pekerjaan'], 'Materi Penilaian: Kemampuan menyelesaikan pekerjaan'),
    (4, 'f', 'CPMK-4', 'Tanggung jawab terhadap pekerjaan', array['Bertanggung jawah terhadap semua (100%) yang ditugaskan dan dikerjakan', 'Bertanggung jawah 70 - ≤ 100 % dari yang ditugaskan dan dikerjakan', 'Bertanggung jawah 60 - ≤ 70 % dari yang ditugaskan dan dikerjakan', 'Tidak mau bertanggung jawah terhadap semua yang ditugaskan dan dikerjakan'], 'Materi Penilaian: Tanggung jawab terhadap pekerjaan'),
    (5, 'g', 'CPMK-5', 'Hubungan terhadap rekan kerja dan masyarakat', array['Sangat baik berinteraksi dengan rekan kerja dan pihak lain (tempat KP)', 'Berinteraksi baik dengan rekan kerja dan pihak lain (misal tempat KP)', 'Berinteraksi baik dengan salah satu dari rekan kerja atau pihak lain', 'Tidak baik berinteraksi dengan rekan kerja dan/atau pihak lain'], 'Materi Penilaian: Hubungan terhadap masyarakat'),
    (6, 'g', 'CPMK-6', 'Akhlak/ kelakuan', array['Berkelakuan baik dan mampu membawa diri', 'Berkelakuan cukup baik dan mampu membawa diri', 'Berkelakuan cukup baik.', 'Berkelakuan kurang baik dan pernah memciptakan suasana kerja tidak baik (trouble maker)'], 'Materi Penilaian: Akhlak/Perilaku'),
    (7, 'e', 'CPMK-7', 'Kepercayaan Diri', array['Sangat percaya diri', 'Percaya diri', 'Cukup percaya diri', 'Tidak percaya diri'], 'Materi Penilaian: Kepercayaan diri'),
    (8, 'k', 'CPMK-8', 'Ketrampilan', array['Sangat Terampil', 'Trampil', 'Cukup trampil', 'Tidak Terampil, tidak mampu mengerjakan'], 'Materi Penilaian: Keterampilan')
  ) as v(no, pi, clo, uraian, rubrik, label_form);
end $$;

-- Pemeriksaan: total bobot 100; 6 + 8 butir
select p.kode, sum(k.bobot) as total_bobot,
       string_agg(k.kode || ':' || (select count(*) from sipintas.kp_butir b where b.komponen_id = k.id), ', ' order by k.urutan) as butir
from sipintas.kp_periode p join sipintas.kp_komponen k on k.periode_id = p.id group by p.id, p.kode;

-- ---------------------------------------------------------------------
-- 12. Akses awal (USULAN — konfirmasi Calvin)
--    admin KP (entry data) = sigitm@ (sudah admin KK & PRGG) → cakupan + 'kp'
--    pemantau KP           = cecep.pratama@ (sudah pemantau skripsi, KK, PRGG) → cakupan + 'kp'
-- ---------------------------------------------------------------------
update core.akses a
   set cakupan = a.cakupan || '{kp}'::text[],
       peran_khusus = concat_ws(' & ', a.peran_khusus, 'tendik entry data KP')
  from core.orang o
 where o.id = a.orang_id and a.aplikasi_id = 'sipintas' and o.email = 'sigitm@ugm.ac.id'
   and a.level = 'admin' and a.cakupan is not null and not ('kp' = any (a.cakupan));
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, cakupan, catatan)
select o.id, 'sipintas', 'admin', 'tendik entry data KP', '{kp}', 'Migrasi KP 20 Nov 2026'
from core.orang o where o.email = 'sigitm@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do nothing;

update core.akses a
   set cakupan = a.cakupan || '{kp}'::text[],
       peran_khusus = concat_ws(' & ', a.peran_khusus, 'pemantau KP')
  from core.orang o
 where o.id = a.orang_id and a.aplikasi_id = 'sipintas' and o.email = 'cecep.pratama@ugm.ac.id'
   and a.level = 'pemantau' and a.cakupan is not null and not ('kp' = any (a.cakupan));
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, cakupan, catatan)
select o.id, 'sipintas', 'pemantau', 'pemantau KP', '{kp}', 'Migrasi KP 20 Nov 2026'
from core.orang o where o.email = 'cecep.pratama@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do nothing;

select o.email, a.level, a.cakupan from core.akses a join core.orang o on o.id = a.orang_id
 where a.aplikasi_id = 'sipintas' and (a.cakupan is null or 'kp' = any (a.cakupan)) order by 2, 1;
