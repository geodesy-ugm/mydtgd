-- =====================================================================
-- SIPORTO — revisi 23 Nov 2026 (sore 2), setelah 0600 & 0700. Aman dijalankan ulang.
--   1. Tabel semester dikelola admin (tambah, ubah, hapus): kode YYYY-1/2, tanggal mulai–selesai, catatan.
--   2. Portofolio MK: dosen hanya melihat daftar & detail portofolio MK yang diampunya (atau yang ia buat).
-- =====================================================================

create table if not exists siporto.semester (
  kode        text primary key check (kode ~ '^(19|20)[0-9]{2}-[12]$'),
  mulai       date,
  selesai     date,
  catatan     text,
  updated_at  timestamptz not null default now(),
  check (mulai is null or selesai is null or selesai >= mulai)
);
comment on table siporto.semester is 'Semester (YYYY-1 = Gasal YYYY/YYYY+1, YYYY-2 = Genap). Penawaran wajib menunjuk semester yang ada (dibuat otomatis bila belum).';
alter table siporto.semester enable row level security;
revoke all on siporto.semester from public, anon, authenticated;

-- tanggal bawaan: Gasal Agu–Des tahun YYYY, Genap Jan–Jul tahun YYYY+1
create or replace function private.sp_semester_baru(p text)
returns void language sql security definer set search_path = '' as $$
  insert into siporto.semester (kode, mulai, selesai)
  select p,
         case when right(p, 1) = '1' then make_date(left(p, 4)::int, 8, 1) else make_date(left(p, 4)::int + 1, 1, 1) end,
         case when right(p, 1) = '1' then make_date(left(p, 4)::int, 12, 31) else make_date(left(p, 4)::int + 1, 7, 31) end
  where p ~ '^(19|20)[0-9]{2}-[12]$'
  on conflict (kode) do nothing
$$;

do $$ begin
  perform private.sp_semester_baru(s) from (
    select distinct semester s from siporto.penawaran
    union select semester_aktif from siporto.pengaturan
    union select unnest(semester_buka) from siporto.pengaturan) q;
end $$;

create or replace function private.sp_penawaran_semester()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform private.sp_semester_baru(new.semester);
  return new;
end $$;
drop trigger if exists trg_semester on siporto.penawaran;
create trigger trg_semester before insert or update of semester on siporto.penawaran
  for each row execute function private.sp_penawaran_semester();

do $$ begin
  alter table siporto.penawaran add constraint penawaran_semester_fk
    foreign key (semester) references siporto.semester(kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;

drop trigger if exists trg_upd on siporto.semester;
create trigger trg_upd before update on siporto.semester for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on siporto.semester;
create trigger trg_audit after insert or update or delete on siporto.semester for each row execute function private.catat_audit('kode');

-- referensi: daftar semester dari tabel semester (+ tanggal, jumlah penawaran & portofolio)
create or replace function siporto.referensi()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g siporto.pengaturan;
begin
  perform private.sp_cek_boleh();
  select * into g from siporto.pengaturan where id;
  return jsonb_build_object(
    'pengaturan', jsonb_build_object('semester_aktif', g.semester_aktif, 'semester_buka', to_jsonb(g.semester_buka), 'standar', g.standar, 'updated_at', g.updated_at),
    'kurikulum', coalesce((select jsonb_agg(jsonb_build_object(
        'id', k.id, 'jenjang', k.jenjang, 'tahun', k.tahun, 'nama', k.nama, 'angkatan_mulai', k.angkatan_mulai, 'aktif', k.aktif, 'catatan', k.catatan,
        'cpl', coalesce((select jsonb_agg(jsonb_build_object('kode', c.kode, 'deskripsi', c.deskripsi, 'deskripsi_en', c.deskripsi_en) order by c.urutan, c.kode)
                         from siporto.cpl c where c.kurikulum_id = k.id), '[]'),
        'pi', coalesce((select jsonb_agg(jsonb_build_object('kode', x.kode, 'cpl', x.cpl, 'deskripsi', x.deskripsi, 'deskripsi_en', x.deskripsi_en) order by x.urutan, x.kode)
                        from siporto.pi x where x.kurikulum_id = k.id), '[]'),
        'jumlah_mk', (select count(*) from siporto.mata_kuliah m where m.kurikulum_id = k.id and m.aktif))
      order by k.jenjang, k.tahun) from siporto.kurikulum k), '[]'),
    'ekuivalen', coalesce((select jsonb_agg(jsonb_build_object('asal', e.kurikulum_asal, 'pi_asal', e.pi_asal, 'tujuan', e.kurikulum_tujuan, 'pi_tujuan', e.pi_tujuan)
                                   order by e.kurikulum_asal, e.pi_asal) from siporto.pi_ekuivalen e), '[]'),
    'semester', coalesce((select jsonb_agg(jsonb_build_object('kode', s.kode, 'label', private.sp_label_semester(s.kode), 'mulai', s.mulai, 'selesai', s.selesai,
                                                              'catatan', s.catatan,
                                                              'penawaran', (select count(*) from siporto.penawaran w where w.semester = s.kode),
                                                              'portofolio', (select count(*) from siporto.portofolio p join siporto.penawaran w on w.id = p.penawaran_id where w.semester = s.kode))
                                           order by s.kode desc) from siporto.semester s), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama), 'nama_pendek', o.nama, 'email', o.email)
                                order by o.nama)
                       from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and d.status in ('Aktif','')), '[]'));
