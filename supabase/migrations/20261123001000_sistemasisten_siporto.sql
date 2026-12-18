-- =====================================================================
-- MyDTGD v2.0 — Sistem Asisten: mata kuliah bersumber dari SIPORTO (sumber tunggal)
-- Jalankan SETELAH 20261123000400/0500 (sistemasisten) dan 20261123000600–0800 (siporto).
--
-- • Daftar MK untuk mengajukan kebutuhan asisten = penawaran SIPORTO pada semester periode
--   (Gasal 26/27 → 2026-1, Genap 25/26 → 2025-2), dibaca lewat private.sp_mk_semester().
-- • simpan_kelas hanya menerima MK yang ditawarkan di SIPORTO pada semester itu; kode, nama, SKS
--   diambil dari SIPORTO (bukan ketikan bebas). Bila di SIPORTO MK itu sudah punya pengampu, dosen
--   non-admin hanya dapat mengajukan bila ia salah satu pengampunya.
-- • kelas.mk_siporto menyimpan id MK SIPORTO; sistemasisten.mata_kuliah tinggal salinan (cache)
--   untuk relasi & data lama. Kelas lama yang MK-nya tidak ada di SIPORTO tetap utuh (boleh diubah
--   isian lain tanpa mengganti MK).
-- • RPC admin sinkron_mk_siporto(periode): hubungkan kelas periode itu ke SIPORTO menurut kode,
--   samakan nama MK, laporkan yang tidak ditemukan. Dijalankan sekali di akhir migrasi ini.
-- • Tidak ada penulisan balik ke schema siporto.
-- =====================================================================

-- ---------------------------------------------------------------- struktur
alter table sistemasisten.mata_kuliah drop constraint if exists mata_kuliah_kode_check;
alter table sistemasisten.mata_kuliah add constraint mata_kuliah_kode_check check (kode ~ '^[A-Z0-9][A-Z0-9_.-]{2,23}$');
comment on table sistemasisten.mata_kuliah is
  'Salinan (cache) MK untuk relasi kelas & data lama. Sumber MK = SIPORTO (private.sp_mk_semester); diperbarui saat kelas disimpan / sinkron.';

alter table sistemasisten.kelas add column if not exists mk_siporto uuid;
comment on column sistemasisten.kelas.mk_siporto is 'siporto.mata_kuliah.id (tanpa FK lintas schema). Null = kelas lama yang belum terhubung ke SIPORTO.';
create index if not exists kelas_mk_siporto_idx on sistemasisten.kelas (mk_siporto);

-- ---------------------------------------------------------------- helper
-- Nama periode → kode semester SIPORTO: 'Gasal 26/27' → '2026-1', 'Genap 25/26' → '2025-2'.
create or replace function private.sa_semester_siporto(p_periode uuid)
returns text language sql stable security definer set search_path = '' as $$
  select '20' || substring(p.nama from 7 for 2) || case when p.nama like 'Gasal%' then '-1' else '-2' end
  from sistemasisten.periode p where p.id = p_periode
$$;

create or replace function private.sa_nama_semester(p_sem text)
returns text language sql immutable set search_path = '' as $$
  select case when p_sem ~ '^[0-9]{4}-[12]$' then
    case right(p_sem, 1) when '1' then 'Gasal ' else 'Genap ' end || left(p_sem, 4) || '/' || (left(p_sem, 4)::int + 1)
  else p_sem end
$$;

