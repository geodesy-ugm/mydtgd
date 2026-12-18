-- =====================================================================
-- MyDTGD v2.0 — Kemah Kerja: kinerja, penilai interaktif, peta lokasi (22 Nov 2026)
--
-- 1) KINERJA. Policy baca kk_kelompok / kk_anggota / kk_nilai memanggil fungsi
--    per BARIS (kk_pantau() → level_sipintas() → beberapa query). Dengan 7 periode
--    (±51 ribu skor) rekap 1 periode butuh ±18,7 detik. Kini dihitung SEKALI per
--    query (initplan + himpunan id) → ±50 ms. Aturan akses TIDAK berubah.
--    RPC sipintas.kk_rekap(periode): rekap yang menyaring periode di awal, sehingga
--    waktunya tidak tumbuh dengan jumlah tahun.
-- 2) CSV kelompok hanya: kelompok, nim, nama, email. Penilai diatur interaktif
--    (RPC kk_atur_penilai, banyak sekaligus); lokasi lewat peta.
-- 3) LOKASI. Set poligon lokasi (GeoJSON/GeoParquet → WGS84 di browser) disimpan
--    di server dan bisa dipakai lagi di periode berikutnya:
--    kk_lokasi_set → kk_lokasi (fid, kode A…, luas, geometri GeoJSON).
--    kk_periode.lokasi_set_id, kk_kelompok.lokasi_id (satu lokasi per kelompok).
-- Jalankan SETELAH migrasi 20261120000600. Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- 1. kinerja RLS
create or replace function private.kk_kelompok_saya()
returns setof uuid language sql stable security definer set search_path = '' rows 20 as $$
  select distinct p.kelompok_id from sipintas.kk_penilaian p where p.penilai_id = private.orang_saya()
$$;
create or replace function private.kk_penilaian_saya()
returns setof uuid language sql stable security definer set search_path = '' rows 20 as $$
  select p.id from sipintas.kk_penilaian p where p.penilai_id = private.orang_saya()
$$;
grant execute on function private.kk_kelompok_saya(), private.kk_penilaian_saya() to authenticated;

drop policy if exists kk_kelompok_baca on sipintas.kk_kelompok;
create policy kk_kelompok_baca on sipintas.kk_kelompok for select to authenticated
  using ((select private.kk_pantau()) or id in (select private.kk_kelompok_saya()));
drop policy if exists kk_anggota_baca on sipintas.kk_anggota;
create policy kk_anggota_baca on sipintas.kk_anggota for select to authenticated
  using ((select private.kk_pantau()) or kelompok_id in (select private.kk_kelompok_saya()));
drop policy if exists kk_nilai_baca on sipintas.kk_nilai;
create policy kk_nilai_baca on sipintas.kk_nilai for select to authenticated
  using ((select private.kk_pantau()) or penilaian_id in (select private.kk_penilaian_saya()));

create index if not exists kk_penilaian_komponen on sipintas.kk_penilaian (komponen_id);

-- Rekap satu periode (admin & pemantau KK). Periode disaring di awal.
create or replace function sipintas.kk_rekap(p_periode_id uuid)
returns table (kelompok_id uuid, kelompok_no smallint, lokasi text, mahasiswa_id uuid, nim text, nama text, status text,
               komponen jsonb, lengkap boolean, semua_final boolean, nilai_akhir numeric, huruf text)
