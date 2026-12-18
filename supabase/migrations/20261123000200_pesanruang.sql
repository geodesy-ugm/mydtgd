-- =====================================================================
-- MyDTGD v2.0 — PESAN RUANG (23 Nov 2026)
-- Agenda & pemesanan ruang Departemen Teknik Geodesi FT UGM
--
-- Pengganti project Supabase pribadi (cpgnrpdyudoqktjuvfma, tabel public.pesanan_ruang) + login sendiri Pesan Ruang
-- (GAS login, OAuth client 990268732296-…) + "GAS CC Email" & "GAS Dosen CC" (web app ANYONE_ANONYMOUS tanpa token:
-- siapa pun yang tahu URL bisa mengirim email ber-HTML atas nama geodesi@ugm.ac.id ke alamat mana pun).
-- Masalah lama yang ditutup di sini:
--   * Tabel lama ditulis langsung dari browser dengan publishable key (insert/update/delete .eq('order_id')): aturan
--     pemilik/admin, H-3, kapasitas dan bentrok hanya dicek di JavaScript, jadi bisa dilewati. Kini semua tulis lewat RPC
--     yang memeriksa hak & aturan di database; bentrok juga dijaga constraint (exclusion) sehingga dua pemesanan
--     bersamaan tidak bisa sama-sama lolos.
--   * Acara/PIC ditampilkan dengan innerHTML tanpa escape (XSS di layar TV). UI v2 meng-escape semua teks.
--
-- Isi schema `pesanruang`:
--   * ruang       : daftar ruang (dulu di-hardcode di script.js): kapasitas (null = area fleksibel), kelompok filter,
--                   urutan kolom, cek_bentrok (false untuk "Lainnya" = lobby/parkir/area luar yang berbeda-beda).
--   * pengaturan  : jam operasional, aturan durasi panjang (≥ 5 jam → minimal H-3 bagi non-admin), batas CC, kontak admin,
--                   pengirim email, URL web app GAS.
--   * seri        : pengelompokan pemesanan berulang (hari tertentu) / periodik (setiap hari) dalam satu rentang.
--   * pesanan     : satu baris per pemakaian ruang per tanggal. Pemilik = orang yang memesan (atau yang dipilih admin).
--   * notifikasi  : antrean email konfirmasi/perubahan/pembatalan (+ CC) yang dikirim GAS di akun official.
--
-- Hak akses (keputusan Calvin 23 Nov 2026):
--   * Tanpa login: siapa pun dapat MELIHAT agenda (untuk layar TV kantor pengajaran) lewat RPC agenda/referensi
--     — tanpa email pemesan & daftar CC.
--   * Dosen & tendik (akses dasar core.aplikasi 'pesanruang'): memesan, mengubah & menghapus pesanan SENDIRI.
--   * Admin = dwi.sapto@ugm.ac.id; superadmin = calvin.wijaya@mail.ugm.ac.id: tambah/ubah/hapus agenda siapa pun,
--     pesan atas nama orang lain, kelola ruang & pengaturan, pantau notifikasi.
--   * Aturan dari kode lama yang dipertahankan: tidak boleh bentrok (ruang + tanggal + jam tumpang-tindih) untuk siapa pun;
--     non-admin: durasi ≥ 5 jam hanya bisa dipesan paling lambat H-3, jumlah peserta ≤ kapasitas ruang; CC maks 3 orang
--     + email manual, atau seluruh dosen, atau dosen satu lab. Tambahan: non-admin tidak bisa memesan/mengubah tanggal
--     yang sudah lewat.
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `pesanruang` (dan `gerbang` bila belum).
-- Jalankan SETELAH 20261123000100_sigma.sql. Aman dijalankan ulang (fungsi diganti, data tidak dihapus).
-- =====================================================================

create schema if not exists pesanruang;
create schema if not exists gerbang;
create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;

-- ---------------------------------------------------------------- ruang
create table if not exists pesanruang.ruang (
  kode         text primary key check (btrim(kode) <> '' and length(kode) <= 40),
  nama         text not null check (btrim(nama) <> '' and length(nama) <= 80),
  kapasitas    int check (kapasitas is null or kapasitas between 1 and 5000),
  kelompok     text not null default 'lainnya' check (kelompok in ('sidang','kuliah','lab','lainnya')),
  urutan       smallint not null default 50,
  cek_bentrok  boolean not null default true,
  aktif        boolean not null default true,
  keterangan   text check (keterangan is null or length(keterangan) <= 300),
  updated_at   timestamptz not null default now()
);
comment on table pesanruang.ruang is 'Ruang yang bisa dipesan. kapasitas null = area fleksibel; cek_bentrok false = boleh dipakai bersamaan (mis. "Lainnya").';

insert into pesanruang.ruang (kode, nama, kapasitas, kelompok, urutan, cek_bentrok, keterangan) values
  ('RS.1',        'RS.1',        44,  'sidang', 1,  true, null),
  ('RS.2',        'RS.2',        26,  'sidang', 2,  true, null),
  ('RS.3',        'RS.3',        12,  'sidang', 3,  true, null),
  ('RS. Lab SK',  'RS. Lab SK',  8,   'sidang', 4,  true, null),
  ('Lab. Hidro',  'Lab. Hidro',  8,   'lab',    5,  true, null),
  ('Lab GGGF',    'Lab GGGF',    16,  'lab',    6,  true, null),
  ('Lab CAGE',    'Lab CAGE',    16,  'lab',    7,  true, null),
  ('Lab Foto',    'Lab Foto',    60,  'lab',    8,  true, null),
  ('Lab Geokom',  'Lab Geokom',  75,  'lab',    9,  true, null),
  ('1.1',         '1.1',         80,  'kuliah', 10, true, null),
  ('III.1',       'III.1',       117, 'kuliah', 11, true, null),
  ('III.2',       'III.2',       80,  'kuliah', 12, true, null),
  ('III.3',       'III.3',       45,  'kuliah', 13, true, null),
  ('III.4',       'III.4',       20,  'kuliah', 14, true, null),
  ('III.5',       'III.5',       80,  'kuliah', 15, true, null),
  ('III.6',       'III.6',       190, 'kuliah', 16, true, null),
  ('III.7',       'III.7',       12,  'kuliah', 17, true, null),
  ('R. Pengurus', 'R. Pengurus', 8,   'sidang', 18, true, null),
  ('R. Bersama',  'R. Bersama',  12,  'sidang', 19, true, null),
  ('Lainnya',     'Lainnya',     null,'lainnya',99, false, 'Lobby, area parkir, dan area luar lain — tulis lokasinya di nama acara')
on conflict (kode) do nothing;

