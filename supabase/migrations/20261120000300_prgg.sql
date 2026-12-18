-- =====================================================================
-- MyDTGD v2.0 — 12 · SIPINTAS Proyek Rekayasa Geodesi-Geomatika (PRGG)
--   Pengganti spreadsheet "Penilaian PRGG" (Sheet1) + GAS Upload_NilaiPRGG_V1.
--   * Penilaian per KELOMPOK: satu formulir per kelompok per komponen
--     (Pembimbing, Penguji 1, Penguji 2), skor 0–100 per mahasiswa per butir.
--   * Satu rubrik (11 CPMK) per periode, dipakai ketiga penilai.
--       nilai komponen (0–100) = Σ(bobot_butir × skor) / Σ bobot_butir   (sheet: SUM/11)
--       kontribusi            = bobot_komponen × nilai komponen / 100
--       nilai akhir PRGG       = Σ kontribusi (hanya bila semua komponen lengkap)
--     Periode 2025/2026: Pembimbing 50 · Penguji 1 25 · Penguji 2 25  (sheet: BN)
--   * Kelompok menyimpan judul topik + 6 tautan (proposal, lap. pendahuluan,
--     lap. antara, lap. akhir, poster, produk). Pembimbing = penilai komponen
--     "pembimbing" (tidak disimpan dua kali).
--   * Penugasan penilai per kelompok per komponen (pengganti kode N–P + rumus IF
--     email BQ–BS). Satu dosen hanya boleh memegang satu peran per kelompok.
--   * Entry data admin lewat RPC impor CSV (prgg_impor_kelompok) — tendik tidak
--     menyentuh backend lagi. Nilai hanya ditulis lewat RPC (prgg_kirim_nilai).
--   * Pola sama dengan modul Kemah Kerja (kk_*), tabel terpisah (keputusan
--     Calvin 20 Nov 2026).
-- Jalankan SETELAH migrasi 01–11 (termasuk 20261120000100_kemah_kerja.sql).
-- Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Skala huruf PRGG (= rumus IF kolom BO sheet, sama dengan skripsi/KK)
--    Cakupan akses 'prgg' sudah disiapkan migrasi KK.
-- ---------------------------------------------------------------------
insert into sipintas.skala_huruf (jenis, huruf, batas_bawah) values
  ('prgg','A',80), ('prgg','A-',77.5), ('prgg','A/B',75), ('prgg','B+',72.5), ('prgg','B',70), ('prgg','B-',67.5),
  ('prgg','B/C',65), ('prgg','C+',62.5), ('prgg','C',60), ('prgg','C-',57.5), ('prgg','C/D',55), ('prgg','D+',52.5),
  ('prgg','D',50), ('prgg','E',0)
on conflict (jenis, huruf) do update set batas_bawah = excluded.batas_bawah;

-- ---------------------------------------------------------------------
-- 2. Tabel
-- ---------------------------------------------------------------------
create table if not exists sipintas.prgg_periode (
  id               uuid primary key default gen_random_uuid(),
  kode             text not null unique check (kode ~ '^[0-9]{4}/[0-9]{4}( [A-Za-z0-9-]+)?$'),  -- mis. 2025/2026
  nama             text not null check (btrim(nama) <> ''),
  semester         text check (semester in ('gasal','genap','antara')),
  tanggal_mulai    date,
  tanggal_selesai  date,
  status           text not null default 'persiapan' check (status in ('persiapan','berjalan','selesai')),
  dikunci          boolean not null default false,   -- true = semua data & nilai beku
  catatan          text,
  sumber           text not null default 'sipintas' check (sumber in ('sipintas','impor_sheet')),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  check (tanggal_selesai is null or tanggal_mulai is null or tanggal_selesai >= tanggal_mulai)
);
comment on table sipintas.prgg_periode is 'Satu baris per pelaksanaan PRGG (tahun ajaran/semester).';

create table if not exists sipintas.prgg_komponen (
  id             integer generated always as identity primary key,
  periode_id     uuid not null references sipintas.prgg_periode(id) on delete cascade,
  kode           text not null check (kode ~ '^[a-z][a-z0-9_]*$'),   -- juga nama kolom penilai di CSV
  nama           text not null,
  urutan         smallint not null,
  bobot          numeric(6,3) not null check (bobot > 0 and bobot <= 100),   -- % dari nilai akhir
  peran_penilai  text,                 -- label kartu: Dosen Pembimbing / Dosen Penguji 1 …
  dibuka         boolean not null default true,   -- false = kartu tidak tampil & nilai tidak bisa dikirim dosen
  petunjuk       text,
  unique (periode_id, kode),
  unique (periode_id, urutan)
);

-- Rubrik: satu set butir per periode, dipakai semua komponen (penilai)
create table if not exists sipintas.prgg_butir (
  id          integer generated always as identity primary key,
  periode_id  uuid not null references sipintas.prgg_periode(id) on delete cascade,
  no          smallint not null check (no > 0),
  pi          text,                   -- performance indicator (SO), mis. "c1,k1"
  clo         text,                   -- CPMK, mis. "CPMK-1: …"
  uraian      text not null,          -- indikator yang dinilai
  rubrik      text[],                 -- deskriptor [Sangat baik 80–100, Baik 70–79, Cukup 60–69, Kurang <60]
  bobot       numeric(8,4) not null default 1 check (bobot > 0),   -- bobot relatif (sheet: sama rata)
  unique (periode_id, no)
);

create table if not exists sipintas.prgg_kelompok (
  id                    uuid primary key default gen_random_uuid(),
  periode_id            uuid not null references sipintas.prgg_periode(id) on delete cascade,
  no                    smallint not null check (no > 0),
  judul                 text,          -- judul topik PRGG
  link_proposal         text check (link_proposal         ~* '^https?://'),
  link_lap_pendahuluan  text check (link_lap_pendahuluan  ~* '^https?://'),
  link_lap_antara       text check (link_lap_antara       ~* '^https?://'),
  link_lap_akhir        text check (link_lap_akhir        ~* '^https?://'),
  link_poster           text check (link_poster           ~* '^https?://'),
  link_produk           text check (link_produk           ~* '^https?://'),
  catatan               text,
  updated_at            timestamptz not null default now(),
  unique (periode_id, no)
);

create table if not exists sipintas.prgg_anggota (
  kelompok_id      uuid not null references sipintas.prgg_kelompok(id) on delete cascade,
  mahasiswa_id     uuid not null references core.orang(id),
  periode_id       uuid not null references sipintas.prgg_periode(id),   -- diisi trigger
  urutan           smallint,
  status           text not null default 'aktif' check (status in ('aktif','mundur')),
  nilai_tercatat   numeric(6,2),   -- nilai akhir yang DILAPORKAN sheet (kolom BN, pembanding)
  huruf_tercatat   text,           -- kolom BO
  catatan          text,
  primary key (kelompok_id, mahasiswa_id),
  unique (periode_id, mahasiswa_id)
);
create index if not exists prgg_anggota_mhs on sipintas.prgg_anggota (mahasiswa_id);

-- Penugasan + status penilaian: 1 baris per kelompok per komponen
create table if not exists sipintas.prgg_penilaian (
  id           uuid primary key default gen_random_uuid(),
  kelompok_id  uuid not null references sipintas.prgg_kelompok(id) on delete cascade,
  komponen_id  integer not null references sipintas.prgg_komponen(id) on delete cascade,
  penilai_id   uuid not null references core.orang(id),
  tanggal      date,
  dikunci      boolean not null default false,     -- true = final/terkirim
  dikirim_at   timestamptz,
  diisi_oleh   uuid references core.orang(id),
  sumber       text not null default 'sipintas' check (sumber in ('sipintas','admin','impor_sheet')),
  catatan      text,
  updated_at   timestamptz not null default now(),
  unique (kelompok_id, komponen_id)
);
create index if not exists prgg_penilaian_penilai on sipintas.prgg_penilaian (penilai_id);

create table if not exists sipintas.prgg_nilai (
  penilaian_id  uuid not null references sipintas.prgg_penilaian(id) on delete restrict,
  mahasiswa_id  uuid not null references core.orang(id),
  butir_id      integer not null references sipintas.prgg_butir(id),
  skor          numeric(5,2) not null check (skor between 0 and 100),
  primary key (penilaian_id, mahasiswa_id, butir_id)
);
create index if not exists prgg_nilai_mhs on sipintas.prgg_nilai (mahasiswa_id);

