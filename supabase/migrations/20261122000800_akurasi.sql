-- =====================================================================
-- MyDTGD v2.0 — AKURASI (22 Nov 2026)
-- Sistem Informasi Prediksi, Simulasi, dan Manajemen Indikator Kurikulum
--
-- Pengganti 3 spreadsheet + 3 GAS (Database Akurasi, Status Akreditasi, Transaksi AKURASI)
-- dan login sendiri AKURASI (spreadsheet "Autentifikasi AKURASI").
--
-- * Master instrumen: akurasi.lamtek (sheet LAMTEK_Sarjana/Magister/Doktor, satu tabel, kolom jenjang)
--   dan akurasi.iabee (sheet IABEE). Kolom spreadsheet O–R disimpan apa adanya:
--     O Bobot           → bobot (nilai PENUH hasil rumus, bukan tampilan 2 desimal) + bobot_rumus (teks rumus asli)
--     P Var_Kuantitatif → var_kuantitatif text[]
--     Q Rumus_Indikator → rumus_indikator (badan fungsi JavaScript, dijalankan di browser: new Function("variabel", …))
--     R Rumus_Kriteria  → rumus_kriteria (aritmetika simbol I/II/III; dibatasi CHECK hanya angka, simbol & operator)
--   Kolom J (No_Tabel_LKPS) / G (Referensi_Tabel_Suplemen) → referensi: teks "label|url, label|url" apa adanya
--   (tautan spreadsheet/Google Doc di Drive resmi Departemen).
-- * akurasi.relasi (sheet IABEExLAMTEK): grup relasi lintas instrumen (Manajemen Komponen).
-- * akurasi.tautan_bukti (sheet Link_Prioritas), akurasi.status_akreditasi (spreadsheet Status Akreditasi),
--   akurasi.simulasi (spreadsheet Transaksi AKURASI; Data_Detail JSON → detail jsonb).
--
-- Hak akses (keputusan Calvin 22 Nov 2026):
--   * Baca + simulasi: semua dosen (core.aplikasi 'akurasi' akses_dasar = {dosen}) + pengecualian core.akses.
--   * Manajemen Komponen (buat/ubah/hapus grup relasi, prioritas), tautan data bukti, status akreditasi:
--     HANYA admin aplikasi 'akurasi' atau superadmin — lewat RPC, diperiksa di database.
--   * Simulasi: siapa pun pengguna AKURASI boleh menyimpan; semua pengguna melihat riwayat (sama dengan sistem
--     lama, dipakai juga untuk "Tarik data LAMTEK" di simulator IABEE); hapus hanya pembuat atau admin.
--   * Teks master & rumus (lamtek/iabee) hanya diubah superadmin lewat SQL Editor: rumus_indikator adalah kode
--     JavaScript yang dijalankan di browser setiap pengguna, jadi TIDAK ada RPC untuk mengubahnya.
-- * Semua perubahan tercatat di core.audit_log.
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `akurasi`.
-- Jalankan SETELAH 20261122000700_dokumen_pemantau.sql. Aman dijalankan ulang.
-- =====================================================================

create schema if not exists akurasi;
comment on schema akurasi is 'AKURASI: master indikator LAMTEK & IABEE, relasi komponen, status akreditasi, simulasi.';

