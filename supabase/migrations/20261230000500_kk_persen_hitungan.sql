-- =====================================================================
-- SIPINTAS Kemah Kerja - persen KKH dan KKV memuat hitungannya (30 Des 2026)
-- Jalankan SETELAH 20261228003000_kk_polut_satu_penilai.sql. Aman dijalankan ulang.
-- File ini murni ASCII.
--
-- Sebelumnya persen KKH dan KKV hanya dari jumlah titik terukur, sehingga sudah 100% walau hitungannya
-- belum ada atau belum memenuhi toleransi. Aturan baru (Pak RMY lewat Calvin, 30 Des 2026):
--   KKH = 50% titik terukur + 25% sudut (|fs| < toleransi) + 25% linier (fl > 10.000)
--   KKV = 50% titik terukur + 50% beda tinggi (|rerata pergi-pulang| < 12 mm akar D)
-- Hitungan yang belum diisi, belum lengkap, atau tidak memenuhi bernilai 0. Shift 1 tetap rata-rata KKH dan KKV.
--
-- Catatan yang sudah ada ikut dihitung ulang karena ini kolom terhitung; isian dosen tidak berubah.
-- =====================================================================

-- ---------------------------------------------------------------- 1. rumus
-- 50% titik terukur (rerata % titik poligon dan % titik cabang; tanpa titik cabang = % titik poligon saja)
-- + 50% dibagi rata ke hitungan yang memenuhi toleransi (null = belum dihitung).
-- Rumus yang sama dipakai pratinjau formulir: persenKerangka di sipintas/js/sipintas-kk-monitoring.js.
create or replace function private.kk_persen_kerangka(p_poligon int, p_cabang int, p_poligon_ukur int, p_cabang_ukur int, variadic p_memenuhi boolean[])
returns numeric language sql immutable set search_path = '' as $$
  select round(50 * case
             when p_cabang > 0 then (coalesce(p_poligon_ukur, 0)::numeric / p_poligon + coalesce(p_cabang_ukur, 0)::numeric / p_cabang) / 2
             else coalesce(p_poligon_ukur, 0)::numeric / p_poligon end
           + 50 * (select count(*) from unnest(p_memenuhi) x where x)::numeric / cardinality(p_memenuhi), 2)
$$;
revoke execute on function private.kk_persen_kerangka(int, int, int, int, boolean[]) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. kolom terhitung
-- Syaratnya sama dengan kolom fs_ok, fl_ok, dan dh_ok (kolom terhitung tidak bisa merujuk kolom terhitung lain).
alter table sipintas.kk_kerangka
  drop column if exists persen_kkh,
  drop column if exists persen_kkv,
  add column persen_kkh numeric(5,2) generated always as (private.kk_persen_kerangka(titik_poligon, titik_cabang, kkh_poligon, kkh_cabang,
    abs(fs) < fs_toleransi, fl > 10000)) stored,
  add column persen_kkv numeric(5,2) generated always as (private.kk_persen_kerangka(titik_poligon, titik_cabang, kkv_poligon, kkv_cabang,
    abs((dh_pergi - dh_pulang) / 2) < dh_toleransi)) stored;
comment on column sipintas.kk_kerangka.persen_kkh is 'Progres KKH: 50% titik terukur, 25% sudut memenuhi, 25% linier memenuhi.';
comment on column sipintas.kk_kerangka.persen_kkv is 'Progres KKV: 50% titik terukur, 50% beda tinggi memenuhi.';
drop function if exists private.kk_persen_ukur(int, int, int, int);   -- rumus lama, tidak dipakai lagi

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------- 3. pemeriksaan: catatan kerangka terakhir tiap kelompok dengan rumus baru
select p.nama as periode, k.no as kelompok, to_char(x.tanggal, 'DD-MM-YYYY') as catatan_terakhir,
       concat(coalesce(x.kkh_poligon, 0), '/', x.titik_poligon, case when x.titik_cabang > 0 then concat(' + cabang ', coalesce(x.kkh_cabang, 0), '/', x.titik_cabang) end) as kkh_titik_terukur,
       case when x.fs_ok then 'memenuhi' when not x.fs_ok then 'tidak memenuhi' else 'belum dihitung' end as sudut,
       case when x.fl_ok then 'memenuhi' when not x.fl_ok then 'tidak memenuhi' else 'belum dihitung' end as linier,
       x.persen_kkh as kkh,
       concat(coalesce(x.kkv_poligon, 0), '/', x.titik_poligon, case when x.titik_cabang > 0 then concat(' + cabang ', coalesce(x.kkv_cabang, 0), '/', x.titik_cabang) end) as kkv_titik_terukur,
       case when x.dh_ok then 'memenuhi' when not x.dh_ok then 'tidak memenuhi' else 'belum dihitung' end as beda_tinggi,
       x.persen_kkv as kkv,
       round((x.persen_kkh + x.persen_kkv) / 2, 2) as shift_1
  from (select distinct on (kelompok_id) * from sipintas.kk_kerangka order by kelompok_id, tanggal desc) x
  join sipintas.kk_kelompok k on k.id = x.kelompok_id
  join sipintas.kk_periode p on p.id = k.periode_id
 where not p.dikunci
 order by p.kode desc, k.no;
