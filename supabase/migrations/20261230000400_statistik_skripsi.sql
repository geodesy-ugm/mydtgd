-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS - Dashboard Eksekutif: Statistik Skripsi (30 Des 2026)
-- Pengganti tabel rekap di "Statistik Ujian Skripsi Per Tahun.xlsx" (lembar Tahun 2026, baris 99-160).
--
-- Satu baris = satu mahasiswa yang ujian skripsi (seminar akhir); setiap mahasiswa dihitung SATU kali.
-- Sumber:
--   1. SIPINTAS (utama): skripsi yang seminar akhirnya bertanggal. Nama, angkatan, pembimbing, penguji, tanggal, dan
--      judul dibaca langsung, tidak disalin. Ujian ulang -> percobaan terakhir. Skripsi batal tidak dihitung.
--   2. Arsip Excel (sipintas.ss_arsip): tahun-tahun sebelum SIPINTAS. Bila mahasiswanya sudah punya seminar akhir di
--      SIPINTAS, baris arsipnya tidak dihitung lagi; isinya hanya dikirim sebagai pembanding (kunci "x").
-- Yang tidak ada di SIPINTAS, jadi disimpan di sini:
--   * Lab/KBK per skripsi (ss_kbk). Bila belum diisi: dari arsip, lalu perkiraan menurut lab pembimbing.
--   * Jumlah mahasiswa per angkatan (ss_angkatan), penyebut persentase dan "belum ujian".
--   * Rekap tahun yang tidak punya daftar nama (ss_rekap; tahun 2021).
-- Semua tabel dan grafik dihitung di browser dari baris-baris ini.
--
-- Akses: HANYA superadmin (baca dan tulis), diperiksa di private.ss_cek(). Bila kelak dibuka untuk pejabat,
--   cukup ubah fungsi itu. Tabel memakai RLS tanpa grant; semua lewat RPC sipintas.ss_*.
--
-- Jalankan SETELAH 20261230000300_beban_mengajar.sql. Aman dijalankan ulang. Tidak perlu mengubah Exposed schemas.
-- Uji: supabase/tests/33_uji_statistik_skripsi.sql (lihat db_statistik_skripsi.sh).
-- =====================================================================

do $$ begin
  if to_regproc('private.bm_urut_dosen') is null then raise exception 'Jalankan dulu migrations/20261230000300_beban_mengajar.sql.'; end if;
end $$;

-- ---------------------------------------------------------------- 1. tabel
create table if not exists sipintas.ss_arsip (
  id               uuid primary key default gen_random_uuid(),
  tahun            smallint not null check (tahun between 2000 and 2100),
  no_urut          smallint not null check (no_urut > 0),
  bulan            smallint check (bulan between 1 and 12),
  tanggal          date,
  nama             text not null check (length(nama) between 1 and 200),
  angkatan         smallint not null check (angkatan between 2000 and 2100),
  kbk              text check (kbk in ('SP','HID','GGGF','FPJ','GIIG')),
  pembimbing_id    uuid references core.orang(id),
  pembimbing_kode  text check (length(pembimbing_kode) <= 40),
  penguji1_id      uuid references core.orang(id),
  penguji1_kode    text check (length(penguji1_kode) <= 40),
  penguji2_id      uuid references core.orang(id),
  penguji2_kode    text check (length(penguji2_kode) <= 40),
  judul            text check (length(judul) <= 600),
  tugas_akhir_id   uuid references sipintas.tugas_akhir(id) on delete set null,
  catatan          text check (length(catatan) <= 300),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (tahun, no_urut)
);
create index if not exists ss_arsip_ta_idx on sipintas.ss_arsip (tugas_akhir_id);
comment on table sipintas.ss_arsip is 'Daftar ujian skripsi dari Excel (satu baris per nomor urut per lembar tahun). Tidak dihitung bila mahasiswanya sudah punya seminar akhir di SIPINTAS.';
comment on column sipintas.ss_arsip.tahun is 'Tahun statistik = lembar Excel. Bisa berbeda dengan tanggal (ujian 2 Jan 2025 dicatat di lembar 2024).';
comment on column sipintas.ss_arsip.bulan is 'Bulan statistik; kosong bila tidak tercatat (sebagian besar 2022).';
comment on column sipintas.ss_arsip.pembimbing_kode is 'Kode seperti di Excel; dipakai bila orangnya tidak ada di Pengguna & Akses (pembimbing_id kosong).';

