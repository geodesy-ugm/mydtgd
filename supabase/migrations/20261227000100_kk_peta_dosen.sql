-- =====================================================================
-- SIPINTAS Kemah Kerja - Peta Lokasi untuk seluruh dosen (27 Des 2026)
-- Jalankan SETELAH 20261223001000_kk_nama_bobot_komponen.sql. Aman dijalankan ulang.
-- File ini murni ASCII.
--
-- Permintaan (Sekretaris Program Studi, lewat Calvin, 27 Des 2026):
--   Peta lokasi KK bisa dilihat SELURUH dosen, hanya-baca (tanpa unggah/unduh/penetapan): id lokasi,
--   luas, kelompok di lokasi itu (bila sudah ditetapkan admin), dan tempat untuk progres kelompok.
--
-- Kenapa perlu RPC:
--   Dosen sudah boleh membaca poligon (kk_lokasi), tetapi RLS kk_kelompok hanya membuka kelompok yang
--   ia nilai. RLS itu TIDAK dilonggarkan. RPC ini hanya mengembalikan NOMOR kelompok per lokasi,
--   tanpa nama mahasiswa, penilai, status penilaian, atau nilai.
--
-- Isi:
--   1. private.kk_boleh_peta(): dosen aktif, atau admin/pemantau KK dan superadmin.
--      Ditolak: penguji tamu, mahasiswa, tendik/THL tanpa peran KK, dosen yang akses SIPINTAS-nya
--      dicabut, dan akun yang tidak terdaftar/nonaktif.
--   2. sipintas.kk_peta(periode) -> jsonb
--        { "lokasi": [ { id, fid, kode, luas (m2), geom (GeoJSON WGS84),
--                        kelompok: { no, progres } | null }, ... ],     -- urut A, B, ..., Z, AA, ...
--          "tanpa_lokasi": [ nomor kelompok yang lokasinya belum ditetapkan ] }
--      "progres" sengaja masih null: tempat untuk Monitoring Progress (dikerjakan terpisah).
--   3. PERBAIKAN kk_pakai_lokasi_set (dipakai juga oleh kk_simpan_lokasi_set / unggah set baru):
--      dulu tautan kelompok ke set lama dilepas lebih dulu, trigger kk_isi_lokasi ikut mengosongkan kode
--      lokasinya, sehingga pencocokan per kode ke set baru selalu 0 dan SEMUA kelompok kehilangan lokasi
--      (alur unduh -> sunting di QGIS -> unggah lagi). Sekarang kelompok langsung dipindah ke poligon
--      berkode sama di set baru; hanya yang kodenya tidak ada lagi yang dilepas.
-- =====================================================================

create or replace function private.kk_boleh_peta()
returns boolean language sql stable set search_path = '' as $$
  select coalesce(l.lvl in ('superadmin', 'admin', 'pemantau')
                  or (l.lvl = 'pengguna' and 'dosen' = any (private.jenis_saya())), false)
  from (select private.level_sipintas('kk') as lvl) l
$$;
revoke execute on function private.kk_boleh_peta() from public, anon, authenticated;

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
                'kelompok', case when k.id is not null then jsonb_build_object('no', k.no, 'progres', null) end)
              order by length(l.kode), l.kode)
         from sipintas.kk_lokasi l
         left join sipintas.kk_kelompok k on k.periode_id = p_periode_id and k.lokasi_id = l.id
        where l.set_id = v_set), '[]'::jsonb),
    'tanpa_lokasi', coalesce((
       select jsonb_agg(k.no order by k.no)
         from sipintas.kk_kelompok k
        where k.periode_id = p_periode_id and k.lokasi_id is null), '[]'::jsonb));
end $$;
revoke execute on function sipintas.kk_peta(uuid) from public, anon;
grant  execute on function sipintas.kk_peta(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------- 3. ganti set lokasi: kelompok ikut pindah menurut kode
create or replace function sipintas.kk_pakai_lokasi_set(p_periode_id uuid, p_set_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_pindah int := 0; v_cocok int := 0;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_set_id is not null and not exists (select 1 from sipintas.kk_lokasi_set where id = p_set_id) then
    raise exception 'Set lokasi tidak ditemukan.' using errcode = 'P0002';
  end if;
  -- set periode diganti lebih dulu: trigger kk_isi_lokasi menolak lokasi di luar set periode
  update sipintas.kk_periode set lokasi_set_id = p_set_id where id = p_periode_id;
  if not found then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;

  -- a. kelompok yang terhubung ke set lama -> poligon berkode sama di set baru (tanpa padanan: dilepas)
  with pindah as (
    update sipintas.kk_kelompok k
       set lokasi_id = (select b.id from sipintas.kk_lokasi b where b.set_id = p_set_id and b.kode = a.kode)
      from sipintas.kk_lokasi a
     where k.periode_id = p_periode_id and a.id = k.lokasi_id and a.set_id is distinct from p_set_id
    returning k.lokasi_id)
  select count(lokasi_id) into v_pindah from pindah;

  -- b. kelompok yang baru punya teks kode lokasi (belum terhubung) dan kodenya belum ditempati
  with cocok as (
    select distinct on (l.id) k.id as kid, l.id as lid
    from sipintas.kk_kelompok k join sipintas.kk_lokasi l on l.set_id = p_set_id and upper(btrim(k.lokasi)) = l.kode
    where k.periode_id = p_periode_id and k.lokasi_id is null
      and not exists (select 1 from sipintas.kk_kelompok x where x.periode_id = p_periode_id and x.lokasi_id = l.id)
    order by l.id, k.no)
  update sipintas.kk_kelompok k set lokasi_id = c.lid from cocok c where k.id = c.kid;
  get diagnostics v_cocok = row_count;
  return jsonb_build_object('dicocokkan', v_pindah + v_cocok);
end $$;