-- ---------------------------------------------------------------- tabel master
create table if not exists akurasi.lamtek (
  id                text primary key check (id ~ '^LAMTEK_S[123]_[0-9]{4}$'),
  jenjang           text not null check (jenjang in ('S1','S2','S3')),
  urutan            smallint not null,                       -- urutan baris di sheet (tampilan & pengelompokan)
  id_kriteria       text not null check (id_kriteria ~ '^[A-Za-z0-9_]{2,40}$'),
  no                smallint not null check (no between 1 and 999),
  kelompok          text not null,
  bagian            text,
  sub_bagian        text,
  kriteria          text not null,
  indikator         text not null,
  simbol            text check (simbol ~ '^[IVX]{1,6}$'),     -- I, II, III … (dipakai rumus_kriteria)
  referensi         text check (length(referensi) <= 4000),   -- kolom J: "label|url, label|url"
  deskripsi_skor_4  text,
  syarat_unggul     boolean not null default false,
  prioritas         boolean not null default false,          -- diubah admin (Manajemen Komponen)
  tipe              text not null check (tipe in ('Kualitatif','Kuantitatif')),
  bobot             numeric check (bobot >= 0),               -- kolom O, nilai penuh; hanya baris pertama tiap kriteria
  bobot_rumus       text,                                     -- kolom O, rumus asli spreadsheet (jejak audit)
  var_kuantitatif   text[] not null default '{}'
                    check (array_to_string(var_kuantitatif, ',') ~ '^([A-Za-z_][A-Za-z0-9_]*(,[A-Za-z_][A-Za-z0-9_]*)*)?$'),
  rumus_indikator   text,                                     -- kolom Q: badan fungsi JS (argumen `variabel`)
  rumus_kriteria    text check (rumus_kriteria ~ '^[IVX0-9+*/(). -]+$'),   -- kolom R: hanya simbol, angka, operator
  unique (jenjang, urutan),
  constraint lamtek_id_jenjang check (substr(id, 8, 2) = jenjang),
  constraint lamtek_kuantitatif_rumus check (tipe = 'Kualitatif' or rumus_indikator is not null)
);
create index if not exists lamtek_kriteria_idx on akurasi.lamtek (jenjang, id_kriteria);
comment on table akurasi.lamtek is 'Indikator LAMTEK S1/S2/S3 (sheet LAMTEK_*). Teks & rumus hanya diubah superadmin lewat SQL Editor.';
comment on column akurasi.lamtek.bobot is 'Bobot kriteria (kolom O) dengan presisi penuh hasil rumus; null pada indikator ke-2 dst. dalam satu kriteria.';
comment on column akurasi.lamtek.rumus_indikator is 'Badan fungsi JavaScript: new Function("variabel", rumus_indikator). Dijalankan di browser — ubah dengan hati-hati.';

create table if not exists akurasi.iabee (
  id                 text primary key check (id ~ '^IABEE_S1_[0-9]{4}$'),
  no_item            smallint not null unique,
  kriteria           text not null,
  sub_kriteria       text not null,
  sub_sub_kriteria   text,
  kriteria_evaluasi  text not null,
  referensi          text check (length(referensi) <= 4000),  -- kolom G: "label|url, label|url"
  bobot_perhatian    text check (bobot_perhatian in ('Tinggi','Sedang','Rendah'))   -- diubah admin
);
comment on table akurasi.iabee is 'Item evaluasi IABEE S1 (sheet IABEE). Teks hanya diubah superadmin lewat SQL Editor.';