-- ---------------------------------------------------------------- pengaturan (satu baris)
create table if not exists pesanruang.pengaturan (
  id                       boolean primary key default true check (id),
  jam_buka                 time not null default '07:00',
  jam_tutup                time not null default '20:00',
  langkah_menit            smallint not null default 5 check (langkah_menit in (1,5,10,15,30)),
  durasi_panjang_jam       numeric(4,1) not null default 5 check (durasi_panjang_jam between 1 and 24),
  min_hari_durasi_panjang  smallint not null default 3 check (min_hari_durasi_panjang between 0 and 60),
  maks_cc_individu         smallint not null default 3 check (maks_cc_individu between 0 and 20),
  maks_hari_seri           smallint not null default 366 check (maks_hari_seri between 1 and 731),
  kontak_admin             text not null default 'Admin Pesan Ruang (Pak Dwi Sapto)',
  nama_pengirim            text not null default 'Pesan Ruang DTGD',
  balas_ke                 text check (balas_ke is null or balas_ke ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  url_publik               text not null default 'https://sms.ft.ugm.ac.id/dtgd/pesanruang/',
  gas_url                  text check (gas_url is null or gas_url ~ '^https://script\.google\.com/'),
  diubah_oleh              text,
  updated_at               timestamptz not null default now(),
  check (jam_tutup > jam_buka)
);
insert into pesanruang.pengaturan (id) values (true) on conflict (id) do nothing;

-- ---------------------------------------------------------------- seri & pesanan
create table if not exists pesanruang.seri (
  id             uuid primary key default gen_random_uuid(),
  mode           text not null check (mode in ('berulang','periodik')),
  tanggal_awal   date not null,
  tanggal_akhir  date not null check (tanggal_akhir >= tanggal_awal),
  hari_ulang     smallint[] not null default '{}',
  kode_lama      text unique,
  dibuat_oleh    uuid references core.orang(id) on delete set null,
  created_at     timestamptz not null default now()
);

create table if not exists pesanruang.pesanan (
  id             bigint generated always as identity primary key,
  kode_lama      text unique,                              -- order_id sistem lama (DTGD-…)
  seri_id        uuid references pesanruang.seri(id) on delete set null,
  tipe           text not null default 'harian' check (tipe in ('harian','berulang','periodik')),
  tanggal        date not null,
  mulai          time not null,
  selesai        time not null,
  ruang_kode     text not null references pesanruang.ruang(kode) on update cascade,
  acara          text not null check (btrim(acara) <> '' and length(acara) <= 500),
  pic            text not null check (btrim(pic) <> '' and length(pic) <= 150),
  peserta        int check (peserta is null or peserta between 0 and 100000),
  pemilik_id     uuid references core.orang(id) on delete set null,
  email_pemilik  text check (email_pemilik is null or email_pemilik = lower(btrim(email_pemilik))),
  cc             text[] not null default '{}',
  cc_label       text,
  cek_bentrok    boolean not null default true,            -- disalin dari ruang (trigger)
  bentrok_lama   boolean not null default false,           -- data impor yang sudah bentrok di sistem lama
  sumber         text not null default 'v2' check (sumber in ('v2','impor')),
  dibuat_oleh    uuid references core.orang(id) on delete set null,
  diubah_oleh    uuid references core.orang(id) on delete set null,
  versi          int not null default 1,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  rentang        tsrange generated always as (tsrange(tanggal + mulai, tanggal + selesai, '[)')) stored,
  check (selesai > mulai)
);
create index if not exists pesanan_tanggal_idx on pesanruang.pesanan (tanggal);
create index if not exists pesanan_pemilik_idx on pesanruang.pesanan (pemilik_id);
create index if not exists pesanan_seri_idx on pesanruang.pesanan (seri_id);

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'pesanan_tanpa_bentrok') then
    alter table pesanruang.pesanan add constraint pesanan_tanpa_bentrok
      exclude using gist (ruang_kode with =, rentang with &&) where (cek_bentrok and not bentrok_lama);
  end if;
end $$;
comment on constraint pesanan_tanpa_bentrok on pesanruang.pesanan is
  'Penjaga terakhir: dua pemesanan di ruang yang sama tidak boleh tumpang-tindih jamnya (kecuali ruang cek_bentrok=false).';

-- ---------------------------------------------------------------- notifikasi (antrean email)
create table if not exists pesanruang.notifikasi (
  id           bigint generated always as identity primary key,
  jenis        text not null check (jenis in ('baru','ubah','batal')),
  pesanan_id   bigint,                     -- tanpa FK: baris bisa sudah dihapus (pembatalan)
  seri_id      uuid,
  kepada       text not null,
  cc           text[] not null default '{}',
  data         jsonb not null default '{}',
  status       text not null default 'antre' check (status in ('antre','proses','terkirim','gagal','dibatalkan')),
  percobaan    smallint not null default 0,
  galat        text,
  diklaim_at   timestamptz,
  dikirim_at   timestamptz,
  dibuat_oleh  uuid references core.orang(id) on delete set null,
  created_at   timestamptz not null default now()
);
create index if not exists notifikasi_status_idx on pesanruang.notifikasi (status, id);

create table if not exists private.pr_gerbang (
  id                 int primary key check (id = 1),
  token_hash         text,
  token_dibuat_at    timestamptz,
  token_dibuat_oleh  text,
  kontak_at          timestamptz,
  kuota_sisa         int,
  versi_gas          text,
  galat_terakhir     text
);
insert into private.pr_gerbang (id) values (1) on conflict (id) do nothing;
revoke all on private.pr_gerbang from public, anon, authenticated;

-- ---------------------------------------------------------------- trigger
create or replace function private.pr_isi_cek_bentrok()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  select r.cek_bentrok into new.cek_bentrok from pesanruang.ruang r where r.kode = new.ruang_kode;
  new.cek_bentrok := coalesce(new.cek_bentrok, true);
  return new;
end $$;
drop trigger if exists trg_cek_bentrok on pesanruang.pesanan;
create trigger trg_cek_bentrok before insert or update of ruang_kode on pesanruang.pesanan
  for each row execute function private.pr_isi_cek_bentrok();

create or replace function private.pr_ruang_ubah_cek()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.cek_bentrok is distinct from old.cek_bentrok then
    update pesanruang.pesanan set cek_bentrok = new.cek_bentrok where ruang_kode = new.kode;
  end if;
  return new;
end $$;
drop trigger if exists trg_ruang_cek on pesanruang.ruang;
create trigger trg_ruang_cek after update of cek_bentrok on pesanruang.ruang
  for each row execute function private.pr_ruang_ubah_cek();

drop trigger if exists trg_upd on pesanruang.pesanan;
create trigger trg_upd before update on pesanruang.pesanan for each row execute function private.set_updated_at();
drop trigger if exists trg_upd on pesanruang.ruang;
create trigger trg_upd before update on pesanruang.ruang for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on pesanruang.pesanan;
create trigger trg_audit after insert or update or delete on pesanruang.pesanan for each row execute function private.catat_audit();
drop trigger if exists trg_audit on pesanruang.ruang;
create trigger trg_audit after insert or update or delete on pesanruang.ruang for each row execute function private.catat_audit('kode');
drop trigger if exists trg_audit on pesanruang.pengaturan;
create trigger trg_audit after update on pesanruang.pengaturan for each row execute function private.catat_audit();

-- ---------------------------------------------------------------- hak & keamanan dasar
alter table pesanruang.ruang      enable row level security;
alter table pesanruang.pengaturan enable row level security;
alter table pesanruang.seri       enable row level security;
alter table pesanruang.pesanan    enable row level security;
alter table pesanruang.notifikasi enable row level security;
revoke all on schema pesanruang from public, anon;
revoke all on all tables in schema pesanruang from public, anon, authenticated;
revoke all on all functions in schema pesanruang from public, anon, authenticated;
alter default privileges in schema pesanruang revoke execute on functions from public;
alter default privileges in schema pesanruang revoke all on tables from anon, authenticated;
grant usage on schema pesanruang to anon, authenticated;
grant usage on schema gerbang to anon, authenticated, service_role;
-- Tidak ada GRANT tabel: semua baca/tulis lewat RPC di bawah (SECURITY DEFINER, aturan diperiksa di dalamnya).

-- Akses aplikasi: dosen & tendik (sudah ada di seed 20261119000400; dipastikan lagi).
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('pesanruang', 'Pesan Ruang', './pesanruang/', '{dosen,tendik}')
on conflict (id) do update set akses_dasar = excluded.akses_dasar;

-- Admin Pesan Ruang: dwi.sapto@ugm.ac.id (keputusan Calvin 23 Nov 2026).
insert into core.akses (orang_id, aplikasi_id, level, catatan)
select o.id, 'pesanruang', 'admin', 'Admin Pesan Ruang (keputusan 23 Nov 2026)'
from core.orang o where o.email = 'dwi.sapto@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do update set level = 'admin';

