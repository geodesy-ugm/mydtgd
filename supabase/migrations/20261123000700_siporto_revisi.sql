-- =====================================================================
-- SIPORTO — revisi 23 Nov 2026 (sore), setelah 20261123000600_siporto.sql. Aman dijalankan ulang.
--   1. Semester yang dibuka untuk pembuatan portofolio diatur admin (default: hanya semester aktif).
--   2. Kurikulum 2026 S1 berlaku untuk semua angkatan (lensa default portofolio mahasiswa = K2026).
--   3. Rekap prodi per tahun akademik ATAU per semester; time series per tahun atau per semester.
--   4. Nilai mencurigakan (< 0 atau > 100) ditandai + daftar & koreksi oleh admin (tercatat di koreksi_nilai).
-- =====================================================================

-- ---------------------------------------------------------------- 1. semester dibuka
alter table siporto.pengaturan add column if not exists semester_buka text[] not null default '{}';
do $$ begin
  alter table siporto.pengaturan add constraint pengaturan_semester_buka_cek
    check (array_to_string(semester_buka, ',') ~ '^((19|20)[0-9]{2}-[12](,(19|20)[0-9]{2}-[12])*)?$');
exception when duplicate_object then null; end $$;
comment on column siporto.pengaturan.semester_buka is
  'Semester selain semester aktif yang dibuka admin untuk pembuatan portofolio oleh dosen. Semester aktif selalu dibuka.';

create or replace function private.sp_semester_dibuka(p text)
returns boolean language sql stable security definer set search_path = '' as $$
  select p = g.semester_aktif or p = any (g.semester_buka) from siporto.pengaturan g where g.id
$$;

