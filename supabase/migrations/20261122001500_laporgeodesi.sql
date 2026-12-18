-- =====================================================================
-- MyDTGD v2.0 — LAPOR GEODESI (22 Nov 2026)
-- Sistem pelaporan etika, aduan (whistleblower), aspirasi, dan transparansi nilai Departemen Teknik Geodesi FT UGM
--
-- Pengganti spreadsheet "Laporan Pelanggaran DTGD", "Kumpulan Aspirasi", "Transparansi Geodesi", "Autentifikasi Lapor
-- Geodesi", "List MK DTGD" (sheet S1) + 4 GAS (Auth Lapor Geodesi, Laporan Geodesi, Aspirasi Geodesi, Transparansi —
-- semuanya web app "ANYONE_ANONYMOUS" tanpa token: siapa pun yang tahu URL bisa membaca seluruh pengajuan transparansi
-- nilai dengan {"action":"get_transparansi_dosen","is_admin":true}) dan login sendiri Lapor Geodesi.
--
-- * laporgeodesi.pelanggaran : satu baris per pelanggaran mahasiswa (tanggal, jenis, sesi ujian UTS/UAS + semester +
--                              tahun akademik bila pelanggaran ujian, MK opsional, keterangan, bukti). Tidak ada lagi
--                              "Pemutihan" (keputusan Calvin 22 Nov 2026) dan tidak ada "Self Report".
-- * laporgeodesi.aduan       : aduan pelanggaran dari pengguna → ANTREAN VERIFIKASI admin (terima → menjadi pelanggaran,
--                              atau tolak). Identitas pelapor disimpan HANYA agar pelapor bisa memantau aduannya sendiri;
--                              tabel ini tidak bisa dibaca langsung dari browser dan RPC admin tidak pernah mengembalikan
--                              pelapor (keputusan Calvin 22 Nov 2026).
-- * laporgeodesi.aspirasi    : aspirasi (perkuliahan, sarpras, kemahasiswaan, pelayanan, lain). Dibaca admin + pejabat
--                              (core.eksekutif), ditanggapi admin; pengirim melihat status & tanggapan, boleh
--                              menyembunyikan namanya dari pembaca.
-- * laporgeodesi.transparansi (+ _dosen, _lampiran): pengajuan transparansi nilai mahasiswa → dosen pengampu (≤ 3).
--                              Satu MK bisa diampu > 1 dosen: pengajuan masuk ke semua dosen yang dipilih; dosen PERTAMA
--                              yang menanggapi mengunci pengajuan (dosen lain melihat "sudah ditanggapi oleh …"),
--                              mahasiswa TIDAK diberi tahu siapa yang menanggapi. Superadmin melihat semua & membuka/
--                              menutup masa transparansi (laporgeodesi.masa_transparansi).
--
-- Hak akses (keputusan Calvin 22 Nov 2026):
--   * Akses aplikasi: dosen, tendik, mahasiswa (core.aplikasi 'laporgeodesi', sudah ada sejak seed 20261119000400).
--   * Admin Lapor Geodesi = nuri_ana@ugm.ac.id (tendik, Bu Nuri) + superadmin. Admin: input pelanggaran ujian (batch),
--     ubah/hapus pelanggaran, verifikasi aduan, tanggapi aspirasi. Transparansi "semua" & masa = superadmin saja.
--   * Data pelanggaran seluruh mahasiswa (bernama) + statistik: semua dosen & tendik (seperti sistem lama) dan admin.
--     Mahasiswa hanya melihat pelanggarannya sendiri.
--   * Tidak ada INSERT/UPDATE/DELETE langsung dari browser: semua tulis lewat RPC (diperiksa di database).
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `laporgeodesi`.
-- Jalankan SETELAH 20261122001400_sirisma_skor_prodi.sql, lalu 20261122001600_impor_laporgeodesi.sql. Aman dijalankan ulang.
-- =====================================================================

create schema if not exists laporgeodesi;

-- ---------------------------------------------------------------- referensi
create table if not exists laporgeodesi.jenis_ref (
  kode      text primary key check (kode ~ '^[a-z_]+$'),
  label     text not null,
  kategori  text not null check (kategori in ('ujian','umum')),
  urutan    smallint not null default 50,
  aktif     boolean not null default true
);
comment on table laporgeodesi.jenis_ref is 'Jenis pelanggaran. kategori ujian = muncul di input Pelanggaran Ujian (batch); semua jenis muncul di form aduan.';
insert into laporgeodesi.jenis_ref (kode, label, kategori, urutan) values
  ('terlambat_ujian', 'Terlambat mengikuti ujian', 'ujian', 1),
  ('tanpa_kartu',     'Tidak membawa kartu ujian', 'ujian', 2),
  ('mencontek',       'Mencontek / kecurangan ujian', 'ujian', 3),
  ('titip_absen',     'Titip absen', 'umum', 10),
  ('pemalsuan',       'Pemalsuan (dokumen/ TTD)', 'umum', 11),
  ('kekerasan',       'Melakukan kekerasan (verbal/non-verbal)', 'umum', 12),
  ('lain',            'Lain-lain', 'umum', 99)
on conflict (kode) do nothing;

create table if not exists laporgeodesi.mata_kuliah (
  id       bigint generated always as identity primary key,
  kode     text check (kode is null or kode ~ '^[A-Z]{2,5}[0-9]{6}$'),
  nama     text not null check (btrim(nama) <> ''),
  sks      smallint,
  jenjang  text not null default 'S1' check (jenjang in ('S1','S2','S3')),
  aktif    boolean not null default true,
  unique (kode, nama)
);
comment on table laporgeodesi.mata_kuliah is 'Daftar MK untuk pengajuan transparansi (dari "List MK DTGD" sheet S1). Kode TKD214708 dipakai dua MK di sheet sumber.';

-- Masa transparansi (satu baris). Pengajuan baru hanya bisa saat buka; dosen tetap bisa menanggapi saat tutup.
create table if not exists laporgeodesi.masa_transparansi (
  id              boolean primary key default true check (id),
  buka            boolean not null default false,
  semester        text not null check (semester in ('Gasal','Genap')),
  tahun_akademik  smallint not null check (tahun_akademik between 2015 and 2100),
  catatan         text,
  diubah_oleh     uuid references core.orang(id),
  updated_at      timestamptz not null default now()
);
insert into laporgeodesi.masa_transparansi (id, buka, semester, tahun_akademik)
values (true, false, 'Gasal', 2026) on conflict (id) do nothing;