-- =====================================================================
-- Fungsi bantu (private)
-- =====================================================================
create or replace function private.pr_level()
returns text language sql stable security definer set search_path = '' as $$
  select private.level_akses('pesanruang')
$$;

create or replace function private.pr_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.pr_level() in ('admin','superadmin'), false)
$$;

create or replace function private.pr_hari_ini()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'Asia/Jakarta')::date
$$;

create or replace function private.pr_milik(p pesanruang.pesanan)
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when private.email_saya() is null then false
    when p.pemilik_id is not null then p.pemilik_id = private.orang_saya()
    else p.email_pemilik = private.email_saya()
  end
$$;

create or replace function private.pr_jam(p text, p_label text)
returns time language plpgsql immutable set search_path = '' as $$
begin
  if p is null or p !~ '^([01][0-9]|2[0-3]):[0-5][0-9](:00)?$' then
    raise exception '% tidak valid (format JJ:MM).', p_label using errcode = '22023';
  end if;
  return p::time;
end $$;

-- Daftar tanggal pemakaian sesuai mode.
create or replace function private.pr_daftar_tanggal(p_mode text, p_tgl date, p_awal date, p_akhir date, p_hari smallint[], p_maks int)
returns date[] language plpgsql stable set search_path = '' as $$
declare v date[];
begin
  if p_mode = 'harian' then
    if p_tgl is null then raise exception 'Tanggal wajib diisi.' using errcode = '22023'; end if;
    return array[p_tgl];
  end if;
  if p_awal is null or p_akhir is null then raise exception 'Tanggal awal dan akhir wajib diisi.' using errcode = '22023'; end if;
  if p_akhir < p_awal then raise exception 'Tanggal akhir harus sama atau setelah tanggal awal.' using errcode = '22023'; end if;
  if p_akhir - p_awal > p_maks then
    raise exception 'Rentang tanggal terlalu panjang (maksimal % hari).', p_maks using errcode = '22023';
  end if;
  if p_mode = 'berulang' and coalesce(cardinality(p_hari), 0) = 0 then
    raise exception 'Pilih minimal satu hari perulangan.' using errcode = '22023';
  end if;
  select array_agg(d::date order by d) into v
  from generate_series(p_awal, p_akhir, interval '1 day') d
  where p_mode = 'periodik' or extract(dow from d)::smallint = any (p_hari);
  if coalesce(cardinality(v), 0) = 0 then
    raise exception 'Tidak ada tanggal yang cocok dengan hari perulangan pada rentang tersebut.' using errcode = '22023';
  end if;
  return v;
end $$;

-- Agenda yang bentrok (untuk pesan yang ramah). p_kecuali = id baris yang sedang diubah.
create or replace function private.pr_cari_bentrok(p_ruang text, p_tanggal date[], p_mulai time, p_selesai time, p_kecuali bigint[] default '{}')
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'tanggal', x.tanggal, 'mulai', to_char(x.mulai, 'HH24:MI'),
           'selesai', to_char(x.selesai, 'HH24:MI'), 'ruang', x.ruang_kode, 'acara', x.acara, 'pic', x.pic) order by x.tanggal, x.mulai), '[]')
  from (
    select p.* from pesanruang.pesanan p
    join pesanruang.ruang r on r.kode = p.ruang_kode and r.cek_bentrok
    where p.ruang_kode = p_ruang and p.tanggal = any (p_tanggal)
      and p.mulai < p_selesai and p.selesai > p_mulai
      and not (p.id = any (coalesce(p_kecuali, '{}')))
    order by p.tanggal, p.mulai limit 30
  ) x
$$;

-- Susun daftar CC dari pilihan formulir. Mengembalikan {cc: [...], label: teks|null}.
create or replace function private.pr_susun_cc(p jsonb, p_kecuali text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  g        pesanruang.pengaturan;
  v_mode   text := coalesce(nullif(p ->> 'cc_mode', ''), 'individu');
  v_cc     text[] := '{}';
  v_label  text;
  v_ind    text[];
  v_manual text[];
  v_e      text;
  v_lab    text;
begin
  select * into g from pesanruang.pengaturan where id;
  if v_mode = 'seluruh' then
    select coalesce(array_agg(o.email order by o.nama), '{}') into v_cc
    from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and o.email is not null;
    v_label := 'Seluruh Dosen DTGD';
  elsif v_mode = 'lab' then
    v_lab := nullif(btrim(p ->> 'cc_lab'), '');
    if v_lab is null or not exists (select 1 from core.dosen d where d.lab = v_lab) then
      raise exception 'Lab untuk CC tidak dikenal.' using errcode = '22023';
    end if;
    select coalesce(array_agg(o.email order by o.nama), '{}') into v_cc
    from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and o.email is not null and d.lab = v_lab;
    v_label := 'Dosen Lab. ' || v_lab;
  elsif v_mode = 'individu' then
    select coalesce(array_agg(distinct lower(btrim(x))) filter (where btrim(x) <> ''), '{}') into v_ind
    from jsonb_array_elements_text(coalesce(p -> 'cc_individu', '[]')) x;
    if cardinality(v_ind) > g.maks_cc_individu then
      raise exception 'CC perorangan maksimal % orang.', g.maks_cc_individu using errcode = '22023';
    end if;
    foreach v_e in array v_ind loop
      if not exists (select 1 from core.orang o where o.email = v_e and o.aktif
                     and (exists (select 1 from core.dosen d where d.orang_id = o.id)
                          or exists (select 1 from core.tendik t where t.orang_id = o.id))) then
        raise exception 'Penerima CC % tidak ada di daftar dosen/tendik.', v_e using errcode = '22023';
      end if;
    end loop;
    v_cc := v_ind;
  else
    raise exception 'Mode CC tidak dikenal.' using errcode = '22023';
  end if;

  -- email manual (dipisah koma/titik koma/spasi), maks 10
  select coalesce(array_agg(distinct lower(btrim(x))) filter (where btrim(x) <> ''), '{}') into v_manual
  from regexp_split_to_table(coalesce(p ->> 'cc_manual', ''), '[,;\s]+') x;
  if cardinality(v_manual) > 10 then raise exception 'Email CC manual maksimal 10 alamat.' using errcode = '22023'; end if;
  foreach v_e in array v_manual loop
    if v_e !~* '^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$' then
      raise exception 'Email CC "%" tidak valid.', v_e using errcode = '22023';
    end if;
  end loop;

  select coalesce(array_agg(e order by first_pos), '{}') into v_cc from (
    select e, min(pos) first_pos from unnest(v_cc || v_manual) with ordinality u(e, pos)
    where e is not null and e <> coalesce(p_kecuali, '') group by e
  ) s;
  if cardinality(v_cc) > 150 then raise exception 'Penerima CC terlalu banyak (maksimal 150).' using errcode = '22023'; end if;
  return jsonb_build_object('cc', to_jsonb(v_cc), 'label', v_label);
end $$;

-- Data ringkas untuk email (dibaca GAS). p_ids = baris yang terlibat (urut tanggal).
create or replace function private.pr_data_email(p_ids bigint[], p_tambahan jsonb default '{}')
returns jsonb language sql stable security definer set search_path = '' as $$
  with x as (select p.* from pesanruang.pesanan p where p.id = any (p_ids)),
  a as (select * from x order by tanggal, mulai limit 1)
  select jsonb_build_object(
    'acara', a.acara, 'ruang', a.ruang_kode, 'ruang_nama', r.nama, 'pic', a.pic, 'peserta', a.peserta,
    'mulai', to_char(a.mulai, 'HH24:MI'), 'selesai', to_char(a.selesai, 'HH24:MI'), 'tipe', a.tipe,
    'tanggal_awal', (select min(tanggal) from x), 'tanggal_akhir', (select max(tanggal) from x),
    'jumlah', (select count(*) from x),
    'hari_ulang', (select to_jsonb(s.hari_ulang) from pesanruang.seri s where s.id = a.seri_id),
    'oleh', (select o.nama from core.orang o where o.id = private.orang_saya())
  ) || coalesce(p_tambahan, '{}')
  from a join pesanruang.ruang r on r.kode = a.ruang_kode
$$;

create or replace function private.pr_antre(p_jenis text, p_ids bigint[], p_kepada text, p_cc text[], p_tambahan jsonb default '{}')
returns void language plpgsql security definer set search_path = '' as $$
declare v_pesanan bigint; v_seri uuid;
begin
  if p_kepada is null or coalesce(cardinality(p_ids), 0) = 0 then return; end if;
  select p.id, p.seri_id into v_pesanan, v_seri from pesanruang.pesanan p where p.id = any (p_ids) order by p.tanggal, p.mulai limit 1;
  insert into pesanruang.notifikasi (jenis, pesanan_id, seri_id, kepada, cc, data, dibuat_oleh)
  values (p_jenis, coalesce(v_pesanan, p_ids[1]), v_seri, p_kepada,
          coalesce((select array_agg(distinct e) from unnest(p_cc) e where e is not null and e <> p_kepada), '{}'),
          private.pr_data_email(p_ids, p_tambahan), private.orang_saya());
end $$;

-- JSON satu baris agenda. p_rinci = sertakan pemilik & CC (hanya untuk pemilik/admin).
create or replace function private.pr_json(p pesanruang.pesanan, p_admin boolean)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id, 'seri_id', p.seri_id, 'tipe', p.tipe, 'tanggal', p.tanggal,
    'mulai', to_char(p.mulai, 'HH24:MI'), 'selesai', to_char(p.selesai, 'HH24:MI'),
    'ruang', p.ruang_kode, 'acara', p.acara, 'pic', p.pic, 'peserta', p.peserta, 'versi', p.versi,
    'saya', private.pr_milik(p), 'ubah', (p_admin or private.pr_milik(p)), 'bentrok_lama', p.bentrok_lama)