-- ---------------------------------------------------------------- relasi lintas instrumen
create table if not exists akurasi.relasi (
  id             bigint generated by default as identity primary key,
  urutan         smallint not null default 0,
  topik          text not null check (length(btrim(topik)) between 2 and 200),
  iabee          text[] not null default '{}',
  lamtek_s1      text[] not null default '{}',
  lamtek_s2      text[] not null default '{}',
  lamtek_s3      text[] not null default '{}',
  tipe_dukungan  text not null default 'Kuantitatif' check (tipe_dukungan in ('Kuantitatif','Kualitatif','Campuran')),
  keterangan     text check (length(keterangan) <= 1000),
  dibuat_oleh    uuid references core.orang(id) on delete set null,
  diubah_oleh    uuid references core.orang(id) on delete set null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
comment on table akurasi.relasi is 'Grup relasi universal IABEE × LAMTEK (sheet IABEExLAMTEK). Diubah admin lewat akurasi.simpan_relasi.';

-- ---------------------------------------------------------------- data pendukung
create table if not exists akurasi.tautan_bukti (
  komponen_id  text primary key check (komponen_id ~ '^(LAMTEK_S[123]|IABEE_S1)_[0-9]{4}$'),
  url          text not null check (url ~ '^https://[^\s<>"]+$' and length(url) <= 2000),
  diubah_oleh  uuid references core.orang(id) on delete set null,
  updated_at   timestamptz not null default now()
);
comment on table akurasi.tautan_bukti is 'Tautan folder/berkas data bukti per komponen prioritas (sheet Link_Prioritas).';

create table if not exists akurasi.status_akreditasi (
  id                   bigint generated by default as identity primary key,
  urutan               smallint not null default 0,
  prodi                text not null check (prodi in ('S1','S2','S3')),
  lembaga              text not null check (lembaga in ('IABEE','LAM Teknik')),
  level                text not null check (level in ('Internasional','Nasional')),
  status               text not null check (length(btrim(status)) between 2 and 60),
  tanggal_diperoleh    date,
  tanggal_berakhir     date not null,
  sertifikat_drive_id  text check (sertifikat_drive_id ~ '^[A-Za-z0-9_-]{25,200}$'),
  diubah_oleh          uuid references core.orang(id) on delete set null,
  updated_at           timestamptz not null default now(),
  unique (prodi, lembaga),
  check (tanggal_diperoleh is null or tanggal_diperoleh <= tanggal_berakhir)
);
comment on table akurasi.status_akreditasi is 'Status/sertifikat akreditasi prodi (Beranda: sertifikat & hitung mundur). Berkas tetap di Google Drive.';

create table if not exists akurasi.simulasi (
  id             uuid primary key default gen_random_uuid(),
  kode           text not null unique check (kode ~ '^SIM-[0-9]{14}(-[0-9]{1,3})?$'),
  nama           text not null check (length(btrim(nama)) between 2 and 150),
  instrumen      text not null check (instrumen in ('LAMTEK','IABEE')),
  jenjang        text not null check (jenjang in ('S1','S2','S3')),
  total_skor     numeric(7,2),
  hasil          text check (length(hasil) <= 160),
  parameter      jsonb not null default '{}' check (jsonb_typeof(parameter) = 'object'),   -- NDTPS, NM global
  detail         jsonb not null check (jsonb_typeof(detail) = 'object'),
  dibuat_oleh    uuid references core.orang(id) on delete set null,
  email_pembuat  text,
  created_at     timestamptz not null default now(),
  constraint simulasi_iabee_s1 check (instrumen <> 'IABEE' or jenjang = 'S1')
);
create index if not exists simulasi_instrumen_idx on akurasi.simulasi (instrumen, jenjang, created_at desc);
comment on table akurasi.simulasi is 'Simulasi tersimpan (spreadsheet Transaksi AKURASI). detail = state per indikator (format lama dipertahankan).';

-- ---------------------------------------------------------------- trigger
drop trigger if exists trg_upd on akurasi.relasi;
create trigger trg_upd before update on akurasi.relasi for each row execute function private.set_updated_at();
drop trigger if exists trg_upd on akurasi.tautan_bukti;
create trigger trg_upd before update on akurasi.tautan_bukti for each row execute function private.set_updated_at();
drop trigger if exists trg_upd on akurasi.status_akreditasi;
create trigger trg_upd before update on akurasi.status_akreditasi for each row execute function private.set_updated_at();

drop trigger if exists trg_audit on akurasi.lamtek;
create trigger trg_audit after insert or update or delete on akurasi.lamtek for each row execute function private.catat_audit();
drop trigger if exists trg_audit on akurasi.iabee;
create trigger trg_audit after insert or update or delete on akurasi.iabee for each row execute function private.catat_audit();
drop trigger if exists trg_audit on akurasi.relasi;
create trigger trg_audit after insert or update or delete on akurasi.relasi for each row execute function private.catat_audit();
drop trigger if exists trg_audit on akurasi.tautan_bukti;
create trigger trg_audit after insert or update or delete on akurasi.tautan_bukti for each row execute function private.catat_audit('komponen_id');
drop trigger if exists trg_audit on akurasi.status_akreditasi;
create trigger trg_audit after insert or update or delete on akurasi.status_akreditasi for each row execute function private.catat_audit();
drop trigger if exists trg_audit on akurasi.simulasi;
create trigger trg_audit after insert or update or delete on akurasi.simulasi for each row execute function private.catat_audit();

-- ID di grup relasi harus ada di master instrumen yang sesuai (dan tidak ganda).
create or replace function private.aku_cek_relasi()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_salah text;
begin
  new.iabee     := coalesce(new.iabee, '{}');
  new.lamtek_s1 := coalesce(new.lamtek_s1, '{}');
  new.lamtek_s2 := coalesce(new.lamtek_s2, '{}');
  new.lamtek_s3 := coalesce(new.lamtek_s3, '{}');
  select string_agg(x, ', ') into v_salah from (
    select x from unnest(new.iabee) x where not exists (select 1 from akurasi.iabee i where i.id = x)
    union all select x from unnest(new.lamtek_s1) x where not exists (select 1 from akurasi.lamtek l where l.id = x and l.jenjang = 'S1')
    union all select x from unnest(new.lamtek_s2) x where not exists (select 1 from akurasi.lamtek l where l.id = x and l.jenjang = 'S2')
    union all select x from unnest(new.lamtek_s3) x where not exists (select 1 from akurasi.lamtek l where l.id = x and l.jenjang = 'S3')
  ) s;
  if v_salah is not null then
    raise exception 'ID komponen tidak dikenal untuk kolomnya: %', v_salah using errcode = '23503';
  end if;
  if cardinality(new.iabee) <> (select count(distinct x) from unnest(new.iabee) x)
     or cardinality(new.lamtek_s1) <> (select count(distinct x) from unnest(new.lamtek_s1) x)
     or cardinality(new.lamtek_s2) <> (select count(distinct x) from unnest(new.lamtek_s2) x)
     or cardinality(new.lamtek_s3) <> (select count(distinct x) from unnest(new.lamtek_s3) x) then
    raise exception 'Komponen yang sama tidak boleh dimasukkan dua kali dalam satu grup.';
  end if;
  return new;
end $$;
drop trigger if exists trg_cek on akurasi.relasi;
create trigger trg_cek before insert or update on akurasi.relasi for each row execute function private.aku_cek_relasi();

-- ---------------------------------------------------------------- akses aplikasi
-- Keputusan 22 Nov 2026: semua dosen bisa membuka AKURASI & melakukan simulasi (sebelumnya akses dasar kosong).
update core.aplikasi set akses_dasar = array['dosen'] where id = 'akurasi' and not (akses_dasar @> array['dosen']);

-- Admin AKURASI: dosen yang berstatus "Admin" di spreadsheet "Autentifikasi AKURASI" lama. Tiga THL di daftar lama
-- (krishna.dut2002@, natasha.dev2003@, muhammad.rakha1803@) sengaja TIDAK dijadikan admin (sama dengan Dokumen Geodesi).
-- Calvin = superadmin (otomatis admin). Email yang belum ada di core.orang dilewati (lihat NOTICE).
do $$
declare r record;
begin
  for r in select * from (values ('cecep.pratama@ugm.ac.id'), ('hilmiyatiulinnuha01@mail.ugm.ac.id'),
                                 ('mohamad.bagas.s@mail.ugm.ac.id')) v(email) loop
    if exists (select 1 from core.orang o where o.email = r.email) then
      insert into core.akses (orang_id, aplikasi_id, level, catatan)
      select o.id, 'akurasi', 'admin', 'Admin AKURASI (dari Autentifikasi AKURASI lama, 22 Nov 2026)'
      from core.orang o where o.email = r.email
      on conflict (orang_id, aplikasi_id) do nothing;
    else
      raise notice 'AKURASI: % belum ada di core.orang — akses admin dilewati.', r.email;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- fungsi bantu (private)
create or replace function private.aku_level()
returns text language sql stable security definer set search_path = '' as $$
  select private.level_akses('akurasi')
$$;
create or replace function private.aku_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('akurasi') in ('pengguna','pemantau','admin','superadmin'), false)
$$;
create or replace function private.aku_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('akurasi') in ('admin','superadmin'), false)
$$;