-- ---------------------------------------------------------------- data
create table if not exists laporgeodesi.aduan (
  id                uuid primary key default gen_random_uuid(),
  terlapor_id       uuid not null references core.orang(id),
  tanggal_kejadian  date not null,
  jenis             text not null references laporgeodesi.jenis_ref(kode),
  ujian             text check (ujian in ('UTS','UAS')),
  semester          text check (semester in ('Gasal','Genap')),
  tahun_akademik    smallint,
  kronologi         text not null check (btrim(kronologi) <> ''),
  bukti_url         text not null,
  pelapor_id        uuid not null references core.orang(id),   -- RAHASIA: tidak pernah dikembalikan ke admin
  status            text not null default 'masuk' check (status in ('masuk','diterima','ditolak')),
  catatan_admin     text,
  diputus_oleh      uuid references core.orang(id),
  diputus_at        timestamptz,
  created_at        timestamptz not null default now(),
  check ((ujian is null) = (semester is null) and (semester is null) = (tahun_akademik is null))
);
create index if not exists aduan_pelapor_idx on laporgeodesi.aduan (pelapor_id, created_at desc);
create index if not exists aduan_status_idx on laporgeodesi.aduan (status, created_at desc);

create table if not exists laporgeodesi.pelanggaran (
  id              uuid primary key default gen_random_uuid(),
  no_lama         integer unique,
  mahasiswa_id    uuid not null references core.orang(id),
  tanggal         date not null,
  jenis           text not null references laporgeodesi.jenis_ref(kode),
  ujian           text check (ujian in ('UTS','UAS')),
  semester        text check (semester in ('Gasal','Genap')),
  tahun_akademik  smallint check (tahun_akademik between 2015 and 2100),
  mata_kuliah     text,
  keterangan      text,
  bukti_url       text,
  sumber          text not null default 'input' check (sumber in ('input','aduan','impor')),
  aduan_id        uuid unique references laporgeodesi.aduan(id) on delete set null,
  dicatat_oleh    uuid references core.orang(id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  check ((ujian is null) = (semester is null) and (semester is null) = (tahun_akademik is null))
);
create index if not exists pelanggaran_mhs_idx on laporgeodesi.pelanggaran (mahasiswa_id);
create index if not exists pelanggaran_tgl_idx on laporgeodesi.pelanggaran (tanggal desc);
create index if not exists pelanggaran_sesi_idx on laporgeodesi.pelanggaran (tahun_akademik, semester, ujian);

create table if not exists laporgeodesi.aspirasi (
  id                 uuid primary key default gen_random_uuid(),
  kategori           text not null check (kategori in ('perkuliahan','sarpras','kemahasiswaan','pelayanan','lain')),
  isi                text not null check (btrim(isi) <> ''),
  tautan             text,
  pengirim_id        uuid not null references core.orang(id),
  sembunyikan_nama   boolean not null default false,
  status             text not null default 'baru' check (status in ('baru','diproses','selesai')),
  tanggapan          text,
  ditanggapi_oleh    uuid references core.orang(id),
  ditanggapi_at      timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
create index if not exists aspirasi_pengirim_idx on laporgeodesi.aspirasi (pengirim_id);

create table if not exists laporgeodesi.transparansi (
  id                 uuid primary key default gen_random_uuid(),
  no_lama            integer unique,
  mahasiswa_id       uuid references core.orang(id),   -- null hanya untuk data lama yang NIM-nya tak ada di core
  nim                text not null,
  nama               text not null,
  mk_kode            text,
  mk_nama            text not null,
  kelas              text not null check (kelas in ('A','B','C','IUP')),
  semester           text not null check (semester in ('Gasal','Genap')),
  tahun_akademik     smallint not null,
  nilai_awal         text check (nilai_awal in ('A','A-','A/B','B+','B','B-','B/C','C+','C','C-','C/D','D+','D','E','T')),
  hal                text not null check (btrim(hal) <> ''),
  alasan             text not null check (btrim(alasan) <> ''),
  status             text not null default 'diajukan' check (status in ('diajukan','dikonfirmasi')),
  nilai_hasil        text check (nilai_hasil in ('A','A-','A/B','B+','B','B-','B/C','C+','C','C-','C/D','D+','D','E','T')),
  tanggapan          text,
  direspon_oleh      uuid references core.orang(id),
  direspon_at        timestamptz,
  diajukan_at        timestamptz not null default now(),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  check (status = 'diajukan' or (tanggapan is not null))
);
create index if not exists transparansi_mhs_idx on laporgeodesi.transparansi (mahasiswa_id);

create table if not exists laporgeodesi.transparansi_dosen (
  transparansi_id  uuid not null references laporgeodesi.transparansi(id) on delete cascade,
  urutan           smallint not null check (urutan between 1 and 3),
  dosen_id         uuid references core.orang(id),
  nama_lama        text,                         -- nama di spreadsheet bila email tidak dikenal
  primary key (transparansi_id, urutan),
  check (dosen_id is not null or nama_lama is not null)
);
create unique index if not exists transparansi_dosen_uq on laporgeodesi.transparansi_dosen (transparansi_id, dosen_id) where dosen_id is not null;
create index if not exists transparansi_dosen_idx on laporgeodesi.transparansi_dosen (dosen_id);

-- Gambar pendukung tanggapan dosen (dikompres di browser ≤ ~60 KB, data URL JPEG/PNG/WebP).
create table if not exists laporgeodesi.transparansi_lampiran (
  transparansi_id  uuid primary key references laporgeodesi.transparansi(id) on delete cascade,
  data_url         text not null check (data_url ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' and length(data_url) <= 90000),
  created_at       timestamptz not null default now()
);

-- ---------------------------------------------------------------- trigger
do $$
declare t text;
begin
  foreach t in array array['pelanggaran','aspirasi','transparansi'] loop
    execute format('drop trigger if exists trg_upd on laporgeodesi.%I', t);
    execute format('create trigger trg_upd before update on laporgeodesi.%I for each row execute function private.set_updated_at()', t);
    execute format('drop trigger if exists trg_audit on laporgeodesi.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on laporgeodesi.%I for each row execute function private.catat_audit()', t);
  end loop;
end $$;
-- aduan sengaja TIDAK diaudit (audit_log menyimpan seluruh baris, termasuk pelapor).
drop trigger if exists trg_audit on laporgeodesi.masa_transparansi;
create trigger trg_audit after insert or update or delete on laporgeodesi.masa_transparansi for each row execute function private.catat_audit('semester');

-- ---------------------------------------------------------------- akses aplikasi & admin
update core.aplikasi set akses_dasar = array['dosen','tendik','mahasiswa'], url = './laporgeodesi/'
 where id = 'laporgeodesi';
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, catatan)
select o.id, 'laporgeodesi', 'admin', 'admin Lapor Geodesi', 'Keputusan Calvin 22 Nov 2026 (input pelanggaran ujian, verifikasi aduan)'
from core.orang o where o.email = 'nuri_ana@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do update set level = 'admin', peran_khusus = excluded.peran_khusus, catatan = excluded.catatan;

-- ---------------------------------------------------------------- fungsi bantu (private)
create or replace function private.lg_level()
returns text language sql stable security definer set search_path = '' as $$
  select private.level_akses('laporgeodesi')
$$;
create or replace function private.lg_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('laporgeodesi') in ('pengguna','pemantau','admin','superadmin'), false)
$$;
create or replace function private.lg_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.level_akses('laporgeodesi') in ('admin','superadmin'), false)
$$;
-- Boleh melihat data pelanggaran SEMUA mahasiswa: admin, dosen, tendik, pejabat.
create or replace function private.lg_pemantau()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.lg_boleh() and (private.lg_admin() or private.level_akses('laporgeodesi') = 'pemantau'
    or private.jenis_saya() && array['dosen','tendik'] or private.is_eksekutif())
