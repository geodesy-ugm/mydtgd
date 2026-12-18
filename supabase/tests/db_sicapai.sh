#!/bin/bash
# DB uji "t" untuk SICAPAI: db_akurasi.sh (semua migrasi + orang dummy) + orang uji SICAPAI (tendik PIC & admin, THL),
# lalu migrasi SICAPAI dijalankan ulang (agar admin fadilasobasita@ terbentuk) + impor 001100 (agar PIC terpasang). Lalu:
#   psql -h /tmp -p 54329 -U postgres -d t -f supabase/tests/10_uji_sicapai.sql
#   python3 supabase/tests/uji_impor_sicapai.py
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_akurasi.sh || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -q -d t"
# hapus hasil impor pertama (PIC belum ada saat itu) agar impor ulang memasang PIC
$P -c "delete from sicapai.periode" >/dev/null || exit 1
$P <<'SQL' || exit 1
insert into core.orang (email, nama) values
 ('fadilasobasita@mail.ugm.ac.id','Fadila Sobasita'), ('sigitm@ugm.ac.id','Sigit Munjani'), ('afiat@ugm.ac.id','Afiat Edy Darmawan'),
 ('susan@ugm.ac.id','Susana Okifiani'), ('hanifahdwi@ugm.ac.id','Hanifah Dwi Yuniati'), ('nuri_ana@ugm.ac.id','Nuriana'),
 ('i.hanun.azizi@mail.ugm.ac.id','Iqbal Hanun Azizi'), ('wagiyo.tgd@ugm.ac.id','Wagiyo'), ('dwi.sapto@ugm.ac.id','Dwi Sapto Wardoyo'),
 ('myt@ugm.ac.id','Maryoto'), ('zulfian.isnaini.cahya@mail.ugm.ac.id','Zulfian Isnaini Cahya'), ('thl.satu@mail.ugm.ac.id','THL Satu'),
 ('andris.tgd@ugm.ac.id','Andris')
on conflict (email) do nothing;
insert into core.tendik (orang_id, jabatan, status) select id, 'Tendik', 'Aktif' from core.orang
 where email in ('fadilasobasita@mail.ugm.ac.id','sigitm@ugm.ac.id','afiat@ugm.ac.id','susan@ugm.ac.id','hanifahdwi@ugm.ac.id',
  'nuri_ana@ugm.ac.id','i.hanun.azizi@mail.ugm.ac.id','wagiyo.tgd@ugm.ac.id','dwi.sapto@ugm.ac.id','myt@ugm.ac.id',
  'zulfian.isnaini.cahya@mail.ugm.ac.id','andris.tgd@ugm.ac.id') on conflict do nothing;
insert into core.thl (orang_id, unit, status) select id, 'Sekretariat', 'Aktif' from core.orang where email = 'thl.satu@mail.ugm.ac.id' on conflict do nothing;
SQL
$P -f supabase/migrations/20261122001000_sicapai.sql >/dev/null 2>&1 || { echo "GAGAL ulang 001000"; exit 1; }
$P -f supabase/migrations/20261122001100_impor_sicapai.sql >/dev/null 2>&1 || { echo "GAGAL 001100"; exit 1; }
echo "DB t (sicapai) siap"