create table if not exists sipintas.ss_kbk (
  tugas_akhir_id  uuid primary key references sipintas.tugas_akhir(id) on delete cascade,
  kbk             text not null check (kbk in ('SP','HID','GGGF','FPJ','GIIG')),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
comment on table sipintas.ss_kbk is 'Lab/KBK skripsi yang ditetapkan di Statistik Skripsi. Tabel terpisah agar tugas_akhir tidak ikut berubah.';

create table if not exists sipintas.ss_angkatan (
  angkatan    smallint primary key check (angkatan between 2000 and 2100),
  jumlah      smallint not null check (jumlah between 1 and 2000),
  catatan     text check (length(catatan) <= 200),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table sipintas.ss_angkatan is 'Jumlah mahasiswa S1 per angkatan (sudah dikurangi yang keluar/pindah), penyebut persentase sudah ujian.';

create table if not exists sipintas.ss_rekap (
  tahun       smallint not null check (tahun between 2000 and 2100),
  angkatan    smallint not null check (angkatan between 2000 and 2100),
  jumlah      smallint not null check (jumlah > 0),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  primary key (tahun, angkatan)
);
comment on table sipintas.ss_rekap is 'Jumlah ujian per angkatan untuk tahun yang tidak punya daftar nama (2021).';

do $$
declare t text;
begin
  foreach t in array array['ss_arsip','ss_kbk','ss_angkatan','ss_rekap'] loop
    execute format('alter table sipintas.%I enable row level security', t);
    execute format('revoke all on sipintas.%I from public, anon, authenticated', t);
    execute format('drop trigger if exists trg_upd on sipintas.%I', t);
    execute format('create trigger trg_upd before update on sipintas.%I for each row execute function private.set_updated_at()', t);
    execute format('drop trigger if exists trg_audit on sipintas.%I', t);
  end loop;
end $$;
create trigger trg_audit after insert or update or delete on sipintas.ss_arsip for each row execute function private.catat_audit();
create trigger trg_audit after insert or update or delete on sipintas.ss_kbk for each row execute function private.catat_audit('tugas_akhir_id');
create trigger trg_audit after insert or update or delete on sipintas.ss_angkatan for each row execute function private.catat_audit('angkatan');
create trigger trg_audit after insert or update or delete on sipintas.ss_rekap for each row execute function private.catat_audit('tahun');

-- ---------------------------------------------------------------- 2. fungsi bantu
-- Satu-satunya pintu akses fitur ini.
create or replace function private.ss_cek()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or not coalesce(private.is_superadmin(), false) then
    raise exception 'Statistik Skripsi hanya untuk superadmin.' using errcode = '42501';
  end if;
end $$;

-- Nama untuk mencocokkan arsip dengan SIPINTAS: huruf kecil tanpa tanda baca, spasi tunggal.
create or replace function private.ss_kunci(p_nama text)
returns text language sql immutable set search_path = '' as $$
  select btrim(regexp_replace(regexp_replace(lower(coalesce(p_nama, '')), '[^a-z ]', '', 'g'), ' +', ' ', 'g'))
$$;

-- Lab dosen (core.dosen.lab) -> kode Lab/KBK di Excel. Dipakai sebagai perkiraan bila KBK skripsi belum diisi.
create or replace function private.ss_kbk_lab(p_lab text)
returns text language sql immutable set search_path = '' as $$
  select case
    when p_lab ilike '%hidrografi%' then 'HID'
    when p_lab ilike '%keteknikan%' then 'SP'
    when p_lab ilike '%geometri%' or p_lab ilike '%fisis%' then 'GGGF'
    when p_lab ilike '%fotogrametri%' or p_lab ilike '%penginderaan%' then 'FPJ'
    when p_lab ilike '%kadaster%' or p_lab ilike '%geoinformatika%' then 'GIIG'
  end
$$;

-- Kode dosen arsip yang belum punya id -> id orang bila dosennya kelak ditambahkan di Pengguna & Akses dengan kode itu, selain itu 'x:KODE'.
create or replace function private.ss_orang(p_kode text)
returns text language sql stable set search_path = '' as $$
  select coalesce((select d.orang_id::text from core.dosen d where d.kode_dosen = p_kode), 'x:' || p_kode)
$$;

-- ---------------------------------------------------------------- 3. RPC baca
-- baris: id, s (sipintas|arsip), n nama, a angkatan, t tanggal, th tahun, bl bulan, j judul,
--        pb/p1/p2 id orang, atau 'x:KODE' bila orangnya tidak ada di Pengguna & Akses,
--        k Lab/KBK (kosong = belum diisi), kp perkiraan dari lab pembimbing, no nomor urut arsip,
--        x isi arsip Excel untuk mahasiswa yang datanya sekarang dibaca dari SIPINTAS (pembanding).
create or replace function sipintas.ss_data()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform private.ss_cek();
  with ta as (
    select t.id, o.nama, private.ss_kunci(o.nama) as kunci, coalesce(m.angkatan, 2000 + left(m.nim, 2)::int) as angkatan,
           coalesce(nullif(btrim(t.judul_akhir), ''), t.judul_proposal) as judul, u.id as ujian_id, u.tanggal
    from sipintas.tugas_akhir t
    join core.mahasiswa m on m.orang_id = t.mahasiswa_id
    join core.orang o on o.id = t.mahasiswa_id
    left join lateral (select y.id, y.tanggal from sipintas.ujian y
                       where y.tugas_akhir_id = t.id and y.tahap = 'akhir' and y.status <> 'dibatalkan' and y.tanggal is not null
                       order by y.percobaan desc, y.tanggal desc limit 1) u on true
    where t.jenis = 'skripsi' and t.status <> 'batal'
  ), taut as (   -- arsip + skripsi SIPINTAS-nya: tautan tersimpan, atau nama sama dan angkatan berdekatan
    select a.*, coalesce(a.tugas_akhir_id, c.id) as ta_id,
           coalesce(a.pembimbing_id::text, private.ss_orang(a.pembimbing_kode)) as pb,
           coalesce(a.penguji1_id::text, private.ss_orang(a.penguji1_kode)) as p1,
           coalesce(a.penguji2_id::text, private.ss_orang(a.penguji2_kode)) as p2
    from sipintas.ss_arsip a
    left join lateral (select ta.id from ta where a.tugas_akhir_id is null and ta.kunci = private.ss_kunci(a.nama)
                         and abs(ta.angkatan - a.angkatan) <= 1 limit 1) c on true
  ), baris as (
    select ta.id, 'sipintas' as s, ta.nama, ta.angkatan, ta.tanggal, extract(year from ta.tanggal)::int as tahun, extract(month from ta.tanggal)::int as bulan,
           ta.judul, coalesce(ke.orang_id, pb.orang_id)::text as pb, g1.orang_id::text as p1, g2.orang_id::text as p2,
           coalesce(k.kbk, a.kbk) as kbk, null::int as no_urut,
           case when a.id is not null then jsonb_build_object('th', a.tahun, 'bl', a.bulan, 't', a.tanggal, 'a', a.angkatan, 'pb', a.pb, 'p1', a.p1, 'p2', a.p2) end as excel
    from ta
    left join sipintas.ss_kbk k on k.tugas_akhir_id = ta.id
    left join lateral (select y.* from taut y where y.ta_id = ta.id order by y.tahun desc, y.no_urut desc limit 1) a on true
    left join sipintas.penguji ke on ke.ujian_id = ta.ujian_id and ke.peran = 'ketua'      -- Ketua Sidang skripsi = pembimbing utama
    left join sipintas.pembimbing pb on pb.tugas_akhir_id = ta.id and pb.urutan = 1
    left join sipintas.penguji g1 on g1.ujian_id = ta.ujian_id and g1.peran = 'penguji1'
    left join sipintas.penguji g2 on g2.ujian_id = ta.ujian_id and g2.peran = 'penguji2'
    where ta.ujian_id is not null
    union all
    select a.id, 'arsip', a.nama, a.angkatan, a.tanggal, a.tahun, a.bulan, a.judul, a.pb, a.p1, a.p2, a.kbk, a.no_urut, null
    from taut a where not exists (select 1 from ta where ta.id = a.ta_id and ta.ujian_id is not null)
  ), orangnya as (
    select o.id, d.kode_dosen as kode, o.nama, coalesce(d.nama_gelar, g.nama_gelar, o.nama) as gelar,
           case when d.orang_id is null then 'Eksternal' else coalesce(nullif(d.status, ''), 'Aktif') end as status,
           private.ss_kbk_lab(d.lab) as kbk, private.bm_urut_dosen(d.nip) as urut
    from core.orang o left join core.dosen d on d.orang_id = o.id left join core.tamu g on g.orang_id = o.id
    where (d.orang_id is not null and o.aktif)
       or o.id::text in (select unnest(array[b.pb, b.p1, b.p2]) from baris b)
  )
  select jsonb_build_object(
    'dibuat', now(), 'hari_ini', (now() at time zone 'Asia/Jakarta')::date,
    'baris', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', b.id, 's', b.s, 'n', b.nama, 'a', b.angkatan, 't', b.tanggal, 'th', b.tahun, 'bl', b.bulan,
                         'j', b.judul, 'pb', b.pb, 'p1', b.p1, 'p2', b.p2, 'k', b.kbk, 'kp', case when b.kbk is null then w.kbk end, 'no', b.no_urut, 'x', b.excel))
                         order by b.tahun, b.bulan nulls first, b.tanggal nulls last, b.no_urut, b.nama)
                       from baris b left join orangnya w on w.id::text = b.pb), '[]'),
    'angkatan', coalesce((select jsonb_agg(jsonb_build_object('a', g.angkatan, 'n', g.jumlah, 'c', g.catatan) order by g.angkatan) from sipintas.ss_angkatan g), '[]'),
    'rekap', coalesce((select jsonb_agg(jsonb_build_object('th', r.tahun, 'a', r.angkatan, 'n', r.jumlah) order by r.tahun, r.angkatan) from sipintas.ss_rekap r), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'kode', w.kode, 'nama', w.nama, 'gelar', w.gelar, 'status', w.status) order by w.urut, w.nama) from orangnya w), '[]')
  ) into v;
  return v;