$$;
-- Pembaca aspirasi: admin + pejabat.
create or replace function private.lg_pembaca_aspirasi()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.lg_boleh() and (private.lg_admin() or private.is_eksekutif())
$$;
create or replace function private.lg_cek_boleh()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or not private.lg_boleh() then
    raise exception 'Akun Anda tidak memiliki akses Lapor Geodesi.' using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
create or replace function private.lg_cek_admin(p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.lg_admin() then
    raise exception 'Hanya admin Lapor Geodesi yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;
create or replace function private.lg_teks(p text, p_maks int)
returns text language sql immutable set search_path = '' as $$
  select left(nullif(btrim(regexp_replace(coalesce(p, ''), '[ \t]+', ' ', 'g')), ''), p_maks)
$$;
create or replace function private.lg_url(p text, p_label text default 'Tautan')
returns text language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p, '')), '');
begin
  if v is null or v = '-' then return null; end if;
  if v !~ '^https?://[^\s<>"]+$' or length(v) > 2000 then
    raise exception '% harus diawali https:// dan tanpa spasi.', p_label;
  end if;
  return v;
end $$;
-- Sesi ujian: tiga isian harus lengkap atau kosong semua.
create or replace function private.lg_sesi(p jsonb, out ujian text, out semester text, out tahun_akademik smallint)
language plpgsql immutable set search_path = '' as $$
begin
  ujian := nullif(upper(btrim(coalesce(p ->> 'ujian', ''))), '');
  semester := nullif(initcap(btrim(coalesce(p ->> 'semester', ''))), '');
  tahun_akademik := nullif(btrim(coalesce(p ->> 'tahun_akademik', '')), '')::smallint;
  if (ujian is null) <> (semester is null) or (semester is null) <> (tahun_akademik is null) then
    raise exception 'Sesi ujian harus lengkap: UTS/UAS, semester Gasal/Genap, dan tahun akademik.';
  end if;
  if ujian is not null and (ujian not in ('UTS','UAS') or semester not in ('Gasal','Genap') or tahun_akademik not between 2015 and 2100) then
    raise exception 'Sesi ujian tidak valid.';
  end if;
end $$;
-- Mahasiswa aktif/terdaftar di core (orang_id) — ditolak bila bukan mahasiswa.
create or replace function private.lg_cek_mahasiswa(p_id uuid)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if p_id is null or not exists (select 1 from core.mahasiswa m where m.orang_id = p_id) then
    raise exception 'Mahasiswa tidak ditemukan. Pilih dari daftar pencarian (NIM / NIU / nama).';
  end if;
  return p_id;
end $$;

-- ---------------------------------------------------------------- RLS + grant
alter table laporgeodesi.jenis_ref             enable row level security;
alter table laporgeodesi.mata_kuliah           enable row level security;
alter table laporgeodesi.masa_transparansi     enable row level security;
alter table laporgeodesi.aduan                 enable row level security;
alter table laporgeodesi.pelanggaran           enable row level security;
alter table laporgeodesi.aspirasi              enable row level security;
alter table laporgeodesi.transparansi          enable row level security;
alter table laporgeodesi.transparansi_dosen    enable row level security;
alter table laporgeodesi.transparansi_lampiran enable row level security;
do $$
declare t text;
begin
  foreach t in array array['jenis_ref','mata_kuliah','masa_transparansi'] loop
    execute format('drop policy if exists baca on laporgeodesi.%I', t);
    execute format('create policy baca on laporgeodesi.%I for select to authenticated using ((select private.lg_boleh()))', t);
  end loop;
end $$;
-- Pelanggaran: pemantau (admin/dosen/tendik/pejabat) semua; mahasiswa miliknya sendiri.
drop policy if exists baca on laporgeodesi.pelanggaran;
create policy baca on laporgeodesi.pelanggaran for select to authenticated
  using ((select private.lg_pemantau()) or (mahasiswa_id = (select private.orang_saya()) and (select private.lg_boleh())));
-- aduan, aspirasi, transparansi(+dosen, lampiran): TANPA policy select → hanya lewat RPC.

revoke all on schema laporgeodesi from public, anon;
revoke all on all tables in schema laporgeodesi from public, anon, authenticated;
revoke all on all functions in schema laporgeodesi from public, anon, authenticated;
alter default privileges in schema laporgeodesi revoke execute on functions from public;
alter default privileges in schema laporgeodesi revoke all on tables from anon, authenticated;
grant usage on schema laporgeodesi to authenticated;
grant select on laporgeodesi.jenis_ref, laporgeodesi.mata_kuliah, laporgeodesi.masa_transparansi, laporgeodesi.pelanggaran to authenticated;
revoke all on function private.lg_level(), private.lg_boleh(), private.lg_admin(), private.lg_pemantau(), private.lg_pembaca_aspirasi(),
  private.lg_cek_boleh(), private.lg_cek_admin(text), private.lg_teks(text, int), private.lg_url(text, text),
  private.lg_sesi(jsonb), private.lg_cek_mahasiswa(uuid) from public, anon;
grant execute on function private.lg_boleh(), private.lg_pemantau(), private.orang_saya() to authenticated;

-- =====================================================================
-- RPC
-- =====================================================================

-- Profil & hak pengguna untuk Lapor Geodesi; null bila tidak punya akses.
create or replace function laporgeodesi.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id  uuid := private.orang_saya();
  v_lvl text;
begin
  if v_id is null or not private.lg_boleh() then return null; end if;
  v_lvl := private.lg_level();
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'jenis', to_jsonb(private.jenis_saya()), 'level', v_lvl,
      'dosen', d.orang_id is not null, 'tendik', t.orang_id is not null,
      'mahasiswa', case when m.orang_id is not null then jsonb_build_object('nim', m.nim, 'niu', m.niu, 'angkatan', m.angkatan, 'jenjang', m.jenjang) end,
      'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'pemantau', private.lg_pemantau(), 'pembaca_aspirasi', private.lg_pembaca_aspirasi(),
      'eksekutif', private.is_eksekutif(), 'jabatan', private.jabatan_eksekutif())
    from core.orang o
    left join core.dosen d on d.orang_id = o.id
    left join core.tendik t on t.orang_id = o.id
    left join core.mahasiswa m on m.orang_id = o.id
    where o.id = v_id);
end $$;

