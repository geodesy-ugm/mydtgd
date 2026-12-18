-- =====================================================================
-- MyDTGD v2.0 — 10 · SIPINTAS Kemah Kerja (KK)
--   Pengganti spreadsheet "Penilaian Kemah Kerja" (Sheet1) + 5 GAS upload.
--   * Penilaian per KELOMPOK: satu formulir per kelompok per komponen,
--     skor 0–100 per mahasiswa per butir rubrik.
--   * Rubrik & bobot = data per periode (bukan rumus di sheet/JS):
--       nilai komponen (0–100) = Σ(bobot_butir × skor) / Σ bobot_butir
--       kontribusi            = bobot_komponen × nilai komponen / 100
--       nilai akhir KK         = Σ kontribusi (hanya bila semua komponen lengkap)
--     Periode 2025/2026: eLOK 5 · Pre-test alat 10 · Shift 1 19 · Shift 2 18
--                        · Shift 3 18 · Studio 30  (= 100)
--   * Penugasan penilai per kelompok per komponen (pengganti kolom kode
--     dosen + rumus IF email). Kartu dosen muncul dari tabel ini.
--   * Entry data admin lewat RPC impor CSV (kelompok/anggota/penilai) dan
--     impor nilai admin (mis. nilai eLOK per NIM) — tendik tidak menyentuh
--     backend lagi.
--   * Nilai hanya ditulis lewat RPC (kk_kirim_nilai / kk_impor_nilai).
-- Jalankan SETELAH migrasi 01–09. Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Perluas cakupan akses & skala huruf untuk modul non-tugas-akhir
-- ---------------------------------------------------------------------
alter table core.akses drop constraint if exists akses_cakupan_check;
alter table core.akses add constraint akses_cakupan_check
  check (cakupan is null or cakupan <@ array['skripsi','tesis','disertasi','kk','kp','prgg']);
comment on column core.akses.cakupan is
  'Modul SIPINTAS yang dicakup (skripsi, tesis, disertasi, kk, kp, prgg). NULL = semua.';

alter table sipintas.skala_huruf drop constraint if exists skala_huruf_jenis_check;
alter table sipintas.skala_huruf add constraint skala_huruf_jenis_check
  check (jenis in ('skripsi','tesis','disertasi','kk','kp','prgg'));

-- Skala KK = rumus IF di kolom CF sheet (sama dengan skala skripsi)
insert into sipintas.skala_huruf (jenis, huruf, batas_bawah) values
  ('kk','A',80), ('kk','A-',77.5), ('kk','A/B',75), ('kk','B+',72.5), ('kk','B',70), ('kk','B-',67.5),
  ('kk','B/C',65), ('kk','C+',62.5), ('kk','C',60), ('kk','C-',57.5), ('kk','C/D',55), ('kk','D+',52.5),
  ('kk','D',50), ('kk','E',0)
on conflict (jenis, huruf) do update set batas_bawah = excluded.batas_bawah;

-- ---------------------------------------------------------------------
-- 2. Tabel
-- ---------------------------------------------------------------------
create table if not exists sipintas.kk_periode (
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
comment on table sipintas.kk_periode is 'Satu baris per pelaksanaan Kemah Kerja (angkatan/tahun ajaran).';

create table if not exists sipintas.kk_komponen (
  id             integer generated always as identity primary key,
  periode_id     uuid not null references sipintas.kk_periode(id) on delete cascade,
  kode           text not null check (kode ~ '^[a-z][a-z0-9_]*$'),   -- juga nama kolom penilai di CSV
  nama           text not null,
  grup           text,                 -- pengelompokan tampilan, mis. "Pre-test (15%)"
  urutan         smallint not null,
  bobot          numeric(6,3) not null check (bobot > 0 and bobot <= 100),   -- % dari nilai akhir
  pengisi        text not null default 'penilai' check (pengisi in ('penilai','admin')),
  peran_penilai  text,                 -- label: Dosen Penguji / Dosen Pembimbing
  dibuka         boolean not null default true,   -- false = kartu tidak tampil & nilai tidak bisa dikirim dosen
  petunjuk       text,
  unique (periode_id, kode),
  unique (periode_id, urutan)
);

create table if not exists sipintas.kk_butir (
  id           integer generated always as identity primary key,
  komponen_id  integer not null references sipintas.kk_komponen(id) on delete cascade,
  no           smallint not null check (no > 0),
  pi           text,                   -- performance indicator (SO), mis. f1, c3, k3
  clo          text,                   -- mis. "CLO-9: …"
  uraian       text not null,          -- indikator yang dinilai
  rubrik       text[],                 -- deskriptor [Sangat baik 80–100, Baik 70–79, Cukup 60–69, Kurang <60]
  bobot        numeric(8,4) not null check (bobot > 0),   -- bobot relatif di dalam komponen
  unique (komponen_id, no)
);

create table if not exists sipintas.kk_kelompok (
  id          uuid primary key default gen_random_uuid(),
  periode_id  uuid not null references sipintas.kk_periode(id) on delete cascade,
  no          smallint not null check (no > 0),
  lokasi      text,
  catatan     text,
  updated_at  timestamptz not null default now(),
  unique (periode_id, no)
);

create table if not exists sipintas.kk_anggota (
  kelompok_id      uuid not null references sipintas.kk_kelompok(id) on delete cascade,
  mahasiswa_id     uuid not null references core.orang(id),
  periode_id       uuid not null references sipintas.kk_periode(id),   -- diisi trigger
  urutan           smallint,
  status           text not null default 'aktif' check (status in ('aktif','mundur')),
  nilai_tercatat   numeric(6,2),   -- nilai akhir yang DILAPORKAN dari sheet (data lama, pembanding)
  huruf_tercatat   text,
  catatan          text,
  primary key (kelompok_id, mahasiswa_id),
  unique (periode_id, mahasiswa_id)
);
create index if not exists kk_anggota_mhs on sipintas.kk_anggota (mahasiswa_id);

-- Penugasan + status penilaian: 1 baris per kelompok per komponen
create table if not exists sipintas.kk_penilaian (
  id           uuid primary key default gen_random_uuid(),
  kelompok_id  uuid not null references sipintas.kk_kelompok(id) on delete cascade,
  komponen_id  integer not null references sipintas.kk_komponen(id) on delete cascade,
  penilai_id   uuid references core.orang(id),     -- null untuk komponen yang diisi admin (eLOK)
  tanggal      date,
  dikunci      boolean not null default false,     -- true = final/terkirim
  dikirim_at   timestamptz,
  diisi_oleh   uuid references core.orang(id),
  sumber       text not null default 'sipintas' check (sumber in ('sipintas','admin','impor_sheet')),
  catatan      text,
  updated_at   timestamptz not null default now(),
  unique (kelompok_id, komponen_id)
);
create index if not exists kk_penilaian_penilai on sipintas.kk_penilaian (penilai_id);

create table if not exists sipintas.kk_nilai (
  penilaian_id  uuid not null references sipintas.kk_penilaian(id) on delete restrict,
  mahasiswa_id  uuid not null references core.orang(id),
  butir_id      integer not null references sipintas.kk_butir(id),
  skor          numeric(5,2) not null check (skor between 0 and 100),
  primary key (penilaian_id, mahasiswa_id, butir_id)
);
create index if not exists kk_nilai_mhs on sipintas.kk_nilai (mahasiswa_id);

-- ---------------------------------------------------------------------
-- 3. Trigger: konsistensi & periode terkunci
-- ---------------------------------------------------------------------
create or replace function private.kk_periode_kelompok(p_kelompok uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select k.periode_id from sipintas.kk_kelompok k where k.id = p_kelompok
$$;

create or replace function private.kk_periode_terkunci(p_periode uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select p.dikunci from sipintas.kk_periode p where p.id = p_periode), false)
$$;

create or replace function private.kk_cek_terbuka()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_per uuid; j jsonb := to_jsonb(coalesce(new, old));
begin
  if tg_table_name = 'kk_kelompok' then
    v_per := (j ->> 'periode_id')::uuid;
  elsif tg_table_name in ('kk_anggota', 'kk_penilaian') then
    v_per := private.kk_periode_kelompok((j ->> 'kelompok_id')::uuid);
  else
    select private.kk_periode_kelompok(p.kelompok_id) into v_per
    from sipintas.kk_penilaian p where p.id = (j ->> 'penilaian_id')::uuid;
  end if;
  if private.kk_periode_terkunci(v_per) and current_setting('mydtgd.kk_buka', true) is distinct from 'ya' then
    raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000';
  end if;
  return coalesce(new, old);
end $$;

create or replace function private.kk_isi_anggota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.periode_id := private.kk_periode_kelompok(new.kelompok_id);
  if not exists (select 1 from core.mahasiswa m where m.orang_id = new.mahasiswa_id) then
    raise exception 'Anggota kelompok harus mahasiswa terdaftar.' using errcode = '23514';
  end if;
  return new;
end $$;

create or replace function private.kk_cek_hapus_anggota()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
             where p.kelompok_id = old.kelompok_id and n.mahasiswa_id = old.mahasiswa_id) then
    raise exception 'Mahasiswa ini sudah punya nilai di kelompok tersebut; ubah statusnya menjadi "mundur", jangan dihapus.'
      using errcode = '23503';
  end if;
  return old;
end $$;

create or replace function private.kk_cek_penilaian()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_pengisi text;
begin
  select k.pengisi into v_pengisi from sipintas.kk_komponen k
  where k.id = new.komponen_id and k.periode_id = private.kk_periode_kelompok(new.kelompok_id);
  if not found then
    raise exception 'Komponen tidak termasuk periode kelompok ini.' using errcode = '23514';
  end if;
  if new.penilai_id is not null and not exists (select 1 from core.dosen d where d.orang_id = new.penilai_id)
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

drop trigger if exists trg_kk_anggota_isi on sipintas.kk_anggota;
create trigger trg_kk_anggota_isi before insert or update on sipintas.kk_anggota
  for each row execute function private.kk_isi_anggota();
drop trigger if exists trg_kk_anggota_hapus on sipintas.kk_anggota;
create trigger trg_kk_anggota_hapus before delete on sipintas.kk_anggota
  for each row execute function private.kk_cek_hapus_anggota();
drop trigger if exists trg_kk_penilaian_cek on sipintas.kk_penilaian;
create trigger trg_kk_penilaian_cek before insert or update on sipintas.kk_penilaian
  for each row execute function private.kk_cek_penilaian();

