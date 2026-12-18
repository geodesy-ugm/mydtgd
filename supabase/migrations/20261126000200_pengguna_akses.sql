-- =====================================================================
-- MyDTGD v2.0 — PENGGUNA & AKSES (26 Nov 2026)
-- Login portal sepenuhnya lewat Supabase; spreadsheet "Autentifikasi MyDTGD" + GAS "MyDTGD Auth" pensiun.
--
-- Sebelumnya ada DUA sumber hak akses:
--   * spreadsheet (lewat GAS)  → siapa boleh login portal + kartu aplikasi yang tampil;
--   * core.akses / core.aplikasi → hak SEBENARNYA di 10 aplikasi (level pemantau, cakupan modul SIPINTAS, dst.).
-- Keduanya sudah tidak sama (AKURASI, pengirim SIGMA, THL, superadmin). Mulai migrasi ini core.* menjadi satu-satunya
-- sumber, dikelola superadmin di halaman ./pengguna/ ("Pengguna & Akses").
--
-- Isi:
--   1. core.portal_saya()            login portal: status akun, jenis, peran, kartu aplikasi + level, matriks pratinjau
--   2. core.pa_*                     RPC halaman Pengguna & Akses (KHUSUS SUPERADMIN):
--        pa_ringkasan · pa_daftar · pa_orang · pa_simpan_orang · pa_simpan_akses · pa_simpan_aplikasi
--        pa_simpan_pejabat · pa_hapus_pejabat · pa_impor_mahasiswa · pa_status_mahasiswa · pa_riwayat
--   3. Pejabat (core.eksekutif) dikelola manual; sinkron GAS dari tab Akses dihentikan (token dikosongkan).
--   4. Audit juga untuk tendik, thl, tamu, aplikasi.
--
-- Orang TIDAK PERNAH dihapus (riwayat nilai, portofolio, pelanggaran, dll. merujuk core.orang). "Hapus autentifikasi"
-- = login dinonaktifkan (core.orang.aktif = false) dan/atau status jenis diubah (mis. mahasiswa → Lulus).
-- Jalankan SETELAH semua migrasi sebelumnya. Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- 0. audit tambahan
drop trigger if exists trg_audit on core.tendik;
create trigger trg_audit after insert or update or delete on core.tendik   for each row execute function private.catat_audit('orang_id');
drop trigger if exists trg_audit on core.thl;
create trigger trg_audit after insert or update or delete on core.thl      for each row execute function private.catat_audit('orang_id');
drop trigger if exists trg_audit on core.tamu;
create trigger trg_audit after insert or update or delete on core.tamu     for each row execute function private.catat_audit('orang_id');
drop trigger if exists trg_audit on core.aplikasi;
create trigger trg_audit after insert or update or delete on core.aplikasi for each row execute function private.catat_audit('id');

create index if not exists audit_log_core_waktu on core.audit_log (waktu desc) where skema = 'core';

-- ---------------------------------------------------------------- 1. fungsi bantu
create or replace function private.pa_wajib_superadmin()
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_superadmin() then
    raise exception 'Hanya superadmin yang dapat mengelola pengguna & akses.' using errcode = '42501';
  end if;
end $$;

-- Jenis aktif seseorang (aturan sama dengan private.jenis_saya; urutan peran portal: dosen, tendik, thl, mahasiswa, tamu)
create or replace function private.pa_jenis_orang(p_orang uuid)
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_remove(array[
    (select 'dosen'     from core.dosen d     where d.orang_id = p_orang and d.status in ('Aktif','')),
    (select 'tendik'    from core.tendik t    where t.orang_id = p_orang and t.status in ('Aktif','')),
    (select 'thl'       from core.thl h       where h.orang_id = p_orang and h.status in ('Aktif','')),
    (select 'mahasiswa' from core.mahasiswa m where m.orang_id = p_orang and m.status in ('Aktif','')),
    (select 'tamu'      from core.tamu g      where g.orang_id = p_orang
                          and (g.berlaku_sampai is null or g.berlaku_sampai >= current_date))
  ], null), '{}')
$$;

create or replace function private.pa_superadmin_orang(p_orang uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from core.akses a where a.orang_id = p_orang and a.aplikasi_id = '*' and a.level = 'superadmin'
                 and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date))
$$;

-- Level efektif orang mana pun untuk satu aplikasi (logika sama dengan private.level_akses; untuk tampilan admin)
create or replace function private.pa_level_orang(p_orang uuid, p_app text)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_lvl text; v_dasar text[];
begin
  if p_orang is null then return null; end if;
  if not exists (select 1 from core.orang o where o.id = p_orang and o.aktif) then return null; end if;
  if private.pa_superadmin_orang(p_orang) then return 'superadmin'; end if;
  select a.level into v_lvl from core.akses a
  where a.orang_id = p_orang and a.aplikasi_id = p_app and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date);
  if v_lvl = 'cabut' then return null; end if;
  if v_lvl in ('admin','pemantau','pengguna') then return v_lvl; end if;
  select ap.akses_dasar into v_dasar from core.aplikasi ap where ap.id = p_app and ap.aktif;
  if v_dasar && private.pa_jenis_orang(p_orang) then return 'pengguna'; end if;
  return null;
end $$;

-- Apakah login orang ini masih perlu tetap aktif walau status mahasiswanya berakhir?
create or replace function private.pa_alasan_tetap_login(p_orang uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when private.pa_superadmin_orang(p_orang) then 'superadmin'
    when exists (select 1 from core.dosen d  where d.orang_id = p_orang and d.status in ('Aktif','')) then 'juga dosen'
    when exists (select 1 from core.tendik t where t.orang_id = p_orang and t.status in ('Aktif','')) then 'juga tendik'
    when exists (select 1 from core.thl h    where h.orang_id = p_orang and h.status in ('Aktif','')) then 'juga THL'
    when exists (select 1 from core.tamu g   where g.orang_id = p_orang and (g.berlaku_sampai is null or g.berlaku_sampai >= current_date)) then 'juga tamu'
    when exists (select 1 from core.akses a  where a.orang_id = p_orang and a.level in ('pengguna','pemantau','admin')
                   and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date))
      then 'punya akses khusus ' || (select string_agg(a.aplikasi_id, ', ' order by a.aplikasi_id) from core.akses a
                                     where a.orang_id = p_orang and a.level in ('pengguna','pemantau','admin')
                                       and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date))
  end