-- Cari mahasiswa (NIM/NIU/nama, minimal 3 huruf, maksimal 15 hasil).
create or replace function laporgeodesi.cari_mahasiswa(p_q text)
returns table (orang_id uuid, nim text, niu text, nama text, angkatan smallint, jenjang text)
language plpgsql stable security definer set search_path = '' as $$
declare v text := btrim(coalesce(p_q, ''));
begin
  perform private.lg_cek_boleh();
  if length(v) < 3 then return; end if;
  v := '%' || replace(replace(replace(v, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
  select o.id, m.nim, m.niu, o.nama, m.angkatan, m.jenjang
  from core.mahasiswa m join core.orang o on o.id = m.orang_id
  where m.nim ilike v or m.niu ilike v or o.nama ilike v
  order by (m.status = 'Aktif') desc, m.angkatan desc nulls last, o.nama
  limit 15;
end $$;

-- Cocokkan daftar NIU/NIM (tempel dari Excel) → mahasiswa (admin, maks 300 baris).
create or replace function laporgeodesi.cocokkan_mahasiswa(p_kunci text[])
returns table (kunci text, orang_id uuid, nim text, niu text, nama text, angkatan smallint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.lg_cek_admin('mencocokkan daftar mahasiswa');
  if coalesce(array_length(p_kunci, 1), 0) > 300 then raise exception 'Maksimal 300 baris sekali tempel.'; end if;
  return query
  select k.x, o.id, m.nim, m.niu, o.nama, m.angkatan
  from unnest(p_kunci) with ordinality k(x, n)
  left join core.mahasiswa m on m.nim = btrim(k.x) or m.niu = btrim(k.x)
  left join core.orang o on o.id = m.orang_id
  order by k.n;
end $$;

-- Data pelanggaran: pemantau → semua (dengan NIM, nama, angkatan); mahasiswa → miliknya.
create or replace function laporgeodesi.data_pelanggaran()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.lg_cek_boleh();
  v_pmt boolean := private.lg_pemantau();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'tanggal', p.tanggal, 'jenis', p.jenis, 'ujian', p.ujian, 'semester', p.semester,
      'tahun_akademik', p.tahun_akademik, 'mata_kuliah', p.mata_kuliah, 'keterangan', p.keterangan,
      'bukti_url', p.bukti_url, 'sumber', p.sumber, 'no_lama', p.no_lama, 'created_at', p.created_at,
      'mahasiswa_id', p.mahasiswa_id, 'nim', m.nim, 'niu', m.niu, 'nama', o.nama, 'angkatan', m.angkatan,
      'dicatat_oleh', case when v_pmt then c.nama end
    ) order by p.tanggal desc, p.created_at desc)
    from laporgeodesi.pelanggaran p
    join core.orang o on o.id = p.mahasiswa_id
    left join core.mahasiswa m on m.orang_id = p.mahasiswa_id
    left join core.orang c on c.id = p.dicatat_oleh
    where v_pmt or p.mahasiswa_id = v_me), '[]'::jsonb);
end $$;

-- Simpan pelanggaran (admin). p = {ujian, semester, tahun_akademik, baris: [{tanggal, mahasiswa_id, jenis, mata_kuliah,
-- keterangan, bukti_url}]} — sesi ujian berlaku untuk semua baris (boleh kosong untuk pelanggaran umum).
create or replace function laporgeodesi.simpan_pelanggaran_batch(p jsonb)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.lg_cek_admin('mencatat pelanggaran');
  v_s   record;
  r     jsonb;
  n     int := 0;
  v_tgl date;
begin
  select * into v_s from private.lg_sesi(p);
  if jsonb_typeof(p -> 'baris') <> 'array' or jsonb_array_length(p -> 'baris') = 0 then
    raise exception 'Belum ada baris pelanggaran.';
  end if;
  if jsonb_array_length(p -> 'baris') > 300 then raise exception 'Maksimal 300 baris sekali simpan.'; end if;
  for r in select value from jsonb_array_elements(p -> 'baris') loop
    n := n + 1;
    begin
      v_tgl := (r ->> 'tanggal')::date;
    exception when others then raise exception 'Baris %: tanggal tidak valid.', n;
    end;
    if v_tgl is null or v_tgl > (now() at time zone 'Asia/Jakarta')::date or v_tgl < date '2015-01-01' then
      raise exception 'Baris %: tanggal wajib diisi dan tidak boleh di masa depan.', n;
    end if;
    if not exists (select 1 from laporgeodesi.jenis_ref j where j.kode = r ->> 'jenis' and j.aktif) then
      raise exception 'Baris %: jenis pelanggaran wajib dipilih.', n;
    end if;
    begin
      perform private.lg_cek_mahasiswa(nullif(r ->> 'mahasiswa_id', '')::uuid);
    exception when others then raise exception 'Baris %: mahasiswa belum dipilih dari daftar.', n;
    end;
    insert into laporgeodesi.pelanggaran (mahasiswa_id, tanggal, jenis, ujian, semester, tahun_akademik, mata_kuliah,
                                          keterangan, bukti_url, sumber, dicatat_oleh)
    values ((r ->> 'mahasiswa_id')::uuid, v_tgl, r ->> 'jenis', v_s.ujian, v_s.semester, v_s.tahun_akademik,
            private.lg_teks(r ->> 'mata_kuliah', 200), private.lg_teks(r ->> 'keterangan', 1000),
            private.lg_url(r ->> 'bukti_url', 'Tautan bukti'), 'input', v_me);
  end loop;
  return n;
end $$;