do $$
declare t text;
begin
  foreach t in array array['kk_kelompok','kk_anggota','kk_penilaian','kk_nilai'] loop
    execute format('drop trigger if exists trg_kk_terbuka on sipintas.%I', t);
    execute format('create trigger trg_kk_terbuka before insert or update or delete on sipintas.%I '
                   'for each row execute function private.kk_cek_terbuka()', t);
  end loop;
end $$;

drop trigger if exists trg_upd on sipintas.kk_periode;
create trigger trg_upd before update on sipintas.kk_periode for each row execute function private.set_updated_at();
drop trigger if exists trg_upd on sipintas.kk_kelompok;
create trigger trg_upd before update on sipintas.kk_kelompok for each row execute function private.set_updated_at();

drop trigger if exists trg_audit on sipintas.kk_periode;
create trigger trg_audit after insert or update or delete on sipintas.kk_periode   for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kk_komponen;
create trigger trg_audit after insert or update or delete on sipintas.kk_komponen  for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kk_butir;
create trigger trg_audit after insert or update or delete on sipintas.kk_butir     for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kk_kelompok;
create trigger trg_audit after insert or update or delete on sipintas.kk_kelompok  for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kk_anggota;
create trigger trg_audit after insert or update or delete on sipintas.kk_anggota   for each row execute function private.catat_audit('kelompok_id');
drop trigger if exists trg_audit on sipintas.kk_penilaian;
create trigger trg_audit after insert or update or delete on sipintas.kk_penilaian for each row execute function private.catat_audit();
drop trigger if exists trg_audit on sipintas.kk_nilai;
create trigger trg_audit after insert or update or delete on sipintas.kk_nilai     for each row execute function private.catat_audit('penilaian_id');

-- ---------------------------------------------------------------------
-- 4. Fungsi bantu keamanan
-- ---------------------------------------------------------------------
create or replace function private.kk_admin()
returns boolean language sql stable set search_path = '' as $$
  select private.admin_sipintas('kk')
$$;

create or replace function private.kk_pantau()
returns boolean language sql stable set search_path = '' as $$
  select private.pantau_sipintas('kk')
$$;

-- Saya penilai salah satu komponen di kelompok ini?
create or replace function private.kk_penilai_kelompok(p_kelompok uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.kk_penilaian p
                 where p.kelompok_id = p_kelompok and p.penilai_id = private.orang_saya())
$$;

create or replace function private.kk_boleh_lihat_kelompok(p_kelompok uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.kk_pantau() or private.kk_penilai_kelompok(p_kelompok)
$$;

-- Nilai per butir: pemantau/admin KK, atau penilai penilaian itu sendiri
create or replace function private.kk_boleh_lihat_penilaian(p_penilaian uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.kk_pantau()
      or exists (select 1 from sipintas.kk_penilaian p
                 where p.id = p_penilaian and p.penilai_id = private.orang_saya())
$$;

-- Nama/NIM mahasiswa boleh dilihat penilai kelompoknya (melengkapi aturan TA)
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
$$;

-- Profil & hak saya (versi migrasi 09 + kk)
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
       'kk',        private.level_sipintas('kk'))
  ) end
  from core.orang o
  left join core.dosen d on d.orang_id = o.id
  left join core.tamu g  on g.orang_id = o.id
  where o.id = private.orang_saya()
$$;

-- ---------------------------------------------------------------------
-- 5. View (security_invoker: RLS tetap berlaku)
-- ---------------------------------------------------------------------
create or replace view sipintas.v_kk_komponen with (security_invoker = true) as
select k.id, k.periode_id, k.kode, k.nama, k.grup, k.urutan, k.bobot, k.pengisi, k.peran_penilai, k.dibuka, k.petunjuk,
       (select count(*) from sipintas.kk_butir b where b.komponen_id = k.id)::int as jumlah_butir,
       (select sum(x.bobot) from sipintas.kk_komponen x where x.periode_id = k.periode_id) as total_bobot_periode
from sipintas.kk_komponen k;

create or replace view sipintas.v_kk_anggota with (security_invoker = true) as
select a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.lokasi, a.mahasiswa_id, m.nim, o.nama, o.email,
       a.urutan, a.status, a.nilai_tercatat, a.huruf_tercatat, a.catatan
from sipintas.kk_anggota a
join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id;

create or replace view sipintas.v_kk_penilaian with (security_invoker = true) as
select p.id, kl.periode_id, p.kelompok_id, kl.no as kelompok_no, kl.lokasi,
       p.komponen_id, k.kode as komponen_kode, k.nama as komponen_nama, k.urutan as komponen_urutan,
       k.pengisi, k.peran_penilai, k.dibuka,
       p.penilai_id, coalesce(d.nama_gelar, o.nama) as penilai_nama, d.kode_dosen as penilai_kode, o.email as penilai_email,
       p.tanggal, p.dikunci, p.dikirim_at, p.diisi_oleh, p.sumber, p.catatan, p.updated_at,
       (select count(*) from sipintas.kk_anggota a where a.kelompok_id = p.kelompok_id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.kk_butir b where b.komponen_id = p.komponen_id)::int as jumlah_butir,
       (select count(*) from sipintas.kk_nilai n
          join sipintas.kk_anggota a on a.kelompok_id = p.kelompok_id and a.mahasiswa_id = n.mahasiswa_id and a.status = 'aktif'
         where n.penilaian_id = p.id)::int as jumlah_terisi,
       case when p.dikunci then 'final'
            when exists (select 1 from sipintas.kk_nilai n where n.penilaian_id = p.id) then 'draf'
            else 'belum' end as status
from sipintas.kk_penilaian p
join sipintas.kk_kelompok kl on kl.id = p.kelompok_id
join sipintas.kk_komponen k on k.id = p.komponen_id
left join core.orang o on o.id = p.penilai_id
left join core.dosen d on d.orang_id = p.penilai_id;

-- Kartu dashboard dosen: penilaian yang ditugaskan kepada saya (komponen dibuka)
create or replace view sipintas.v_kk_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status)
                         order by a.urutan nulls last, o.nama)
          from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.kelompok_id) as anggota
from sipintas.v_kk_penilaian v
join sipintas.kk_periode per on per.id = v.periode_id
where v.penilai_id = private.orang_saya() and v.pengisi = 'penilai' and v.dibuka;

-- Nilai per mahasiswa per komponen
create or replace view sipintas.v_kk_nilai_komponen with (security_invoker = true) as
select a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id as komponen_id, k.kode as komponen_kode, k.bobot,
       p.id as penilaian_id, p.dikunci as final,
       count(n.skor)::int as terisi,
       (select count(*) from sipintas.kk_butir b where b.komponen_id = k.id)::int as jumlah_butir,
       round(sum(b.bobot * n.skor) / nullif(sum(b.bobot) filter (where n.skor is not null), 0), 2) as nilai,
       sum(b.bobot * n.skor) / nullif((select sum(x.bobot) from sipintas.kk_butir x where x.komponen_id = k.id), 0)
         * k.bobot / 100 as kontribusi
from sipintas.kk_anggota a
join sipintas.kk_komponen k on k.periode_id = a.periode_id
left join sipintas.kk_penilaian p on p.kelompok_id = a.kelompok_id and p.komponen_id = k.id
left join sipintas.kk_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
left join sipintas.kk_butir b on b.id = n.butir_id
group by a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id, k.kode, k.bobot, p.id, p.dikunci;

-- Rekap per mahasiswa (nilai akhir hanya bila semua komponen lengkap)
create or replace view sipintas.v_kk_rekap with (security_invoker = true) as
with x as (
  select nk.periode_id, nk.kelompok_id, nk.mahasiswa_id,
         jsonb_object_agg(nk.komponen_kode, jsonb_build_object(
            'nilai', nk.nilai, 'kontribusi', round(nk.kontribusi, 4), 'terisi', nk.terisi,
            'jumlah_butir', nk.jumlah_butir, 'final', coalesce(nk.final, false))) as komponen,
         bool_and(nk.terisi = nk.jumlah_butir) as lengkap,
         bool_and(coalesce(nk.final, false)) as semua_final,
         sum(nk.kontribusi) as total
  from sipintas.v_kk_nilai_komponen nk
  group by nk.periode_id, nk.kelompok_id, nk.mahasiswa_id
)
select a.periode_id, a.kelompok_no, a.lokasi, a.kelompok_id, a.mahasiswa_id, a.nim, a.nama, a.status,
       x.komponen, x.lengkap, x.semua_final,
       case when x.lengkap then round(x.total, 2) end as nilai_akhir,
       case when x.lengkap then sipintas.huruf(x.total, 'kk') end as huruf,
       a.nilai_tercatat, a.huruf_tercatat,
       case when x.lengkap and a.nilai_tercatat is not null then round(x.total, 2) - a.nilai_tercatat end as selisih_tercatat
from sipintas.v_kk_anggota a
join x on x.kelompok_id = a.kelompok_id and x.mahasiswa_id = a.mahasiswa_id;

-- ---------------------------------------------------------------------
-- 6. RPC
-- ---------------------------------------------------------------------
create or replace function private.kk_hari_ini()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'Asia/Jakarta')::date
$$;