language sql stable security definer set search_path = '' as $$
  with ok as (select private.kk_pantau() as boleh),
  kom as (
    select k.id, k.kode, k.bobot,
           (select sum(b.bobot) from sipintas.kk_butir b where b.komponen_id = k.id) as sb,
           (select count(*) from sipintas.kk_butir b where b.komponen_id = k.id)::int as nb
    from sipintas.kk_komponen k, ok where k.periode_id = p_periode_id and ok.boleh),
  ang as (
    select a.kelompok_id, kl.no, kl.lokasi, a.mahasiswa_id, a.status
    from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id, ok
    where a.periode_id = p_periode_id and ok.boleh),
  pen as (
    select p.id, p.kelompok_id, p.komponen_id, p.dikunci
    from sipintas.kk_penilaian p join sipintas.kk_kelompok kl on kl.id = p.kelompok_id
    where kl.periode_id = p_periode_id),
  nil as (
    select n.penilaian_id, n.mahasiswa_id, count(*)::int as terisi, sum(b.bobot * n.skor) as sbs, sum(b.bobot) as sbi
    from sipintas.kk_nilai n join sipintas.kk_butir b on b.id = n.butir_id
    where n.penilaian_id in (select id from pen)
    group by n.penilaian_id, n.mahasiswa_id),
  per as (
    select ang.kelompok_id, ang.mahasiswa_id, kom.kode, kom.nb,
           coalesce(nil.terisi, 0) as terisi, coalesce(pen.dikunci, false) as final,
           round(nil.sbs / nullif(nil.sbi, 0), 2) as nilai,
           nil.sbs / nullif(kom.sb, 0) * kom.bobot / 100 as kontribusi
    from ang cross join kom
    left join pen on pen.kelompok_id = ang.kelompok_id and pen.komponen_id = kom.id
    left join nil on nil.penilaian_id = pen.id and nil.mahasiswa_id = ang.mahasiswa_id),
  agg as (
    select per.kelompok_id, per.mahasiswa_id,
           jsonb_object_agg(per.kode, jsonb_build_object('nilai', per.nilai, 'kontribusi', round(per.kontribusi, 4),
              'terisi', per.terisi, 'jumlah_butir', per.nb, 'final', per.final)) as komponen,
           bool_and(per.terisi = per.nb) as lengkap, bool_and(per.final) as semua_final, sum(per.kontribusi) as total
    from per group by per.kelompok_id, per.mahasiswa_id)
  select ang.kelompok_id, ang.no, ang.lokasi, ang.mahasiswa_id, m.nim, o.nama, ang.status,
         agg.komponen, agg.lengkap, agg.semua_final,
         case when agg.lengkap then round(agg.total, 2) end,
         case when agg.lengkap then sipintas.huruf(agg.total, 'kk') end
  from ang join agg on agg.kelompok_id = ang.kelompok_id and agg.mahasiswa_id = ang.mahasiswa_id
  join core.orang o on o.id = ang.mahasiswa_id join core.mahasiswa m on m.orang_id = ang.mahasiswa_id
  order by ang.no, o.nama
$$;

-- ---------------------------------------------------------------- 3a. tabel lokasi
create table if not exists sipintas.kk_lokasi_set (
  id           uuid primary key default gen_random_uuid(),
  nama         text not null check (btrim(nama) <> ''),
  keterangan   text,
  sumber_file  text,
  crs_asal     text,                       -- CRS file asli (geometri disimpan WGS84)
  dibuat_oleh  uuid references core.orang(id),
  created_at   timestamptz not null default now()
);
create table if not exists sipintas.kk_lokasi (
  id      bigint generated always as identity primary key,
  set_id  uuid not null references sipintas.kk_lokasi_set(id) on delete cascade,
  fid     integer not null check (fid >= 0),          -- atribut "id" di file
  kode    text not null check (btrim(kode) <> ''),    -- atribut "lokasi" (A, B, …)
  luas    numeric,                                    -- atribut "luas" (satuan sesuai file, umumnya m²)
  geom    jsonb not null,                             -- GeoJSON Polygon/MultiPolygon, WGS84
  bbox    numeric[] not null check (array_length(bbox, 1) = 4),
  unique (set_id, fid),
  unique (set_id, kode)
);
alter table sipintas.kk_periode  add column if not exists lokasi_set_id uuid references sipintas.kk_lokasi_set(id);
alter table sipintas.kk_kelompok add column if not exists lokasi_id bigint references sipintas.kk_lokasi(id);
create unique index if not exists kk_kelompok_lokasi_unik on sipintas.kk_kelompok (periode_id, lokasi_id) where lokasi_id is not null;
comment on column sipintas.kk_kelompok.lokasi is 'Kode lokasi (teks). Bila lokasi_id terisi, diisi otomatis dari kk_lokasi.kode.';