$$;

create or replace function private.pa_email_ok(p text)
returns boolean language sql immutable set search_path = '' as $$
  select p ~ '^[a-z0-9._%+''-]+@[a-z0-9.-]+\.[a-z]{2,}$'
$$;

create or replace function private.pa_teks(p jsonb, k text, maks int default 300)
returns text language sql immutable set search_path = '' as $$
  select nullif(left(btrim(coalesce(p ->> k, '')), maks), '')
$$;

-- ---------------------------------------------------------------- 2. LOGIN PORTAL
-- Dipanggil portal setelah signInWithIdToken. Siapa pun yang sudah punya sesi Supabase boleh memanggil;
-- yang dikembalikan hanya data dirinya sendiri.
create or replace function core.portal_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_email text := private.email_saya();
  o core.orang;
  v_jenis text[]; v_super boolean; v_peran text; v_apps jsonb; v_admin boolean; v_pratinjau jsonb := null;
begin
  if v_email is null then return jsonb_build_object('status', 'tanpa_sesi'); end if;
  select * into o from core.orang where email = v_email;
  if o.id is null then return jsonb_build_object('status', 'tidak_terdaftar', 'email', v_email); end if;
  if not o.aktif then return jsonb_build_object('status', 'nonaktif', 'email', v_email, 'nama', o.nama); end if;
  if private.hanya_tamu_kedaluwarsa(o.id) then
    return jsonb_build_object('status', 'kedaluwarsa', 'email', v_email, 'nama', o.nama);
  end if;

  v_jenis := private.pa_jenis_orang(o.id);
  v_super := private.pa_superadmin_orang(o.id);
  v_peran := case when v_super then 'superadmin' else coalesce(v_jenis[1], 'pengguna') end;

  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'level', x.lvl, 'peran_khusus', x.peran) order by x.id), '[]')
    into v_apps
  from (select ap.id, private.level_akses(ap.id) as lvl,
               (select a.peran_khusus from core.akses a where a.orang_id = o.id and a.aplikasi_id = ap.id) as peran
        from core.aplikasi ap where ap.id <> '*' and ap.aktif) x
  where x.lvl is not null;

  v_admin := v_super or exists (select 1 from jsonb_array_elements(v_apps) e where e ->> 'level' = 'admin');
  if v_admin then
    select jsonb_object_agg(j, coalesce((select jsonb_agg(ap.id order by ap.id) from core.aplikasi ap
                                         where ap.id <> '*' and ap.aktif and j = any (ap.akses_dasar)), '[]'))
      into v_pratinjau
    from unnest(array['dosen','tendik','mahasiswa','thl','tamu']) j;
  end if;

  return jsonb_build_object(
    'status', 'ok', 'id', o.id, 'email', o.email, 'nama', o.nama,
    'nama_gelar', coalesce((select d.nama_gelar from core.dosen d where d.orang_id = o.id),
                           (select g.nama_gelar from core.tamu g where g.orang_id = o.id), o.nama),
    'peran', v_peran, 'jenis', to_jsonb(v_jenis), 'superadmin', v_super, 'admin', v_admin,
    'jabatan', (select e.jabatan from core.eksekutif e where e.email = o.email
                  and (e.berlaku_sampai is null or e.berlaku_sampai >= current_date)),
    'apps', v_apps, 'pratinjau', v_pratinjau);
end $$;

-- ---------------------------------------------------------------- 3. RINGKASAN (panel portal superadmin)
create or replace function core.pa_ringkasan()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb; t record;
begin
  perform private.pa_wajib_superadmin();
  select a.waktu, a.aktor_email, a.tabel, a.aksi,
         coalesce(o.nama, a.data_baru ->> 'nama', a.data_lama ->> 'nama', a.baris_id) as sasaran
    into t
  from core.audit_log a
  left join core.orang o on o.id::text = coalesce(a.data_baru ->> 'orang_id', a.data_lama ->> 'orang_id',
                                                  case when a.tabel = 'orang' then a.baris_id end)
  where a.skema = 'core' and a.tabel in ('orang','dosen','tendik','mahasiswa','thl','tamu','akses','aplikasi','eksekutif')
  order by a.waktu desc limit 1;

  select jsonb_build_object(
    'dosen',     jsonb_build_object('aktif', count(*) filter (where d.status in ('Aktif','') and o.aktif), 'total', count(*)),
    'tendik',    (select jsonb_build_object('aktif', count(*) filter (where t2.status in ('Aktif','') and o2.aktif), 'total', count(*))
                  from core.tendik t2 join core.orang o2 on o2.id = t2.orang_id),
    'mahasiswa', (select jsonb_build_object('aktif', count(*) filter (where m.status in ('Aktif','') and o2.aktif and o2.email is not null),
                         'total', count(*),
                         'tanpa_login', count(*) filter (where m.status in ('Aktif','') and (not o2.aktif or o2.email is null)),
                         'angkatan_terbaru', max(m.angkatan) filter (where m.status in ('Aktif','') and o2.aktif))
                  from core.mahasiswa m join core.orang o2 on o2.id = m.orang_id),
    'thl',       (select jsonb_build_object('aktif', count(*) filter (where h.status in ('Aktif','') and o2.aktif), 'total', count(*))
                  from core.thl h join core.orang o2 on o2.id = h.orang_id),
    'tamu',      (select jsonb_build_object('aktif', count(*) filter (where (g.berlaku_sampai is null or g.berlaku_sampai >= current_date) and o2.aktif), 'total', count(*))
                  from core.tamu g join core.orang o2 on o2.id = g.orang_id),
    'superadmin', (select count(*) from core.akses a join core.orang o2 on o2.id = a.orang_id
                   where a.aplikasi_id = '*' and a.level = 'superadmin' and o2.aktif
                     and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date)),
    'admin_aplikasi', (select count(*) from core.akses a join core.orang o2 on o2.id = a.orang_id
                       where a.aplikasi_id <> '*' and a.level = 'admin' and o2.aktif
                         and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date)),
    'pejabat', (select count(*) from core.eksekutif e where e.berlaku_sampai is null or e.berlaku_sampai >= current_date),
    'login_nonaktif', (select count(*) from core.orang o2 where not o2.aktif),
    'perubahan_7_hari', (select count(*) from core.audit_log a where a.skema = 'core' and a.waktu > now() - interval '7 days'
                           and a.tabel in ('orang','dosen','tendik','mahasiswa','thl','tamu','akses','aplikasi','eksekutif')),
    'terakhir', case when t.waktu is null then null else jsonb_build_object('waktu', t.waktu, 'aktor', t.aktor_email,
                     'tabel', t.tabel, 'aksi', t.aksi, 'sasaran', t.sasaran) end)
  into v
  from core.dosen d join core.orang o on o.id = d.orang_id;
  return v;