-- Kirim / simpan draf nilai satu kelompok untuk satu komponen.
--   p_skor = { "<mahasiswa_id>": { "<butir_id>": 85, "<butir_id>": null, … }, … }
--   null/"" menghapus skor (draf). p_final = true → semua anggota aktif × butir wajib terisi, lalu dikunci.
create or replace function sipintas.kk_kirim_nilai(
  p_penilaian_id uuid, p_skor jsonb, p_final boolean default false, p_tanggal date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_admin boolean := private.kk_admin();
  v       record;
  m       record;
  b       record;
  v_mhs   uuid;
  v_butir integer;
  v_skor  numeric;
  v_kurang integer;
begin
  if v_me is null then raise exception 'Belum login.' using errcode = '42501'; end if;

  select p.*, k.pengisi, k.dibuka, k.periode_id, per.dikunci as per_dikunci
    into v
  from sipintas.kk_penilaian p
  join sipintas.kk_komponen k on k.id = p.komponen_id
  join sipintas.kk_periode per on per.id = k.periode_id
  where p.id = p_penilaian_id
  for update of p;
  if not found then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;

  if not v_admin then
    if v.pengisi <> 'penilai' or v.penilai_id is distinct from v_me then
      raise exception 'Anda bukan penilai kelompok ini untuk komponen tersebut.' using errcode = '42501';
    end if;
    if not v.dibuka then raise exception 'Penilaian komponen ini belum/tidak dibuka.' using errcode = '55000'; end if;
  end if;
  if v.per_dikunci then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if v.dikunci then raise exception 'Nilai sudah final. Minta admin KK membuka kunci bila perlu diubah.' using errcode = '55000'; end if;
  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;

  for m in select key, value from jsonb_each(p_skor) loop
    begin v_mhs := m.key::uuid;
    exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
    if not exists (select 1 from sipintas.kk_anggota a
                   where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
      raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
    end if;
    if jsonb_typeof(m.value) <> 'object' then raise exception 'Format skor tidak valid.' using errcode = '22023'; end if;

    for b in select key, value from jsonb_each(m.value) loop
      begin v_butir := b.key::integer;
      exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.kk_butir x where x.id = v_butir and x.komponen_id = v.komponen_id) then
        raise exception 'Butir % bukan bagian komponen ini.', b.key using errcode = '22023';
      end if;
      if b.value is null or jsonb_typeof(b.value) = 'null' or (jsonb_typeof(b.value) = 'string' and btrim(b.value #>> '{}') = '') then
        delete from sipintas.kk_nilai n where n.penilaian_id = v.id and n.mahasiswa_id = v_mhs and n.butir_id = v_butir;
        continue;
      end if;
      begin v_skor := (b.value #>> '{}')::numeric;
      exception when others then raise exception 'Skor harus angka 0–100.' using errcode = '22023'; end;
      if v_skor < 0 or v_skor > 100 then raise exception 'Skor harus 0–100 (ditemukan %).', v_skor using errcode = '22023'; end if;
      insert into sipintas.kk_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
      values (v.id, v_mhs, v_butir, round(v_skor, 2))
      on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    end loop;
  end loop;

  if p_final then
    select count(*) into v_kurang
    from sipintas.kk_anggota a
    cross join sipintas.kk_butir bt
    where a.kelompok_id = v.kelompok_id and a.status = 'aktif' and bt.komponen_id = v.komponen_id
      and not exists (select 1 from sipintas.kk_nilai n
                      where n.penilaian_id = v.id and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bt.id);
    if v_kurang > 0 then
      raise exception 'Masih ada % skor kosong. Lengkapi semua butir untuk semua anggota sebelum mengirim.', v_kurang
        using errcode = '22023';
    end if;
  end if;

  update sipintas.kk_penilaian set
    dikunci    = p_final,
    dikirim_at = case when p_final then now() else dikirim_at end,
    tanggal    = case when p_final then coalesce(p_tanggal, tanggal, private.kk_hari_ini()) else coalesce(p_tanggal, tanggal) end,
    diisi_oleh = v_me,
    sumber     = case when v.penilai_id is not null and v.penilai_id = v_me then 'sipintas' else 'admin' end
  where id = v.id;

  return (select to_jsonb(x) from sipintas.v_kk_penilaian x where x.id = v.id);
end $$;

create or replace function sipintas.kk_buka_kunci(p_penilaian_id uuid, p_alasan text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan wajib diisi.' using errcode = '22023'; end if;
  update sipintas.kk_penilaian
     set dikunci = false,
         catatan = concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI')
                             || ' buka kunci oleh ' || private.email_saya() || ': ' || btrim(p_alasan))
   where id = p_penilaian_id and dikunci;
  if not found then raise exception 'Penilaian tidak ditemukan atau belum final.' using errcode = 'P0002'; end if;
end $$;

-- Buka/tutup komponen (kartu dosen) — admin KK
create or replace function sipintas.kk_atur_komponen(p_komponen_id integer, p_dibuka boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  update sipintas.kk_komponen set dibuka = p_dibuka where id = p_komponen_id;
  if not found then raise exception 'Komponen tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Kunci / buka periode — admin KK (alasan wajib saat membuka)
create or replace function sipintas.kk_kunci_periode(p_periode_id uuid, p_kunci boolean, p_alasan text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if not p_kunci and coalesce(btrim(p_alasan), '') = '' then
    raise exception 'Alasan wajib diisi untuk membuka periode.' using errcode = '22023';
  end if;
  update sipintas.kk_periode
     set dikunci = p_kunci,
         status  = case when p_kunci then 'selesai' else status end,
         catatan = case when p_alasan is null then catatan
                        else concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI')
                             || case when p_kunci then ' dikunci' else ' dibuka' end || ' oleh ' || private.email_saya() || ': ' || btrim(p_alasan)) end
   where id = p_periode_id;
  if not found then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Periode baru; komponen & rubrik disalin dari periode lain (default: periode terbaru)
create or replace function sipintas.kk_buat_periode(
  p_kode text, p_nama text, p_salin_dari uuid default null, p_semester text default null,
  p_tanggal_mulai date default null, p_tanggal_selesai date default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_src uuid := p_salin_dari; k record; v_k integer;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  insert into sipintas.kk_periode (kode, nama, semester, tanggal_mulai, tanggal_selesai)
  values (btrim(p_kode), btrim(p_nama), p_semester, p_tanggal_mulai, p_tanggal_selesai)
  returning id into v_id;
  if v_src is null then
    select p.id into v_src from sipintas.kk_periode p where p.id <> v_id
    order by coalesce(p.tanggal_mulai, p.created_at::date) desc, p.created_at desc limit 1;
  end if;
  for k in select * from sipintas.kk_komponen where periode_id = v_src order by urutan loop
    insert into sipintas.kk_komponen (periode_id, kode, nama, grup, urutan, bobot, pengisi, peran_penilai, dibuka, petunjuk)
    values (v_id, k.kode, k.nama, k.grup, k.urutan, k.bobot, k.pengisi, k.peran_penilai, false, k.petunjuk)
    returning id into v_k;
    insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot)
    select v_k, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.bobot from sipintas.kk_butir b where b.komponen_id = k.id;
  end loop;
  return v_id;
end $$;

-- Cari dosen/tamu dari kode 3 huruf atau email
create or replace function private.kk_cari_penilai(p_teks text)
returns uuid language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select d.orang_id from core.dosen d where d.kode_dosen = upper(btrim(p_teks))),
    (select o.id from core.orang o where o.email = lower(btrim(p_teks)) and o.aktif
       and (exists (select 1 from core.dosen d where d.orang_id = o.id)
            or exists (select 1 from core.tamu g where g.orang_id = o.id))))
$$;

-- ---------------------------------------------------------------------
-- Impor kelompok dari CSV (frontend mengurai CSV "," atau ";" menjadi JSON).
--   p_baris = [ { "baris": 2, "kelompok": "1", "lokasi": "Y", "nim": "23/521212/TK/57490",
--                 "nama": "…", "email": "…", "pretest": "DYN", "shift1": "HST", … }, … ]
--   Kolom penilai = kode komponen yang diisi penilai (pretest, shift1, shift2, shift3, studio);
--   isi kode dosen 3 huruf atau email. Cukup diisi di salah satu baris kelompok.
--   p_simpan = false → hanya periksa (pratinjau). p_ganti = true → anggota periode yang tidak ada
--   di file dikeluarkan (atau ditandai "mundur" bila sudah punya nilai).
--   Mengembalikan { ok, disimpan, ringkasan, galat[], peringatan[] }. Tidak menyimpan apa pun bila ada galat.
-- ---------------------------------------------------------------------
create or replace function sipintas.kk_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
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
  galat     jsonb := '[]';
  warn      jsonb := '[]';
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0; n_tugas int := 0;
  v_kid     uuid;
  g         record;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kk_periode where id = p_periode_id) then
    raise exception 'Periode tidak ditemukan.' using errcode = 'P0002';
  end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists kk_imp (
    baris int, kelompok int, lokasi text, nim text, nama text, email text, mahasiswa_id uuid, penilai jsonb
  ) on commit drop;
  truncate pg_temp.kk_imp;

  -- ---- 1. Validasi per baris
  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    if jsonb_typeof(r) <> 'object' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', 'Baris tidak valid'); continue;
    end if;
    -- kelompok
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1–999)', v_teks));
      continue;
    end if;
    v_kel := v_teks::int;
    -- NIM
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 23/521212/TK/57490', r ->> 'nim'));
      continue;
    end if;
    if exists (select 1 from pg_temp.kk_imp t where t.nim = v_nim) then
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
    for k in select kk.kode from sipintas.kk_komponen kk where kk.periode_id = p_periode_id and kk.pengisi = 'penilai' loop
      v_teks := nullif(btrim(coalesce(r ->> k.kode, '')), '');
      if v_teks is not null and private.kk_cari_penilai(v_teks) is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Penilai %s "%s" tidak dikenal (pakai kode dosen 3 huruf atau email)', k.kode, v_teks));
      end if;
    end loop;
    insert into pg_temp.kk_imp values (v_baris, v_kel, nullif(btrim(coalesce(r ->> 'lokasi', '')), ''), v_nim,
                                       v_nama, v_email, v_mhs, r);
  end loop;

  -- ---- 2. Validasi per kelompok: lokasi & penilai harus seragam
  for g in select t.kelompok, array_agg(distinct t.lokasi) filter (where t.lokasi is not null) as lok
           from pg_temp.kk_imp t group by t.kelompok loop
    if coalesce(array_length(g.lok, 1), 0) > 1 then
      warn := warn || jsonb_build_object('baris', null, 'pesan',
                format('Kelompok %s: lokasi berbeda-beda (%s); dipakai "%s"', g.kelompok, array_to_string(g.lok, ', '), g.lok[1]));
    end if;
    for k in select kk.id, kk.kode from sipintas.kk_komponen kk where kk.periode_id = p_periode_id and kk.pengisi = 'penilai' loop
      if (select count(distinct private.kk_cari_penilai(t.penilai ->> k.kode)) from pg_temp.kk_imp t
          where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.penilai ->> k.kode, '')), '') is not null) > 1 then
        galat := galat || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: penilai %s berbeda antar baris', g.kelompok, k.kode));
        continue;
      end if;
      v_pen := (select private.kk_cari_penilai(t.penilai ->> k.kode) from pg_temp.kk_imp t
                where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.penilai ->> k.kode, '')), '') is not null limit 1);
      if v_pen is null then continue; end if;
      select p.* into v_ada from sipintas.kk_penilaian p join sipintas.kk_kelompok kl on kl.id = p.kelompok_id
      where kl.periode_id = p_periode_id and kl.no = g.kelompok and p.komponen_id = k.id;
      if found and v_ada.penilai_id is distinct from v_pen then
        if v_ada.dikunci then
          galat := galat || jsonb_build_object('baris', null, 'pesan',
                     format('Kelompok %s: penilai %s tidak bisa diganti karena nilainya sudah final (buka kunci dulu)', g.kelompok, k.kode));
        elsif exists (select 1 from sipintas.kk_nilai n where n.penilaian_id = v_ada.id) then
          warn := warn || jsonb_build_object('baris', null, 'pesan',
                    format('Kelompok %s: penilai %s diganti, draf nilai dari penilai lama tetap tersimpan', g.kelompok, k.kode));
        end if;
      end if;
    end loop;
  end loop;

  -- ---- 3. Pindah kelompok / keluar
  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.kk_imp t
           join sipintas.kk_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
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
                    exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
             join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan',
                format('%s (kelompok %s) tidak ada di file → %s', g.nim, g.no,
                       case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object(
         'baris', (select count(*) from pg_temp.kk_imp),
         'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.kk_imp t
                           where not exists (select 1 from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.kk_imp where mahasiswa_id is null)),
      'galat', galat, 'peringatan', warn);
  end if;

  -- ---- 4. Simpan
  for g in select t.kelompok, (array_agg(t.lokasi order by t.baris) filter (where t.lokasi is not null))[1] as lokasi
           from pg_temp.kk_imp t group by t.kelompok loop
    select kl.id into v_kid from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    if v_kid is null then
      insert into sipintas.kk_kelompok (periode_id, no, lokasi) values (p_periode_id, g.kelompok, g.lokasi) returning id into v_kid;
      n_kel_baru := n_kel_baru + 1;
    elsif g.lokasi is not null then
      update sipintas.kk_kelompok set lokasi = g.lokasi where id = v_kid and lokasi is distinct from g.lokasi;
    end if;
  end loop;

  for g in select * from pg_temp.kk_imp t order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama) values (g.email, g.nama) returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    select kl.id into v_kid from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    select a.* into v_ada from sipintas.kk_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kk_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      delete from sipintas.kk_anggota a where a.kelompok_id = v_ada.kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kk_anggota a where a.kelompok_id = v_kid));
      n_pindah := n_pindah + 1;
    elsif v_ada.status <> 'aktif' then
      update sipintas.kk_anggota set status = 'aktif' where kelompok_id = v_kid and mahasiswa_id = v_mhs;
    end if;
    update pg_temp.kk_imp set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;

  -- penugasan penilai
  for g in select distinct t.kelompok from pg_temp.kk_imp t loop
    select kl.id into v_kid from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    for k in select kk.id, kk.kode from sipintas.kk_komponen kk where kk.periode_id = p_periode_id and kk.pengisi = 'penilai' loop
      v_pen := (select private.kk_cari_penilai(t.penilai ->> k.kode) from pg_temp.kk_imp t
                where t.kelompok = g.kelompok and nullif(btrim(coalesce(t.penilai ->> k.kode, '')), '') is not null limit 1);
      if v_pen is null then continue; end if;
      insert into sipintas.kk_penilaian (kelompok_id, komponen_id, penilai_id) values (v_kid, k.id, v_pen)
      on conflict (kelompok_id, komponen_id) do update set penilai_id = excluded.penilai_id
        where sipintas.kk_penilaian.penilai_id is distinct from excluded.penilai_id;
      if found then n_tugas := n_tugas + 1; end if;
    end loop;
  end loop;

  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      if g.ada_nilai then
        update sipintas.kk_anggota set status = 'mundur' where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id and status <> 'mundur';
        n_mundur := n_mundur + 1;
      else
        delete from sipintas.kk_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kk_imp), 'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur, 'penugasan_berubah', n_tugas),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------------