-- lokasi_id harus dari set yang dipakai periode; teks lokasi mengikuti kode
create or replace function private.kk_isi_lokasi()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_kode text; v_set uuid;
begin
  if new.lokasi_id is not null then
    select l.kode, l.set_id into v_kode, v_set from sipintas.kk_lokasi l where l.id = new.lokasi_id;
    if v_set is distinct from (select p.lokasi_set_id from sipintas.kk_periode p where p.id = new.periode_id) then
      raise exception 'Lokasi bukan bagian set lokasi periode ini.' using errcode = '23514';
    end if;
    new.lokasi := v_kode;
  elsif tg_op = 'UPDATE' and old.lokasi_id is not null and new.lokasi is not distinct from old.lokasi then
    new.lokasi := null;
  end if;
  return new;
end $$;
drop trigger if exists trg_kk_lokasi on sipintas.kk_kelompok;
create trigger trg_kk_lokasi before insert or update of lokasi_id, lokasi on sipintas.kk_kelompok
  for each row execute function private.kk_isi_lokasi();

drop trigger if exists trg_audit on sipintas.kk_lokasi_set;
create trigger trg_audit after insert or update or delete on sipintas.kk_lokasi_set for each row execute function private.catat_audit();

alter table sipintas.kk_lokasi_set enable row level security;
alter table sipintas.kk_lokasi     enable row level security;
drop policy if exists kk_lokasi_set_baca on sipintas.kk_lokasi_set;
create policy kk_lokasi_set_baca on sipintas.kk_lokasi_set for select to authenticated using ((select private.orang_saya()) is not null);
drop policy if exists kk_lokasi_baca on sipintas.kk_lokasi;
create policy kk_lokasi_baca on sipintas.kk_lokasi for select to authenticated using ((select private.orang_saya()) is not null);
revoke all on sipintas.kk_lokasi_set, sipintas.kk_lokasi from public, anon, authenticated;
grant select on sipintas.kk_lokasi_set, sipintas.kk_lokasi to authenticated;
grant all on sipintas.kk_lokasi_set, sipintas.kk_lokasi to service_role;
-- lokasi_id hanya lewat RPC (kk_atur_lokasi); teks lokasi & catatan boleh diubah admin langsung
revoke update on sipintas.kk_kelompok from authenticated;
grant update (lokasi, catatan) on sipintas.kk_kelompok to authenticated;

