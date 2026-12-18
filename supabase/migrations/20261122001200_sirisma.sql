-- =====================================================================
-- MyDTGD v2.0 — SIRISMA (22 Nov 2026)
-- Sistem Informasi Riset dan Monitoring Artikel Departemen Teknik Geodesi FT UGM
--
-- Pengganti spreadsheet "Database RISMA" (Sheet1), "Database Jurnal DTGD" (Jurnal, Prosiding), "Autentifikasi SIRISMA",
-- 4 GAS (Auth, Database, JurnalHub, Mahasiswa), API key Sheets di home.js (DataSintaProdi) dan login sendiri SIRISMA.
--
-- * sirisma.artikel  : satu baris per artikel/prosiding/buku (judul, tipe, target indeksasi, jurnal/prosiding/publisher,
--                      tahun target, status, URL terbit, catatan). Pemilik = pembuat (dosen) → boleh ubah & hapus.
-- * sirisma.penulis  : daftar penulis BERURUT (dosen internal → core.dosen, mahasiswa → core.mahasiswa, eksternal teks),
--                      tanda corresponding author. Menggantikan kolom "CLV, RAN*" + NIU + "nama|nama" lama.
-- * sirisma.riwayat  : jejak status (timeline Draft → … → Published), otomatis tiap status berubah.
-- * sirisma.indeksasi: target indeksasi + skor SINTA (single / first / member) + effort point — DATA, bukan kode.
-- * sirisma.jurnal, sirisma.konferensi : Jurnal & Event Hub (hanya admin/superadmin yang boleh ubah).
-- * sirisma.sinta_prodi: skor SINTA prodi (pengganti sheet DataSintaProdi + API key) — skor dasar S1/S2/S3 UGM.
--
-- Skor SINTA per artikel (keputusan Calvin 22 Nov 2026, tabel jurnal_int/jurnal_nas/prosiding):
--   peran tiap DOSEN penulis: single  = satu-satunya penulis artikel
--                             first   = penulis pertama ATAU corresponding author
--                             member  = penulis lain (anggota)
--   skor & effort dibaca dari sirisma.indeksasi. Skor prodi = jumlah skor dosen ber-homebase prodi tsb.
--   (core.dosen.prodi_homebase = kolom H tab Dosen "Autentifikasi MyDTGD"; KBK = kolom F).
--   Artikel Published → "tambahan" skor prodi; artikel belum terbit → "potensi".
--
-- Hak akses (keputusan Calvin 22 Nov 2026):
--   * Akses aplikasi: dosen (core.aplikasi 'sirisma', akses dasar dosen). Admin SIRISMA = superadmin (Calvin).
--   * Dosen hanya melihat artikel yang ia buat ATAU yang memuat namanya sebagai penulis.
--   * Pemilik (pembuat) boleh mengubah & menghapus; dosen penulis lain boleh MENGUBAH tetapi tidak menghapus.
--   * Superadmin/admin: melihat, mengubah, menghapus semua; mengelola Jurnal & Event Hub; superadmin: skor & skor dasar.
--   * Pejabat (core.eksekutif — Kadep, Sekdep, Kaprodi): analitik departemen TANPA judul/rincian artikel orang lain.
--   * Tidak ada INSERT/UPDATE/DELETE langsung dari browser: semua tulis lewat RPC (diperiksa di database).
--
-- Endorse SIPINTAS (skripsi & tesis): pembimbing menekan "Endorse" pada kartu seminar akhir skripsi / naskah publikasi
--   tesis → sirisma.endorse_ta membuat artikel: mahasiswa penulis pertama, pembimbing (yang menekan) penulis kedua &
--   corresponding author (+ pembimbing lain opsional). artikel.tugas_akhir_id → sipintas.tugas_akhir (satu per TA).
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `sirisma`.
-- Jalankan SETELAH 20261122001100_impor_sicapai.sql. Aman dijalankan ulang.
-- =====================================================================

create schema if not exists sirisma;
comment on schema sirisma is 'SIRISMA: monitoring artikel/riset dosen, skor SINTA prodi, Jurnal & Event Hub, endorse SIPINTAS.';

-- ---------------------------------------------------------------- referensi
create table if not exists sirisma.status_ref (
  tipe    text not null check (tipe in ('jurnal','prosiding','buku')),
  kode    text not null check (kode ~ '^[a-z0-9_]{3,30}$'),
  label   text not null,
  singkat text not null,
  urutan  smallint not null,
  primary key (tipe, kode)
);
comment on table sirisma.status_ref is 'Tahapan status per tipe (timeline). Published = terbit.';

insert into sirisma.status_ref (tipe, kode, label, singkat, urutan) values
  ('jurnal','draft','Draft','Draft',1), ('jurnal','draft_ready','Draft Ready','Ready',2), ('jurnal','submitted','Submitted','Submit',3),
  ('jurnal','review1','On Review Round 1','Review 1',4), ('jurnal','revisi1','Revision Round 1','Rev 1',5),
  ('jurnal','revisi1_submit','Revision Round 1 Submitted','Rev 1 Sub',6), ('jurnal','review2','On Review Round 2','Review 2',7),
  ('jurnal','revisi2','Revision Round 2','Rev 2',8), ('jurnal','revisi2_submit','Revision Round 2 Submitted','Rev 2 Sub',9),
  ('jurnal','accepted','Accepted','Accepted',10), ('jurnal','proofread','Copyediting/ Proofread','Proofread',11),
  ('jurnal','published','Published','Published',12),
  ('prosiding','draft','Draft','Draft',1), ('prosiding','draft_ready','Draft Ready','Ready',2), ('prosiding','submitted','Submitted','Submit',3),
  ('prosiding','review','On Review','Review',4), ('prosiding','revisi','Revision','Revision',5),
  ('prosiding','revisi_submit','Revision Submitted','Rev Sub',6), ('prosiding','accepted','Accepted','Accepted',7),
  ('prosiding','presented','Presented','Presented',8), ('prosiding','published','Published','Published',9),
  ('buku','draft','Draft','Draft',1), ('buku','draft_ready','Draft Ready','Ready',2), ('buku','submitted','Submitted','Submit',3),
  ('buku','review','On Review','Review',4), ('buku','revisi','Revision','Revision',5),
  ('buku','revisi_submit','Revision Submitted','Rev Sub',6), ('buku','accepted','Accepted','Accepted',7),
  ('buku','published','Published','Published',8)
on conflict (tipe, kode) do update set label = excluded.label, singkat = excluded.singkat, urutan = excluded.urutan;

create table if not exists sirisma.indeksasi (
  kode         text primary key check (kode ~ '^[a-z0-9_]{2,30}$'),
  tipe         text not null check (tipe in ('jurnal','prosiding','buku')),
  label        text not null,
  grup         text not null,          -- jurnal_int | jurnal_nas | prosiding | buku (sama dengan "db" Sinta Score Simulator)
  kategori     text not null,          -- q1…q4, s1…s6, non_akreditasi, internasional, nasional, …
  skor_single  numeric not null default 0 check (skor_single >= 0),
  skor_first   numeric not null default 0 check (skor_first >= 0),
  skor_member  numeric not null default 0 check (skor_member >= 0),
  effort       numeric not null default 0 check (effort >= 0),
  urutan       smallint not null default 0,
  aktif        boolean not null default true,
  catatan      text check (length(catatan) <= 500),
  updated_at   timestamptz not null default now(),
  unique (tipe, kode)
);
comment on table sirisma.indeksasi is 'Target indeksasi + skor SINTA per peran (single/first/member) + effort point. Diubah superadmin (Kelola).';

