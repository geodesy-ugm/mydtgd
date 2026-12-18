-- =====================================================================
-- SIPINTAS Kerja Praktik — impor CSV dengan atribut opsional + format pendaftaran Google Form (25 Nov 2026)
-- Jalankan SETELAH 20261124000200_kp_kelola_anggota.sql. Aman dijalankan ulang.
--
-- Permintaan Calvin (25 Nov 2026):
--   * CSV kelompok tetap minimal nim, nama, email; kini boleh membawa atribut OPSIONAL per kelompok:
--     instansi, alamat_instansi, kontak_instansi (no. telp instansi / contact person), judul (→ judul_usulan),
--     pembimbing (kode dosen, email, atau nama bergelar seperti di Google Form), tanggal_mulai, tanggal_selesai.
--   * Format pendaftaran Google Form: 1 baris = 1 kelompok (NAMA MHS 1, NIM 1, EMAIL, …, NIM 4) TANPA nomor
--     kelompok → frontend mengirim "grup" (nomor baris form) dan nomor kelompok diberikan otomatis di sini:
--     anggota yang sudah berkelompok di periode itu → nomor kelompoknya dipakai lagi (unggah ulang tidak
--     menggandakan kelompok); selain itu nomor berikutnya yang masih kosong.
--   * Atribut kosong = data lama dipertahankan. Atribut yang tidak dapat dipakai (tanggal tidak dikenali,
--     pembimbing tidak dikenali/ganda, terlalu panjang) TIDAK menggagalkan impor — dilewati dengan catatan.
--
-- Isi: kolom kp_kelompok.kontak_instansi; v_kp_kelompok/v_kp_kartu + kontak_instansi; kp_simpan_kelompok menerima
-- kontak_instansi; helper private.kp_norm_nama_dosen & private.kp_cari_dosen; kp_impor_kelompok versi baru.
-- =====================================================================

-- ---------------------------------------------------------------- 1. kolom kontak instansi
alter table sipintas.kp_kelompok add column if not exists kontak_instansi text;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'kp_kelompok_kontak_instansi_panjang') then
    alter table sipintas.kp_kelompok add constraint kp_kelompok_kontak_instansi_panjang check (char_length(kontak_instansi) <= 300);
  end if;
end $$;
-- hak tulis kolom langsung (admin KP, RLS) mengikuti kolom data KP lain bila grant per kolom dipakai
do $$
begin
  if exists (select 1 from information_schema.column_privileges
             where table_schema = 'sipintas' and table_name = 'kp_kelompok' and grantee = 'authenticated'
               and column_name = 'instansi' and privilege_type = 'UPDATE') then
    grant update (kontak_instansi) on sipintas.kp_kelompok to authenticated;
  end if;
end $$;

-- ---------------------------------------------------------------- 2. view
create or replace view sipintas.v_kp_kelompok with (security_invoker = true) as
select kl.id, kl.periode_id, kl.no, kl.pembimbing_id,
       coalesce(d.nama_gelar, o.nama) as pembimbing_nama, d.kode_dosen as pembimbing_kode, o.email as pembimbing_email,
       kl.instansi, kl.alamat_instansi, kl.tanggal_mulai, kl.tanggal_selesai,
       case when kl.tanggal_selesai is not null and kl.tanggal_mulai is not null
            then kl.tanggal_selesai - kl.tanggal_mulai + 1 end as durasi_hari,
       kl.judul_usulan, kl.judul_realisasi, kl.link_proposal, kl.link_laporan, kl.link_poster, kl.catatan, kl.updated_at,
       (select jsonb_agg(jsonb_build_object('penilaian_id', v.id, 'komponen', v.komponen_kode, 'nama', v.komponen_nama,
                                            'peran', v.peran_penilai, 'dibuka', v.dibuka, 'status', v.status,
                                            'tanggal', v.tanggal, 'terisi', v.jumlah_terisi,
                                            'perlu', v.jumlah_anggota * v.jumlah_butir) order by v.komponen_urutan)
          from sipintas.v_kp_penilaian v where v.kelompok_id = kl.id) as penilaian,
       (select count(*) from sipintas.kp_anggota a where a.kelompok_id = kl.id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.kp_anggota a where a.kelompok_id = kl.id and a.status = 'mundur')::int as jumlah_mundur,
       (select count(distinct a.mahasiswa_id) from sipintas.kp_anggota a
          join sipintas.kp_respon_instansi r on r.mahasiswa_id = a.mahasiswa_id
         where a.kelompok_id = kl.id and a.status = 'aktif')::int as jumlah_respon_form,
       kl.kontak_instansi
