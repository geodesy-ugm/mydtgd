-- =====================================================================
-- SIPINTAS PRGG - Rekap Nilai untuk dosen biasa (26 Des 2026)
-- Jalankan SETELAH 20261124000100_prgg_anggota_tautan.sql (urutan nama file sudah benar).
-- Aman dijalankan ulang. File ini murni ASCII.
--
-- Permintaan (masukan Pak Harin, 26 Des 2026, lewat Calvin):
--   Dosen yang menjadi pembimbing/penguji PRGG ingin melihat nilai penilai lain pada kelompok
--   yang sama agar antarpenguji bisa saling membandingkan. Seperti SIPINTAS Skripsi
--   (sipintas.rekap_saya), dosen biasa mendapat tab "Rekap Nilai" yang HANYA berisi kelompok
--   yang ia bimbing/uji.
--
-- Aturan:
--   * Baris = mahasiswa x mata kuliah (PRGG I / PRGG II / PRGG) pada kelompok yang penilainya
--     termasuk saya UNTUK MATA KULIAH ITU (pembimbing PRGG I yang bukan penilai PRGG II tidak
--     melihat nilai PRGG II kelompok tsb).
--   * Nilai per peran (rerata berbobot butir, bukan skor per butir/CPMK):
--       - milik saya: selalu tampil (draf ditandai);
--       - milik penilai lain: tampil hanya bila sudah FINAL (terkirim). Draf penilai lain
--         hanya terlihat statusnya.
--   * Nilai akhir & huruf hanya muncul bila ketiga peran final dan lengkap (sama dengan Skripsi).
--   * Tanggal responsi = tanggal penilaian penguji paling awal pada mata kuliah itu
--     (bila penguji belum mengisi tanggal: tanggal penilaian mana pun paling awal).
--   * Admin/pemantau tetap memakai sipintas.prgg_rekap (semua kelompok).
-- =====================================================================

create or replace function sipintas.prgg_rekap_saya(p_periode_id uuid default null)
returns table (periode_id uuid, periode_kode text, periode_nama text,
               mk_id integer, mk_kode text, mk_nama text, mk_urutan smallint,
               kelompok_id uuid, kelompok_no smallint, judul text, pembimbing_kode text, pembimbing_nama text,
               mahasiswa_id uuid, nim text, nama text, status text, peran_saya text, tanggal date,
               komponen jsonb, semua_final boolean, nilai_akhir numeric, huruf text)