-- ---------------------------------------------------------------- RLS + grant
alter table akurasi.lamtek            enable row level security;
alter table akurasi.iabee             enable row level security;
alter table akurasi.relasi            enable row level security;
alter table akurasi.tautan_bukti      enable row level security;
alter table akurasi.status_akreditasi enable row level security;
alter table akurasi.simulasi          enable row level security;

do $$
declare t text;
begin
  foreach t in array array['lamtek','iabee','relasi','tautan_bukti','status_akreditasi','simulasi'] loop
    execute format('drop policy if exists baca on akurasi.%I', t);
    execute format('create policy baca on akurasi.%I for select to authenticated using ((select private.aku_boleh()))', t);
  end loop;
end $$;

revoke all on schema akurasi from public, anon;
revoke all on all tables in schema akurasi from public, anon, authenticated;
revoke all on all functions in schema akurasi from public, anon, authenticated;
alter default privileges in schema akurasi revoke execute on functions from public;
alter default privileges in schema akurasi revoke all on tables from anon, authenticated;
grant usage on schema akurasi to authenticated;
grant select on akurasi.lamtek, akurasi.iabee, akurasi.relasi, akurasi.tautan_bukti,
  akurasi.status_akreditasi, akurasi.simulasi to authenticated;          -- tulis hanya lewat RPC
revoke all on function private.aku_level(), private.aku_boleh(), private.aku_admin(), private.aku_cek_relasi() from public, anon;
grant execute on function private.aku_level(), private.aku_boleh(), private.aku_admin() to authenticated;