from sipintas.kp_kelompok kl
left join core.orang o on o.id = kl.pembimbing_id
left join core.dosen d on d.orang_id = kl.pembimbing_id;

-- v_kp_kartu memakai v.* → dibuat ulang agar kolom baru ikut (tidak ada view lain yang bergantung padanya)
drop view if exists sipintas.v_kp_kartu;
create view sipintas.v_kp_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       per.link_form_instansi,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama,
                                            'status', a.status, 'keterangan', a.keterangan,
                                            'respon_form', exists (select 1 from sipintas.kp_respon_instansi r
                                                                   where r.mahasiswa_id = a.mahasiswa_id))
                         order by a.urutan nulls last, o.nama)
          from sipintas.kp_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.id) as anggota
from sipintas.v_kp_kelompok v
join sipintas.kp_periode per on per.id = v.periode_id
where v.pembimbing_id = private.orang_saya()
  and exists (select 1 from sipintas.kp_komponen k where k.periode_id = v.periode_id and k.dibuka);

grant select on sipintas.v_kp_kelompok, sipintas.v_kp_kartu to authenticated;

-- ---------------------------------------------------------------- 3. simpan data KP (+ kontak_instansi)
create or replace function sipintas.kp_simpan_kelompok(p_kelompok_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kol  text;
  v_admin boolean := private.kp_admin();
  m      record;
  d      jsonb := '{}';
begin
  if private.orang_saya() is null then raise exception 'Belum login.' using errcode = '42501'; end if;
  if not (v_admin or private.kp_pembimbing_kelompok(p_kelompok_id)) then
    raise exception 'Hanya admin KP atau dosen pembimbing kelompok ini.' using errcode = '42501';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for v_kol in select jsonb_object_keys(p_data) loop
    if v_kol not in ('instansi','alamat_instansi','kontak_instansi','tanggal_mulai','tanggal_selesai','judul_usulan','judul_realisasi',
                     'link_proposal','link_laporan','link_poster','catatan','keterangan') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_kol using errcode = '22023';
    end if;
    if v_kol = 'catatan' and not v_admin then raise exception 'Catatan kelompok hanya diubah admin KP.' using errcode = '42501'; end if;
    if v_kol <> 'keterangan' then
      d := d || jsonb_build_object(v_kol, nullif(btrim(coalesce(p_data ->> v_kol, '')), ''));
      if v_kol like 'link\_%' and d ->> v_kol is not null and d ->> v_kol !~* '^https?://' then
        raise exception 'Tautan % harus diawali http:// atau https://', v_kol using errcode = '22023';
      end if;
    end if;
  end loop;
  if char_length(d ->> 'kontak_instansi') > 300 then raise exception 'Kontak instansi maksimal 300 karakter.' using errcode = '22023'; end if;
  update sipintas.kp_kelompok k set
    instansi        = case when d ? 'instansi'        then d ->> 'instansi'        else k.instansi end,
    alamat_instansi = case when d ? 'alamat_instansi' then d ->> 'alamat_instansi' else k.alamat_instansi end,
    kontak_instansi = case when d ? 'kontak_instansi' then d ->> 'kontak_instansi' else k.kontak_instansi end,
    tanggal_mulai   = case when d ? 'tanggal_mulai'   then private.kp_tanggal(d ->> 'tanggal_mulai')   else k.tanggal_mulai end,
    tanggal_selesai = case when d ? 'tanggal_selesai' then private.kp_tanggal(d ->> 'tanggal_selesai') else k.tanggal_selesai end,
    judul_usulan    = case when d ? 'judul_usulan'    then d ->> 'judul_usulan'    else k.judul_usulan end,
    judul_realisasi = case when d ? 'judul_realisasi' then d ->> 'judul_realisasi' else k.judul_realisasi end,
    link_proposal   = case when d ? 'link_proposal'   then d ->> 'link_proposal'   else k.link_proposal end,
    link_laporan    = case when d ? 'link_laporan'    then d ->> 'link_laporan'    else k.link_laporan end,
    link_poster     = case when d ? 'link_poster'     then d ->> 'link_poster'     else k.link_poster end,
    catatan         = case when d ? 'catatan'         then d ->> 'catatan'         else k.catatan end
  where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if p_data ? 'keterangan' then
    if jsonb_typeof(p_data -> 'keterangan') <> 'object' then raise exception 'Format keterangan tidak valid.' using errcode = '22023'; end if;
    for m in select key, value #>> '{}' as val from jsonb_each(p_data -> 'keterangan') loop
      update sipintas.kp_anggota set keterangan = nullif(btrim(coalesce(m.val, '')), '')
       where kelompok_id = p_kelompok_id and mahasiswa_id = m.key::uuid;
      if not found then raise exception 'Mahasiswa % bukan anggota kelompok ini.', m.key using errcode = '22023'; end if;
    end loop;
  end if;
  return (select to_jsonb(x) from sipintas.v_kp_kelompok x where x.id = p_kelompok_id);
end $$;

-- ---------------------------------------------------------------- 4. pencocokan dosen pembimbing
-- "Prof. Ir. Nurrohmat Widjajanti, M.T., Ph.D., IPU." → "nurrohmat widjajanti"
-- (gelar di belakang koma dibuang; kata bertitik seperti Prof./Dr./Ir./Dr.Eng. dibuang; hanya huruf & spasi)
create or replace function private.kp_norm_nama_dosen(p text)
returns text language sql immutable set search_path = '' as $$
  select nullif(btrim(regexp_replace(regexp_replace(regexp_replace(
           lower(split_part(coalesce(p, ''), ',', 1)),
           '\S*\.\S*', ' ', 'g'),          -- kata yang memuat titik (gelar/singkatan)
           '[^a-z ]', ' ', 'g'),
           '\s+', ' ', 'g')), '')
$$;

-- Kode dosen (3 huruf), email, atau nama (bergelar/tanpa gelar). Mengembalikan semua kandidat;
-- pemanggil hanya memakai hasil bila tepat satu.
create or replace function private.kp_kandidat_dosen(p text)
returns table (orang_id uuid, kode text, nama text) language plpgsql stable security definer set search_path = '' as $$
declare t text := btrim(coalesce(p, '')); n text;
begin
  if t = '' then return; end if;
  if upper(t) ~ '^[A-Z]{3}$' then
    return query select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama) from core.dosen d join core.orang o on o.id = d.orang_id
                 where d.kode_dosen = upper(t);
    if found then return; end if;
  end if;
  if t ~ '@' then
    return query select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama) from core.dosen d join core.orang o on o.id = d.orang_id
                 where lower(o.email) = lower(t);
    return;
  end if;
  n := private.kp_norm_nama_dosen(t);
  if n is null or length(n) < 3 then return; end if;
  return query select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama) from core.dosen d join core.orang o on o.id = d.orang_id
               where private.kp_norm_nama_dosen(d.nama_gelar) = n or private.kp_norm_nama_dosen(o.nama) = n;
  if found then return; end if;
  -- longgar: nama di file memuat nama dosen (atau sebaliknya), minimal 8 huruf
  if length(n) >= 8 then
    return query select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama) from core.dosen d join core.orang o on o.id = d.orang_id
                 where length(private.kp_norm_nama_dosen(o.nama)) >= 8
                   and (strpos(n, private.kp_norm_nama_dosen(o.nama)) > 0 or strpos(private.kp_norm_nama_dosen(o.nama), n) > 0);
  end if;