$$;

revoke all on function private.pr_level(), private.pr_admin(), private.pr_milik(pesanruang.pesanan),
  private.pr_daftar_tanggal(text, date, date, date, smallint[], int),
  private.pr_cari_bentrok(text, date[], time, time, bigint[]), private.pr_susun_cc(jsonb, text),
  private.pr_data_email(bigint[], jsonb), private.pr_antre(text, bigint[], text, text[], jsonb),
  private.pr_json(pesanruang.pesanan, boolean), private.pr_isi_cek_bentrok(), private.pr_ruang_ubah_cek()
  from public, anon, authenticated;

-- =====================================================================
-- RPC publik (anon & authenticated): referensi & agenda
-- =====================================================================
create or replace function pesanruang.referensi()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'ruang', (select coalesce(jsonb_agg(jsonb_build_object('kode', r.kode, 'nama', r.nama, 'kapasitas', r.kapasitas,
                'kelompok', r.kelompok, 'urutan', r.urutan, 'cek_bentrok', r.cek_bentrok, 'keterangan', r.keterangan)
                order by r.urutan, r.kode), '[]') from pesanruang.ruang r where r.aktif),
    'pengaturan', (select jsonb_build_object('jam_buka', to_char(g.jam_buka, 'HH24:MI'), 'jam_tutup', to_char(g.jam_tutup, 'HH24:MI'),
                'langkah_menit', g.langkah_menit, 'durasi_panjang_jam', g.durasi_panjang_jam,
                'min_hari_durasi_panjang', g.min_hari_durasi_panjang, 'maks_cc_individu', g.maks_cc_individu,
                'maks_hari_seri', g.maks_hari_seri, 'kontak_admin', g.kontak_admin, 'gas_url', g.gas_url)
                from pesanruang.pengaturan g where g.id),
    'lab', (select coalesce(jsonb_agg(distinct d.lab), '[]') from core.dosen d where d.lab is not null and btrim(d.lab) <> ''),
    'hari_ini', private.pr_hari_ini()
  )
$$;

create or replace function pesanruang.agenda(p_dari date, p_sampai date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_admin boolean := private.pr_admin();
begin
  if p_dari is null or p_sampai is null or p_sampai < p_dari then
    raise exception 'Rentang tanggal tidak valid.' using errcode = '22023';
  end if;
  if p_sampai - p_dari > 100 then
    raise exception 'Rentang agenda maksimal 100 hari per permintaan.' using errcode = '22023';
  end if;
  return (select coalesce(jsonb_agg(private.pr_json(p, v_admin) order by p.tanggal, p.mulai, p.ruang_kode), '[]')
          from pesanruang.pesanan p where p.tanggal between p_dari and p_sampai);
end $$;

-- Rincian satu agenda. Pemesan, email & CC hanya untuk pemilik/admin.
create or replace function pesanruang.rincian(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  p       pesanruang.pesanan;
  v_admin boolean := private.pr_admin();
  v_hak   boolean;
  v       jsonb;
  s       pesanruang.seri;
begin
  select * into p from pesanruang.pesanan where id = p_id;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  v_hak := v_admin or private.pr_milik(p);
  v := private.pr_json(p, v_admin);
  if p.seri_id is not null then
    select * into s from pesanruang.seri where id = p.seri_id;
    v := v || jsonb_build_object('seri', jsonb_build_object('mode', s.mode, 'tanggal_awal', s.tanggal_awal,
            'tanggal_akhir', s.tanggal_akhir, 'hari_ulang', s.hari_ulang,
            'jumlah', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id),
            'berikutnya', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id and x.tanggal >= p.tanggal)));
  end if;
  if v_hak then
    v := v || jsonb_build_object(
      'pemilik', jsonb_build_object('email', coalesce((select o.email from core.orang o where o.id = p.pemilik_id), p.email_pemilik),
                                   'nama', (select o.nama from core.orang o where o.id = p.pemilik_id)),
      'cc', to_jsonb(p.cc), 'cc_label', p.cc_label,
      'cc_nama', (select coalesce(jsonb_agg(jsonb_build_object('email', e, 'nama', o.nama) order by u.n), '[]')
                  from unnest(p.cc) with ordinality u(e, n) left join core.orang o on o.email = u.e),
      'dibuat', jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.dibuat_oleh), 'at', p.created_at, 'sumber', p.sumber),
      'diubah', case when p.diubah_oleh is not null then jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.diubah_oleh), 'at', p.updated_at) end);
  end if;
  return v;
end $$;

-- =====================================================================
-- RPC pengguna (authenticated)
-- =====================================================================
create or replace function pesanruang.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.orang_saya(); v_lvl text := private.pr_level();
begin
  return jsonb_build_object(
    'email', private.email_saya(),
    'terdaftar', v_id is not null,
    'nama', (select o.nama from core.orang o where o.id = v_id),
    'nama_gelar', (select d.nama_gelar from core.dosen d where d.orang_id = v_id),
    'jenis', to_jsonb(private.jenis_saya()),
    'level', v_lvl,
    'boleh_pesan', v_lvl is not null,
    'admin', coalesce(v_lvl in ('admin','superadmin'), false),
    'superadmin', coalesce(v_lvl = 'superadmin', false));
end $$;

-- Daftar dosen & tendik untuk pilihan CC (dan pilihan pemilik oleh admin).
create or replace function pesanruang.kontak()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if private.pr_level() is null then raise exception 'Anda tidak memiliki akses Pesan Ruang.' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('email', k.email, 'nama', k.nama, 'jenis', k.jenis, 'lab', k.lab)
                  order by k.jenis, k.nama), '[]') from (
    select o.email, coalesce(nullif(d.nama_gelar, ''), o.nama) nama, 'Dosen' jenis, d.lab
    from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and o.email is not null
    union
    select o.email, o.nama, 'Tendik', null
    from core.tendik t join core.orang o on o.id = t.orang_id
    where o.aktif and o.email is not null and t.status in ('Aktif','')
      and not exists (select 1 from core.dosen d where d.orang_id = o.id)) k);
