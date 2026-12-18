-- =====================================================================
-- MyDTGD v2.0 — Kerja Praktik: kinerja, pembimbing interaktif, hapus kelompok/periode (22 Nov 2026)
-- 1) KINERJA. Policy baca tabel kp_* memanggil fungsi per BARIS (kp_pantau() →
--    level_sipintas() → beberapa query). Dengan 9 periode (±1.100 mahasiswa, ±15 ribu
--    skor) rekap satu periode butuh ±7,8 detik dan terus tumbuh tiap tahun.
--    Kini dihitung SEKALI per query (initplan + himpunan id), pola sama dengan KK.
--    Aturan akses TIDAK berubah. RPC sipintas.kp_rekap(periode) menyaring periode di awal.
-- 2) CSV kelompok hanya: kelompok, nim, nama, email (keputusan Calvin 22 Nov 2026).
--    Pembimbing diatur admin secara interaktif (RPC kp_atur_pembimbing, banyak sekaligus);
--    instansi, tanggal, judul, tautan, keterangan diisi di sistem oleh admin atau pembimbing.
-- 3) Hapus kelompok (kp_hapus_kelompok) dan hapus periode (kp_hapus_periode) untuk admin KP,
--    dengan konfirmasi ketik; tercatat di core.audit_log. Respons Google Form tidak ikut dihapus.
-- Jalankan SETELAH migrasi 20261122000100. Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- 1. kinerja RLS
create or replace function private.kp_kelompok_saya()
returns setof uuid language sql stable security definer set search_path = '' rows 20 as $$
  select k.id from sipintas.kp_kelompok k where k.pembimbing_id = private.orang_saya()
$$;
create or replace function private.kp_penilaian_saya()
returns setof uuid language sql stable security definer set search_path = '' rows 40 as $$
  select p.id from sipintas.kp_penilaian p join sipintas.kp_kelompok k on k.id = p.kelompok_id
  where k.pembimbing_id = private.orang_saya()
$$;
create or replace function private.kp_mahasiswa_saya()
returns setof uuid language sql stable security definer set search_path = '' rows 60 as $$
  select a.mahasiswa_id from sipintas.kp_anggota a join sipintas.kp_kelompok k on k.id = a.kelompok_id
  where k.pembimbing_id = private.orang_saya()
$$;
grant execute on function private.kp_kelompok_saya(), private.kp_penilaian_saya(), private.kp_mahasiswa_saya() to authenticated;

drop policy if exists kp_kelompok_baca on sipintas.kp_kelompok;
create policy kp_kelompok_baca on sipintas.kp_kelompok for select to authenticated
  using ((select private.kp_pantau()) or id in (select private.kp_kelompok_saya()));
drop policy if exists kp_anggota_baca on sipintas.kp_anggota;
create policy kp_anggota_baca on sipintas.kp_anggota for select to authenticated
  using ((select private.kp_pantau()) or kelompok_id in (select private.kp_kelompok_saya()));
drop policy if exists kp_penilaian_baca on sipintas.kp_penilaian;
create policy kp_penilaian_baca on sipintas.kp_penilaian for select to authenticated
  using ((select private.kp_pantau()) or kelompok_id in (select private.kp_kelompok_saya()));
drop policy if exists kp_nilai_baca on sipintas.kp_nilai;
create policy kp_nilai_baca on sipintas.kp_nilai for select to authenticated
  using ((select private.kp_pantau()) or penilaian_id in (select private.kp_penilaian_saya()));
drop policy if exists kp_penilai_instansi_baca on sipintas.kp_penilai_instansi;
create policy kp_penilai_instansi_baca on sipintas.kp_penilai_instansi for select to authenticated
  using ((select private.kp_pantau()) or penilaian_id in (select private.kp_penilaian_saya()));
drop policy if exists kp_respon_baca on sipintas.kp_respon_instansi;
create policy kp_respon_baca on sipintas.kp_respon_instansi for select to authenticated
  using ((select private.kp_pantau()) or mahasiswa_id in (select private.kp_mahasiswa_saya()));

