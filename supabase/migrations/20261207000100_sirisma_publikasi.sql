-- =====================================================================
-- MyDTGD v2.0 — SIRISMA · Kinerja Publikasi Dosen (7 Des 2026)
--
-- Pengganti spreadsheet "Database Publikasi Geodesi" (DataSinta, DataScopus, DataScholar, DataSintaProdi), GAS
-- "Publikasi Fetcher Geodesi UGM" di akun pribadi (API key Elsevier & SerpApi tertulis di kode) dan Looker/Data Studio.
--
-- * sirisma.pub_dosen       : identitas peneliti per dosen (ID SINTA, Scopus — boleh >1, Google Scholar, OpenAlex — boleh >1,
--                             ORCID). Diubah superadmin di SIRISMA → Kinerja Publikasi → Sumber data.
-- * sirisma.pub_karya       : SATU baris per karya (jurnal, prosiding, buku, bab buku), digabung dari beberapa sumber:
--                             Scopus (kuartil CiteScore, jenis dokumen), OpenAlex, SINTA (tab Garuda = akreditasi S1–S6,
--                             tab Buku = ISBN), Google Scholar (opsional). Kunci gabung: DOI → EID Scopus → ID OpenAlex →
--                             judul ternormalisasi (± 1 tahun). Sumber berperingkat menentukan jenis/peringkat/tahun:
--                             Scopus > SINTA > OpenAlex > Scholar. Koreksi superadmin (koreksi jsonb) tidak ditimpa fetch.
-- * sirisma.pub_karya_dosen : karya ↔ dosen (ditolak = atribusi salah yang dibuang superadmin; tidak dihidupkan lagi fetch).
-- * sirisma.pub_metrik      : potret bulanan per dosen (skor SINTA, h-index & sitasi Scopus / Scholar).
-- * sirisma.pub_log         : riwayat pengambilan data (bulanan / manual / lanjutan), kemajuan & galat.
-- * private.pub_gerbang     : token GAS (hash SHA-256), tahun mulai fetch, permintaan "Ambil data sekarang".
--
-- Artikel SIRISMA yang sudah Published (sirisma.artikel) DIGABUNG saat membaca (sirisma.pub_data): yang cocok (DOI/judul)
-- dengan karya hasil fetch ditandai "tercatat di SIRISMA"; yang tidak ditemukan di sumber mana pun dihitung sebagai
-- tambahan dari SIRISMA.
--
-- Akses: dashboard hanya pejabat (core.eksekutif — Kadep, Sekdep, Kaprodi) + admin/superadmin SIRISMA. Pengaturan sumber,
--   token, koreksi karya: superadmin. GAS menulis lewat schema gerbang (anon + token), tidak pernah memegang service key.
--
-- Jalankan SETELAH 20261206000200_pesanruang_multi_ruang.sql (butuh 20261122001200_sirisma.sql). Aman dijalankan ulang.
-- Lanjutkan dengan 20261207000200_impor_publikasi.sql (data spreadsheet lama + ID dosen).
-- =====================================================================

create schema if not exists gerbang;

-- ---------------------------------------------------------------- bantu: normalisasi
-- Judul → huruf kecil a–z0–9 saja (untuk mencocokkan judul dari sumber berbeda). DOI → tanpa https://doi.org/, huruf kecil.
create or replace function private.pub_norm(p text)
returns text language sql immutable parallel safe set search_path = '' as $$
  select left(regexp_replace(lower(translate(coalesce(p, ''),
    'ÀÁÂÃÄÅàáâãäåÈÉÊËèéêëÌÍÎÏìíîïÒÓÔÕÖòóôõöÙÚÛÜùúûüÇçÑñ',
    'AAAAAAaaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCcNn')), '[^a-z0-9]+', '', 'g'), 200)
$$;
create or replace function private.pub_doi(p text)
returns text language sql immutable parallel safe set search_path = '' as $$
  select nullif(lower(btrim(regexp_replace(regexp_replace(coalesce(p, ''), '^\s*(https?://)?(dx\.)?doi\.org/', '', 'i'),
                '^doi:\s*', '', 'i'))), '')
$$;
-- DOI di dalam URL bebas (mis. url_publikasi SIRISMA "https://doi.org/10.1016/j.x.2026.1" atau link penerbit berisi 10.xxxx/…).
create or replace function private.pub_doi_dari_url(p text)
returns text language sql immutable parallel safe set search_path = '' as $$
  select lower(rtrim((regexp_match(coalesce(p, ''), '(10\.\d{4,9}/[^\s?#&"<>]+)'))[1], '.,;)/'))
$$;
-- Peringkat sumber: makin kecil makin dipercaya untuk jenis/peringkat/tahun.
create or replace function private.pub_rank(p_sumber text)
returns smallint language sql immutable parallel safe set search_path = '' as $$
  select case p_sumber when 'scopus' then 1 when 'impor_scopus' then 1
                       when 'sinta_garuda' then 2 when 'sinta_buku' then 2 when 'sinta_scopus' then 2
                       when 'openalex' then 3 when 'scholar' then 5 when 'impor_scholar' then 5 else 6 end::smallint
$$;

-- ---------------------------------------------------------------- tabel
create table if not exists private.pub_gerbang (
  id                 int primary key default 1 check (id = 1),
  token_hash         text,
  token_dibuat_at    timestamptz,
  token_dibuat_oleh  text,
  tahun_mulai        smallint check (tahun_mulai between 2000 and 2100),   -- null = tahun lalu (otomatis)
  diminta_at         timestamptz,                                         -- tombol "Ambil data sekarang"
  diminta_oleh       text,
  kontak_terakhir_at timestamptz,                                         -- GAS terakhir menghubungi database
  versi_gas          text
);
insert into private.pub_gerbang (id) values (1) on conflict do nothing;