language sql stable security definer set search_path = '' as $$
  with me as (select private.orang_saya() as id),
  saya as (      -- (kelompok, mata kuliah) yang saya nilai + peran saya
    select p.kelompok_id, k.mk_id, string_agg(k.kode, ',' order by k.urutan) as peran
    from sipintas.prgg_penilaian p
    join sipintas.prgg_komponen k on k.id = p.komponen_id, me
    where me.id is not null and p.penilai_id = me.id
      and (p_periode_id is null or k.periode_id = p_periode_id)
    group by p.kelompok_id, k.mk_id),
  kom as (
    select k.id, k.mk_id, k.kode, k.bobot, k.urutan,
           (select sum(b.bobot) from sipintas.prgg_butir b where b.mk_id = k.mk_id) as sb,
           (select count(*) from sipintas.prgg_butir b where b.mk_id = k.mk_id)::int as nb
    from sipintas.prgg_komponen k where k.mk_id in (select s.mk_id from saya s)),
  pen as (
    select p.id, p.kelompok_id, p.komponen_id, p.dikunci, p.penilai_id, p.tanggal, kom.kode, kom.mk_id,
           exists (select 1 from sipintas.prgg_nilai n where n.penilaian_id = p.id) as ada_skor
    from sipintas.prgg_penilaian p
    join kom on kom.id = p.komponen_id
    join saya s on s.kelompok_id = p.kelompok_id and s.mk_id = kom.mk_id),
  tgl as (
    select pen.kelompok_id, pen.mk_id,
           coalesce(min(pen.tanggal) filter (where pen.kode <> 'pembimbing'), min(pen.tanggal)) as tanggal
    from pen group by pen.kelompok_id, pen.mk_id),
  nil as (
    select n.penilaian_id, n.mahasiswa_id, count(*)::int as terisi, sum(b.bobot * n.skor) as sbs, sum(b.bobot) as sbi
    from sipintas.prgg_nilai n join sipintas.prgg_butir b on b.id = n.butir_id
    where n.penilaian_id in (select pen.id from pen)
    group by n.penilaian_id, n.mahasiswa_id),
  ang as (
    select a.kelompok_id, a.mahasiswa_id, a.status from sipintas.prgg_anggota a
    where a.kelompok_id in (select s.kelompok_id from saya s)),
  per as (
    select s.mk_id, ang.kelompok_id, ang.mahasiswa_id, kom.kode, kom.nb, kom.bobot, kom.urutan,
           pen.id as pen_id, pen.penilai_id, pen.tanggal as pen_tanggal,
           coalesce(nil.terisi, 0) as terisi, coalesce(pen.dikunci, false) as final,
           (pen.penilai_id is not null and pen.penilai_id = me.id) as milik_saya,
           case when pen.id is null then null when pen.dikunci then 'final' when pen.ada_skor then 'draf' else 'belum' end as st,
           round(nil.sbs / nullif(nil.sbi, 0), 2) as nilai,
           nil.sbs / nullif(kom.sb, 0) * kom.bobot / 100 as kontribusi
    from saya s
    join ang on ang.kelompok_id = s.kelompok_id
    join kom on kom.mk_id = s.mk_id
    left join pen on pen.kelompok_id = ang.kelompok_id and pen.komponen_id = kom.id
    left join nil on nil.penilaian_id = pen.id and nil.mahasiswa_id = ang.mahasiswa_id
    cross join me),
  agg as (
    select per.mk_id, per.kelompok_id, per.mahasiswa_id,
           jsonb_object_agg(per.kode, jsonb_build_object(
             'nilai',        case when per.final or per.milik_saya then per.nilai end,
             'kontribusi',   case when per.final or per.milik_saya then round(per.kontribusi, 4) end,
             'terisi',       case when per.final or per.milik_saya then per.terisi end,
             'jumlah_butir', per.nb,
             'bobot',        per.bobot,
             'urutan',       per.urutan,
             'final',        per.final,
             'saya',         per.milik_saya,
             'status',       per.st,
             'penilai',      (select coalesce(d.nama_gelar, o.nama) from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = per.penilai_id),
             'tanggal',      per.pen_tanggal)) as komponen,
           bool_and(per.final) as semua_final,
           bool_and(per.final and per.terisi = per.nb) as lengkap,
           sum(per.kontribusi) as total
    from per group by per.mk_id, per.kelompok_id, per.mahasiswa_id),
  pemb as (
    select pen.kelompok_id, pen.mk_id, pen.penilai_id from pen where pen.kode = 'pembimbing')
  select pr.id, pr.kode, pr.nama,
         m.id, m.kode, m.nama, m.urutan,
         kl.id, kl.no, kl.judul, d.kode_dosen, coalesce(d.nama_gelar, od.nama),
         ang.mahasiswa_id, mh.nim, o.nama, ang.status, s.peran, tgl.tanggal,
         agg.komponen, agg.semua_final,
         case when agg.lengkap and ang.status = 'aktif' then round(agg.total, 2) end,
         case when agg.lengkap and ang.status = 'aktif' then sipintas.huruf(agg.total, 'prgg') end
  from saya s
  join ang on ang.kelompok_id = s.kelompok_id
  join agg on agg.kelompok_id = s.kelompok_id and agg.mk_id = s.mk_id and agg.mahasiswa_id = ang.mahasiswa_id
  join sipintas.prgg_kelompok kl on kl.id = s.kelompok_id
  join sipintas.prgg_periode pr on pr.id = kl.periode_id
  join sipintas.prgg_mk m on m.id = s.mk_id
  join core.orang o on o.id = ang.mahasiswa_id
  join core.mahasiswa mh on mh.orang_id = ang.mahasiswa_id
  left join tgl on tgl.kelompok_id = s.kelompok_id and tgl.mk_id = s.mk_id
  left join pemb on pemb.kelompok_id = s.kelompok_id and pemb.mk_id = s.mk_id
  left join core.dosen d on d.orang_id = pemb.penilai_id
  left join core.orang od on od.id = pemb.penilai_id
  order by pr.kode desc, m.urutan, kl.no, o.nama
$$;
revoke execute on function sipintas.prgg_rekap_saya(uuid) from public, anon;
grant  execute on function sipintas.prgg_rekap_saya(uuid) to authenticated;
grant  execute on function sipintas.prgg_rekap_saya(uuid) to service_role;