-- Ubah satu pelanggaran (admin). Cek versi (updated_at) agar tidak menimpa perubahan orang lain.
create or replace function laporgeodesi.ubah_pelanggaran(p_id uuid, p jsonb, p_versi timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_s record;
  v_row laporgeodesi.pelanggaran;
begin
  perform private.lg_cek_admin('mengubah pelanggaran');
  select * into v_row from laporgeodesi.pelanggaran where id = p_id for update;
  if not found then raise exception 'Data pelanggaran tidak ditemukan.'; end if;
  if p_versi is not null and v_row.updated_at > p_versi + interval '1 millisecond' then
    raise exception 'Data ini baru saja diubah orang lain. Muat ulang lalu coba lagi.';
  end if;
  select * into v_s from private.lg_sesi(p);
  if not exists (select 1 from laporgeodesi.jenis_ref j where j.kode = p ->> 'jenis') then raise exception 'Jenis pelanggaran tidak valid.'; end if;
  if (p ->> 'tanggal')::date > (now() at time zone 'Asia/Jakarta')::date then raise exception 'Tanggal tidak boleh di masa depan.'; end if;
  update laporgeodesi.pelanggaran set
    mahasiswa_id = private.lg_cek_mahasiswa(coalesce(nullif(p ->> 'mahasiswa_id', '')::uuid, mahasiswa_id)),
    tanggal = (p ->> 'tanggal')::date, jenis = p ->> 'jenis',
    ujian = v_s.ujian, semester = v_s.semester, tahun_akademik = v_s.tahun_akademik,
    mata_kuliah = private.lg_teks(p ->> 'mata_kuliah', 200), keterangan = private.lg_teks(p ->> 'keterangan', 1000),
    bukti_url = private.lg_url(p ->> 'bukti_url', 'Tautan bukti')
  where id = p_id returning * into v_row;
  return to_jsonb(v_row);
end $$;

create or replace function laporgeodesi.hapus_pelanggaran(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.lg_cek_admin('menghapus pelanggaran');
  delete from laporgeodesi.pelanggaran where id = p_id;
  if not found then raise exception 'Data pelanggaran tidak ditemukan.'; end if;
end $$;

-- ---------------------------------------------------------------- aduan
-- Kirim aduan (semua pengguna). Batas 5 aduan per 24 jam per pelapor. Tidak bisa mengadukan diri sendiri.
create or replace function laporgeodesi.kirim_aduan(p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.lg_cek_boleh();
  v_s   record;
  v_id  uuid;
  v_tgl date := (p ->> 'tanggal_kejadian')::date;
  v_ter uuid := private.lg_cek_mahasiswa(nullif(p ->> 'terlapor_id', '')::uuid);
begin
  if v_ter = v_me then raise exception 'Aduan tidak bisa ditujukan kepada diri sendiri.'; end if;
  if (select count(*) from laporgeodesi.aduan a where a.pelapor_id = v_me and a.created_at > now() - interval '24 hours') >= 5 then
    raise exception 'Batas 5 aduan per 24 jam tercapai. Silakan coba lagi besok.';
  end if;
  if v_tgl is null or v_tgl > (now() at time zone 'Asia/Jakarta')::date then raise exception 'Tanggal kejadian wajib diisi dan tidak boleh di masa depan.'; end if;
  if not exists (select 1 from laporgeodesi.jenis_ref j where j.kode = p ->> 'jenis' and j.aktif) then raise exception 'Jenis pelanggaran wajib dipilih.'; end if;
  select * into v_s from private.lg_sesi(p);
  if private.lg_teks(p ->> 'kronologi', 3000) is null then raise exception 'Kronologi wajib diisi.'; end if;
  if private.lg_url(p ->> 'bukti_url', 'Tautan bukti') is null then raise exception 'Tautan bukti (foto/video) wajib diisi.'; end if;
  insert into laporgeodesi.aduan (terlapor_id, tanggal_kejadian, jenis, ujian, semester, tahun_akademik, kronologi, bukti_url, pelapor_id)
  values (v_ter, v_tgl, p ->> 'jenis', v_s.ujian, v_s.semester, v_s.tahun_akademik,
          private.lg_teks(p ->> 'kronologi', 3000), private.lg_url(p ->> 'bukti_url', 'Tautan bukti'), v_me)
  returning id into v_id;
  return v_id;
end $$;

-- Aduan yang saya kirim (status & catatan admin; tanpa identitas admin pemutus).
create or replace function laporgeodesi.aduan_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_boleh();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', a.id, 'tanggal_kejadian', a.tanggal_kejadian, 'jenis', a.jenis, 'ujian', a.ujian, 'semester', a.semester,
      'tahun_akademik', a.tahun_akademik, 'kronologi', a.kronologi, 'bukti_url', a.bukti_url, 'status', a.status,
      'catatan_admin', a.catatan_admin, 'diputus_at', a.diputus_at, 'created_at', a.created_at,
      'terlapor', jsonb_build_object('nim', m.nim, 'nama', o.nama)) order by a.created_at desc)
    from laporgeodesi.aduan a join core.orang o on o.id = a.terlapor_id left join core.mahasiswa m on m.orang_id = a.terlapor_id
    where a.pelapor_id = v_me), '[]'::jsonb);
end $$;

-- Aduan untuk diverifikasi (admin). TIDAK memuat pelapor.
create or replace function laporgeodesi.aduan_masuk()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.lg_cek_admin('memverifikasi aduan');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', a.id, 'tanggal_kejadian', a.tanggal_kejadian, 'jenis', a.jenis, 'ujian', a.ujian, 'semester', a.semester,
      'tahun_akademik', a.tahun_akademik, 'kronologi', a.kronologi, 'bukti_url', a.bukti_url, 'status', a.status,
      'catatan_admin', a.catatan_admin, 'diputus_at', a.diputus_at, 'diputus_oleh', d.nama, 'created_at', a.created_at,
      'terlapor', jsonb_build_object('id', a.terlapor_id, 'nim', m.nim, 'nama', o.nama, 'angkatan', m.angkatan),
      'pelanggaran_id', (select p.id from laporgeodesi.pelanggaran p where p.aduan_id = a.id))
      order by (a.status = 'masuk') desc, a.created_at desc)
    from laporgeodesi.aduan a
    join core.orang o on o.id = a.terlapor_id
    left join core.mahasiswa m on m.orang_id = a.terlapor_id
    left join core.orang d on d.id = a.diputus_oleh), '[]'::jsonb);
end $$;

-- Putuskan aduan (admin): terima → buat pelanggaran (isian boleh dikoreksi admin), tolak → catatan wajib.
create or replace function laporgeodesi.putuskan_aduan(p_id uuid, p_terima boolean, p jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.lg_cek_admin('memverifikasi aduan');
  v_a   laporgeodesi.aduan;
  v_s   record;
  v_pid uuid;
  v_cat text := private.lg_teks(p ->> 'catatan_admin', 1000);
begin
  select * into v_a from laporgeodesi.aduan where id = p_id for update;
  if not found then raise exception 'Aduan tidak ditemukan.'; end if;
  if v_a.status <> 'masuk' then raise exception 'Aduan ini sudah diputus sebelumnya.'; end if;
  if not p_terima then
    if v_cat is null then raise exception 'Tuliskan alasan penolakan (catatan admin).'; end if;
    update laporgeodesi.aduan set status = 'ditolak', catatan_admin = v_cat, diputus_oleh = v_me, diputus_at = now() where id = p_id;
    return null;
  end if;
  select * into v_s from private.lg_sesi(case when p ? 'ujian' then p else to_jsonb(v_a) end);
  insert into laporgeodesi.pelanggaran (mahasiswa_id, tanggal, jenis, ujian, semester, tahun_akademik, mata_kuliah, keterangan,
                                        bukti_url, sumber, aduan_id, dicatat_oleh)
  values (v_a.terlapor_id, coalesce((p ->> 'tanggal')::date, v_a.tanggal_kejadian), coalesce(nullif(p ->> 'jenis', ''), v_a.jenis),
          v_s.ujian, v_s.semester, v_s.tahun_akademik, private.lg_teks(p ->> 'mata_kuliah', 200),
          coalesce(private.lg_teks(p ->> 'keterangan', 1000), left(v_a.kronologi, 1000)), v_a.bukti_url, 'aduan', p_id, v_me)
  returning id into v_pid;
  update laporgeodesi.aduan set status = 'diterima', catatan_admin = v_cat, diputus_oleh = v_me, diputus_at = now() where id = p_id;
  return v_pid;
end $$;

-- ---------------------------------------------------------------- aspirasi
create or replace function laporgeodesi.kirim_aspirasi(p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.lg_cek_boleh();
  v_id uuid;
begin
  if (select count(*) from laporgeodesi.aspirasi a where a.pengirim_id = v_me and a.created_at > now() - interval '24 hours') >= 10 then
    raise exception 'Batas 10 aspirasi per 24 jam tercapai. Silakan coba lagi besok.';
  end if;
  if coalesce(p ->> 'kategori', '') not in ('perkuliahan','sarpras','kemahasiswaan','pelayanan','lain') then raise exception 'Pilih kategori aspirasi.'; end if;
  if private.lg_teks(p ->> 'isi', 4000) is null then raise exception 'Isi aspirasi wajib diisi.'; end if;
  insert into laporgeodesi.aspirasi (kategori, isi, tautan, pengirim_id, sembunyikan_nama)
  values (p ->> 'kategori', private.lg_teks(p ->> 'isi', 4000), private.lg_url(p ->> 'tautan', 'Tautan dokumentasi'), v_me,
          coalesce((p ->> 'sembunyikan_nama')::boolean, false))
  returning id into v_id;
  return v_id;
end $$;

create or replace function laporgeodesi.aspirasi_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_boleh();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', a.id, 'kategori', a.kategori, 'isi', a.isi, 'tautan', a.tautan,
      'sembunyikan_nama', a.sembunyikan_nama, 'status', a.status, 'tanggapan', a.tanggapan, 'ditanggapi_at', a.ditanggapi_at,
      'created_at', a.created_at) order by a.created_at desc)
    from laporgeodesi.aspirasi a where a.pengirim_id = v_me), '[]'::jsonb);
