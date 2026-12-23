-- =====================================================================
-- SIPINTAS Kemah Kerja - nama komponen & bobot periode berjalan (23 Des 2026)
-- Jalankan SETELAH 20261219001000_kk_soal_pilihan.sql. Aman dijalankan ulang.
--
-- Permintaan Calvin (23 Des 2026):
--   1. Nama komponen: "eLOK" (Pre-test eLOK) -> "Tes Awal"; "Pre-test" (Pre-test Alat) -> "Ujian Praktik".
--      Berlaku untuk SEMUA periode (kode komponen tetap 'elok' dan 'pretest', sehingga rumus, impor,
--      dan data lama tidak berubah). Uraian butir "Nilai tes eLOK" -> "Nilai Tes Awal".
--   2. Bobot KK periode berjalan berubah:
--        lama: eLOK 5, Pre-test 10, Shift 1 19, Shift 2 18, Shift 3 18, Studio 30
--        baru: Tes Awal 10, Ujian Praktik 15, Shift 1 17, Shift 2 17, Shift 3 16, Studio 25   (total 100)
--      Periode berjalan = periode yang BELUM dikunci dan statusnya bukan 'selesai'. Bila ada lebih dari
--      satu, migrasi berhenti dan meminta kode periode diisi di v_kode (bagian 2). Periode lain
--      (mis. 2025/2026) tetap memakai bobot lamanya. Periode baru berikutnya menyalin bobot dari
--      periode terbaru (kk_buat_periode), jadi ikut memakai bobot baru.
--      Nilai akhir dihitung ulang otomatis oleh view/RPC rekap (tidak ada nilai tersimpan yang diubah).
-- File ini murni ASCII.
-- =====================================================================

-- ---------------------------------------------------------------- 1. nama komponen (semua periode)
update sipintas.kk_komponen
   set nama = 'Tes Awal', grup = 'Tes Awal & Ujian Praktik'
 where kode = 'elok' and (nama is distinct from 'Tes Awal' or grup is distinct from 'Tes Awal & Ujian Praktik');

update sipintas.kk_komponen
   set nama = 'Ujian Praktik', grup = 'Tes Awal & Ujian Praktik'
 where kode = 'pretest' and (nama is distinct from 'Ujian Praktik' or grup is distinct from 'Tes Awal & Ujian Praktik');

update sipintas.kk_komponen
   set petunjuk = 'Nilai Tes Awal (tes daring, a3). Diinput admin per NIM.'
 where kode = 'elok' and petunjuk = 'Nilai tes daring eLOK (a3). Diinput admin per NIM.';

update sipintas.kk_butir b
   set uraian = 'Nilai Tes Awal'
  from sipintas.kk_komponen k
 where k.id = b.komponen_id and k.kode = 'elok' and b.uraian = 'Nilai tes eLOK';

-- ---------------------------------------------------------------- 2. bobot periode berjalan
do $$
declare
  v_kode   text := null;   -- isi bila perlu memilih periode secara manual, mis. '2026/2027'
  v_per    record;
  v_n      integer;
  v_daftar text;
  v_total  numeric;
begin
  if v_kode is not null then
    select p.* into v_per from sipintas.kk_periode p where p.kode = v_kode;
    if not found then raise exception 'Periode KK dengan kode % tidak ditemukan.', v_kode; end if;
  else
    select count(*), string_agg(format('%s (%s%s)', p.kode, p.status, case when p.dikunci then ', dikunci' else '' end), ', ')
      into v_n, v_daftar
      from sipintas.kk_periode p where not p.dikunci and p.status <> 'selesai';
    if v_n = 0 then
      raise notice 'Tidak ada periode KK yang sedang berjalan; bobot tidak diubah. Isi v_kode untuk memilih periode secara manual.';
      return;
    elsif v_n > 1 then
      raise exception 'Ada % periode KK yang belum selesai: %. Isi v_kode di bagian 2 dengan kode periode yang dimaksud.', v_n, v_daftar;
    end if;
    select p.* into v_per from sipintas.kk_periode p where not p.dikunci and p.status <> 'selesai';
  end if;
  if v_per.dikunci then raise exception 'Periode % sudah dikunci; buka kuncinya dulu bila bobot memang harus diubah.', v_per.kode; end if;

  update sipintas.kk_komponen k
     set bobot = v.bobot
    from (values ('elok', 10), ('pretest', 15), ('shift1', 17), ('shift2', 17), ('shift3', 16), ('studio', 25)) as v(kode, bobot)
   where k.periode_id = v_per.id and k.kode = v.kode and k.bobot is distinct from v.bobot;
  get diagnostics v_n = row_count;

  select sum(k.bobot) into v_total from sipintas.kk_komponen k where k.periode_id = v_per.id;
  if v_total is distinct from 100 then
    raise exception 'Total bobot periode % menjadi % (seharusnya 100). Periksa daftar komponennya.', v_per.kode, v_total;
  end if;
  raise notice 'Periode % (%): % komponen diperbarui; total bobot = %.', v_per.kode, v_per.nama, v_n, trim(trailing '.' from trim(trailing '0' from v_total::text));
end $$;

-- ---------------------------------------------------------------- pemeriksaan
select p.kode, p.status, p.dikunci,
       string_agg(format('%s %s%%', k.nama, trim(trailing '.' from trim(trailing '0' from k.bobot::text))), ' . ' order by k.urutan) as komponen,
       sum(k.bobot) as total_bobot
  from sipintas.kk_periode p join sipintas.kk_komponen k on k.periode_id = p.id
 group by p.id, p.kode, p.status, p.dikunci
 order by p.kode;