end $$;

-- ---------------------------------------------------------------- 4. DAFTAR ORANG (ringkas; difilter di browser)
create or replace function core.pa_daftar()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.pa_wajib_superadmin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'aktif', o.aktif, 'diubah', o.updated_at,
      'jenis', to_jsonb(private.pa_jenis_orang(o.id)),
      'super', private.pa_superadmin_orang(o.id),
      'akses', (select coalesce(jsonb_agg(jsonb_build_array(a.aplikasi_id, a.level,
                    a.berlaku_sampai is null or a.berlaku_sampai >= current_date) order by a.aplikasi_id), '[]')
                from core.akses a where a.orang_id = o.id and a.aplikasi_id <> '*'),
      'admin', (select coalesce(jsonb_agg(a.aplikasi_id order by a.aplikasi_id), '[]') from core.akses a
                where a.orang_id = o.id and a.level = 'admin' and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date)),
      'pejabat', (select e.jabatan from core.eksekutif e where e.email = o.email
                    and (e.berlaku_sampai is null or e.berlaku_sampai >= current_date)),
      'dosen', (select jsonb_build_object('kode', d.kode_dosen, 'status', d.status, 'homebase', d.prodi_homebase, 'kbk', d.kbk)
                from core.dosen d where d.orang_id = o.id),
      'tendik', (select jsonb_build_object('jabatan', t.jabatan, 'status', t.status) from core.tendik t where t.orang_id = o.id),
      'mahasiswa', (select jsonb_build_object('nim', m.nim, 'angkatan', m.angkatan, 'jenjang', m.jenjang, 'status', m.status)
                    from core.mahasiswa m where m.orang_id = o.id),
      'thl', (select jsonb_build_object('unit', h.unit, 'status', h.status) from core.thl h where h.orang_id = o.id),
      'tamu', (select jsonb_build_object('instansi', g.instansi, 'berlaku_sampai', g.berlaku_sampai) from core.tamu g where g.orang_id = o.id)
    ) order by o.nama)
    from core.orang o), '[]');
end $$;

-- ---------------------------------------------------------------- 5. DETAIL SATU ORANG
create or replace function core.pa_orang(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare o core.orang;
begin
  perform private.pa_wajib_superadmin();
  select * into o from core.orang where id = p_id;
  if o.id is null then raise exception 'Orang tidak ditemukan.' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'id', o.id, 'email', o.email, 'nama', o.nama, 'aktif', o.aktif, 'catatan', o.catatan,
    'dibuat', o.created_at, 'diubah', o.updated_at,
    'saya', o.id = private.orang_saya(),
    'jenis', to_jsonb(private.pa_jenis_orang(o.id)),
    'super', private.pa_superadmin_orang(o.id),
    'dosen', (select to_jsonb(d) - 'orang_id' from core.dosen d where d.orang_id = o.id),
    'tendik', (select to_jsonb(t) - 'orang_id' from core.tendik t where t.orang_id = o.id),
    'mahasiswa', (select to_jsonb(m) - 'orang_id' from core.mahasiswa m where m.orang_id = o.id),
    'thl', (select to_jsonb(h) - 'orang_id' from core.thl h where h.orang_id = o.id),
    'tamu', (select to_jsonb(g) - 'orang_id' from core.tamu g where g.orang_id = o.id),
    'pejabat', (select jsonb_build_object('jabatan', e.jabatan, 'berlaku_sampai', e.berlaku_sampai) from core.eksekutif e where e.email = o.email),
    'akses', coalesce((select jsonb_agg(jsonb_build_object(
        'aplikasi', a.aplikasi_id, 'level', a.level, 'cakupan', a.cakupan, 'peran_khusus', a.peran_khusus,
        'berlaku_sampai', a.berlaku_sampai, 'catatan', a.catatan, 'dibuat', a.created_at,
        'oleh', (select g.nama from core.orang g where g.id = a.diberikan_oleh)) order by a.aplikasi_id)
      from core.akses a where a.orang_id = o.id), '[]'),
    'efektif', coalesce((select jsonb_agg(jsonb_build_object('aplikasi', ap.id, 'level', private.pa_level_orang(o.id, ap.id)) order by ap.id)
      from core.aplikasi ap where ap.id <> '*'), '[]'));
end $$;

-- ---------------------------------------------------------------- 6. SIMPAN ORANG + PROFIL
-- p = { id?, email, nama, aktif?, catatan?, dosen?{…}, tendik?{…}, mahasiswa?{…}, thl?{…}, tamu?{…} }
-- Kunci profil yang TIDAK dikirim = tidak diubah. Profil tidak dihapus (pakai status / berlaku_sampai).
create or replace function core.pa_simpan_orang(p jsonb)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_id uuid := nullif(p ->> 'id', '')::uuid;
  v_email text := lower(btrim(coalesce(p ->> 'email', '')));
  v_nama text := private.pa_teks(p, 'nama', 200);
  v_aktif boolean := coalesce((p ->> 'aktif')::boolean, true);
  v_lain uuid; x jsonb; v_nim text; v_kode text; v_status text; v_jenjang text; v_angk int; v_tgl date;
