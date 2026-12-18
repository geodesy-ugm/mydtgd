#!/bin/bash
# Bangun ulang DB t dengan SEMUA migrasi & impor (01–09, KK, PRGG, KP, kinerja) + argumen tambahan (migrasi baru).
cd "$(dirname "$0")/../.." || exit 1
M=supabase/migrations; I=supabase/_impor_lokal
bash supabase/tests/uji_lokal_db.sh $M/*1119000900* $I/10_impor_disertasi.sql \
  $M/20261120000100_kemah_kerja.sql $I/11_impor_kk.sql $M/20261120000200_kk_keputusan.sql \
  $M/20261120000300_prgg.sql $I/12_impor_prgg.sql \
  $M/20261120000400_kerja_praktik.sql $I/13_impor_kp.sql $M/20261120000500_kp_keputusan.sql \
  $M/20261120000600_kinerja_rekap_dosen.sql "$@"
