#!/bin/bash
# Uji alur GAS pengirim terhadap DB uji SIGMA: personal (sapaan & tautan berhenti per penerima), BCC (batch ditolak → satu per satu),
# kuota habis → sisa antrean menunggu, putaran berikutnya melanjutkan.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_sigma.sh >/dev/null || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -qtA -d t"
TOK=$($P -c "select set_config('request.jwt.claims', '{\"email\":\"calvin.wijaya@mail.ugm.ac.id\",\"role\":\"authenticated\"}', false); set role authenticated; select sigma.buat_token_gas();" | tail -1)
$P >/dev/null <<'SQL'
select set_config('request.jwt.claims', '{"email":"krishna.dut2002@mail.ugm.ac.id","role":"authenticated"}', false);
set role authenticated;
create temp table x as select (sigma.simpan_newsletter(null, '{"judul":"Uji GAS","template":"pengumuman","personalisasi":true,"html":"<html><body><div>Yth. {{NAMA_PENERIMA}},</div><p>isi isi isi isi isi isi isi isi isi isi</p><a href=\"{{TAUTAN_BERHENTI}}\">x</a></body></html>"}') ->> 'id')::uuid id;
select sigma.buat_broadcast((select id from x), 'personal', '{"kelompok":"manual","email":["a1@contoh.ac.id","a2@contoh.ac.id","tolak@contoh.ac.id","a4@contoh.ac.id"]}', null, 'gas personal');
select sigma.buat_broadcast((select id from x), 'bcc', '{"kelompok":"manual","email":["b1@contoh.ac.id","b2@contoh.ac.id","tolak.b@contoh.ac.id"]}', null, 'gas bcc');
SQL
pkill -f pgrest_mini.py 2>/dev/null; sleep 0.3
python3 supabase/tests/pgrest_mini.py /tmp 8787 >/tmp/pgrest_gas.log 2>&1 & sleep 1.2
gagal=0
cek() { if eval "$2"; then echo "OK  $1"; else echo "GAGAL $1"; gagal=1; fi; }
sama() { local x; x=$($P -c "$2"); if [ "$x" = "$3" ]; then echo "OK  $1"; else echo "GAGAL $1 (dapat: $x, harus: $3)"; gagal=1; fi; }
HIT="select count(*) filter (where k.status='terkirim')||'/'||count(*) filter (where k.status='gagal')||'/'||count(*) filter (where k.status='antre') from sigma.kirim k join sigma.broadcast b on b.id=k.broadcast_id where b.ringkasan="
G="node supabase/tests/uji_gas_sigma.js supabase/tools/gas/SIGMA_Pengirim.gs"
# putaran 1: kuota 3 → hanya 3 penerima personal diklaim
OUT=$($G "$TOK" 3); echo "$OUT" | grep -v TERKIRIM
sama "putaran 1 (kuota 3): 3 terkirim, 1 tetap antre saat kuota 0" "${HIT}'gas personal'" "3/0/1"
cek "sapaan nama & tautan berhenti bertoken per penerima" 'echo "$OUT" | grep TERKIRIM | grep -q "berhenti.html?t=[0-9a-f-]\{36\}"'
sama "kuota habis → antrean BCC belum disentuh" "${HIT}'gas bcc'" "0/0/3"
sama "sisa kuota (0) tercatat di SIGMA" "select kuota_sisa from private.sigma_gerbang" "0"
# putaran 2: kuota pulih (hari berikutnya)
OUT=$($G "$TOK" 500); echo "$OUT" | grep -v TERKIRIM
sama "putaran 2: broadcast personal selesai" "select status from sigma.broadcast where ringkasan='gas personal'" "selesai"
sama "putaran 2: penerima ditolak MailApp → gagal" "${HIT}'gas personal'" "3/1/0"
sama "BCC: batch ditolak → satu per satu, 2 terkirim 1 gagal" "${HIT}'gas bcc'" "2/1/0"
cek "BCC: To noreply-geodesi + BCC, tautan berhenti umum (tanpa token)" 'echo "$OUT" | grep TERKIRIM | grep -q "\"to\":\"noreply-geodesi@ugm.ac.id\",\"bcc\":\"b1@contoh.ac.id\"" && ! echo "$OUT" | grep TERKIRIM | grep -o "bcc\":\"b1[^}]*" | grep -q "?t="'
sama "galat MailApp tersimpan per penerima" "select galat from sigma.kirim where email='tolak.b@contoh.ac.id'" "Invalid email: tolak.b@contoh.ac.id"
OUT=$($G "$TOK" 500)
cek "putaran 3: antrean kosong, tidak ada kiriman" 'echo "$OUT" | grep -q "HASIL diproses: 0"'
OUT=$($G "token-salah" 500 2>&1)
cek "token salah ditolak Supabase" 'echo "$OUT" | grep -q "Token tidak valid"'
pkill -f "pgrest_mini.py /tmp" 2>/dev/null
[ $gagal = 0 ] && echo "SEMUA UJI GAS SIGMA LULUS"; exit $gagal