begin
  perform private.pa_wajib_superadmin();
  if jsonb_typeof(p) <> 'object' then raise exception 'Data tidak valid.' using errcode = '22023'; end if;
  if v_nama is null then raise exception 'Nama wajib diisi.' using errcode = '22023'; end if;
  if v_email = '' then v_email := null; end if;
  if v_email is not null and not private.pa_email_ok(v_email) then
    raise exception 'Format email tidak valid: %', v_email using errcode = '22023';
  end if;
  if v_email is not null then
    select id into v_lain from core.orang where email = v_email and id is distinct from v_id;
    if v_lain is not null then raise exception 'Email % sudah dipakai orang lain.', v_email using errcode = '23505'; end if;
  end if;
  if v_id is not null and v_id = private.orang_saya() and not v_aktif then
    raise exception 'Anda tidak dapat menonaktifkan login akun Anda sendiri.' using errcode = '42501';
  end if;

  if v_id is null then
    insert into core.orang (email, nama, aktif, catatan) values (v_email, v_nama, v_aktif, private.pa_teks(p, 'catatan', 1000))
    returning id into v_id;
  else
    update core.orang set email = v_email, nama = v_nama, aktif = v_aktif, catatan = private.pa_teks(p, 'catatan', 1000)
    where id = v_id;
    if not found then raise exception 'Orang tidak ditemukan.' using errcode = 'P0002'; end if;
  end if;

  -- Dosen
  if p ? 'dosen' and jsonb_typeof(p -> 'dosen') = 'object' then
    x := p -> 'dosen';
    v_kode := upper(private.pa_teks(x, 'kode_dosen', 3));
    if v_kode is not null and v_kode !~ '^[A-Z]{3}$' then raise exception 'Kode dosen harus 3 huruf (mis. TAD).' using errcode = '22023'; end if;
    if v_kode is not null and exists (select 1 from core.dosen d where d.kode_dosen = v_kode and d.orang_id <> v_id) then
      raise exception 'Kode dosen % sudah dipakai dosen lain.', v_kode using errcode = '23505';
    end if;
    v_status := coalesce(private.pa_teks(x, 'status', 40), 'Aktif');
    if v_status not in ('Aktif','Tugas Belajar','Pensiun','Nonaktif') then raise exception 'Status dosen tidak dikenal: %', v_status using errcode = '22023'; end if;
    insert into core.dosen (orang_id, kode_dosen, nama_gelar, nip, kbk, lab, prodi_homebase, status)
    values (v_id, v_kode, private.pa_teks(x, 'nama_gelar', 300), private.pa_teks(x, 'nip', 40), private.pa_teks(x, 'kbk', 100),
            private.pa_teks(x, 'lab', 200), private.pa_teks(x, 'prodi_homebase', 10), v_status)
    on conflict (orang_id) do update set kode_dosen = excluded.kode_dosen, nama_gelar = excluded.nama_gelar, nip = excluded.nip,
      kbk = excluded.kbk, lab = excluded.lab, prodi_homebase = excluded.prodi_homebase, status = excluded.status;
  end if;

  -- Tendik
  if p ? 'tendik' and jsonb_typeof(p -> 'tendik') = 'object' then
    x := p -> 'tendik';
    v_status := coalesce(private.pa_teks(x, 'status', 40), 'Aktif');
    if v_status not in ('Aktif','Pensiun','Nonaktif') then raise exception 'Status tendik tidak dikenal: %', v_status using errcode = '22023'; end if;
    insert into core.tendik (orang_id, nip, jabatan, status)
    values (v_id, private.pa_teks(x, 'nip', 40), private.pa_teks(x, 'jabatan', 200), v_status)
    on conflict (orang_id) do update set nip = excluded.nip, jabatan = excluded.jabatan, status = excluded.status;
  end if;

  -- Mahasiswa
  if p ? 'mahasiswa' and jsonb_typeof(p -> 'mahasiswa') = 'object' then
    x := p -> 'mahasiswa';
    v_nim := upper(private.pa_teks(x, 'nim', 30));
    if v_nim is null or v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      raise exception 'Format NIM tidak valid (contoh 23/511994/TK/56283).' using errcode = '22023';
    end if;
    if exists (select 1 from core.mahasiswa m where m.nim = v_nim and m.orang_id <> v_id) then
      raise exception 'NIM % sudah terdaftar untuk orang lain.', v_nim using errcode = '23505';
    end if;
    v_jenjang := upper(coalesce(private.pa_teks(x, 'jenjang', 2), 'S1'));
    if v_jenjang not in ('S1','S2','S3') then raise exception 'Jenjang harus S1, S2, atau S3.' using errcode = '22023'; end if;
    v_angk := coalesce(nullif(x ->> 'angkatan', '')::int, 2000 + left(v_nim, 2)::int);
    if v_angk not between 1980 and 2100 then raise exception 'Angkatan tidak valid.' using errcode = '22023'; end if;
    v_status := coalesce(private.pa_teks(x, 'status', 40), 'Aktif');
    if v_status not in ('Aktif','Cuti','Lulus','Keluar') then raise exception 'Status mahasiswa tidak dikenal: %', v_status using errcode = '22023'; end if;
    insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi, status)
    values (v_id, v_nim, v_angk, v_jenjang, private.pa_teks(x, 'prodi', 100), v_status)
    on conflict (orang_id) do update set nim = excluded.nim, angkatan = excluded.angkatan, jenjang = excluded.jenjang,
      prodi = coalesce(excluded.prodi, core.mahasiswa.prodi), status = excluded.status;
  end if;

  -- THL
  if p ? 'thl' and jsonb_typeof(p -> 'thl') = 'object' then
    x := p -> 'thl';
    v_status := coalesce(private.pa_teks(x, 'status', 40), 'Aktif');
    if v_status not in ('Aktif','Selesai','Nonaktif') then raise exception 'Status THL tidak dikenal: %', v_status using errcode = '22023'; end if;
    insert into core.thl (orang_id, no_hp, unit, periode_kontrak, status)
    values (v_id, private.pa_teks(x, 'no_hp', 30), private.pa_teks(x, 'unit', 200), private.pa_teks(x, 'periode_kontrak', 100), v_status)
    on conflict (orang_id) do update set no_hp = excluded.no_hp, unit = excluded.unit, periode_kontrak = excluded.periode_kontrak,
      status = excluded.status;
  end if;

  -- Tamu
  if p ? 'tamu' and jsonb_typeof(p -> 'tamu') = 'object' then
    x := p -> 'tamu';
    v_tgl := nullif(x ->> 'berlaku_sampai', '')::date;
    insert into core.tamu (orang_id, nama_gelar, instansi, keperluan, berlaku_sampai)
    values (v_id, private.pa_teks(x, 'nama_gelar', 300), private.pa_teks(x, 'instansi', 200), private.pa_teks(x, 'keperluan', 300), v_tgl)
    on conflict (orang_id) do update set nama_gelar = excluded.nama_gelar, instansi = excluded.instansi,
      keperluan = excluded.keperluan, berlaku_sampai = excluded.berlaku_sampai;
  end if;

  return v_id;