create index if not exists kp_penilaian_komponen on sipintas.kp_penilaian (komponen_id);
create index if not exists kp_kelompok_periode on sipintas.kp_kelompok (periode_id);

-- ---------------------------------------------------------------- 1b. rekap satu periode
-- Admin & pemantau KP. Periode disaring di awal → waktu tidak tumbuh dengan jumlah tahun.
create or replace function sipintas.kp_rekap(p_periode_id uuid)
returns table (kelompok_id uuid, kelompok_no smallint, instansi text, pembimbing_kode text, pembimbing_nama text,
               judul_realisasi text, tanggal_mulai date, tanggal_selesai date, tanggal_penilaian date,
               mahasiswa_id uuid, nim text, nama text, status text, keterangan text,
               komponen jsonb, lengkap boolean, semua_final boolean, nilai_akhir numeric, huruf text)
language sql stable security definer set search_path = '' as $$
  with ok as (select private.kp_pantau() as boleh),
  kom as (
    select k.id, k.kode, k.bobot,
           (select sum(b.bobot) from sipintas.kp_butir b where b.komponen_id = k.id) as sb,
           (select count(*) from sipintas.kp_butir b where b.komponen_id = k.id)::int as nb
    from sipintas.kp_komponen k, ok where k.periode_id = p_periode_id and ok.boleh),
  kel as (
    select kl.id, kl.no, kl.instansi, kl.pembimbing_id, kl.judul_realisasi, kl.judul_usulan, kl.tanggal_mulai, kl.tanggal_selesai
    from sipintas.kp_kelompok kl, ok where kl.periode_id = p_periode_id and ok.boleh),
  ang as (
    select a.kelompok_id, a.mahasiswa_id, a.status, a.keterangan
    from sipintas.kp_anggota a where a.periode_id = p_periode_id and a.kelompok_id in (select id from kel)),
  pen as (
    select p.id, p.kelompok_id, p.komponen_id, p.dikunci, p.tanggal
    from sipintas.kp_penilaian p where p.kelompok_id in (select id from kel)),
  nil as (
    select n.penilaian_id, n.mahasiswa_id, count(*)::int as terisi, sum(b.bobot * n.skor) as sbs, sum(b.bobot) as sbi
    from sipintas.kp_nilai n join sipintas.kp_butir b on b.id = n.butir_id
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
  select kel.id, kel.no, kel.instansi, d.kode_dosen, coalesce(d.nama_gelar, od.nama),
         coalesce(kel.judul_realisasi, kel.judul_usulan), kel.tanggal_mulai, kel.tanggal_selesai,
         (select max(p.tanggal) from pen p where p.kelompok_id = kel.id),
         ang.mahasiswa_id, m.nim, o.nama, ang.status, ang.keterangan,
         agg.komponen, agg.lengkap and ang.status = 'aktif', agg.semua_final,
         case when agg.lengkap and ang.status = 'aktif' then round(agg.total, 2) end,
         case when agg.lengkap and ang.status = 'aktif' then sipintas.huruf(agg.total, 'kp') end
  from ang join kel on kel.id = ang.kelompok_id
  join agg on agg.kelompok_id = ang.kelompok_id and agg.mahasiswa_id = ang.mahasiswa_id
  join core.orang o on o.id = ang.mahasiswa_id join core.mahasiswa m on m.orang_id = ang.mahasiswa_id
  left join core.dosen d on d.orang_id = kel.pembimbing_id left join core.orang od on od.id = kel.pembimbing_id
  order by kel.no, o.nama
$$;

-- ---------------------------------------------------------------- 2a. pembimbing interaktif
-- p_data = [ { "kelompok_id": "…", "pembimbing_id": "…" | null }, … ]
create or replace function sipintas.kp_atur_pembimbing(p_periode_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_kel uuid; v_pem uuid; v_ada record; n int := 0; galat jsonb := '[]';
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if private.kp_periode_terkunci(p_periode_id) then raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for r in select value from jsonb_array_elements(p_data) loop
    begin
      v_kel := (r ->> 'kelompok_id')::uuid; v_pem := nullif(r ->> 'pembimbing_id', '')::uuid;
    exception when others then raise exception 'Format tidak valid.' using errcode = '22023'; end;
    select k.* into v_ada from sipintas.kp_kelompok k where k.id = v_kel and k.periode_id = p_periode_id;
    if not found then raise exception 'Kelompok tidak termasuk periode ini.' using errcode = '22023'; end if;
    if v_ada.pembimbing_id is not distinct from v_pem then continue; end if;
    if v_pem is not null and not exists (select 1 from core.dosen d where d.orang_id = v_pem) then
      raise exception 'Pembimbing harus dosen terdaftar.' using errcode = '22023';
    end if;
    if exists (select 1 from sipintas.kp_penilaian p where p.kelompok_id = v_kel and p.dikunci) then
      galat := galat || jsonb_build_object('pesan', format('Kelompok %s: nilai sudah final; buka kunci dulu untuk mengganti pembimbing.', v_ada.no));
      continue;
    end if;
    update sipintas.kp_kelompok set pembimbing_id = v_pem where id = v_kel;
    n := n + 1;
  end loop;
  return jsonb_build_object('diubah', n, 'galat', galat);
end $$;

-- ---------------------------------------------------------------- 2b. impor CSV: kelompok, nim, nama, email
--   p_baris = [ { "baris": 2, "kelompok": "1", "nim": "23/521212/TK/57490", "nama": "…", "email": "…" }, … ]
--   p_simpan = false → pratinjau. p_ganti = true → anggota periode yang tidak ada di file dikeluarkan
--   (atau ditandai "mundur" bila sudah punya nilai). Tidak menyimpan apa pun bila ada galat.
drop function if exists sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean);
create or replace function sipintas.kp_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; i int := 0; v_baris int; v_kel int; v_nim text; v_nama text; v_email text; v_mhs uuid; v_teks text;
  v_ada record; v_kid uuid; g record;
  galat jsonb := '[]'; warn jsonb := '[]';
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0; n_respon int := 0;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kp_periode where id = p_periode_id) then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kp_periode_terkunci(p_periode_id) then raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists kp_imp (baris int, kelompok int, nim text, nama text, email text, mahasiswa_id uuid) on commit drop;
  truncate pg_temp.kp_imp;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    if jsonb_typeof(r) <> 'object' then galat := galat || jsonb_build_object('baris', i + 1, 'pesan', 'Baris tidak valid'); continue; end if;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1–999)', v_teks)); continue;
    end if;
    v_kel := v_teks::int;
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 23/521212/TK/57490', r ->> 'nim')); continue;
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
    insert into pg_temp.kp_imp values (v_baris, v_kel, v_nim, v_nama, v_email, v_mhs);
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
      'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kp_imp), 'kelompok', (select count(distinct kelompok) from pg_temp.kp_imp),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.kp_imp t
                           where not exists (select 1 from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.kp_imp where mahasiswa_id is null)),
      'galat', galat, 'peringatan', warn);
  end if;

  for g in select distinct t.kelompok from pg_temp.kp_imp t order by 1 loop
    if not exists (select 1 from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok) then
      insert into sipintas.kp_kelompok (periode_id, no) values (p_periode_id, g.kelompok);
      n_kel_baru := n_kel_baru + 1;
    end if;
  end loop;
  for g in select * from pg_temp.kp_imp t order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama, catatan) values (g.email, g.nama, 'Dibuat oleh impor kelompok KP') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    select kl.id into v_kid from sipintas.kp_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    select a.* into v_ada from sipintas.kp_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kp_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      delete from sipintas.kp_anggota a where a.kelompok_id = v_ada.kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kp_anggota a where a.kelompok_id = v_kid));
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
        delete from sipintas.kp_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;
  update sipintas.kp_respon_instansi r set mahasiswa_id = private.kp_cocok_nim(r.nim_teks)
   where r.mahasiswa_id is null and private.kp_cocok_nim(r.nim_teks) is not null;
  get diagnostics n_respon = row_count;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kp_imp), 'kelompok', (select count(distinct kelompok) from pg_temp.kp_imp),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur, 'respon_form_tercocok', n_respon),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------- 3. hapus kelompok / periode