end $$;

-- Semua aspirasi (admin + pejabat). Nama pengirim disembunyikan bila diminta pengirim.
create or replace function laporgeodesi.aspirasi_semua()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.lg_cek_boleh();
  if not private.lg_pembaca_aspirasi() then
    raise exception 'Daftar aspirasi hanya untuk admin Lapor Geodesi dan pejabat departemen.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', a.id, 'kategori', a.kategori, 'isi', a.isi, 'tautan', a.tautan,
      'status', a.status, 'tanggapan', a.tanggapan, 'ditanggapi_at', a.ditanggapi_at, 'ditanggapi_oleh', t.nama,
      'created_at', a.created_at, 'anonim', a.sembunyikan_nama,
      'pengirim', case when a.sembunyikan_nama then null else jsonb_build_object('nama', o.nama,
        'peran', case when m.orang_id is not null then 'Mahasiswa ' || coalesce(m.jenjang, '') || coalesce(' · ' || m.angkatan, '')
                      when d.orang_id is not null then 'Dosen' when g.orang_id is not null then 'Tendik' else 'Pengguna' end,
        'nim', m.nim) end)
      order by (a.status <> 'selesai') desc, a.created_at desc)
    from laporgeodesi.aspirasi a
    join core.orang o on o.id = a.pengirim_id
    left join core.mahasiswa m on m.orang_id = o.id
    left join core.dosen d on d.orang_id = o.id
    left join core.tendik g on g.orang_id = o.id
    left join core.orang t on t.id = a.ditanggapi_oleh), '[]'::jsonb);
end $$;