-- Nilai dari "DATABASE SKOR SINTA & EFFORT POINT" (Calvin, 22 Nov 2026). Baris bertanda catatan = tidak ada di tabel
-- tersebut (dipertahankan dari SIRISMA lama), mohon dikonfirmasi lalu ubah di halaman Kelola.
insert into sirisma.indeksasi (kode, tipe, label, grup, kategori, skor_single, skor_first, skor_member, effort, urutan, catatan) values
  ('q1','jurnal','Q1','jurnal_int','q1',40,24,16,20,1,null),
  ('q2','jurnal','Q2','jurnal_int','q2',40,22,14,15,2,null),
  ('q3','jurnal','Q3','jurnal_int','q3',40,20,12,10,3,null),
  ('q4','jurnal','Q4','jurnal_int','q4',40,18,10,8,4,null),
  ('non_q','jurnal','Internasional Non-Q','jurnal_int','non_q',30,18,12,4,5,
   'Tidak ada di tabel skor 22 Nov 2026; SIRISMA lama memakai 30 (setara prosiding internasional). Mohon konfirmasi.'),
  ('sinta1','jurnal','Sinta 1','jurnal_nas','s1',25,15,10,7,6,null),
  ('sinta2','jurnal','Sinta 2','jurnal_nas','s2',25,15,10,7,7,null),
  ('sinta3','jurnal','Sinta 3','jurnal_nas','s3',20,12,8,4,8,null),
  ('sinta4','jurnal','Sinta 4','jurnal_nas','s4',20,12,8,4,9,null),
  ('sinta5','jurnal','Sinta 5','jurnal_nas','s5',15,9,6,2,10,null),
  ('sinta6','jurnal','Sinta 6','jurnal_nas','s6',15,9,6,2,11,null),
  ('non_sinta','jurnal','Nasional Non-Sinta','jurnal_nas','non_akreditasi',10,6,4,1.5,12,null),
  ('pros_int','prosiding','Prosiding Internasional','prosiding','internasional',30,18,12,4,13,null),
  ('pros_nas','prosiding','Prosiding Nasional','prosiding','nasional',10,6,4,1,14,null),
  ('buku_referensi','buku','Buku Referensi','buku','referensi',40,24,16,0,15,
   'Tidak ada di tabel skor 22 Nov 2026; skor single dari SIRISMA lama, first/member = 60%/40%, effort 0. Mohon konfirmasi.'),
  ('buku_monograf','buku','Buku Monograf','buku','monograf',20,12,8,0,16,
   'Tidak ada di tabel skor 22 Nov 2026; skor single dari SIRISMA lama, first/member = 60%/40%, effort 0. Mohon konfirmasi.'),
  ('buku_ajar','buku','Buku Ajar','buku','ajar',20,12,8,0,17,
   'Tidak ada di tabel skor 22 Nov 2026; skor single dari SIRISMA lama, first/member = 60%/40%, effort 0. Mohon konfirmasi.')
on conflict (kode) do nothing;   -- jangan menimpa skor yang sudah diubah superadmin