-- ---------------------------------------------------------------------
-- 3. Trigger: konsistensi & periode terkunci
-- ---------------------------------------------------------------------
create or replace function private.prgg_periode_kelompok(p_kelompok uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select k.periode_id from sipintas.prgg_kelompok k where k.id = p_kelompok
$$;

create or replace function private.prgg_periode_terkunci(p_periode uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select p.dikunci from sipintas.prgg_periode p where p.id = p_periode), false)
$$;

create or replace function private.prgg_cek_terbuka()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_per uuid; j jsonb := to_jsonb(coalesce(new, old));
begin
  if tg_table_name in ('prgg_kelompok', 'prgg_butir') then
    v_per := (j ->> 'periode_id')::uuid;
  elsif tg_table_name in ('prgg_anggota', 'prgg_penilaian') then
    v_per := private.prgg_periode_kelompok((j ->> 'kelompok_id')::uuid);
  else
    select private.prgg_periode_kelompok(p.kelompok_id) into v_per
    from sipintas.prgg_penilaian p where p.id = (j ->> 'penilaian_id')::uuid;
  end if;
  if private.prgg_periode_terkunci(v_per) and current_setting('mydtgd.prgg_buka', true) is distinct from 'ya' then
    raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000';
  end if;
  return coalesce(new, old);
end $$;

create or replace function private.prgg_isi_anggota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.periode_id := private.prgg_periode_kelompok(new.kelompok_id);
  if not exists (select 1 from core.mahasiswa m where m.orang_id = new.mahasiswa_id) then
    raise exception 'Anggota kelompok harus mahasiswa terdaftar.' using errcode = '23514';
  end if;
  return new;
end $$;

create or replace function private.prgg_cek_hapus_anggota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
             where p.kelompok_id = old.kelompok_id and n.mahasiswa_id = old.mahasiswa_id) then
    raise exception 'Mahasiswa ini sudah punya nilai di kelompok tersebut; ubah statusnya menjadi "mundur", jangan dihapus.'
      using errcode = '23503';
  end if;
  return old;
end $$;

create or replace function private.prgg_cek_penilaian()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from sipintas.prgg_komponen k
                 where k.id = new.komponen_id and k.periode_id = private.prgg_periode_kelompok(new.kelompok_id)) then
    raise exception 'Komponen tidak termasuk periode kelompok ini.' using errcode = '23514';
  end if;
  if not exists (select 1 from core.dosen d where d.orang_id = new.penilai_id)
     and not exists (select 1 from core.tamu g where g.orang_id = new.penilai_id) then
    raise exception 'Penilai harus dosen atau tamu terdaftar.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' and old.dikunci and new.dikunci
     and (new.penilai_id is distinct from old.penilai_id or new.kelompok_id <> old.kelompok_id
          or new.komponen_id <> old.komponen_id) then
    raise exception 'Penilaian sudah final; buka kunci dulu sebelum mengganti penilai.' using errcode = '55000';
  end if;
  new.updated_at := now();
  return new;
end $$;

-- Satu dosen satu peran per kelompok. Diperiksa di akhir transaksi (deferred) agar
-- pertukaran peran (pembimbing ⇄ penguji) dalam satu impor tetap bisa.
create or replace function private.prgg_cek_peran_unik()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from sipintas.prgg_penilaian p
             where p.kelompok_id = new.kelompok_id and p.penilai_id = new.penilai_id and p.id <> new.id) then
    raise exception 'Dosen ini sudah memegang peran lain di kelompok yang sama (pembimbing/penguji harus berbeda).'
      using errcode = '23505';
  end if;
  return null;
end $$;

drop trigger if exists trg_prgg_peran_unik on sipintas.prgg_penilaian;
create constraint trigger trg_prgg_peran_unik after insert or update of penilai_id, kelompok_id on sipintas.prgg_penilaian
  deferrable initially deferred for each row execute function private.prgg_cek_peran_unik();

drop trigger if exists trg_prgg_anggota_isi on sipintas.prgg_anggota;
create trigger trg_prgg_anggota_isi before insert or update on sipintas.prgg_anggota
  for each row execute function private.prgg_isi_anggota();
drop trigger if exists trg_prgg_anggota_hapus on sipintas.prgg_anggota;
create trigger trg_prgg_anggota_hapus before delete on sipintas.prgg_anggota
  for each row execute function private.prgg_cek_hapus_anggota();
drop trigger if exists trg_prgg_penilaian_cek on sipintas.prgg_penilaian;
create trigger trg_prgg_penilaian_cek before insert or update on sipintas.prgg_penilaian
  for each row execute function private.prgg_cek_penilaian();

do $$
declare t text;
begin
  foreach t in array array['prgg_kelompok','prgg_anggota','prgg_penilaian','prgg_nilai','prgg_butir'] loop
    execute format('drop trigger if exists trg_prgg_terbuka on sipintas.%I', t);
    execute format('create trigger trg_prgg_terbuka before insert or update or delete on sipintas.%I '
                   'for each row execute function private.prgg_cek_terbuka()', t);
  end loop;
end $$;

drop trigger if exists trg_upd on sipintas.prgg_periode;
create trigger trg_upd before update on sipintas.prgg_periode  for each row execute function private.set_updated_at();
drop trigger if exists trg_upd on sipintas.prgg_kelompok;
create trigger trg_upd before update on sipintas.prgg_kelompok for each row execute function private.set_updated_at();

drop trigger if exists trg_audit on sipintas.prgg_periode;
create trigger trg_audit after insert or update or delete on sipintas.prgg_periode   for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.prgg_komponen;
create trigger trg_audit after insert or update or delete on sipintas.prgg_komponen  for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.prgg_butir;
create trigger trg_audit after insert or update or delete on sipintas.prgg_butir     for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.prgg_kelompok;
create trigger trg_audit after insert or update or delete on sipintas.prgg_kelompok  for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.prgg_anggota;
create trigger trg_audit after insert or update or delete on sipintas.prgg_anggota   for each row execute function private.catat_audit('kelompok_id');
drop trigger if exists trg_audit on sipintas.prgg_penilaian;
create trigger trg_audit after insert or update or delete on sipintas.prgg_penilaian for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.prgg_nilai;
create trigger trg_audit after insert or update or delete on sipintas.prgg_nilai     for each row execute function private.catat_audit('penilaian_id');

-- ---------------------------------------------------------------------
-- 4. Fungsi bantu keamanan
-- ---------------------------------------------------------------------
create or replace function private.prgg_admin()
returns boolean language sql stable set search_path = '' as $$
  select private.admin_sipintas('prgg')
$$;

create or replace function private.prgg_pantau()
returns boolean language sql stable set search_path = '' as $$
  select private.pantau_sipintas('prgg')
$$;

-- Saya penilai (pembimbing/penguji) di kelompok ini?
create or replace function private.prgg_penilai_kelompok(p_kelompok uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.prgg_penilaian p
                 where p.kelompok_id = p_kelompok and p.penilai_id = private.orang_saya())
$$;

create or replace function private.prgg_boleh_lihat_kelompok(p_kelompok uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.prgg_pantau() or private.prgg_penilai_kelompok(p_kelompok)
$$;

-- Nilai per butir: pemantau/admin PRGG, atau penilai penilaian itu sendiri
create or replace function private.prgg_boleh_lihat_penilaian(p_penilaian uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.prgg_pantau()
      or exists (select 1 from sipintas.prgg_penilaian p
                 where p.id = p_penilaian and p.penilai_id = private.orang_saya())
$$;

-- Nama/NIM mahasiswa boleh dilihat penilai kelompoknya (versi KK + PRGG)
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
$$;

-- Profil & hak saya (versi KK + prgg)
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
       'prgg',      private.level_sipintas('prgg'))
  ) end
  from core.orang o
  left join core.dosen d on d.orang_id = o.id
  left join core.tamu g  on g.orang_id = o.id
  where o.id = private.orang_saya()
$$;

-- ---------------------------------------------------------------------
-- 5. View (security_invoker: RLS tetap berlaku)
-- ---------------------------------------------------------------------
create or replace view sipintas.v_prgg_komponen with (security_invoker = true) as
select k.id, k.periode_id, k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, k.dibuka, k.petunjuk,
       (select count(*) from sipintas.prgg_butir b where b.periode_id = k.periode_id)::int as jumlah_butir,
       (select sum(x.bobot) from sipintas.prgg_komponen x where x.periode_id = k.periode_id) as total_bobot_periode