-- admin: semua; dosen: semester dibuka (aktif + yang dibuka admin), sebagai pengampu atau MK tanpa pengampu
create or replace function private.sp_boleh_isi(p_penawaran uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare w record;
begin
  select * into w from siporto.penawaran where id = p_penawaran;
  if not found then return null; end if;
  if private.sp_admin() then return 'admin'; end if;
  if not private.sp_dosen() then return null; end if;
  if not coalesce(private.sp_semester_dibuka(w.semester), false) then return null; end if;
  if private.sp_pengampu(p_penawaran) then return 'pengampu'; end if;
  if not exists (select 1 from siporto.pengampu g where g.penawaran_id = p_penawaran) then return 'tanpa_pengampu'; end if;
  return null;
end $$;

create or replace function siporto.ambil_mk(p_semester text, p_mk_id uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_boleh(); v_adm boolean := private.sp_admin(); v_w uuid;
begin
  if p_semester !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester tidak valid.'; end if;
  if not v_adm then
    if not private.sp_dosen() then raise exception 'Hanya dosen yang dapat mengambil mata kuliah.' using errcode = '42501'; end if;
    if not coalesce(private.sp_semester_dibuka(p_semester), false) then
      raise exception '% belum dibuka untuk pembuatan portofolio. Hubungi admin SIPORTO.', private.sp_label_semester(p_semester);
    end if;
  end if;
  if not exists (select 1 from siporto.mata_kuliah m where m.id = p_mk_id and m.aktif and m.sumber_sipintas is null) then
    raise exception 'Mata kuliah tidak ditemukan atau tidak aktif.';
  end if;
  insert into siporto.penawaran (semester, mk_id, sumber) values (p_semester, p_mk_id, 'dosen')
  on conflict (semester, mk_id) do nothing;
  select id into v_w from siporto.penawaran where semester = p_semester and mk_id = p_mk_id;
  if exists (select 1 from siporto.pengampu g where g.penawaran_id = v_w and g.orang_id = v_me) then return v_w; end if;
  if exists (select 1 from siporto.pengampu g where g.penawaran_id = v_w) and not v_adm then
    raise exception 'Mata kuliah ini sudah memiliki dosen pengampu pada semester tersebut. Hubungi admin SIPORTO bila Anda juga mengampu.';
  end if;
  if not v_adm or private.sp_dosen() then
    insert into siporto.pengampu (penawaran_id, orang_id, urutan)
    values (v_w, v_me, coalesce((select max(urutan) from siporto.pengampu where penawaran_id = v_w), 0) + 1)
    on conflict do nothing;
  end if;
  return v_w;
end $$;

create or replace function siporto.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.orang_saya(); v_lvl text; g siporto.pengaturan;
begin
  if v_id is null then return null; end if;
  v_lvl := private.sp_level();
  if v_lvl is null then return null; end if;
  select * into g from siporto.pengaturan where id;
  return (select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'level', v_lvl, 'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'dosen', d.orang_id is not null and d.status in ('Aktif',''), 'kode_dosen', d.kode_dosen,
      'semester_aktif', g.semester_aktif, 'label_semester', private.sp_label_semester(g.semester_aktif),
      'semester_buka', to_jsonb(array(select distinct x from unnest(g.semester_aktif || g.semester_buka) x order by x desc)),
      'standar', g.standar)
    from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = v_id);
end $$;

-- p = {semester_aktif, standar, semester_buka: ["2025-2", …]} (semester_buka opsional)
create or replace function siporto.simpan_pengaturan(p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_admin('mengubah pengaturan'); v_buka text[];
begin
  if (p ->> 'semester_aktif') !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester aktif tidak valid (format 2026-1).'; end if;
  if nullif(p ->> 'standar', '') is not null and ((p ->> 'standar')::numeric < 0 or (p ->> 'standar')::numeric > 100) then
    raise exception 'Standar harus 0–100.';
  end if;
  if p ? 'semester_buka' then
    if jsonb_typeof(p -> 'semester_buka') <> 'array' then raise exception 'semester_buka harus berupa daftar.'; end if;
    v_buka := array(select distinct btrim(x) from jsonb_array_elements_text(p -> 'semester_buka') x
                    where btrim(x) <> '' and btrim(x) <> p ->> 'semester_aktif' order by 1);
    if exists (select 1 from unnest(v_buka) x where x !~ '^(19|20)[0-9]{2}-[12]$') then raise exception 'Kode semester dibuka tidak valid.'; end if;
  end if;
  update siporto.pengaturan set semester_aktif = p ->> 'semester_aktif',
    standar = coalesce(nullif(p ->> 'standar', '')::numeric, standar),
    semester_buka = coalesce(v_buka, semester_buka), diubah_oleh = v_me, updated_at = now()
  where id;
end $$;

-- ---------------------------------------------------------------- 2. K2026 S1 untuk semua angkatan
update siporto.kurikulum set angkatan_mulai = null,
  catatan = coalesce(catatan, 'Berlaku untuk semua angkatan mulai 2026/2027 (angkatan 2023–2025 lewat ekuivalensi).')
where id = 'S1-2026';

-- ---------------------------------------------------------------- 3. rekap prodi per tahun / per semester
drop function if exists siporto.rekap_prodi(text, int, text);
create or replace function siporto.rekap_prodi(p_jenjang text, p_tahun int, p_lensa text default null, p_semester text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lensa text; v_th int := p_tahun; v_sem text := nullif(p_semester, '');
begin
  perform private.sp_cek_boleh();
  if v_sem is not null then
    if v_sem !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester tidak valid.'; end if;
    v_th := left(v_sem, 4)::int;
  end if;
  v_lensa := coalesce(nullif(p_lensa, ''), (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang and k.tahun <= v_th order by k.tahun desc limit 1),
                      (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang order by k.tahun limit 1));
  if not exists (select 1 from siporto.kurikulum k where k.id = v_lensa and k.jenjang = p_jenjang) then raise exception 'Kurikulum lensa tidak valid.'; end if;
  return (
    with kls as (
      select p.id, w.semester, m.kode, m.nama, p.kelas, m.kurikulum_id, p.sumber
      from siporto.portofolio p join siporto.penawaran w on w.id = p.penawaran_id
      join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
      where k.jenjang = p_jenjang and m.sumber_sipintas is null
        and (case when v_sem is null then left(w.semester, 4)::int = v_th else w.semester = v_sem end)),
    cap as (select c.* from private.sp_capaian_lensa(v_lensa) c join kls on kls.id = c.portofolio_id)
    select jsonb_build_object(
      'jenjang', p_jenjang, 'tahun', v_th, 'semester', v_sem, 'label', coalesce(private.sp_label_semester(v_sem), v_th || '/' || (v_th + 1)),
      'lensa', v_lensa,
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', kls.id, 'semester', kls.semester, 'kode', kls.kode, 'nama', kls.nama, 'kelas', kls.kelas,
                                 'kurikulum_id', kls.kurikulum_id, 'sumber', kls.sumber,
                                 'curiga', (select count(*) from siporto.nilai_mahasiswa nm where nm.portofolio_id = kls.id and (nm.nilai > 100 or nm.nilai < 0)),
                                 'cpl', coalesce((select jsonb_object_agg(c.kode, round(c.nilai, 2)) from cap c where c.portofolio_id = kls.id and c.jenis = 'cpl'), '{}'),
                                 'pi', coalesce((select jsonb_object_agg(c.kode, round(c.nilai, 2)) from cap c where c.portofolio_id = kls.id and c.jenis = 'pi'), '{}'))
                                 order by kls.semester, kls.nama, kls.kelas) from kls), '[]'),
      'rata', jsonb_build_object(
        'cpl', coalesce((select jsonb_object_agg(kode, n) from (select c.kode, round(avg(round(c.nilai, 2)), 2) n from cap c where c.jenis = 'cpl' group by c.kode) q), '{}'),
        'pi', coalesce((select jsonb_object_agg(kode, n) from (select c.kode, round(avg(round(c.nilai, 2)), 2) n from cap c where c.jenis = 'pi' group by c.kode) q), '{}')),
      'n_konversi', (select count(*) from kls where kls.kurikulum_id <> v_lensa)));