-- Hubungkan kelas satu periode ke SIPORTO (tanpa cek hak; dipanggil RPC admin / migrasi / impor).
create or replace function private.sa_sinkron_siporto(p_periode uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_sem  text := private.sa_semester_siporto(p_periode);
  v_mk   int;
  v_hub  int := 0;
  v_ubah int := 0;
  k      record;
  r      record;
begin
  if v_sem is null then raise exception 'Periode tidak ditemukan.'; end if;
  create temporary table if not exists sa_tmp_mk (mk_id uuid, kode text, nama text, sks smallint, smt smallint, kurikulum_id text) on commit drop;
  truncate pg_temp.sa_tmp_mk;
  insert into pg_temp.sa_tmp_mk select x.mk_id, x.kode, x.nama, x.sks, x.semester_kurikulum, x.kurikulum_id from private.sp_mk_semester(v_sem) x;
  select count(*) into v_mk from pg_temp.sa_tmp_mk;

  -- cache katalog: semua MK yang ditawarkan (SIPORTO menang untuk nama/SKS/semester)
  insert into sistemasisten.mata_kuliah (kode, nama, sks, semester)
  select distinct on (t.kode) t.kode, t.nama, t.sks, nullif(least(t.smt, 14), 0) from pg_temp.sa_tmp_mk t
  where t.kode ~ '^[A-Z0-9][A-Z0-9_.-]{2,23}$'
  order by t.kode, t.kurikulum_id desc
  on conflict (kode) do update set nama = excluded.nama, sks = excluded.sks, semester = excluded.semester, updated_at = now()
    where (sistemasisten.mata_kuliah.nama, sistemasisten.mata_kuliah.sks, sistemasisten.mata_kuliah.semester)
          is distinct from (excluded.nama, excluded.sks, excluded.semester);

  for k in select * from sistemasisten.kelas where periode_id = p_periode loop
    select t.* into r from pg_temp.sa_tmp_mk t
    where t.mk_id = k.mk_siporto or (k.mk_siporto is null and t.kode = k.kode_mk)
    order by (t.mk_id = k.mk_siporto) desc nulls last, t.kurikulum_id desc limit 1;
    if found then
      v_hub := v_hub + 1;
      if k.mk_siporto is distinct from r.mk_id or k.kode_mk <> r.kode or k.nama_mk <> r.nama then
        begin
          update sistemasisten.kelas set mk_siporto = r.mk_id, kode_mk = r.kode, nama_mk = r.nama where id = k.id;
          v_ubah := v_ubah + 1;
        exception when unique_violation then
          update sistemasisten.kelas set mk_siporto = r.mk_id, nama_mk = r.nama where id = k.id;
          v_ubah := v_ubah + 1;
        end;
      end if;
    end if;
  end loop;

  return jsonb_build_object(
    'semester', v_sem, 'nama_semester', private.sa_nama_semester(v_sem), 'mk_siporto', v_mk,
    'kelas', (select count(*) from sistemasisten.kelas where periode_id = p_periode),
    'terhubung', v_hub, 'diperbarui', v_ubah,
    'tidak_ada', coalesce((select jsonb_agg(jsonb_build_object('kode_mk', x.kode_mk, 'nama_mk', x.nama_mk, 'kelas', count_kelas) order by x.nama_mk)
                           from (select k2.kode_mk, min(k2.nama_mk) nama_mk, count(*) count_kelas from sistemasisten.kelas k2
                                 where k2.periode_id = p_periode
                                   and not exists (select 1 from pg_temp.sa_tmp_mk t where t.mk_id = k2.mk_siporto or t.kode = k2.kode_mk)
                                 group by k2.kode_mk) x), '[]'));
end $$;

-- ---------------------------------------------------------------- RPC: daftar MK SIPORTO untuk formulir kelas
-- Dosen/admin. Urutan: MK yang saya ampu (menurut SIPORTO) lebih dulu, lalu jenjang & nama.
create or replace function sistemasisten.mk_siporto(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sa_cek_boleh();
  v_p   uuid := coalesce(p_periode, private.sa_periode_aktif());
  v_sem text;
begin
  if not (private.sa_admin() or private.sa_dosen()) then
    raise exception 'Hanya dosen atau admin yang dapat melihat daftar MK SIPORTO.' using errcode = '42501';
  end if;
  v_sem := private.sa_semester_siporto(v_p);
  if v_sem is null then return jsonb_build_object('semester', null, 'nama_semester', null, 'mk', '[]'::jsonb); end if;
  return jsonb_build_object('semester', v_sem, 'nama_semester', private.sa_nama_semester(v_sem), 'mk', coalesce((
    select jsonb_agg(jsonb_build_object(
      'mk_id', x.mk_id, 'kode', x.kode, 'nama', x.nama, 'sks', x.sks, 'jenjang', x.jenjang, 'kurikulum_id', x.kurikulum_id,
      'semester_kurikulum', x.semester_kurikulum, 'pengampu', x.pengampu,
      'diampu_saya', x.pengampu @> jsonb_build_array(jsonb_build_object('orang_id', v_me)),
      'kelas', (select count(*) from sistemasisten.kelas k where k.periode_id = v_p and (k.mk_siporto = x.mk_id or k.kode_mk = x.kode)))
      order by (x.pengampu @> jsonb_build_array(jsonb_build_object('orang_id', v_me))) desc, x.jenjang, x.nama, x.kode)
    from private.sp_mk_semester(v_sem) x), '[]'));
end $$;

create or replace function sistemasisten.sinkron_mk_siporto(p_periode uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_p uuid := coalesce(p_periode, private.sa_periode_aktif());
begin
  perform private.sa_cek_admin('menyinkronkan mata kuliah dari SIPORTO');
  if v_p is null then raise exception 'Belum ada periode aktif.'; end if;
  return private.sa_sinkron_siporto(v_p);
end $$;

-- ---------------------------------------------------------------- daftar_kelas (+ mk_siporto)
create or replace function sistemasisten.daftar_kelas(p_periode uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := private.sa_cek_boleh();
  v_p  uuid := coalesce(p_periode, private.sa_periode_aktif());
  v_adm boolean := private.sa_admin();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', k.id, 'periode_id', k.periode_id, 'kode_mk', k.kode_mk, 'nama_mk', k.nama_mk, 'sks', mk.sks, 'kebutuhan', k.kebutuhan,
      'mk_siporto', k.mk_siporto,
      'kelas', k.kelas, 'hari', k.hari, 'jam_mulai', to_char(k.jam_mulai, 'HH24:MI'), 'jam_selesai', to_char(k.jam_selesai, 'HH24:MI'),
      'kuota_kelas', k.kuota_kelas, 'kuota_asisten', k.kuota_asisten, 'status', k.status, 'catatan', k.catatan,
      'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', dd.kode_dosen, 'nama', coalesce(dd.nama_gelar, o.nama), 'urutan', kd.urutan) order by kd.urutan)
                         from sistemasisten.kelas_dosen kd join core.orang o on o.id = kd.orang_id left join core.dosen dd on dd.orang_id = o.id
                         where kd.kelas_id = k.id), '[]'),
      'diterima', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status = 'diterima'),
      'pendaftar', (select count(*) from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.status <> 'ditolak'),
      'pengampu', exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me),
      'bisa_kelola', v_adm or exists (select 1 from sistemasisten.kelas_dosen kd where kd.kelas_id = k.id and kd.orang_id = v_me),
      'status_saya', (select d.status from sistemasisten.pendaftaran d where d.kelas_id = k.id and d.orang_id = v_me),
      'updated_at', k.updated_at)
      order by k.nama_mk, k.kode_mk, k.kelas)
    from sistemasisten.kelas k left join sistemasisten.mata_kuliah mk on mk.kode = k.kode_mk
    where k.periode_id = v_p), '[]');