-- ---------------------------------------------------------------- 3b. RPC lokasi
-- Fitur: [{ "fid": 0, "kode": "A", "luas": 12345.6, "geom": {GeoJSON Polygon/MultiPolygon WGS84} }, …]
create or replace function sipintas.kk_simpan_lokasi_set(
  p_nama text, p_fitur jsonb, p_sumber text default null, p_crs text default null, p_periode_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_set uuid; f jsonb; i int := 0; v_g jsonb; v_x numeric[]; v_y numeric[]; v_kode text; v_cocok int := 0;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if coalesce(btrim(p_nama), '') = '' then raise exception 'Nama set lokasi wajib diisi.' using errcode = '22023'; end if;
  if p_fitur is null or jsonb_typeof(p_fitur) <> 'array' or jsonb_array_length(p_fitur) = 0 then
    raise exception 'File tidak berisi poligon.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_fitur) > 2000 then raise exception 'Maksimal 2000 poligon per set.' using errcode = '22023'; end if;
  if pg_column_size(p_fitur) > 20 * 1024 * 1024 then raise exception 'Data geometri terlalu besar (maks. 20 MB).' using errcode = '22023'; end if;

  insert into sipintas.kk_lokasi_set (nama, sumber_file, crs_asal, dibuat_oleh)
  values (btrim(p_nama), p_sumber, p_crs, private.orang_saya()) returning id into v_set;

  for f in select value from jsonb_array_elements(p_fitur) loop
    i := i + 1;
    v_g := f -> 'geom';
    if v_g is null or v_g ->> 'type' not in ('Polygon', 'MultiPolygon') or jsonb_typeof(v_g -> 'coordinates') <> 'array' then
      raise exception 'Fitur ke-%: geometri harus Polygon/MultiPolygon.', i using errcode = '22023';
    end if;
    if coalesce(f ->> 'fid', '') !~ '^[0-9]+$' then raise exception 'Fitur ke-%: atribut id harus bilangan bulat ≥ 0.', i using errcode = '22023'; end if;
    v_kode := upper(btrim(coalesce(f ->> 'kode', '')));
    if v_kode = '' then raise exception 'Fitur ke-%: atribut lokasi kosong.', i using errcode = '22023'; end if;
    -- semua koordinat harus lon/lat WGS84
    select array_agg((c -> 0)::numeric), array_agg((c -> 1)::numeric) into v_x, v_y
    from jsonb_path_query(v_g -> 'coordinates', 'lax $.** ? (@.type() == "array" && @.size() >= 2 && @[0].type() == "number")') c;
    if v_x is null or exists (select 1 from unnest(v_x) x where x < -180 or x > 180)
                   or exists (select 1 from unnest(v_y) y where y < -90 or y > 90) then
      raise exception 'Fitur ke-% (%): koordinat bukan lon/lat WGS84.', i, v_kode using errcode = '22023';
    end if;
    begin
      insert into sipintas.kk_lokasi (set_id, fid, kode, luas, geom, bbox)
      values (v_set, (f ->> 'fid')::int, v_kode, nullif(f ->> 'luas', '')::numeric, v_g,
              array[(select min(x) from unnest(v_x) x), (select min(y) from unnest(v_y) y),
                    (select max(x) from unnest(v_x) x), (select max(y) from unnest(v_y) y)]);
    exception when unique_violation then
      raise exception 'Fitur ke-%: id % atau lokasi % ganda di file.', i, f ->> 'fid', v_kode using errcode = '23505';
    end;
  end loop;

  if p_periode_id is not null then
    v_cocok := (sipintas.kk_pakai_lokasi_set(p_periode_id, v_set) ->> 'dicocokkan')::int;
  end if;
  return jsonb_build_object('set_id', v_set, 'jumlah', i, 'dicocokkan', v_cocok);
end $$;

-- Pakai set untuk periode; kelompok yang teks lokasinya sama dengan kode poligon langsung dihubungkan
create or replace function sipintas.kk_pakai_lokasi_set(p_periode_id uuid, p_set_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare n int := 0;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_set_id is not null and not exists (select 1 from sipintas.kk_lokasi_set where id = p_set_id) then
    raise exception 'Set lokasi tidak ditemukan.' using errcode = 'P0002';
  end if;
  update sipintas.kk_kelompok set lokasi_id = null where periode_id = p_periode_id and lokasi_id is not null
    and lokasi_id not in (select id from sipintas.kk_lokasi where set_id = p_set_id);
  update sipintas.kk_periode set lokasi_set_id = p_set_id where id = p_periode_id;
  if not found then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  with cocok as (
    select distinct on (l.id) k.id as kid, l.id as lid
    from sipintas.kk_kelompok k join sipintas.kk_lokasi l on l.set_id = p_set_id and upper(btrim(k.lokasi)) = l.kode
    where k.periode_id = p_periode_id and k.lokasi_id is null
      and not exists (select 1 from sipintas.kk_kelompok x where x.periode_id = p_periode_id and x.lokasi_id = l.id)
    order by l.id, k.no)
  update sipintas.kk_kelompok k set lokasi_id = c.lid from cocok c where k.id = c.kid;
  get diagnostics n = row_count;
  return jsonb_build_object('dicocokkan', n);
end $$;

-- Tetapkan / lepas lokasi satu kelompok. p_pindah = true memindahkan lokasi dari kelompok lain.
create or replace function sipintas.kk_atur_lokasi(p_kelompok_id uuid, p_lokasi_id bigint, p_pindah boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_per uuid; v_lain record;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  select periode_id into v_per from sipintas.kk_kelompok where id = p_kelompok_id;
  if v_per is null then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if p_lokasi_id is not null then
    select k.id, k.no into v_lain from sipintas.kk_kelompok k where k.periode_id = v_per and k.lokasi_id = p_lokasi_id and k.id <> p_kelompok_id;
    if found then
      if not p_pindah then
        raise exception 'Lokasi ini sudah dipakai Kelompok %.', v_lain.no using errcode = '23505';
      end if;
      update sipintas.kk_kelompok set lokasi_id = null where id = v_lain.id;
    end if;
  end if;
  update sipintas.kk_kelompok set lokasi_id = p_lokasi_id where id = p_kelompok_id;
  return jsonb_build_object('kelompok_id', p_kelompok_id, 'lokasi_id', p_lokasi_id, 'dilepas_dari', v_lain.no);
end $$;

create or replace function sipintas.kk_hapus_lokasi_set(p_set_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if exists (select 1 from sipintas.kk_periode where lokasi_set_id = p_set_id) then
    raise exception 'Set lokasi masih dipakai periode lain; lepaskan dulu.' using errcode = '23503';
  end if;
  delete from sipintas.kk_lokasi_set where id = p_set_id;
end $$;

-- ---------------------------------------------------------------- 2a. penilai interaktif
-- p_data = [ { "kelompok_id": "…", "komponen_id": 3, "penilai_id": "…" | null }, … ]
create or replace function sipintas.kk_atur_penilai(p_periode_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_kel uuid; v_komp int; v_pen uuid; v_ada record; n int := 0; galat jsonb := '[]';
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for r in select value from jsonb_array_elements(p_data) loop
    v_kel := (r ->> 'kelompok_id')::uuid; v_komp := (r ->> 'komponen_id')::int; v_pen := nullif(r ->> 'penilai_id', '')::uuid;
    if not exists (select 1 from sipintas.kk_kelompok where id = v_kel and periode_id = p_periode_id)
       or not exists (select 1 from sipintas.kk_komponen where id = v_komp and periode_id = p_periode_id and pengisi = 'penilai') then
      raise exception 'Kelompok/komponen tidak termasuk periode ini.' using errcode = '22023';
    end if;
    select p.*, kl.no, k.nama as komp into v_ada from sipintas.kk_penilaian p
      join sipintas.kk_kelompok kl on kl.id = p.kelompok_id join sipintas.kk_komponen k on k.id = p.komponen_id
     where p.kelompok_id = v_kel and p.komponen_id = v_komp;
    if found then
      if v_ada.penilai_id is not distinct from v_pen then continue; end if;
      if v_ada.dikunci then
        galat := galat || jsonb_build_object('pesan', format('Kelompok %s – %s: nilai sudah final; buka kunci dulu untuk mengganti penilai.', v_ada.no, v_ada.komp));
        continue;
      end if;
      if v_pen is null and not exists (select 1 from sipintas.kk_nilai where penilaian_id = v_ada.id) then
        delete from sipintas.kk_penilaian where id = v_ada.id;
      else
        update sipintas.kk_penilaian set penilai_id = v_pen where id = v_ada.id;
      end if;
    elsif v_pen is not null then
      insert into sipintas.kk_penilaian (kelompok_id, komponen_id, penilai_id) values (v_kel, v_komp, v_pen);
    else
      continue;
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('diubah', n, 'galat', galat);
end $$;

-- ---------------------------------------------------------------- 2b. impor CSV: kelompok, nim, nama, email
create or replace function sipintas.kk_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; i int := 0; v_baris int; v_kel int; v_nim text; v_nama text; v_email text; v_mhs uuid; v_ada record; v_teks text;
  galat jsonb := '[]'; warn jsonb := '[]'; g record; v_kid uuid;
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kk_periode where id = p_periode_id) then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists kk_imp2 (baris int, kelompok int, nim text, nama text, email text, mahasiswa_id uuid) on commit drop;
  truncate pg_temp.kk_imp2;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    if jsonb_typeof(r) <> 'object' then galat := galat || jsonb_build_object('baris', v_baris, 'pesan', 'Baris tidak valid'); continue; end if;
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1–999)', v_teks)); continue;
    end if;
    v_kel := v_teks::int;
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 23/521212/TK/57490', r ->> 'nim')); continue;
    end if;
    if exists (select 1 from pg_temp.kk_imp2 t where t.nim = v_nim) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali di file', v_nim)); continue;
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(r ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(r ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email "%s" tidak valid', v_email)); continue;
    end if;
    v_mhs := (select m.orang_id from core.mahasiswa m where m.nim = v_nim);
    if v_mhs is null then
      if v_nama is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s belum terdaftar; kolom nama wajib diisi', v_nim)); continue;
      end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email %s sudah dipakai orang lain', v_email)); continue;
      end if;
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Mahasiswa baru akan dibuat: %s – %s', v_nim, v_nama));
    elsif v_nama is not null and lower(v_nama) <> lower((select o.nama from core.orang o where o.id = v_mhs)) then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan',
                format('Nama di file "%s" berbeda dengan data "%s" (dipakai data yang ada)', v_nama, (select o.nama from core.orang o where o.id = v_mhs)));
    end if;
    insert into pg_temp.kk_imp2 values (v_baris, v_kel, v_nim, v_nama, v_email, v_mhs);
  end loop;

  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.kk_imp2 t
           join sipintas.kk_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
               join core.mahasiswa m on m.orang_id = n.mahasiswa_id where p.kelompok_id = g.kelompok_id and m.nim = g.nim) then
      galat := galat || jsonb_build_object('baris', g.baris, 'pesan',
                 format('%s sudah punya nilai di kelompok %s; tidak bisa dipindah ke kelompok %s', g.nim, g.no_lama, g.kelompok));
    else
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan', format('%s dipindah dari kelompok %s ke %s', g.nim, g.no_lama, g.kelompok));
    end if;
  end loop;
  if p_ganti then
    for g in select kl.no, m.nim, exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                                         where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp2 t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('%s (kelompok %s) tidak ada di file → %s', g.nim, g.no,
                case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kk_imp2), 'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp2),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.kk_imp2 t
                           where not exists (select 1 from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.kk_imp2 where mahasiswa_id is null)),
      'galat', galat, 'peringatan', warn);
  end if;

  for g in select distinct t.kelompok from pg_temp.kk_imp2 t loop
    if not exists (select 1 from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok) then
      insert into sipintas.kk_kelompok (periode_id, no) values (p_periode_id, g.kelompok);
      n_kel_baru := n_kel_baru + 1;
    end if;
  end loop;
  for g in select * from pg_temp.kk_imp2 t order by t.kelompok, t.baris loop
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
    update pg_temp.kk_imp2 set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;
  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp2 t where t.mahasiswa_id = a.mahasiswa_id) loop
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
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kk_imp2), 'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp2),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------- view: tambah lokasi_id
drop view if exists sipintas.v_kk_kartu;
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
            else 'belum' end as status,
       kl.lokasi_id
