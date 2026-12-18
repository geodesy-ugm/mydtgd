#!/bin/bash
# Uji GAS SIRISMA_Publikasi.gs terhadap DB uji (db_publikasi.sh): token, putaran dengan batas waktu → lanjutan,
# gabung lintas sumber (Scopus + OpenAlex + SINTA + Scholar), klasifikasi jenis/kuartil/akreditasi/buku, metrik, prodi,
# permintaan "Ambil data sekarang", idempoten, token salah ditolak.
cd "$(dirname "$0")/../.." || exit 1
bash supabase/tests/db_publikasi.sh >/dev/null || exit 1
P="psql -h /tmp -p 54329 -U postgres -v ON_ERROR_STOP=1 -qtA -d t"
SA="select set_config('request.jwt.claims', '{\"email\":\"calvin.wijaya@mail.ugm.ac.id\",\"role\":\"authenticated\"}', false); set role authenticated;"
TOK=$($P -c "$SA select sirisma.pub_buat_token();" | tail -1)
# hanya CLV & TAD yang di-fetch dalam uji
$P -c "update sirisma.pub_dosen set aktif = (orang_id in (select orang_id from core.dosen where kode_dosen in ('CLV','TAD')))" >/dev/null
$P -c "update sirisma.sinta_prodi set url = null where not ugm" >/dev/null
rm -f /tmp/gas_pub_props.json /tmp/gas_pub_trig.json
pkill -f pgrest_mini.py 2>/dev/null; sleep 0.3
python3 supabase/tests/pgrest_mini.py /tmp 8787 >/tmp/pgrest_gaspub.log 2>&1 & sleep 1.2
gagal=0
cek() { if eval "$2"; then echo "OK  $1"; else echo "GAGAL $1"; gagal=1; fi; }
sama() { local x; x=$($P -c "$2"); if [ "$x" = "$3" ]; then echo "OK  $1"; else echo "GAGAL $1 (dapat: $x, harus: $3)"; gagal=1; fi; }
G="node supabase/tests/uji_gas_publikasi.js supabase/tools/gas/SIRISMA_Publikasi.gs $TOK"
TH=$(date +%Y)
AWAL=$($P -c "select count(*) from sirisma.pub_karya")

OUT=$($G "cekKoneksi()"); echo "$OUT" | grep "^LOG" | head -6
cek "cekKoneksi: Supabase OK, 2 dosen aktif" 'echo "$OUT" | grep -q "Supabase OK: 2 dosen aktif"'
OUT=$($G "pasangPemicu()")
cek "pasangPemicu: bulanan tgl 1 jam 2 + cekPermintaan 15 menit" 'echo "$OUT" | grep -q "PEMICU \[\"jalankanBulanan/tgl1@2\",\"cekPermintaan/15m\"\]"'

# putaran 1 dengan batas waktu habis segera → dijadwalkan lanjut, belum ada dosen diproses
OUT=$($G "BATAS_MS = -1; jalankanSekarang()"); echo "$OUT" | grep "^LOG"
cek "batas waktu → pemicu lanjutkan (+60 detik)" 'echo "$OUT" | grep -q "lanjutkan/+60000" && echo "$OUT" | grep -q "HASIL lanjut"'
sama "putaran tercatat berjalan (0/2 dosen)" "select status||' '||dosen_selesai||'/'||dosen_total||' '||pemicu from sirisma.pub_log order by id desc limit 1" "berjalan 0/2 manual"
OUT=$($G "jalankanSekarang()")
cek "putaran kedua ditolak selama putaran pertama berjalan" 'echo "$OUT" | grep -q "HASIL sibuk"'
OUT=$($G "lanjutkan()"); echo "$OUT" | grep "^LOG"
cek "lanjutkan() menyelesaikan putaran; pemicu lanjutan dihapus" 'echo "$OUT" | grep -q "HASIL selesai" && ! echo "$OUT" | grep -q "lanjutkan/"'
sama "log: selesai 2/2, tahun dari = tahun lalu" "select status||' '||dosen_selesai||'/'||dosen_total||' '||tahun_dari from sirisma.pub_log order by id desc limit 1" "selesai 2/2 $((TH-1))"
cek "panggilan sumber: Scopus, OpenAlex, SINTA garuda+buku, SerpApi" 'echo "$OUT" | grep PANGGILAN | grep -q "api.elsevier.com" && echo "$OUT" | grep PANGGILAN | grep -q "api.openalex.org/works" && echo "$OUT" | grep PANGGILAN | grep -q "view=garuda" && echo "$OUT" | grep PANGGILAN | grep -q "view=books" && echo "$OUT" | grep PANGGILAN | grep -q "serpapi.com"'
cek "SINTA: berhenti di halaman 1 tidak (halaman 2 diambil karena halaman 1 masih ada karya baru), berhenti setelah halaman lama" 'echo "$OUT" | grep PANGGILAN | grep -q "view=garuda&page=2" && ! echo "$OUT" | grep PANGGILAN | grep -q "view=garuda&page=3"'
cek "kunci SerpApi tidak tercetak di log" '! echo "$OUT" | grep -q "serp-uji"'

