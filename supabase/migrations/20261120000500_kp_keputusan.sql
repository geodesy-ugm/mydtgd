-- =====================================================================
-- MyDTGD v2.0 — 14 · Keputusan Calvin 20 Nov 2026 untuk SIPINTAS KP
--   1. No 28 Nicholas Anugrah Harefa (2025/2026, kel. 11): skor 0 butir 5 Dosen Pembimbing
--      = BELUM DIISI → skor dihapus, penilaian Dosen kelompok 11 kembali draf (nilai akhir
--      tidak terbentuk sampai dosen melengkapi). Nilai sheet (70,90 B) tetap sebagai pembanding.
--   2. NIM Alfian Nur Hidayat yang benar = 19/446538/TK/49643 (sudah dipakai impor 13).
--   3. Admin KP = sigitm@, pemantau KP = cecep.pratama@ (sudah oleh migrasi 400).
--   4. Respons Google Form lewat webhook (schema `gerbang` + GAS di spreadsheet respons).
-- Aman dijalankan ulang.
-- =====================================================================
do $$
declare v_pen uuid; v_n int;
begin
  select p.id into v_pen
  from sipintas.kp_penilaian p
  join sipintas.kp_komponen k on k.id = p.komponen_id and k.kode = 'pembimbing'
  join sipintas.kp_kelompok kl on kl.id = p.kelompok_id
  join sipintas.kp_periode per on per.id = kl.periode_id and per.kode = '2025/2026'
  join sipintas.kp_anggota a on a.kelompok_id = kl.id
  join core.mahasiswa m on m.orang_id = a.mahasiswa_id and m.nim = '22/494929/TK/54343';
  if v_pen is null then raise notice 'Penilaian Nicholas tidak ditemukan — lewati'; return; end if;

  delete from sipintas.kp_nilai n using sipintas.kp_butir b
   where n.penilaian_id = v_pen and b.id = n.butir_id and b.no = 5 and n.skor = 0;
  get diagnostics v_n = row_count;
  if v_n > 0 then
    update sipintas.kp_penilaian
       set dikunci = false, dikirim_at = null,
           catatan = concat_ws(E'\n', catatan, '2026-11-20 keputusan Calvin: skor 0 butir 5 (sheet) = belum diisi; dihapus, penilaian kembali draf.')
     where id = v_pen;
  end if;
  raise notice 'Skor 0 dihapus: %', v_n;
end $$;

select r.nim, r.nama, r.komponen -> 'pembimbing' as dosen, r.nilai_akhir, r.nilai_tercatat
from sipintas.v_kp_rekap r where r.nim = '22/494929/TK/54343';
