-- =====================================================================
-- SIPINTAS Kemah Kerja - Monitoring Progress dan presensi (28 Des 2026)
-- Jalankan SETELAH 20261227000100_kk_peta_dosen.sql. Aman dijalankan ulang.
-- File ini murni ASCII.
--
-- Menggantikan spreadsheet "Progres Harian KK":
--   kk_jadwal    tanggal mulai-selesai tiap shift (diatur admin KK)
--   kk_presensi  satu baris per mahasiswa per tanggal, evaluasi malam (H/T/S/I/A)
--   kk_kerangka  Shift 1: kerangka kontrol horizontal & vertikal (kolom U-AO)
--   kk_detil     Shift 2: titik detil, perkiraan selesai, titik poligon terpakai
--   kk_plot      Shift 3: titik detil yang sudah diplot
--   kk_uji_peta  Shift 3: hasil uji peta dan kelompok penguji
-- Progres dicatat PER TANGGAL dan angkanya KUMULATIF sampai tanggal itu: riwayatnya bisa ditelusuri,
-- catatan terbaru = keadaan sekarang.
--
-- Aturan (Calvin, 27 Des 2026):
--   Melihat  : seluruh dosen aktif, admin/pemantau KK, superadmin (private.kk_boleh_peta).
--   Mengisi progres kelompok K pada tanggal T: dosen pembimbing (penilai) kelompok K di shift yang
--     bertugas pada tanggal T. Ia boleh melanjutkan pekerjaan shift sebelumnya yang belum selesai
--     (mis. detil di hari Shift 3). Ia tidak bisa mengisi pekerjaan shift sesudahnya, kelompok lain,
--     tanggal shift lain, atau tanggal yang belum berlangsung.
--   Presensi tanggal T: dosen mana pun yang bertugas di shift tanggal T, untuk seluruh kelompok.
--   Admin KK & superadmin: semua kelompok, semua tanggal dalam jadwal.
--   Periode dikunci: tidak ada yang bisa diubah.
-- Penjagaannya di server: tabel progres & presensi hanya dibaca dan ditulis lewat RPC di bawah.
-- =====================================================================

-- ---------------------------------------------------------------- 1. rumus (dipakai kolom terhitung)
-- % pengukuran = rerata % titik poligon dan % titik cabang; tanpa titik cabang = % titik poligon saja
create or replace function private.kk_persen_ukur(p_poligon int, p_cabang int, p_poligon_ukur int, p_cabang_ukur int)
returns numeric language sql immutable set search_path = '' as $$
  select case when p_poligon > 0 then round(100 * case
           when p_cabang > 0 then (coalesce(p_poligon_ukur, 0)::numeric / p_poligon + coalesce(p_cabang_ukur, 0)::numeric / p_cabang) / 2
           else coalesce(p_poligon_ukur, 0)::numeric / p_poligon end, 2) end
$$;

-- % plotting = titik terplot / titik detil terbaru. least() mengabaikan null, jadi null harus disaring dulu.
create or replace function private.kk_persen_plot(p_plot int, p_detil int)
returns numeric language sql immutable set search_path = '' as $$
  select case when p_detil > 0 and p_plot is not null then least(100, round(100.0 * p_plot / p_detil, 2)) end
$$;

-- ---------------------------------------------------------------- 2. tabel
create table if not exists sipintas.kk_jadwal (
  periode_id  uuid not null references sipintas.kk_periode(id) on delete cascade,
  shift       smallint not null check (shift between 1 and 3),
  mulai       date not null,
  selesai     date not null,
  updated_at  timestamptz not null default now(),
  primary key (periode_id, shift),
  check (selesai >= mulai and selesai - mulai <= 30)
);
comment on table sipintas.kk_jadwal is 'Tanggal tiap shift KK. Menentukan dosen shift mana yang bertugas pada suatu tanggal.';

create table if not exists sipintas.kk_presensi (
  periode_id    uuid not null references sipintas.kk_periode(id) on delete cascade,
  mahasiswa_id  uuid not null references core.orang(id),
  tanggal       date not null,
  status        text not null check (status in ('H','T','S','I','A')),
  diisi_oleh    uuid references core.orang(id),
  updated_at    timestamptz not null default now(),
  primary key (periode_id, tanggal, mahasiswa_id)
);
create index if not exists kk_presensi_mhs on sipintas.kk_presensi (mahasiswa_id);
comment on table sipintas.kk_presensi is 'Presensi evaluasi malam: H hadir tepat waktu, T terlambat, S sakit, I izin, A tanpa keterangan. Melekat pada mahasiswa, bukan kelompok, sehingga tetap ada bila ia dipindah kelompok.';

create table if not exists sipintas.kk_kerangka (
  kelompok_id    uuid not null references sipintas.kk_kelompok(id) on delete cascade,
  tanggal        date not null,
  titik_poligon  smallint not null check (titik_poligon between 1 and 200),
  titik_cabang   smallint check (titik_cabang between 0 and 200),
  kkh_poligon    smallint check (kkh_poligon >= 0),
  kkh_cabang     smallint check (kkh_cabang >= 0),
  fs             numeric(10,3),                               -- salah penutup sudut (detik)
  fs_toleransi   numeric(10,3) check (fs_toleransi > 0),      -- lazimnya i" x akar(jumlah titik)
  fl             numeric(12,2) check (fl > 0),                -- ketelitian linier 1 : fl
  kkv_poligon    smallint check (kkv_poligon >= 0),
  kkv_cabang     smallint check (kkv_cabang >= 0),
  dh_pergi       numeric(10,3),                               -- mm
  dh_pulang      numeric(10,3),                               -- mm
  dh_toleransi   numeric(10,3) check (dh_toleransi > 0),      -- 12 mm x akar(D km)
  persen_kkh     numeric(5,2) generated always as (private.kk_persen_ukur(titik_poligon, titik_cabang, kkh_poligon, kkh_cabang)) stored,
  persen_kkv     numeric(5,2) generated always as (private.kk_persen_ukur(titik_poligon, titik_cabang, kkv_poligon, kkv_cabang)) stored,
  fs_ok          boolean generated always as (abs(fs) < fs_toleransi) stored,
  fl_ok          boolean generated always as (fl > 10000) stored,
  dh_rerata      numeric(10,3) generated always as ((dh_pergi - dh_pulang) / 2) stored,   -- arah pulang berlawanan
  dh_ok          boolean generated always as (abs((dh_pergi - dh_pulang) / 2) < dh_toleransi) stored,
  catatan        text check (length(catatan) <= 500),
  diisi_oleh     uuid references core.orang(id),
  updated_at     timestamptz not null default now(),
  primary key (kelompok_id, tanggal),
  check (kkh_poligon <= titik_poligon and kkv_poligon <= titik_poligon),
  check (kkh_cabang <= coalesce(titik_cabang, 0) and kkv_cabang <= coalesce(titik_cabang, 0))
);