from sipintas.prgg_komponen k;

create or replace view sipintas.v_prgg_anggota with (security_invoker = true) as
select a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.judul, a.mahasiswa_id, m.nim, o.nama, o.email,
       a.urutan, a.status, a.nilai_tercatat, a.huruf_tercatat, a.catatan
from sipintas.prgg_anggota a
join sipintas.prgg_kelompok kl on kl.id = a.kelompok_id
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id;

create or replace view sipintas.v_prgg_penilaian with (security_invoker = true) as
select p.id, kl.periode_id, p.kelompok_id, kl.no as kelompok_no, kl.judul,
       p.komponen_id, k.kode as komponen_kode, k.nama as komponen_nama, k.urutan as komponen_urutan,
       k.peran_penilai, k.dibuka,
       p.penilai_id, coalesce(d.nama_gelar, o.nama) as penilai_nama, d.kode_dosen as penilai_kode, o.email as penilai_email,
       p.tanggal, p.dikunci, p.dikirim_at, p.diisi_oleh, p.sumber, p.catatan, p.updated_at,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = p.kelompok_id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.prgg_butir b where b.periode_id = kl.periode_id)::int as jumlah_butir,
       (select count(*) from sipintas.prgg_nilai n
          join sipintas.prgg_anggota a on a.kelompok_id = p.kelompok_id and a.mahasiswa_id = n.mahasiswa_id and a.status = 'aktif'
         where n.penilaian_id = p.id)::int as jumlah_terisi,
       case when p.dikunci then 'final'
            when exists (select 1 from sipintas.prgg_nilai n where n.penilaian_id = p.id) then 'draf'
            else 'belum' end as status
from sipintas.prgg_penilaian p
join sipintas.prgg_kelompok kl on kl.id = p.kelompok_id
join sipintas.prgg_komponen k on k.id = p.komponen_id
left join core.orang o on o.id = p.penilai_id
left join core.dosen d on d.orang_id = p.penilai_id;

-- Kelompok + pembimbing, penguji, tautan & progres (daftar admin / kartu)
create or replace view sipintas.v_prgg_kelompok with (security_invoker = true) as
select kl.id, kl.periode_id, kl.no, kl.judul,
       kl.link_proposal, kl.link_lap_pendahuluan, kl.link_lap_antara, kl.link_lap_akhir, kl.link_poster, kl.link_produk,
       kl.catatan, kl.updated_at,
       (select v.penilai_nama from sipintas.v_prgg_penilaian v where v.kelompok_id = kl.id and v.komponen_kode = 'pembimbing') as pembimbing,
       (select jsonb_agg(jsonb_build_object('penilaian_id', v.id, 'komponen', v.komponen_kode, 'peran', v.peran_penilai,
                                            'penilai_id', v.penilai_id, 'nama', v.penilai_nama, 'kode', v.penilai_kode,
                                            'status', v.status, 'tanggal', v.tanggal) order by v.komponen_urutan)
          from sipintas.v_prgg_penilaian v where v.kelompok_id = kl.id) as penilai,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = kl.id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = kl.id and a.status = 'mundur')::int as jumlah_mundur
from sipintas.prgg_kelompok kl;

-- Kartu dashboard dosen: penilaian yang ditugaskan kepada saya (komponen dibuka)
create or replace view sipintas.v_prgg_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       kl.link_proposal, kl.link_lap_pendahuluan, kl.link_lap_antara, kl.link_lap_akhir, kl.link_poster, kl.link_produk,
       (select x.penilai_nama from sipintas.v_prgg_penilaian x where x.kelompok_id = v.kelompok_id and x.komponen_kode = 'pembimbing') as pembimbing,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status)
                         order by a.urutan nulls last, o.nama)
          from sipintas.prgg_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.kelompok_id) as anggota
from sipintas.v_prgg_penilaian v
join sipintas.prgg_periode per on per.id = v.periode_id
join sipintas.prgg_kelompok kl on kl.id = v.kelompok_id
where v.penilai_id = private.orang_saya() and v.dibuka;

-- Nilai per mahasiswa per komponen
create or replace view sipintas.v_prgg_nilai_komponen with (security_invoker = true) as
select a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id as komponen_id, k.kode as komponen_kode, k.bobot,
       p.id as penilaian_id, p.dikunci as final,
       count(n.skor)::int as terisi,
       (select count(*) from sipintas.prgg_butir b where b.periode_id = k.periode_id)::int as jumlah_butir,
       round(sum(b.bobot * n.skor) / nullif(sum(b.bobot) filter (where n.skor is not null), 0), 2) as nilai,
       sum(b.bobot * n.skor) / nullif((select sum(x.bobot) from sipintas.prgg_butir x where x.periode_id = k.periode_id), 0)
         * k.bobot / 100 as kontribusi
from sipintas.prgg_anggota a
join sipintas.prgg_komponen k on k.periode_id = a.periode_id
left join sipintas.prgg_penilaian p on p.kelompok_id = a.kelompok_id and p.komponen_id = k.id
left join sipintas.prgg_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
left join sipintas.prgg_butir b on b.id = n.butir_id
group by a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id, k.kode, k.bobot, p.id, p.dikunci;

-- Rekap per mahasiswa (nilai akhir hanya bila semua komponen lengkap)
create or replace view sipintas.v_prgg_rekap with (security_invoker = true) as
with x as (
  select nk.periode_id, nk.kelompok_id, nk.mahasiswa_id,
         jsonb_object_agg(nk.komponen_kode, jsonb_build_object(
            'nilai', nk.nilai, 'kontribusi', round(nk.kontribusi, 4), 'terisi', nk.terisi,
            'jumlah_butir', nk.jumlah_butir, 'final', coalesce(nk.final, false))) as komponen,
         bool_and(nk.terisi = nk.jumlah_butir) as lengkap,
         bool_and(coalesce(nk.final, false)) as semua_final,
         sum(nk.kontribusi) as total
  from sipintas.v_prgg_nilai_komponen nk
  group by nk.periode_id, nk.kelompok_id, nk.mahasiswa_id
)
select a.periode_id, a.kelompok_no, a.judul, a.kelompok_id, a.mahasiswa_id, a.nim, a.nama, a.status,
       x.komponen, x.lengkap and a.status = 'aktif' as lengkap, x.semua_final,
       case when x.lengkap and a.status = 'aktif' then round(x.total, 2) end as nilai_akhir,
       case when x.lengkap and a.status = 'aktif' then sipintas.huruf(x.total, 'prgg') end as huruf,
       a.nilai_tercatat, a.huruf_tercatat,
       case when x.lengkap and a.status = 'aktif' and a.nilai_tercatat is not null then round(x.total, 2) - a.nilai_tercatat end as selisih_tercatat
from sipintas.v_prgg_anggota a
join x on x.kelompok_id = a.kelompok_id and x.mahasiswa_id = a.mahasiswa_id;

-- Capaian per butir (CPMK/PI) per mahasiswa = rerata berbobot komponen → untuk SIPORTO
create or replace view sipintas.v_prgg_pi with (security_invoker = true) as
select a.periode_id, a.kelompok_id, a.mahasiswa_id, b.no as butir_no, b.pi, b.clo,
       round(sum(k.bobot * n.skor) / nullif(sum(k.bobot), 0), 2) as skor,
       count(n.skor)::int as jumlah_penilai
from sipintas.prgg_anggota a
join sipintas.prgg_penilaian p on p.kelompok_id = a.kelompok_id
join sipintas.prgg_komponen k on k.id = p.komponen_id
join sipintas.prgg_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
join sipintas.prgg_butir b on b.id = n.butir_id
where a.status = 'aktif'
group by a.periode_id, a.kelompok_id, a.mahasiswa_id, b.no, b.pi, b.clo;