create table if not exists sirisma.pub_dosen (
  orang_id     uuid primary key references core.orang(id) on delete cascade,
  id_sinta     text check (id_sinta ~ '^[0-9]{1,10}$'),
  id_scopus    text[] not null default '{}' check (array_length(id_scopus, 1) is null or array_length(id_scopus, 1) <= 5),
  id_scholar   text check (id_scholar ~ '^[A-Za-z0-9_-]{12}$'),
  id_openalex  text[] not null default '{}' check (array_length(id_openalex, 1) is null or array_length(id_openalex, 1) <= 12),
  openalex_tolak text[] not null default '{}',                            -- ID OpenAlex yang ditolak superadmin (bukan orangnya)
  orcid        text check (orcid ~ '^[0-9]{4}-[0-9]{4}-[0-9]{4}-[0-9]{3}[0-9X]$'),
  aktif        boolean not null default true,                             -- false = tidak di-fetch (pensiun/pindah)
  catatan      text check (length(catatan) <= 500),
  diubah_oleh  uuid references core.orang(id) on delete set null,
  updated_at   timestamptz not null default now()
);
comment on table sirisma.pub_dosen is 'Identitas peneliti per dosen untuk fetch publikasi (SINTA, Scopus, Scholar, OpenAlex, ORCID).';

create table if not exists sirisma.pub_karya (
  id              bigint generated always as identity primary key,
  judul           text not null check (length(btrim(judul)) between 3 and 1000),
  judul_norm      text generated always as (private.pub_norm(judul)) stored,
  tahun           smallint check (tahun between 1950 and 2100),
  tanggal         date,
  jenis           text not null check (jenis in ('jurnal','prosiding','buku','bab_buku')),
  skala           text check (skala in ('internasional','nasional')),
  peringkat       text check (peringkat in ('q1','q2','q3','q4','non_q','s1','s2','s3','s4','s5','s6','non_sinta')),
  kategori_buku   text check (kategori_buku in ('ajar','referensi','monograf','lainnya')),
  venue           text check (length(venue) <= 500),
  penerbit        text check (length(penerbit) <= 300),
  issn            text check (length(issn) <= 40),
  isbn            text check (length(isbn) <= 60),
  doi             text check (length(doi) <= 300),
  url             text check (url ~ '^https?://[^\s<>"]+$' and length(url) <= 2000),
  scopus_eid      text check (scopus_eid ~ '^2-s2\.0-[0-9]+$'),
  openalex_id     text check (openalex_id ~ '^W[0-9]+$'),
  terindeks_scopus boolean not null default false,
  top10           boolean not null default false,                         -- jurnal persentil CiteScore ≥ 90
  sitasi          integer check (sitasi >= 0),
  sumber          text[] not null default '{}',                           -- scopus, openalex, sinta_garuda, sinta_buku, sinta_scopus, scholar, impor_*
  rank_sumber     smallint not null default 6,
  koreksi         jsonb not null default '{}'::jsonb,                     -- {jenis, skala, peringkat, kategori_buku, tahun} dari superadmin
  disembunyikan   boolean not null default false,                         -- bukan karya dosen / duplikat / bukan publikasi
  alasan_sembunyi text check (length(alasan_sembunyi) <= 300),
  dilihat_pertama timestamptz not null default now(),
  diperbarui_at   timestamptz not null default now()
);
create unique index if not exists pub_karya_doi_uq on sirisma.pub_karya (doi) where doi is not null;
create unique index if not exists pub_karya_eid_uq on sirisma.pub_karya (scopus_eid) where scopus_eid is not null;
create unique index if not exists pub_karya_oa_uq on sirisma.pub_karya (openalex_id) where openalex_id is not null;
create index if not exists pub_karya_norm_idx on sirisma.pub_karya (judul_norm);
create index if not exists pub_karya_tahun_idx on sirisma.pub_karya (tahun);
comment on table sirisma.pub_karya is 'Karya dosen (jurnal/prosiding/buku/bab buku) hasil fetch bulanan, satu baris per karya lintas sumber.';

create table if not exists sirisma.pub_karya_dosen (
  karya_id  bigint not null references sirisma.pub_karya(id) on delete cascade,
  orang_id  uuid not null references core.orang(id) on delete cascade,
  sumber    text[] not null default '{}',
  ditolak   boolean not null default false,
  primary key (karya_id, orang_id)
);
create index if not exists pub_kd_orang_idx on sirisma.pub_karya_dosen (orang_id);

create table if not exists sirisma.pub_metrik (
  orang_id        uuid not null references core.orang(id) on delete cascade,
  bulan           date not null check (extract(day from bulan) = 1),
  sinta_overall   integer check (sinta_overall >= 0),
  sinta_3yr       integer check (sinta_3yr >= 0),
  affil_overall   integer check (affil_overall >= 0),
  affil_3yr       integer check (affil_3yr >= 0),
  scopus_h        integer check (scopus_h >= 0),
  scopus_dokumen  integer check (scopus_dokumen >= 0),
  scopus_sitasi   integer check (scopus_sitasi >= 0),
  scholar_h       integer check (scholar_h >= 0),
  scholar_i10     integer check (scholar_i10 >= 0),
  scholar_sitasi  integer check (scholar_sitasi >= 0),
  sumber          text not null default 'gas' check (sumber in ('gas','impor_sheet')),
  diperbarui_at   timestamptz not null default now(),
  primary key (orang_id, bulan)
);

create table if not exists sirisma.pub_log (
  id              bigint generated always as identity primary key,
  mulai           timestamptz not null default now(),
  selesai         timestamptz,
  status          text not null default 'berjalan' check (status in ('berjalan','selesai','sebagian','gagal')),
  pemicu          text not null default 'manual' check (pemicu in ('bulanan','manual','permintaan','impor')),
  tahun_dari      smallint,
  versi           text check (length(versi) <= 60),
  dosen_total     integer not null default 0,
  dosen_selesai   integer not null default 0,
  karya_baru      integer not null default 0,
  karya_diperbarui integer not null default 0,
  per_sumber      jsonb not null default '{}'::jsonb,                     -- {scopus: n, openalex: n, …} item diterima
  galat           jsonb not null default '[]'::jsonb,                     -- maks 200 pesan
  catatan         text check (length(catatan) <= 1000)
);
create index if not exists pub_log_mulai_idx on sirisma.pub_log (mulai desc);

do $$
declare t text;
begin
  foreach t in array array['pub_dosen'] loop
    execute format('drop trigger if exists trg_upd on sirisma.%I', t);
    execute format('create trigger trg_upd before update on sirisma.%I for each row execute function private.set_updated_at()', t);
    execute format('drop trigger if exists trg_audit on sirisma.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sirisma.%I for each row execute function private.catat_audit(%L)', t, 'orang_id');
  end loop;
end $$;

