#!/bin/bash
# Bangun ulang DB t dengan semua migrasi + impor lokal (db_semua.sh), jalankan ulang migrasi KK (harus aman diulang), lalu uji KK:
# 04b (bobot komponen), 04c (Peta Lokasi & ganti set lokasi), 04d (Monitoring Progress, presensi & hari pergantian shift),
# 04e (tim polut di Shift 1 dan Studio), 04 (menyeluruh).
# Migrasi KK terbaru: 20261231000100_kk_selisih_beda_tinggi.sql.
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations
bash supabase/tests/db_semua.sh || exit 1
for f in 20261219001000_kk_soal_pilihan 20261227000100_kk_peta_dosen 20261228000100_kk_monitoring 20261228001000_kk_pergantian_shift 20261228002000_kk_tim_polut 20261228003000_kk_polut_satu_penilai 20261230000500_kk_persen_hitungan 20261231000100_kk_selisih_beda_tinggi; do   # aman diulang, berurutan
  psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -q -f $M/$f.sql || exit 1
done
for u in 04b_uji_kk_bobot 04c_uji_kk_peta 04d_uji_kk_monitoring 04e_uji_kk_polut; do
  psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/$u.sql 2>&1 \
    | grep -E "NOTICE|ERROR|GAGAL|LULUS|diharapkan" | sed "s/^psql:[^ ]* //" ; [ ${PIPESTATUS[0]} -eq 0 ] || exit 1
done
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/04_uji_kk.sql 2>&1 \
  | grep -E "NOTICE|ERROR|GAGAL|LULUS|LINE|DETAIL|HINT" | sed "s/^psql:[^ ]* //"