K="from sirisma.pub_karya k where"
sama "CASCADE-3D: satu baris (Scopus+OpenAlex+Scholar+impor), Q1 (persentil tahun lengkap 91), top10" \
  "select count(*)||' '||max(peringkat)||' '||bool_or(top10)||' '||max(jenis) $K judul_norm = private.pub_norm('CASCADE-3D: A GUI-Driven Framework for Automated 3D Building Model Reconstruction')" "1 q1 true jurnal"
sama "CASCADE-3D: sumber lengkap" "select array_to_string(sumber, ',') $K doi = '10.1109/jstars.2026.3663677'" "impor_scholar,impor_scopus,openalex,scholar,scopus"
sama "conference paper Scopus → prosiding internasional" "select jenis||' '||skala||' '||terindeks_scopus $K scopus_eid = '2-s2.0-900000002'" "prosiding internasional true"
sama "book chapter Scopus → bab_buku" "select jenis $K scopus_eid = '2-s2.0-900000003'" "bab_buku"
sama "OpenAlex: jurnal nasional (Widya Bhumi, STPN)" "select jenis||' '||skala $K openalex_id = 'W12'" "jurnal nasional"
sama "OpenAlex: proceedings-article di book series → prosiding" "select jenis $K openalex_id = 'W13'" "prosiding"
sama "OpenAlex: buku" "select jenis $K openalex_id = 'W16'" "buku"
sama "OpenAlex: dataset & Zenodo dilewati" "select count(*) $K openalex_id in ('W14','W15')" "0"
sama "SINTA Garuda: Sinta 2 → jurnal nasional s2 dengan DOI" "select jenis||' '||skala||' '||peringkat||' '||doi $K judul like 'Pemetaan Batas Desa%'" "jurnal nasional s2 10.22146/jgi.$TH.1"
sama "SINTA Garuda: prosiding seminar nasional" "select jenis||' '||skala $K judul like 'Seminar Kebumian%'" "prosiding nasional"
sama "SINTA Garuda: karya lebih lama dari tahun mulai tidak diambil" "select count(*) $K judul like 'Karya Lama Sekali%' or judul like 'Karya Halaman Dua%'" "0"
sama "SINTA Buku: buku referensi + ISBN" "select jenis||' '||kategori_buku||' '||isbn $K judul like 'Fotogrametri Digital%'" "buku referensi 978-623-359-001-2"
sama "Scholar: skripsi mahasiswa (venue = universitas) dilewati" "select count(*) $K judul like 'Analisis Ketelitian Data LiDAR Skripsi%'" "0"
sama "Scholar: karya sebelum tahun mulai dilewati" "select count(*) $K judul = 'Karya Scholar Lama'" "0"
sama "atribusi: CASCADE-3D milik CLV & TAD (fetch) + dosen impor" "select count(*) from sirisma.pub_karya_dosen kd join core.dosen d using (orang_id) join sirisma.pub_karya k on k.id = kd.karya_id where k.doi = '10.1109/jstars.2026.3663677' and d.kode_dosen in ('CLV','TAD')" "2"
sama "ID OpenAlex ditemukan lewat DOI (CLV → A5000000001; TAD tetap + A5000000002)" \
  "select string_agg(d.kode_dosen||':'||array_to_string(pd.id_openalex, ','), ' ' order by d.kode_dosen) from sirisma.pub_dosen pd join core.dosen d using (orang_id) where d.kode_dosen in ('CLV','TAD')" \
  "CLV:A5000000001 TAD:A5000000002,A5086120087"