-- ---------------------------------------------------------------------
-- 6. RPC
-- ---------------------------------------------------------------------
-- Kirim / simpan draf nilai satu kelompok untuk satu komponen (peran).
--   p_skor = { "<mahasiswa_id>": { "<butir_id>": 85, "<butir_id>": null, … }, … }
--   null/"" menghapus skor (draf). p_final = true → semua anggota aktif × butir wajib terisi, lalu dikunci.
create or replace function sipintas.prgg_kirim_nilai(
  p_penilaian_id uuid, p_skor jsonb, p_final boolean default false, p_tanggal date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_admin boolean := private.prgg_admin();
  v       record;
  m       record;
  b       record;
  v_mhs   uuid;
  v_butir integer;
  v_skor  numeric;
  v_kurang integer;
begin
  if v_me is null then raise exception 'Belum login.' using errcode = '42501'; end if;

  select p.*, k.dibuka, k.periode_id, per.dikunci as per_dikunci
    into v
  from sipintas.prgg_penilaian p
  join sipintas.prgg_komponen k on k.id = p.komponen_id
  join sipintas.prgg_periode per on per.id = k.periode_id
  where p.id = p_penilaian_id
  for update of p;
  if not found then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;

  if not v_admin then
    if v.penilai_id is distinct from v_me then
      raise exception 'Anda bukan penilai kelompok ini untuk peran tersebut.' using errcode = '42501';
    end if;
    if not v.dibuka then raise exception 'Penilaian untuk peran ini belum/tidak dibuka.' using errcode = '55000'; end if;
  end if;
  if v.per_dikunci then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if v.dikunci then raise exception 'Nilai sudah final. Minta admin PRGG membuka kunci bila perlu diubah.' using errcode = '55000'; end if;
  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;

  for m in select key, value from jsonb_each(p_skor) loop
    begin v_mhs := m.key::uuid;
    exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
    if not exists (select 1 from sipintas.prgg_anggota a
                   where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
      raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
    end if;
    if jsonb_typeof(m.value) <> 'object' then raise exception 'Format skor tidak valid.' using errcode = '22023'; end if;

    for b in select key, value from jsonb_each(m.value) loop
      begin v_butir := b.key::integer;
      exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.prgg_butir x where x.id = v_butir and x.periode_id = v.periode_id) then
        raise exception 'Butir % bukan bagian rubrik periode ini.', b.key using errcode = '22023';
      end if;
      if b.value is null or jsonb_typeof(b.value) = 'null' or (jsonb_typeof(b.value) = 'string' and btrim(b.value #>> '{}') = '') then
        delete from sipintas.prgg_nilai n where n.penilaian_id = v.id and n.mahasiswa_id = v_mhs and n.butir_id = v_butir;
        continue;
      end if;
      begin v_skor := replace(b.value #>> '{}', ',', '.')::numeric;
      exception when others then raise exception 'Skor harus angka 0–100.' using errcode = '22023'; end;
      if v_skor < 0 or v_skor > 100 then raise exception 'Skor harus 0–100 (ditemukan %).', v_skor using errcode = '22023'; end if;
      insert into sipintas.prgg_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
      values (v.id, v_mhs, v_butir, round(v_skor, 2))
      on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    end loop;
  end loop;

  if p_final then
    select count(*) into v_kurang
    from sipintas.prgg_anggota a
    cross join sipintas.prgg_butir bt
    where a.kelompok_id = v.kelompok_id and a.status = 'aktif' and bt.periode_id = v.periode_id
      and not exists (select 1 from sipintas.prgg_nilai n
                      where n.penilaian_id = v.id and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bt.id);
    if v_kurang > 0 then
      raise exception 'Masih ada % skor kosong. Lengkapi semua butir untuk semua anggota sebelum mengirim.', v_kurang
        using errcode = '22023';
    end if;
  end if;

  update sipintas.prgg_penilaian set
    dikunci    = p_final,
    dikirim_at = case when p_final then now() else dikirim_at end,
    tanggal    = case when p_final then coalesce(p_tanggal, tanggal, private.kk_hari_ini()) else coalesce(p_tanggal, tanggal) end,
    diisi_oleh = v_me,
    sumber     = case when v.penilai_id = v_me then 'sipintas' else 'admin' end
  where id = v.id;

  return (select to_jsonb(x) from sipintas.v_prgg_penilaian x where x.id = v.id);
end $$;

create or replace function sipintas.prgg_buka_kunci(p_penilaian_id uuid, p_alasan text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan wajib diisi.' using errcode = '22023'; end if;
  update sipintas.prgg_penilaian
     set dikunci = false,
         catatan = concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI')
                             || ' buka kunci oleh ' || private.email_saya() || ': ' || btrim(p_alasan))
   where id = p_penilaian_id and dikunci;
  if not found then raise exception 'Penilaian tidak ditemukan atau belum final.' using errcode = 'P0002'; end if;
end $$;

-- Buka/tutup peran (kartu dosen) — admin PRGG
create or replace function sipintas.prgg_atur_komponen(p_komponen_id integer, p_dibuka boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  update sipintas.prgg_komponen set dibuka = p_dibuka where id = p_komponen_id;
  if not found then raise exception 'Komponen tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Kunci / buka periode — admin PRGG (alasan wajib saat membuka)
create or replace function sipintas.prgg_kunci_periode(p_periode_id uuid, p_kunci boolean, p_alasan text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  if not p_kunci and coalesce(btrim(p_alasan), '') = '' then
    raise exception 'Alasan wajib diisi untuk membuka periode.' using errcode = '22023';
  end if;
  update sipintas.prgg_periode
     set dikunci = p_kunci,
         status  = case when p_kunci then 'selesai' else status end,
         catatan = case when p_alasan is null then catatan
                        else concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI')
                             || case when p_kunci then ' dikunci' else ' dibuka' end || ' oleh ' || private.email_saya() || ': ' || btrim(p_alasan)) end
   where id = p_periode_id;
  if not found then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Periode baru; komponen & rubrik disalin dari periode lain (default: periode terbaru)
create or replace function sipintas.prgg_buat_periode(
  p_kode text, p_nama text, p_salin_dari uuid default null, p_semester text default null,
  p_tanggal_mulai date default null, p_tanggal_selesai date default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_src uuid := p_salin_dari;
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  insert into sipintas.prgg_periode (kode, nama, semester, tanggal_mulai, tanggal_selesai)
  values (btrim(p_kode), btrim(p_nama), p_semester, p_tanggal_mulai, p_tanggal_selesai)
  returning id into v_id;
  if v_src is null then
    select p.id into v_src from sipintas.prgg_periode p where p.id <> v_id
    order by coalesce(p.tanggal_mulai, p.created_at::date) desc, p.created_at desc limit 1;
  end if;
  insert into sipintas.prgg_komponen (periode_id, kode, nama, urutan, bobot, peran_penilai, dibuka, petunjuk)
  select v_id, k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, false, k.petunjuk
  from sipintas.prgg_komponen k where k.periode_id = v_src order by k.urutan;
  insert into sipintas.prgg_butir (periode_id, no, pi, clo, uraian, rubrik, bobot)
  select v_id, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.bobot from sipintas.prgg_butir b where b.periode_id = v_src;
  return v_id;
end $$;

-- Judul & tautan kelompok: admin PRGG atau pembimbing kelompok itu.
--   p_data = { "judul": "…", "link_proposal": "https://…", … }  (kunci yang tidak dikirim tidak diubah; "" = hapus)
create or replace function sipintas.prgg_simpan_kelompok(p_kelompok_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kol text;
  v_val text;
  v_pemb boolean;
begin
  if private.orang_saya() is null then raise exception 'Belum login.' using errcode = '42501'; end if;
  v_pemb := exists (select 1 from sipintas.prgg_penilaian p join sipintas.prgg_komponen k on k.id = p.komponen_id
                    where p.kelompok_id = p_kelompok_id and k.kode = 'pembimbing' and p.penilai_id = private.orang_saya());
  if not (private.prgg_admin() or v_pemb) then
    raise exception 'Hanya admin PRGG atau pembimbing kelompok ini.' using errcode = '42501';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for v_kol, v_val in select key, value #>> '{}' from jsonb_each(p_data) loop
    if v_kol not in ('judul','link_proposal','link_lap_pendahuluan','link_lap_antara','link_lap_akhir','link_poster','link_produk') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_kol using errcode = '22023';
    end if;
    v_val := nullif(btrim(coalesce(v_val, '')), '');
    if v_kol like 'link\_%' and v_val is not null and v_val !~* '^https?://' then
      raise exception 'Tautan % harus diawali http:// atau https://', v_kol using errcode = '22023';
    end if;
    execute format('update sipintas.prgg_kelompok set %I = $1 where id = $2', v_kol) using v_val, p_kelompok_id;
  end loop;
  return (select to_jsonb(x) from sipintas.v_prgg_kelompok x where x.id = p_kelompok_id);
end $$;

-- ---------------------------------------------------------------------
-- Impor kelompok dari CSV (frontend mengurai CSV "," / ";" / tab menjadi JSON).
--   p_baris = [ { "baris": 2, "kelompok": "1", "nim": "22/498460/TK/54677", "nama": "…", "email": "…",
--                 "judul": "…", "pembimbing": "DYN", "penguji1": "NRW", "penguji2": "HST",
--                 "link_proposal": "https://…", … }, … ]
--   Kolom penilai = kode komponen (pembimbing, penguji1, penguji2); isi kode dosen 3 huruf atau email.
--   Judul, penilai & tautan cukup diisi di salah satu baris kelompok (harus seragam bila diisi berulang).
--   p_simpan = false → hanya periksa (pratinjau). p_ganti = true → anggota periode yang tidak ada
--   di file dikeluarkan (atau ditandai "mundur" bila sudah punya nilai).
--   Mengembalikan { ok, disimpan, ringkasan, galat[], peringatan[] }. Tidak menyimpan apa pun bila ada galat.
-- ---------------------------------------------------------------------
create or replace function sipintas.prgg_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c_link    constant text[] := array['link_proposal','link_lap_pendahuluan','link_lap_antara','link_lap_akhir','link_poster','link_produk'];
  r         jsonb;
  i         integer := 0;
  v_baris   integer;
  v_kel     integer;
  v_nim     text;
  v_nama    text;
  v_email   text;
  v_mhs     uuid;
  v_ada     record;
  k         record;
  v_teks    text;
  v_pen     uuid;
  v_kol     text;
  v_vals    text[];
  v_pens    uuid[];
  galat     jsonb := '[]';
  warn      jsonb := '[]';
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0; n_tugas int := 0;
  v_kid     uuid;
  g         record;
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.prgg_periode where id = p_periode_id) then
    raise exception 'Periode tidak ditemukan.' using errcode = 'P0002';
  end if;
  if private.prgg_periode_terkunci(p_periode_id) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists prgg_imp (
    baris int, kelompok int, nim text, nama text, email text, mahasiswa_id uuid, data jsonb
  ) on commit drop;
  truncate pg_temp.prgg_imp;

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
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 22/498460/TK/54677', r ->> 'nim'));
      continue;
    end if;
    if exists (select 1 from pg_temp.prgg_imp t where t.nim = v_nim) then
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
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Mahasiswa baru akan dibuat: %s – %s', v_nim, v_nama));
    elsif v_nama is not null and lower(v_nama) <> lower((select o.nama from core.orang o where o.id = v_mhs)) then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan',
                format('Nama di file "%s" berbeda dengan data "%s" (dipakai data yang ada)', v_nama, (select o.nama from core.orang o where o.id = v_mhs)));
    end if;
    -- penilai per komponen
    for k in select kk.kode from sipintas.prgg_komponen kk where kk.periode_id = p_periode_id loop
      v_teks := nullif(btrim(coalesce(r ->> k.kode, '')), '');
      if v_teks is not null and private.kk_cari_penilai(v_teks) is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Penilai %s "%s" tidak dikenal (pakai kode dosen 3 huruf atau email)', k.kode, v_teks));
      end if;
    end loop;
    -- tautan
    foreach v_kol in array c_link loop
      v_teks := nullif(btrim(coalesce(r ->> v_kol, '')), '');
      if v_teks is not null and v_teks !~* '^https?://' then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s "%s" harus diawali http:// atau https://', v_kol, v_teks));
      end if;
    end loop;
    insert into pg_temp.prgg_imp values (v_baris, v_kel, v_nim, v_nama, v_email, v_mhs, r);
  end loop;

  -- ---- 2. Validasi per kelompok: judul, tautan & penilai harus seragam
  for g in select distinct t.kelompok from pg_temp.prgg_imp t order by 1 loop
    foreach v_kol in array array['judul'] || c_link loop
      select array_agg(distinct btrim(t.data ->> v_kol)) into v_vals from pg_temp.prgg_imp t
      where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.data ->> v_kol, '')), '') is not null;
      if coalesce(array_length(v_vals, 1), 0) > 1 then
        warn := warn || jsonb_build_object('baris', null, 'pesan',
                  format('Kelompok %s: %s berbeda antar baris; dipakai isian baris pertama', g.kelompok, v_kol));
      end if;
    end loop;
    v_pens := '{}';
    for k in select kk.id, kk.kode from sipintas.prgg_komponen kk where kk.periode_id = p_periode_id order by kk.urutan loop
      if (select count(distinct private.kk_cari_penilai(t.data ->> k.kode)) from pg_temp.prgg_imp t
          where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.data ->> k.kode, '')), '') is not null) > 1 then
        galat := galat || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: %s berbeda antar baris', g.kelompok, k.kode));
        continue;
      end if;
      v_pen := (select private.kk_cari_penilai(t.data ->> k.kode) from pg_temp.prgg_imp t
                where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.data ->> k.kode, '')), '') is not null
                order by t.baris limit 1);
      select p.* into v_ada from sipintas.prgg_penilaian p join sipintas.prgg_kelompok kl on kl.id = p.kelompok_id
      where kl.periode_id = p_periode_id and kl.no = g.kelompok and p.komponen_id = k.id;
      -- penugasan akhir = isi file, atau penugasan yang sudah ada bila kolom dikosongkan
      if coalesce(v_pen, v_ada.penilai_id) is null then
        warn := warn || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: %s belum ditentukan', g.kelompok, k.kode));
        continue;
      end if;
      if coalesce(v_pen, v_ada.penilai_id) = any (v_pens) then
        galat := galat || jsonb_build_object('baris', null, 'pesan',
                   format('Kelompok %s: dosen yang sama dipakai untuk lebih dari satu peran (%s)', g.kelompok, k.kode));
      end if;
      v_pens := v_pens || coalesce(v_pen, v_ada.penilai_id);
      if v_pen is null then continue; end if;
      if v_ada.id is not null and v_ada.penilai_id is distinct from v_pen then
        if v_ada.dikunci then
          galat := galat || jsonb_build_object('baris', null, 'pesan',
                     format('Kelompok %s: %s tidak bisa diganti karena nilainya sudah final (buka kunci dulu)', g.kelompok, k.kode));
        elsif exists (select 1 from sipintas.prgg_nilai n where n.penilaian_id = v_ada.id) then
          warn := warn || jsonb_build_object('baris', null, 'pesan',
                    format('Kelompok %s: %s diganti, draf nilai dari penilai lama tetap tersimpan', g.kelompok, k.kode));
        end if;
      end if;
    end loop;
  end loop;

  -- ---- 3. Pindah kelompok / keluar
  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.prgg_imp t
           join sipintas.prgg_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.prgg_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
               join core.mahasiswa m on m.orang_id = n.mahasiswa_id
               where p.kelompok_id = g.kelompok_id and m.nim = g.nim) then
      galat := galat || jsonb_build_object('baris', g.baris, 'pesan',
                 format('%s sudah punya nilai di kelompok %s; tidak bisa dipindah ke kelompok %s', g.nim, g.no_lama, g.kelompok));
    else
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan', format('%s dipindah dari kelompok %s ke %s', g.nim, g.no_lama, g.kelompok));
    end if;
  end loop;

  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id, kl.no, m.nim,
                    exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.prgg_anggota a join sipintas.prgg_kelompok kl on kl.id = a.kelompok_id
             join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.prgg_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan',
                format('%s (kelompok %s) tidak ada di file → %s', g.nim, g.no,
                       case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object(
         'baris', (select count(*) from pg_temp.prgg_imp),
         'kelompok', (select count(distinct kelompok) from pg_temp.prgg_imp),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.prgg_imp t
                           where not exists (select 1 from sipintas.prgg_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.prgg_imp where mahasiswa_id is null)),
      'galat', galat, 'peringatan', warn);
  end if;

  -- ---- 4. Simpan: kelompok (judul & tautan dari baris pertama yang terisi)
  for g in select distinct t.kelompok from pg_temp.prgg_imp t order by 1 loop
    select kl.id into v_kid from sipintas.prgg_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    if v_kid is null then
      insert into sipintas.prgg_kelompok (periode_id, no) values (p_periode_id, g.kelompok) returning id into v_kid;
      n_kel_baru := n_kel_baru + 1;
    end if;
    foreach v_kol in array array['judul'] || c_link loop
      v_teks := (select btrim(t.data ->> v_kol) from pg_temp.prgg_imp t
                 where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.data ->> v_kol, '')), '') is not null
                 order by t.baris limit 1);
      if v_teks is not null then
        execute format('update sipintas.prgg_kelompok set %I = $1 where id = $2 and %I is distinct from $1', v_kol, v_kol)
          using v_teks, v_kid;
      end if;
    end loop;
  end loop;

  for g in select * from pg_temp.prgg_imp t order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama, catatan) values (g.email, g.nama, 'Dibuat oleh impor kelompok PRGG')
      returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    select kl.id into v_kid from sipintas.prgg_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    select a.* into v_ada from sipintas.prgg_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.prgg_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      delete from sipintas.prgg_anggota a where a.kelompok_id = v_ada.kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.prgg_anggota a where a.kelompok_id = v_kid));
      n_pindah := n_pindah + 1;
    elsif v_ada.status <> 'aktif' then
      update sipintas.prgg_anggota set status = 'aktif' where kelompok_id = v_kid and mahasiswa_id = v_mhs;
    end if;
    update pg_temp.prgg_imp set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;

  -- penugasan penilai (keunikan peran diperiksa di akhir transaksi → pertukaran peran aman)
  for g in select distinct t.kelompok from pg_temp.prgg_imp t loop
    select kl.id into v_kid from sipintas.prgg_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    for k in select kk.id, kk.kode from sipintas.prgg_komponen kk where kk.periode_id = p_periode_id order by kk.urutan loop
      v_pen := (select private.kk_cari_penilai(t.data ->> k.kode) from pg_temp.prgg_imp t
                where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.data ->> k.kode, '')), '') is not null
                order by t.baris limit 1);
      if v_pen is null then continue; end if;
      insert into sipintas.prgg_penilaian (kelompok_id, komponen_id, penilai_id) values (v_kid, k.id, v_pen)
      on conflict (kelompok_id, komponen_id) do update set penilai_id = excluded.penilai_id
        where sipintas.prgg_penilaian.penilai_id is distinct from excluded.penilai_id;
      if found then n_tugas := n_tugas + 1; end if;
    end loop;
  end loop;

  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.prgg_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.prgg_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      if g.ada_nilai then
        update sipintas.prgg_anggota set status = 'mundur' where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id and status <> 'mundur';
        n_mundur := n_mundur + 1;
      else
        delete from sipintas.prgg_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.prgg_imp), 'kelompok', (select count(distinct kelompok) from pg_temp.prgg_imp),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur, 'penugasan_berubah', n_tugas),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------------