end $$;

drop function if exists siporto.tren_prodi(text, int, int, text);
-- p_per = 'tahun' (Gasal + Genap digabung) atau 'semester'. Hasil: {lensa, per, periode: [{kode, label, kelas, cpl, pi}]}
create or replace function siporto.tren_prodi(p_jenjang text, p_awal int, p_akhir int, p_lensa text default null, p_per text default 'tahun')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lensa text; v_per text := case when p_per = 'semester' then 'semester' else 'tahun' end;
begin
  perform private.sp_cek_boleh();
  if p_awal > p_akhir then raise exception 'Tahun awal melebihi tahun akhir.'; end if;
  v_lensa := coalesce(nullif(p_lensa, ''), (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang and k.tahun <= p_akhir order by k.tahun desc limit 1),
                      (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang order by k.tahun limit 1));
  if not exists (select 1 from siporto.kurikulum k where k.id = v_lensa and k.jenjang = p_jenjang) then raise exception 'Kurikulum lensa tidak valid.'; end if;
  return (
    with kls as (
      select p.id, case when v_per = 'semester' then w.semester else left(w.semester, 4) end per
      from siporto.portofolio p join siporto.penawaran w on w.id = p.penawaran_id
      join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
      where k.jenjang = p_jenjang and left(w.semester, 4)::int between p_awal and p_akhir and m.sumber_sipintas is null),
    agg as (
      select kls.per, c.jenis, c.kode, round(avg(round(c.nilai, 2)), 2) v
      from private.sp_capaian_lensa(v_lensa) c join kls on kls.id = c.portofolio_id
      group by kls.per, c.jenis, c.kode)
    select jsonb_build_object('lensa', v_lensa, 'per', v_per, 'periode', coalesce((
      select jsonb_agg(jsonb_build_object('kode', t.per,
               'label', case when v_per = 'semester' then private.sp_label_semester(t.per) else t.per || '/' || (t.per::int + 1) end,
               'kelas', t.n,
               'cpl', coalesce((select jsonb_object_agg(a.kode, a.v) from agg a where a.per = t.per and a.jenis = 'cpl'), '{}'),
               'pi', coalesce((select jsonb_object_agg(a.kode, a.v) from agg a where a.per = t.per and a.jenis = 'pi'), '{}')) order by t.per)
      from (select per, count(*) n from kls group by per) t), '[]')));
end $$;

-- ---------------------------------------------------------------- 4. nilai mencurigakan & koreksi
create table if not exists siporto.koreksi_nilai (
  id             bigint generated always as identity primary key,
  portofolio_id  uuid not null references siporto.portofolio(id) on delete cascade,
  nim            text,                       -- null = capaian kelas
  jenis          text not null check (jenis in ('pi','cpl','cpmk')),
  kode           text not null,
  nilai_lama     numeric,
  nilai_baru     numeric not null,
  catatan        text,
  oleh           uuid references core.orang(id),
  created_at     timestamptz not null default now()
);
alter table siporto.koreksi_nilai enable row level security;
revoke all on siporto.koreksi_nilai from public, anon, authenticated;