sama "metrik bulan ini: SINTA 1234/321, Scopus h 7, Scholar h 12 i10 14" \
  "select sinta_overall||'/'||sinta_3yr||' '||scopus_h||' '||scholar_h||' '||scholar_i10 from sirisma.pub_metrik m join core.dosen d using (orang_id) where d.kode_dosen='CLV' and bulan = date_trunc('month', now())::date" "1234/321 7 12 14"
sama "skor SINTA prodi UGM diperbarui (10900/2600)" "select string_agg(distinct skor_overall||'/'||skor_3yr, ',') from sirisma.sinta_prodi where ugm and url is not null" "10900/2600"
sama "per_sumber tercatat di log" "select (per_sumber->>'scopus')::int > 0 and (per_sumber->>'openalex')::int > 0 and (per_sumber->>'sinta_garuda')::int > 0 from sirisma.pub_log order by id desc limit 1" "t"

# idempoten: putaran berikutnya tidak menambah baris
N1=$($P -c "select count(*) from sirisma.pub_karya")
OUT=$($G "jalankanSekarang()")
sama "putaran ulang tidak menggandakan karya" "select count(*) from sirisma.pub_karya" "$N1"

# koreksi superadmin bertahan setelah fetch
W12=$($P -c "select id from sirisma.pub_karya where openalex_id='W12'")
$P -c "$SA select sirisma.pub_koreksi($W12, '{\"koreksi\":{\"peringkat\":\"s3\"}}')" >/dev/null
OUT=$($G "jalankanSekarang()")
sama "koreksi superadmin (s3) tidak ditimpa fetch" "select koreksi->>'peringkat' from sirisma.pub_karya where openalex_id='W12'" "s3"

# permintaan dari SIRISMA
OUT=$($G "cekPermintaan()")
cek "cekPermintaan tanpa permintaan → diam" 'echo "$OUT" | grep -q "HASIL tidak ada permintaan"'
$P -c "$SA select sirisma.pub_minta_ambil()" >/dev/null
OUT=$($G "cekPermintaan()")
cek "cekPermintaan setelah tombol 'Ambil data sekarang' → putaran 'permintaan'" 'echo "$OUT" | grep -q "HASIL selesai"'
sama "log pemicu permintaan & permintaan dikosongkan" "select (select pemicu from sirisma.pub_log order by id desc limit 1)||' '||(diminta_at is null) from private.pub_gerbang" "permintaan true"

# tanpa SCOPUS_KEY → kuartil dari tab Scopus SINTA
OUT=$($G "ujiSatuDosen('CLV')" '{"SCOPUS_KEY":""}')
cek "tanpa SCOPUS_KEY: tab Scopus SINTA dipakai, Scopus API tidak dipanggil" 'echo "$OUT" | grep PANGGILAN | grep -q "view=scopus" && ! echo "$OUT" | grep PANGGILAN | grep -q "elsevier"'
cek "ujiSatuDosen tidak menulis (hanya log)" 'echo "$OUT" | grep -q "HASIL [0-9]* item"'

OUT=$(node supabase/tests/uji_gas_publikasi.js supabase/tools/gas/SIRISMA_Publikasi.gs "token-salah" "cekKoneksi()" 2>&1)
cek "token salah ditolak Supabase" 'echo "$OUT" | grep -q "Token GAS publikasi tidak valid"'
pkill -f "pgrest_mini.py /tmp" 2>/dev/null
rm -f /tmp/gas_pub_props.json /tmp/gas_pub_trig.json
[ $gagal = 0 ] && echo "SEMUA UJI GAS PUBLIKASI LULUS"; exit $gagal