create table if not exists sipintas.kk_detil (
  kelompok_id  uuid not null references sipintas.kk_kelompok(id) on delete cascade,
  tanggal      date not null,
  titik        integer not null check (titik between 0 and 100000),   -- jumlah titik detil s.d. tanggal ini
  persen       numeric(5,2) check (persen between 0 and 100),         -- perkiraan luas yang selesai, diisi dosen
  poligon      smallint check (poligon between 0 and 200),            -- titik poligon yang sudah dipakai
  catatan      text check (length(catatan) <= 500),
  diisi_oleh   uuid references core.orang(id),
  updated_at   timestamptz not null default now(),
  primary key (kelompok_id, tanggal)
);

create table if not exists sipintas.kk_plot (
  kelompok_id  uuid not null references sipintas.kk_kelompok(id) on delete cascade,
  tanggal      date not null,
  titik        integer not null check (titik between 0 and 100000),   -- jumlah titik detil terplot s.d. tanggal ini
  catatan      text check (length(catatan) <= 500),
  diisi_oleh   uuid references core.orang(id),
  updated_at   timestamptz not null default now(),
  primary key (kelompok_id, tanggal)
);

create table if not exists sipintas.kk_uji_peta (
  kelompok_id      uuid primary key references sipintas.kk_kelompok(id) on delete cascade,
  tanggal          date not null,
  penguji_id       uuid references sipintas.kk_kelompok(id) on delete set null,   -- kelompok lain yang menguji
  plan_titik       smallint check (plan_titik between 1 and 1000),
  plan_memenuhi    smallint check (plan_memenuhi >= 0),
  plan_kelas       smallint check (plan_kelas between 1 and 3),
  plan_persen      numeric(5,2) generated always as (round(100 * plan_memenuhi::numeric / plan_titik, 2)) stored,
  plan_catatan     text check (length(plan_catatan) <= 500),
  elev_kontur      smallint check (elev_kontur between 0 and 1000),               -- garis kontur yang diuji
  elev_titik       smallint check (elev_titik between 1 and 1000),
  elev_memenuhi    smallint check (elev_memenuhi >= 0),
  elev_kelas       smallint check (elev_kelas between 1 and 3),
  elev_persen      numeric(5,2) generated always as (round(100 * elev_memenuhi::numeric / elev_titik, 2)) stored,
  elev_catatan     text check (length(elev_catatan) <= 500),
  atribut_catatan  text check (length(atribut_catatan) <= 500),
  diisi_oleh       uuid references core.orang(id),
  updated_at       timestamptz not null default now(),
  check (penguji_id is distinct from kelompok_id),
  check (plan_memenuhi <= plan_titik and elev_memenuhi <= elev_titik)
);
create index if not exists kk_uji_peta_penguji on sipintas.kk_uji_peta (penguji_id);

-- ---------------------------------------------------------------- 3. periode terkunci, audit, RLS
create or replace function private.kk_cek_terbuka()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_per uuid; j jsonb := to_jsonb(coalesce(new, old));
begin
  if tg_table_name in ('kk_kelompok', 'kk_jadwal', 'kk_presensi') then
    v_per := (j ->> 'periode_id')::uuid;
  elsif tg_table_name in ('kk_anggota', 'kk_penilaian', 'kk_kerangka', 'kk_detil', 'kk_plot', 'kk_uji_peta') then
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

do $$
declare t text; k text;
begin
  foreach t in array array['kk_jadwal', 'kk_presensi', 'kk_kerangka', 'kk_detil', 'kk_plot', 'kk_uji_peta'] loop
    k := case t when 'kk_jadwal' then 'periode_id' when 'kk_presensi' then 'mahasiswa_id' else 'kelompok_id' end;
    execute format('drop trigger if exists trg_kk_terbuka on sipintas.%I', t);
    execute format('create trigger trg_kk_terbuka before insert or update or delete on sipintas.%I for each row execute function private.kk_cek_terbuka()', t);
    execute format('drop trigger if exists trg_audit on sipintas.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sipintas.%I for each row execute function private.catat_audit(%L)', t, k);
    execute format('alter table sipintas.%I enable row level security', t);
    execute format('revoke all on sipintas.%I from public, anon, authenticated', t);
    execute format('grant all on sipintas.%I to service_role', t);
  end loop;
end $$;
-- jadwal bukan data pribadi: dibaca pengguna terdaftar (seperti kk_periode). Tabel lain sengaja tanpa policy: hanya lewat RPC.
drop policy if exists kk_jadwal_baca on sipintas.kk_jadwal;
create policy kk_jadwal_baca on sipintas.kk_jadwal for select to authenticated using ((select private.orang_saya()) is not null);
grant select on sipintas.kk_jadwal to authenticated;

-- ---------------------------------------------------------------- 4. fungsi bantu
create or replace function private.kk_shift_tanggal(p_periode uuid, p_tanggal date)
returns int language sql stable security definer set search_path = '' as $$
  select j.shift::int from sipintas.kk_jadwal j where j.periode_id = p_periode and p_tanggal between j.mulai and j.selesai limit 1
$$;

-- shift (1/2/3) yang saya bimbing: di satu kelompok, atau di kelompok mana pun pada periode itu
create or replace function private.kk_shift_saya(p_periode uuid, p_kelompok uuid default null)
returns int[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct right(km.kode, 1)::int order by right(km.kode, 1)::int), '{}')
    from sipintas.kk_penilaian p
    join sipintas.kk_komponen km on km.id = p.komponen_id
   where km.periode_id = p_periode and km.kode in ('shift1', 'shift2', 'shift3')
     and p.penilai_id = private.orang_saya()
     and (p_kelompok is null or p.kelompok_id = p_kelompok)