alter table private.pub_gerbang     enable row level security;
alter table sirisma.pub_dosen       enable row level security;
alter table sirisma.pub_karya       enable row level security;
alter table sirisma.pub_karya_dosen enable row level security;
alter table sirisma.pub_metrik      enable row level security;
alter table sirisma.pub_log         enable row level security;
-- Tanpa policy: tabel hanya dibaca/ditulis lewat RPC security definer di bawah.
revoke all on sirisma.pub_dosen, sirisma.pub_karya, sirisma.pub_karya_dosen, sirisma.pub_metrik, sirisma.pub_log
  from public, anon, authenticated;
revoke all on private.pub_gerbang from public, anon, authenticated;

-- ---------------------------------------------------------------- akses
create or replace function private.pub_boleh_lihat()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.is_eksekutif() or private.sir_admin(), false)
$$;
create or replace function private.pub_cek_lihat()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or not private.pub_boleh_lihat() then
    raise exception 'Kinerja Publikasi hanya untuk pejabat departemen (Kadep, Sekdep, Kaprodi) dan admin SIRISMA.' using errcode = '42501';
  end if;
end $$;
create or replace function private.pub_cek_token(p_token text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_hash text;
begin
  select token_hash into v_hash from private.pub_gerbang where id = 1;
  if v_hash is null or p_token is null or length(p_token) > 200
     or encode(sha256(convert_to(p_token, 'UTF8')), 'hex') <> v_hash then
    raise exception 'Token GAS publikasi tidak valid.' using errcode = '42501';
  end if;
end $$;
create or replace function private.pub_tahun_mulai()
returns smallint language sql stable security definer set search_path = '' as $$
  select coalesce((select tahun_mulai from private.pub_gerbang where id = 1),
                  (extract(year from (now() at time zone 'Asia/Jakarta'))::int - 1)::smallint)
$$;
revoke all on function private.pub_boleh_lihat(), private.pub_cek_lihat(), private.pub_cek_token(text), private.pub_tahun_mulai()
  from public, anon, authenticated;
grant execute on function private.pub_boleh_lihat() to authenticated;

-- ---------------------------------------------------------------- gabung satu karya (inti)
-- p: {judul, tahun, tanggal, jenis, skala, peringkat, kategori_buku, venue, penerbit, issn, isbn, doi, url, scopus_eid,
--     openalex_id, sitasi, top10, sumber}. Mengembalikan (id, baru). Tidak memeriksa akses (dipanggil RPC bertoken/impor).
create or replace function private.pub_gabung(p jsonb, p_orang uuid)
returns table (karya_id bigint, baru boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_sumber text := coalesce(nullif(p->>'sumber', ''), 'lainnya');
  v_rank   smallint := private.pub_rank(v_sumber);
  v_judul  text := private.sir_teks(p->>'judul', 1000);
  v_norm   text;
  v_doi    text := private.pub_doi(p->>'doi');
  v_eid    text := nullif(btrim(coalesce(p->>'scopus_eid', '')), '');
  v_oa     text := nullif(regexp_replace(coalesce(p->>'openalex_id', ''), '^https?://openalex\.org/', ''), '');
  v_tahun  smallint;
  v_tgl    date;
  v_jenis  text := nullif(p->>'jenis', '');
  v_skala  text := nullif(p->>'skala', '');
  v_per    text := nullif(lower(p->>'peringkat'), '');
  v_kat    text := nullif(p->>'kategori_buku', '');
  v_url    text := nullif(btrim(coalesce(p->>'url', '')), '');
  v_sitasi int;
  v_id     bigint;
  k        sirisma.pub_karya%rowtype;
  v_baru   boolean := false;
  v_unggul boolean;
begin
  if v_judul is null or length(v_judul) < 3 then return; end if;
  v_norm := private.pub_norm(v_judul);
  begin v_tahun := nullif(p->>'tahun', '')::smallint; exception when others then v_tahun := null; end;
  if v_tahun is not null and (v_tahun < 1950 or v_tahun > 2100) then v_tahun := null; end if;
  begin v_tgl := nullif(p->>'tanggal', '')::date; exception when others then v_tgl := null; end;
  if v_tgl is not null and v_tahun is null then v_tahun := extract(year from v_tgl)::smallint; end if;
  begin v_sitasi := greatest(0, nullif(p->>'sitasi', '')::int); exception when others then v_sitasi := null; end;
  if v_jenis is null or v_jenis not in ('jurnal','prosiding','buku','bab_buku') then v_jenis := 'jurnal'; end if;
  if v_skala is not null and v_skala not in ('internasional','nasional') then v_skala := null; end if;
  if v_per is not null and v_per not in ('q1','q2','q3','q4','non_q','s1','s2','s3','s4','s5','s6','non_sinta') then v_per := null; end if;
  if v_kat is not null and v_kat not in ('ajar','referensi','monograf','lainnya') then v_kat := null; end if;
  if v_url is not null and (v_url !~ '^https?://[^\s<>"]+$' or length(v_url) > 2000) then v_url := null; end if;
  if v_eid is not null and v_eid !~ '^2-s2\.0-[0-9]+$' then v_eid := null; end if;
  if v_oa is not null and v_oa !~ '^W[0-9]+$' then v_oa := null; end if;
  if v_doi is not null and (length(v_doi) > 300 or v_doi !~ '^10\.') then v_doi := null; end if;

  -- cari karya yang sama
  if v_doi is not null then select * into k from sirisma.pub_karya where doi = v_doi; end if;
  if k.id is null and v_eid is not null then select * into k from sirisma.pub_karya where scopus_eid = v_eid; end if;
  if k.id is null and v_oa is not null then select * into k from sirisma.pub_karya where openalex_id = v_oa; end if;
  if k.id is null and length(v_norm) >= 6 then
    select * into k from sirisma.pub_karya x
    where x.judul_norm = v_norm
      and (case when length(v_norm) >= 20 then (v_tahun is null or x.tahun is null or abs(x.tahun - v_tahun) <= 1)
                else x.tahun is not distinct from v_tahun end)   -- judul pendek: tahun harus sama
      and (v_doi is null or x.doi is null)           -- DOI berbeda = karya berbeda (mis. versi prosiding & jurnal)
    order by (x.tahun is not distinct from v_tahun) desc, x.rank_sumber, x.id
    limit 1;
  end if;

  if k.id is null then
    insert into sirisma.pub_karya (judul, tahun, tanggal, jenis, skala, peringkat, kategori_buku, venue, penerbit, issn, isbn, doi, url,
                                   scopus_eid, openalex_id, terindeks_scopus, top10, sitasi, sumber, rank_sumber)
    values (v_judul, v_tahun, v_tgl, v_jenis, v_skala, v_per, v_kat,
            private.sir_teks(p->>'venue', 500), private.sir_teks(p->>'penerbit', 300), private.sir_teks(p->>'issn', 40),
            private.sir_teks(p->>'isbn', 60), v_doi, v_url, v_eid, v_oa,
            v_sumber in ('scopus','impor_scopus','sinta_scopus'), coalesce((p->>'top10')::boolean, false), v_sitasi,
            array[v_sumber], v_rank)
    returning id into v_id;
    v_baru := true;
  else
    v_id := k.id;
    v_unggul := v_rank <= k.rank_sumber;          -- sumber setara/lebih dipercaya → boleh menimpa klasifikasi
    update sirisma.pub_karya x set
      judul         = case when v_unggul and v_rank < k.rank_sumber then v_judul else x.judul end,
      tahun         = case when v_unggul and v_tahun is not null then v_tahun else coalesce(x.tahun, v_tahun) end,
      tanggal       = case when v_unggul and v_tgl is not null then v_tgl else coalesce(x.tanggal, v_tgl) end,
      jenis         = case when v_unggul then v_jenis else x.jenis end,
      skala         = case when v_unggul and v_skala is not null then v_skala else coalesce(x.skala, v_skala) end,
      peringkat     = case when v_unggul and v_per is not null then v_per else coalesce(x.peringkat, v_per) end,
      kategori_buku = case when v_unggul and v_kat is not null then v_kat else coalesce(x.kategori_buku, v_kat) end,
      venue         = case when v_unggul and private.sir_teks(p->>'venue', 500) is not null then private.sir_teks(p->>'venue', 500)
                           else coalesce(x.venue, private.sir_teks(p->>'venue', 500)) end,
      penerbit      = coalesce(x.penerbit, private.sir_teks(p->>'penerbit', 300)),
      issn          = coalesce(x.issn, private.sir_teks(p->>'issn', 40)),
      isbn          = coalesce(x.isbn, private.sir_teks(p->>'isbn', 60)),
      doi           = coalesce(x.doi, case when v_doi is not null and not exists (select 1 from sirisma.pub_karya y where y.doi = v_doi) then v_doi end),
      url           = coalesce(x.url, v_url),
      scopus_eid    = coalesce(x.scopus_eid, case when v_eid is not null and not exists (select 1 from sirisma.pub_karya y where y.scopus_eid = v_eid) then v_eid end),
      openalex_id   = coalesce(x.openalex_id, case when v_oa is not null and not exists (select 1 from sirisma.pub_karya y where y.openalex_id = v_oa) then v_oa end),
      terindeks_scopus = x.terindeks_scopus or v_sumber in ('scopus','impor_scopus','sinta_scopus'),
      top10         = x.top10 or coalesce((p->>'top10')::boolean, false),
      sitasi        = greatest(x.sitasi, v_sitasi),
      sumber        = (select array_agg(distinct e order by e) from unnest(x.sumber || v_sumber) e),
      rank_sumber   = least(x.rank_sumber, v_rank),
      diperbarui_at = now()
    where x.id = v_id;
  end if;

  if p_orang is not null then
    insert into sirisma.pub_karya_dosen (karya_id, orang_id, sumber) values (v_id, p_orang, array[v_sumber])
    on conflict on constraint pub_karya_dosen_pkey do update
      set sumber = (select array_agg(distinct e order by e) from unnest(sirisma.pub_karya_dosen.sumber || v_sumber) e);
  end if;
  karya_id := v_id; baru := v_baru;
  return next;
end $$;
revoke all on function private.pub_gabung(jsonb, uuid) from public, anon, authenticated;

-- Metrik bulan berjalan (nilai null tidak menimpa nilai yang sudah ada).
create or replace function private.pub_simpan_metrik(p_orang uuid, m jsonb, p_sumber text default 'gas', p_bulan date default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_bulan date := coalesce(p_bulan, date_trunc('month', (now() at time zone 'Asia/Jakarta'))::date);
  f text;
  v jsonb := '{}'::jsonb;
begin
  if m is null or jsonb_typeof(m) <> 'object' then return; end if;
  foreach f in array array['sinta_overall','sinta_3yr','affil_overall','affil_3yr','scopus_h','scopus_dokumen','scopus_sitasi',
                           'scholar_h','scholar_i10','scholar_sitasi'] loop
    begin
      if m ? f and nullif(m->>f, '') is not null and (m->>f)::numeric >= 0 and (m->>f)::numeric < 100000000 then
        v := v || jsonb_build_object(f, round((m->>f)::numeric)::int);
      end if;
    exception when others then null;
    end;
  end loop;
  if v = '{}'::jsonb then return; end if;
  insert into sirisma.pub_metrik as t (orang_id, bulan, sinta_overall, sinta_3yr, affil_overall, affil_3yr, scopus_h, scopus_dokumen,
                                       scopus_sitasi, scholar_h, scholar_i10, scholar_sitasi, sumber)
  values (p_orang, v_bulan, (v->>'sinta_overall')::int, (v->>'sinta_3yr')::int, (v->>'affil_overall')::int, (v->>'affil_3yr')::int,
          (v->>'scopus_h')::int, (v->>'scopus_dokumen')::int, (v->>'scopus_sitasi')::int,
          (v->>'scholar_h')::int, (v->>'scholar_i10')::int, (v->>'scholar_sitasi')::int, p_sumber)
  on conflict (orang_id, bulan) do update set
    sinta_overall  = coalesce(excluded.sinta_overall, t.sinta_overall),
    sinta_3yr      = coalesce(excluded.sinta_3yr, t.sinta_3yr),
    affil_overall  = coalesce(excluded.affil_overall, t.affil_overall),
    affil_3yr      = coalesce(excluded.affil_3yr, t.affil_3yr),
    scopus_h       = coalesce(excluded.scopus_h, t.scopus_h),
    scopus_dokumen = coalesce(excluded.scopus_dokumen, t.scopus_dokumen),
    scopus_sitasi  = coalesce(excluded.scopus_sitasi, t.scopus_sitasi),
    scholar_h      = coalesce(excluded.scholar_h, t.scholar_h),
    scholar_i10    = coalesce(excluded.scholar_i10, t.scholar_i10),
    scholar_sitasi = coalesce(excluded.scholar_sitasi, t.scholar_sitasi),
    sumber         = excluded.sumber,
    diperbarui_at  = now();
end $$;
revoke all on function private.pub_simpan_metrik(uuid, jsonb, text, date) from public, anon, authenticated;

-- ================================================================ GERBANG (GAS, anon + token)
-- Daftar dosen yang di-fetch + pengaturan. Juga mencatat kontak GAS terakhir.
create or replace function gerbang.pub_dosen(p_token text, p_versi text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare g private.pub_gerbang%rowtype;
begin
  perform private.pub_cek_token(p_token);
  update private.pub_gerbang set kontak_terakhir_at = now(), versi_gas = left(coalesce(p_versi, versi_gas), 60) where id = 1
  returning * into g;
  return jsonb_build_object(
    'tahun_mulai', private.pub_tahun_mulai(),
    'diminta_at', g.diminta_at,
    'berjalan', (select jsonb_build_object('id', l.id, 'mulai', l.mulai, 'dosen_selesai', l.dosen_selesai, 'dosen_total', l.dosen_total)
                 from sirisma.pub_log l where l.status = 'berjalan' order by l.id desc limit 1),
    'terakhir_selesai', (select max(l.selesai) from sirisma.pub_log l where l.status in ('selesai','sebagian')),
    'dosen', coalesce((
      select jsonb_agg(jsonb_build_object(
        'orang_id', o.id, 'kode', d.kode_dosen, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
        'id_sinta', pd.id_sinta, 'id_scopus', to_jsonb(pd.id_scopus), 'id_scholar', pd.id_scholar,
        'id_openalex', to_jsonb(pd.id_openalex), 'openalex_tolak', to_jsonb(pd.openalex_tolak), 'orcid', pd.orcid)
        order by d.kode_dosen nulls last, o.nama)
      from sirisma.pub_dosen pd join core.orang o on o.id = pd.orang_id left join core.dosen d on d.orang_id = o.id
      where pd.aktif), '[]'::jsonb),
    'prodi', coalesce((select jsonb_agg(jsonb_build_object('id', sp.id, 'url', sp.url, 'universitas', sp.universitas,
                                                           'prodi', sp.prodi, 'jenjang', sp.jenjang) order by sp.ugm desc, sp.jenjang, sp.universitas)
                       from sirisma.sinta_prodi sp where sp.url is not null), '[]'::jsonb));
end $$;

-- Mulai satu putaran pengambilan. Putaran 'berjalan' yang macet > 12 jam ditutup sebagai 'gagal'.
create or replace function gerbang.pub_mulai(p_token text, p_pemicu text, p_tahun_dari smallint, p_versi text, p_total int)
returns bigint language plpgsql security definer set search_path = '' as $$
declare v_id bigint;
begin
  perform private.pub_cek_token(p_token);
  update sirisma.pub_log set status = 'gagal', selesai = now(),
         galat = galat || jsonb_build_array('Putaran tidak selesai (tidak ada kabar dari GAS > 12 jam).')
  where status = 'berjalan' and mulai < now() - interval '12 hours';
  insert into sirisma.pub_log (pemicu, tahun_dari, versi, dosen_total)
  values (case when p_pemicu in ('bulanan','manual','permintaan') then p_pemicu else 'manual' end,
          p_tahun_dari, left(p_versi, 60), greatest(0, coalesce(p_total, 0)))
  returning id into v_id;
  update private.pub_gerbang set diminta_at = null, kontak_terakhir_at = now() where id = 1 and p_pemicu = 'permintaan';
  return v_id;
end $$;

-- Terima hasil satu dosen: {karya: [...], metrik: {...}, openalex_ditemukan: ["A…"], per_sumber: {scopus: n, …}, galat: [...]}
create or replace function gerbang.pub_terima(p_token text, p_log bigint, p_orang uuid, p_paket jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  it jsonb;
  r record;
  v_baru int := 0; v_ubah int := 0;
  v_oa text[];
  v_ps jsonb := coalesce(p_paket->'per_sumber', '{}'::jsonb);
begin
  perform private.pub_cek_token(p_token);
  if not exists (select 1 from sirisma.pub_dosen where orang_id = p_orang) then
    raise exception 'Dosen % tidak terdaftar di sumber publikasi.', p_orang;
  end if;
  if jsonb_typeof(p_paket->'karya') = 'array' then
    if jsonb_array_length(p_paket->'karya') > 3000 then raise exception 'Terlalu banyak karya dalam satu paket (maks 3000).'; end if;
    for it in select * from jsonb_array_elements(p_paket->'karya') loop
      select * into r from private.pub_gabung(it, p_orang);
      if r.karya_id is not null then
        if r.baru then v_baru := v_baru + 1; else v_ubah := v_ubah + 1; end if;
      end if;
    end loop;
  end if;
  perform private.pub_simpan_metrik(p_orang, p_paket->'metrik');
  -- ID OpenAlex yang ditemukan GAS lewat DOI karya Scopus/SINTA (kecuali yang ditolak superadmin)
  if jsonb_typeof(p_paket->'openalex_ditemukan') = 'array' then
    select array_agg(distinct x) into v_oa
    from jsonb_array_elements_text(p_paket->'openalex_ditemukan') x where x ~ '^A[0-9]{4,14}$';
    if v_oa is not null then
      update sirisma.pub_dosen pd set id_openalex = (
        select coalesce(array_agg(distinct e order by e), '{}') from (
          select e from unnest(pd.id_openalex || v_oa) e where not (e = any (pd.openalex_tolak)) limit 12) z)
      where pd.orang_id = p_orang;
    end if;
  end if;
  if p_log is not null then
    update sirisma.pub_log l set
      dosen_selesai = l.dosen_selesai + 1,
      karya_baru = l.karya_baru + v_baru,
      karya_diperbarui = l.karya_diperbarui + v_ubah,
      per_sumber = (select coalesce(jsonb_object_agg(k, coalesce((l.per_sumber->>k)::int, 0) + coalesce((v_ps->>k)::int, 0)), '{}'::jsonb)
                    from (select jsonb_object_keys(l.per_sumber || v_ps) k) z),
      galat = case when jsonb_typeof(p_paket->'galat') = 'array' and jsonb_array_length(l.galat) < 200
                   then l.galat || (select coalesce(jsonb_agg(left(g, 300)), '[]'::jsonb)
                                    from (select g from jsonb_array_elements_text(p_paket->'galat') g limit 20) z)
                   else l.galat end
    where l.id = p_log;
  end if;
  update private.pub_gerbang set kontak_terakhir_at = now() where id = 1;
  return jsonb_build_object('baru', v_baru, 'diperbarui', v_ubah);
end $$;

-- Skor SINTA prodi pembanding: [{id, skor_overall, skor_3yr, produktivitas, produktivitas_3yr}]
create or replace function gerbang.pub_terima_prodi(p_token text, p_daftar jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare it jsonb; n int := 0;
begin
  perform private.pub_cek_token(p_token);
  if jsonb_typeof(p_daftar) <> 'array' then return 0; end if;
  for it in select * from jsonb_array_elements(p_daftar) loop
    begin
      update sirisma.sinta_prodi sp set
        skor_overall = coalesce(nullif(it->>'skor_overall', '')::int, sp.skor_overall),
        skor_3yr     = coalesce(nullif(it->>'skor_3yr', '')::int, sp.skor_3yr),
        produktivitas     = coalesce(nullif(it->>'produktivitas', '')::int, sp.produktivitas),
        produktivitas_3yr = coalesce(nullif(it->>'produktivitas_3yr', '')::int, sp.produktivitas_3yr),
        per_tanggal  = (now() at time zone 'Asia/Jakarta')::date
      where sp.id = (it->>'id')::uuid and coalesce(nullif(it->>'skor_overall', '')::int, 0) > 0;
      if found then n := n + 1; end if;
    exception when others then null;
    end;
  end loop;
  return n;
end $$;

create or replace function gerbang.pub_selesai(p_token text, p_log bigint, p_status text, p_catatan text default null, p_galat jsonb default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.pub_cek_token(p_token);
  update sirisma.pub_log l set
    status = case when p_status in ('selesai','sebagian','gagal') then p_status else 'selesai' end,
    selesai = now(),
    catatan = left(p_catatan, 1000),
    galat = case when jsonb_typeof(p_galat) = 'array' then l.galat || p_galat else l.galat end
  where l.id = p_log;
end $$;

revoke all on function gerbang.pub_dosen(text, text), gerbang.pub_mulai(text, text, smallint, text, int),
  gerbang.pub_terima(text, bigint, uuid, jsonb), gerbang.pub_terima_prodi(text, jsonb),
  gerbang.pub_selesai(text, bigint, text, text, jsonb) from public;
grant execute on function gerbang.pub_dosen(text, text), gerbang.pub_mulai(text, text, smallint, text, int),
  gerbang.pub_terima(text, bigint, uuid, jsonb), gerbang.pub_terima_prodi(text, jsonb),
  gerbang.pub_selesai(text, bigint, text, text, jsonb) to anon, authenticated, service_role;

-- ================================================================ RPC DASHBOARD (pejabat + admin)
-- Satu paket data untuk rentang tahun: karya (sudah dikoreksi), dosen + metrik, artikel SIRISMA terbit, prodi, status sinkron.
create or replace function sirisma.pub_data(p_dari smallint default null, p_sampai smallint default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_sampai smallint := coalesce(p_sampai, extract(year from (now() at time zone 'Asia/Jakarta'))::smallint);
  v_dari   smallint := coalesce(p_dari, v_sampai - 4);
  v_sup    boolean := private.is_superadmin();
  g        private.pub_gerbang%rowtype;
begin
  perform private.pub_cek_lihat();
  if v_dari > v_sampai then v_dari := v_sampai; end if;
  if v_sampai - v_dari > 30 then v_dari := v_sampai - 30; end if;
  select * into g from private.pub_gerbang where id = 1;
  return jsonb_build_object(
    'dari', v_dari, 'sampai', v_sampai, 'superadmin', v_sup,
    'hari_ini', (now() at time zone 'Asia/Jakarta')::date,
    'dosen', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id, 'kode', d.kode_dosen, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
        'kbk', d.kbk, 'homebase', nullif(btrim(d.prodi_homebase), ''), 'aktif', coalesce(pd.aktif, false),
        'id_sinta', pd.id_sinta, 'id_scopus', to_jsonb(coalesce(pd.id_scopus, '{}')), 'id_scholar', pd.id_scholar,
        'id_openalex', to_jsonb(coalesce(pd.id_openalex, '{}')), 'openalex_tolak', to_jsonb(coalesce(pd.openalex_tolak, '{}')),
        'orcid', pd.orcid, 'catatan', pd.catatan,
        'metrik', (select jsonb_agg(to_jsonb(m) - 'orang_id' - 'diperbarui_at' order by m.bulan)
                   from sirisma.pub_metrik m where m.orang_id = o.id and m.bulan >= make_date(v_dari - 1, 1, 1)))
        order by o.nama)
      from core.dosen d join core.orang o on o.id = d.orang_id
      left join sirisma.pub_dosen pd on pd.orang_id = o.id
      where pd.orang_id is not null or (o.aktif and d.status in ('Aktif','','Tugas Belajar'))), '[]'::jsonb),
    'karya', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', k.id, 'judul', k.judul,
        'tahun', coalesce((k.koreksi->>'tahun')::smallint, k.tahun), 'tanggal', k.tanggal,
        'jenis', coalesce(k.koreksi->>'jenis', k.jenis), 'skala', coalesce(k.koreksi->>'skala', k.skala),
        'peringkat', coalesce(k.koreksi->>'peringkat', k.peringkat), 'kategori_buku', coalesce(k.koreksi->>'kategori_buku', k.kategori_buku),
        'venue', k.venue, 'penerbit', k.penerbit, 'isbn', k.isbn, 'doi', k.doi, 'url', k.url, 'scopus', k.terindeks_scopus,
        'top10', k.top10, 'sitasi', k.sitasi, 'sumber', to_jsonb(k.sumber),
        'dikoreksi', k.koreksi <> '{}'::jsonb, 'disembunyikan', k.disembunyikan, 'alasan', k.alasan_sembunyi,
        'dosen', (select coalesce(jsonb_agg(kd.orang_id), '[]'::jsonb) from sirisma.pub_karya_dosen kd where kd.karya_id = k.id and not kd.ditolak),
        'dosen_ditolak', case when v_sup then (select jsonb_agg(kd.orang_id) from sirisma.pub_karya_dosen kd where kd.karya_id = k.id and kd.ditolak) end,
        'sirisma_id', (select a.id from sirisma.artikel a
                       where a.terbit and (private.pub_doi_dari_url(a.url_publikasi) = k.doi or private.pub_norm(a.judul) = k.judul_norm)
                       order by a.tanggal_terbit nulls last limit 1))
        order by coalesce((k.koreksi->>'tahun')::smallint, k.tahun) desc, k.tanggal desc nulls last, k.id desc)
      from sirisma.pub_karya k
      where coalesce((k.koreksi->>'tahun')::smallint, k.tahun) between v_dari and v_sampai
        and (v_sup or not k.disembunyikan)
        and exists (select 1 from sirisma.pub_karya_dosen kd where kd.karya_id = k.id and not kd.ditolak)), '[]'::jsonb),
    -- Artikel SIRISMA Published yang TIDAK ditemukan di hasil fetch (tambahan dari SIRISMA)
    'sirisma', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id, 'judul', a.judul, 'tahun', a.tahun, 'tanggal', a.tanggal_terbit, 'tipe', a.tipe, 'indeksasi', a.indeksasi,
        'kategori', i.kategori, 'grup', i.grup, 'venue', a.venue, 'url', a.url_publikasi, 'sumber_ta', a.sumber,
        'dosen', (select coalesce(jsonb_agg(distinct p.orang_id), '[]'::jsonb) from sirisma.penulis p
                  join core.dosen dd on dd.orang_id = p.orang_id where p.artikel_id = a.id))
        order by a.tanggal_terbit desc nulls last)
      from sirisma.artikel a join sirisma.indeksasi i on i.kode = a.indeksasi
      where a.terbit and a.tahun between v_dari and v_sampai
        and not exists (
          select 1 from sirisma.pub_karya k
          where not k.disembunyikan
            and ((private.pub_doi_dari_url(a.url_publikasi) is not null and k.doi = private.pub_doi_dari_url(a.url_publikasi))
                 or k.judul_norm = private.pub_norm(a.judul)))), '[]'::jsonb),
    'prodi', coalesce((select jsonb_agg(jsonb_build_object('universitas', sp.universitas, 'prodi', sp.prodi, 'jenjang', sp.jenjang,
                         'skor_overall', sp.skor_overall, 'skor_3yr', sp.skor_3yr, 'produktivitas', sp.produktivitas,
                         'produktivitas_3yr', sp.produktivitas_3yr, 'ugm', sp.ugm, 'per_tanggal', sp.per_tanggal, 'url', sp.url)
                         order by sp.jenjang, sp.skor_overall desc)
                       from sirisma.sinta_prodi sp), '[]'::jsonb),
    'sinkron', jsonb_build_object(
      'tahun_mulai', private.pub_tahun_mulai(),
      'tahun_mulai_atur', g.tahun_mulai,
      'diminta_at', g.diminta_at, 'diminta_oleh', case when v_sup then g.diminta_oleh end,
      'kontak_terakhir_at', g.kontak_terakhir_at, 'versi_gas', g.versi_gas,
      'token_ada', g.token_hash is not null, 'token_dibuat_at', g.token_dibuat_at,
      'jumlah_karya', (select count(*) from sirisma.pub_karya where not disembunyikan),
      'log', coalesce((select jsonb_agg(to_jsonb(l) - case when v_sup then 'x' else 'galat' end order by l.id desc)
                       from (select * from sirisma.pub_log order by id desc limit 12) l), '[]'::jsonb)));