-- ---------------------------------------------------------------- RPC
-- Profil & hak pengguna untuk AKURASI; null bila tidak punya akses.
create or replace function akurasi.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null then return null; end if;
  v_lvl := private.aku_level();
  if v_lvl is null or v_lvl = 'cabut' then return null; end if;
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'jenis', to_jsonb(private.jenis_saya()), 'level', v_lvl,
      'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin')
    from core.orang o left join core.dosen d on d.orang_id = o.id
    where o.id = v_id);
end $$;

-- Versi data relasi (untuk mencegah dua admin saling menimpa): berubah setiap ada tambah/ubah/hapus grup.
create or replace function akurasi.versi_relasi()
returns text language sql stable security definer set search_path = '' as $$
  select case when private.aku_boleh()
    then md5(coalesce(string_agg(r.id::text || '@' || r.updated_at::text, ',' order by r.id), '')) end
  from akurasi.relasi r
$$;

-- Simpan seluruh matriks relasi (perilaku lama "Simpan Relasi": menimpa semua grup).
-- p = [{id|null, topik, iabee[], lamtek_s1[], lamtek_s2[], lamtek_s3[], tipe_dukungan, keterangan}, …] berurutan.
-- Grup yang tidak ada di p dihapus. p_versi = hasil akurasi.versi_relasi() saat data dimuat (null = lewati cek).
create or replace function akurasi.simpan_relasi(p jsonb, p_versi text default null)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_el    jsonb;
  v_i     int := 0;
  v_id    bigint;
  v_ids   bigint[] := '{}';
  v_topik text;
  v_tipe  text;
  v_versi text;
begin
  if not private.aku_admin() then
    raise exception 'Hanya admin AKURASI yang dapat mengubah relasi komponen.' using errcode = '42501';
  end if;
  if jsonb_typeof(p) is distinct from 'array' then raise exception 'Data relasi harus berupa daftar grup.'; end if;
  if jsonb_array_length(p) > 300 then raise exception 'Terlalu banyak grup (maksimal 300).'; end if;
  perform pg_advisory_xact_lock(hashtext('akurasi.relasi'));
  if p_versi is not null then
    select md5(coalesce(string_agg(r.id::text || '@' || r.updated_at::text, ',' order by r.id), '')) into v_versi from akurasi.relasi r;
    if v_versi <> p_versi then
      raise exception 'Relasi sudah diubah admin lain sejak halaman ini dibuka. Muat ulang halaman lalu ulangi perubahan Anda.'
        using errcode = '40001';
    end if;
  end if;

  for v_el in select value from jsonb_array_elements(p) loop
    v_i := v_i + 1;
    v_topik := btrim(coalesce(v_el ->> 'topik', ''));
    if length(v_topik) < 2 then raise exception 'Topik grup ke-% wajib diisi (minimal 2 karakter).', v_i; end if;
    v_tipe := coalesce(nullif(btrim(v_el ->> 'tipe_dukungan'), ''), 'Kuantitatif');
    v_id := nullif(v_el ->> 'id', '')::bigint;
    if v_id is not null and exists (select 1 from akurasi.relasi where id = v_id) then
      update akurasi.relasi set
        urutan = v_i, topik = v_topik, tipe_dukungan = v_tipe, keterangan = nullif(btrim(v_el ->> 'keterangan'), ''),
        iabee     = array(select jsonb_array_elements_text(coalesce(v_el -> 'iabee', '[]'))),
        lamtek_s1 = array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s1', '[]'))),
        lamtek_s2 = array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s2', '[]'))),
        lamtek_s3 = array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s3', '[]'))),
        diubah_oleh = v_me
      where id = v_id
        and (urutan, topik, tipe_dukungan, keterangan, iabee, lamtek_s1, lamtek_s2, lamtek_s3) is distinct from
            (v_i::smallint, v_topik, v_tipe, nullif(btrim(v_el ->> 'keterangan'), ''),
             array(select jsonb_array_elements_text(coalesce(v_el -> 'iabee', '[]'))),
             array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s1', '[]'))),
             array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s2', '[]'))),
             array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s3', '[]'))));
    else
      insert into akurasi.relasi (urutan, topik, tipe_dukungan, keterangan, iabee, lamtek_s1, lamtek_s2, lamtek_s3, dibuat_oleh, diubah_oleh)
      values (v_i, v_topik, v_tipe, nullif(btrim(v_el ->> 'keterangan'), ''),
              array(select jsonb_array_elements_text(coalesce(v_el -> 'iabee', '[]'))),
              array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s1', '[]'))),
              array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s2', '[]'))),
              array(select jsonb_array_elements_text(coalesce(v_el -> 'lamtek_s3', '[]'))), v_me, v_me)
      returning id into v_id;
    end if;
    v_ids := v_ids || v_id;
  end loop;

  delete from akurasi.relasi where not (id = any (v_ids));
  return (select md5(coalesce(string_agg(r.id::text || '@' || r.updated_at::text, ',' order by r.id), '')) from akurasi.relasi r);
end $$;

-- Ubah prioritas komponen: LAMTEK 'Ya'|'Tidak'; IABEE 'Tinggi'|'Sedang'|'Rendah'|'' (kosong).
create or replace function akurasi.atur_prioritas(p_id text, p_nilai text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p_nilai, '')), '');
begin
  if not private.aku_admin() then
    raise exception 'Hanya admin AKURASI yang dapat mengubah prioritas.' using errcode = '42501';
  end if;
  if p_id like 'LAMTEK\_%' then
    if v not in ('Ya','Tidak') or v is null then raise exception 'Prioritas LAMTEK harus Ya atau Tidak.'; end if;
    update akurasi.lamtek set prioritas = (v = 'Ya') where id = p_id;
  elsif p_id like 'IABEE\_%' then
    if v is not null and v not in ('Tinggi','Sedang','Rendah') then raise exception 'Bobot perhatian IABEE harus Tinggi, Sedang, atau Rendah.'; end if;
    update akurasi.iabee set bobot_perhatian = v where id = p_id;
  else
    raise exception 'Komponen tidak dikenal.';
  end if;
  if not found then raise exception 'Komponen % tidak ditemukan.', p_id; end if;
  return coalesce(v, '');