end $$;

-- ---------------------------------------------------------------- 7. AKSES PER APLIKASI (termasuk superadmin)
-- p_level null = hapus baris akses (kembali ke akses bawaan jenis).
create or replace function core.pa_simpan_akses(
  p_orang uuid, p_aplikasi text, p_level text,
  p_cakupan text[] default null, p_peran_khusus text default null, p_berlaku_sampai date default null, p_catatan text default null)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_sisa int;
begin
  perform private.pa_wajib_superadmin();
  if not exists (select 1 from core.orang where id = p_orang) then raise exception 'Orang tidak ditemukan.' using errcode = 'P0002'; end if;
  if not exists (select 1 from core.aplikasi where id = p_aplikasi) then raise exception 'Aplikasi tidak dikenal: %', p_aplikasi using errcode = '22023'; end if;
  if p_level is not null and p_level not in ('pengguna','pemantau','admin','cabut','superadmin') then
    raise exception 'Level tidak dikenal: %', p_level using errcode = '22023';
  end if;
  if (p_level = 'superadmin') <> (p_aplikasi = '*') and p_level is not null then
    raise exception 'Superadmin hanya untuk aplikasi "*" (semua aplikasi), dan "*" hanya untuk superadmin.' using errcode = '22023';
  end if;
  if p_cakupan is not null and cardinality(p_cakupan) = 0 then p_cakupan := null; end if;
  if p_cakupan is not null and p_aplikasi <> 'sipintas' then
    raise exception 'Cakupan modul hanya berlaku untuk SIPINTAS.' using errcode = '22023';
  end if;

  -- Pengaman superadmin: tidak bisa mencabut diri sendiri / superadmin terakhir
  if p_aplikasi = '*' and p_level is distinct from 'superadmin' then
    if p_orang = v_me then raise exception 'Anda tidak dapat mencabut status superadmin Anda sendiri.' using errcode = '42501'; end if;
    select count(*) into v_sisa from core.akses a join core.orang o on o.id = a.orang_id
    where a.aplikasi_id = '*' and a.level = 'superadmin' and o.aktif and a.orang_id <> p_orang
      and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date);
    if v_sisa = 0 then raise exception 'Harus tersisa minimal satu superadmin aktif.' using errcode = '42501'; end if;
  end if;

  if p_level is null then
    delete from core.akses where orang_id = p_orang and aplikasi_id = p_aplikasi;
    return;
  end if;
  insert into core.akses (orang_id, aplikasi_id, level, cakupan, peran_khusus, berlaku_sampai, catatan, diberikan_oleh)
  values (p_orang, p_aplikasi, p_level, p_cakupan, nullif(left(btrim(coalesce(p_peran_khusus, '')), 200), ''),
          p_berlaku_sampai, nullif(left(btrim(coalesce(p_catatan, '')), 500), ''), v_me)
  on conflict (orang_id, aplikasi_id) do update set level = excluded.level, cakupan = excluded.cakupan,
    peran_khusus = excluded.peran_khusus, berlaku_sampai = excluded.berlaku_sampai,
    catatan = coalesce(excluded.catatan, core.akses.catatan),   -- catatan lama (mis. dasar keputusan) dipertahankan
    diberikan_oleh = excluded.diberikan_oleh;
end $$;

-- ---------------------------------------------------------------- 8. MATRIKS APLIKASI (akses bawaan per jenis)
create or replace function core.pa_simpan_aplikasi(p_id text, p_akses_dasar text[], p_aktif boolean default true)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.pa_wajib_superadmin();
  if p_id = '*' then raise exception 'Baris "*" bukan aplikasi.' using errcode = '22023'; end if;
  if not (coalesce(p_akses_dasar, '{}') <@ array['dosen','tendik','mahasiswa','thl','tamu']) then
    raise exception 'Jenis tidak dikenal di akses dasar.' using errcode = '22023';
  end if;
  update core.aplikasi set akses_dasar = coalesce(array(select distinct unnest(p_akses_dasar) order by 1), '{}'),
                           aktif = coalesce(p_aktif, true)
  where id = p_id;
  if not found then raise exception 'Aplikasi tidak dikenal: %', p_id using errcode = 'P0002'; end if;
end $$;

-- ---------------------------------------------------------------- 9. PEJABAT (Dashboard Eksekutif, SIRISMA, Lapor Geodesi)
create or replace function core.pa_daftar_pejabat()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.pa_wajib_superadmin();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'email', e.email, 'jabatan', e.jabatan, 'berlaku_sampai', e.berlaku_sampai, 'sumber', e.sumber,
      'orang_id', o.id, 'nama', coalesce(d.nama_gelar, o.nama), 'terdaftar', o.id is not null and o.aktif,
      'aktif', (e.berlaku_sampai is null or e.berlaku_sampai >= current_date) and o.id is not null and o.aktif)
      order by (e.berlaku_sampai is null or e.berlaku_sampai >= current_date) desc, e.jabatan nulls last, e.email)
    from core.eksekutif e left join core.orang o on o.email = e.email left join core.dosen d on d.orang_id = o.id), '[]');
end $$;