end $$;

-- Pesan ruang. p = {mode, tanggal | tanggal_awal, tanggal_akhir, hari_ulang[], ruang, mulai, selesai, acara, pic, peserta,
--                   cc_mode, cc_individu[], cc_lab, cc_manual, pemilik_email (admin), kirim_email}
-- Hasil: {ok:true, jumlah, ids, seri_id, email} atau {ok:false, alasan:'bentrok', bentrok:[…]}.
create or replace function pesanruang.pesan(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  g         pesanruang.pengaturan;
  r         pesanruang.ruang;
  v_lvl     text := private.pr_level();
  v_admin   boolean;
  v_saya    uuid := private.orang_saya();
  v_mode    text := coalesce(nullif(p ->> 'mode', ''), 'harian');
  v_mulai   time;
  v_selesai time;
  v_tgl     date[];
  v_hari    smallint[];
  v_peserta int;
  v_acara   text := btrim(coalesce(p ->> 'acara', ''));
  v_pic     text := btrim(coalesce(p ->> 'pic', ''));
  v_pemilik uuid;
  v_email   text;
  v_cc      jsonb;
  v_bentrok jsonb;
  v_seri    uuid;
  v_ids     bigint[];
  v_today   date := private.pr_hari_ini();
  v_menit   int;
begin
  if v_lvl is null or v_saya is null then
    raise exception 'Anda tidak memiliki akses memesan ruang. Masuk lewat portal MyDTGD dengan akun dosen/tendik.' using errcode = '42501';
  end if;
  v_admin := v_lvl in ('admin','superadmin');
  select * into g from pesanruang.pengaturan where id;

  if v_mode not in ('harian','berulang','periodik') then raise exception 'Jenis pemesanan tidak dikenal.' using errcode = '22023'; end if;
  select * into r from pesanruang.ruang where kode = p ->> 'ruang' and aktif;
  if not found then raise exception 'Ruangan belum dipilih atau tidak tersedia.' using errcode = '22023'; end if;
  if v_acara = '' then raise exception 'Nama acara wajib diisi.' using errcode = '22023'; end if;
  if length(v_acara) > 500 then raise exception 'Nama acara terlalu panjang (maks 500 karakter).' using errcode = '22023'; end if;
  if v_pic = '' then raise exception 'PIC kegiatan wajib diisi.' using errcode = '22023'; end if;
  if length(v_pic) > 150 then raise exception 'Nama PIC terlalu panjang.' using errcode = '22023'; end if;
  begin
    v_peserta := nullif(btrim(coalesce(p ->> 'peserta', '')), '')::int;
  exception when others then raise exception 'Jumlah partisipan harus angka.' using errcode = '22023';
  end;
  if v_peserta is not null and (v_peserta < 0 or v_peserta > 100000) then
    raise exception 'Jumlah partisipan tidak valid.' using errcode = '22023';
  end if;

  v_mulai := private.pr_jam(p ->> 'mulai', 'Waktu mulai');
  v_selesai := private.pr_jam(p ->> 'selesai', 'Waktu selesai');
  if v_selesai <= v_mulai then raise exception 'Waktu selesai harus setelah waktu mulai.' using errcode = '22023'; end if;
  if v_mulai < g.jam_buka or v_selesai > g.jam_tutup then
    raise exception 'Waktu kegiatan harus di antara % dan %.', to_char(g.jam_buka, 'HH24:MI'), to_char(g.jam_tutup, 'HH24:MI') using errcode = '22023';
  end if;
  if (extract(minute from v_mulai)::int % g.langkah_menit) <> 0 or (extract(minute from v_selesai)::int % g.langkah_menit) <> 0 then
    raise exception 'Menit harus kelipatan %.', g.langkah_menit using errcode = '22023';
  end if;

  if v_mode = 'berulang' then
    select coalesce(array_agg(distinct x::smallint), '{}') into v_hari from jsonb_array_elements_text(coalesce(p -> 'hari_ulang', '[]')) x
    where x ~ '^[0-6]$';
  end if;
  v_tgl := private.pr_daftar_tanggal(v_mode, nullif(p ->> 'tanggal', '')::date, nullif(p ->> 'tanggal_awal', '')::date,
                                     nullif(p ->> 'tanggal_akhir', '')::date, v_hari, g.maks_hari_seri);

  -- Aturan non-admin (kode lama + tanggal lampau)
  if not v_admin then
    if v_tgl[1] < v_today then
      raise exception 'Tanggal % sudah lewat. Pemesanan untuk tanggal lampau hanya bisa dilakukan admin.', to_char(v_tgl[1], 'DD-MM-YYYY') using errcode = '22023';
    end if;
    v_menit := extract(epoch from (v_selesai - v_mulai))::int / 60;
    if v_menit >= g.durasi_panjang_jam * 60 and v_tgl[1] - v_today < g.min_hari_durasi_panjang then
      raise exception 'Pemesanan ruang dengan waktu yang lama (% jam atau lebih) hanya dapat dilakukan paling lambat H-% acara. Untuk acara mendadak, silakan hubungi %.',
        trim(to_char(g.durasi_panjang_jam, 'FM990.9'), '.'), g.min_hari_durasi_panjang, g.kontak_admin using errcode = '22023';
    end if;
    if r.kapasitas is not null and coalesce(v_peserta, 0) > r.kapasitas then
      raise exception 'Kapasitas ruangan % maksimal % orang, sedangkan jumlah partisipan % orang.', r.nama, r.kapasitas, v_peserta using errcode = '22023';
    end if;
  end if;

  -- Pemilik: diri sendiri, atau (admin) orang lain yang terdaftar.
  v_pemilik := v_saya;
  if v_admin and nullif(btrim(p ->> 'pemilik_email'), '') is not null then
    select o.id into v_pemilik from core.orang o where o.email = lower(btrim(p ->> 'pemilik_email')) and o.aktif;
    if v_pemilik is null then raise exception 'Pemilik pesanan % tidak terdaftar di MyDTGD.', p ->> 'pemilik_email' using errcode = '22023'; end if;
  end if;
  select o.email into v_email from core.orang o where o.id = v_pemilik;
  v_cc := private.pr_susun_cc(p, v_email);

  -- Kunci per ruang lalu cek bentrok (pesan ramah); constraint tetap menjadi penjaga terakhir.
  perform pg_advisory_xact_lock(hashtext('pesanruang:' || r.kode));
  if r.cek_bentrok then
    v_bentrok := private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai);
    if jsonb_array_length(v_bentrok) > 0 then
      return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', v_bentrok);
    end if;
  end if;

  if v_mode <> 'harian' then
    insert into pesanruang.seri (mode, tanggal_awal, tanggal_akhir, hari_ulang, dibuat_oleh)
    values (v_mode, v_tgl[1], v_tgl[cardinality(v_tgl)],
            case when v_mode = 'berulang' then v_hari else '{}' end, v_saya)
    returning id into v_seri;
  end if;

  begin
    with ins as (
      insert into pesanruang.pesanan (seri_id, tipe, tanggal, mulai, selesai, ruang_kode, acara, pic, peserta,
                                      pemilik_id, email_pemilik, cc, cc_label, dibuat_oleh)
      select v_seri, v_mode, d, v_mulai, v_selesai, r.kode, v_acara, v_pic, v_peserta, v_pemilik, v_email,
             coalesce((select array_agg(x) from jsonb_array_elements_text(v_cc -> 'cc') x), '{}'), v_cc ->> 'label', v_saya
      from unnest(v_tgl) d
      returning id
    ) select array_agg(id order by id) into v_ids from ins;
  exception when exclusion_violation then
    return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai));
  end;

  if coalesce((p ->> 'kirim_email')::boolean, true) then
    perform private.pr_antre('baru', v_ids, v_email,
      coalesce((select array_agg(x) from jsonb_array_elements_text(v_cc -> 'cc') x), '{}')
        || case when v_pemilik <> v_saya then array[private.email_saya()] else '{}' end);
  end if;
  return jsonb_build_object('ok', true, 'jumlah', cardinality(v_ids), 'ids', to_jsonb(v_ids), 'seri_id', v_seri,
                            'email', coalesce((p ->> 'kirim_email')::boolean, true));
