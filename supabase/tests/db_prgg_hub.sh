#!/bin/bash
# DB uji "t" untuk Hub Mahasiswa (Pendaftaran KP + PRGG): SEMUA migrasi + impor lokal (sama dengan db_kp_hub.sh,
# termasuk 20261208002000_prgg_hub_pendaftaran.sql). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -v ON_ERROR_STOP=1 -f supabase/tests/24_uji_prgg_hub.sql
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_kp_hub.sh || exit 1
echo "DB t (hub mahasiswa: KP + PRGG) siap"