create or replace function core.pa_simpan_pejabat(p_email text, p_jabatan text, p_berlaku_sampai date default null, p_email_lama text default null)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_email text := lower(btrim(coalesce(p_email, ''))); v_lama text := lower(btrim(coalesce(p_email_lama, '')));
begin
  perform private.pa_wajib_superadmin();
  if not private.pa_email_ok(v_email) then raise exception 'Format email tidak valid.' using errcode = '22023'; end if;
  if coalesce(btrim(p_jabatan), '') = '' then raise exception 'Jabatan wajib diisi.' using errcode = '22023'; end if;
  if v_lama <> '' and v_lama <> v_email then delete from core.eksekutif where email = v_lama; end if;
  insert into core.eksekutif (email, jabatan, berlaku_sampai, sumber)
  values (v_email, left(btrim(p_jabatan), 200), p_berlaku_sampai, 'manual')
  on conflict (email) do update set jabatan = excluded.jabatan, berlaku_sampai = excluded.berlaku_sampai, sumber = 'manual';
end $$;

create or replace function core.pa_hapus_pejabat(p_email text)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.pa_wajib_superadmin();
  delete from core.eksekutif where email = lower(btrim(coalesce(p_email, '')));
end $$;

-- ---------------------------------------------------------------- 10. IMPOR MAHASISWA (CSV) — pratinjau & simpan
-- p_baris = [{ email, nim, nama, angkatan?, jenjang?, status?, prodi? }, …]  (maks. 3000)
-- Hasil per baris: baru | ubah | sama | tolak. p_simpan = false → hanya pratinjau (tidak ada yang diubah).
create or replace function core.pa_impor_mahasiswa(p_baris jsonb, p_simpan boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  x jsonb; i int := 0; n int;
  v_email text; v_nim text; v_nama text; v_angk int; v_jenjang text; v_status text; v_prodi text; v_status_ada boolean;
  o core.orang; m core.mahasiswa; m_n core.mahasiswa; o_n core.orang;
  v_hasil text; v_alasan text; v_ubah text[]; v_cat text[];
  v_out jsonb := '[]'; v_baru int := 0; v_ub int := 0; v_sama int := 0; v_tolak int := 0;
  v_lihat_email text[] := '{}'; v_lihat_nim text[] := '{}'; v_id uuid;
begin
  perform private.pa_wajib_superadmin();
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' then raise exception 'Data harus berupa daftar baris.' using errcode = '22023'; end if;
  n := jsonb_array_length(p_baris);
  if n = 0 then raise exception 'Berkas tidak berisi baris data.' using errcode = '22023'; end if;
  if n > 3000 then raise exception 'Maksimal 3.000 baris per impor (berkas ini % baris).', n using errcode = '22023'; end if;

  for x in select * from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_hasil := null; v_alasan := null; v_ubah := '{}'; v_cat := '{}'; v_id := null;
    v_email := lower(btrim(coalesce(x ->> 'email', '')));
    v_nim := upper(regexp_replace(coalesce(x ->> 'nim', ''), '\s', '', 'g'));
    v_nama := nullif(left(regexp_replace(btrim(coalesce(x ->> 'nama', '')), '\s+', ' ', 'g'), 200), '');
    v_jenjang := upper(nullif(btrim(coalesce(x ->> 'jenjang', '')), ''));
    v_prodi := nullif(left(btrim(coalesce(x ->> 'prodi', '')), 100), '');
    v_status_ada := nullif(btrim(coalesce(x ->> 'status', '')), '') is not null;
    v_status := initcap(coalesce(nullif(btrim(coalesce(x ->> 'status', '')), ''), 'Aktif'));
    begin v_angk := nullif(btrim(coalesce(x ->> 'angkatan', '')), '')::int; exception when others then v_angk := -1; end;

    -- validasi
    if v_email = '' then v_alasan := 'email kosong';
    elsif not private.pa_email_ok(v_email) then v_alasan := 'format email tidak valid';
    elsif v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then v_alasan := 'format NIM tidak valid (contoh 23/511994/TK/56283)';
    elsif v_nama is null then v_alasan := 'nama kosong';
    elsif v_jenjang is not null and v_jenjang not in ('S1','S2','S3') then v_alasan := 'jenjang harus S1, S2, atau S3';
    elsif v_jenjang is null and split_part(v_nim, '/', 3) <> 'TK' then v_alasan := 'jenjang wajib diisi untuk NIM non-TK (S2/S3)';
    elsif v_angk = -1 or (v_angk is not null and v_angk not between 1980 and 2100) then v_alasan := 'angkatan tidak valid';
    elsif v_status not in ('Aktif','Cuti','Lulus','Keluar') then v_alasan := 'status harus Aktif, Cuti, Lulus, atau Keluar';
    elsif v_email = any (v_lihat_email) then v_alasan := 'email ganda di berkas';
    elsif v_nim = any (v_lihat_nim) then v_alasan := 'NIM ganda di berkas';
    end if;
    v_lihat_email := v_lihat_email || v_email; v_lihat_nim := v_lihat_nim || v_nim;
    v_jenjang := coalesce(v_jenjang, 'S1');
    v_angk := coalesce(v_angk, 2000 + left(v_nim, 2)::int);
    if v_alasan is null and v_email !~ '@(mail\.)?ugm\.ac\.id$' then v_cat := v_cat || 'email bukan akun UGM'::text; end if;

    if v_alasan is null then
      o := null; m := null; m_n := null; o_n := null;
      select * into o from core.orang where email = v_email;
      if o.id is not null then select * into m from core.mahasiswa where orang_id = o.id; end if;
      select * into m_n from core.mahasiswa where nim = v_nim;
      if m_n.orang_id is not null then select * into o_n from core.orang where id = m_n.orang_id; end if;

      if m_n.orang_id is not null and o.id is not null and m_n.orang_id <> o.id then
        v_alasan := format('NIM sudah terdaftar atas nama %s (%s)', o_n.nama, coalesce(o_n.email, 'tanpa email'));
      elsif m_n.orang_id is not null and o.id is null and o_n.email is not null then
        v_alasan := format('NIM sudah terdaftar dengan email lain (%s)', o_n.email);
      elsif m.orang_id is not null and m.nim <> v_nim then
        v_alasan := format('email sudah terdaftar dengan NIM lain (%s)', m.nim);
      end if;
    end if;

    if v_alasan is not null then
      v_hasil := 'tolak'; v_tolak := v_tolak + 1;
    elsif o.id is null and m_n.orang_id is null then
      v_hasil := 'baru'; v_baru := v_baru + 1;
      if p_simpan then
        insert into core.orang (email, nama, aktif) values (v_email, v_nama, v_status = 'Aktif') returning id into v_id;
        insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi, status) values (v_id, v_nim, v_angk, v_jenjang, v_prodi, v_status);
      end if;
    else
      -- orang sudah ada: lewat email, atau lewat NIM milik orang tanpa email (data SIPINTAS) → lengkapi email
      if o.id is null then o := o_n; v_ubah := v_ubah || 'email dilengkapi'::text; end if;
      if m.orang_id is null and m_n.orang_id is null then v_ubah := v_ubah || 'profil mahasiswa ditambahkan'::text; m := null;
      elsif m.orang_id is null then m := m_n; end if;
      if o.nama is distinct from v_nama then v_ubah := v_ubah || format('nama: %s → %s', o.nama, v_nama); end if;
      if m.orang_id is not null then
        if m.angkatan is distinct from v_angk then v_ubah := v_ubah || format('angkatan: %s → %s', coalesce(m.angkatan::text, '—'), v_angk); end if;
        if m.jenjang is distinct from v_jenjang then v_ubah := v_ubah || format('jenjang: %s → %s', coalesce(m.jenjang, '—'), v_jenjang); end if;
        if v_status_ada and m.status is distinct from v_status then v_ubah := v_ubah || format('status: %s → %s', m.status, v_status); end if;
      end if;
      if coalesce(case when v_status_ada then v_status else m.status end, 'Aktif') = 'Aktif' and not o.aktif then
        v_ubah := v_ubah || 'login diaktifkan kembali'::text;
      end if;
      if cardinality(v_ubah) = 0 then v_hasil := 'sama'; v_sama := v_sama + 1;
      else
        v_hasil := 'ubah'; v_ub := v_ub + 1;
        if p_simpan then
          update core.orang set email = v_email, nama = v_nama,
                 aktif = case when coalesce(case when v_status_ada then v_status else m.status end, 'Aktif') = 'Aktif' then true else aktif end
          where id = o.id;
          insert into core.mahasiswa (orang_id, nim, angkatan, jenjang, prodi, status)
          values (o.id, v_nim, v_angk, v_jenjang, v_prodi, v_status)
          on conflict (orang_id) do update set angkatan = excluded.angkatan, jenjang = excluded.jenjang,
            prodi = coalesce(excluded.prodi, core.mahasiswa.prodi),
            status = case when v_status_ada then excluded.status else core.mahasiswa.status end;
        end if;
      end if;
    end if;

    v_out := v_out || jsonb_build_object('no', i, 'email', nullif(v_email, ''), 'nim', nullif(v_nim, ''), 'nama', v_nama,
      'angkatan', v_angk, 'jenjang', v_jenjang, 'hasil', v_hasil, 'alasan', v_alasan,
      'perubahan', to_jsonb(v_ubah), 'catatan', to_jsonb(v_cat));
  end loop;

  return jsonb_build_object('disimpan', p_simpan and (v_baru + v_ub) > 0,
    'ringkasan', jsonb_build_object('baru', v_baru, 'ubah', v_ub, 'sama', v_sama, 'tolak', v_tolak, 'total', n),
    'baris', v_out);