-- Daftar nilai < 0 atau > 100: PI mahasiswa dan capaian kelas (admin SIPORTO).
create or replace function siporto.nilai_curiga(p_jenjang text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('melihat daftar nilai mencurigakan');
  return coalesce((
    select jsonb_agg(x order by x ->> 'semester', x ->> 'nama', x ->> 'kelas', x ->> 'nim', x ->> 'kode')
    from (
      select jsonb_build_object('portofolio_id', p.id, 'semester', w.semester, 'jenjang', k.jenjang, 'kode_mk', m.kode, 'nama', m.nama,
               'kelas', p.kelas, 'sumber', p.sumber, 'nim', nm.nim, 'nama_mhs', sm.nama, 'jenis', 'pi', 'kode', nm.pi, 'nilai', nm.nilai) x
      from siporto.nilai_mahasiswa nm
      join siporto.portofolio p on p.id = nm.portofolio_id join siporto.penawaran w on w.id = p.penawaran_id
      join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
      left join siporto.mahasiswa sm on sm.nim = nm.nim
      where (nm.nilai > 100 or nm.nilai < 0) and (p_jenjang is null or k.jenjang = p_jenjang)
      union all
      select jsonb_build_object('portofolio_id', p.id, 'semester', w.semester, 'jenjang', k.jenjang, 'kode_mk', m.kode, 'nama', m.nama,
               'kelas', p.kelas, 'sumber', p.sumber, 'nim', null, 'nama_mhs', '(capaian kelas)', 'jenis', c.jenis, 'kode', c.kode, 'nilai', c.nilai)
      from siporto.capaian_kelas c
      join siporto.portofolio p on p.id = c.portofolio_id join siporto.penawaran w on w.id = p.penawaran_id
      join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
      where (c.nilai > 100 or c.nilai < 0) and (p_jenjang is null or k.jenjang = p_jenjang)) q), '[]');
end $$;

-- Koreksi nilai oleh admin. p_rows = [{portofolio_id, nim (kosong = capaian kelas), jenis 'pi'|'cpl'|'cpmk', kode, nilai, catatan?}]
-- Nilai baru 0–100. Setiap koreksi dicatat di siporto.koreksi_nilai (nilai lama → baru). Capaian kelas lain TIDAK dihitung ulang.
create or replace function siporto.koreksi_nilai(p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_admin('mengoreksi nilai'); r jsonb; i int := 0; n int := 0; v_lama numeric; v_baru numeric;
        v_nim text; v_jenis text; v_kode text; v_p uuid; v_gal jsonb := '[]';
begin
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Tidak ada baris koreksi.'; end if;
  if jsonb_array_length(p_rows) > 2000 then raise exception 'Maksimal 2000 baris per koreksi.'; end if;
  for r in select x from jsonb_array_elements(p_rows) x loop
    i := i + 1;
    begin
      v_p := (r ->> 'portofolio_id')::uuid;
      v_nim := nullif(upper(btrim(coalesce(r ->> 'nim', ''))), '');
      v_jenis := lower(coalesce(nullif(btrim(r ->> 'jenis'), ''), 'pi'));
      v_kode := lower(btrim(coalesce(r ->> 'kode', '')));
      v_baru := replace(btrim(r ->> 'nilai'), ',', '.')::numeric;
      if v_baru is null or v_baru < 0 or v_baru > 100 then raise exception 'nilai baru harus 0–100'; end if;
      if v_nim is not null then
        if v_jenis <> 'pi' then raise exception 'nilai mahasiswa hanya untuk jenis pi'; end if;
        select nilai into v_lama from siporto.nilai_mahasiswa where portofolio_id = v_p and nim = v_nim and pi = v_kode;
        if not found then raise exception 'nilai % PI % tidak ditemukan di portofolio ini', v_nim, v_kode; end if;
        update siporto.nilai_mahasiswa set nilai = round(v_baru, 2) where portofolio_id = v_p and nim = v_nim and pi = v_kode;
      else
        select nilai into v_lama from siporto.capaian_kelas where portofolio_id = v_p and jenis = v_jenis and kode = v_kode;
        if not found then raise exception 'capaian kelas % % tidak ditemukan', v_jenis, v_kode; end if;
        update siporto.capaian_kelas set nilai = round(v_baru, 2) where portofolio_id = v_p and jenis = v_jenis and kode = v_kode;
      end if;
      insert into siporto.koreksi_nilai (portofolio_id, nim, jenis, kode, nilai_lama, nilai_baru, catatan, oleh)
      values (v_p, v_nim, v_jenis, v_kode, v_lama, round(v_baru, 2), private.sp_teks(r ->> 'catatan', 500), v_me);
      n := n + 1;
    exception when others then
      v_gal := v_gal || jsonb_build_object('baris', i, 'pesan', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('dikoreksi', n, 'galat', v_gal);
end $$;

-- ---------------------------------------------------------------- grant
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'siporto' loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sp\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
