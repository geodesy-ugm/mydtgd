#!/bin/bash
# Bangun ulang DB t lengkap (semua migrasi + impor lokal, termasuk KP/PRGG s.d. Des 2026) + migrasi KK,
# lalu jalankan uji KK (04). Migrasi KK terbaru: 20261223001000_kk_nama_bobot_komponen.sql (diuji di 04b sebelum 04).
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations
bash supabase/tests/db_lengkap.sh $M/20261122000100_kk_kinerja_lokasi.sql \
  $M/20261122000200_kp_kinerja_admin.sql $M/20261122000300_prgg_mk_kinerja.sql \
  $M/20261123000900_kk_kartu_periode_baru.sql $M/20261124000100_prgg_anggota_tautan.sql \
  $M/20261124000200_kp_kelola_anggota.sql $M/20261124001000_kk_kelola_anggota_luas.sql \
  $M/20261125001100_kp_impor_opsional.sql $M/20261208001000_kp_hub_pendaftaran.sql \
  $M/20261217000100_kp_email_penilaian.sql $M/20261219001000_kk_soal_pilihan.sql \
  $M/20261223001000_kk_nama_bobot_komponen.sql || exit 1
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -q -f $M/20261219001000_kk_soal_pilihan.sql || exit 1   # aman diulang
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/04b_uji_kk_bobot.sql 2>&1 \
  | grep -E "NOTICE|ERROR|GAGAL|LULUS|diharapkan" | sed "s/^psql:[^ ]* //" ; [ ${PIPESTATUS[0]} -eq 0 ] || exit 1
psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/04_uji_kk.sql 2>&1 \
  | grep -E "NOTICE|ERROR|GAGAL|LULUS|LINE|DETAIL|HINT" | sed "s/^psql:[^ ]* //"