end $$;

-- Ubah agenda. p_lingkup 'satu' (baris ini) atau 'seri' (baris ini & berikutnya dalam seri yang sama; tanggal tidak berubah).
-- p = {tanggal (hanya 'satu'), ruang, mulai, selesai, acara, pic, peserta, pemilik_email (admin), kirim_email}
create or replace function pesanruang.ubah(p_id bigint, p jsonb, p_versi int, p_lingkup text default 'satu')
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  g          pesanruang.pengaturan;
  x          pesanruang.pesanan;
  r          pesanruang.ruang;
  v_admin    boolean := private.pr_admin();
  v_saya     uuid := private.orang_saya();
  v_ids      bigint[];
  v_tgl      date[];
  v_tgl_baru date;
  v_mulai    time;
  v_selesai  time;
  v_acara    text;
  v_pic      text;
  v_peserta  int;
  v_pemilik  uuid;
  v_email    text;
  v_bentrok  jsonb;
  v_today    date := private.pr_hari_ini();
  v_jadwal_berubah boolean;
  v_menit    int;
begin
  select * into x from pesanruang.pesanan where id = p_id for update;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if v_saya is null or not (v_admin or private.pr_milik(x)) then
    raise exception 'Anda hanya dapat mengubah pesanan milik sendiri.' using errcode = '42501';
  end if;
  if p_versi is not null and p_versi <> x.versi then
    raise exception 'Agenda ini baru saja diubah orang lain. Muat ulang lalu coba lagi.' using errcode = '40001';
  end if;
  if p_lingkup not in ('satu','seri') then raise exception 'Lingkup perubahan tidak dikenal.' using errcode = '22023'; end if;
  if p_lingkup = 'seri' and x.seri_id is null then p_lingkup := 'satu'; end if;
  select * into g from pesanruang.pengaturan where id;

  v_acara := btrim(coalesce(p ->> 'acara', x.acara));
  v_pic := btrim(coalesce(p ->> 'pic', x.pic));
  if v_acara = '' or length(v_acara) > 500 then raise exception 'Nama acara wajib diisi (maks 500 karakter).' using errcode = '22023'; end if;
  if v_pic = '' or length(v_pic) > 150 then raise exception 'PIC kegiatan wajib diisi (maks 150 karakter).' using errcode = '22023'; end if;
  begin
    v_peserta := case when p ? 'peserta' then nullif(btrim(coalesce(p ->> 'peserta', '')), '')::int else x.peserta end;
  exception when others then raise exception 'Jumlah partisipan harus angka.' using errcode = '22023';
  end;
  if v_peserta is not null and (v_peserta < 0 or v_peserta > 100000) then raise exception 'Jumlah partisipan tidak valid.' using errcode = '22023'; end if;
  select * into r from pesanruang.ruang where kode = coalesce(p ->> 'ruang', x.ruang_kode);
  if not found or (not r.aktif and r.kode <> x.ruang_kode) then raise exception 'Ruangan tidak tersedia.' using errcode = '22023'; end if;
  v_mulai := case when p ? 'mulai' then private.pr_jam(p ->> 'mulai', 'Waktu mulai') else x.mulai end;
  v_selesai := case when p ? 'selesai' then private.pr_jam(p ->> 'selesai', 'Waktu selesai') else x.selesai end;
  if v_selesai <= v_mulai then raise exception 'Waktu selesai harus setelah waktu mulai.' using errcode = '22023'; end if;
  if v_mulai < g.jam_buka or v_selesai > g.jam_tutup then
    raise exception 'Waktu kegiatan harus di antara % dan %.', to_char(g.jam_buka, 'HH24:MI'), to_char(g.jam_tutup, 'HH24:MI') using errcode = '22023';
  end if;
  if (extract(minute from v_mulai)::int % g.langkah_menit) <> 0 or (extract(minute from v_selesai)::int % g.langkah_menit) <> 0 then
    raise exception 'Menit harus kelipatan %.', g.langkah_menit using errcode = '22023';
  end if;

  if p_lingkup = 'satu' then
    v_ids := array[x.id];
    v_tgl_baru := coalesce(nullif(p ->> 'tanggal', '')::date, x.tanggal);
    v_tgl := array[v_tgl_baru];
  else
    select array_agg(id order by tanggal), array_agg(tanggal order by tanggal) into v_ids, v_tgl
    from pesanruang.pesanan where seri_id = x.seri_id and tanggal >= x.tanggal;
    perform 1 from pesanruang.pesanan where id = any (v_ids) for update;
  end if;

  v_jadwal_berubah := r.kode <> x.ruang_kode or v_mulai <> x.mulai or v_selesai <> x.selesai or v_tgl[1] <> x.tanggal;
  if not v_admin then
    if x.tanggal < v_today or v_tgl[1] < v_today then
      raise exception 'Agenda pada tanggal yang sudah lewat hanya bisa diubah admin.' using errcode = '22023';
    end if;
    v_menit := extract(epoch from (v_selesai - v_mulai))::int / 60;
    if v_jadwal_berubah and v_menit >= g.durasi_panjang_jam * 60 and v_tgl[1] - v_today < g.min_hari_durasi_panjang then
      raise exception 'Pemesanan ruang dengan waktu yang lama (% jam atau lebih) hanya dapat dilakukan paling lambat H-% acara. Untuk acara mendadak, silakan hubungi %.',
        trim(to_char(g.durasi_panjang_jam, 'FM990.9'), '.'), g.min_hari_durasi_panjang, g.kontak_admin using errcode = '22023';
    end if;
    if (r.kode <> x.ruang_kode or v_peserta is distinct from x.peserta)
       and r.kapasitas is not null and coalesce(v_peserta, 0) > r.kapasitas then
      raise exception 'Kapasitas ruangan % maksimal % orang, sedangkan jumlah partisipan % orang.', r.nama, r.kapasitas, v_peserta using errcode = '22023';
    end if;
  end if;

  v_pemilik := x.pemilik_id; v_email := x.email_pemilik;
  if v_admin and nullif(btrim(p ->> 'pemilik_email'), '') is not null
     and lower(btrim(p ->> 'pemilik_email')) is distinct from coalesce((select o.email from core.orang o where o.id = x.pemilik_id), x.email_pemilik) then
    select o.id, o.email into v_pemilik, v_email from core.orang o where o.email = lower(btrim(p ->> 'pemilik_email')) and o.aktif;
    if v_pemilik is null then raise exception 'Pemilik pesanan % tidak terdaftar di MyDTGD.', p ->> 'pemilik_email' using errcode = '22023'; end if;
  end if;

  perform pg_advisory_xact_lock(hashtext('pesanruang:' || r.kode));
  if r.cek_bentrok then
    v_bentrok := private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai, v_ids);
    if jsonb_array_length(v_bentrok) > 0 then
      return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', v_bentrok);
    end if;
  end if;

  begin
    update pesanruang.pesanan set
      tanggal = case when p_lingkup = 'satu' then v_tgl_baru else tanggal end,
      ruang_kode = r.kode, mulai = v_mulai, selesai = v_selesai, acara = v_acara, pic = v_pic, peserta = v_peserta,
      pemilik_id = v_pemilik, email_pemilik = v_email, bentrok_lama = false,
      tipe = case when p_lingkup = 'satu' and v_tgl_baru <> tanggal and seri_id is not null then 'harian' else tipe end,
      seri_id = case when p_lingkup = 'satu' and v_tgl_baru <> tanggal then null else seri_id end,
      diubah_oleh = v_saya, versi = versi + 1
    where id = any (v_ids);
  exception when exclusion_violation then
    return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', private.pr_cari_bentrok(r.kode, v_tgl, v_mulai, v_selesai, v_ids));
  end;

  if coalesce((p ->> 'kirim_email')::boolean, false) then
    perform private.pr_antre('ubah', v_ids, v_email, x.cc, jsonb_build_object('sebelum', jsonb_build_object(
      'tanggal', x.tanggal, 'ruang', x.ruang_kode, 'mulai', to_char(x.mulai, 'HH24:MI'), 'selesai', to_char(x.selesai, 'HH24:MI'), 'acara', x.acara)));
  end if;
  return jsonb_build_object('ok', true, 'jumlah', cardinality(v_ids));