from sipintas.kk_penilaian p
join sipintas.kk_kelompok kl on kl.id = p.kelompok_id
join sipintas.kk_komponen k on k.id = p.komponen_id
left join core.orang o on o.id = p.penilai_id
left join core.dosen d on d.orang_id = p.penilai_id;

create view sipintas.v_kk_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status)
                         order by a.urutan nulls last, o.nama)
          from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.kelompok_id) as anggota
from sipintas.v_kk_penilaian v
join sipintas.kk_periode per on per.id = v.periode_id
where v.penilai_id = private.orang_saya() and v.pengisi = 'penilai' and v.dibuka;
grant select on sipintas.v_kk_penilaian, sipintas.v_kk_kartu to authenticated;

-- ---------------------------------------------------------------- grant RPC
revoke execute on function sipintas.kk_rekap(uuid), sipintas.kk_simpan_lokasi_set(text, jsonb, text, text, uuid),
  sipintas.kk_pakai_lokasi_set(uuid, uuid), sipintas.kk_atur_lokasi(uuid, bigint, boolean), sipintas.kk_hapus_lokasi_set(uuid),
  sipintas.kk_atur_penilai(uuid, jsonb) from public, anon;
grant execute on function sipintas.kk_rekap(uuid), sipintas.kk_simpan_lokasi_set(text, jsonb, text, text, uuid),
  sipintas.kk_pakai_lokasi_set(uuid, uuid), sipintas.kk_atur_lokasi(uuid, bigint, boolean), sipintas.kk_hapus_lokasi_set(uuid),
  sipintas.kk_atur_penilai(uuid, jsonb) to authenticated;
grant execute on all functions in schema sipintas, private to service_role;