-- Impor nilai oleh admin per NIM (mis. nilai eLOK, atau nilai dari formulir kertas).
--   p_baris = [ { "baris": 2, "nim": "…", "skor": 81.7 } ]            (komponen 1 butir)
--          atau [ { "baris": 2, "nim": "…", "1": 80, "2": 75, "3": 90 } ] (kunci = nomor butir)
--   p_final = true → penilaian kelompok yang lengkap langsung dikunci.
-- ---------------------------------------------------------------------
create or replace function sipintas.kk_impor_nilai(
  p_periode_id uuid, p_komponen text, p_baris jsonb, p_final boolean default false, p_simpan boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_k     record;
  r       jsonb;
  i       integer := 0;
  v_baris integer;
  v_nim   text;
  v_a     record;
  bt      record;
  v_val   text;
  v_skor  numeric;
  v_pid   uuid;
  v_me    uuid := private.orang_saya();
  galat   jsonb := '[]';
  warn    jsonb := '[]';
  n_skor  integer := 0;
  n_final integer := 0;
  g       record;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  select * into v_k from sipintas.kk_komponen where periode_id = p_periode_id and kode = p_komponen;
  if not found then raise exception 'Komponen "%" tidak ada di periode ini.', p_komponen using errcode = 'P0002'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;

  create temp table if not exists kk_impn (baris int, kelompok_id uuid, mahasiswa_id uuid, butir_id int, skor numeric) on commit drop;
  truncate pg_temp.kk_impn;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    select a.kelompok_id, a.mahasiswa_id, a.status into v_a
    from sipintas.kk_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id
    where a.periode_id = p_periode_id and m.nim = v_nim;
    if not found then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" bukan peserta KK periode ini', v_nim)); continue;
    end if;
    if v_a.status <> 'aktif' then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('%s berstatus mundur – dilewati', v_nim)); continue;
    end if;
    if exists (select 1 from pg_temp.kk_impn t where t.mahasiswa_id = v_a.mahasiswa_id) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali', v_nim)); continue;
    end if;
    if exists (select 1 from sipintas.kk_penilaian p where p.kelompok_id = v_a.kelompok_id and p.komponen_id = v_k.id and p.dikunci) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s: nilai %s kelompoknya sudah final (buka kunci dulu)', v_nim, p_komponen)); continue;
    end if;
    for bt in select * from sipintas.kk_butir where komponen_id = v_k.id order by no loop
      v_val := nullif(btrim(coalesce(r ->> bt.no::text,
                 case when (select count(*) from sipintas.kk_butir x where x.komponen_id = v_k.id) = 1 then r ->> 'skor' end, '')), '');
      if v_val is null then continue; end if;
      v_val := replace(v_val, ',', '.');
      begin v_skor := v_val::numeric;
      exception when others then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s: skor butir %s "%s" bukan angka', v_nim, bt.no, v_val)); continue;
      end;
      if v_skor < 0 or v_skor > 100 then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s: skor butir %s harus 0–100', v_nim, bt.no)); continue;
      end if;
      insert into pg_temp.kk_impn values (v_baris, v_a.kelompok_id, v_a.mahasiswa_id, bt.id, round(v_skor, 2));
    end loop;
  end loop;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object('mahasiswa', (select count(distinct mahasiswa_id) from pg_temp.kk_impn),
                                      'skor', (select count(*) from pg_temp.kk_impn)),
      'galat', galat, 'peringatan', warn);
  end if;

  for g in select distinct kelompok_id from pg_temp.kk_impn loop
    insert into sipintas.kk_penilaian (kelompok_id, komponen_id, sumber, diisi_oleh)
    values (g.kelompok_id, v_k.id, 'admin', v_me)
    on conflict (kelompok_id, komponen_id) do update set diisi_oleh = excluded.diisi_oleh
    returning id into v_pid;
    insert into sipintas.kk_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
    select v_pid, t.mahasiswa_id, t.butir_id, t.skor from pg_temp.kk_impn t where t.kelompok_id = g.kelompok_id
    on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    get diagnostics i = row_count; n_skor := n_skor + i;
    update sipintas.kk_penilaian p set sumber = case when p.penilai_id is null then 'admin' else p.sumber end,
           dikunci = p_final and not exists (
             select 1 from sipintas.kk_anggota a cross join sipintas.kk_butir bx
             where a.kelompok_id = g.kelompok_id and a.status = 'aktif' and bx.komponen_id = v_k.id
               and not exists (select 1 from sipintas.kk_nilai n where n.penilaian_id = v_pid and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bx.id)),
           dikirim_at = case when p_final then now() else p.dikirim_at end,
           tanggal = case when p_final then coalesce(p.tanggal, private.kk_hari_ini()) else p.tanggal end
     where p.id = v_pid;
    if p_final and (select dikunci from sipintas.kk_penilaian where id = v_pid) then n_final := n_final + 1; end if;
  end loop;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('mahasiswa', (select count(distinct mahasiswa_id) from pg_temp.kk_impn), 'skor', n_skor,
                                    'kelompok_final', n_final),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------------
-- 7. RLS + GRANT
-- ---------------------------------------------------------------------
alter table sipintas.kk_periode   enable row level security;
alter table sipintas.kk_komponen  enable row level security;
alter table sipintas.kk_butir     enable row level security;
alter table sipintas.kk_kelompok  enable row level security;
alter table sipintas.kk_anggota   enable row level security;
alter table sipintas.kk_penilaian enable row level security;
alter table sipintas.kk_nilai     enable row level security;

do $$
declare t text; p text;
begin
  foreach t in array array['kk_periode','kk_komponen','kk_butir','kk_kelompok','kk_anggota','kk_penilaian','kk_nilai'] loop
    for p in select policyname from pg_policies where schemaname = 'sipintas' and tablename = t loop
      execute format('drop policy %I on sipintas.%I', p, t);
    end loop;
  end loop;
end $$;

-- Referensi: dibaca semua pengguna terdaftar
create policy kk_periode_baca  on sipintas.kk_periode  for select to authenticated using ((select private.orang_saya()) is not null);
create policy kk_komponen_baca on sipintas.kk_komponen for select to authenticated using ((select private.orang_saya()) is not null);
create policy kk_butir_baca    on sipintas.kk_butir    for select to authenticated using ((select private.orang_saya()) is not null);
-- Periode: admin KK mengubah keterangan (kolom terbatas lewat GRANT); dibuat lewat RPC
create policy kk_periode_ubah  on sipintas.kk_periode  for update to authenticated
  using ((select private.kk_admin())) with check ((select private.kk_admin()));
-- Rubrik & bobot: superadmin saja (keputusan 19 Nov 2026)
create policy kk_komponen_tulis on sipintas.kk_komponen for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));
create policy kk_butir_tulis    on sipintas.kk_butir    for all to authenticated
  using ((select private.is_superadmin())) with check ((select private.is_superadmin()));

-- Kelompok & anggota: pemantau/admin KK, atau penilai kelompok itu
create policy kk_kelompok_baca on sipintas.kk_kelompok for select to authenticated
  using (private.kk_boleh_lihat_kelompok(id));