end $$;
revoke execute on function private.kp_kandidat_dosen(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- 5. impor CSV
--   p_baris = [ { "baris": 2, "kelompok": "1" | "grup": "2", "nim": "…", "nama": "…", "email": "…",
--                 opsional per kelompok: "instansi", "alamat_instansi", "kontak_instansi", "judul_usulan",
--                 "pembimbing", "tanggal_mulai", "tanggal_selesai" }, … ]
--   "kelompok" = nomor kelompok; bila kosong, "grup" (nomor baris form pendaftaran) → nomor otomatis.
--   p_simpan = false → pratinjau. p_ganti = true → anggota periode yang tidak ada di file dikeluarkan
--   (atau ditandai "mundur" bila sudah punya nilai). Tidak menyimpan apa pun bila ada galat.
drop function if exists sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean);
create or replace function sipintas.kp_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; i int := 0; v_baris int; v_kel int; v_kunci text; v_grup text; v_nim text; v_nama text; v_email text; v_mhs uuid; v_teks text;
  v_ada record; v_kid uuid; g record; v_no int; v_n int; v_val text; v_tgl date; v_id uuid; v_kode text; v_dnama text;
  v_kol text; v_maks int;
  galat jsonb := '[]'; warn jsonb := '[]';
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0; n_respon int := 0;
  n_data int := 0; n_pemb int := 0;
  c_opsi constant text[] := array['instansi','alamat_instansi','kontak_instansi','judul_usulan','pembimbing','tanggal_mulai','tanggal_selesai'];
  c_maks constant int[]  := array[300, 500, 300, 500, 300, 100, 100];
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kp_periode where id = p_periode_id) then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kp_periode_terkunci(p_periode_id) then raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists kp_imp (baris int, kunci text, kelompok int, nim text, nama text, email text, mahasiswa_id uuid) on commit drop;
  create temp table if not exists kp_imp_kel (kunci text primary key, baris int, grup boolean, kelompok int, instansi text, alamat_instansi text,
    kontak_instansi text, judul_usulan text, pembimbing text, pembimbing_id uuid, pembimbing_label text,
    tanggal_mulai date, tanggal_selesai date, kelompok_id uuid) on commit drop;
  truncate pg_temp.kp_imp; truncate pg_temp.kp_imp_kel;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    if jsonb_typeof(r) <> 'object' then galat := galat || jsonb_build_object('baris', i + 1, 'pesan', 'Baris tidak valid'); continue; end if;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    v_grup := nullif(btrim(coalesce(r ->> 'grup', '')), '');
    v_kel := null;
    if v_teks <> '' then
      if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1–999)', v_teks)); continue;
      end if;
      v_kel := v_teks::int; v_kunci := 'n' || v_kel;
    elsif v_grup is not null then
      v_kunci := 'g' || v_grup;
    else
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', 'Nomor kelompok kosong'); continue;
    end if;
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan',
                 case when v_nim = '' then format('NIM kosong untuk "%s"', coalesce(nullif(btrim(r ->> 'nama'), ''), '?'))
                      else format('NIM "%s" tidak sesuai format 23/521212/TK/57490', r ->> 'nim') end); continue;
    end if;
    if exists (select 1 from pg_temp.kp_imp t where t.nim = v_nim) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali di file', v_nim)); continue;
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(r ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(r ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email "%s" tidak valid', v_email)); continue;
    end if;
    select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
    if v_mhs is null then
      if v_nama is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s belum terdaftar; kolom nama wajib diisi', v_nim)); continue;
      end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email %s sudah dipakai orang lain', v_email)); continue;
      end if;
      v_teks := (select string_agg(m.nim, ', ') from core.mahasiswa m
                 where m.niu = split_part(v_nim, '/', 2)
                    or (split_part(m.nim, '/', 1) = split_part(v_nim, '/', 1) and split_part(m.nim, '/', 3) = split_part(v_nim, '/', 3)
                        and split_part(m.nim, '/', 4) = split_part(v_nim, '/', 4)));
      if v_teks is not null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan',
                   format('NIM %s belum terdaftar, tetapi mirip dengan %s — kemungkinan salah ketik NIM', v_nim, v_teks)); continue;
      end if;
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Mahasiswa baru akan dibuat: %s – %s', v_nim, v_nama));
    elsif v_nama is not null and lower(v_nama) <> lower((select o.nama from core.orang o where o.id = v_mhs)) then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan',
                format('Nama di file "%s" berbeda dengan data "%s" (dipakai data yang ada)', v_nama, (select o.nama from core.orang o where o.id = v_mhs)));
    end if;
    insert into pg_temp.kp_imp values (v_baris, v_kunci, v_kel, v_nim, v_nama, v_email, v_mhs);

    -- atribut opsional per kelompok: nilai pertama yang terisi dipakai
    insert into pg_temp.kp_imp_kel (kunci, baris, grup, kelompok) values (v_kunci, v_baris, v_kel is null, v_kel) on conflict (kunci) do nothing;
    for v_n in 1 .. array_length(c_opsi, 1) loop
      v_kol := c_opsi[v_n];
      v_val := nullif(btrim(regexp_replace(coalesce(r ->> v_kol, ''), '\s+', ' ', 'g')), '');
      continue when v_val is null;
      if char_length(v_val) > c_maks[v_n] then
        warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Kolom %s lebih dari %s karakter; dilewati', v_kol, c_maks[v_n]));
        continue;
      end if;
      if v_kol in ('tanggal_mulai', 'tanggal_selesai') then
        begin
          v_tgl := private.kp_tanggal(v_val);
        exception when others then
          warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Tanggal %s "%s" tidak dikenali; dilewati (isi lewat dialog kelompok)',
                    case v_kol when 'tanggal_mulai' then 'mulai' else 'selesai' end, v_val));
          continue;
        end;
        execute format('update pg_temp.kp_imp_kel set %1$I = coalesce(%1$I, $1) where kunci = $2', v_kol) using v_tgl, v_kunci;
        if exists (select 1 from pg_temp.kp_imp_kel k where k.kunci = v_kunci
                   and (case v_kol when 'tanggal_mulai' then k.tanggal_mulai else k.tanggal_selesai end) <> v_tgl) then
          warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('%s berbeda dengan baris lain kelompok ini; dipakai yang pertama', v_kol));
        end if;
      else
        execute format('update pg_temp.kp_imp_kel set %1$I = coalesce(%1$I, $1) where kunci = $2', v_kol) using v_val, v_kunci;
        execute format('select %I from pg_temp.kp_imp_kel where kunci = $1', v_kol) into v_teks using v_kunci;
        if lower(v_teks) <> lower(v_val) then
          warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('%s berbeda dengan baris lain kelompok ini; dipakai yang pertama', v_kol));
        end if;
      end if;
    end loop;
  end loop;

  -- nomor kelompok otomatis untuk baris pendaftaran (grup)
  select greatest(coalesce((select max(kl.no) from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id), 0),
                  coalesce((select max(k.kelompok) from pg_temp.kp_imp_kel k where not k.grup), 0)) into v_maks;
  for g in select k.kunci, k.baris from pg_temp.kp_imp_kel k where k.grup order by k.baris loop
    select kl.no, count(*) over (partition by kl.no) into v_no, v_n
      from pg_temp.kp_imp t
      join sipintas.kp_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
      join sipintas.kp_kelompok kl on kl.id = a.kelompok_id
     where t.kunci = g.kunci
     order by 2 desc, 1 limit 1;
    if v_no is not null and exists (select 1 from pg_temp.kp_imp_kel k where k.kelompok = v_no) then v_no := null; end if;
    if v_no is null then v_maks := v_maks + 1; v_no := v_maks; end if;
    update pg_temp.kp_imp_kel set kelompok = v_no where kunci = g.kunci;
    update pg_temp.kp_imp set kelompok = v_no where kunci = g.kunci;
  end loop;
  update pg_temp.kp_imp_kel k set kelompok_id = kl.id
    from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = k.kelompok;

  -- pembimbing & rentang tanggal per kelompok
  for g in select k.* from pg_temp.kp_imp_kel k order by k.kelompok loop
    if g.pembimbing is not null then
      select count(*) into v_n from private.kp_kandidat_dosen(g.pembimbing);
      if v_n = 1 then
        select c.orang_id, c.kode, c.nama into v_id, v_kode, v_dnama from private.kp_kandidat_dosen(g.pembimbing) c;
        if g.kelompok_id is not null
           and exists (select 1 from sipintas.kp_kelompok kl where kl.id = g.kelompok_id and kl.pembimbing_id is distinct from v_id)
           and exists (select 1 from sipintas.kp_penilaian p where p.kelompok_id = g.kelompok_id and p.dikunci) then
          warn := warn || jsonb_build_object('baris', g.baris, 'pesan',
                    format('Kelompok %s: nilai sudah final; pembimbing tidak diganti ke %s', g.kelompok, coalesce(v_kode, v_dnama)));
        else
          update pg_temp.kp_imp_kel set pembimbing_id = v_id, pembimbing_label = coalesce(v_kode || ' · ', '') || v_dnama where kunci = g.kunci;
        end if;
      else
        warn := warn || jsonb_build_object('baris', g.baris, 'pesan',
                  format('Kelompok %s: dosen pembimbing "%s" %s; atur di tab "Atur pembimbing"', g.kelompok, g.pembimbing,
                         case when v_n = 0 then 'tidak dikenali' else 'cocok dengan lebih dari satu dosen' end));
      end if;
    end if;
    select coalesce(g.tanggal_mulai, kl.tanggal_mulai), coalesce(g.tanggal_selesai, kl.tanggal_selesai) into g.tanggal_mulai, g.tanggal_selesai
      from (select 1) x left join sipintas.kp_kelompok kl on kl.id = g.kelompok_id;
    if g.tanggal_mulai is not null and g.tanggal_selesai is not null and g.tanggal_selesai < g.tanggal_mulai then
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan',
                format('Kelompok %s: tanggal selesai sebelum tanggal mulai; kedua tanggal dilewati', g.kelompok));
      update pg_temp.kp_imp_kel set tanggal_mulai = null, tanggal_selesai = null where kunci = g.kunci;
    end if;
  end loop;

  -- pindah kelompok / keluar
  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.kp_imp t
           join sipintas.kp_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.kp_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
               join core.mahasiswa m on m.orang_id = n.mahasiswa_id where p.kelompok_id = g.kelompok_id and m.nim = g.nim) then
      galat := galat || jsonb_build_object('baris', g.baris, 'pesan',
                 format('%s sudah punya nilai di kelompok %s; tidak bisa dipindah ke kelompok %s', g.nim, g.no_lama, g.kelompok));
    else
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan', format('%s dipindah dari kelompok %s ke %s', g.nim, g.no_lama, g.kelompok));
    end if;
  end loop;
  if p_ganti then
    for g in select kl.no, m.nim,
                    exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kp_anggota a join sipintas.kp_kelompok kl on kl.id = a.kelompok_id
             join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kp_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('%s (kelompok %s) tidak ada di file → %s', g.nim, g.no,
                case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kp_imp), 'kelompok', (select count(*) from pg_temp.kp_imp_kel),
         'kelompok_baru', (select count(*) from pg_temp.kp_imp_kel where kelompok_id is null),
         'mahasiswa_baru', (select count(*) from pg_temp.kp_imp where mahasiswa_id is null),
         'data_kp', (select count(*) from pg_temp.kp_imp_kel where coalesce(instansi, alamat_instansi, kontak_instansi, judul_usulan) is not null
                                                              or tanggal_mulai is not null or tanggal_selesai is not null),
         'pembimbing', (select count(*) from pg_temp.kp_imp_kel where pembimbing_id is not null)),
      'kelompok', coalesce((select jsonb_agg(jsonb_build_object('no', k.kelompok, 'baru', k.kelompok_id is null, 'otomatis', k.grup,
                     'anggota', (select jsonb_agg(t.nim || coalesce(' · ' || coalesce(o.nama, t.nama), '') order by t.baris)
                                   from pg_temp.kp_imp t left join core.orang o on o.id = t.mahasiswa_id where t.kunci = k.kunci),
                     'instansi', k.instansi, 'kontak_instansi', k.kontak_instansi, 'judul_usulan', k.judul_usulan,
                     'pembimbing', coalesce(k.pembimbing_label, case when k.pembimbing is not null then '⚠ ' || k.pembimbing end),
                     'tanggal_mulai', k.tanggal_mulai, 'tanggal_selesai', k.tanggal_selesai) order by k.kelompok)
                   from pg_temp.kp_imp_kel k), '[]'),
      'galat', galat, 'peringatan', warn);
  end if;

  for g in select k.* from pg_temp.kp_imp_kel k order by k.kelompok loop
    if g.kelompok_id is null then
      insert into sipintas.kp_kelompok (periode_id, no) values (p_periode_id, g.kelompok) returning id into v_kid;
      update pg_temp.kp_imp_kel set kelompok_id = v_kid where kunci = g.kunci;
      n_kel_baru := n_kel_baru + 1;
    else
      v_kid := g.kelompok_id;
    end if;
    if coalesce(g.instansi, g.alamat_instansi, g.kontak_instansi, g.judul_usulan) is not null
       or g.tanggal_mulai is not null or g.tanggal_selesai is not null then
      update sipintas.kp_kelompok kl set
        instansi        = coalesce(g.instansi, kl.instansi),
        alamat_instansi = coalesce(g.alamat_instansi, kl.alamat_instansi),
        kontak_instansi = coalesce(g.kontak_instansi, kl.kontak_instansi),
        judul_usulan    = coalesce(g.judul_usulan, kl.judul_usulan),
        tanggal_mulai   = coalesce(g.tanggal_mulai, kl.tanggal_mulai),
        tanggal_selesai = coalesce(g.tanggal_selesai, kl.tanggal_selesai)
      where kl.id = v_kid;
      n_data := n_data + 1;
    end if;
    if g.pembimbing_id is not null then
      update sipintas.kp_kelompok kl set pembimbing_id = g.pembimbing_id where kl.id = v_kid and kl.pembimbing_id is distinct from g.pembimbing_id;
      n_pemb := n_pemb + 1;
    end if;
  end loop;
  for g in select t.*, k.kelompok_id from pg_temp.kp_imp t join pg_temp.kp_imp_kel k on k.kunci = t.kunci order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama, catatan) values (g.email, g.nama, 'Dibuat oleh impor kelompok KP') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    v_kid := g.kelompok_id;
    select a.* into v_ada from sipintas.kp_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kp_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      perform private.kp_pindah_anggota(v_ada.kelompok_id, v_kid, v_mhs);
      n_pindah := n_pindah + 1;
    elsif v_ada.status <> 'aktif' then
      update sipintas.kp_anggota set status = 'aktif' where kelompok_id = v_kid and mahasiswa_id = v_mhs;
    end if;
    update pg_temp.kp_imp set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;
  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kp_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kp_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      if g.ada_nilai then
        update sipintas.kp_anggota set status = 'mundur' where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id and status <> 'mundur';
        n_mundur := n_mundur + 1;
      else
        delete from sipintas.kp_penilai_instansi pi using sipintas.kp_penilaian p
         where pi.penilaian_id = p.id and p.kelompok_id = g.kelompok_id and pi.mahasiswa_id = g.mahasiswa_id;
        delete from sipintas.kp_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;
  update sipintas.kp_respon_instansi r set mahasiswa_id = private.kp_cocok_nim(r.nim_teks)
   where r.mahasiswa_id is null and private.kp_cocok_nim(r.nim_teks) is not null;
  get diagnostics n_respon = row_count;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kp_imp), 'kelompok', (select count(*) from pg_temp.kp_imp_kel),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur, 'data_kp', n_data, 'pembimbing', n_pemb, 'respon_form_tercocok', n_respon),
    'galat', galat, 'peringatan', warn);
end $$;

revoke execute on function sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean), sipintas.kp_simpan_kelompok(uuid, jsonb) from public, anon;
grant execute on function sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean), sipintas.kp_simpan_kelompok(uuid, jsonb) to authenticated;
grant execute on all functions in schema sipintas, private to service_role;