create or replace function laporgeodesi.tanggapi_aspirasi(p_id uuid, p_status text, p_tanggapan text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_admin('menanggapi aspirasi');
begin
  if p_status not in ('baru','diproses','selesai') then raise exception 'Status tidak valid.'; end if;
  update laporgeodesi.aspirasi set status = p_status, tanggapan = private.lg_teks(p_tanggapan, 4000),
    ditanggapi_oleh = case when private.lg_teks(p_tanggapan, 4000) is null then null else v_me end,
    ditanggapi_at = case when private.lg_teks(p_tanggapan, 4000) is null then null else now() end
  where id = p_id;
  if not found then raise exception 'Aspirasi tidak ditemukan.'; end if;
end $$;

-- Pengirim boleh menarik aspirasinya selama belum ditanggapi.
create or replace function laporgeodesi.hapus_aspirasi(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_boleh();
begin
  delete from laporgeodesi.aspirasi a where a.id = p_id and a.pengirim_id = v_me and a.status = 'baru' and a.tanggapan is null;
  if not found then raise exception 'Aspirasi tidak bisa ditarik (sudah diproses atau bukan milik Anda).'; end if;
end $$;

-- ---------------------------------------------------------------- transparansi nilai
-- Daftar dosen untuk pemilih dosen pengampu.
create or replace function laporgeodesi.daftar_dosen()
returns table (orang_id uuid, kode_dosen text, nama text, nama_gelar text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.lg_cek_boleh();
  return query
  select o.id, d.kode_dosen, o.nama, coalesce(d.nama_gelar, o.nama)
  from core.dosen d join core.orang o on o.id = d.orang_id
  where o.aktif and d.status in ('Aktif','','Tugas Belajar')
  order by o.nama;
end $$;

-- JSON satu pengajuan. p_lihat: 'mahasiswa' (tanpa identitas penanggap) | 'dosen' | 'super'.
create or replace function private.lg_trans_json(t laporgeodesi.transparansi, p_lihat text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', t.id, 'no_lama', t.no_lama, 'nim', t.nim, 'nama', t.nama, 'mk_kode', t.mk_kode, 'mk_nama', t.mk_nama,
    'kelas', t.kelas, 'semester', t.semester, 'tahun_akademik', t.tahun_akademik, 'nilai_awal', t.nilai_awal,
    'hal', t.hal, 'alasan', t.alasan, 'status', t.status, 'nilai_hasil', t.nilai_hasil, 'tanggapan', t.tanggapan,
    'direspon_at', t.direspon_at, 'diajukan_at', t.diajukan_at, 'updated_at', t.updated_at,
    'ada_lampiran', exists (select 1 from laporgeodesi.transparansi_lampiran l where l.transparansi_id = t.id),
    'dosen', (select coalesce(jsonb_agg(jsonb_build_object('urutan', x.urutan, 'id', x.dosen_id,
                'nama', coalesce(dd.nama_gelar, o.nama, x.nama_lama)) order by x.urutan), '[]'::jsonb)
              from laporgeodesi.transparansi_dosen x left join core.orang o on o.id = x.dosen_id
              left join core.dosen dd on dd.orang_id = x.dosen_id where x.transparansi_id = t.id),
    'direspon_oleh', case when p_lihat = 'mahasiswa' then null
                          else (select jsonb_build_object('id', o.id, 'nama', coalesce(dd.nama_gelar, o.nama))
                                from core.orang o left join core.dosen dd on dd.orang_id = o.id where o.id = t.direspon_oleh) end)
$$;
revoke all on function private.lg_trans_json(laporgeodesi.transparansi, text) from public, anon, authenticated;

-- Ajukan / ubah pengajuan (mahasiswa). Hanya saat masa buka; ubah hanya selama status diajukan. Maks 3 aktif.
create or replace function laporgeodesi.ajukan_transparansi(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me   uuid := private.lg_cek_boleh();
  v_m    core.mahasiswa;
  v_nama text;
  v_masa laporgeodesi.masa_transparansi;
  v_mk   laporgeodesi.mata_kuliah;
  v_id   uuid := p_id;
  v_dsn  uuid[];
  i      int;
begin
  select * into v_m from core.mahasiswa where orang_id = v_me;
  if not found then raise exception 'Pengajuan transparansi nilai hanya untuk mahasiswa.' using errcode = '42501'; end if;
  select nama into v_nama from core.orang where id = v_me;
  select * into v_masa from laporgeodesi.masa_transparansi where id;
  if not coalesce(v_masa.buka, false) then raise exception 'Masa pengajuan transparansi nilai sedang ditutup.'; end if;
  select * into v_mk from laporgeodesi.mata_kuliah where id = nullif(p ->> 'mk_id', '')::bigint and aktif;
  if not found then raise exception 'Pilih mata kuliah dari daftar.'; end if;
  if coalesce(p ->> 'kelas', '') not in ('A','B','C','IUP') then raise exception 'Pilih kelas.'; end if;
  if coalesce(p ->> 'nilai_awal', '') not in ('B+','B','B-','B/C','C+','C','C-','C/D','D+','D','E','T') then
    raise exception 'Pilih nilai saat ini (A, A-, dan A/B tidak dapat diajukan).';
  end if;
  if private.lg_teks(p ->> 'hal', 2000) is null or private.lg_teks(p ->> 'alasan', 4000) is null then
    raise exception 'Hal yang dikonfirmasi dan alasan wajib diisi.';
  end if;
  select array_agg(distinct x::uuid) into v_dsn from jsonb_array_elements_text(coalesce(p -> 'dosen', '[]'::jsonb)) x where x <> '';
  if coalesce(array_length(v_dsn, 1), 0) = 0 then raise exception 'Pilih minimal satu dosen pengampu.'; end if;
  if array_length(v_dsn, 1) > 3 then raise exception 'Maksimal 3 dosen pengampu.'; end if;
  if (select count(*) from core.dosen d where d.orang_id = any(v_dsn)) <> array_length(v_dsn, 1) then raise exception 'Dosen pengampu tidak dikenal.'; end if;

  if v_id is null then
    if (select count(*) from laporgeodesi.transparansi t where t.mahasiswa_id = v_me and t.status = 'diajukan') >= 3 then
      raise exception 'Anda sudah memiliki 3 pengajuan yang belum ditanggapi. Tunggu hingga ditanggapi terlebih dahulu.';
    end if;
    if exists (select 1 from laporgeodesi.transparansi t where t.mahasiswa_id = v_me and t.status = 'diajukan'
               and t.mk_nama = v_mk.nama and t.semester = v_masa.semester and t.tahun_akademik = v_masa.tahun_akademik) then
      raise exception 'Pengajuan untuk mata kuliah ini masih menunggu tanggapan.';
    end if;
    insert into laporgeodesi.transparansi (mahasiswa_id, nim, nama, mk_kode, mk_nama, kelas, semester, tahun_akademik,
                                           nilai_awal, hal, alasan)
    values (v_me, v_m.nim, v_nama, v_mk.kode, v_mk.nama, p ->> 'kelas', v_masa.semester, v_masa.tahun_akademik,
            p ->> 'nilai_awal', private.lg_teks(p ->> 'hal', 2000), private.lg_teks(p ->> 'alasan', 4000))
    returning id into v_id;
  else
    update laporgeodesi.transparansi t set mk_kode = v_mk.kode, mk_nama = v_mk.nama, kelas = p ->> 'kelas',
      nilai_awal = p ->> 'nilai_awal', hal = private.lg_teks(p ->> 'hal', 2000), alasan = private.lg_teks(p ->> 'alasan', 4000)
    where t.id = v_id and t.mahasiswa_id = v_me and t.status = 'diajukan';
    if not found then raise exception 'Pengajuan tidak bisa diubah (sudah ditanggapi atau bukan milik Anda).'; end if;
    delete from laporgeodesi.transparansi_dosen where transparansi_id = v_id;
  end if;
  for i in 1 .. array_length(v_dsn, 1) loop
    insert into laporgeodesi.transparansi_dosen (transparansi_id, urutan, dosen_id) values (v_id, i, v_dsn[i]);
  end loop;
  return v_id;
end $$;

create or replace function laporgeodesi.hapus_transparansi(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_boleh();
begin
  delete from laporgeodesi.transparansi t where t.id = p_id and t.mahasiswa_id = v_me and t.status = 'diajukan';
  if not found then raise exception 'Pengajuan tidak bisa dihapus (sudah ditanggapi atau bukan milik Anda).'; end if;
end $$;

-- Pengajuan saya (mahasiswa) — tanpa identitas dosen yang menanggapi.
create or replace function laporgeodesi.transparansi_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_boleh();
begin
  return coalesce((select jsonb_agg(private.lg_trans_json(t, 'mahasiswa') order by t.diajukan_at desc)
                   from laporgeodesi.transparansi t where t.mahasiswa_id = v_me), '[]'::jsonb);
end $$;

-- Pengajuan yang ditujukan ke saya (dosen). bisa_tanggapi: belum ditanggapi, atau saya penanggapnya (boleh revisi).
create or replace function laporgeodesi.transparansi_masuk()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_boleh();
begin
  return coalesce((
    select jsonb_agg(private.lg_trans_json(t, 'dosen')
             || jsonb_build_object('bisa_tanggapi', t.status = 'diajukan' or t.direspon_oleh = v_me)
             order by (t.status = 'diajukan') desc, t.diajukan_at desc)
    from laporgeodesi.transparansi t
    where exists (select 1 from laporgeodesi.transparansi_dosen x where x.transparansi_id = t.id and x.dosen_id = v_me)), '[]'::jsonb);
end $$;

-- Semua pengajuan (superadmin).
create or replace function laporgeodesi.transparansi_semua()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.lg_cek_boleh();
  if not private.is_superadmin() then raise exception 'Hanya superadmin yang dapat melihat semua pengajuan transparansi.' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.lg_trans_json(t, 'super') order by t.diajukan_at desc)
                   from laporgeodesi.transparansi t), '[]'::jsonb);
end $$;

-- Lampiran gambar (mahasiswa pemilik, dosen tujuan, superadmin).
create or replace function laporgeodesi.lampiran_transparansi(p_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.lg_cek_boleh();
begin
  if not (private.is_superadmin()
          or exists (select 1 from laporgeodesi.transparansi t where t.id = p_id and t.mahasiswa_id = v_me)
          or exists (select 1 from laporgeodesi.transparansi_dosen x where x.transparansi_id = p_id and x.dosen_id = v_me)) then
    raise exception 'Anda tidak memiliki akses ke lampiran ini.' using errcode = '42501';
  end if;
  return (select l.data_url from laporgeodesi.transparansi_lampiran l where l.transparansi_id = p_id);
end $$;

-- Tanggapi (dosen tujuan). Dosen pertama yang menanggapi mengunci pengajuan; ia (atau superadmin) boleh merevisi.
-- p = {nilai_hasil, tanggapan, lampiran: data URL | "" (hapus) | null (tetap)}
create or replace function laporgeodesi.tanggapi_transparansi(p_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me  uuid := private.lg_cek_boleh();
  v_t   laporgeodesi.transparansi;
  v_nm  text;
begin
  select * into v_t from laporgeodesi.transparansi where id = p_id for update;
  if not found then raise exception 'Pengajuan tidak ditemukan.'; end if;
  if not (exists (select 1 from laporgeodesi.transparansi_dosen x where x.transparansi_id = p_id and x.dosen_id = v_me)
          or private.is_superadmin()) then
    raise exception 'Pengajuan ini tidak ditujukan kepada Anda.' using errcode = '42501';
  end if;
  if v_t.status = 'dikonfirmasi' and v_t.direspon_oleh is distinct from v_me and not private.is_superadmin() then
    select coalesce(d.nama_gelar, o.nama) into v_nm from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = v_t.direspon_oleh;
    raise exception 'Pengajuan ini sudah ditanggapi oleh % — tidak perlu ditanggapi lagi.', coalesce(v_nm, 'dosen lain');
  end if;
  if coalesce(p ->> 'nilai_hasil', '') not in ('A','A-','A/B','B+','B','B-','B/C','C+','C','C-','C/D','D+','D','E','T') then
    raise exception 'Pilih nilai akhir setelah konfirmasi.';
  end if;
  if private.lg_teks(p ->> 'tanggapan', 6000) is null then raise exception 'Tuliskan alasan/penjelasan keputusan.'; end if;
  update laporgeodesi.transparansi set status = 'dikonfirmasi', nilai_hasil = p ->> 'nilai_hasil',
    tanggapan = private.lg_teks(p ->> 'tanggapan', 6000),
    direspon_oleh = case when v_t.direspon_oleh is null or not private.is_superadmin() then v_me else v_t.direspon_oleh end,
    direspon_at = coalesce(case when v_t.status = 'dikonfirmasi' then v_t.direspon_at end, now())
  where id = p_id returning * into v_t;
  if p ? 'lampiran' and p ->> 'lampiran' is not null then
    delete from laporgeodesi.transparansi_lampiran where transparansi_id = p_id;
    if p ->> 'lampiran' <> '' then
      begin
        insert into laporgeodesi.transparansi_lampiran (transparansi_id, data_url) values (p_id, p ->> 'lampiran');
      exception when check_violation then raise exception 'Gambar terlalu besar atau format tidak didukung (JPEG/PNG/WebP, ≤ 60 KB).';
      end;
    end if;
  end if;
  return private.lg_trans_json(v_t, 'dosen');
end $$;

-- Buka / tutup masa transparansi (superadmin).
create or replace function laporgeodesi.atur_masa_transparansi(p_buka boolean, p_semester text, p_tahun smallint, p_catatan text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v laporgeodesi.masa_transparansi;
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin yang dapat membuka/menutup masa transparansi.' using errcode = '42501'; end if;
  if p_semester not in ('Gasal','Genap') or p_tahun not between 2015 and 2100 then raise exception 'Semester / tahun akademik tidak valid.'; end if;
  update laporgeodesi.masa_transparansi set buka = coalesce(p_buka, false), semester = p_semester, tahun_akademik = p_tahun,
    catatan = private.lg_teks(p_catatan, 500), diubah_oleh = private.orang_saya(), updated_at = now()
  where id returning * into v;
  return to_jsonb(v);
end $$;

-- Mata kuliah (superadmin): tambah / ubah / nonaktifkan.
create or replace function laporgeodesi.simpan_mata_kuliah(p_id bigint, p jsonb)
returns bigint language plpgsql security definer set search_path = '' as $$
declare v_id bigint := p_id;
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin yang dapat mengelola daftar mata kuliah.' using errcode = '42501'; end if;
  if private.lg_teks(p ->> 'nama', 200) is null then raise exception 'Nama MK wajib diisi.'; end if;
  begin
    if v_id is null then
      insert into laporgeodesi.mata_kuliah (kode, nama, sks, jenjang, aktif)
      values (nullif(upper(btrim(p ->> 'kode')), ''), private.lg_teks(p ->> 'nama', 200), nullif(p ->> 'sks', '')::smallint,
              coalesce(nullif(p ->> 'jenjang', ''), 'S1'), coalesce((p ->> 'aktif')::boolean, true))
      returning id into v_id;
    else
      update laporgeodesi.mata_kuliah set kode = nullif(upper(btrim(p ->> 'kode')), ''), nama = private.lg_teks(p ->> 'nama', 200),
        sks = nullif(p ->> 'sks', '')::smallint, jenjang = coalesce(nullif(p ->> 'jenjang', ''), 'S1'),
        aktif = coalesce((p ->> 'aktif')::boolean, true)
      where id = v_id;
      if not found then raise exception 'MK tidak ditemukan.'; end if;
    end if;
  exception
    when unique_violation then raise exception 'Kode & nama MK ini sudah ada.';
    when check_violation then raise exception 'Kode MK tidak valid (contoh: TKD211201).';
  end;
  return v_id;
end $$;

-- ---------------------------------------------------------------- grant RPC
grant execute on function laporgeodesi.saya(), laporgeodesi.cari_mahasiswa(text), laporgeodesi.cocokkan_mahasiswa(text[]),
  laporgeodesi.data_pelanggaran(), laporgeodesi.simpan_pelanggaran_batch(jsonb), laporgeodesi.ubah_pelanggaran(uuid, jsonb, timestamptz),
  laporgeodesi.hapus_pelanggaran(uuid), laporgeodesi.kirim_aduan(jsonb), laporgeodesi.aduan_saya(), laporgeodesi.aduan_masuk(),
  laporgeodesi.putuskan_aduan(uuid, boolean, jsonb), laporgeodesi.kirim_aspirasi(jsonb), laporgeodesi.aspirasi_saya(),
  laporgeodesi.aspirasi_semua(), laporgeodesi.tanggapi_aspirasi(uuid, text, text), laporgeodesi.hapus_aspirasi(uuid),
  laporgeodesi.daftar_dosen(), laporgeodesi.ajukan_transparansi(uuid, jsonb), laporgeodesi.hapus_transparansi(uuid),
  laporgeodesi.transparansi_saya(), laporgeodesi.transparansi_masuk(), laporgeodesi.transparansi_semua(),
  laporgeodesi.lampiran_transparansi(uuid), laporgeodesi.tanggapi_transparansi(uuid, jsonb),
  laporgeodesi.atur_masa_transparansi(boolean, text, smallint, text), laporgeodesi.simpan_mata_kuliah(bigint, jsonb)
  to authenticated;

notify pgrst, 'reload schema';