end $$;

-- ---------------------------------------------------------------- 11. STATUS MAHASISWA MASSAL (luluskan / keluar / aktifkan)
-- p_kunci = daftar NIM, NIU, atau email. Lulus/Keluar → login dinonaktifkan (kecuali orang itu juga dosen/tendik/THL/tamu/
-- superadmin/punya akses khusus). Aktif → login diaktifkan. Cuti → login tidak diubah. Data di aplikasi lain TIDAK disentuh.
create or replace function core.pa_status_mahasiswa(p_kunci text[], p_status text, p_simpan boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  k text; v_k text; r record; v_login text; v_tetap text; v_hasil text;
  v_out jsonb := '[]'; v_ubah int := 0; v_sama int := 0; v_tidak int := 0; v_lihat uuid[] := '{}';
begin
  perform private.pa_wajib_superadmin();
  if p_status not in ('Aktif','Cuti','Lulus','Keluar') then raise exception 'Status harus Aktif, Cuti, Lulus, atau Keluar.' using errcode = '22023'; end if;
  if p_kunci is null or cardinality(p_kunci) = 0 then raise exception 'Daftar mahasiswa kosong.' using errcode = '22023'; end if;
  if cardinality(p_kunci) > 3000 then raise exception 'Maksimal 3.000 mahasiswa per proses.' using errcode = '22023'; end if;

  foreach k in array p_kunci loop
    v_k := btrim(coalesce(k, ''));
    continue when v_k = '';
    select o.id, o.nama, o.email, o.aktif, m.nim, m.angkatan, m.status into r
    from core.mahasiswa m join core.orang o on o.id = m.orang_id
    where m.nim = upper(regexp_replace(v_k, '\s', '', 'g')) or m.niu = v_k or o.email = lower(v_k)
    limit 1;
    if r.id is null then
      v_tidak := v_tidak + 1;
      v_out := v_out || jsonb_build_object('kunci', v_k, 'hasil', 'tidak_ditemukan');
      continue;
    end if;
    if r.id = any (v_lihat) then continue; end if;
    v_lihat := v_lihat || r.id;

    v_tetap := null; v_login := case when r.aktif then 'aktif' else 'nonaktif' end;
    if p_status in ('Lulus','Keluar') then
      v_tetap := private.pa_alasan_tetap_login(r.id);
      v_login := case when v_tetap is not null then 'tetap aktif' else 'nonaktif' end;
    elsif p_status = 'Aktif' then v_login := 'aktif';
    end if;
    v_hasil := case when r.status is not distinct from p_status
                         and (v_login in ('tetap aktif') or p_status = 'Cuti' or (v_login = 'aktif') = r.aktif)
                    then 'sama' else 'ubah' end;
    if v_hasil = 'sama' then v_sama := v_sama + 1; else v_ubah := v_ubah + 1; end if;
    if p_simpan and v_hasil = 'ubah' then
      update core.mahasiswa set status = p_status where orang_id = r.id and status is distinct from p_status;
      if v_login = 'nonaktif' then
        if r.id = private.orang_saya() then raise exception 'Anda tidak dapat menonaktifkan login akun Anda sendiri.' using errcode = '42501'; end if;
        update core.orang set aktif = false where id = r.id and aktif;
      elsif v_login = 'aktif' then update core.orang set aktif = true where id = r.id and not aktif;
      end if;
    end if;
    v_out := v_out || jsonb_build_object('kunci', v_k, 'id', r.id, 'nama', r.nama, 'nim', r.nim, 'email', r.email, 'angkatan', r.angkatan,
      'status_lama', r.status, 'login_lama', r.aktif, 'login', v_login, 'alasan_tetap', v_tetap, 'hasil', v_hasil);
  end loop;

  return jsonb_build_object('disimpan', p_simpan and v_ubah > 0, 'status', p_status,
    'ringkasan', jsonb_build_object('ubah', v_ubah, 'sama', v_sama, 'tidak_ditemukan', v_tidak), 'baris', v_out);
end $$;

-- ---------------------------------------------------------------- 12. RIWAYAT PERUBAHAN (audit core)
create or replace function core.pa_riwayat(p_orang uuid default null, p_batas int default 100)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.pa_wajib_superadmin();
  return coalesce((select jsonb_agg(z order by (z ->> 'waktu') desc) from (
    select jsonb_build_object(
      'waktu', a.waktu, 'aktor', a.aktor_email, 'tabel', a.tabel, 'aksi', a.aksi,
      'orang_id', coalesce(a.data_baru ->> 'orang_id', a.data_lama ->> 'orang_id', case when a.tabel = 'orang' then a.baris_id end),
      'sasaran', coalesce(o.nama, case when a.tabel in ('eksekutif','aplikasi') then a.baris_id end),
      'aplikasi', coalesce(a.data_baru ->> 'aplikasi_id', a.data_lama ->> 'aplikasi_id'),
      'kolom', (select coalesce(jsonb_agg(jsonb_build_object('k', kk, 'lama', a.data_lama -> kk, 'baru', a.data_baru -> kk) order by kk), '[]')
                from jsonb_object_keys(coalesce(a.data_baru, a.data_lama)) kk
                where kk not in ('created_at','updated_at','orang_id','id','diberikan_oleh','niu')
                  and (a.aksi <> 'UPDATE' or (a.data_lama -> kk) is distinct from (a.data_baru -> kk)))) as z
    from core.audit_log a
    left join core.orang o on o.id::text = coalesce(a.data_baru ->> 'orang_id', a.data_lama ->> 'orang_id',
                                                    case when a.tabel = 'orang' then a.baris_id end)
    where a.skema = 'core' and a.tabel in ('orang','dosen','tendik','mahasiswa','thl','tamu','akses','aplikasi','eksekutif')
      and (a.aksi <> 'UPDATE' or exists (select 1 from jsonb_object_keys(a.data_baru) kk
                                         where kk not in ('created_at','updated_at') and (a.data_lama -> kk) is distinct from (a.data_baru -> kk)))
      and (p_orang is null
           or a.baris_id = p_orang::text
           or a.data_baru ->> 'orang_id' = p_orang::text or a.data_lama ->> 'orang_id' = p_orang::text
           or (a.tabel = 'eksekutif' and a.baris_id = (select g.email from core.orang g where g.id = p_orang)))
    order by a.waktu desc
    limit least(greatest(coalesce(p_batas, 100), 1), 500)) q), '[]');
end $$;

-- ---------------------------------------------------------------- 13. pejabat: hentikan sinkron dari spreadsheet
update core.eksekutif set sumber = 'manual' where sumber = 'sheet';
update private.eks_sinkron set token_hash = null where id = 1;
comment on table core.eksekutif is 'Pejabat (Dashboard Eksekutif SIPINTAS, analitik SIRISMA, aspirasi Lapor Geodesi). Dikelola superadmin di Pengguna & Akses → Pejabat (sejak 26 Nov 2026; sinkron dari spreadsheet dihentikan).';

create or replace function sipintas.eks_buat_token()
returns text language plpgsql volatile security definer set search_path = '' as $$
begin
  raise exception 'Sinkron pejabat dari spreadsheet sudah dihentikan. Kelola pejabat di portal: Pengguna & Akses → Pejabat.' using errcode = '42501';
end $$;

-- ---------------------------------------------------------------- 14. hak eksekusi
revoke all on function core.portal_saya(), core.pa_ringkasan(), core.pa_daftar(), core.pa_orang(uuid), core.pa_simpan_orang(jsonb),
  core.pa_simpan_akses(uuid, text, text, text[], text, date, text), core.pa_simpan_aplikasi(text, text[], boolean),
  core.pa_daftar_pejabat(), core.pa_simpan_pejabat(text, text, date, text), core.pa_hapus_pejabat(text),
  core.pa_impor_mahasiswa(jsonb, boolean), core.pa_status_mahasiswa(text[], text, boolean), core.pa_riwayat(uuid, int)
  from public, anon;
grant execute on function core.portal_saya(), core.pa_ringkasan(), core.pa_daftar(), core.pa_orang(uuid), core.pa_simpan_orang(jsonb),
  core.pa_simpan_akses(uuid, text, text, text[], text, date, text), core.pa_simpan_aplikasi(text, text[], boolean),
  core.pa_daftar_pejabat(), core.pa_simpan_pejabat(text, text, date, text), core.pa_hapus_pejabat(text),
  core.pa_impor_mahasiswa(jsonb, boolean), core.pa_status_mahasiswa(text[], text, boolean), core.pa_riwayat(uuid, int)
  to authenticated;
revoke all on function private.pa_wajib_superadmin(), private.pa_jenis_orang(uuid), private.pa_superadmin_orang(uuid),
  private.pa_level_orang(uuid, text), private.pa_alasan_tetap_login(uuid), private.pa_email_ok(text), private.pa_teks(jsonb, text, int)
  from public, anon;
grant execute on function private.pa_wajib_superadmin(), private.pa_jenis_orang(uuid), private.pa_superadmin_orang(uuid),
  private.pa_level_orang(uuid, text), private.pa_alasan_tetap_login(uuid), private.pa_email_ok(text), private.pa_teks(jsonb, text, int)
  to authenticated;
grant usage on schema core to authenticated;