-- Kelompok yang sudah punya skor hanya bisa dihapus dengan p_konfirmasi = 'HAPUS'.
create or replace function sipintas.kp_hapus_kelompok(p_kelompok_id uuid, p_konfirmasi text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v record; n_skor int; n_ang int;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  select k.* into v from sipintas.kp_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kp_periode_terkunci(v.periode_id) then raise exception 'Periode Kerja Praktik sudah dikunci.' using errcode = '55000'; end if;
  select count(*) into n_skor from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id where p.kelompok_id = p_kelompok_id;
  select count(*) into n_ang from sipintas.kp_anggota a where a.kelompok_id = p_kelompok_id;
  if n_skor > 0 and coalesce(btrim(p_konfirmasi), '') <> 'HAPUS' then
    raise exception 'Kelompok % sudah punya % skor. Ketik HAPUS untuk menghapus kelompok beserta nilainya.', v.no, n_skor using errcode = '22023';
  end if;
  delete from sipintas.kp_nilai n using sipintas.kp_penilaian p where n.penilaian_id = p.id and p.kelompok_id = p_kelompok_id;
  delete from sipintas.kp_kelompok where id = p_kelompok_id;   -- anggota, penilaian, penilai instansi ikut terhapus
  return jsonb_build_object('kelompok', v.no, 'anggota', n_ang, 'skor', n_skor);
end $$;

-- Periode hanya bisa dihapus bila tidak dikunci dan p_konfirmasi = kode periode (mis. "2026/2027").
create or replace function sipintas.kp_hapus_periode(p_periode_id uuid, p_konfirmasi text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v record; n_kel int; n_ang int; n_skor int;
begin
  if not private.kp_admin() then raise exception 'Hanya admin KP.' using errcode = '42501'; end if;
  select p.* into v from sipintas.kp_periode p where p.id = p_periode_id;
  if not found then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if v.dikunci then raise exception 'Periode dikunci; buka kunci dulu sebelum menghapus.' using errcode = '55000'; end if;
  if coalesce(btrim(p_konfirmasi), '') <> v.kode then
    raise exception 'Ketik kode periode "%" untuk mengonfirmasi penghapusan.', v.kode using errcode = '22023';
  end if;
  select count(*) into n_kel from sipintas.kp_kelompok k where k.periode_id = p_periode_id;
  select count(*) into n_ang from sipintas.kp_anggota a where a.periode_id = p_periode_id;
  select count(*) into n_skor from sipintas.kp_nilai n join sipintas.kp_penilaian p on p.id = n.penilaian_id
    join sipintas.kp_kelompok k on k.id = p.kelompok_id where k.periode_id = p_periode_id;
  delete from sipintas.kp_nilai n using sipintas.kp_penilaian p, sipintas.kp_kelompok k
   where n.penilaian_id = p.id and p.kelompok_id = k.id and k.periode_id = p_periode_id;
  delete from sipintas.kp_kelompok where periode_id = p_periode_id;
  delete from sipintas.kp_periode where id = p_periode_id;           -- komponen & rubrik ikut terhapus
  return jsonb_build_object('periode', v.kode, 'kelompok', n_kel, 'anggota', n_ang, 'skor', n_skor);
end $$;

-- ---------------------------------------------------------------- grant RPC
revoke execute on function sipintas.kp_rekap(uuid), sipintas.kp_atur_pembimbing(uuid, jsonb),
  sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean), sipintas.kp_hapus_kelompok(uuid, text),
  sipintas.kp_hapus_periode(uuid, text) from public, anon;
grant execute on function sipintas.kp_rekap(uuid), sipintas.kp_atur_pembimbing(uuid, jsonb),
  sipintas.kp_impor_kelompok(uuid, jsonb, boolean, boolean), sipintas.kp_hapus_kelompok(uuid, text),
  sipintas.kp_hapus_periode(uuid, text) to authenticated;
revoke execute on all functions in schema private from public, anon;
grant execute on function private.kp_kelompok_saya(), private.kp_penilaian_saya(), private.kp_mahasiswa_saya() to authenticated;
grant execute on all functions in schema sipintas, private to service_role;