end $$;
comment on function sipintas.ss_data() is 'Semua baris ujian skripsi (SIPINTAS + arsip Excel) untuk Statistik Skripsi; superadmin. Tanpa nilai.';

-- ---------------------------------------------------------------- 4. RPC tulis
-- Tetapkan Lab/KBK satu baris (id skripsi SIPINTAS atau id arsip). Kosong = kembali ke arsip/perkiraan.
create or replace function sipintas.ss_atur_kbk(p_id uuid, p_kbk text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v text := nullif(upper(btrim(coalesce(p_kbk, ''))), '');
begin
  perform private.ss_cek();
  if v is not null and v not in ('SP','HID','GGGF','FPJ','GIIG') then
    raise exception 'Lab/KBK harus SP, HID, GGGF, FPJ, atau GIIG.' using errcode = '22023';
  end if;
  if exists (select 1 from sipintas.tugas_akhir t where t.id = p_id and t.jenis = 'skripsi') then
    if v is null then
      delete from sipintas.ss_kbk where tugas_akhir_id = p_id;
    else
      insert into sipintas.ss_kbk (tugas_akhir_id, kbk) values (p_id, v)
      on conflict (tugas_akhir_id) do update set kbk = excluded.kbk where sipintas.ss_kbk.kbk is distinct from excluded.kbk;
    end if;
  else
    update sipintas.ss_arsip set kbk = v where id = p_id;
    if not found then raise exception 'Data ujian tidak ditemukan. Muat ulang data.' using errcode = 'P0002'; end if;
  end if;
end $$;

-- Simpan jumlah mahasiswa per angkatan sekaligus. p = [{a: 2022, n: 135 | null (hapus), c: catatan}]. Semua atau tidak sama sekali.
create or replace function sipintas.ss_atur_angkatan(p jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare b jsonb; v_a int; v_n int; n int := 0;
begin
  perform private.ss_cek();
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) not between 1 and 60 then raise exception 'Tidak ada perubahan.' using errcode = '22023'; end if;
  for b in select x from jsonb_array_elements(p) x loop
    if coalesce(b ->> 'a', '') !~ '^20[0-9]{2}$' then raise exception 'Angkatan harus 4 angka, misalnya 2023.' using errcode = '22023'; end if;
    v_a := (b ->> 'a')::int;
    if nullif(btrim(coalesce(b ->> 'n', '')), '') is null then
      delete from sipintas.ss_angkatan where angkatan = v_a;
    else
      if (b ->> 'n') !~ '^[0-9]{1,4}$' or (b ->> 'n')::int not between 1 and 2000 then
        raise exception 'Jumlah mahasiswa angkatan % harus angka 1-2000.', v_a using errcode = '22023';
      end if;
      v_n := (b ->> 'n')::int;
      insert into sipintas.ss_angkatan (angkatan, jumlah, catatan) values (v_a, v_n, private.sp_teks(b ->> 'c', 200))
      on conflict (angkatan) do update set jumlah = excluded.jumlah, catatan = excluded.catatan
        where (sipintas.ss_angkatan.jumlah, sipintas.ss_angkatan.catatan) is distinct from (excluded.jumlah, excluded.catatan);
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- 5. grant
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'sipintas' and p.proname like 'ss\_%' loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'ss\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