-- 7. RLS + GRANT
-- ---------------------------------------------------------------------
alter table sipintas.prgg_periode   enable row level security;
alter table sipintas.prgg_komponen  enable row level security;
alter table sipintas.prgg_butir     enable row level security;
alter table sipintas.prgg_kelompok  enable row level security;
alter table sipintas.prgg_anggota   enable row level security;
alter table sipintas.prgg_penilaian enable row level security;
alter table sipintas.prgg_nilai     enable row level security;

do $$
declare t text; p text;
begin
  foreach t in array array['prgg_periode','prgg_komponen','prgg_butir','prgg_kelompok','prgg_anggota','prgg_penilaian','prgg_nilai'] loop
    for p in select policyname from pg_policies where schemaname = 'sipintas' and tablename = t loop
      execute format('drop policy %I on sipintas.%I', p, t);
    end loop;
  end loop;
end $$;

-- Referensi: dibaca semua pengguna terdaftar
create policy prgg_periode_baca  on sipintas.prgg_periode  for select to authenticated using ((select private.orang_saya()) is not null);
create policy prgg_komponen_baca on sipintas.prgg_komponen for select to authenticated using ((select private.orang_saya()) is not null);
create policy prgg_butir_baca    on sipintas.prgg_butir    for select to authenticated using ((select private.orang_saya()) is not null);
-- Periode: admin PRGG mengubah keterangan (kolom terbatas lewat GRANT); dibuat lewat RPC
create policy prgg_periode_ubah  on sipintas.prgg_periode  for update to authenticated
  using ((select private.prgg_admin())) with check ((select private.prgg_admin()));
