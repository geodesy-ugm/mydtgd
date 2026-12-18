-- =====================================================================
-- MyDTGD v2.0 — 11 · Keputusan Calvin (20 Nov 2026) untuk Kemah Kerja
--   1. Nilai resmi KK 2025/2026 = dihitung ulang dengan rumus yang benar
--      (v_kk_rekap). nilai_tercatat/huruf_tercatat tetap disimpan sebagai
--      riwayat pembanding; tidak ada perubahan data yang diperlukan.
--   2. Kelompok 19: pre-test alat = rerata tiga soal (sudah demikian sejak impor).
--   3. Skor 0 di sheet = isian kosong → dihapus; penilaian kelompok yang jadi
--      tidak lengkap dibuka (draf) agar dapat dilengkapi penilai/admin.
--   4. Pemantau KK: herisutanta@, cecep.pratama@ (admin tetap sigitm@).
-- Jalankan SETELAH 20261120000100 + impor 11. Aman dijalankan ulang.
-- =====================================================================

-- ---------- 4. Pemantau KK (baris SIPINTAS mereka sudah ada: pemantau skripsi)
update core.akses a
   set cakupan = a.cakupan || '{kk}'::text[],
       peran_khusus = concat_ws(' & ', a.peran_khusus, 'pemantau Kemah Kerja')
  from core.orang o
 where o.id = a.orang_id and a.aplikasi_id = 'sipintas'
   and o.email in ('herisutanta@ugm.ac.id', 'cecep.pratama@ugm.ac.id')
   and a.level = 'pemantau' and a.cakupan is not null and not ('kk' = any (a.cakupan));

insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, cakupan, catatan)
select o.id, 'sipintas', 'pemantau', 'pemantau Kemah Kerja', '{kk}', 'Keputusan Calvin 20 Nov 2026'
from core.orang o
where o.email in ('herisutanta@ugm.ac.id', 'cecep.pratama@ugm.ac.id')
on conflict (orang_id, aplikasi_id) do nothing;

-- ---------- 3. Skor 0 dari sheet = kosong
with hapus as (
  delete from sipintas.kk_nilai n
   using sipintas.kk_penilaian p, sipintas.kk_kelompok k, sipintas.kk_periode pr
   where n.penilaian_id = p.id and p.kelompok_id = k.id and k.periode_id = pr.id
     and pr.kode = '2025/2026' and p.sumber = 'impor_sheet' and n.skor = 0 and not pr.dikunci
  returning n.penilaian_id
)
update sipintas.kk_penilaian p
   set dikunci = false, dikirim_at = null,
       catatan = concat_ws(E'\n', p.catatan, 'Skor 0 di sheet dianggap kosong (keputusan 20 Nov 2026); lengkapi lalu kirim.')
 where p.id in (select distinct penilaian_id from hapus);

-- Pemeriksaan
select o.email, a.level, a.cakupan from core.akses a join core.orang o on o.id = a.orang_id
 where a.aplikasi_id = 'sipintas' and (a.cakupan is null or 'kk' = any (a.cakupan)) order by 2, 1;
select v.kelompok_no, v.komponen_kode, v.status, v.jumlah_terisi, v.jumlah_anggota * v.jumlah_butir as seharusnya
  from sipintas.v_kk_penilaian v join sipintas.kk_periode pr on pr.id = v.periode_id
 where pr.kode = '2025/2026' and not v.dikunci order by 1, 2;
