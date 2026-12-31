-- =====================================================================
-- SIPINTAS Kemah Kerja - KKV memakai selisih beda tinggi pergi + pulang (31 Des 2026)
-- Jalankan SETELAH 20261230000500_kk_persen_hitungan.sql. Aman dijalankan ulang.
-- Bila 20261230000500 dijalankan ulang, jalankan lagi file ini (di sana KKV masih memakai rerata).
-- File ini murni ASCII.
--
-- Koreksi Calvin (31 Des 2026): yang dibandingkan dengan 12 mm akar D (D dalam km, hasilnya mm) bukan rerata
-- beda tinggi, melainkan selisihnya. Karena diukur bolak-balik, beda tinggi pergi + beda tinggi pulang
-- seharusnya 0; yang tersisa adalah kesalahan ukur dan tidak boleh LEBIH dari 12 mm akar D:
--   | dh_pergi + dh_pulang | <= dh_toleransi
-- Kolom dh_rerata tidak dipakai lagi dan diganti dh_selisih.
--
-- Catatan yang sudah ada ikut dihitung ulang karena ini kolom terhitung; isian dosen tidak berubah.
-- Aturan yang sama dipakai pratinjau formulir: dhSelisih di sipintas/js/sipintas-kk-monitoring.js.
-- =====================================================================

do $$
begin
  if to_regprocedure('private.kk_persen_kerangka(int, int, int, int, boolean[])') is null then
    raise exception 'Jalankan dulu 20261230000500_kk_persen_hitungan.sql, lalu file ini.';
  end if;
end $$;

alter table sipintas.kk_kerangka
  drop column if exists dh_rerata,
  drop column if exists dh_selisih,
  drop column if exists dh_ok,
  drop column if exists persen_kkv,
  add column dh_selisih numeric(10,3) generated always as (dh_pergi + dh_pulang) stored,
  add column dh_ok      boolean generated always as (abs(dh_pergi + dh_pulang) <= dh_toleransi) stored,
  add column persen_kkv numeric(5,2) generated always as (private.kk_persen_kerangka(titik_poligon, titik_cabang, kkv_poligon, kkv_cabang,
    abs(dh_pergi + dh_pulang) <= dh_toleransi)) stored;   -- syaratnya sama dengan dh_ok (kolom terhitung tidak bisa merujuk kolom terhitung lain)
comment on column sipintas.kk_kerangka.dh_selisih is 'Selisih beda tinggi pergi + pulang (mm). Seharusnya 0; sisanya kesalahan ukur.';
comment on column sipintas.kk_kerangka.dh_ok is 'KKV memenuhi: |dh_selisih| tidak lebih dari 12 mm akar D (D dalam km).';
comment on column sipintas.kk_kerangka.persen_kkv is 'Progres KKV: 50% titik terukur, 50% selisih beda tinggi memenuhi.';

notify pgrst, 'reload schema';

-- Pemeriksaan: catatan kerangka terakhir tiap kelompok, status KKV menurut aturan lama (rerata) dan aturan baru (selisih).
-- Kolom "periksa" menandai isian yang tandanya sama atau tampaknya diketik dalam meter (tiga angka di belakang koma).
select p.nama as periode, k.no as kelompok, to_char(x.tanggal, 'DD-MM-YYYY') as catatan_terakhir,
       trim_scale(x.dh_pergi) as pergi_mm, trim_scale(x.dh_pulang) as pulang_mm, trim_scale(x.dh_selisih) as selisih_mm, trim_scale(x.dh_toleransi) as batas_mm,
       case abs((x.dh_pergi - x.dh_pulang) / 2) < x.dh_toleransi when true then 'memenuhi' when false then 'tidak memenuhi' else 'belum dihitung' end as status_lama,
       case x.dh_ok when true then 'memenuhi' when false then 'tidak memenuhi' else 'belum dihitung' end as status_baru,
       x.persen_kkv as kkv, round((x.persen_kkh + x.persen_kkv) / 2, 2) as shift_1,
       case when x.dh_pergi <> round(x.dh_pergi, 2) or x.dh_pulang <> round(x.dh_pulang, 2) then 'periksa satuan: isiannya mm, bukan meter'
            when not x.dh_ok and x.dh_pergi * x.dh_pulang > 0 then 'periksa tanda: pergi dan pulang bertanda sama' else '' end as periksa
  from (select distinct on (kelompok_id) * from sipintas.kk_kerangka order by kelompok_id, tanggal desc) x
  join sipintas.kk_kelompok k on k.id = x.kelompok_id
  join sipintas.kk_periode p on p.id = k.periode_id
 where not p.dikunci
 order by p.kode desc, k.no;