-- Rubrik & bobot: superadmin saja (keputusan 19 Nov 2026)
create policy prgg_komponen_tulis on sipintas.prgg_komponen for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));
create policy prgg_butir_tulis    on sipintas.prgg_butir    for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

-- Kelompok & anggota: pemantau/admin PRGG, atau penilai kelompok itu
create policy prgg_kelompok_baca on sipintas.prgg_kelompok for select to authenticated
  using (private.prgg_boleh_lihat_kelompok(id));
create policy prgg_kelompok_tulis on sipintas.prgg_kelompok for all to authenticated
  using ((select private.prgg_admin())) with check ((select private.prgg_admin()));
create policy prgg_anggota_baca on sipintas.prgg_anggota for select to authenticated
  using (private.prgg_boleh_lihat_kelompok(kelompok_id));
create policy prgg_anggota_tulis on sipintas.prgg_anggota for all to authenticated
  using ((select private.prgg_admin())) with check ((select private.prgg_admin()));

-- Penugasan/status: pemantau/admin PRGG, penilainya, atau sesama penilai kelompok itu
-- (dosen melihat siapa pembimbing & penguji lain di kelompoknya, tanpa melihat skor mereka)
create policy prgg_penilaian_baca on sipintas.prgg_penilaian for select to authenticated
  using ((select private.prgg_pantau()) or private.prgg_penilai_kelompok(kelompok_id));
create policy prgg_penilaian_tulis on sipintas.prgg_penilaian for all to authenticated
  using ((select private.prgg_admin())) with check ((select private.prgg_admin()));

-- Nilai per butir: baca terbatas, TIDAK ADA policy tulis (hanya lewat RPC)
create policy prgg_nilai_baca on sipintas.prgg_nilai for select to authenticated
  using (private.prgg_boleh_lihat_penilaian(penilaian_id));

revoke all on sipintas.prgg_periode, sipintas.prgg_komponen, sipintas.prgg_butir, sipintas.prgg_kelompok,
  sipintas.prgg_anggota, sipintas.prgg_penilaian, sipintas.prgg_nilai from public, anon, authenticated;
grant select on sipintas.prgg_periode, sipintas.prgg_komponen, sipintas.prgg_butir, sipintas.prgg_kelompok,
  sipintas.prgg_anggota, sipintas.prgg_penilaian, sipintas.prgg_nilai to authenticated;
grant update (nama, semester, tanggal_mulai, tanggal_selesai, status, catatan) on sipintas.prgg_periode to authenticated;
grant insert, update, delete on sipintas.prgg_komponen, sipintas.prgg_butir to authenticated;          -- RLS: superadmin
grant insert (periode_id, no, judul, link_proposal, link_lap_pendahuluan, link_lap_antara, link_lap_akhir, link_poster, link_produk, catatan),
      update (no, judul, link_proposal, link_lap_pendahuluan, link_lap_antara, link_lap_akhir, link_poster, link_produk, catatan),
      delete on sipintas.prgg_kelompok to authenticated;                                                 -- RLS: admin PRGG
grant insert (kelompok_id, mahasiswa_id, urutan, status, catatan),
      update (urutan, status, catatan), delete on sipintas.prgg_anggota to authenticated;             -- RLS: admin PRGG
grant insert (kelompok_id, komponen_id, penilai_id, tanggal, catatan),
      update (penilai_id, tanggal, catatan), delete on sipintas.prgg_penilaian to authenticated;      -- RLS: admin PRGG
grant select on sipintas.v_prgg_komponen, sipintas.v_prgg_anggota, sipintas.v_prgg_penilaian, sipintas.v_prgg_kelompok,
  sipintas.v_prgg_kartu, sipintas.v_prgg_nilai_komponen, sipintas.v_prgg_rekap, sipintas.v_prgg_pi to authenticated;