end $$;

-- Hapus agenda. p_lingkup 'satu' atau 'seri' (baris ini & berikutnya dalam seri).
create or replace function pesanruang.hapus(p_id bigint, p_lingkup text default 'satu', p_kirim_email boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  x       pesanruang.pesanan;
  v_admin boolean := private.pr_admin();
  v_ids   bigint[];
  v_data  jsonb;
begin
  select * into x from pesanruang.pesanan where id = p_id for update;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if private.orang_saya() is null or not (v_admin or private.pr_milik(x)) then
    raise exception 'Anda hanya dapat menghapus pesanan milik sendiri.' using errcode = '42501';
  end if;
  if not v_admin and x.tanggal < private.pr_hari_ini() then
    raise exception 'Agenda yang sudah lewat hanya bisa dihapus admin.' using errcode = '22023';
  end if;
  if p_lingkup = 'seri' and x.seri_id is not null then
    select array_agg(id) into v_ids from pesanruang.pesanan where seri_id = x.seri_id and tanggal >= x.tanggal;
  else
    v_ids := array[x.id];
  end if;
  if p_kirim_email then
    perform private.pr_antre('batal', v_ids, coalesce((select o.email from core.orang o where o.id = x.pemilik_id), x.email_pemilik), x.cc);
  end if;
  delete from pesanruang.pesanan where id = any (v_ids);
  delete from pesanruang.seri s where s.id = x.seri_id and not exists (select 1 from pesanruang.pesanan q where q.seri_id = s.id);
  return jsonb_build_object('ok', true, 'jumlah', cardinality(v_ids));
end $$;

-- =====================================================================
-- RPC admin
-- =====================================================================
create or replace function private.pr_wajib_admin()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.pr_admin() then raise exception 'Hanya admin Pesan Ruang.' using errcode = '42501'; end if;
end $$;
revoke all on function private.pr_wajib_admin() from public, anon, authenticated;

create or replace function pesanruang.admin_data()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g pesanruang.pengaturan; gw private.pr_gerbang;
begin
  perform private.pr_wajib_admin();
  select * into g from pesanruang.pengaturan where id;
  select * into gw from private.pr_gerbang where id = 1;
  return jsonb_build_object(
    'ruang', (select coalesce(jsonb_agg(to_jsonb(r) - 'updated_at' || jsonb_build_object(
                 'jumlah_pesanan', (select count(*) from pesanruang.pesanan p where p.ruang_kode = r.kode))
               order by r.urutan, r.kode), '[]') from pesanruang.ruang r),
    'pengaturan', to_jsonb(g) - 'id',
    'gas', jsonb_build_object('token_ada', gw.token_hash is not null, 'token_dibuat_at', gw.token_dibuat_at,
             'token_dibuat_oleh', case when private.is_superadmin() then gw.token_dibuat_oleh end,
             'kontak_at', gw.kontak_at, 'kuota_sisa', gw.kuota_sisa, 'versi', gw.versi_gas, 'galat', gw.galat_terakhir),
    'notifikasi', jsonb_build_object(
      'hitung', (select coalesce(jsonb_object_agg(status, n), '{}') from (select status, count(*) n from pesanruang.notifikasi group by status) s),
      'terbaru', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'jenis', n.jenis, 'kepada', n.kepada, 'jumlah_cc', cardinality(n.cc),
                    'status', n.status, 'galat', n.galat, 'created_at', n.created_at, 'dikirim_at', n.dikirim_at,
                    'acara', n.data ->> 'acara', 'tanggal', n.data ->> 'tanggal_awal', 'ruang', n.data ->> 'ruang') order by n.id desc), '[]')
                  from (select * from pesanruang.notifikasi order by id desc limit 40) n)),
    'bentrok_lama', (select coalesce(jsonb_agg(private.pr_json(p, true) order by p.tanggal, p.mulai), '[]')
                     from pesanruang.pesanan p where p.bentrok_lama and p.tanggal >= private.pr_hari_ini() - 30),
    'superadmin', private.is_superadmin());
end $$;