$$;

create or replace function private.kk_jadwal_json(p_periode uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('shift', j.shift, 'mulai', j.mulai, 'selesai', j.selesai) order by j.shift), '[]'::jsonb)
    from sipintas.kk_jadwal j where j.periode_id = p_periode
$$;

create or replace function private.kk_nama_singkat(p_orang uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(d.kode_dosen, o.nama) from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = p_orang
$$;

create or replace function private.kk_cek_lihat_monitoring()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.kk_boleh_peta() then
    raise exception 'Monitoring Progress hanya untuk dosen serta admin dan pemantau Kemah Kerja.' using errcode = '42501';
  end if;
end $$;

-- Penjaga pengisian: berhenti dengan pesan bila tidak boleh; hasilnya nomor shift pada tanggal itu
create or replace function private.kk_cek_tanggal(p_periode uuid, p_tanggal date)
returns int language plpgsql stable security definer set search_path = '' as $$
declare v_shift int;
begin
  if private.kk_periode_terkunci(p_periode) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if not exists (select 1 from sipintas.kk_jadwal j where j.periode_id = p_periode) then
    raise exception 'Jadwal shift belum diatur oleh admin Kemah Kerja.' using errcode = '55000';
  end if;
  if p_tanggal is null then raise exception 'Tanggal wajib diisi.' using errcode = '22023'; end if;
  v_shift := private.kk_shift_tanggal(p_periode, p_tanggal);
  if v_shift is null then
    raise exception 'Tanggal % di luar jadwal shift Kemah Kerja.', to_char(p_tanggal, 'DD-MM-YYYY') using errcode = '22023';
  end if;
  if p_tanggal > private.kk_hari_ini() and not private.kk_admin() then
    raise exception 'Tanggal % belum berlangsung.', to_char(p_tanggal, 'DD-MM-YYYY') using errcode = '22023';
  end if;
  return v_shift;
end $$;

create or replace function private.kk_cek_isi(p_kelompok uuid, p_tanggal date, p_kerja int)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_kel record; v_shift int;
begin
  perform private.kk_cek_lihat_monitoring();
  select k.no, k.periode_id into v_kel from sipintas.kk_kelompok k where k.id = p_kelompok;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  v_shift := private.kk_cek_tanggal(v_kel.periode_id, p_tanggal);
  if private.kk_admin() then return; end if;
  if not v_shift = any (private.kk_shift_saya(v_kel.periode_id, p_kelompok)) then
    raise exception 'Progres kelompok % tanggal % hanya dapat diisi dosen pembimbing Shift % kelompok itu atau admin Kemah Kerja.',
      v_kel.no, to_char(p_tanggal, 'DD-MM-YYYY'), v_shift using errcode = '42501';
  end if;
  if v_shift < p_kerja then
    raise exception 'Progres Shift % baru dapat diisi mulai tanggal Shift %.', p_kerja, p_kerja using errcode = '42501';
  end if;
end $$;

-- Angka dari JSON dengan pesan yang bisa dimengerti pengguna; kosong -> null
create or replace function private.kk_angka(p jsonb, p_kunci text, p_label text, p_min numeric, p_maks numeric, p_bulat boolean default false)
returns numeric language plpgsql immutable set search_path = '' as $$
declare t text := nullif(btrim(p ->> p_kunci), ''); v numeric;
begin
  if t is null then return null; end if;
  if t !~ '^-?[0-9]+([.][0-9]+)?$' then raise exception '% harus berupa angka.', p_label using errcode = '22023'; end if;
  v := t::numeric;
  if p_bulat and v <> trunc(v) then raise exception '% harus bilangan bulat.', p_label using errcode = '22023'; end if;
  if v < p_min or v > p_maks then raise exception '% harus antara % dan %.', p_label, p_min, p_maks using errcode = '22023'; end if;
  return v;
end $$;

create or replace function private.kk_teks(p jsonb, p_kunci text)
returns text language plpgsql immutable set search_path = '' as $$
declare t text := nullif(btrim(coalesce(p ->> p_kunci, '')), '');
begin
  if length(t) > 500 then raise exception 'Catatan paling banyak 500 karakter.' using errcode = '22023'; end if;
  return t;
end $$;

-- Baris tabel -> JSON untuk UI: tanpa id orang, dengan nama singkat pengisi
create or replace function private.kk_baris(j jsonb)
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when j is not null then (j - array['kelompok_id', 'diisi_oleh']) || jsonb_build_object('oleh', private.kk_nama_singkat((j ->> 'diisi_oleh')::uuid)) end
$$;

-- Keadaan terbaru tiap kelompok dalam satu periode. s1/s2/s3 = % ringkas per shift.
create or replace function private.kk_progres_periode(p_periode uuid)
returns table (kelompok_id uuid, kerangka jsonb, detil jsonb, plot jsonb, uji jsonb, s1 numeric, s2 numeric, s3 numeric)
language sql stable security definer set search_path = '' as $$
  with k as (select x.id from sipintas.kk_kelompok x where x.periode_id = p_periode),
  kr as (select distinct on (x.kelompok_id) x.* from sipintas.kk_kerangka x join k on k.id = x.kelompok_id order by x.kelompok_id, x.tanggal desc),
  dt as (select distinct on (x.kelompok_id) x.* from sipintas.kk_detil x join k on k.id = x.kelompok_id order by x.kelompok_id, x.tanggal desc),
  pl as (select distinct on (x.kelompok_id) x.* from sipintas.kk_plot x join k on k.id = x.kelompok_id order by x.kelompok_id, x.tanggal desc),
  uj as (select x.*, g.no as penguji_no from sipintas.kk_uji_peta x join k on k.id = x.kelompok_id left join sipintas.kk_kelompok g on g.id = x.penguji_id)
  select k.id, private.kk_baris(to_jsonb(kr)), private.kk_baris(to_jsonb(dt)),
         private.kk_baris(to_jsonb(pl)) || jsonb_build_object('persen', private.kk_persen_plot(pl.titik, dt.titik)),
         private.kk_baris(to_jsonb(uj)),
         round((kr.persen_kkh + kr.persen_kkv) / 2, 2), dt.persen, private.kk_persen_plot(pl.titik, dt.titik)
    from k left join kr on kr.kelompok_id = k.id left join dt on dt.kelompok_id = k.id
           left join pl on pl.kelompok_id = k.id left join uj on uj.kelompok_id = k.id
$$;

-- Dosen pembimbing per shift: { "1": {kode, nama, saya}, "2": ..., "3": ... }
create or replace function private.kk_dosen_shift(p_periode uuid)
returns table (kelompok_id uuid, dosen jsonb) language sql stable security definer set search_path = '' as $$
  select p.kelompok_id, jsonb_object_agg(right(km.kode, 1), jsonb_build_object(
           'kode', coalesce(d.kode_dosen, o.nama), 'nama', coalesce(d.nama_gelar, o.nama), 'saya', p.penilai_id = private.orang_saya()))
    from sipintas.kk_penilaian p
    join sipintas.kk_komponen km on km.id = p.komponen_id
    join core.orang o on o.id = p.penilai_id
    left join core.dosen d on d.orang_id = p.penilai_id
   where km.periode_id = p_periode and km.kode in ('shift1', 'shift2', 'shift3')
   group by p.kelompok_id
$$;

revoke execute on function private.kk_shift_tanggal(uuid, date), private.kk_shift_saya(uuid, uuid), private.kk_jadwal_json(uuid),
  private.kk_nama_singkat(uuid), private.kk_cek_lihat_monitoring(), private.kk_cek_tanggal(uuid, date), private.kk_cek_isi(uuid, date, int),
  private.kk_angka(jsonb, text, text, numeric, numeric, boolean), private.kk_teks(jsonb, text), private.kk_baris(jsonb),
  private.kk_progres_periode(uuid), private.kk_dosen_shift(uuid), private.kk_persen_ukur(int, int, int, int), private.kk_persen_plot(int, int)
  from public, anon, authenticated;

-- ---------------------------------------------------------------- 5. RPC baca
-- Ringkasan semua kelompok dalam satu periode
create or replace function sipintas.kk_monitoring(p_periode_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_kunci boolean; v_hari date := private.kk_hari_ini();
begin
  perform private.kk_cek_lihat_monitoring();
  select p.dikunci into v_kunci from sipintas.kk_periode p where p.id = p_periode_id;
  if not found then raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'hari_ini', v_hari, 'dikunci', v_kunci, 'admin', private.kk_admin(),
    'jadwal', private.kk_jadwal_json(p_periode_id),
    'shift_saya', to_jsonb(private.kk_shift_saya(p_periode_id)),
    'presensi_hari_ini', (select jsonb_build_object('terisi', count(pr.status), 'hadir', count(*) filter (where pr.status in ('H', 'T')), 'total', count(*))
       from sipintas.kk_anggota a left join sipintas.kk_presensi pr
         on pr.periode_id = a.periode_id and pr.mahasiswa_id = a.mahasiswa_id and pr.tanggal = v_hari
      where a.periode_id = p_periode_id and a.status = 'aktif'),
    'kelompok', coalesce((select jsonb_agg(jsonb_build_object(
           'id', k.id, 'no', k.no, 'lokasi', k.lokasi,
           'anggota', (select count(*) from sipintas.kk_anggota a where a.kelompok_id = k.id and a.status = 'aktif'),
           'dosen', coalesce(ds.dosen, '{}'::jsonb),
           'kerangka', g.kerangka, 'detil', g.detil, 'plot', g.plot, 'uji', g.uji, 's1', g.s1, 's2', g.s2, 's3', g.s3) order by k.no)
         from sipintas.kk_kelompok k
         join private.kk_progres_periode(p_periode_id) g on g.kelompok_id = k.id
         left join private.kk_dosen_shift(p_periode_id) ds on ds.kelompok_id = k.id
        where k.periode_id = p_periode_id), '[]'::jsonb));
end $$;

-- Satu kelompok: anggota + presensi, riwayat progres per tanggal, uji peta, hak isi saya
create or replace function sipintas.kk_monitoring_kelompok(p_kelompok_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_kel record; v_detil int;
begin
  perform private.kk_cek_lihat_monitoring();
  select k.id, k.no, k.lokasi, k.lokasi_id, k.periode_id, p.nama as periode, p.dikunci into v_kel
    from sipintas.kk_kelompok k join sipintas.kk_periode p on p.id = k.periode_id where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  select d.titik into v_detil from sipintas.kk_detil d where d.kelompok_id = p_kelompok_id order by d.tanggal desc limit 1;
  return jsonb_build_object(
    'hari_ini', private.kk_hari_ini(), 'dikunci', v_kel.dikunci, 'admin', private.kk_admin(),
    'periode_id', v_kel.periode_id, 'periode', v_kel.periode, 'jadwal', private.kk_jadwal_json(v_kel.periode_id),
    'shift_saya', to_jsonb(private.kk_shift_saya(v_kel.periode_id, p_kelompok_id)),
    'id', v_kel.id, 'no', v_kel.no, 'lokasi', v_kel.lokasi, 'lokasi_id', v_kel.lokasi_id,
    'dosen', coalesce((select ds.dosen from private.kk_dosen_shift(v_kel.periode_id) ds where ds.kelompok_id = p_kelompok_id), '{}'::jsonb),
    'anggota', coalesce((select jsonb_agg(jsonb_build_object('id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'mundur', a.status <> 'aktif',
          'presensi', coalesce((select jsonb_object_agg(pr.tanggal, pr.status) from sipintas.kk_presensi pr
                                 where pr.periode_id = a.periode_id and pr.mahasiswa_id = a.mahasiswa_id), '{}'::jsonb)) order by a.urutan, o.nama)
        from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
       where a.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'kerangka', coalesce((select jsonb_agg(private.kk_baris(to_jsonb(x)) order by x.tanggal) from sipintas.kk_kerangka x where x.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'detil', coalesce((select jsonb_agg(private.kk_baris(to_jsonb(x)) order by x.tanggal) from sipintas.kk_detil x where x.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'plot', coalesce((select jsonb_agg(private.kk_baris(to_jsonb(x))
          || jsonb_build_object('persen', private.kk_persen_plot(x.titik, v_detil)) order by x.tanggal)
        from sipintas.kk_plot x where x.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'uji', (select private.kk_baris(to_jsonb(u)) from sipintas.kk_uji_peta u where u.kelompok_id = p_kelompok_id),
    'kelompok_lain', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'no', k.no,
          'menguji', (select min(z.no) from sipintas.kk_uji_peta u join sipintas.kk_kelompok z on z.id = u.kelompok_id
                       where u.penguji_id = k.id and u.kelompok_id <> p_kelompok_id)) order by k.no)
        from sipintas.kk_kelompok k where k.periode_id = v_kel.periode_id and k.id <> p_kelompok_id), '[]'::jsonb));
end $$;

-- Presensi seluruh kelompok dan seluruh tanggal dalam satu periode
create or replace function sipintas.kk_presensi(p_periode_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_kunci boolean;
begin
  perform private.kk_cek_lihat_monitoring();
  select p.dikunci into v_kunci from sipintas.kk_periode p where p.id = p_periode_id;
  if not found then raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'hari_ini', private.kk_hari_ini(), 'dikunci', v_kunci, 'admin', private.kk_admin(),
    'jadwal', private.kk_jadwal_json(p_periode_id), 'shift_saya', to_jsonb(private.kk_shift_saya(p_periode_id)),
    'kelompok', coalesce((select jsonb_agg(x.j order by x.no) from (
        select k.no, jsonb_build_object('id', k.id, 'no', k.no, 'lokasi', k.lokasi, 'anggota',
                 jsonb_agg(jsonb_build_object('id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'mundur', a.status <> 'aktif',
                                              'presensi', coalesce(pr.isi, '{}'::jsonb)) order by a.urutan, o.nama)) as j
          from sipintas.kk_kelompok k
          join sipintas.kk_anggota a on a.kelompok_id = k.id
          join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
          left join (select z.mahasiswa_id, jsonb_object_agg(z.tanggal, z.status) as isi from sipintas.kk_presensi z
                      where z.periode_id = p_periode_id group by z.mahasiswa_id) pr on pr.mahasiswa_id = a.mahasiswa_id
         where k.periode_id = p_periode_id group by k.id) x), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- 6. RPC tulis
-- Progres satu pekerjaan pada satu tanggal (menimpa catatan tanggal itu bila sudah ada)
create or replace function sipintas.kk_simpan_progres(p_kelompok_id uuid, p_pekerjaan text, p_tanggal date, p_data jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_saya uuid := private.orang_saya(); v_catatan text;
  v_up int; v_uc int; v_hp int; v_hc int; v_vp int; v_vc int; v_titik int; v_pol int;
begin
  if p_pekerjaan is null or p_pekerjaan not in ('kerangka', 'detil', 'plot') then
    raise exception 'Pekerjaan "%" tidak dikenal.', p_pekerjaan using errcode = '22023';
  end if;
  perform private.kk_cek_isi(p_kelompok_id, p_tanggal, case p_pekerjaan when 'kerangka' then 1 when 'detil' then 2 else 3 end);
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  v_catatan := private.kk_teks(p_data, 'catatan');

  if p_pekerjaan = 'kerangka' then
    v_up := private.kk_angka(p_data, 'titik_poligon', 'Jumlah titik poligon', 1, 200, true);
    v_uc := private.kk_angka(p_data, 'titik_cabang', 'Jumlah titik cabang', 0, 200, true);
    v_hp := private.kk_angka(p_data, 'kkh_poligon', 'Titik poligon terukur (KKH)', 0, 200, true);
    v_hc := private.kk_angka(p_data, 'kkh_cabang', 'Titik cabang terukur (KKH)', 0, 200, true);
    v_vp := private.kk_angka(p_data, 'kkv_poligon', 'Titik poligon terukur (KKV)', 0, 200, true);
    v_vc := private.kk_angka(p_data, 'kkv_cabang', 'Titik cabang terukur (KKV)', 0, 200, true);
    if v_up is null then raise exception 'Jumlah titik poligon wajib diisi.' using errcode = '22023'; end if;
    if v_hp > v_up or v_vp > v_up then
      raise exception 'Titik poligon terukur (%) melebihi jumlah titik poligon (%).', greatest(v_hp, v_vp), v_up using errcode = '22023';
    end if;
    if v_hc > coalesce(v_uc, 0) or v_vc > coalesce(v_uc, 0) then
      raise exception 'Titik cabang terukur (%) melebihi jumlah titik cabang (%).', greatest(v_hc, v_vc), coalesce(v_uc, 0) using errcode = '22023';
    end if;
    insert into sipintas.kk_kerangka as t (kelompok_id, tanggal, titik_poligon, titik_cabang, kkh_poligon, kkh_cabang, fs, fs_toleransi, fl,
                                           kkv_poligon, kkv_cabang, dh_pergi, dh_pulang, dh_toleransi, catatan, diisi_oleh)
    values (p_kelompok_id, p_tanggal, v_up, v_uc, v_hp, v_hc,
            private.kk_angka(p_data, 'fs', 'fs', -100000, 100000), private.kk_angka(p_data, 'fs_toleransi', 'Toleransi sudut', 0.001, 100000),
            private.kk_angka(p_data, 'fl', 'fl', 1, 100000000), v_vp, v_vc,
            private.kk_angka(p_data, 'dh_pergi', 'Beda tinggi pergi', -100000, 100000), private.kk_angka(p_data, 'dh_pulang', 'Beda tinggi pulang', -100000, 100000),
            private.kk_angka(p_data, 'dh_toleransi', 'Toleransi 12 mm akar D', 0.001, 100000), v_catatan, v_saya)
    on conflict (kelompok_id, tanggal) do update set
      titik_poligon = excluded.titik_poligon, titik_cabang = excluded.titik_cabang, kkh_poligon = excluded.kkh_poligon, kkh_cabang = excluded.kkh_cabang,
      fs = excluded.fs, fs_toleransi = excluded.fs_toleransi, fl = excluded.fl, kkv_poligon = excluded.kkv_poligon, kkv_cabang = excluded.kkv_cabang,
      dh_pergi = excluded.dh_pergi, dh_pulang = excluded.dh_pulang, dh_toleransi = excluded.dh_toleransi,
      catatan = excluded.catatan, diisi_oleh = excluded.diisi_oleh, updated_at = now();

  elsif p_pekerjaan = 'detil' then
    v_titik := private.kk_angka(p_data, 'titik', 'Jumlah titik detil', 0, 100000, true);
    v_pol := private.kk_angka(p_data, 'poligon', 'Titik poligon terpakai', 0, 200, true);
    if v_titik is null then raise exception 'Jumlah titik detil wajib diisi.' using errcode = '22023'; end if;
    select x.titik_poligon into v_up from sipintas.kk_kerangka x where x.kelompok_id = p_kelompok_id order by x.tanggal desc limit 1;
    if v_pol > v_up then
      raise exception 'Titik poligon terpakai (%) melebihi jumlah titik poligon kelompok ini (%).', v_pol, v_up using errcode = '22023';
    end if;
    insert into sipintas.kk_detil as t (kelompok_id, tanggal, titik, persen, poligon, catatan, diisi_oleh)
    values (p_kelompok_id, p_tanggal, v_titik, private.kk_angka(p_data, 'persen', 'Perkiraan selesai', 0, 100), v_pol, v_catatan, v_saya)
    on conflict (kelompok_id, tanggal) do update set titik = excluded.titik, persen = excluded.persen, poligon = excluded.poligon,
      catatan = excluded.catatan, diisi_oleh = excluded.diisi_oleh, updated_at = now();

  else
    v_titik := private.kk_angka(p_data, 'titik', 'Jumlah titik terplot', 0, 100000, true);
    if v_titik is null then raise exception 'Jumlah titik terplot wajib diisi.' using errcode = '22023'; end if;
    insert into sipintas.kk_plot as t (kelompok_id, tanggal, titik, catatan, diisi_oleh)
    values (p_kelompok_id, p_tanggal, v_titik, v_catatan, v_saya)
    on conflict (kelompok_id, tanggal) do update set titik = excluded.titik, catatan = excluded.catatan, diisi_oleh = excluded.diisi_oleh, updated_at = now();
  end if;
end $$;

create or replace function sipintas.kk_hapus_progres(p_kelompok_id uuid, p_pekerjaan text, p_tanggal date)
returns void language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_pekerjaan is null or p_pekerjaan not in ('kerangka', 'detil', 'plot') then
    raise exception 'Pekerjaan "%" tidak dikenal.', p_pekerjaan using errcode = '22023';
  end if;
  perform private.kk_cek_isi(p_kelompok_id, p_tanggal, case p_pekerjaan when 'kerangka' then 1 when 'detil' then 2 else 3 end);
  execute format('delete from sipintas.%I where kelompok_id = $1 and tanggal = $2', 'kk_' || p_pekerjaan) using p_kelompok_id, p_tanggal;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Catatan tanggal itu tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Uji peta: satu hasil per kelompok. p_data null = hapus.
create or replace function sipintas.kk_simpan_uji_peta(p_kelompok_id uuid, p_data jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_lama date; v_tgl date; v_uji uuid; u sipintas.kk_uji_peta;
begin
  select x.tanggal into v_lama from sipintas.kk_uji_peta x where x.kelompok_id = p_kelompok_id;
  if p_data is null then
    if v_lama is null then raise exception 'Hasil uji peta tidak ditemukan.' using errcode = 'P0002'; end if;
    perform private.kk_cek_isi(p_kelompok_id, v_lama, 3);
    delete from sipintas.kk_uji_peta where kelompok_id = p_kelompok_id;
    return;
  end if;
  if jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  v_tgl := nullif(p_data ->> 'tanggal', '')::date;
  perform private.kk_cek_isi(p_kelompok_id, v_tgl, 3);
  v_uji := nullif(p_data ->> 'penguji_id', '')::uuid;
  if v_uji = p_kelompok_id then raise exception 'Kelompok tidak dapat menguji petanya sendiri.' using errcode = '22023'; end if;
  if v_uji is not null and not exists (select 1 from sipintas.kk_kelompok a join sipintas.kk_kelompok b on b.periode_id = a.periode_id
                                        where a.id = p_kelompok_id and b.id = v_uji) then
    raise exception 'Kelompok penguji tidak ditemukan di periode ini.' using errcode = '22023';
  end if;
  u.plan_titik      := private.kk_angka(p_data, 'plan_titik', 'Titik uji planimetris', 1, 1000, true);
  u.plan_memenuhi   := private.kk_angka(p_data, 'plan_memenuhi', 'Titik planimetris yang memenuhi', 0, 1000, true);
  u.plan_kelas      := private.kk_angka(p_data, 'plan_kelas', 'Kelas planimetris', 1, 3, true);
  u.plan_catatan    := private.kk_teks(p_data, 'plan_catatan');
  u.elev_kontur     := private.kk_angka(p_data, 'elev_kontur', 'Garis kontur diuji', 0, 1000, true);
  u.elev_titik      := private.kk_angka(p_data, 'elev_titik', 'Titik uji elevasi', 1, 1000, true);
  u.elev_memenuhi   := private.kk_angka(p_data, 'elev_memenuhi', 'Titik elevasi yang memenuhi', 0, 1000, true);
  u.elev_kelas      := private.kk_angka(p_data, 'elev_kelas', 'Kelas elevasi', 1, 3, true);
  u.elev_catatan    := private.kk_teks(p_data, 'elev_catatan');
  u.atribut_catatan := private.kk_teks(p_data, 'atribut_catatan');
  if u.plan_memenuhi is not null and (u.plan_titik is null or u.plan_memenuhi > u.plan_titik) then
    raise exception 'Titik planimetris yang memenuhi (%) melebihi titik uji (%).', u.plan_memenuhi, coalesce(u.plan_titik, 0) using errcode = '22023';
  end if;
  if u.elev_memenuhi is not null and (u.elev_titik is null or u.elev_memenuhi > u.elev_titik) then
    raise exception 'Titik elevasi yang memenuhi (%) melebihi titik uji (%).', u.elev_memenuhi, coalesce(u.elev_titik, 0) using errcode = '22023';
  end if;
  if coalesce(v_uji::text, u.plan_titik::text, u.plan_kelas::text, u.plan_catatan, u.elev_kontur::text, u.elev_titik::text, u.elev_kelas::text,
              u.elev_catatan, u.atribut_catatan) is null then
    raise exception 'Isi kelompok penguji atau sedikitnya satu hasil uji.' using errcode = '22023';
  end if;
  -- hasil yang sudah ada pada tanggal lain: pengisinya juga harus berhak atas tanggal itu
  if v_lama is not null and v_lama <> v_tgl then perform private.kk_cek_isi(p_kelompok_id, v_lama, 3); end if;
  insert into sipintas.kk_uji_peta (kelompok_id, tanggal, penguji_id, plan_titik, plan_memenuhi, plan_kelas, plan_catatan,
                                    elev_kontur, elev_titik, elev_memenuhi, elev_kelas, elev_catatan, atribut_catatan, diisi_oleh)
  values (p_kelompok_id, v_tgl, v_uji, u.plan_titik, u.plan_memenuhi, u.plan_kelas, u.plan_catatan,
          u.elev_kontur, u.elev_titik, u.elev_memenuhi, u.elev_kelas, u.elev_catatan, u.atribut_catatan, private.orang_saya())
  on conflict (kelompok_id) do update set tanggal = excluded.tanggal, penguji_id = excluded.penguji_id,
    plan_titik = excluded.plan_titik, plan_memenuhi = excluded.plan_memenuhi, plan_kelas = excluded.plan_kelas, plan_catatan = excluded.plan_catatan,
    elev_kontur = excluded.elev_kontur, elev_titik = excluded.elev_titik, elev_memenuhi = excluded.elev_memenuhi, elev_kelas = excluded.elev_kelas,
    elev_catatan = excluded.elev_catatan, atribut_catatan = excluded.atribut_catatan, diisi_oleh = excluded.diisi_oleh, updated_at = now();
end $$;

-- Presensi satu tanggal, boleh banyak mahasiswa sekaligus: { "<mahasiswa_id>": "H" | "T" | "S" | "I" | "A" | null }. null = kosongkan.
-- Hasil: presensi seluruh mahasiswa pada tanggal itu (dosen lain bisa sedang mengisi kelompok lain).
create or replace function sipintas.kk_simpan_presensi(p_periode_id uuid, p_tanggal date, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_shift int; v_saya uuid := private.orang_saya();
begin
  perform private.kk_cek_lihat_monitoring();
  if not exists (select 1 from sipintas.kk_periode p where p.id = p_periode_id) then
    raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002';
  end if;
  v_shift := private.kk_cek_tanggal(p_periode_id, p_tanggal);
  if not private.kk_admin() and not v_shift = any (private.kk_shift_saya(p_periode_id)) then
    raise exception 'Presensi tanggal % hanya dapat diisi dosen pembimbing Shift % atau admin Kemah Kerja.', to_char(p_tanggal, 'DD-MM-YYYY'), v_shift
      using errcode = '42501';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_each_text(p_data) d where d.value is not null and d.value not in ('H', 'T', 'S', 'I', 'A')) then
    raise exception 'Status presensi harus H, T, S, I, atau A.' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_each_text(p_data) d where not exists (
               select 1 from sipintas.kk_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = d.key::uuid and a.status = 'aktif')) then
    raise exception 'Ada mahasiswa yang bukan anggota aktif Kemah Kerja periode ini. Muat ulang halaman.' using errcode = '22023';
  end if;
  delete from sipintas.kk_presensi pr using jsonb_each_text(p_data) d
   where pr.periode_id = p_periode_id and pr.tanggal = p_tanggal and pr.mahasiswa_id = d.key::uuid and d.value is null;
  insert into sipintas.kk_presensi as pr (periode_id, mahasiswa_id, tanggal, status, diisi_oleh)
  select p_periode_id, d.key::uuid, p_tanggal, d.value, v_saya from jsonb_each_text(p_data) d where d.value is not null
  on conflict (periode_id, tanggal, mahasiswa_id) do update
     set status = excluded.status, diisi_oleh = excluded.diisi_oleh, updated_at = now()
   where pr.status is distinct from excluded.status;
  return coalesce((select jsonb_object_agg(pr.mahasiswa_id, pr.status) from sipintas.kk_presensi pr
                    where pr.periode_id = p_periode_id and pr.tanggal = p_tanggal), '{}'::jsonb);
end $$;

-- Jadwal ketiga shift. Bila ada presensi/progres di luar jadwal baru, tidak disimpan dulu dan jumlahnya dilaporkan;
-- p_hapus = true menghapus catatan itu lalu menyimpan jadwal (tercatat di audit).
create or replace function sipintas.kk_atur_jadwal(p_periode_id uuid, p_jadwal jsonb, p_hapus boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_m date[] := '{}'; v_s date[] := '{}'; v_luar date[]; v_pres int; v_prog int; t text;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kk_periode p where p.id = p_periode_id) then raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_jadwal is null or jsonb_typeof(p_jadwal) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for i in 1..3 loop
    r := (select x.value from jsonb_array_elements(p_jadwal) x where x.value ->> 'shift' = i::text limit 1);
    v_m[i] := nullif(r ->> 'mulai', '')::date; v_s[i] := nullif(r ->> 'selesai', '')::date;
    if v_m[i] is null or v_s[i] is null then raise exception 'Tanggal mulai dan selesai Shift % wajib diisi.', i using errcode = '22023'; end if;
    if v_s[i] < v_m[i] then raise exception 'Tanggal selesai Shift % lebih awal daripada tanggal mulainya.', i using errcode = '22023'; end if;
    if v_s[i] - v_m[i] > 30 then raise exception 'Shift % lebih dari 31 hari. Periksa kembali tanggalnya.', i using errcode = '22023'; end if;
    if i > 1 and v_m[i] <= v_s[i - 1] then raise exception 'Shift % harus dimulai setelah Shift % selesai.', i, i - 1 using errcode = '22023'; end if;
  end loop;

  select array_agg(distinct x.tanggal order by x.tanggal), count(*) filter (where x.jenis = 'presensi'), count(*) filter (where x.jenis = 'progres')
    into v_luar, v_pres, v_prog
    from (select 'presensi' as jenis, pr.tanggal from sipintas.kk_presensi pr where pr.periode_id = p_periode_id
          union all select 'progres', y.tanggal from sipintas.kk_kelompok k join (
              select kelompok_id, tanggal from sipintas.kk_kerangka union all select kelompok_id, tanggal from sipintas.kk_detil
              union all select kelompok_id, tanggal from sipintas.kk_plot union all select kelompok_id, tanggal from sipintas.kk_uji_peta) y on y.kelompok_id = k.id
             where k.periode_id = p_periode_id) x
   where not (x.tanggal between v_m[1] and v_s[1] or x.tanggal between v_m[2] and v_s[2] or x.tanggal between v_m[3] and v_s[3]);
  if v_pres + v_prog > 0 then
    if not coalesce(p_hapus, false) then
      return jsonb_build_object('disimpan', false, 'presensi', v_pres, 'progres', v_prog, 'tanggal', to_jsonb(v_luar));
    end if;
    delete from sipintas.kk_presensi pr where pr.periode_id = p_periode_id and pr.tanggal = any (v_luar);
    foreach t in array array['kk_kerangka', 'kk_detil', 'kk_plot', 'kk_uji_peta'] loop
      execute format('delete from sipintas.%I x using sipintas.kk_kelompok k where k.id = x.kelompok_id and k.periode_id = $1 and x.tanggal = any ($2)', t)
        using p_periode_id, v_luar;
    end loop;
  end if;

  insert into sipintas.kk_jadwal as j (periode_id, shift, mulai, selesai)
  select p_periode_id, i, v_m[i], v_s[i] from generate_series(1, 3) i
  on conflict (periode_id, shift) do update set mulai = excluded.mulai, selesai = excluded.selesai, updated_at = now()
   where (j.mulai, j.selesai) is distinct from (excluded.mulai, excluded.selesai);
  return jsonb_build_object('disimpan', true, 'presensi', v_pres, 'progres', v_prog, 'jadwal', private.kk_jadwal_json(p_periode_id));
end $$;

-- ---------------------------------------------------------------- 7. Peta Lokasi: progres ringkas per kelompok
create or replace function sipintas.kk_peta(p_periode_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_set uuid;
begin
  if not private.kk_boleh_peta() then
    raise exception 'Peta lokasi Kemah Kerja hanya untuk dosen serta admin dan pemantau Kemah Kerja.' using errcode = '42501';
  end if;
  select p.lokasi_set_id into v_set from sipintas.kk_periode p where p.id = p_periode_id;
  if not found then raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002'; end if;

  return jsonb_build_object(
    'lokasi', coalesce((
       select jsonb_agg(jsonb_build_object(
                'id', l.id, 'fid', l.fid, 'kode', l.kode, 'luas', l.luas, 'geom', l.geom,
                'kelompok', case when k.id is not null then jsonb_build_object('id', k.id, 'no', k.no,
                              'progres', jsonb_build_object('s1', g.s1, 's2', g.s2, 's3', g.s3, 'uji', g.uji is not null)) end)
              order by length(l.kode), l.kode)
         from sipintas.kk_lokasi l
         left join sipintas.kk_kelompok k on k.periode_id = p_periode_id and k.lokasi_id = l.id
         left join private.kk_progres_periode(p_periode_id) g on g.kelompok_id = k.id
        where l.set_id = v_set), '[]'::jsonb),
    'tanpa_lokasi', coalesce((
       select jsonb_agg(k.no order by k.no)
         from sipintas.kk_kelompok k
        where k.periode_id = p_periode_id and k.lokasi_id is null), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- 8. hapus kelompok: jangan membuang catatan progres diam-diam
create or replace function sipintas.kk_hapus_kelompok(p_kelompok_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_kel record; v_ang int;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  select k.* into v_kel from sipintas.kk_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(v_kel.periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id where p.kelompok_id = p_kelompok_id) then
    raise exception 'Kelompok % sudah punya nilai; tidak bisa dihapus. Pindahkan anggota yang belum bernilai atau ubah statusnya menjadi "mundur".', v_kel.no
      using errcode = '23503';
  end if;
  if exists (select 1 from sipintas.kk_kerangka where kelompok_id = p_kelompok_id) or exists (select 1 from sipintas.kk_detil where kelompok_id = p_kelompok_id)
     or exists (select 1 from sipintas.kk_plot where kelompok_id = p_kelompok_id) or exists (select 1 from sipintas.kk_uji_peta where kelompok_id = p_kelompok_id) then
    raise exception 'Kelompok % sudah punya catatan di Monitoring Progress; hapus dulu catatannya di halaman itu bila kelompok memang harus dihapus.', v_kel.no
      using errcode = '23503';
  end if;
  select count(*) into v_ang from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id;
  delete from sipintas.kk_penilaian p where p.kelompok_id = p_kelompok_id;
  delete from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id;
  delete from sipintas.kk_kelompok k where k.id = p_kelompok_id;
  return jsonb_build_object('kelompok', v_kel.no, 'anggota', v_ang);
end $$;

revoke execute on function
  sipintas.kk_monitoring(uuid), sipintas.kk_monitoring_kelompok(uuid), sipintas.kk_presensi(uuid),
  sipintas.kk_simpan_progres(uuid, text, date, jsonb), sipintas.kk_hapus_progres(uuid, text, date), sipintas.kk_simpan_uji_peta(uuid, jsonb),
  sipintas.kk_simpan_presensi(uuid, date, jsonb), sipintas.kk_atur_jadwal(uuid, jsonb, boolean) from public, anon;
grant execute on function
  sipintas.kk_monitoring(uuid), sipintas.kk_monitoring_kelompok(uuid), sipintas.kk_presensi(uuid),
  sipintas.kk_simpan_progres(uuid, text, date, jsonb), sipintas.kk_hapus_progres(uuid, text, date), sipintas.kk_simpan_uji_peta(uuid, jsonb),
  sipintas.kk_simpan_presensi(uuid, date, jsonb), sipintas.kk_atur_jadwal(uuid, jsonb, boolean) to authenticated, service_role;

notify pgrst, 'reload schema';