end $$;

-- ---------------------------------------------------------------- simpan_kelas (MK dari SIPORTO)
-- p = {mk_id (uuid MK SIPORTO; atau kode_mk), kebutuhan, kelas, hari, jam_mulai, jam_selesai, kuota_kelas, kuota_asisten,
--      status, catatan, dosen:[orang_id …]}. Nama MK selalu dari SIPORTO.
create or replace function sistemasisten.simpan_kelas(p_id uuid, p jsonb, p_versi timestamptz default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.sa_cek_boleh();
  v_adm   boolean := private.sa_admin();
  v_id    uuid := p_id;
  v_k     sistemasisten.kelas;
  v_p     uuid;
  v_sem   text;
  v_mkid  uuid;
  v_kode  text := upper(regexp_replace(coalesce(p ->> 'kode_mk', ''), '\s', '', 'g'));
  v_nama  text;
  v_sks   smallint;
  v_smt   smallint;
  v_peng  jsonb;
  v_lama  boolean := false;
  v_dosen uuid[];
  v_jm    time; v_js time;
  r       record;
  i int;
begin
  if not (v_adm or private.sa_dosen()) then
    raise exception 'Hanya dosen atau admin yang dapat mengajukan kebutuhan asisten.' using errcode = '42501';
  end if;
  begin
    v_mkid := nullif(p ->> 'mk_id', '')::uuid;
  exception when invalid_text_representation then
    raise exception 'Pilihan mata kuliah tidak valid.';
  end;
  if v_id is not null then
    select * into v_k from sistemasisten.kelas where id = v_id for update;
    if not found then raise exception 'Kelas tidak ditemukan (mungkin sudah dihapus).'; end if;
    if not (v_adm or private.sa_pengampu(v_id)) then
      raise exception 'Hanya dosen pengampu kelas ini atau admin yang dapat mengubahnya.' using errcode = '42501';
    end if;
    if p_versi is not null and v_k.updated_at > p_versi + interval '1 second' then
      raise exception 'Data kelas ini baru saja diubah orang lain. Muat ulang lalu ulangi.' using errcode = '40001';
    end if;
    v_p := v_k.periode_id;
  else
    v_p := coalesce(nullif(p ->> 'periode_id', '')::uuid, private.sa_periode_aktif());
    if v_p is null then raise exception 'Belum ada periode aktif. Hubungi admin.'; end if;
  end if;
  if not v_adm and v_p is distinct from private.sa_periode_aktif() then
    raise exception 'Kelas periode sebelumnya hanya bisa diubah admin.' using errcode = '42501';
  end if;

  -- mata kuliah: harus ditawarkan di SIPORTO pada semester periode ini
  v_sem := private.sa_semester_siporto(v_p);
  select x.mk_id, x.kode, x.nama, x.sks, x.semester_kurikulum, x.pengampu into r
  from private.sp_mk_semester(v_sem) x
  where (v_mkid is not null and x.mk_id = v_mkid) or (v_mkid is null and v_kode <> '' and x.kode = v_kode)
  order by (x.mk_id = v_mkid) desc nulls last, x.kurikulum_id desc limit 1;
  if found then
    v_mkid := r.mk_id; v_kode := r.kode; v_nama := r.nama; v_sks := r.sks; v_smt := r.semester_kurikulum; v_peng := r.pengampu;
  else
    -- kelas lama yang belum terhubung: boleh disimpan selama MK-nya tidak diganti
    if v_id is not null and v_k.mk_siporto is null and (v_mkid is null and (v_kode = '' or v_kode = v_k.kode_mk)) then
      v_lama := true; v_kode := v_k.kode_mk; v_nama := v_k.nama_mk;
    elsif v_mkid is null and v_kode = '' then
      raise exception 'Pilih mata kuliah dari daftar penawaran SIPORTO.';
    else
      raise exception 'Mata kuliah % tidak ada di penawaran SIPORTO semester % (%). Minta admin SIPORTO menambahkannya di Kelola → Penawaran & pengampu.',
        coalesce(nullif(v_kode, ''), 'terpilih'), private.sa_nama_semester(v_sem), v_sem
        using hint = 'Daftar mata kuliah Sistem Asisten bersumber dari SIPORTO.';
    end if;
  end if;
  -- dosen non-admin: bila SIPORTO sudah mencatat pengampu MK ini, ia harus salah satunya (saat membuat / mengganti MK)
  if not v_lama and not v_adm and jsonb_array_length(coalesce(v_peng, '[]')) > 0
     and not (v_peng @> jsonb_build_array(jsonb_build_object('orang_id', v_me)))
     and (v_id is null or v_k.mk_siporto is distinct from v_mkid) then
    raise exception 'Di SIPORTO, % diampu oleh %. Hanya dosen pengampu tersebut (atau admin) yang dapat mengajukan asisten untuk MK ini.',
      v_nama, (select string_agg(coalesce(e ->> 'kode_dosen', e ->> 'nama'), ', ' order by (e ->> 'urutan')::int) from jsonb_array_elements(v_peng) e)
      using errcode = '42501';
  end if;

  if coalesce(p ->> 'kebutuhan', '') not in ('Asisten Praktikum','Tutor') then raise exception 'Kebutuhan harus Asisten Praktikum atau Tutor.'; end if;
  if private.sa_teks(p ->> 'kelas', 12) is null then raise exception 'Kelas wajib diisi (mis. A, B, IUP).'; end if;
  v_jm := nullif(p ->> 'jam_mulai', '')::time; v_js := nullif(p ->> 'jam_selesai', '')::time;
  if (v_jm is null) <> (v_js is null) or (v_js is not null and v_js <= v_jm) then raise exception 'Jam selesai harus setelah jam mulai.'; end if;
  if p ->> 'kebutuhan' = 'Asisten Praktikum' and (v_jm is null or nullif(p ->> 'hari', '') is null) then
    raise exception 'Hari dan jam praktikum wajib diisi.';
  end if;

  select coalesce(array_agg(x::uuid order by n), '{}') into v_dosen
  from jsonb_array_elements_text(coalesce(p -> 'dosen', '[]')) with ordinality as t(x, n) where nullif(x, '') is not null;
  if cardinality(v_dosen) = 0 then raise exception 'Pilih minimal satu dosen pengampu.'; end if;
  if cardinality(v_dosen) > 5 then raise exception 'Maksimal 5 dosen pengampu.'; end if;
  if (select count(distinct x) from unnest(v_dosen) x) <> cardinality(v_dosen) then raise exception 'Dosen pengampu tidak boleh ganda.'; end if;
  if exists (select 1 from unnest(v_dosen) x where not exists (select 1 from core.dosen d where d.orang_id = x)) then
    raise exception 'Pengampu harus dosen yang terdaftar.';
  end if;
  if not v_adm and not (v_me = any (v_dosen)) then
    raise exception 'Anda harus tercantum sebagai salah satu dosen pengampu.';
  end if;

  -- salinan katalog (SIPORTO menang)
  if not v_lama then
    insert into sistemasisten.mata_kuliah (kode, nama, sks, semester) values (v_kode, v_nama, v_sks, nullif(least(v_smt, 14), 0))
    on conflict (kode) do update set nama = excluded.nama, sks = excluded.sks, semester = excluded.semester, updated_at = now()
      where (sistemasisten.mata_kuliah.nama, sistemasisten.mata_kuliah.sks, sistemasisten.mata_kuliah.semester)
            is distinct from (excluded.nama, excluded.sks, excluded.semester);
  end if;

  begin
    if v_id is null then
      insert into sistemasisten.kelas (periode_id, kode_mk, nama_mk, mk_siporto, kebutuhan, kelas, hari, jam_mulai, jam_selesai, kuota_kelas,
                                       kuota_asisten, status, catatan, diajukan_oleh)
      values (v_p, v_kode, v_nama, v_mkid, p ->> 'kebutuhan', upper(private.sa_teks(p ->> 'kelas', 12)), nullif(p ->> 'hari', ''), v_jm, v_js,
              nullif(p ->> 'kuota_kelas', '')::smallint, coalesce(nullif(p ->> 'kuota_asisten', '')::smallint, 1),
              coalesce(nullif(p ->> 'status', ''), 'dibuka'), private.sa_teks(p ->> 'catatan', 500), v_me)
      returning id into v_id;
    else
      update sistemasisten.kelas set kode_mk = v_kode, nama_mk = v_nama, mk_siporto = case when v_lama then mk_siporto else v_mkid end,
        kebutuhan = p ->> 'kebutuhan',
        kelas = upper(private.sa_teks(p ->> 'kelas', 12)), hari = nullif(p ->> 'hari', ''), jam_mulai = v_jm, jam_selesai = v_js,
        kuota_kelas = nullif(p ->> 'kuota_kelas', '')::smallint, kuota_asisten = coalesce(nullif(p ->> 'kuota_asisten', '')::smallint, kuota_asisten),
        status = coalesce(nullif(p ->> 'status', ''), status), catatan = private.sa_teks(p ->> 'catatan', 500)
      where id = v_id;
    end if;
  exception
    when unique_violation then raise exception 'Kelas % untuk mata kuliah % sudah ada di periode ini.', upper(p ->> 'kelas'), v_kode;
    when check_violation then raise exception 'Isian kelas tidak valid (kuota asisten 0–20, kuota kelas 0–500, hari Senin–Minggu).';
  end;

  delete from sistemasisten.kelas_dosen where kelas_id = v_id;
  for i in 1 .. cardinality(v_dosen) loop
    insert into sistemasisten.kelas_dosen (kelas_id, orang_id, urutan) values (v_id, v_dosen[i], i);
  end loop;
  return v_id;
end $$;

-- ---------------------------------------------------------------- hak eksekusi
revoke all on function private.sa_semester_siporto(uuid), private.sa_nama_semester(text), private.sa_sinkron_siporto(uuid)
  from public, anon, authenticated;
revoke all on function sistemasisten.mk_siporto(uuid), sistemasisten.sinkron_mk_siporto(uuid),
  sistemasisten.daftar_kelas(uuid), sistemasisten.simpan_kelas(uuid, jsonb, timestamptz) from public, anon;
grant execute on function sistemasisten.mk_siporto(uuid), sistemasisten.sinkron_mk_siporto(uuid),
  sistemasisten.daftar_kelas(uuid), sistemasisten.simpan_kelas(uuid, jsonb, timestamptz) to authenticated;

-- ---------------------------------------------------------------- sinkron awal: periode aktif (laporan tampil di SQL Editor)
select p.nama as periode, private.sa_sinkron_siporto(p.id) as hasil_sinkron_siporto
from sistemasisten.periode p where p.aktif;