grant all on sipintas.prgg_periode, sipintas.prgg_komponen, sipintas.prgg_butir, sipintas.prgg_kelompok,
  sipintas.prgg_anggota, sipintas.prgg_penilaian, sipintas.prgg_nilai to service_role;

revoke execute on function
  sipintas.prgg_kirim_nilai(uuid, jsonb, boolean, date), sipintas.prgg_buka_kunci(uuid, text),
  sipintas.prgg_atur_komponen(integer, boolean), sipintas.prgg_kunci_periode(uuid, boolean, text),
  sipintas.prgg_buat_periode(text, text, uuid, text, date, date),
  sipintas.prgg_simpan_kelompok(uuid, jsonb),
  sipintas.prgg_impor_kelompok(uuid, jsonb, boolean, boolean)
from public, anon;
grant execute on function
  sipintas.prgg_kirim_nilai(uuid, jsonb, boolean, date), sipintas.prgg_buka_kunci(uuid, text),
  sipintas.prgg_atur_komponen(integer, boolean), sipintas.prgg_kunci_periode(uuid, boolean, text),
  sipintas.prgg_buat_periode(text, text, uuid, text, date, date),
  sipintas.prgg_simpan_kelompok(uuid, jsonb),
  sipintas.prgg_impor_kelompok(uuid, jsonb, boolean, boolean)
to authenticated;
revoke execute on all functions in schema private from public, anon;
grant execute on function
  private.prgg_admin(), private.prgg_pantau(), private.prgg_penilai_kelompok(uuid), private.prgg_boleh_lihat_kelompok(uuid),
  private.prgg_boleh_lihat_penilaian(uuid), private.prgg_periode_kelompok(uuid), private.prgg_periode_terkunci(uuid),
  private.boleh_lihat_orang(uuid)
to authenticated;
grant execute on all functions in schema sipintas, private to service_role;

-- ---------------------------------------------------------------------
-- 8. Periode 2025/2026 + komponen + rubrik 11 CPMK (formulir lama page_penilaianprgg.html)
-- ---------------------------------------------------------------------
insert into sipintas.prgg_periode (kode, nama, semester, tanggal_mulai, tanggal_selesai, status, sumber, catatan)
values ('2025/2026', 'PRGG 2025/2026', 'gasal', null, '2026-01-28', 'selesai', 'impor_sheet',
        'Diimpor dari spreadsheet "Penilaian PRGG" (Sheet1). Responsi 21–28 Januari 2026.')
on conflict (kode) do nothing;

do $$
declare v_per uuid := (select id from sipintas.prgg_periode where kode = '2025/2026');
begin
  if exists (select 1 from sipintas.prgg_komponen where periode_id = v_per) then return; end if;
  insert into sipintas.prgg_komponen (periode_id, kode, nama, urutan, bobot, peran_penilai, petunjuk) values
    (v_per, 'pembimbing', 'Penilaian Pembimbing', 1, 50, 'Dosen Pembimbing', 'Skor 0–100 per mahasiswa untuk setiap CPMK.'),
    (v_per, 'penguji1',   'Penilaian Penguji 1',  2, 25, 'Dosen Penguji 1',  'Skor 0–100 per mahasiswa untuk setiap CPMK.'),
    (v_per, 'penguji2',   'Penilaian Penguji 2',  3, 25, 'Dosen Penguji 2',  'Skor 0–100 per mahasiswa untuk setiap CPMK.');
end $$;

