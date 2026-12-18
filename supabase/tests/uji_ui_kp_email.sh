#!/bin/bash
# DB uji lengkap + migrasi email penilaian KP, lalu uji UI email (emulator: python3 supabase/tests/pgrest_mini.py <web> 8787).
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_lengkap.sh supabase/migrations/20261122000100_kk_kinerja_lokasi.sql \
  supabase/migrations/20261122000200_kp_kinerja_admin.sql supabase/migrations/20261122000300_prgg_mk_kinerja.sql \
  supabase/migrations/20261123000900_kk_kartu_periode_baru.sql supabase/migrations/20261124000100_prgg_anggota_tautan.sql \
  supabase/migrations/20261124000200_kp_kelola_anggota.sql supabase/migrations/20261124001000_kk_kelola_anggota_luas.sql \
  supabase/migrations/20261125001100_kp_impor_opsional.sql \
  supabase/migrations/20261208001000_kp_hub_pendaftaran.sql \
  supabase/migrations/20261217000100_kp_email_penilaian.sql || exit 1
python3 supabase/tests/uji_ui_kp_email.py