create policy kk_kelompok_tulis on sipintas.kk_kelompok for all to authenticated
  using ((select private.kk_admin())) with check ((select private.kk_admin()));
create policy kk_anggota_baca on sipintas.kk_anggota for select to authenticated
  using (private.kk_boleh_lihat_kelompok(kelompok_id));
create policy kk_anggota_tulis on sipintas.kk_anggota for all to authenticated
  using ((select private.kk_admin())) with check ((select private.kk_admin()));

-- Penugasan/status: pemantau/admin KK atau penilainya; admin mengatur penugasan (kolom terbatas)
create policy kk_penilaian_baca on sipintas.kk_penilaian for select to authenticated
  using ((select private.kk_pantau()) or penilai_id = (select private.orang_saya()));
create policy kk_penilaian_tulis on sipintas.kk_penilaian for all to authenticated
  using ((select private.kk_admin())) with check ((select private.kk_admin()));

-- Nilai per butir: baca terbatas, TIDAK ADA policy tulis (hanya lewat RPC)
create policy kk_nilai_baca on sipintas.kk_nilai for select to authenticated
  using (private.kk_boleh_lihat_penilaian(penilaian_id));

revoke all on sipintas.kk_periode, sipintas.kk_komponen, sipintas.kk_butir, sipintas.kk_kelompok,
  sipintas.kk_anggota, sipintas.kk_penilaian, sipintas.kk_nilai from public, anon, authenticated;
grant select on sipintas.kk_periode, sipintas.kk_komponen, sipintas.kk_butir, sipintas.kk_kelompok,
  sipintas.kk_anggota, sipintas.kk_penilaian, sipintas.kk_nilai to authenticated;
grant update (nama, semester, tanggal_mulai, tanggal_selesai, status, catatan) on sipintas.kk_periode to authenticated;
grant insert, update, delete on sipintas.kk_komponen, sipintas.kk_butir to authenticated;          -- RLS: superadmin
grant insert, update, delete on sipintas.kk_kelompok to authenticated;                              -- RLS: admin KK
grant insert (kelompok_id, mahasiswa_id, urutan, status, catatan),
      update (urutan, status, catatan), delete on sipintas.kk_anggota to authenticated;             -- RLS: admin KK
grant insert (kelompok_id, komponen_id, penilai_id, tanggal, catatan),
      update (penilai_id, tanggal, catatan), delete on sipintas.kk_penilaian to authenticated;      -- RLS: admin KK
grant select on sipintas.v_kk_komponen, sipintas.v_kk_anggota, sipintas.v_kk_penilaian, sipintas.v_kk_kartu,
  sipintas.v_kk_nilai_komponen, sipintas.v_kk_rekap to authenticated;
grant all on sipintas.kk_periode, sipintas.kk_komponen, sipintas.kk_butir, sipintas.kk_kelompok,
  sipintas.kk_anggota, sipintas.kk_penilaian, sipintas.kk_nilai to service_role;

revoke execute on function
  sipintas.kk_kirim_nilai(uuid, jsonb, boolean, date), sipintas.kk_buka_kunci(uuid, text),
  sipintas.kk_atur_komponen(integer, boolean), sipintas.kk_kunci_periode(uuid, boolean, text),
  sipintas.kk_buat_periode(text, text, uuid, text, date, date),
  sipintas.kk_impor_kelompok(uuid, jsonb, boolean, boolean),
  sipintas.kk_impor_nilai(uuid, text, jsonb, boolean, boolean)
from public, anon;
grant execute on function
  sipintas.kk_kirim_nilai(uuid, jsonb, boolean, date), sipintas.kk_buka_kunci(uuid, text),
  sipintas.kk_atur_komponen(integer, boolean), sipintas.kk_kunci_periode(uuid, boolean, text),
  sipintas.kk_buat_periode(text, text, uuid, text, date, date),
  sipintas.kk_impor_kelompok(uuid, jsonb, boolean, boolean),
  sipintas.kk_impor_nilai(uuid, text, jsonb, boolean, boolean)
to authenticated;
revoke execute on all functions in schema private from public, anon;
grant execute on function
  private.kk_admin(), private.kk_pantau(), private.kk_penilai_kelompok(uuid), private.kk_boleh_lihat_kelompok(uuid),
  private.kk_boleh_lihat_penilaian(uuid), private.kk_periode_kelompok(uuid), private.kk_periode_terkunci(uuid),
  private.kk_hari_ini(), private.kk_cari_penilai(text), private.boleh_lihat_orang(uuid)
to authenticated;
grant execute on all functions in schema sipintas, private to service_role;

-- ---------------------------------------------------------------------
-- 8. Periode 2025/2026 + rubrik (dari formulir lama & rumus Sheet1)
--    Bobot butir = persen di header sheet (relatif di dalam komponen).
-- ---------------------------------------------------------------------
insert into sipintas.kk_periode (kode, nama, tanggal_mulai, tanggal_selesai, status, sumber, catatan)
values ('2025/2026', 'Kemah Kerja 2025/2026', '2025-12-24', '2026-02-03', 'selesai', 'impor_sheet',
        'Diimpor dari spreadsheet "Penilaian Kemah Kerja" (Sheet1).')
on conflict (kode) do nothing;

do $$
declare v_per uuid := (select id from sipintas.kk_periode where kode = '2025/2026');
begin
  if exists (select 1 from sipintas.kk_komponen where periode_id = v_per) then return; end if;
  insert into sipintas.kk_komponen (periode_id, kode, nama, grup, urutan, bobot, pengisi, peran_penilai, petunjuk) values
    (v_per, 'elok',    'Pre-test eLOK',                               'Pre-test (15%)',              1,  5, 'admin',   null,
       'Nilai tes daring eLOK (a3). Diinput admin per NIM.'),
    (v_per, 'pretest', 'Pre-test Alat',                               'Pre-test (15%)',              2, 10, 'penilai', 'Dosen Penguji',
       E'Waktu ujian setiap mahasiswa maksimum 25 menit. Soal wajib: sentering (maks. 7 menit). '
       'Dosen penguji menentukan dua soal pilihan (maks. 9 menit per soal): a) setting satuan dan setting pengukuran; '
       'b) cek alat/kalibrasi (kolimasi, indeks vertikal, konstanta jarak); c) pengukuran sudut dan jarak; '
       'd) pengukuran detil dan manajemen data perekaman.'),
    (v_per, 'shift1',  'Shift 1 – Pengukuran Kerangka Peta',          'Pengukuran lapangan',         3, 19, 'penilai', 'Dosen Pembimbing', null),
    (v_per, 'shift2',  'Shift 2 – Pengukuran Detail',                 'Pengukuran lapangan',         4, 18, 'penilai', 'Dosen Pembimbing', null),
    (v_per, 'shift3',  'Shift 3 – Penggambaran dan Uji Peta',         'Penggambaran & uji peta',     5, 18, 'penilai', 'Dosen Pembimbing', null),
    (v_per, 'studio',  'Studio – Penggambaran, Laporan & Responsi',   'Studio',                      6, 30, 'penilai', 'Dosen Pembimbing', null);

  insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot)
  select k.id, 1, 'a3', null, 'Nilai tes eLOK', null, 1 from sipintas.kk_komponen k where k.periode_id = v_per and k.kode = 'elok';
  insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot)
  select k.id, v.no, 'k3', null, v.uraian, null, 1
  from sipintas.kk_komponen k,
       (values (1, 'Soal wajib: sentering — 80–100 ≤ 3 menit; 70–79 3–5 menit; 60–69 5–7 menit; <60 > 7 menit'),
               (2, 'Soal pilihan pertama (a/b/c/d)'),
               (3, 'Soal pilihan kedua (a/b/c/d)')) as v(no, uraian)
  where k.periode_id = v_per and k.kode = 'pretest';
end $$;