do $$
declare v_per uuid := (select id from sipintas.prgg_periode where kode = '2025/2026');
begin
  if exists (select 1 from sipintas.prgg_butir where periode_id = v_per) then return; end if;
  insert into sipintas.prgg_butir (periode_id, no, pi, clo, uraian, rubrik)
  select v_per, v.* from (values
    (1, 'c1,k1', 'CPMK-1: Mahasiswa mampu memformulasikan permasalahan dan menganalisis batasan dalam aplikasi metoda dan teknologi geodesi-geomatika (proposal)', 'Kemampuan memformulasikan permasalahan, menganalisis batasan, mampu mengetahui metoda dan teknologi yang akan digunakan', array['Mampu memformulasikan permasalahan, menganalisis batasan, dan mampu mengetahui metode dan teknologi yang akan digunakan', 'Mampu memformulasikan permasalahan, menganalisis batasan, tapi tidak mampu mengetahui metode dan teknologi yang akan digunakan', 'Mampu memformulasikan permasalahan, tapi tidak mampu menganalisis batasan serta tidak mampu mengetahui metode dan teknologi yang akan digunakan', 'Tidak mampu mengidentifikasi dan memformulasikan permasalahan, tidak mampu menganalisis batasan dan tidak mampu mengetahui metode dan teknologi yang akan digunakan']),
    (2, 'c2', 'CPMK-2: Mahasiswa mampu menetapkan spesifikasi acuan pekerjaan dengan tepat (Laporan pendahulan: pendetilan proposal)', 'Kemampuan menetapkan spesifikasi detail acuan pekerjaan', array['Mampu menetapkan spesifikasi detail acuan pekerjaan dengan >80% benar dan bisa dilaksanakan', 'Mampu menetapkan spesifikasi detail acuan pekerjaan dengan 60% s.d. 80% benar dan bisa dilaksanakan', 'Mampu menetapkan spesifikasi detail acuan pekerjaan dengan 60% s.d. 40% benar dan bisa dilaksanakan', 'Tidak mampu menetapkan spesifikasi detail acuan pekerjaan (<40% benar dan tidak bisa dilaksanakan)']),
    (3, 'c2,k2', 'CPMK-3: Mahasiswa mampu melakukan perencanaan/perancangan projek desain (Laporan pendahuluan)', 'Kemampuan membuat rencana/desain proyek mencakup kebutuhan tata kala, tugas personil, alur pekerjaan, pemilihan instrumen berdasarkan volume pekerjaan', array['Mampu membuat rencana proyek mencakup tata kala, tugas personil, alur pekerjaan, dan pemilihan instrumen berdasarkan volume pekerjaan', 'Mampu membuat rencana proyek mencakup tata kala dan tugas personil tapi tidak mampu membuat rencana alur pekerjaan dan pemilihan instrumen berdasarkan volume pekerjaan', 'Mampu membuat rencana proyek mencakup tata kala tapi tidak mampu membuat rencana tugas personil, alur pekerjaan dan pemilihan instrumen berdasarkan volume pekerjaan', 'Tidak mampu membuat rencana proyek mencakup tata kala, tugas personil, alur pekerjaan, dan pemilihan instrumen berdasarkan volume pekerjaan']),
    (4, 'c3,k3', 'CPMK-4: Mahasiswa mampu melakukan akuisisi data menggunakan Teknik geodesi-geomatika yang sesuai dengan standar/spesifikasi produk yang ditetapkan (laporan antara dan akhir)', 'Kemampuan akuisisi data menggunakan teknologi geodesi dan geomatika sesuai spesifikasi produk yang ditetapkan serta kemampuan pemenuhan data pendukung sesuai tema yang dipilih atau berdasarkan identifikasi masalah', array['Mampu melakukan metode akuisisi dengan benar dan mendapat hasil akuisisi dengan baik', 'Mampu melakukan metode akuisisi dengan benar tapi hasil akuisisi tidak baik', 'Mampu melakukan metode akuisisi sebagian (>50%) dengan benar tapi hasil akuisisi tidak baik', 'Tidak mampu melakukan metode akuisisi dengan benar dan hasil akuisisi tidak baik']),
    (5, 'c4,k3', 'CPMK-5: Mahasiswa mampu mengolah data menggunakan metoda yang valid (laporan antara, laporan akhir)', 'Kemampuan mengolah data dan ekstraksi informasi yang dibutuhkan sesuai spesifikasi yang dibutuhkan dalam kegiatan tersebut', array['Mampu melakukan metode pengolahan dengan benar dan sesuai spesifikasi', 'Mampu melakukan metode pengolahan dengan benar dan tidak sesuai spesifikasi', 'Mampu melakukan metode pengolahan dengan sebagian tidak benar (>50%) dan tidak sesuai spesifikasi', 'Tidak mampu melakukan metode pengolahan dengan benar dan tidak sesuai spesifikasi']),
    (6, 'c4,k4', 'CPMK-6: Mahasiswa mampu menganalisa hasil pengolahan data sesuai standard (laporan akhir)', 'Kemampuan analisa hasil pengolahan dan evaluasi data sesuai dengan spesifikasi', array['Mampu melakukan analisis hasil pengolahan data sesuai dengan standar meliputi: membaca parameter hasil, membandingkan hasil dengan spesifikasi teknis, dan menyimpulkan sesuai syarat toleransi kesalahan serta menemukan sumber kesalahan apabila tidak memenuhi syarat toleransi', 'Mampu melakukan analisis hasil pengolahan data sesuai dengan standar meliputi: membaca parameter hasil, membandingkan hasil dengan spesifikasi teknis, dan menyimpulkan sesuai syarat toleransi kesalahan serta tidak bisa menemukan sumber kesalahan', 'Mampu melakukan analisis hasil pengolahan data sesuai dengan standar meliputi: membaca parameter hasil, membandingkan hasil dengan spesifikasi teknis, dan tidak bisa menyimpulkan sesuai syarat toleransi kesalahan serta sumber kesalahan', 'Tidak mampu melakukan analisis hasil pengolahan data sesuai dengan standar meliputi: tidak bisa membaca parameter hasil, membandingkan hasil dengan spesifikasi teknis, dan tidak bisa menyimpulkan sesuai syarat toleransi kesalahan serta sumber kesalahan']),
    (7, 'c5,k4', 'CPMK-7: Mampu mengevaluasi kesesuaian antara produk yang dihasilkan terhadap spesifikasi yang digunakan (laporan akhir)', 'kemampuan melakukan evaluasi dan hasil sesuai spesifikasi', array['Mampu melakukan evaluasi terkait: cara evaluasi, dan hasil sesuai spesifikasi yang direncanakan', 'Mampu melakukan evaluasi terkait: cara evaluasi dan hasil tidak sesuai spesifikasi yang direncanakan', 'Mampu melakukan evaluasi terkait: sebagian cara evaluasi (>50%) dan hasil tidak sesuai spesifikasi yang direncanakan', 'Tidak mampu melakukan evaluasi terkait: cara evaluasi dan hasil tidak sesuai spesifikasi yang direncanakan']),
    (8, 'd1,d2', 'CPMK-8: Mahasiswa mampu bekerja dalam kelompok dalam menyelesaikan projek yang menjadi tugasnya (responsi, peer to peer)', 'Kemampuan bekerja dalam kelompok, pembagian peran/tugas setiap personil dalam kelompok', array['Mampu bekerja dalam kelompok meliputi: tanggungjawab dengan tugas yang diberikan, saling membantu dan saling menyelesaikan masalah bersama', 'Mampu bekerja dalam kelompok meliputi: memenuhi tanggungjawab tugas yang diberikan tapi kurang saling membantu dan tidak saling menyelesaikan masalah bersama', 'Kurang mampu bekerja dalam kelompok meliputi: kurang tanggungjawab dalam tugas yang diberikan, tidak saling bantu dan tidak saling menyelesaikan masalah bersama', 'Belum mampu bekerja dalam kelompok meliputi: tidak tanggungjawab dalam tugas yang diberikan, tidak saling bantu dan tidak saling menyelesaikan masalah bersama']),
    (9, 'f2', 'CPMK-9: Mahasiswa mampu menunjukan etika dan profesionalime dalam menyelesaikan pekerjaan rekayasa (responsi, kedisiplinan, laporan akhir)', 'Kemampuan dalam etika dan profesionalisme dalam menyelesaikan pekerjaan rekayasa', array['Mampu bekerja tepat waktu sesuai target dan hasilnya bisa dipertanggungjawabkan', 'Mampu bekerja tepat waktu tapi tidak sesuai target dan hasilnya bisa dipertanggungjawabkan', 'Mampu bekerja tidak tepat waktu dan tidak sesuai target tapi hasilnya bisa dipertanggungjawabkan', 'Tidak mampu bekerja tepat waktu, tidak sesuai target dan hasilnya tidak bisa dipertanggungjawabkan']),
    (10, 'g3,g5', 'CPMK-10: Mahasiswa mampu menyusun laporan projek menggunakan bahasa dan visualisasi yang baik dan benar (laporan akhir dan poster)', 'Kemampuan menyusun laporan akhir dengan sistematika penulisan sesuai panduan, menggunakan bahasa yang baik dan benar, dan visualisasi yang baik dan benar', array['Mampu menyusun laporan akhir dengan sistematika penulisan sesuai panduan, menggunakan bahasa yang baik dan benar, dan visualisasi yang baik dan benar', 'Mampu menyusun laporan akhir dengan sistematika penulisan sesuai panduan, menggunakan bahasa yang baik dan benar, tapi tidak bisa melakukan visualisasi dengan baik dan benar', 'Mampu menyusun laporan akhir dengan sistematika penulisan sesuai panduan, tapi tidak bisa menggunakan bahasa yang baik dan benar serta tidak bisa melakukan visualisasi dengan baik dan benar', 'Tidak mampu menyusun laporan akhir dengan sistematika penulisan sesuai panduan, tidak bisa menggunakan bahasa yang baik dan benar serta tidak bisa melakukan visualisasi dengan baik dan benar']),
    (11, 'g4', 'CPMK-11: Mahasiswa mampu mempresentasikan dan mempertahankan hasil pekerjaan rekayasa yang sudah dibuat (responsi)', 'Kemampuan dalam teknik komunikasi dan presentasi serta mempertahankan hasil pekerjaan', array['Mampu menerapkan teknik komunikasi dan presentasi serta mempertahankan hasil pekerjaan', 'Mampu menerapkan teknik komunikasi dan presentasi tapi tidak dapat mempertahankan hasil pekerjaan', 'Mampu menerapkan teknik komunikasi tapi kurang dalam presentasi dan tidak dapat mempertahankan hasil pekerjaan', 'Tidak mampu menerapkan teknik komunikasi dan presentasi serta tidak dapat mempertahankan hasil pekerjaan'])
  ) as v(no, pi, clo, uraian, rubrik);
end $$;

-- Pemeriksaan: total bobot komponen per periode harus 100; 11 butir
select p.kode, sum(k.bobot) as total_bobot, (select count(*) from sipintas.prgg_butir b where b.periode_id = p.id) as butir
from sipintas.prgg_periode p join sipintas.prgg_komponen k on k.periode_id = p.id group by p.id, p.kode;

-- ---------------------------------------------------------------------
-- 9. Akses awal (keputusan Calvin 20 Nov 2026)
--    admin PRGG (entry data) = sigitm@ (sudah admin KK)  → cakupan + 'prgg'
--    pemantau PRGG          = cecep.pratama@ (sudah pemantau skripsi & KK) → cakupan + 'prgg'
--    core.akses = 1 baris per orang per aplikasi; level keduanya sama untuk semua cakupannya.
-- ---------------------------------------------------------------------
update core.akses a
   set cakupan = a.cakupan || '{prgg}'::text[],
       peran_khusus = concat_ws(' & ', a.peran_khusus, 'tendik entry data PRGG')
  from core.orang o
 where o.id = a.orang_id and a.aplikasi_id = 'sipintas' and o.email = 'sigitm@ugm.ac.id'
   and a.level = 'admin' and a.cakupan is not null and not ('prgg' = any (a.cakupan));
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, cakupan, catatan)
select o.id, 'sipintas', 'admin', 'tendik entry data PRGG', '{prgg}', 'Keputusan Calvin 20 Nov 2026'
from core.orang o where o.email = 'sigitm@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do nothing;

update core.akses a
   set cakupan = a.cakupan || '{prgg}'::text[],
       peran_khusus = concat_ws(' & ', a.peran_khusus, 'pemantau PRGG')
  from core.orang o
 where o.id = a.orang_id and a.aplikasi_id = 'sipintas' and o.email = 'cecep.pratama@ugm.ac.id'
   and a.level = 'pemantau' and a.cakupan is not null and not ('prgg' = any (a.cakupan));
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, cakupan, catatan)
select o.id, 'sipintas', 'pemantau', 'pemantau PRGG', '{prgg}', 'Keputusan Calvin 20 Nov 2026'
from core.orang o where o.email = 'cecep.pratama@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do nothing;

select o.email, a.level, a.cakupan from core.akses a join core.orang o on o.id = a.orang_id
 where a.aplikasi_id = 'sipintas' and (a.cakupan is null or 'prgg' = any (a.cakupan)) order by 2, 1;
