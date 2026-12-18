#!/bin/bash
# Uji UI Pendaftaran PRGG (Hub Mahasiswa): DB uji (db_prgg_hub.sh) lalu Chrome headless.
# Emulator: python3 supabase/tests/pgrest_mini.py <web> 8787 (web = salinan MyDTGD dengan js/mydtgd-auth.js versi uji → localhost)
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_prgg_hub.sh || exit 1
python3 supabase/tests/uji_ui_prgg_hub.py