-- Rubrik shift & studio (teks dari formulir lama page_penilaiankk*.html)
do $$
declare v_per uuid := (select id from sipintas.kk_periode where kode = '2025/2026');
begin
  if exists (select 1 from sipintas.kk_butir b join sipintas.kk_komponen k on k.id = b.komponen_id where k.periode_id = v_per and k.kode = 'shift1') then return; end if;
  insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot)
  select k.id, v.* from sipintas.kk_komponen k, (values
    (1, 'f1', 'CLO-9: Mahasiswa mampu melaksanakan kegiatan sesuai target dan jadwal', 'Disiplin dalam mengikuti setiap tahapan kegiatan, mengumpulkan laporan harian dan progress kinerja', array['Menghadiri 100% kegiatan, melaksanakan pekerjaan sesuai target & jadwal', 'Menghadiri >95% kegiatan, pekerjaan sesuai target tapi tidak sesuai jadwal', 'Menghadiri >90% kegiatan, pekerjaan sesuai target tapi jadwal tidak sesuai', 'Menghadiri <90% kegiatan, tidak mampu melaksanakan sesuai target/jadwal'], 0.55),
    (2, 'g1', 'CLO-10: Mahasiswa mampu menyajikan atau mempresentasikan perkembangan pekerjaan', 'Kemampuan mendemonstrasikan pemahaman baik lisan maupun tulis', array['Menyajikan dengan lengkap & jelas berdasarkan data', 'Menyajikan dengan data belum lengkap', 'Menyajikan verbal/tulis tapi tidak berbasis data', 'Tidak mampu menyajikan secara baik'], 0.55),
    (3, 'g2', 'CLO-11: Mahasiswa mampu memberikan data hasil kemah kerja untuk memberikan informasi mengenai perkembangan progress', 'Kemampuan menyampaikan informasi berdasarkan data', array['Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya setiap harinya', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya, namun tidak setiap hari', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada beberapa tahapan kegiatan, namun tidak lengkap', 'Tidak mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya'], 0.55),
    (4, 'd1', 'CLO-6: Mahasiswa mampu menyusun pembagian tugas untuk memastikan pekerjaan dapat diselesaikan tepat waktu.', 'Kemampuan menyusun pembagian tugas tim', array['Mampu menyusun: job deksripsi pembagian tugas yang memastikan semua anggota dapat melakukan setiap tahapan pekerjaan (desain, pengukuran, perhitungan, pengambaran dan evaluasi)', 'Mampu menyusun: job deksripsi pembagian tugas belum merata untuk setiap tahapan pekerjaan (desain, pengukuran, perhitungan, pengambaran dan evaluasi)', 'mampu menyusun hanya job deksripsi', 'Belum mampu menyusun job deskripsi dan pembagian tugas yang merata'], 0.55),
    (5, 'd2', 'CLO-7: Mahasiswa mampu mengintegrasikan hasil diskusi kelompok untuk pengambilan keputusan terkait pekerjaan kemah kerja', 'Kemampuan pengambilan keputusan hasil diskusi', array['Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja mengimplementasikan hasil keputusan', 'Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja', 'Mampu hanya mengintegrasikan hasil diskusi', 'Tidak mampu mengintegrasikan dan mengambil keputusan terkait pekerjaan'], 0.55),
    (6, 'd3', 'CLO-8: Mahasiswa mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan terkait tugas masing-masing anggota kelompok', 'Kemampuan berkomunikasi dan berinteraksi', array['Mampu: berkomunikasi antar anggota saling memberikan saran dan masukan menyepakati hasil keputusan bersama', 'Mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan', 'Mampu hanya berkomunikasi antar anggota', 'Tidak mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan.'], 0.55),
    (7, 'c1', 'CLO-2: Mahasiswa mampu mengidentifikasi kondisi dan permasalahan lapangan berdasarkan hasil survei pendahuluan, dan menyajikannya dalam bentuk sketsa.', 'Kemampuan mengidentifikasi kondisi dan kendala/ permasalahan', array['Mampu menjelaskan secara lengkap 3 (tiga) komponen hasil survei pendahuluan, meliputi : kondisi topografi, distribusi detil planimetris, dan kendala yang dihadapi di lapangan', 'Mampu menjelaskan hanya 2 (dua) komponen hasil survei pendahuluan.', 'Mampu menjelaskan hanya 1 (satu) komponen hasil survei pendahuluan.', 'Belum mampu menjelaskan semua komponen hasil survei pendahuluan.'], 1.57),
    (8, 'c1', 'CLO-2: Mahasiswa mampu mengidentifikasi kondisi dan permasalahan lapangan berdasarkan hasil survei pendahuluan, dan menyajikannya dalam bentuk sketsa.', 'Kemampuan menyajikan kondisi lapangan dengan sketsa', array['Mampu menyajikan sketsa planimetris dan sketsa pola garis kontur secara lengkap dan benar sesuai kondisi lapangan.', 'Mampu menyajikan sketsa planimetris secara lengkap dan benar; sedangkan sketsa pola garis kontur kurang sesuai.', 'Hanya mampu menyajikan sketsa planimetris secara lengkap, meskipun kurang sesuai kondisi lapangan.', 'Belum mampu menyajikan sketsa planimetris maupun pola garis kontur.'], 1.57),
    (9, 'c3', 'CLO-3: Mampu melaksanakan pengukuran dan pemetaan sesuai KAK, kondisi, dan permasalahan yang ada di lapangan', 'Kemampuan pelaksanaan pengukuran', array['Mampu melaksanakan semua pengukuran KKH dan KKV sesuai KAK dan TOR kemah kerja', 'Mampu melaksanakan semua pengukuran (KKH dan KKV), namun salah satu tidak sesuai KAK dan TOR', 'Mampu melaksanakan semua pengukuran KKH dan KKV, namun keduanya tidak sesuai KAK dan TOR kemah kerja', 'Belum mampu melaksanakan semua pengukuran KKH dan KKV'], 3.14),
    (10, 'c4', 'CLO-4: Mahasiswa mampu menentukan solusi alternatif dalam kegiatan desain dan pengukuran KKH dan KKV', 'Kemampuan menentukan solusi dan penyelesaian permasalahan dalam setiap tahapan kegiatan', array['Mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam kegiatan: (a) desain pengukuran KKH, (b) desain pengukuran KKV, (c) pengukuran KKH, (d) pengukuran KKV.', 'Mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam 3 (tiga) kegiatan saja di antara kegiatan (a), (b), (c), (d).', 'Hanya mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam 2 (dua) kegiatan saja di antara kegiatan (a), (b), (c), (d).', 'Belum mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam kegiatan.'], 3.14),
    (11, 'k1', 'CLO-12: Mahasiswa mampu menetapkan metode dan peralatan/software dalam kegiatan pengukuran, pengolahan, dan penyajian sesuai kondisi di lapangan berdasarkan KAK yang telah ditetapkan.', 'Kemampuan memilih dan menetapkan metode dan peralatan/ software sesuai kondisi dan KAK', array['Mampu menetapkan 3 (tiga) kriteria berikut: Metode pengukuran KKH dan KKV peralatan pengukuran KKH dan KKV Pengolahan, dan penyajian hasil ukuran KKH dan KKV sesuai kondisi di lapangan dan KAK yang telah ditetapkan.', 'Hanya mampu menetapkan 2 (dua) kriteria diantara: (a), (b), (c)', 'Hanya mampu menetapkan 1 (satu) kriteria diantara: (a), (b), (c)', 'Belum mampu menetapkan diantara kriteria: (a), (b), (c)'], 3.14),
    (12, 'k3', 'CLO-13: Mahasiswa mampu mengaplikasikan metode dan peralatan/software dalam kegiatan pengukuran, pengolahan, dan penyajian sesuai kondisi di lapangan berdasarkan KAK yang telah ditetapkan.', 'Kemampuan mengaplikasikan metode dan peralatan/ software sesuai kondisi dan KAK', array['Mampu mengaplikasikan 3 (tiga) kriteria berikut: Metode pengukuran KKH dan KKV peralatan pengukuran KKH dan KKV Pengolahan, dan penyajian hasil ukuran KKH dan KKV sesuai kondisi di lapangan dan KAK yang telah ditetapkan.', 'Mampu mengaplikasikan penggunaan metode, peralatan, dan software pada 2 (dua) kegiatan saja diantara kegiatan : (a), (b), (c).', 'Mampu mengaplikasikan penggunaan metode, peralatan, dan software pada 1 (satu) kegiatan saja diantara kegiatan : (a), (b), (c).', 'Belum mampu mengaplikasikan penggunaan metode, peralatan, dan software dalam kegiatan: (a), (b), (c).'], 3.14)
  ) as v(no, pi, clo, uraian, rubrik, bobot)
  where k.periode_id = v_per and k.kode = 'shift1';
  insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot)
  select k.id, v.* from sipintas.kk_komponen k, (values
    (1, 'f1', 'CLO-9: Mahasiswa mampu bekerjasama dan melaksanakan kegiatan sesuai pencapaian target dan sesuai jadwal kegiatan. (1.a. Kedisiplinan/presensi dan 1.c. Kerjasama dan pencapaian target)', 'Disiplin dalam mengikuti setiap tahapan kegiatan, mengumpulkan laporan harian dan progress kinerja', array['Menghadiri 100% tahapan kegiatan dan melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan sesuai jadwal kegiatan.', 'Menghadiri >95% tahapan kegiatan dan melaksanakan pekerjaan secara lengkap sesuai pencapaian target, namun tidak sesuai jadwal kegiatan.', 'Menghadiri >90% tahapan kegiatan serta tidak mampu melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan tidak sesuai jadwal kegiatan.', 'Menghadiri <90% tahapan kegiatan serta tidak mampu melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan tidak sesuai jadwal kegiatan.'], 0.55),
    (2, 'g1', 'CLO-10: Mahasiswa mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan', 'Kemampuan mendemonstrasikan pemahaman baik secara lisan maupun tulis', array['Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secara verbal dan tulisan berdasarkan data yang diperoleh secara lengkap sesuai jadwal kegiatan.', 'Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secara verbal atau tulisan berdasarkan data yang belum lengkap.', 'Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secaara verbal maupun tulisan namun tidak berdasarkan data.', 'Belum mampu menyajikan atau mempresentasikan progress harian baik secara verbal maupun tulisan.'], 0.55),
    (3, 'g2', 'CLO-11: Mahasiswa mampu memberikan data hasil kemah kerja untuk memberikan informasi mengenai perkembangan progress', 'Kemampuan menyampaikan informasi berdasarkan data', array['Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya setiap harinya', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya, namun tidak setiap hari', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada beberapa tahapan kegiatan, namun tidak lengkap', 'Tidak mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya'], 0.55),
    (4, 'c3', 'CLO-3: Mampu melaksanakan pengukuran dan pemetaan sesuai KAK, kondisi, dan permasalahan yang ada di lapangan', 'Kemampuan pelaksanaan pengukuran', array['Mampu melaksanakan semua pengukuran detil planimetris dan detil tinggi sesuai KAK dan TOR kemah kerja', 'Mampu melaksanakan semua pengukuran (detil planimetris dan detil tinggi), namun salah satu tidak sesuai KAK dan TOR', 'Mampu melaksanakan semua pengukuran detil planimetris dan detil tinggi, namun keduanya tidak sesuai KAK dan TOR kemah kerja', 'Belum mampu melaksanakan semua pengukuran detil planimetris dan detil tinggi'], 3.675),
    (5, 'c4', 'CLO-4: Mahasiswa mampu menentukan solusi alternatif dalam kegiatan desain dan pengukuran Detail planimetris dan Detail tinggi', 'Kemampuan menentukan solusi dan penyelesaian permasalahan dalam setiap tahapan kegiatan', array['Mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam kegiatan: (a) desain pengukuran detil planimetris, (b) desain pengukuran detil tinggi, (c) pengukuran detil planimetris, (d) pengukuran detil tinggi.', 'Mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam 3 (tiga) kegiatan saja di antara kegiatan (a), (b), (c), (d).', 'Hanya mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam 2 (dua) kegiatan saja di antara kegiatan (a), (b), (c), (d).', 'Belum mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam kegiatan.'], 3.675),
    (6, 'd1', 'CLO-6: Mahasiswa mampu menyusun pembagian tugas untuk memastikan pekerjaan dapat diselesaikan tepat waktu.', 'Kemampuan menyusun pembagian tugas tim', array['Mampu menyusun: job deksripsi pembagian tugas yang memastikan semua anggota dapat melakukan setiap tahapan pekerjaan (desain, pengukuran, perhitungan, pengambaran dan evaluasi)', 'Mampu menyusun: job deksripsi pembagian tugas belum merata untuk setiap tahapan pekerjaan (desain, pengukuran, perhitungan, pengambaran dan evaluasi)', 'Mampu menyusun hanya job deksripsi', 'Belum mampu menyusun job deskripsi dan pembagian tugas yang merata'], 0.55),
    (7, 'd2', 'CLO-7: Mahasiswa mampu mengintegrasikan hasil diskusi kelompok untuk pengambilan keputusan terkait pekerjaan kemah kerja', 'Kemampuan pengambilan keputusan hasil diskusi', array['Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja mengimplementasikan hasil keputusan', 'Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja', 'Mampu hanya mengintegrasikan hasil diskusi', 'Tidak mampu mengintegrasikan dan mengambil keputusan terkait pekerjaan'], 0.55),
    (8, 'd3', 'CLO-8: Mahasiswa mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan terkait tugas masing-masing anggota kelompok', 'Kemampuan berkomunikasi dan berinteraksi', array['Mampu: berkomunikasi antar anggota saling memberikan saran dan masukan menyepakati hasil keputusan bersama', 'Mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan', 'Mampu hanya berkomunikasi antar anggota', 'Tidak mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan.'], 0.55),
    (9, 'k1', 'CLO-12: Mahasiswa mampu menetapkan metode dan peralatan/software dalam kegiatan pengukuran, pengolahan, dan penyajian sesuai kondisi di lapangan berdasarkan KAK yang telah ditetapkan.', 'Kemampuan memilih dan menetapkan metode dan peralatan/ software sesuai kondisi dan KAK', array['Mampu menetapkan 3 (tiga) kriteria berikut: Metode pengukuran detil planimetris dan detil tinggi peralatan pengukuran detil planimetris dan detil tinggi Pengolahan, dan penyajian hasil ukuran detil planimetris dan detil tinggi sesuai kondisi di lapangan dan KAK yang telah ditetapkan.', 'Hanya mampu menetapkan 2 (dua) kriteria diantara: (a), (b), (c).', 'Hanya mampu menetapkan 1 (satu) kriteria diantara: (a), (b), (c)', 'Belum mampu menetapkan diantara kriteria: (a), (b), (c)'], 3.675),
    (10, 'k3', 'CLO-13: Mahasiswa mampu mengaplikasikan metode dan peralatan/software dalam kegiatan pengukuran, pengolahan, dan penyajian sesuai kondisi di lapangan berdasarkan KAK yang telah ditetapkan.', 'Kemampuan mengaplikasikan metode dan peralatan/ software sesuai kondisi dan KAK', array['Mampu mengaplikasikan 3 (tiga) kriteria berikut: Metode pengukuran detil planimetris dan detil tinggi peralatan pengukuran detil planimetris dan detil tinggi Pengolahan, dan penyajian hasil ukuran detil planimetris dan detil tinggi sesuai kondisi di lapangan dan KAK yang telah ditetapkan.', 'Mampu mengaplikasikan penggunaan metode, peralatan, dan software pada 2 (dua) kegiatan saja diantara kegiatan : (a), (b), (c).', 'Mampu mengaplikasikan penggunaan metode, peralatan, dan software pada 1 (satu) kegiatan saja diantara kegiatan : (a), (b), (c).', 'Belum mampu mengaplikasikan penggunaan metode, peralatan, dan software dalam kegiatan: (a), (b), (c).'], 3.675)
  ) as v(no, pi, clo, uraian, rubrik, bobot)
  where k.periode_id = v_per and k.kode = 'shift2';
  insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot)
  select k.id, v.* from sipintas.kk_komponen k, (values
    (1, 'f1', 'CLO-9: Mahasiswa mampu bekerjasama dan melaksanakan kegiatan sesuai pencapaian target dan sesuai jadwal kegiatan. (1.a. Kedisiplinan/presensi dan 1.c. Kerjasama dan pencapaian target)', 'Disiplin dalam mengikuti setiap tahapan kegiatan, mengumpulkan laporan harian dan progress kinerja', array['Menghadiri 100% tahapan kegiatan dan melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan sesuai jadwal kegiatan.', 'Menghadiri >95% tahapan kegiatan dan melaksanakan pekerjaan secara lengkap sesuai pencapaian target, namun tidak sesuai jadwal kegiatan.', 'Menghadiri >90% tahapan kegiatan serta tidak mampu melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan tidak sesuai jadwal kegiatan.', 'Menghadiri <90% tahapan kegiatan serta tidak mampu melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan tidak sesuai jadwal kegiatan.'], 0.55),
    (2, 'g1', 'CLO-10: Mahasiswa mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan', 'Kemampuan mendemonstrasikan pemahaman baik secara lisan maupun tulis', array['Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secara verbal dan tulisan berdasarkan data yang diperoleh secara lengkap sesuai jadwal kegiatan.', 'Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secara verbal atau tulisan berdasarkan data yang belum lengkap.', 'Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secaara verbal maupun tulisan namun tidak berdasarkan data.', 'Belum mampu menyajikan atau mempresentasikan progress harian baik secara verbal maupun tulisan.'], 0.55),
    (3, 'g2', 'CLO-11: Mahasiswa mampu memberikan data hasil kemah kerja untuk memberikan informasi mengenai perkembangan progress', 'Kemampuan menyampaikan informasi berdasarkan data', array['Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya setiap harinya', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya, namun tidak setiap hari', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada beberapa tahapan kegiatan, namun tidak lengkap', 'Tidak mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya'], 0.55),
    (4, 'd1', 'CLO-6: Mahasiswa mampu menyusun pembagian tugas untuk memastikan pekerjaan dapat diselesaikan tepat waktu.', 'Kemampuan menyusun pembagian tugas tim', array['Mampu menyusun: job deksripsi pembagian tugas yang memastikan semua anggota dapat melakukan setiap tahapan pekerjaan (desain, pengukuran, perhitungan, pengambaran dan evaluasi)', 'Mampu menyusun: job deksripsi pembagian tugas belum merata untuk setiap tahapan pekerjaan (desain, pengukuran, perhitungan, pengambaran dan evaluasi)', 'Mampu menyusun hanya job deksripsi', 'Belum mampu menyusun job deskripsi dan pembagian tugas yang merata'], 0.55),
    (5, 'd2', 'CLO-7: Mahasiswa mampu mengintegrasikan hasil diskusi kelompok untuk pengambilan keputusan terkait pekerjaan kemah kerja', 'Kemampuan pengambilan keputusan hasil diskusi', array['Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja mengimplementasikan hasil keputusan', 'Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja', 'Mampu hanya mengintegrasikan hasil diskusi', 'Tidak mampu mengintegrasikan dan mengambil keputusan terkait pekerjaan'], 0.55),
    (6, 'd3', 'CLO-8: Mahasiswa mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan terkait tugas masing-masing anggota kelompok', 'Kemampuan berkomunikasi dan berinteraksi', array['Mampu: berkomunikasi antar anggota saling memberikan saran dan masukan menyepakati hasil keputusan bersama', 'Mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan', 'Mampu hanya berkomunikasi antar anggota', 'Tidak mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan.'], 0.55),
    (7, 'c5', 'CLO-5: Mahasiswa mampu menghasilkan dan mengevaluasi/ menguji hasil pekerjaan Kemah Kerja meliputi peta planimetris dan ketinggian.', 'Kemampuan dalam mengevaluasi hasil peta planimetris', array['Kesesuaian sample planimetris >= 90%', 'Kesesuaian sample planimetris 80% - <90%', 'Kesesuaian sample planimetris 70% - <80%', 'Kesesuaian sample planimetris <70%'], 2.35),
    (8, 'c5', 'CLO-5: Mahasiswa mampu menghasilkan dan mengevaluasi/ menguji hasil pekerjaan Kemah Kerja meliputi peta planimetris dan ketinggian.', 'Kemampuan dalam mengevaluasi hasil peta ketinggian', array['Kesesuaian sample ketinggian >= 90%', 'Kesesuaian sample ketinggian 80% - <90%', 'Kesesuaian sample ketinggian 70% - <80%', 'Kesesuaian sample ketinggian <70%'], 2.35),
    (9, 'k3', 'CLO-13: Mahasiswa mampu menggambar peta topografi', 'Kemampuan menggambar planimetris', array['Memenuhi kelengkapan dan kesesuaian detil planimetris: atribut, bentuk, posisi, dan orientasi objek lengkap dan sesuai', 'Memenuhi 3 komponen kelengkapan dan kesesuaian detil planimetris, yaitu atribut, bentuk, posisi, atau orientasi objek', 'Memenuhi 2 komponen kelengkapan dan kesesuaian detil planimetris, yaitu atribut, bentuk, posisi, atau orientasi objek', 'Memenuhi hanya 1 komponen kelengkapan dan kesesuaian detil planimetris, yaitu atribut, bentuk, posisi, atau orientasi objek'], 4),
    (10, 'k3', 'CLO-13: Mahasiswa mampu menggambar peta topografi', 'Kemampuan menggambar kontur', array['Kesesuaian garis kontur >= 90%', 'Kesesuaian garis kontur 80% - <90%', 'Kesesuaian garis kontur 70% - <80%', 'Kesesuaian garis kontur <70%'], 3),
    (11, 'k3', 'CLO-13: Mahasiswa mampu menggambar peta topografi', 'Kemampuan membuat layout peta', array['Memenuhi 4 kriteria sebagai berikut: rapih, proporsional, kebersihan, dan informasif.', 'Memenuhi 3 kriteria di antara parameter sebagai berikut: rapih, proporsional, kebersihan, dan informasif.', 'Memenuhi 2 kriteria di antara parameter sebagai berikut: rapih, proporsional, kebersihan, dan informasif.', 'Memenuhi 1 kriteria di antara parameter sebagai berikut: rapih, proporsional, kebersihan, dan informasif.'], 3)
  ) as v(no, pi, clo, uraian, rubrik, bobot)
  where k.periode_id = v_per and k.kode = 'shift3';
  insert into sipintas.kk_butir (komponen_id, no, pi, clo, uraian, rubrik, bobot)
  select k.id, v.* from sipintas.kk_komponen k, (values
    (1, 'f1', 'CLO-9: Mahasiswa mampu melaksanakan kegiatan sesuai pencapaian target dan sesuai jadwal kegiatan', 'Disiplin dalam mengikuti setiap tahapan kegiatan studio, yaitu pembimbingan, pembuatan peta digital, laporan akhir, dan responsi.', array['Menghadiri 100% tahapan kegiatan dan melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan sesuai jadwal kegiatan.', 'Menghadiri >95% tahapan kegiatan dan melaksanakan pekerjaan secara lengkap sesuai pencapaian target, namun tidak sesuai jadwal kegiatan.', 'Menghadiri >90% tahapan kegiatan serta tidak mampu melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan tidak sesuai jadwal kegiatan.', 'Menghadiri <90% tahapan kegiatan serta tidak mampu melaksanakan pekerjaan secara lengkap sesuai pencapaian target dan tidak sesuai jadwal kegiatan.'], 1.66),
    (2, 'g1', 'CLO-10: Mahasiswa mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan', 'Kemampuan mendemonstrasikan pemahaman baik secara lisan maupun tulis melalui aktifitas pembimbingan, pembuatan peta digital, laporan akhir, dan responsi.', array['Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secara verbal dan tulisan berdasarkan data yang diperoleh secara lengkap sesuai jadwal kegiatan.', 'Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secara verbal atau tulisan berdasarkan data yang belum lengkap.', 'Mampu menyajikan atau mempresentasikan perkembangan progres pekerjaan secaara verbal maupun tulisan namun tidak berdasarkan data.', 'Belum mampu menyajikan atau mempresentasikan progress harian baik secara verbal maupun tulisan.'], 1.67),
    (3, 'g2', 'CLO-11: Mahasiswa mampu memberikan data hasil kemah kerja untuk memberikan informasi mengenai perkembangan progress', 'Kemampuan menyampaikan informasi berdasarkan data kegiatan pembuatan peta digital dan laporan akhir', array['Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya (pembuatan peta digital dan laporan akhir)', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya, namun tidak setiap hari', 'Mampu menyajikan data hasil progress pekerjaan kemah kerja pada beberapa tahapan kegiatan, namun tidak lengkap', 'Tidak mampu menyajikan data hasil progress pekerjaan kemah kerja pada tiap tahapannya'], 1.67),
    (4, 'd1', 'CLO-6: Mahasiswa mampu menyusun pembagian tugas untuk memastikan pekerjaan dapat diselesaikan tepat waktu.', 'Kemampuan menyusun pembagian tugas tim', array['Mampu menyusun: job deksripsi pembagian tugas yang memastikan semua anggota dapat melakukan setiap tahapan pekerjaan (pembuatan peta digital dan laporan akhir)', 'Mampu menyusun: job deksripsi pembagian tugas belum merata untuk setiap tahapan pekerjaan (pembuatan peta digital dan laporan akhir))', 'Mampu menyusun hanya job deksripsi', 'Belum mampu menyusun job deskripsi dan pembagian tugas yang merata'], 1.66),
    (5, 'd2', 'CLO-7: Mahasiswa mampu mengintegrasikan hasil diskusi kelompok untuk pengambilan keputusan terkait pekerjaan kemah kerja', 'Kemampuan pengambilan keputusan hasil diskusi (pelaporan, penggambaran peta, dan responsi)', array['Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja mengimplementasikan hasil keputusan', 'Mampu: mengintegrasikan hasil diskusi mengambil keputusan terkait pekerjaan kemah kerja', 'Mampu hanya mengintegrasikan hasil diskusi', 'Tidak mampu mengintegrasikan dan mengambil keputusan terkait pekerjaan'], 1.66),
    (6, 'd3', 'CLO-8: Mahasiswa mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan terkait tugas masing-masing anggota kelompok', 'Kemampuan berkomunikasi dan berinteraksi', array['Mampu: berkomunikasi antar anggota saling memberikan saran dan masukan menyepakati hasil keputusan bersama', 'Mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan', 'Mampu hanya berkomunikasi antar anggota', 'Tidak mampu berkomunikasi antar anggota dan saling memberikan saran dan masukan.'], 1.67),
    (7, 'c1', 'CLO-2: Mahasiswa mampu mengidentifikasi kondisi dan permasalahan lapangan berdasarkan hasil survei pendahuluan, dan menyajikannya dalam bentuk sketsa.', 'Kemampuan mengidentifikasi kondisi dan kendala/ permasalahan pada kegiatan survei pendahuluan melalui aktifitas pembimbingan, pembuatan peta digital, laporan akhir, dan responsi.', array['Mampu menjelaskan secara lengkap 3 (tiga) komponen hasil survei pendahuluan, meliputi : kondisi topografi, distribusi detil planimetris, dan kendala yang dihadapi di lapangan', 'Mampu menjelaskan hanya 2 (dua) komponen hasil survei pendahuluan.', 'Mampu menjelaskan hanya 1 (satu) komponen hasil survei pendahuluan.', 'Belum mampu menjelaskan semua komponen hasil survei pendahuluan.'], 1.67),
    (8, 'c3', 'CLO-3: Mampu melaksanakan pengukuran dan pemetaan sesuai KAK, kondisi, dan permasalahan yang ada di lapangan', 'Kemampuan pelaksanaan pemetaan hasil pengukuran lapangan sesuai KAK dan TOR kemah kerja', array['Mampu melaksanakan semua pengukuran KKH, KKV, pengukuran detil planimetris, dan detil tinggi sesuai KAK dan TOR kemah kerja', 'Mampu melaksanakan semua pengukuran (KKH, KKV, pengukuran detil planimetris, dan detil tinggi), namun salah satu tidak sesuai KAK dan TOR', 'Mampu melaksanakan semua pengukuran (KKH, KKV, pengukuran detil planimetris, dan detil tinggi) namun dua diantaranya tidak sesuai KAK dan TOR kemah kerja', 'Mampu melaksanakan semua pengukuran (KKH, KKV, pengukuran detil planimetris, dan detil tinggi) namun tiga diantaranya tidak sesuai KAK dan TOR kemah kerja'], 1.67),
    (9, 'c4', 'CLO-4: Mahasiswa mampu menentukan solusi alternatif dalam kegiatan desain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi', 'Kemampuan menentukan solusi dan penyelesaian permasalahan dalam setiap tahapan kegiatan (kegiatan desain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi)', array['Mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam kegiatan: (a) desain pengukuran KKH, (b) desain pengukuran KKV, (c) pengukuran KKH, (d) pengukuran KKV, (e) desain pengukuran detil planimetris, (f) desain pengukuran detil tinggi, (g) pengukuran detil planimetris, dan (h) pengukuran detil tinggi, (i) pelaporan, (j) penggambaran, (k) evaluasi, (l) responsi.', 'Mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam 8 (delapan) kegiatan saja di antara kegiatan (a), (b), (c), (d), (e), (f), (g), (h), (i), (j), (k), (l).', 'Hanya mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam 4 (empat) kegiatan saja di antara kegiatan (a), (b), (c), (d), (e), (f), (g), (h), (i), (j), (k), (l).', 'Belum mampu menentukan solusi alternatif dan penyelesaian permasalahan dalam kegiatan.'], 1.67),
    (10, 'c5', 'CLO-5: Mahasiswa mampu menghasilkan dan mengevaluasi/ menguji hasil pekerjaan Kemah Kerja meliputi kegiatan desain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi', 'Kemampuan dalam mengevaluasi hasil kegiatan desain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi', array['Kesesuaian desain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi >=90%', 'Kesesuaian desain, pengukurandesain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi 80%- <90%', 'Kesesuaian desain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi 70%- <80%', 'Kesesuaian desain, pengukuran KKH, KKV, pengukuran detail planimetris, dan detail tinggi, pelaporan, penggambaran, dan responsi <70%'], 5),
    (11, 'k1', 'CLO-12: Mahasiswa mampu menetapkan metode dan peralatan/software dalam kegiatan pengukuran, pengolahan, dan penyajian sesuai kondisi di lapangan berdasarkan KAK yang telah ditetapkan.', 'Kemampuan memilih dan menetapkan metode dan peralatan/ software sesuai kondisi dan KAK serta akan dipresentasikan pada laporan final dan responsi', array['Mampu menetapkan 3 (tiga) kriteria berikut: Metode pengolahan dan penggambaran peta peralatan yang dibutuhkan untuk pengolahan dan penggambaran peta Pengolahan, dan penyajian hasil ukuran KKH, KKV, detil planimetris, detil tinggi sesuai kondisi di lapangan dan KAK yang telah ditetapkan serta dituangkan pada laporan final dan responsi.', 'Hanya mampu menetapkan 2 (dua) kriteria diantara: (a), (b), (c)', 'Hanya mampu menetapkan 1 (satu) kriteria diantara: (a), (b), (c)', 'Belum mampu menetapkan diantara kriteria: (a), (b), (c)'], 5),
    (12, 'k3', 'CLO-13: Mahasiswa mampu mengaplikasikan metode dan peralatan/software dalam kegiatan pengukuran, pengolahan, dan penyajian sesuai kondisi di lapangan berdasarkan KAK yang telah ditetapkan.', 'Kemampuan mengaplikasikan metode dan peralatan/ software sesuai kondisi dan KAK', array['Mampu mengaplikasikan 3 (tiga) kriteria berikut : Metode yang diaplikasikan pada kegiatan pembimbingan, pembuatan peta digital, laporan akhir, dan responsi sesuai KAK. peralatan yang dibutuhkan untuk pada aktifitas pembimbingan, pembuatan peta digital, laporan akhir, dan responsi sesuai KAK Perangkat lunak pengolahan, dan penyajian hasil ukuran KKH, KKV, detil planimetris, detil tinggi sesuai kondisi di lapangan dan KAK yang telah ditetapkan serta dituangkan pada laporan final dan responsi sesuai KAK', 'Mampu mengaplikasikan penggunaan metode, peralatan, dan software pada 2 (dua) kegiatan saja diantara kegiatan : (a), (b), (c).', 'Mampu mengaplikasikan penggunaan metode, peralatan, dan software pada 1 (satu) kegiatan saja diantara kegiatan : (a), (b), (c).', 'Belum mampu mengaplikasikan penggunaan metode, peralatan, dan software dalam kegiatan: (a), (b), (c).'], 5)
  ) as v(no, pi, clo, uraian, rubrik, bobot)
  where k.periode_id = v_per and k.kode = 'studio';
end $$;

-- Pemeriksaan: total bobot komponen per periode harus 100
select p.kode, sum(k.bobot) as total_bobot from sipintas.kk_periode p join sipintas.kk_komponen k on k.periode_id = p.id group by 1;

-- ---------------------------------------------------------------------
-- 9. Akses awal: admin KK = sigitm@ (daftar admin di JS lama kkshift*.js)
--    Catatan: core.akses = 1 baris per orang per aplikasi; bila orang ini
--    sudah punya baris SIPINTAS lain, cakupan 'kk' ditambahkan.
-- ---------------------------------------------------------------------
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, cakupan, catatan)
select o.id, 'sipintas', 'admin', 'tendik entry data Kemah Kerja', '{kk}', 'Dari daftar admin JS lama (kkshift*.js)'
from core.orang o where o.email = 'sigitm@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do update
  set cakupan = case when core.akses.level = 'admin' and core.akses.cakupan is not null and not ('kk' = any (core.akses.cakupan))
                     then core.akses.cakupan || '{kk}'::text[] else core.akses.cakupan end;