end $$;

-- ---------------------------------------------------------------- superadmin
create or replace function sirisma.pub_buat_token()
returns text language plpgsql security definer set search_path = '' as $$
declare v_token text;
begin
  perform private.sir_cek_superadmin('membuat token GAS publikasi');
  v_token := 'pub_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  update private.pub_gerbang set token_hash = encode(sha256(convert_to(v_token, 'UTF8')), 'hex'),
         token_dibuat_at = now(), token_dibuat_oleh = private.email_saya() where id = 1;
  return v_token;
end $$;

-- {tahun_mulai: 2021 | null}
create or replace function sirisma.pub_atur(p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v smallint;
begin
  perform private.sir_cek_superadmin('mengubah pengaturan pengambilan publikasi');
  if p ? 'tahun_mulai' then
    v := nullif(p->>'tahun_mulai', '')::smallint;
    if v is not null and (v < 2000 or v > extract(year from now())::int) then raise exception 'Tahun mulai tidak valid.'; end if;
    update private.pub_gerbang set tahun_mulai = v where id = 1;
  end if;
end $$;

-- Tombol "Ambil data sekarang": GAS memeriksa permintaan tiap 15 menit (pemicu cekPermintaan).
create or replace function sirisma.pub_minta_ambil()
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare v timestamptz;
begin
  perform private.sir_cek_superadmin('meminta pengambilan data publikasi');
  if exists (select 1 from sirisma.pub_log where status = 'berjalan' and mulai > now() - interval '12 hours') then
    raise exception 'Pengambilan data sedang berjalan. Tunggu hingga selesai.';
  end if;
  update private.pub_gerbang set diminta_at = now(), diminta_oleh = private.email_saya() where id = 1 returning diminta_at into v;
  return v;
end $$;

-- Identitas peneliti satu dosen: {id_sinta, id_scopus: [..], id_scholar, id_openalex: [..], openalex_tolak: [..], orcid, aktif, catatan}
create or replace function sirisma.pub_simpan_dosen(p_orang uuid, p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.sir_cek_superadmin('mengubah identitas peneliti dosen');
  v_scopus text[]; v_oa text[]; v_tolak text[];
  v_sinta text := nullif(btrim(coalesce(p->>'id_sinta', '')), '');
  v_scholar text := nullif(btrim(coalesce(p->>'id_scholar', '')), '');
  v_orcid text := nullif(upper(btrim(regexp_replace(coalesce(p->>'orcid', ''), '^https?://orcid\.org/', '', 'i'))), '');
begin
  if not exists (select 1 from core.dosen where orang_id = p_orang) then raise exception 'Bukan dosen terdaftar.'; end if;
  select coalesce(array_agg(distinct btrim(x)), '{}') into v_scopus from jsonb_array_elements_text(coalesce(p->'id_scopus', '[]')) x where btrim(x) <> '';
  select coalesce(array_agg(distinct regexp_replace(btrim(x), '^https?://openalex\.org/', '')), '{}') into v_oa
    from jsonb_array_elements_text(coalesce(p->'id_openalex', '[]')) x where btrim(x) <> '';
  select coalesce(array_agg(distinct regexp_replace(btrim(x), '^https?://openalex\.org/', '')), '{}') into v_tolak
    from jsonb_array_elements_text(coalesce(p->'openalex_tolak', '[]')) x where btrim(x) <> '';
  if exists (select 1 from unnest(v_scopus) x where x !~ '^[0-9]{6,15}$') then raise exception 'ID Scopus harus angka 6–15 digit.'; end if;
  if exists (select 1 from unnest(v_oa || v_tolak) x where x !~ '^A[0-9]{4,14}$') then raise exception 'ID OpenAlex berbentuk A diikuti angka (mis. A5086120087).'; end if;
  if v_sinta is not null and v_sinta !~ '^[0-9]{1,10}$' then raise exception 'ID SINTA harus angka.'; end if;
  if v_scholar is not null and v_scholar !~ '^[A-Za-z0-9_-]{12}$' then raise exception 'ID Google Scholar terdiri dari 12 karakter (parameter user= di URL profil).'; end if;
  if v_orcid is not null and v_orcid !~ '^[0-9]{4}-[0-9]{4}-[0-9]{4}-[0-9]{3}[0-9X]$' then raise exception 'ORCID tidak valid (0000-0000-0000-0000).'; end if;
  v_oa := array(select x from unnest(v_oa) x where not (x = any (v_tolak)));
  insert into sirisma.pub_dosen as t (orang_id, id_sinta, id_scopus, id_scholar, id_openalex, openalex_tolak, orcid, aktif, catatan, diubah_oleh)
  values (p_orang, v_sinta, v_scopus, v_scholar, v_oa, v_tolak, v_orcid, coalesce((p->>'aktif')::boolean, true),
          private.sir_teks(p->>'catatan', 500), v_me)
  on conflict (orang_id) do update set id_sinta = excluded.id_sinta, id_scopus = excluded.id_scopus, id_scholar = excluded.id_scholar,
    id_openalex = excluded.id_openalex, openalex_tolak = excluded.openalex_tolak, orcid = excluded.orcid, aktif = excluded.aktif,
    catatan = excluded.catatan, diubah_oleh = excluded.diubah_oleh;
end $$;

-- Koreksi satu karya: {jenis, skala, peringkat, kategori_buku, tahun} (null/"" = kembali ke hasil fetch), disembunyikan, alasan,
-- tolak_dosen: [orang_id] (atribusi salah), pulihkan_dosen: [orang_id].
create or replace function sirisma.pub_koreksi(p_id bigint, p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_kor jsonb := '{}'::jsonb;
  f text;
  v text;
begin
  perform private.sir_cek_superadmin('mengoreksi data publikasi');
  if not exists (select 1 from sirisma.pub_karya where id = p_id) then raise exception 'Karya tidak ditemukan.'; end if;
  if p ? 'koreksi' then
    foreach f in array array['jenis','skala','peringkat','kategori_buku','tahun'] loop
      v := nullif(btrim(coalesce(p->'koreksi'->>f, '')), '');
      if v is null then continue; end if;
      if f = 'jenis' and v not in ('jurnal','prosiding','buku','bab_buku') then raise exception 'Jenis tidak valid.'; end if;
      if f = 'skala' and v not in ('internasional','nasional') then raise exception 'Skala tidak valid.'; end if;
      if f = 'peringkat' and v not in ('q1','q2','q3','q4','non_q','s1','s2','s3','s4','s5','s6','non_sinta') then raise exception 'Peringkat tidak valid.'; end if;
      if f = 'kategori_buku' and v not in ('ajar','referensi','monograf','lainnya') then raise exception 'Kategori buku tidak valid.'; end if;
      if f = 'tahun' and (v !~ '^[0-9]{4}$' or v::int not between 1950 and 2100) then raise exception 'Tahun tidak valid.'; end if;
      v_kor := v_kor || jsonb_build_object(f, v);
    end loop;
    update sirisma.pub_karya set koreksi = v_kor where id = p_id;
  end if;
  if p ? 'disembunyikan' then
    update sirisma.pub_karya set disembunyikan = coalesce((p->>'disembunyikan')::boolean, false),
           alasan_sembunyi = case when coalesce((p->>'disembunyikan')::boolean, false) then private.sir_teks(p->>'alasan', 300) end
    where id = p_id;
  end if;
  if jsonb_typeof(p->'tolak_dosen') = 'array' then
    update sirisma.pub_karya_dosen set ditolak = true
    where karya_id = p_id and orang_id in (select (x)::uuid from jsonb_array_elements_text(p->'tolak_dosen') x);
  end if;
  if jsonb_typeof(p->'pulihkan_dosen') = 'array' then
    update sirisma.pub_karya_dosen set ditolak = false
    where karya_id = p_id and orang_id in (select (x)::uuid from jsonb_array_elements_text(p->'pulihkan_dosen') x);
  end if;
  insert into core.audit_log (aktor_email, aktor_id, skema, tabel, aksi, baris_id, data_baru)
  values (private.email_saya(), private.orang_saya(), 'sirisma', 'pub_karya', 'KOREKSI', p_id::text, p);
end $$;

revoke all on function sirisma.pub_data(smallint, smallint), sirisma.pub_buat_token(), sirisma.pub_atur(jsonb), sirisma.pub_minta_ambil(),
  sirisma.pub_simpan_dosen(uuid, jsonb), sirisma.pub_koreksi(bigint, jsonb) from public, anon;
grant execute on function sirisma.pub_data(smallint, smallint), sirisma.pub_buat_token(), sirisma.pub_atur(jsonb), sirisma.pub_minta_ambil(),
  sirisma.pub_simpan_dosen(uuid, jsonb), sirisma.pub_koreksi(bigint, jsonb) to authenticated;

notify pgrst, 'reload schema';