create or replace function pesanruang.simpan_ruang(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_kode text := btrim(coalesce(p ->> 'kode', '')); v_baru boolean;
begin
  perform private.pr_wajib_admin();
  if v_kode = '' or length(v_kode) > 40 then raise exception 'Kode ruang wajib diisi (maks 40 karakter).' using errcode = '22023'; end if;
  v_baru := not exists (select 1 from pesanruang.ruang where kode = v_kode);
  begin
    insert into pesanruang.ruang (kode, nama, kapasitas, kelompok, urutan, cek_bentrok, aktif, keterangan)
    values (v_kode, coalesce(nullif(btrim(p ->> 'nama'), ''), v_kode), nullif(p ->> 'kapasitas', '')::int,
            coalesce(nullif(p ->> 'kelompok', ''), 'lainnya'), coalesce(nullif(p ->> 'urutan', '')::smallint, 50),
            coalesce((p ->> 'cek_bentrok')::boolean, true), coalesce((p ->> 'aktif')::boolean, true), nullif(btrim(p ->> 'keterangan'), ''))
    on conflict (kode) do update set nama = excluded.nama, kapasitas = excluded.kapasitas, kelompok = excluded.kelompok,
      urutan = excluded.urutan, cek_bentrok = excluded.cek_bentrok, aktif = excluded.aktif, keterangan = excluded.keterangan;
  exception
    when exclusion_violation then
      raise exception 'Tidak bisa mengaktifkan cek bentrok: sudah ada agenda yang tumpang-tindih di ruang ini. Rapikan dulu agendanya.' using errcode = '23P01';
    when invalid_text_representation or check_violation then
      raise exception 'Data ruang tidak valid (kapasitas 1–5000 atau kosong; kelompok sidang/kuliah/lab/lainnya).' using errcode = '22023';
  end;
  return jsonb_build_object('ok', true, 'baru', v_baru);
end $$;

create or replace function pesanruang.simpan_pengaturan(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.pr_wajib_admin();
  begin
    update pesanruang.pengaturan set
      jam_buka = coalesce(nullif(p ->> 'jam_buka', '')::time, jam_buka),
      jam_tutup = coalesce(nullif(p ->> 'jam_tutup', '')::time, jam_tutup),
      durasi_panjang_jam = coalesce(nullif(p ->> 'durasi_panjang_jam', '')::numeric, durasi_panjang_jam),
      min_hari_durasi_panjang = coalesce(nullif(p ->> 'min_hari_durasi_panjang', '')::smallint, min_hari_durasi_panjang),
      maks_cc_individu = coalesce(nullif(p ->> 'maks_cc_individu', '')::smallint, maks_cc_individu),
      maks_hari_seri = coalesce(nullif(p ->> 'maks_hari_seri', '')::smallint, maks_hari_seri),
      kontak_admin = coalesce(nullif(btrim(p ->> 'kontak_admin'), ''), kontak_admin),
      nama_pengirim = coalesce(nullif(btrim(p ->> 'nama_pengirim'), ''), nama_pengirim),
      balas_ke = case when p ? 'balas_ke' then nullif(lower(btrim(p ->> 'balas_ke')), '') else balas_ke end,
      url_publik = coalesce(nullif(btrim(p ->> 'url_publik'), ''), url_publik),
      gas_url = case when p ? 'gas_url' then nullif(btrim(p ->> 'gas_url'), '') else gas_url end,
      diubah_oleh = private.email_saya(), updated_at = now()
    where id;
  exception
    when check_violation then
      raise exception 'Pengaturan tidak valid: jam tutup harus setelah jam buka dan angka harus dalam batas (durasi 1–24 jam, H-0–60, CC 0–20, seri 1–731 hari, URL GAS https://script.google.com/…).' using errcode = '22023';
    when invalid_text_representation or invalid_datetime_format or datetime_field_overflow then
      raise exception 'Pengaturan tidak valid: %', sqlerrm using errcode = '22023';
  end;
  return jsonb_build_object('ok', true);
end $$;

create or replace function pesanruang.kirim_ulang_notifikasi(p_id bigint)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.pr_wajib_admin();
  update pesanruang.notifikasi set status = 'antre', galat = null where id = p_id and status in ('gagal','dibatalkan');
  return jsonb_build_object('ok', found);
end $$;

create or replace function pesanruang.batalkan_notifikasi(p_id bigint)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.pr_wajib_admin();
  update pesanruang.notifikasi set status = 'dibatalkan' where id = p_id and status in ('antre','gagal');
  return jsonb_build_object('ok', found);
end $$;

create or replace function pesanruang.buat_token_gas()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_token text;
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin.' using errcode = '42501'; end if;
  v_token := 'prg_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  update private.pr_gerbang set token_hash = encode(sha256(convert_to(v_token, 'UTF8')), 'hex'),
         token_dibuat_at = now(), token_dibuat_oleh = private.email_saya() where id = 1;
  return v_token;
end $$;

-- =====================================================================
-- GERBANG (anon, bertoken) — dipanggil GAS "Pesan Ruang Notifikasi" di akun official
-- =====================================================================
create or replace function private.pr_cek_token(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_hash text;
begin
  select token_hash into v_hash from private.pr_gerbang where id = 1;
  if v_hash is null or p_token is null or length(p_token) > 200
     or encode(sha256(convert_to(p_token, 'UTF8')), 'hex') <> v_hash then
    raise exception 'Token tidak valid.' using errcode = '42501';
  end if;
end $$;
revoke all on function private.pr_cek_token(text) from public, anon, authenticated;

-- Klaim notifikasi sesuai sisa kuota MailApp (satu email = 1 + jumlah CC penerima). Klaim > 15 menit kembali ke antrean.
create or replace function gerbang.pesanruang_ambil(p_token text, p_kuota int, p_maks int default 30, p_versi text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v jsonb; g pesanruang.pengaturan; v_sisa int := greatest(coalesce(p_kuota, 0), 0);
begin
  perform private.pr_cek_token(p_token);
  update private.pr_gerbang set kontak_at = now(), kuota_sisa = p_kuota, versi_gas = coalesce(left(p_versi, 40), versi_gas) where id = 1;
  update pesanruang.notifikasi set status = 'antre' where status = 'proses' and diklaim_at < now() - interval '15 minutes';
  update pesanruang.notifikasi set status = 'gagal', galat = coalesce(galat, 'Gagal 5 kali') where status = 'antre' and percobaan >= 5;

  with c as (
    select n.id, sum(1 + cardinality(n.cc)) over (order by n.id) kumulatif
    from pesanruang.notifikasi n where n.status = 'antre' order by n.id limit least(greatest(coalesce(p_maks, 30), 1), 100)
  ), pilih as (
    select n.id from pesanruang.notifikasi n join c on c.id = n.id where c.kumulatif <= v_sisa for update of n skip locked
  ), u as (
    update pesanruang.notifikasi n set status = 'proses', diklaim_at = now(), percobaan = n.percobaan + 1
    from pilih where n.id = pilih.id
    returning n.id, n.jenis, n.kepada, n.cc, n.data
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'jenis', u.jenis, 'kepada', u.kepada, 'cc', to_jsonb(u.cc), 'data', u.data) order by u.id), '[]')
  into v from u;

  select * into g from pesanruang.pengaturan where id;
  return jsonb_build_object('ada', jsonb_array_length(v) > 0, 'notifikasi', v,
    'pengaturan', jsonb_build_object('nama_pengirim', g.nama_pengirim, 'balas_ke', g.balas_ke, 'url_publik', g.url_publik,
                                     'kontak_admin', g.kontak_admin),
    'alasan', case when jsonb_array_length(v) = 0 then
                case when exists (select 1 from pesanruang.notifikasi where status = 'antre') then 'kuota tidak cukup' else 'antrean kosong' end end);
end $$;

create or replace function gerbang.pesanruang_lapor(p_token text, p_hasil jsonb, p_kuota int default null, p_galat text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ok int; v_gagal int;
begin
  perform private.pr_cek_token(p_token);
  if p_hasil is null or jsonb_typeof(p_hasil) <> 'array' or jsonb_array_length(p_hasil) > 500 then
    raise exception 'Hasil tidak valid.' using errcode = '22023';
  end if;
  with h as (select (x ->> 'id')::bigint id, coalesce((x ->> 'ok')::boolean, false) ok, left(x ->> 'galat', 500) galat
             from jsonb_array_elements(p_hasil) x),
  u as (update pesanruang.notifikasi n set
          status = case when h.ok then 'terkirim' when n.percobaan >= 3 then 'gagal' else 'antre' end,
          galat = case when h.ok then null else coalesce(h.galat, 'Gagal dikirim') end,
          dikirim_at = case when h.ok then now() else n.dikirim_at end
        from h where n.id = h.id and n.status = 'proses' returning h.ok)
  select count(*) filter (where ok), count(*) filter (where not ok) into v_ok, v_gagal from u;
  update private.pr_gerbang set kontak_at = now(), kuota_sisa = coalesce(p_kuota, kuota_sisa),
         galat_terakhir = case when p_galat is not null then left(p_galat, 500) || ' (' || to_char(now() at time zone 'Asia/Jakarta', 'DD-MM HH24:MI') || ')' else galat_terakhir end
  where id = 1;
  return jsonb_build_object('terkirim', v_ok, 'gagal', v_gagal);
end $$;

-- ---------------------------------------------------------------- grant RPC
revoke all on all functions in schema pesanruang from public, anon, authenticated;
grant execute on function pesanruang.referensi(), pesanruang.agenda(date, date), pesanruang.rincian(bigint) to anon, authenticated;
grant execute on function pesanruang.saya(), pesanruang.kontak(), pesanruang.pesan(jsonb), pesanruang.ubah(bigint, jsonb, int, text),
  pesanruang.hapus(bigint, text, boolean), pesanruang.admin_data(), pesanruang.simpan_ruang(jsonb), pesanruang.simpan_pengaturan(jsonb),
  pesanruang.kirim_ulang_notifikasi(bigint), pesanruang.batalkan_notifikasi(bigint), pesanruang.buat_token_gas() to authenticated;
revoke execute on function gerbang.pesanruang_ambil(text, int, int, text), gerbang.pesanruang_lapor(text, jsonb, int, text) from public;
grant execute on function gerbang.pesanruang_ambil(text, int, int, text), gerbang.pesanruang_lapor(text, jsonb, int, text) to anon, authenticated, service_role;
grant execute on all functions in schema pesanruang to service_role;
-- private.* yang dipanggil langsung oleh fungsi lain (level_akses dll.) sudah dikunci di migrasi core.