end $$;

-- Tambah / ubah semester. p_kode_lama null = tambah. p = {kode, mulai, selesai, catatan}.
-- Mengganti kode ikut memindahkan penawaran/portofolionya (on update cascade) serta semester aktif/dibuka.
create or replace function siporto.simpan_semester(p_kode_lama text, p jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_admin('mengelola semester'); v_kode text := btrim(coalesce(p ->> 'kode', ''));
        v_mulai date := nullif(p ->> 'mulai', '')::date; v_selesai date := nullif(p ->> 'selesai', '')::date;
begin
  if v_kode !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Kode semester tidak valid (contoh 2026-1 = Gasal 2026/2027, 2026-2 = Genap 2026/2027).'; end if;
  if v_mulai is not null and v_selesai is not null and v_selesai < v_mulai then raise exception 'Tanggal selesai sebelum tanggal mulai.'; end if;
  if nullif(p_kode_lama, '') is null then
    if exists (select 1 from siporto.semester where kode = v_kode) then raise exception '% sudah ada.', private.sp_label_semester(v_kode); end if;
    perform private.sp_semester_baru(v_kode);
  else
    if not exists (select 1 from siporto.semester where kode = p_kode_lama) then raise exception 'Semester tidak ditemukan.'; end if;
    if v_kode <> p_kode_lama and exists (select 1 from siporto.semester where kode = v_kode) then
      raise exception '% sudah ada — kode tidak bisa diganti ke semester yang sudah ada.', private.sp_label_semester(v_kode);
    end if;
    update siporto.semester set kode = v_kode where kode = p_kode_lama;
    update siporto.pengaturan set
      semester_aktif = case when semester_aktif = p_kode_lama then v_kode else semester_aktif end,
      semester_buka = array_replace(semester_buka, p_kode_lama, v_kode), diubah_oleh = v_me
    where id and (semester_aktif = p_kode_lama or p_kode_lama = any (semester_buka));
  end if;
  update siporto.semester set mulai = coalesce(v_mulai, mulai), selesai = coalesce(v_selesai, selesai),
    catatan = private.sp_teks(p ->> 'catatan', 500)
  where kode = v_kode;
  return v_kode;
end $$;

create or replace function siporto.hapus_semester(p_kode text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_admin('menghapus semester'); n int;
begin
  if p_kode = (select semester_aktif from siporto.pengaturan where id) then
    raise exception '% adalah semester aktif — ganti semester aktif dahulu.', private.sp_label_semester(p_kode);
  end if;
  select count(*) into n from siporto.penawaran where semester = p_kode;
  if n > 0 then
    raise exception '% sudah memiliki % penawaran MK — hapus penawarannya dahulu (Kelola → Penawaran & pengampu).', private.sp_label_semester(p_kode), n;
  end if;
  delete from siporto.semester where kode = p_kode;
  if not found then raise exception 'Semester tidak ditemukan.'; end if;
  update siporto.pengaturan set semester_buka = array_remove(semester_buka, p_kode), diubah_oleh = v_me where id and p_kode = any (semester_buka);
end $$;

-- pengaturan: semester aktif & dibuka harus ada di daftar semester
create or replace function siporto.simpan_pengaturan(p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_admin('mengubah pengaturan'); v_buka text[];
begin
  if (p ->> 'semester_aktif') !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester aktif tidak valid (format 2026-1).'; end if;
  if not exists (select 1 from siporto.semester where kode = p ->> 'semester_aktif') then
    raise exception '% belum ada di daftar semester — tambahkan dahulu.', private.sp_label_semester(p ->> 'semester_aktif');
  end if;
  if nullif(p ->> 'standar', '') is not null and ((p ->> 'standar')::numeric < 0 or (p ->> 'standar')::numeric > 100) then
    raise exception 'Standar harus 0–100.';
  end if;
  if p ? 'semester_buka' then
    if jsonb_typeof(p -> 'semester_buka') <> 'array' then raise exception 'semester_buka harus berupa daftar.'; end if;
    v_buka := array(select distinct btrim(x) from jsonb_array_elements_text(p -> 'semester_buka') x
                    where btrim(x) <> '' and btrim(x) <> p ->> 'semester_aktif' order by 1);
    if exists (select 1 from unnest(v_buka) x where x !~ '^(19|20)[0-9]{2}-[12]$') then raise exception 'Kode semester dibuka tidak valid.'; end if;
    if exists (select 1 from unnest(v_buka) x where not exists (select 1 from siporto.semester s where s.kode = x)) then
      raise exception 'Semester dibuka harus ada di daftar semester.';
    end if;
  end if;
  update siporto.pengaturan set semester_aktif = p ->> 'semester_aktif',
    standar = coalesce(nullif(p ->> 'standar', '')::numeric, standar),
    semester_buka = coalesce(v_buka, semester_buka), diubah_oleh = v_me, updated_at = now()
  where id;
end $$;

-- ---------------------------------------------------------------- 2. portofolio MK: dosen hanya MK yang diampu
drop function if exists siporto.daftar_porto(text, text);
create or replace function siporto.daftar_porto(p_semester text default null, p_jenjang text default null, p_sebagai_dosen boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_boleh(); v_semua boolean := private.sp_admin() and not coalesce(p_sebagai_dosen, false);
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'semester', w.semester, 'kelas', p.kelas, 'sumber', p.sumber, 'mk_id', m.id, 'kode', m.kode, 'nama', m.nama,
      'jenjang', k.jenjang, 'kurikulum_id', m.kurikulum_id, 'jumlah_mahasiswa', coalesce(p.jumlah_mahasiswa,
         (select count(distinct nm.nim) from siporto.nilai_mahasiswa nm where nm.portofolio_id = p.id)),
      'pembuat', (select o.nama from core.orang o where o.id = p.dibuat_oleh), 'updated_at', p.updated_at,
      'dosen', coalesce((select jsonb_agg(coalesce(d.kode_dosen, o.nama) order by g.urutan)
                         from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                         where g.penawaran_id = w.id), '[]'),
      'cpl', coalesce((select jsonb_object_agg(c.kode, c.nilai) from siporto.capaian_kelas c where c.portofolio_id = p.id and c.jenis = 'cpl'), '{}'),
      'saya', private.sp_pengampu(w.id) or p.dibuat_oleh = v_me)
      order by w.semester desc, m.nama, p.kelas)
    from siporto.portofolio p
    join siporto.penawaran w on w.id = p.penawaran_id
    join siporto.mata_kuliah m on m.id = w.mk_id
    join siporto.kurikulum k on k.id = m.kurikulum_id
    where (nullif(p_semester, '') is null or w.semester = p_semester)
      and (nullif(p_jenjang, '') is null or k.jenjang = p_jenjang)
      and (v_semua or p.dibuat_oleh = v_me or exists (select 1 from siporto.pengampu g where g.penawaran_id = w.id and g.orang_id = v_me))), '[]');
end $$;

-- detail portofolio: admin, pengampu, atau pembuat
do $$
declare v_src text;
begin
  select pg_get_functiondef('siporto.porto_detail(uuid)'::regprocedure) into v_src;
  if v_src not like '%hanya dapat melihat portofolio%' then
    v_src := replace(v_src,
      'v_lihat_mhs := private.sp_admin() or private.sp_pengampu(p.wid) or p.dibuat_oleh = v_me;',
      'v_lihat_mhs := private.sp_admin() or private.sp_pengampu(p.wid) or p.dibuat_oleh = v_me;
  if not v_lihat_mhs then
    raise exception ''Anda hanya dapat melihat portofolio mata kuliah yang Anda ampu.'' using errcode = ''42501'';
  end if;');
    if v_src not like '%hanya dapat melihat portofolio%' then raise exception 'porto_detail: pola tidak ditemukan'; end if;
    execute v_src;
  end if;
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