-- ---------------------------------------------------------------- Jurnal & Event Hub
create table if not exists sirisma.jurnal (
  id          uuid primary key default gen_random_uuid(),
  lingkup     text not null default 'Internasional' check (lingkup in ('Internasional','Nasional')),
  indeksasi   text check (length(indeksasi) <= 60),          -- Q1…Q4, Non-Q, Sinta 1…6, Non-Sinta, "Tidak Ditemukan", …
  sjr         numeric check (sjr >= 0 and sjr < 1000),
  impact_factor numeric check (impact_factor >= 0 and impact_factor < 1000),
  h_index     integer check (h_index >= 0 and h_index < 100000),
  nama        text not null check (length(btrim(nama)) between 2 and 300),
  negara      text check (length(negara) <= 100),
  publisher   text check (length(publisher) <= 300),
  pembayaran  text check (length(pembayaran) <= 40),          -- Free | Pay | Hybrid | …
  apc         text check (length(apc) <= 300),
  url         text check (url ~ '^https?://[^\s<>"]+$' and length(url) <= 2000),
  catatan     text check (length(catatan) <= 500),
  diubah_oleh uuid references core.orang(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists jurnal_nama_idx on sirisma.jurnal (lower(nama));

create table if not exists sirisma.konferensi (
  id          uuid primary key default gen_random_uuid(),
  lingkup     text not null default 'Internasional' check (lingkup in ('Internasional','Nasional')),
  batas_akhir date,
  nama        text not null check (length(btrim(nama)) between 2 and 400),
  negara      text check (length(negara) <= 100),
  publisher   text check (length(publisher) <= 300),
  biaya       text check (length(biaya) <= 200),
  url         text check (url ~ '^https?://[^\s<>"]+$' and length(url) <= 2000),
  catatan     text check (length(catatan) <= 500),
  diubah_oleh uuid references core.orang(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists sirisma.sinta_prodi (
  id            uuid primary key default gen_random_uuid(),
  universitas   text not null check (length(btrim(universitas)) between 2 and 200),
  prodi         text not null check (length(btrim(prodi)) between 2 and 200),
  jenjang       text not null check (jenjang in ('S1','S2','S3')),
  skor_overall  integer not null default 0 check (skor_overall >= 0),
  skor_3yr      integer not null default 0 check (skor_3yr >= 0),
  produktivitas integer check (produktivitas >= 0),
  produktivitas_3yr integer check (produktivitas_3yr >= 0),
  url           text check (url ~ '^https://[^\s<>"]+$' and length(url) <= 2000),
  ugm           boolean generated always as (universitas ilike '%gadjah mada%') stored,
  per_tanggal   date not null default current_date,
  diubah_oleh   uuid references core.orang(id) on delete set null,
  updated_at    timestamptz not null default now(),
  unique (universitas, prodi, jenjang)
);
comment on table sirisma.sinta_prodi is 'Skor SINTA prodi (pengganti sheet DataSintaProdi). Baris UGM = skor dasar S1/S2/S3 di Beranda.';

-- ---------------------------------------------------------------- artikel
create table if not exists sirisma.artikel (
  id              uuid primary key default gen_random_uuid(),
  kode_lama       text unique,                                   -- "Record ID" spreadsheet lama (JURNAL_Q1_0003 …)
  judul           text not null check (length(btrim(judul)) between 5 and 1000),
  tipe            text not null check (tipe in ('jurnal','prosiding','buku')),
  indeksasi       text not null,
  venue           text check (length(venue) <= 500),             -- nama jurnal / prosiding / publisher target
  tahun_target    smallint not null check (tahun_target between 2000 and 2100),
  status          text not null default 'draft',
  url_publikasi   text check (url_publikasi ~ '^https?://[^\s<>"]+$' and length(url_publikasi) <= 2000),
  tanggal_terbit  date,
  catatan         text check (length(catatan) <= 2000),
  sumber          text not null default 'sirisma' check (sumber in ('sirisma','skripsi','tesis')),
  tugas_akhir_id  uuid references sipintas.tugas_akhir(id) on delete set null,
  pemilik_id      uuid references core.orang(id) on delete set null,   -- pembuat: boleh ubah & hapus
  dicatat_oleh    text,                                          -- email pengisi di spreadsheet lama (riwayat)
  urutan_dicek    boolean not null default true,                 -- false = urutan penulis hasil impor perlu diperiksa
  terbit          boolean generated always as (status = 'published') stored,
  tahun           smallint generated always as (
                    case when status = 'published' and tanggal_terbit is not null
                         then extract(year from tanggal_terbit)::smallint else tahun_target end) stored,
  dibuat_oleh     uuid references core.orang(id) on delete set null,
  diubah_oleh     uuid references core.orang(id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  foreign key (tipe, indeksasi) references sirisma.indeksasi (tipe, kode) on update cascade,
  foreign key (tipe, status) references sirisma.status_ref (tipe, kode),
  check (status = 'published' or tanggal_terbit is null)
);
create unique index if not exists artikel_ta_uq on sirisma.artikel (tugas_akhir_id) where tugas_akhir_id is not null;
create index if not exists artikel_pemilik_idx on sirisma.artikel (pemilik_id);
create index if not exists artikel_tahun_idx on sirisma.artikel (tahun);

create table if not exists sirisma.penulis (
  id            bigint generated always as identity primary key,
  artikel_id    uuid not null references sirisma.artikel(id) on delete cascade,
  urutan        smallint not null check (urutan between 1 and 200),
  jenis         text not null check (jenis in ('dosen','mahasiswa','eksternal')),
  orang_id      uuid references core.orang(id) on delete set null,
  niu           text check (niu ~ '^[0-9]{4,7}$'),               -- mahasiswa lama yang belum ada di core.mahasiswa
  nama          text not null check (length(btrim(nama)) between 1 and 200),   -- salinan nama (eksternal: diketik)
  afiliasi      text check (length(afiliasi) <= 300),
  korespondensi boolean not null default false,
  unique (artikel_id, urutan) deferrable initially deferred,
  check (jenis <> 'dosen' or orang_id is not null)
);
create unique index if not exists penulis_orang_uq on sirisma.penulis (artikel_id, orang_id) where orang_id is not null;
create index if not exists penulis_orang_idx on sirisma.penulis (orang_id);

create table if not exists sirisma.riwayat (
  id         bigint generated always as identity primary key,
  artikel_id uuid not null references sirisma.artikel(id) on delete cascade,
  status     text not null,
  tanggal    timestamptz not null default now(),
  oleh       uuid references core.orang(id) on delete set null,
  sumber     text not null default 'sirisma' check (sumber in ('sirisma','impor_sheet'))
);
create index if not exists riwayat_artikel_idx on sirisma.riwayat (artikel_id, tanggal);

-- ---------------------------------------------------------------- trigger
do $$
declare t text;
begin
  foreach t in array array['artikel','jurnal','konferensi','indeksasi','sinta_prodi'] loop
    execute format('drop trigger if exists trg_upd on sirisma.%I', t);
    execute format('create trigger trg_upd before update on sirisma.%I for each row execute function private.set_updated_at()', t);
  end loop;
  foreach t in array array['artikel','jurnal','konferensi','indeksasi','sinta_prodi'] loop
    execute format('drop trigger if exists trg_audit on sirisma.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sirisma.%I for each row execute function private.catat_audit(%L)',
                   t, case when t = 'indeksasi' then 'kode' else 'id' end);
  end loop;
end $$;
drop trigger if exists trg_audit on sirisma.penulis;
create trigger trg_audit after insert or update or delete on sirisma.penulis for each row execute function private.catat_audit('artikel_id');

-- Jejak status otomatis. Tanggal boleh dimundurkan lewat RPC (set_config 'sirisma.tanggal_status').
-- Impor (set_config 'sirisma.impor' = 'on') menulis riwayat sendiri.
create or replace function private.sir_catat_riwayat()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_tgl timestamptz;
begin
  if coalesce(current_setting('sirisma.impor', true), '') = 'on' then return new; end if;
  if tg_op = 'UPDATE' and new.status is not distinct from old.status and new.tipe is not distinct from old.tipe then return new; end if;
  begin
    v_tgl := nullif(current_setting('sirisma.tanggal_status', true), '')::timestamptz;
  exception when others then v_tgl := null;
  end;
  insert into sirisma.riwayat (artikel_id, status, tanggal, oleh)
  values (new.id, new.status, coalesce(v_tgl, now()), private.orang_saya());
  return new;
end $$;
drop trigger if exists trg_riwayat on sirisma.artikel;
create trigger trg_riwayat after insert or update of status, tipe on sirisma.artikel for each row execute function private.sir_catat_riwayat();

-- ---------------------------------------------------------------- akses aplikasi
-- Akses dasar SIRISMA = dosen (seed 20261119000400). Admin = superadmin saja (keputusan Calvin 22 Nov 2026):
-- "Admin" di Autentifikasi SIRISMA lama (NRW, TAD, DWL, CPT, 2 THL) TIDAK dijadikan admin.
update core.aplikasi set akses_dasar = array['dosen'] where id = 'sirisma' and not (akses_dasar @> array['dosen']);

-- ---------------------------------------------------------------- fungsi bantu (private)
create or replace function private.sir_level()
returns text language sql stable security definer set search_path = '' as $$
  select private.level_akses('sirisma')
$$;
create or replace function private.sir_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('sirisma') in ('pengguna','pemantau','admin','superadmin'), false)
$$;
create or replace function private.sir_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('sirisma') in ('admin','superadmin'), false)
$$;
-- Artikel yang boleh dilihat pengguna login: admin = semua; lainnya = milik sendiri atau memuat namanya.
create or replace function private.sir_artikel_terlihat()
returns setof uuid language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya();
begin
  if v_me is null or not private.sir_boleh() then return; end if;
  if private.sir_admin() then return query select a.id from sirisma.artikel a; return; end if;
  return query
    select a.id from sirisma.artikel a where a.pemilik_id = v_me
    union
    select p.artikel_id from sirisma.penulis p where p.orang_id = v_me;
end $$;
create or replace function private.sir_cek_boleh()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or not private.sir_boleh() then
    raise exception 'Akun Anda tidak memiliki akses SIRISMA.' using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
create or replace function private.sir_cek_admin(p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.sir_admin() then
    raise exception 'Hanya admin SIRISMA yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
create or replace function private.sir_cek_superadmin(p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_superadmin() then
    raise exception 'Hanya superadmin yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
-- Teks: kosong → null, dipotong; URL: http(s) tanpa spasi.
create or replace function private.sir_teks(p text, p_maks int)
returns text language sql immutable set search_path = '' as $$
  select left(nullif(btrim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g')), ''), p_maks)
$$;
create or replace function private.sir_url(p text, p_label text default 'Tautan')
returns text language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p, '')), '');
begin
  if v is null then return null; end if;
  if v !~ '^https?://[^\s<>"]+$' or length(v) > 2000 then
    raise exception '% harus diawali https:// dan tanpa spasi.', p_label;
  end if;
  return v;
end $$;

-- Kontribusi skor SINTA per dosen per artikel (peran single / first / member). Internal (tanpa cek akses).
create or replace function private.sir_kontribusi()
returns table (artikel_id uuid, orang_id uuid, kode_dosen text, nama text, nama_gelar text, homebase text, kbk text,
               peran text, skor numeric, effort numeric)
language sql stable security definer set search_path = '' as $$
  with n as (select p.artikel_id, count(*) as jml from sirisma.penulis p group by p.artikel_id)
  select p.artikel_id, p.orang_id, d.kode_dosen, o.nama, coalesce(d.nama_gelar, o.nama),
         nullif(btrim(d.prodi_homebase), ''), nullif(btrim(d.kbk), ''),
         x.peran,
         case x.peran when 'single' then i.skor_single when 'first' then i.skor_first else i.skor_member end,
         i.effort
  from sirisma.penulis p
  join n on n.artikel_id = p.artikel_id
  join sirisma.artikel a on a.id = p.artikel_id
  join sirisma.indeksasi i on i.kode = a.indeksasi
  join core.orang o on o.id = p.orang_id
  left join core.dosen d on d.orang_id = p.orang_id
  cross join lateral (select case when n.jml = 1 then 'single'
                                  when p.urutan = (select min(q.urutan) from sirisma.penulis q where q.artikel_id = p.artikel_id)
                                    or p.korespondensi then 'first'
                                  else 'member' end as peran) x
  where p.jenis = 'dosen'
$$;

-- ---------------------------------------------------------------- RLS + grant
alter table sirisma.status_ref  enable row level security;
alter table sirisma.indeksasi   enable row level security;
alter table sirisma.jurnal      enable row level security;
alter table sirisma.konferensi  enable row level security;
alter table sirisma.sinta_prodi enable row level security;
alter table sirisma.artikel     enable row level security;
alter table sirisma.penulis     enable row level security;
alter table sirisma.riwayat     enable row level security;
do $$
declare t text;
begin
  foreach t in array array['status_ref','indeksasi','jurnal','konferensi','sinta_prodi'] loop
    execute format('drop policy if exists baca on sirisma.%I', t);
    execute format('create policy baca on sirisma.%I for select to authenticated using ((select private.sir_boleh()))', t);
  end loop;
end $$;
drop policy if exists baca on sirisma.artikel;
create policy baca on sirisma.artikel for select to authenticated using (id in (select private.sir_artikel_terlihat()));
drop policy if exists baca on sirisma.penulis;
create policy baca on sirisma.penulis for select to authenticated using (artikel_id in (select private.sir_artikel_terlihat()));
drop policy if exists baca on sirisma.riwayat;
create policy baca on sirisma.riwayat for select to authenticated using (artikel_id in (select private.sir_artikel_terlihat()));

revoke all on schema sirisma from public, anon;
revoke all on all tables in schema sirisma from public, anon, authenticated;
revoke all on all functions in schema sirisma from public, anon, authenticated;
alter default privileges in schema sirisma revoke execute on functions from public;
alter default privileges in schema sirisma revoke all on tables from anon, authenticated;
grant usage on schema sirisma to authenticated;
grant select on sirisma.status_ref, sirisma.indeksasi, sirisma.jurnal, sirisma.konferensi, sirisma.sinta_prodi,
  sirisma.artikel, sirisma.penulis, sirisma.riwayat to authenticated;      -- tulis hanya lewat RPC
revoke all on function private.sir_level(), private.sir_boleh(), private.sir_admin(), private.sir_artikel_terlihat(),
  private.sir_cek_boleh(), private.sir_cek_admin(text), private.sir_cek_superadmin(text), private.sir_teks(text, int),
  private.sir_url(text, text), private.sir_kontribusi(), private.sir_catat_riwayat() from public, anon;
grant execute on function private.sir_boleh(), private.sir_admin(), private.sir_artikel_terlihat() to authenticated;

-- ---------------------------------------------------------------- RPC baca
-- Profil & hak pengguna untuk SIRISMA; null bila tidak punya akses.
create or replace function sirisma.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null or not private.sir_boleh() then return null; end if;
  v_lvl := private.sir_level();
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'kode_dosen', d.kode_dosen, 'kbk', d.kbk, 'homebase', nullif(btrim(d.prodi_homebase), ''),
      'dosen', d.orang_id is not null,
      'jenis', to_jsonb(private.jenis_saya()), 'level', v_lvl,
      'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'eksekutif', private.is_eksekutif(), 'jabatan', private.jabatan_eksekutif())
    from core.orang o left join core.dosen d on d.orang_id = o.id
    where o.id = v_id);
end $$;

-- Dosen untuk pemilih penulis (nama, kode, KBK, homebase).
create or replace function sirisma.daftar_dosen()
returns table (orang_id uuid, kode_dosen text, nama text, nama_gelar text, kbk text, homebase text, aktif boolean)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sir_cek_boleh();
  return query
  select o.id, d.kode_dosen, o.nama, coalesce(d.nama_gelar, o.nama), d.kbk, nullif(btrim(d.prodi_homebase), ''),
         o.aktif and d.status in ('Aktif','','Tugas Belajar')
  from core.dosen d join core.orang o on o.id = d.orang_id
  order by o.nama;
end $$;

-- Cari mahasiswa (NIM/NIU/nama, minimal 3 huruf, maksimal 15 hasil) — tidak membuka seluruh daftar mahasiswa.
create or replace function sirisma.cari_mahasiswa(p_q text)
returns table (orang_id uuid, nim text, niu text, nama text, jenjang text, angkatan smallint)
language plpgsql stable security definer set search_path = '' as $$
declare v text := btrim(coalesce(p_q, ''));
begin
  perform private.sir_cek_boleh();
  if length(v) < 3 then return; end if;
  v := '%' || replace(replace(replace(v, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
  select o.id, m.nim, m.niu, o.nama, m.jenjang, m.angkatan
  from core.mahasiswa m join core.orang o on o.id = m.orang_id
  where m.nim ilike v or m.niu ilike v or o.nama ilike v
  order by m.angkatan desc nulls last, o.nama
  limit 15;
end $$;

-- Satu paket data artikel yang terlihat oleh pengguna (dengan penulis, riwayat, kontribusi skor, hak, info endorse).
create or replace function sirisma.data_artikel()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sir_cek_boleh();
  v_adm boolean := private.sir_admin();
begin
  return coalesce((
    with lihat as (select x as id from private.sir_artikel_terlihat() x),
    ktb as (select * from private.sir_kontribusi() k where k.artikel_id in (select id from lihat))
    select jsonb_agg(jsonb_build_object(
      'id', a.id, 'kode_lama', a.kode_lama, 'judul', a.judul, 'tipe', a.tipe, 'indeksasi', a.indeksasi,
      'venue', a.venue, 'tahun_target', a.tahun_target, 'tahun', a.tahun, 'status', a.status, 'terbit', a.terbit,
      'url_publikasi', a.url_publikasi, 'tanggal_terbit', a.tanggal_terbit, 'catatan', a.catatan,
      'sumber', a.sumber, 'tugas_akhir_id', a.tugas_akhir_id, 'urutan_dicek', a.urutan_dicek,
      'created_at', a.created_at, 'updated_at', a.updated_at, 'dicatat_oleh', a.dicatat_oleh,
      'pemilik_id', a.pemilik_id, 'pemilik', po.nama,
      'milik', a.pemilik_id = v_me,
      'saya_penulis', exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.orang_id = v_me),
      'bisa_ubah', v_adm or a.pemilik_id = v_me
                   or exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.orang_id = v_me and p.jenis = 'dosen'),
      'bisa_hapus', v_adm or a.pemilik_id = v_me,
      'penulis', (select coalesce(jsonb_agg(jsonb_build_object(
                    'urutan', p.urutan, 'jenis', p.jenis, 'orang_id', p.orang_id, 'niu', p.niu, 'nama', coalesce(o.nama, p.nama),
                    'nama_gelar', d.nama_gelar, 'kode', d.kode_dosen, 'homebase', nullif(btrim(d.prodi_homebase), ''), 'kbk', d.kbk,
                    'nim', m.nim, 'afiliasi', p.afiliasi, 'korespondensi', p.korespondensi) order by p.urutan), '[]'::jsonb)
                  from sirisma.penulis p
                  left join core.orang o on o.id = p.orang_id
                  left join core.dosen d on d.orang_id = p.orang_id and p.jenis = 'dosen'
                  left join core.mahasiswa m on m.orang_id = p.orang_id and p.jenis = 'mahasiswa'
                  where p.artikel_id = a.id),
      'riwayat', (select coalesce(jsonb_agg(jsonb_build_object('status', r.status, 'tanggal', r.tanggal) order by r.tanggal, r.id), '[]'::jsonb)
                  from sirisma.riwayat r where r.artikel_id = a.id),
      'kontribusi', (select coalesce(jsonb_agg(jsonb_build_object('orang_id', k.orang_id, 'kode', k.kode_dosen, 'nama', k.nama,
                       'homebase', k.homebase, 'kbk', k.kbk, 'peran', k.peran, 'skor', k.skor, 'effort', k.effort)), '[]'::jsonb)
                     from ktb k where k.artikel_id = a.id),
      'endorse', case when a.tugas_akhir_id is null then null else
                   (select jsonb_build_object('jenis', t.jenis, 'nama', mo.nama, 'nim', mm.nim)
                    from sipintas.tugas_akhir t join core.orang mo on mo.id = t.mahasiswa_id
                    join core.mahasiswa mm on mm.orang_id = t.mahasiswa_id where t.id = a.tugas_akhir_id) end
    ) order by a.created_at desc)
    from sirisma.artikel a
    left join core.orang po on po.id = a.pemilik_id
    where a.id in (select id from lihat)), '[]'::jsonb);
end $$;

-- Ringkasan Beranda. Semua pengguna: skor dasar UGM + total tambahan (terbit) / potensi (belum terbit) per prodi
-- untuk seluruh departemen (angka agregat saja). Pejabat (core.eksekutif) & admin: + baris analitik per artikel
-- TANPA judul (tipe, indeksasi, status, sumber, keterlibatan mahasiswa, kontribusi per dosen) untuk filter KBK/homebase.
create or replace function sirisma.ringkasan(p_tahun smallint default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sir_cek_boleh();
  v_eks boolean := private.is_eksekutif() or private.sir_admin();
  v_res jsonb;
begin
  with a as (select * from sirisma.artikel x where p_tahun is null or x.tahun = p_tahun),
  k as (select * from private.sir_kontribusi() k where k.artikel_id in (select id from a))
  select jsonb_build_object(
    'tahun', p_tahun,
    'dasar', (select coalesce(jsonb_object_agg(s.jenjang, jsonb_build_object('overall', s.skor_overall, 'tiga_tahun', s.skor_3yr,
                'prodi', s.prodi, 'url', s.url, 'per_tanggal', s.per_tanggal)), '{}'::jsonb)
              from sirisma.sinta_prodi s where s.ugm),
    'prodi', (select coalesce(jsonb_object_agg(h.homebase, jsonb_build_object('terbit', h.terbit, 'potensi', h.potensi,
                'artikel_terbit', h.n_terbit, 'artikel_proses', h.n_proses)), '{}'::jsonb)
              from (select k.homebase,
                           sum(k.skor) filter (where a.terbit) as terbit, sum(k.skor) filter (where not a.terbit) as potensi,
                           count(distinct a.id) filter (where a.terbit) as n_terbit, count(distinct a.id) filter (where not a.terbit) as n_proses
                    from k join a on a.id = k.artikel_id where k.homebase in ('S1','S2','S3') group by k.homebase) h),
    'jumlah', jsonb_build_object('artikel', (select count(*) from a), 'terbit', (select count(*) from a where a.terbit)),
    'tahun_tersedia', (select coalesce(jsonb_agg(distinct x.tahun order by x.tahun desc), '[]'::jsonb) from sirisma.artikel x),
    'analitik', case when not v_eks then null else
      (select coalesce(jsonb_agg(jsonb_build_object(
          'id', a.id, 'tipe', a.tipe, 'indeksasi', a.indeksasi, 'status', a.status, 'terbit', a.terbit, 'sumber', a.sumber,
          'tahun', a.tahun, 'bulan', extract(month from coalesce(case when a.terbit then a.tanggal_terbit end, a.created_at at time zone 'Asia/Jakarta'))::int,
          'mahasiswa', exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.jenis = 'mahasiswa'),
          'kontribusi', (select coalesce(jsonb_agg(jsonb_build_object('kode', k.kode_dosen, 'nama', k.nama, 'homebase', k.homebase,
                           'kbk', k.kbk, 'peran', k.peran, 'skor', k.skor, 'effort', k.effort)), '[]'::jsonb)
                         from k where k.artikel_id = a.id))), '[]'::jsonb)
       from a) end)
  into v_res;
  return v_res;
end $$;

-- ---------------------------------------------------------------- RPC tulis: artikel
-- Validasi + tulis daftar penulis (dipakai simpan_artikel & endorse_ta). p_penulis = [{jenis, orang_id|niu, nama, afiliasi,
-- korespondensi}, …] BERURUT. Mengganti seluruh daftar penulis artikel.
create or replace function private.sir_tulis_penulis(p_artikel uuid, p_penulis jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare
  v_el    jsonb;
  v_i     int := 0;
  v_jenis text;
  v_org   uuid;
  v_nama  text;
  v_niu   text;
  v_dosen int := 0;
  v_ids   uuid[] := '{}';
begin
  if jsonb_typeof(p_penulis) is distinct from 'array' or jsonb_array_length(p_penulis) = 0 then
    raise exception 'Daftar penulis wajib diisi.';
  end if;
  if jsonb_array_length(p_penulis) > 150 then raise exception 'Maksimal 150 penulis per artikel.'; end if;
  delete from sirisma.penulis where artikel_id = p_artikel;
  for v_el in select value from jsonb_array_elements(p_penulis) loop
    v_i := v_i + 1;
    v_jenis := v_el ->> 'jenis';
    v_org := nullif(v_el ->> 'orang_id', '')::uuid;
    v_niu := nullif(btrim(coalesce(v_el ->> 'niu', '')), '');
    v_nama := private.sir_teks(v_el ->> 'nama', 200);
    if v_jenis = 'dosen' then
      select o.nama into v_nama from core.dosen d join core.orang o on o.id = d.orang_id where d.orang_id = v_org;
      if v_nama is null then raise exception 'Penulis ke-% bukan dosen yang terdaftar.', v_i; end if;
      v_dosen := v_dosen + 1;
    elsif v_jenis = 'mahasiswa' then
      if v_org is not null then
        select o.nama into v_nama from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.orang_id = v_org;
        if v_nama is null then raise exception 'Penulis ke-% bukan mahasiswa yang terdaftar.', v_i; end if;
        v_niu := null;
      else
        if v_niu is not null and v_niu !~ '^[0-9]{4,7}$' then raise exception 'NIU penulis ke-% tidak valid.', v_i; end if;
        if v_nama is null then raise exception 'Nama mahasiswa (penulis ke-%) wajib diisi.', v_i; end if;
      end if;
    elsif v_jenis = 'eksternal' then
      v_org := null; v_niu := null;
      if v_nama is null then raise exception 'Nama penulis eksternal (penulis ke-%) wajib diisi.', v_i; end if;
    else
      raise exception 'Jenis penulis ke-% harus dosen, mahasiswa, atau eksternal.', v_i;
    end if;
    if v_org is not null then
      if v_org = any (v_ids) then raise exception 'Penulis "%" tercantum lebih dari sekali.', v_nama; end if;
      v_ids := v_ids || v_org;
    end if;
    insert into sirisma.penulis (artikel_id, urutan, jenis, orang_id, niu, nama, afiliasi, korespondensi)
    values (p_artikel, v_i, v_jenis, v_org, v_niu, v_nama,
            case when v_jenis = 'eksternal' then private.sir_teks(v_el ->> 'afiliasi', 300) end,
            coalesce((v_el ->> 'korespondensi')::boolean, false));
  end loop;
  if v_dosen = 0 then raise exception 'Minimal satu penulis harus dosen Departemen Teknik Geodesi.'; end if;
  return v_i;
end $$;
revoke all on function private.sir_tulis_penulis(uuid, jsonb) from public, anon, authenticated;

-- Tambah (p_id null) / ubah artikel. p: judul, tipe, indeksasi, venue, tahun_target, status, tanggal_status (opsional,
-- tanggal perubahan status; bawaan sekarang), url_publikasi, tanggal_terbit, catatan, penulis [...].
-- Ubah: pemilik, dosen penulis, atau admin. p_versi = updated_at saat dimuat (ditolak bila sudah diubah orang lain).
create or replace function sirisma.simpan_artikel(p_id uuid, p jsonb, p_versi timestamptz default null)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me    uuid := private.sir_cek_boleh();
  v_adm   boolean := private.sir_admin();
  v       sirisma.artikel;
  v_tipe  text := p ->> 'tipe';
  v_ind   text := p ->> 'indeksasi';
  v_st    text := coalesce(nullif(p ->> 'status', ''), 'draft');
  v_judul text := private.sir_teks(p ->> 'judul', 1000);
  v_thn   smallint;
  v_url   text := private.sir_url(p ->> 'url_publikasi', 'URL artikel terbit');
  v_tgl   date;
  v_tst   date;
  v_dulu  boolean;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Data artikel tidak valid.'; end if;
  if v_judul is null or length(v_judul) < 5 then raise exception 'Judul artikel wajib diisi (minimal 5 huruf).'; end if;
  if v_tipe not in ('jurnal','prosiding','buku') then raise exception 'Tipe artikel harus Jurnal, Prosiding, atau Buku.'; end if;
  if not exists (select 1 from sirisma.indeksasi i where i.kode = v_ind and i.tipe = v_tipe) then
    raise exception 'Target indeksasi tidak sesuai dengan tipe artikel.';
  end if;
  if not exists (select 1 from sirisma.status_ref s where s.tipe = v_tipe and s.kode = v_st) then
    raise exception 'Status tidak dikenal untuk tipe %.', v_tipe;
  end if;
  begin
    v_thn := nullif(p ->> 'tahun_target', '')::smallint;
  exception when others then raise exception 'Tahun target harus berupa angka tahun.';
  end;
  if v_thn is null or v_thn < 2000 or v_thn > 2100 then raise exception 'Tahun target wajib diisi (2000–2100).'; end if;
  begin
    v_tgl := nullif(p ->> 'tanggal_terbit', '')::date;
    v_tst := nullif(p ->> 'tanggal_status', '')::date;
  exception when others then raise exception 'Format tanggal tidak valid (YYYY-MM-DD).';
  end;
  if v_tst is not null and (v_tst > current_date + 1 or v_tst < date '2000-01-01') then raise exception 'Tanggal status tidak boleh di masa depan.'; end if;
  if v_st = 'published' then
    if v_url is null then raise exception 'URL artikel terbit (DOI/tautan) wajib diisi untuk status Published.'; end if;
    v_tgl := coalesce(v_tgl, v_tst, current_date);
    if v_tgl > current_date + 1 then raise exception 'Tanggal terbit tidak boleh di masa depan.'; end if;
  else
    v_tgl := null;
  end if;

  if p_id is null then
    perform set_config('sirisma.tanggal_status', coalesce(v_tst::text, ''), true);
    insert into sirisma.artikel (judul, tipe, indeksasi, venue, tahun_target, status, url_publikasi, tanggal_terbit, catatan,
                                 sumber, pemilik_id, dibuat_oleh, diubah_oleh)
    values (v_judul, v_tipe, v_ind, private.sir_teks(p ->> 'venue', 500), v_thn, v_st, v_url, v_tgl,
            left(nullif(btrim(p ->> 'catatan'), ''), 2000), 'sirisma', v_me, v_me, v_me)
    returning * into v;
    perform private.sir_tulis_penulis(v.id, p -> 'penulis');
    perform set_config('sirisma.tanggal_status', '', true);
    return v.id;
  end if;

  select * into v from sirisma.artikel where id = p_id for update;
  if v.id is null then raise exception 'Artikel tidak ditemukan (mungkin sudah dihapus).'; end if;
  v_dulu := exists (select 1 from sirisma.penulis x where x.artikel_id = p_id and x.orang_id = v_me and x.jenis = 'dosen');
  if not (v_adm or v.pemilik_id = v_me or v_dulu) then
    raise exception 'Anda tidak dapat mengubah artikel ini (hanya pemilik, dosen penulis, atau admin).' using errcode = '42501';
  end if;
  if p_versi is not null and date_trunc('milliseconds', v.updated_at) <> date_trunc('milliseconds', p_versi) then
    raise exception 'Artikel ini sudah diubah orang lain sejak halaman dibuka. Muat ulang lalu ulangi perubahan.' using errcode = '40001';
  end if;
  perform set_config('sirisma.tanggal_status', coalesce(v_tst::text, ''), true);
  update sirisma.artikel set
    judul = v_judul, tipe = v_tipe, indeksasi = v_ind, venue = private.sir_teks(p ->> 'venue', 500), tahun_target = v_thn,
    status = v_st, url_publikasi = v_url, tanggal_terbit = v_tgl, catatan = left(nullif(btrim(p ->> 'catatan'), ''), 2000),
    diubah_oleh = v_me
  where id = p_id;
  perform set_config('sirisma.tanggal_status', '', true);
  if p ? 'penulis' then
    perform private.sir_tulis_penulis(p_id, p -> 'penulis');
    -- dosen penulis (bukan pemilik/admin) tidak boleh mengeluarkan dirinya sendiri — akses artikel akan hilang
    if not v_adm and v.pemilik_id is distinct from v_me and v_dulu
       and not exists (select 1 from sirisma.penulis x where x.artikel_id = p_id and x.orang_id = v_me) then
      raise exception 'Anda tidak dapat menghapus diri sendiri dari daftar penulis. Minta pemilik artikel (%) melakukannya.',
        coalesce((select o.nama from core.orang o where o.id = v.pemilik_id), 'pembuat') using errcode = '42501';
    end if;
    update sirisma.artikel set urutan_dicek = true where id = p_id and not urutan_dicek;
  end if;
  return p_id;
end $$;

-- Tandai urutan penulis hasil impor sudah dicek tanpa mengubah apa pun.
create or replace function sirisma.konfirmasi_urutan(p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_me uuid := private.sir_cek_boleh();
begin
  if not (private.sir_admin() or exists (select 1 from sirisma.artikel a where a.id = p_id and a.pemilik_id = v_me)
          or exists (select 1 from sirisma.penulis x where x.artikel_id = p_id and x.orang_id = v_me and x.jenis = 'dosen')) then
    raise exception 'Anda tidak dapat mengubah artikel ini.' using errcode = '42501';
  end if;
  update sirisma.artikel set urutan_dicek = true, diubah_oleh = v_me where id = p_id;
end $$;

-- Hapus: pemilik atau admin.
create or replace function sirisma.hapus_artikel(p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := private.sir_cek_boleh();
  v    sirisma.artikel;
begin
  select * into v from sirisma.artikel where id = p_id;
  if v.id is null then raise exception 'Artikel tidak ditemukan (mungkin sudah dihapus).'; end if;
  if not (private.sir_admin() or v.pemilik_id = v_me) then
    raise exception 'Hanya pemilik artikel (pembuat) atau admin yang dapat menghapus. Anda tetap dapat mengubahnya.' using errcode = '42501';
  end if;
  delete from sirisma.artikel where id = p_id;
end $$;

-- Superadmin: alihkan pemilik (mis. artikel lama yang dicatat THL atas nama dosen).
create or replace function sirisma.ubah_pemilik(p_id uuid, p_orang uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_me uuid := private.sir_cek_superadmin('mengalihkan pemilik artikel');
begin
  if not exists (select 1 from core.dosen d join core.orang o on o.id = d.orang_id where d.orang_id = p_orang and o.aktif) then
    raise exception 'Pemilik baru harus dosen aktif.';
  end if;
  update sirisma.artikel set pemilik_id = p_orang, diubah_oleh = v_me where id = p_id;
  if not found then raise exception 'Artikel tidak ditemukan.'; end if;
end $$;

-- ---------------------------------------------------------------- RPC tulis: Jurnal & Event Hub (admin)
create or replace function sirisma.simpan_jurnal(p_id uuid, p jsonb)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := private.sir_cek_admin('mengelola daftar jurnal');
  v_id uuid;
  v_sjr numeric; v_if numeric; v_h int;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Data jurnal tidak valid.'; end if;
  if private.sir_teks(p ->> 'nama', 300) is null then raise exception 'Nama jurnal wajib diisi.'; end if;
  begin
    v_sjr := nullif(replace(btrim(coalesce(p ->> 'sjr', '')), ',', '.'), '')::numeric;
    v_if  := nullif(replace(btrim(coalesce(p ->> 'impact_factor', '')), ',', '.'), '')::numeric;
    v_h   := nullif(btrim(coalesce(p ->> 'h_index', '')), '')::int;
  exception when others then raise exception 'SJR, Impact Factor, dan H-Index harus berupa angka.';
  end;
  if p_id is null then
    insert into sirisma.jurnal (lingkup, indeksasi, sjr, impact_factor, h_index, nama, negara, publisher, pembayaran, apc, url, catatan, diubah_oleh)
    values (coalesce(nullif(p ->> 'lingkup', ''), 'Internasional'), private.sir_teks(p ->> 'indeksasi', 60), v_sjr, v_if, v_h,
            private.sir_teks(p ->> 'nama', 300), private.sir_teks(p ->> 'negara', 100), private.sir_teks(p ->> 'publisher', 300),
            private.sir_teks(p ->> 'pembayaran', 40), private.sir_teks(p ->> 'apc', 300), private.sir_url(p ->> 'url', 'URL jurnal'),
            private.sir_teks(p ->> 'catatan', 500), v_me)
    returning id into v_id;
    return v_id;
  end if;
  update sirisma.jurnal set lingkup = coalesce(nullif(p ->> 'lingkup', ''), 'Internasional'), indeksasi = private.sir_teks(p ->> 'indeksasi', 60),
    sjr = v_sjr, impact_factor = v_if, h_index = v_h, nama = private.sir_teks(p ->> 'nama', 300), negara = private.sir_teks(p ->> 'negara', 100),
    publisher = private.sir_teks(p ->> 'publisher', 300), pembayaran = private.sir_teks(p ->> 'pembayaran', 40),
    apc = private.sir_teks(p ->> 'apc', 300), url = private.sir_url(p ->> 'url', 'URL jurnal'), catatan = private.sir_teks(p ->> 'catatan', 500),
    diubah_oleh = v_me
  where id = p_id returning id into v_id;
  if v_id is null then raise exception 'Jurnal tidak ditemukan.'; end if;
  return v_id;
end $$;

create or replace function sirisma.simpan_konferensi(p_id uuid, p jsonb)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := private.sir_cek_admin('mengelola daftar konferensi');
  v_id uuid;
  v_tgl date;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Data konferensi tidak valid.'; end if;
  if private.sir_teks(p ->> 'nama', 400) is null then raise exception 'Nama konferensi wajib diisi.'; end if;
  begin v_tgl := nullif(p ->> 'batas_akhir', '')::date;
  exception when others then raise exception 'Batas akhir harus berupa tanggal (YYYY-MM-DD).';
  end;
  if p_id is null then
    insert into sirisma.konferensi (lingkup, batas_akhir, nama, negara, publisher, biaya, url, catatan, diubah_oleh)
    values (coalesce(nullif(p ->> 'lingkup', ''), 'Internasional'), v_tgl, private.sir_teks(p ->> 'nama', 400),
            private.sir_teks(p ->> 'negara', 100), private.sir_teks(p ->> 'publisher', 300), private.sir_teks(p ->> 'biaya', 200),
            private.sir_url(p ->> 'url', 'URL konferensi'), private.sir_teks(p ->> 'catatan', 500), v_me)
    returning id into v_id;
    return v_id;
  end if;
  update sirisma.konferensi set lingkup = coalesce(nullif(p ->> 'lingkup', ''), 'Internasional'), batas_akhir = v_tgl,
    nama = private.sir_teks(p ->> 'nama', 400), negara = private.sir_teks(p ->> 'negara', 100), publisher = private.sir_teks(p ->> 'publisher', 300),
    biaya = private.sir_teks(p ->> 'biaya', 200), url = private.sir_url(p ->> 'url', 'URL konferensi'),
    catatan = private.sir_teks(p ->> 'catatan', 500), diubah_oleh = v_me
  where id = p_id returning id into v_id;
  if v_id is null then raise exception 'Konferensi tidak ditemukan.'; end if;
  return v_id;
end $$;

create or replace function sirisma.hapus_hub(p_jenis text, p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.sir_cek_admin('menghapus data Jurnal & Event Hub');
  if p_jenis = 'jurnal' then delete from sirisma.jurnal where id = p_id;
  elsif p_jenis = 'konferensi' then delete from sirisma.konferensi where id = p_id;
  else raise exception 'Jenis harus jurnal atau konferensi.'; end if;
  if not found then raise exception 'Data tidak ditemukan.'; end if;
end $$;

-- ---------------------------------------------------------------- RPC tulis: skor (superadmin)
-- p = [{kode, skor_single, skor_first, skor_member, effort, aktif}, …]
create or replace function sirisma.simpan_skor(p jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare
  v_el jsonb;
  v_n  int := 0;
  v_x  numeric[];
begin
  perform private.sir_cek_superadmin('mengubah skor SINTA');
  if jsonb_typeof(p) is distinct from 'array' then raise exception 'Data skor harus berupa daftar.'; end if;
  for v_el in select value from jsonb_array_elements(p) loop
    begin
      v_x := array[(v_el ->> 'skor_single')::numeric, (v_el ->> 'skor_first')::numeric, (v_el ->> 'skor_member')::numeric, (v_el ->> 'effort')::numeric];
    exception when others then raise exception 'Skor indeksasi % harus berupa angka.', v_el ->> 'kode';
    end;
    if exists (select 1 from unnest(v_x) x where x is null or x < 0 or x > 1000) then raise exception 'Skor indeksasi % harus 0–1000.', v_el ->> 'kode'; end if;
    update sirisma.indeksasi set skor_single = v_x[1], skor_first = v_x[2], skor_member = v_x[3], effort = v_x[4],
      aktif = coalesce((v_el ->> 'aktif')::boolean, aktif)
    where kode = v_el ->> 'kode'
      and (skor_single, skor_first, skor_member, effort, aktif) is distinct from (v_x[1], v_x[2], v_x[3], v_x[4], coalesce((v_el ->> 'aktif')::boolean, aktif));
    if found then v_n := v_n + 1; end if;
  end loop;
  return v_n;
end $$;

-- Skor SINTA prodi (tambah p_id null / ubah). p: universitas, prodi, jenjang, skor_overall, skor_3yr, produktivitas,
-- produktivitas_3yr, url, per_tanggal.
create or replace function sirisma.simpan_sinta_prodi(p_id uuid, p jsonb)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := private.sir_cek_superadmin('mengubah skor SINTA prodi');
  v_id uuid;
  v_o int; v_3 int; v_p int; v_p3 int; v_t date;
begin
  if coalesce(p ->> 'jenjang', '') not in ('S1','S2','S3') then raise exception 'Jenjang harus S1, S2, atau S3.'; end if;
  begin
    v_o := coalesce(nullif(p ->> 'skor_overall', '')::int, 0); v_3 := coalesce(nullif(p ->> 'skor_3yr', '')::int, 0);
    v_p := nullif(p ->> 'produktivitas', '')::int; v_p3 := nullif(p ->> 'produktivitas_3yr', '')::int;
    v_t := coalesce(nullif(p ->> 'per_tanggal', '')::date, current_date);
  exception when others then raise exception 'Skor & produktivitas harus angka bulat; tanggal YYYY-MM-DD.';
  end;
  if p_id is null then
    insert into sirisma.sinta_prodi (universitas, prodi, jenjang, skor_overall, skor_3yr, produktivitas, produktivitas_3yr, url, per_tanggal, diubah_oleh)
    values (private.sir_teks(p ->> 'universitas', 200), private.sir_teks(p ->> 'prodi', 200), p ->> 'jenjang', v_o, v_3, v_p, v_p3,
            private.sir_url(p ->> 'url', 'URL profil SINTA'), v_t, v_me)
    returning id into v_id;
  else
    update sirisma.sinta_prodi set universitas = private.sir_teks(p ->> 'universitas', 200), prodi = private.sir_teks(p ->> 'prodi', 200),
      jenjang = p ->> 'jenjang', skor_overall = v_o, skor_3yr = v_3, produktivitas = v_p, produktivitas_3yr = v_p3,
      url = private.sir_url(p ->> 'url', 'URL profil SINTA'), per_tanggal = v_t, diubah_oleh = v_me
    where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Data skor prodi tidak ditemukan.'; end if;
  end if;
  return v_id;
end $$;

create or replace function sirisma.hapus_sinta_prodi(p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.sir_cek_superadmin('menghapus skor SINTA prodi');
  delete from sirisma.sinta_prodi where id = p_id;
  if not found then raise exception 'Data skor prodi tidak ditemukan.'; end if;
end $$;

-- ---------------------------------------------------------------- ENDORSE dari SIPINTAS (skripsi & tesis)
-- Status endorse untuk kartu SIPINTAS: hanya TA yang dibimbing pengguna login (pembimbing utama/pendamping).
-- bisa_endorse = dosen pembimbing + akses SIRISMA + tahap sesuai (skripsi: seminar akhir sudah dijadwalkan;
-- tesis: ujian naskah publikasi sudah ada) + belum di-endorse.
create or replace function sirisma.endorse_info(p_ta uuid[])
returns table (tugas_akhir_id uuid, artikel_id uuid, status text, status_label text, judul text, tipe text, indeksasi text,
               venue text, bisa_endorse boolean, saya_pemilik boolean, saya_penulis boolean, pendamping text,
               jenis_publikasi text, status_publikasi text, nama_venue text)
language sql stable security definer set search_path = '' as $$
  select t.id, a.id, a.status, s.label,
         case when a.id is not null and (a.pemilik_id = private.orang_saya()
              or exists (select 1 from sirisma.penulis x where x.artikel_id = a.id and x.orang_id = private.orang_saya()))
              then a.judul end,
         a.tipe, a.indeksasi, a.venue,
         a.id is null and private.sir_boleh() and t.jenis in ('skripsi','tesis')
           and exists (select 1 from core.dosen d where d.orang_id = private.orang_saya())
           and exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = t.id and u.status <> 'dibatalkan'
                       and u.tahap = case t.jenis when 'skripsi' then 'akhir' else 'publikasi' end),
         a.pemilik_id = private.orang_saya(),
         exists (select 1 from sirisma.penulis x where x.artikel_id = a.id and x.orang_id = private.orang_saya()),
         (select o.nama from sipintas.pembimbing pb2 join core.orang o on o.id = pb2.orang_id
           where pb2.tugas_akhir_id = t.id and pb2.orang_id <> private.orang_saya() order by pb2.urutan limit 1),
         pub.jenis_publikasi, pub.status_publikasi, pub.nama_venue
  from sipintas.tugas_akhir t
  join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.orang_id = private.orang_saya()
  left join sirisma.artikel a on a.tugas_akhir_id = t.id
  left join sirisma.status_ref s on s.tipe = a.tipe and s.kode = a.status
  left join sipintas.publikasi pub on pub.tugas_akhir_id = t.id and pub.ke = 1
  where t.id = any (p_ta) and private.orang_saya() is not null
$$;

-- Endorse: buat artikel SIRISMA dari skripsi/tesis. Mahasiswa = penulis pertama; pembimbing yang menekan = penulis
-- kedua & corresponding author (pemilik artikel); p.pendamping = true → pembimbing lain ikut sebagai penulis berikutnya.
-- p: judul (bawaan judul akhir), tipe, indeksasi, venue, tahun_target (bawaan tahun ini), status (bawaan draft), catatan.
create or replace function sirisma.endorse_ta(p_ta uuid, p jsonb)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me   uuid := private.sir_cek_boleh();
  t      sipintas.tugas_akhir;
  v_id   uuid;
  v_pen  jsonb;
  v_tipe text := coalesce(nullif(p ->> 'tipe', ''), 'jurnal');
  v_st   text := coalesce(nullif(p ->> 'status', ''), 'draft');
begin
  select * into t from sipintas.tugas_akhir where id = p_ta;
  if t.id is null then raise exception 'Tugas akhir tidak ditemukan.'; end if;
  if t.jenis not in ('skripsi','tesis') then raise exception 'Endorse artikel hanya untuk skripsi dan tesis.'; end if;
  if not exists (select 1 from sipintas.pembimbing pb where pb.tugas_akhir_id = p_ta and pb.orang_id = v_me)
     or not exists (select 1 from core.dosen d where d.orang_id = v_me) then
    raise exception 'Hanya dosen pembimbing yang dapat meng-endorse % ini.', t.jenis using errcode = '42501';
  end if;
  if not exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = p_ta and u.status <> 'dibatalkan'
                 and u.tahap = case t.jenis when 'skripsi' then 'akhir' else 'publikasi' end) then
    raise exception 'Endorse tersedia setelah % dijadwalkan.', case t.jenis when 'skripsi' then 'seminar akhir' else 'ujian naskah publikasi' end;
  end if;
  if v_st = 'published' then
    raise exception 'Endorse dibuat dengan status sebelum Published. Setelah terbit, perbarui status di SIRISMA beserta URL artikel.';
  end if;
  perform pg_advisory_xact_lock(hashtext('sirisma.endorse:' || p_ta::text));
  if exists (select 1 from sirisma.artikel a where a.tugas_akhir_id = p_ta) then
    raise exception '% ini sudah di-endorse ke SIRISMA.', initcap(t.jenis) using errcode = '23505';
  end if;
  v_pen := jsonb_build_array(jsonb_build_object('jenis', 'mahasiswa', 'orang_id', t.mahasiswa_id),
                             jsonb_build_object('jenis', 'dosen', 'orang_id', v_me, 'korespondensi', true));
  if coalesce((p ->> 'pendamping')::boolean, false) then
    select v_pen || coalesce(jsonb_agg(jsonb_build_object('jenis', 'dosen', 'orang_id', pb.orang_id) order by pb.urutan), '[]'::jsonb)
      into v_pen
    from sipintas.pembimbing pb join core.dosen d on d.orang_id = pb.orang_id
    where pb.tugas_akhir_id = p_ta and pb.orang_id <> v_me;
  end if;
  perform set_config('sirisma.tanggal_status', '', true);
  insert into sirisma.artikel (judul, tipe, indeksasi, venue, tahun_target, status, catatan, sumber, tugas_akhir_id,
                               pemilik_id, dibuat_oleh, diubah_oleh)
  values (coalesce(private.sir_teks(p ->> 'judul', 1000), t.judul_akhir, t.judul_proposal), v_tipe,
          nullif(p ->> 'indeksasi', ''), private.sir_teks(p ->> 'venue', 500),
          coalesce(nullif(p ->> 'tahun_target', '')::smallint, extract(year from current_date)::smallint),
          v_st, left(nullif(btrim(p ->> 'catatan'), ''), 2000), t.jenis, p_ta, v_me, v_me, v_me)
  returning id into v_id;
  perform private.sir_tulis_penulis(v_id, v_pen);
  return v_id;
exception
  when foreign_key_violation then raise exception 'Target indeksasi atau status tidak sesuai dengan tipe artikel.';
  when not_null_violation then raise exception 'Target indeksasi wajib dipilih.';
end $$;

-- ---------------------------------------------------------------- grant RPC
grant execute on function sirisma.saya(), sirisma.daftar_dosen(), sirisma.cari_mahasiswa(text), sirisma.data_artikel(),
  sirisma.ringkasan(smallint), sirisma.simpan_artikel(uuid, jsonb, timestamptz), sirisma.konfirmasi_urutan(uuid),
  sirisma.hapus_artikel(uuid), sirisma.ubah_pemilik(uuid, uuid), sirisma.simpan_jurnal(uuid, jsonb),
  sirisma.simpan_konferensi(uuid, jsonb), sirisma.hapus_hub(text, uuid), sirisma.simpan_skor(jsonb),
  sirisma.simpan_sinta_prodi(uuid, jsonb), sirisma.hapus_sinta_prodi(uuid), sirisma.endorse_info(uuid[]),
  sirisma.endorse_ta(uuid, jsonb) to authenticated;

notify pgrst, 'reload schema';