end $$;

-- Tautan data bukti komponen prioritas (Beranda). URL kosong = hapus tautan.
create or replace function akurasi.simpan_tautan(p_komponen text, p_url text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_url text := nullif(btrim(coalesce(p_url, '')), '');
begin
  if not private.aku_admin() then
    raise exception 'Hanya admin AKURASI yang dapat mengatur tautan data bukti.' using errcode = '42501';
  end if;
  if not exists (select 1 from akurasi.lamtek where id = p_komponen) and not exists (select 1 from akurasi.iabee where id = p_komponen) then
    raise exception 'Komponen % tidak ditemukan.', p_komponen;
  end if;
  if v_url is null then
    delete from akurasi.tautan_bukti where komponen_id = p_komponen;
    return null;
  end if;
  if v_url !~ '^https://[^\s<>"]+$' or length(v_url) > 2000 then raise exception 'Tautan harus diawali https:// dan tanpa spasi.'; end if;
  insert into akurasi.tautan_bukti (komponen_id, url, diubah_oleh) values (p_komponen, v_url, private.orang_saya())
  on conflict (komponen_id) do update set url = excluded.url, diubah_oleh = excluded.diubah_oleh;
  return v_url;
end $$;

-- Tambah/ubah status akreditasi (Beranda). p: prodi, lembaga, level, status, tanggal_diperoleh, tanggal_berakhir, sertifikat (tautan/ID Drive), urutan.
create or replace function akurasi.simpan_status(p_id bigint, p jsonb)
returns akurasi.status_akreditasi language plpgsql volatile security definer set search_path = '' as $$
declare
  v      akurasi.status_akreditasi;
  v_ser  text := nullif(btrim(p ->> 'sertifikat'), '');
  v_drv  text;
  v_dari date;
  v_smp  date;
  v_lmb  text := p ->> 'lembaga';
begin
  if not private.aku_admin() then
    raise exception 'Hanya admin AKURASI yang dapat mengubah status akreditasi.' using errcode = '42501';
  end if;
  if coalesce(p ->> 'prodi', '') not in ('S1','S2','S3') then raise exception 'Program studi harus S1, S2, atau S3.'; end if;
  if coalesce(v_lmb, '') not in ('IABEE','LAM Teknik') then raise exception 'Lembaga harus IABEE atau LAM Teknik.'; end if;
  if length(btrim(coalesce(p ->> 'status', ''))) not between 2 and 60 then raise exception 'Status akreditasi wajib diisi (2–60 karakter).'; end if;
  if v_ser is not null then
    v_drv := private.dok_drive_id(v_ser);
    if v_drv is null then raise exception 'Sertifikat harus tautan atau ID berkas Google Drive.'; end if;
  end if;
  begin
    v_dari := nullif(p ->> 'tanggal_diperoleh', '')::date;
    v_smp  := nullif(p ->> 'tanggal_berakhir', '')::date;
  exception when others then raise exception 'Format tanggal tidak valid (YYYY-MM-DD).';
  end;
  if v_smp is null then raise exception 'Tanggal berakhir wajib diisi.'; end if;
  if p_id is null then
    insert into akurasi.status_akreditasi (urutan, prodi, lembaga, level, status, tanggal_diperoleh, tanggal_berakhir, sertifikat_drive_id, diubah_oleh)
    values (coalesce(nullif(p ->> 'urutan', '')::smallint, 0), p ->> 'prodi', v_lmb,
            case when v_lmb = 'IABEE' then 'Internasional' else 'Nasional' end,
            btrim(p ->> 'status'), v_dari, v_smp, v_drv, private.orang_saya())
    returning * into v;
  else
    update akurasi.status_akreditasi set
      urutan = coalesce(nullif(p ->> 'urutan', '')::smallint, urutan), prodi = p ->> 'prodi', lembaga = v_lmb,
      level = case when v_lmb = 'IABEE' then 'Internasional' else 'Nasional' end,
      status = btrim(p ->> 'status'), tanggal_diperoleh = v_dari, tanggal_berakhir = v_smp,
      sertifikat_drive_id = v_drv, diubah_oleh = private.orang_saya()
    where id = p_id returning * into v;
    if v.id is null then raise exception 'Status akreditasi tidak ditemukan.'; end if;
  end if;
  return v;
exception when unique_violation then
  raise exception 'Status untuk prodi % dan lembaga % sudah ada.', p ->> 'prodi', v_lmb;
end $$;

create or replace function akurasi.hapus_status(p_id bigint)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.aku_admin() then
    raise exception 'Hanya admin AKURASI yang dapat menghapus status akreditasi.' using errcode = '42501';
  end if;
  delete from akurasi.status_akreditasi where id = p_id;
  if not found then raise exception 'Status akreditasi tidak ditemukan.'; end if;
end $$;

-- Simpan simulasi (semua pengguna AKURASI). p: nama, instrumen, jenjang, total_skor, hasil, parameter{}, detail{}.
-- detail disaring di server: hanya ID komponen yang ada di master instrumen/jenjang tsb.; nilai divalidasi.
create or replace function akurasi.simpan_simulasi(p jsonb)
returns akurasi.simulasi language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_ins   text := p ->> 'instrumen';
  v_jen   text := coalesce(nullif(p ->> 'jenjang', ''), 'S1');
  v_det   jsonb := '{}';
  v_par   jsonb := '{}';
  v_k     text;
  v_v     jsonb;
  v_nilai jsonb;
  v_vars  jsonb;
  v_link  text;
  v_kode  text;
  v_n     int := 0;
  v_row   akurasi.simulasi;
begin
  if not private.aku_boleh() then
    raise exception 'Anda tidak memiliki akses AKURASI.' using errcode = '42501';
  end if;
  if v_ins not in ('LAMTEK','IABEE') then raise exception 'Instrumen harus LAMTEK atau IABEE.'; end if;
  if v_ins = 'IABEE' then v_jen := 'S1'; end if;
  if v_jen not in ('S1','S2','S3') then raise exception 'Jenjang harus S1, S2, atau S3.'; end if;
  if length(btrim(coalesce(p ->> 'nama', ''))) < 2 then raise exception 'Nama simulasi wajib diisi.'; end if;
  if jsonb_typeof(p -> 'detail') is distinct from 'object' then raise exception 'Data simulasi tidak valid.'; end if;
  if length((p -> 'detail')::text) > 400000 then raise exception 'Data simulasi terlalu besar.'; end if;

  for v_k, v_v in select key, value from jsonb_each(p -> 'detail') loop
    if jsonb_typeof(v_v) <> 'object' then continue; end if;
    if v_ins = 'LAMTEK' then
      continue when not exists (select 1 from akurasi.lamtek l where l.id = v_k and l.jenjang = v_jen);
      v_nilai := case when jsonb_typeof(v_v -> 'nilai') = 'number' and (v_v ->> 'nilai')::numeric between 0 and 4
                      then v_v -> 'nilai' else '0'::jsonb end;
      select coalesce(jsonb_object_agg(key, value), '{}') into v_vars
      from jsonb_each(case when jsonb_typeof(v_v -> 'vars') = 'object' then v_v -> 'vars' else '{}' end)
      where key ~ '^[A-Za-z_][A-Za-z0-9_]{0,30}$' and jsonb_typeof(value) = 'number';
    else
      continue when not exists (select 1 from akurasi.iabee i where i.id = v_k);
      v_nilai := case when v_v ->> 'nilai' in ('A','C','W','D') then v_v -> 'nilai' else '""'::jsonb end;
    end if;
    v_link := btrim(coalesce(v_v ->> 'link', ''));
    if v_link <> '' and (v_link !~ '^https?://[^\s<>"]+$' or length(v_link) > 2000) then
      raise exception 'Link bukti pada % harus berupa URL (https://…).', v_k;
    end if;
    v_det := v_det || jsonb_build_object(v_k,
      case when v_ins = 'LAMTEK' then jsonb_build_object('nilai', v_nilai, 'link', v_link, 'vars', v_vars)
           else jsonb_build_object('nilai', v_nilai, 'link', v_link,
                                   'deskripsi', left(coalesce(v_v ->> 'deskripsi', ''), 8000)) end);
  end loop;

  if jsonb_typeof(p -> 'parameter') = 'object' then
    select coalesce(jsonb_object_agg(key, value), '{}') into v_par from jsonb_each(p -> 'parameter')
    where key in ('NDTPS','NM') and jsonb_typeof(value) = 'number';
  end if;

  perform pg_advisory_xact_lock(hashtext('akurasi.simulasi.kode'));
  v_kode := 'SIM-' || to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDDHH24MISS');
  while exists (select 1 from akurasi.simulasi s where s.kode = v_kode || case when v_n = 0 then '' else '-' || v_n end) loop
    v_n := v_n + 1;
  end loop;
  if v_n > 0 then v_kode := v_kode || '-' || v_n; end if;

  insert into akurasi.simulasi (kode, nama, instrumen, jenjang, total_skor, hasil, parameter, detail, dibuat_oleh, email_pembuat)
  values (v_kode, btrim(p ->> 'nama'), v_ins, v_jen,
          case when v_ins = 'LAMTEK' and jsonb_typeof(p -> 'total_skor') = 'number' then round((p ->> 'total_skor')::numeric, 2) end,
          left(nullif(btrim(p ->> 'hasil'), ''), 160), v_par, v_det, v_me,
          (select o.email from core.orang o where o.id = v_me))
  returning * into v_row;
  return v_row;
end $$;

-- Hapus simulasi: pembuatnya sendiri atau admin AKURASI.
create or replace function akurasi.hapus_simulasi(p_id uuid)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v akurasi.simulasi;
begin
  if not private.aku_boleh() then
    raise exception 'Anda tidak memiliki akses AKURASI.' using errcode = '42501';
  end if;
  select * into v from akurasi.simulasi where id = p_id;
  if v.id is null then raise exception 'Simulasi tidak ditemukan (mungkin sudah dihapus).'; end if;
  if not (private.aku_admin()
          or coalesce(v.dibuat_oleh = private.orang_saya(), false)
          or (v.dibuat_oleh is null and v.email_pembuat is not null and v.email_pembuat = private.email_saya())) then
    raise exception 'Hanya pembuat simulasi atau admin AKURASI yang dapat menghapusnya.' using errcode = '42501';
  end if;
  delete from akurasi.simulasi where id = p_id;
  return v.kode;
end $$;

revoke all on function akurasi.saya(), akurasi.versi_relasi(), akurasi.simpan_relasi(jsonb, text),
  akurasi.atur_prioritas(text, text), akurasi.simpan_tautan(text, text), akurasi.simpan_status(bigint, jsonb),
  akurasi.hapus_status(bigint), akurasi.simpan_simulasi(jsonb), akurasi.hapus_simulasi(uuid) from public, anon;
grant execute on function akurasi.saya(), akurasi.versi_relasi(), akurasi.simpan_relasi(jsonb, text),
  akurasi.atur_prioritas(text, text), akurasi.simpan_tautan(text, text), akurasi.simpan_status(bigint, jsonb),
  akurasi.hapus_status(bigint), akurasi.simpan_simulasi(jsonb), akurasi.hapus_simulasi(uuid) to authenticated;
