# MyDTGD Core — Supabase

Database tunggal MyDTGD v2.0 (project `mydtgd-core`, akun geodesi@ugm.ac.id, region Singapore).
Panduan lengkap & keputusan desain: Project doc `claude/sipintas-skripsi-supabase.md`.

## Urutan menjalankan (SQL Editor → New query → tempel → Run)

1. `migrations/20261119000100_core.sql` — schema `core` (orang, dosen, mahasiswa, akses, audit) + fungsi keamanan `private.*` + hook pendaftaran
2. `migrations/20261119000200_sipintas.sql` — schema `sipintas` (tugas_akhir, ujian, penguji, rubrik, penilaian, catatan) + view rekap + RPC
3. `migrations/20261119000300_rls_grants.sql` — GRANT minimum + Row Level Security
4. `migrations/20261119000400_seed_referensi.sql` — katalog aplikasi, rubrik proposal (7) & akhir (12), bobot, skala huruf
5. `migrations/20261119000500_aturan_skripsi.sql` — ketua sidang skripsi = pembimbing utama, level akses `pemantau`, butir kosong data lama
8. `migrations/20261119000600_akses_per_jenis.sql` — akses SIPINTAS per jenis (skripsi/tesis/disertasi), view & RPC untuk UI v2 (jalankan setelah impor)

## Impor data (sekali, dari spreadsheet)

6. `_impor_lokal/06_impor_core.sql` — dosen, tendik, mahasiswa, akses awal
7. `_impor_lokal/07_impor_skripsi.sql` — 156 skripsi, ujian, penilaian, catatan revisi (aman dijalankan ulang)

`_impor_lokal/` berisi data pribadi & nilai: diabaikan Git (`.gitignore`), **hapus setelah impor berhasil** dan jangan
ikut di-upload ke server. Untuk membuat ulang dari spreadsheet terbaru: `tools/bangun_impor.py` (lihat docstring).

Setelah itu: **Data API → Exposed schemas** tambahkan `core` dan `sipintas` (jangan `private`).

## Aturan keamanan

- Di frontend hanya **Project URL** + **publishable key** (`sb_publishable_…`). Aman karena RLS.
- **Secret key / service_role key dan password database tidak boleh** masuk ke kode, Git, atau folder web.
- Nilai hanya bisa ditulis lewat `rpc('kirim_nilai')`; tidak ada INSERT/UPDATE langsung dari browser.

## Pengujian lokal

UI end-to-end: `tests/uji_lokal.sh` (bangun DB uji), `tests/pgrest_mini.py` (emulator PostgREST + server statis),
`tests/uji_ui.py` (Chrome headless: admin tambah skripsi → jadwal → penguji → 3 dosen menilai → berita acara →
buka kunci & input atas nama → pemantau/afiat/mahasiswa/superadmin).

`tests/` berisi simulasi lingkungan Supabase + skenario RLS (data dummy). Diuji di PostgreSQL 16:
dosen lain ditolak, nilai terkunci tidak bisa dikirim ulang, skor di luar 0–100 ditolak,
mahasiswa tidak melihat butir nilai, tendik biasa tidak melihat apa pun, admin SIPINTAS bisa
mengelola, `anon` tidak punya akses schema. Rumus menghasilkan angka yang sama dengan sheet
(contoh: 80,14 / 79,57 / 80,00 → proposal 79,96; akhir 76,02 dari (2A+2B+C)/5).


## SIPINTAS Tesis (19 Nov 2026)

Desain & keputusan: Project doc `claude/sipintas-tesis-supabase.md`.

9. `migrations/20261119000700_ringkasan_nilai.sql` (bila belum)
10. `migrations/20261119000800_tesis.sql` — tahap `publikasi`, Penguji 2 = Pembimbing utama untuk tesis (bobot 0,5),
    tabel `publikasi` + skor tempat publikasi, skala huruf per jenis, `v_rekap` generik (NA tesis = (2P+5S+1Pub)/8),
    rubrik tesis. Rekap skripsi tidak berubah (diuji: 156 baris identik).
11. `_impor_lokal/09_impor_tesis.sql` — dibuat oleh `tools/bangun_impor_tesis.py` (lihat docstring) dari
    `tools/data/Penilaian Tesis*.xlsx` + `Catatan Tesis*.xlsx` + `dosen.csv`. Aman dijalankan ulang (hanya menghapus tesis impor).

**Perhatian setelah file 08:** jangan menjalankan ulang `04_seed_referensi.sql` dan `07_impor_skripsi.sql` versi lama
(07 lama menghapus SEMUA baris `impor_sheet` termasuk tesis, dan memakai trigger lama `trg_cek_ketua`). Bila skripsi perlu
diimpor ulang, bangun ulang 07 dengan `tools/bangun_impor.py` (sudah diperbaiki: hanya menghapus skripsi, trigger baru).

Uji: `tests/02_uji_tesis.sql` (alur admin tesis → 3 tahap → rekap, RLS per jenis) — jalankan pada DB uji berisi impor core.

## SIPINTAS Kemah Kerja (20 Nov 2026)

Desain & keputusan: Project doc `claude/sipintas-kk-supabase.md`.

12. `migrations/20261120000100_kemah_kerja.sql` — tabel `kk_periode`, `kk_komponen`, `kk_butir`, `kk_kelompok`, `kk_anggota`,
    `kk_penilaian`, `kk_nilai` + view `v_kk_*` + RPC `kk_kirim_nilai`, `kk_impor_kelompok` (CSV), `kk_impor_nilai` (eLOK),
    `kk_buka_kunci`, `kk_atur_komponen`, `kk_buat_periode`, `kk_kunci_periode`; skala huruf `kk`; cakupan akses `kk`;
    periode 2025/2026 + rubrik; sigitm@ = admin KK.
13. `_impor_lokal/11_impor_kk.sql` — dibuat oleh `tools/bangun_impor_kk.py` dari `tools/data/Penilaian Kemah Kerja - Sheet1.json`
    + `dosen.csv`. Aman dijalankan ulang (selama periode belum dikunci). Laporan: `_impor_lokal/laporan_impor_kk.md`.

Template CSV untuk tendik: `sipintas/assets/template/kk_kelompok.csv` dan `kk_nilai_elok.csv` (pemisah `;` atau `,`).

Uji: `tests/uji_kk_db.sh` (bangun DB lengkap + KK, lalu `tests/04_uji_kk.sql`). Glob di `uji_lokal_db.sh` kini `*1119000x00*`
agar tidak ikut menjalankan migrasi 20261120….
14. `migrations/20261120000200_kk_keputusan.sql` — keputusan 20 Nov 2026: pemantau KK (herisutanta@, cecep.pratama@),
    skor 0 dari sheet = kosong (dihapus; 9 penilaian kelompok kembali draf). Nilai resmi = hitung ulang (v_kk_rekap).
    `11_impor_kk.sql` versi baru sudah memakai aturan ini (bila impor diulang, tetap jalankan 14 untuk akses pemantau).

UI KK: `sipintas/js/sipintas-kk.js` (rute `#/kk`, `#/kk/nilai/<id>`, `#/kk/rekap`, `#/kk/admin`).
Uji UI: `python3 tests/uji_ui_kk.py` (emulator `tests/pgrest_mini.py web 8787`) — 33 pemeriksaan.

## SIPINTAS PRGG (20 Nov 2026)

Desain & keputusan: Project doc `claude/sipintas-prgg-supabase.md`.

15. `migrations/20261120000300_prgg.sql` — tabel `prgg_periode`, `prgg_komponen` (pembimbing 50 · penguji1 25 · penguji2 25),
    `prgg_butir` (11 CPMK, satu rubrik per periode), `prgg_kelompok` (judul + 6 tautan), `prgg_anggota`, `prgg_penilaian`, `prgg_nilai`
    + view `v_prgg_*` (termasuk `v_prgg_pi` untuk SIPORTO) + RPC `prgg_kirim_nilai`, `prgg_impor_kelompok` (CSV), `prgg_simpan_kelompok`
    (judul/tautan oleh admin atau pembimbing), `prgg_buka_kunci`, `prgg_atur_komponen`, `prgg_buat_periode`, `prgg_kunci_periode`;
    skala huruf `prgg`; satu dosen satu peran per kelompok (constraint trigger deferred); periode 2025/2026 + rubrik;
    sigitm@ = admin PRGG, cecep.pratama@ = pemantau PRGG.
16. `_impor_lokal/12_impor_prgg.sql` — dibuat oleh `tools/bangun_impor_prgg.py` dari `tools/data/Penilaian PRGG - Sheet1.json`
    + `dosen.csv`. Aman dijalankan ulang (selama periode belum dikunci). Laporan: `_impor_lokal/laporan_impor_prgg.md`.

Template CSV untuk tendik: `sipintas/assets/template/prgg_kelompok.csv` — sejak 22 Nov hanya `kelompok;nim;nama;email;judul`
(lihat bagian PRGG I & II di bawah).

Uji: `tests/uji_prgg_db.sh` (bangun DB lengkap + KK + PRGG, lalu `tests/05_uji_prgg.sql` dan regresi `04_uji_kk.sql`).

## SIPINTAS Kerja Praktik (20 Nov 2026)

Desain & keputusan: Project doc `claude/sipintas-kp-supabase.md`.

17. `migrations/20261120000400_kerja_praktik.sql` — tabel `kp_periode`, `kp_komponen` (pembimbing 60 · instansi 40),
    `kp_butir` (6 + 8 CPMK), `kp_kelompok` (pembimbing, instansi, tanggal, judul, tautan), `kp_anggota`, `kp_penilaian`,
    `kp_nilai`, `kp_penilai_instansi` (nama/bukti pembimbing lapangan per mahasiswa), `kp_respon_instansi` (respons Google Form)
    + view `v_kp_*` + RPC `kp_kirim_nilai`, `kp_respon_kelompok`, `kp_impor_kelompok` (CSV), `kp_impor_respon` (CSV respons form),
    `kp_tautkan_respon`, `kp_buat_token_gform`, `kp_simpan_kelompok`, `kp_buka_kunci`, `kp_atur_komponen`, `kp_buat_periode`,
    `kp_kunci_periode`; schema `gerbang` (webhook Google Form bertoken); skala huruf `kp`; periode 2025/2026 + rubrik;
    sigitm@ = admin KP, cecep.pratama@ = pemantau KP.
18. `_impor_lokal/13_impor_kp.sql` — dibuat oleh `tools/bangun_impor_kp.py` dari `tools/data/Penilaian KP - Sheet2.json` (2025/2026),
    `Penilaian KP - Sheet1.json` (2026/2027), `Form Penilaian Instansi KP - Responses.json` + `dosen.csv`.
    Aman dijalankan ulang (selama periode belum dikunci). Laporan: `_impor_lokal/laporan_impor_kp.md`.

Setelah migrasi 17: **Data API → Exposed schemas** tambahkan `gerbang` (hanya berisi webhook bertoken) bila ingin respons
Google Form masuk otomatis; skrip GAS: `tools/gas/kp_form_instansi_webhook.gs`. Tanpa webhook, admin KP dapat mengunggah
CSV respons (template `sipintas/assets/template/kp_respon_instansi.csv`).

Template CSV kelompok: `sipintas/assets/template/kp_kelompok.csv`. Uji: `tests/uji_kp_db.sh` (DB lengkap + KP,
`tests/06_uji_kp.sql` 68 pemeriksaan, regresi PRGG & KK).

### Keputusan & UI KP v2 (20 Nov 2026)

19. `migrations/20261120000500_kp_keputusan.sql` — No 28 Nicholas: skor 0 butir 5 Dosen = belum diisi → dihapus, penilaian
    kel. 11 kembali draf. (`tools/bangun_impor_kp.py` kini `NOL_TUNGGAL = 'kosong'`; NIM Alfian 19/446538 dikonfirmasi.)
20. UI: `sipintas/js/sipintas-kp.js` (Penilaian Saya, formulir Dosen/Instansi + "Muat dari Google Form", Rekap, Admin:
    kelompok & pembimbing, upload CSV, respons Google Form + token webhook, komponen & rubrik). Uji UI:
    `tests/uji_ui_kp.sh` (67 pemeriksaan; perlu salinan web dengan `js/mydtgd-auth.js` versi uji → localhost:8787).

## Kemah Kerja — kinerja, penilai interaktif, peta lokasi (22 Nov 2026)

15. `migrations/20261122000100_kk_kinerja_lokasi.sql` (jalankan setelah 20261120000600):
    * Kinerja: policy baca kk_kelompok/kk_anggota/kk_nilai berbasis himpunan (dihitung sekali per query) + RPC
      `kk_rekap(periode)`. Uji 7 periode (±51 ribu skor): rekap 18,7 detik → ±35 ms; halaman rekap ±0,4 detik.
    * CSV kelompok hanya `kelompok, nim, nama, email`; penilai lewat RPC `kk_atur_penilai` (tab "Atur penilai").
    * Lokasi: tabel `kk_lokasi_set`, `kk_lokasi` (GeoJSON WGS84), `kk_periode.lokasi_set_id`, `kk_kelompok.lokasi_id`;
      RPC `kk_simpan_lokasi_set`, `kk_pakai_lokasi_set`, `kk_atur_lokasi`, `kk_hapus_lokasi_set`.
UI: `sipintas/js/sipintas-kk.js` + pustaka `sipintas/js/vendor/leaflet-1.9.4/` (peta) dan `geo-bundle-1.min.js`
(hyparquet + proj4, dimuat hanya saat membaca GeoParquet/konversi koordinat).
Contoh file lokasi: `tests/data_geo/`. Uji: `tests/uji_kk_db.sh` (SQL) dan `tests/uji_ui_kk.py` (46 pemeriksaan).

## Kerja Praktik — kinerja, CSV 4 kolom, atur pembimbing, hapus kelompok/periode (22 Nov 2026)

21. `migrations/20261122000200_kp_kinerja_admin.sql` (jalankan setelah 20261122000100):
    * Kinerja: policy baca kp_kelompok/kp_anggota/kp_penilaian/kp_nilai/kp_penilai_instansi/kp_respon_instansi berbasis
      himpunan (`private.kp_kelompok_saya()`, dihitung sekali per query) + indeks + RPC `kp_rekap(periode)`.
      Uji 9 periode (±1.100 mahasiswa, ±15 ribu skor; `tests/kp_data_besar.sql`): rekap 7,8 detik → ±25 ms.
    * CSV kelompok hanya `kelompok, nim, nama, email` (kolom lain diabaikan). Pembimbing lewat RPC `kp_atur_pembimbing`
      (tab "Atur pembimbing", isi massal seperti KK; kelompok yang nilainya sudah final dilewati). Instansi, alamat,
      tanggal, judul, tautan, keterangan diisi di sistem (dialog kelompok oleh admin, "Ubah data KP" oleh pembimbing).
    * `kp_hapus_kelompok(kelompok, konfirmasi)` — wajib 'HAPUS' bila sudah ada skor; `kp_hapus_periode(periode, kode)` —
      wajib mengetik kode periode, periode tidak dikunci. Data mahasiswa & respons Google Form tidak ikut terhapus; audit tercatat.
22. UI: Rekap KP tanpa kolom nilai/huruf lama; dialog "Perubahan belum disimpan" bergaya (bukan `window.confirm`) di
    Skripsi, Tesis, Disertasi, KK, KP, PRGG (`konfirmasiTinggalkan` di `sipintas.js`). Muat ulang/tutup tab tetap memakai
    dialog bawaan browser (tidak dapat diubah tampilannya).
Uji: `tests/uji_kp_db.sh` (06_uji_kp.sql 81 pemeriksaan + regresi PRGG & KK; `KP_DATA_BESAR=1` untuk data kinerja),
`tests/uji_ui_kp.sh` (84 pemeriksaan), `tests/uji_ui_konfirmasi.py` (dialog di 6 modul, 30 pemeriksaan).

## PRGG I & II — kinerja, CSV 5 kolom, atur penilai, hapus kelompok/periode (22 Nov 2026)

23. `migrations/20261122000300_prgg_mk_kinerja.sql` (jalankan setelah 20261122000200; aman dijalankan ulang):
    * Tabel `prgg_mk` (mata kuliah dalam satu periode): periode lama → satu MK `prgg` "PRGG"; periode baru → `prgg1` "PRGG I"
      (semester 7) & `prgg2` "PRGG II" (semester 8). Kelompok & anggota dipakai bersama; peran, bobot, rubrik/PI, penilaian,
      nilai akhir & huruf terpisah per MK (bukan rata-rata PRGG I + II). `prgg_komponen`/`prgg_butir` kini punya `mk_id`.
    * Kinerja: policy baca berbasis himpunan (`private.prgg_kelompok_saya()`, `private.prgg_penilaian_saya()`) + indeks;
      view `v_prgg_rekap`, `v_prgg_nilai_komponen`, `v_prgg_pi` diganti RPC `prgg_rekap(mk)` dan `prgg_capaian(mk)`.
      Uji 10 tahun (PRGG I+II, 30 kelompok × 5 mahasiswa per tahun; `tests/prgg_data_besar.sql`): rekap 1,7 detik → ±27 ms.
    * `prgg_buat_periode(…, p_struktur default 'prgg12')` membuat PRGG I & II (rubrik sementara disamakan, peran tertutup).
    * CSV kelompok hanya `kelompok, nim, nama, email, judul` (kolom lain diabaikan); sekali unggah untuk PRGG I & II.
      Pembimbing/penguji lewat RPC `prgg_atur_penilai` (tab "Atur penilai", per MK, isi massal, salin PRGG I → II; nilai
      final dilewati). Tautan dokumen diisi di sistem (admin: dialog kelompok; pembimbing: "Ubah judul & tautan").
    * `prgg_hapus_kelompok(kelompok, konfirmasi)` — wajib 'HAPUS' bila sudah ada skor; `prgg_hapus_periode(periode, kode)` —
      wajib mengetik kode periode, periode tidak dikunci. Data mahasiswa tidak ikut terhapus; audit tercatat.
24. UI `sipintas/js/sipintas-prgg.js`: pilihan PRGG I | PRGG II di Penilaian Saya & Rekap; rekap tanpa nilai/huruf lama;
    matriks admin kolom per MK × peran.
Uji: `tests/uji_prgg_db.sh` (05_uji_prgg.sql 59 pemeriksaan + regresi KP & KK; `PRGG_DATA_BESAR=1` untuk data kinerja),
`tests/uji_ui_prgg.sh` (78 pemeriksaan), `tests/uji_ui_konfirmasi.py` (30).

## Dokumen Geodesi (22 Nov 2026)

Desain & keputusan: Project doc `claude/dokumen-geodesi-supabase.md`. Berkas tetap di Google Drive resmi Departemen;
database hanya menyimpan ID berkas Drive (atau URL https untuk tautan eksternal) + metadata.

25. `migrations/20261122000500_dokumen.sql` (setelah 20261122000400; aman dijalankan ulang):
    * Schema `dokumen`: `kategori` (Panduan, Jaminan Mutu, Peraturan, Tautan Eksternal; `untuk_mahasiswa`, `aktif`),
      `dokumen` (kode lama dipertahankan, mis. `PANDUAN-005`; tepat satu dari `drive_id`/`url`; `thumbnail_id`; `tag text[]`),
      `riwayat_versi`. Audit di `core.audit_log`.
    * RLS: pengguna aplikasi `dokumengeodesi` (dosen & mahasiswa; pengecualian lewat `core.akses`) membaca; mahasiswa hanya
      kategori `untuk_mahasiswa`; kategori nonaktif hanya tampak untuk admin. `anon` tidak punya akses.
    * Tulis hanya lewat RPC (admin `dokumengeodesi` / superadmin): `dokumen.simpan(id, data, versi_baru)` — kode otomatis
      `<PREFIX>-NNN`, ID Drive diekstrak dari tautan, versi baru memindahkan versi lama ke riwayat; `dokumen.hapus(id, kode)` —
      wajib mengetik kode dokumen; `dokumen.hapus_riwayat(id)`. `dokumen.saya()` untuk profil & hak.
    * Admin = superadmin + baris `core.akses` level `admin` untuk `dokumengeodesi`. Tiga THL di daftar ADMIN lama sengaja
      tidak dijadikan admin.
26. `migrations/20261122000600_impor_dokumen.sql` — 14 dokumen + 4 riwayat (4 baris tanpa ID di sheet = versi lama
    PANDUAN-005…008). Dibuat oleh `tools/bangun_impor_dokumen.py` dari `tools/data/dokumen_*.json`. Tidak menimpa dokumen
    yang sudah ada (ON CONFLICT DO NOTHING).
27. **Data API → Exposed schemas: tambahkan `dokumen`.**
28. `migrations/20261122000700_dokumen_pemantau.sql` — level `pemantau` (`private.level_dokumen()`): lihat semua kategori
    (termasuk nonaktif) + halaman Daftar (tabel, CSV), tanpa tambah/ubah/hapus. cecep.pratama@ = pemantau (dari admin).
    `dokumen.saya()` kini mengirim `pemantau`. UI: "Lihat sebagai dosen/mahasiswa" untuk superadmin/admin/pemantau (hanya
    tampilan, aturan sama dengan RLS); tabel Kelola berpaginasi 10/25/50/100 per halaman.
UI: `dokumengeodesi/index.html` + `js/dokumen.js` (rute `#/`, `#/k/<kategori>`, `#/d/<kode>`, `#/d/<kode>/edit|versi`,
`#/tambah`, `#/kelola`). Login lama dihapus; `home.html` hanya mengalihkan.
Uji: `psql … -f tests/08_uji_dokumen.sql` setelah `tests/db_dokumen.sh` (41 pemeriksaan RLS/RPC);
`tests/uji_ui_dokumen.sh` (80 pemeriksaan UI, Chrome headless). `tests/pgrest_mini.py` kini mengembalikan objek untuk RPC
yang `RETURNS <tabel>` (seperti PostgREST).

## AKURASI (22 Nov 2026)

Desain & keputusan: Project doc `claude/akurasi-supabase.md`. Mengganti spreadsheet *Database Akurasi* (6 sheet), *Status
Akreditasi*, *Transaksi AKURASI*, 3 GAS, dan login sendiri (*Autentifikasi AKURASI*).

29. `migrations/20261122000800_akurasi.sql` (setelah 20261122000700; aman dijalankan ulang):
    * Schema `akurasi`: `lamtek` (S1/S2/S3 dalam satu tabel; kolom O Bobot = nilai penuh hasil rumus + `bobot_rumus`,
      P → `var_kuantitatif text[]`, Q `rumus_indikator` (JS) & R `rumus_kriteria` apa adanya; CHECK: rumus kriteria hanya
      simbol/angka/operator), `iabee`, `relasi` (IABEExLAMTEK; ID divalidasi trigger per kolom), `tautan_bukti`
      (Link_Prioritas), `status_akreditasi`, `simulasi` (detail jsonb format lama). Audit di `core.audit_log`.
    * `core.aplikasi` akurasi: akses dasar → `{dosen}` (semua dosen). Admin awal: cecep.pratama@, hilmiyatiulinnuha01@,
      mohamad.bagas.s@ (dosen berstatus Admin di sheet lama; dilewati bila belum ada di `core.orang`). 3 THL lama tidak.
    * RLS: baca = pengguna AKURASI. Tulis hanya RPC: `simpan_simulasi` / `hapus_simulasi` (semua pengguna; hapus = pembuat
      atau admin), `simpan_relasi(p, p_versi)` (admin; menimpa seluruh matriks, tolak bila versi berubah),
      `atur_prioritas`, `simpan_tautan`, `simpan_status`, `hapus_status` (admin). `saya()`, `versi_relasi()`.
    * Teks master & rumus hanya lewat SQL Editor (superadmin): `rumus_indikator` dijalankan di browser setiap pengguna.
30. `migrations/20261122000900_impor_akurasi.sql` — 173 indikator LAMTEK (S1 39, S2 68, S3 66), 52 item IABEE, 7 grup relasi,
    4 status, 4 simulasi lama. Dibuat `tools/bangun_impor_akurasi.py` dari `tools/data/akurasi_*` (xlsx agar rumus kolom O
    ikut terbaca). Koreksi tercatat: rumus LAMTEK_S3_0055 kurang satu kurung tutup di spreadsheet (selalu galat di sistem lama).
31. **Data API → Exposed schemas: tambahkan `akurasi`.** Spreadsheet *Autentifikasi MyDTGD* tab Aplikasi baris `akurasi`:
    kolom dosen = `pengguna` (agar kartu AKURASI tampil untuk dosen di portal; lalu `bersihkanCache()`).
UI: `akurasi/index.html` + `js/hitung.js` + `js/akurasi.js`. Login lama dihapus; `home.html` hanya mengalihkan.
Uji: `tests/db_akurasi.sh` lalu `psql … -f tests/09_uji_akurasi.sql` (69 pemeriksaan RLS/RPC), `python3 tests/uji_impor_akurasi.py`
(3.524 pemeriksaan round-trip spreadsheet → DB), `node tests/uji_rumus_akurasi.js` (911: semua rumus, 4 simulasi lama dihitung
ulang = skor spreadsheet), `tests/uji_ui_akurasi.sh` (72 pemeriksaan UI, Chrome headless).

## SICAPAI (22 Nov 2026)

Desain & keputusan: Project doc `claude/sicapai-supabase.md`. Mengganti spreadsheet *Database TCK DTGD* (Master, 2025, 2026,
Definisi), 3 GAS (Get/Post Database TCK, GAS SICAPAI) dan login sendiri (`ADMIN_EMAILS`/`PIC_OPTIONS` di `js/config.js`).

32. `migrations/20261122001000_sicapai.sql` (setelah 20261122000900; aman dijalankan ulang):
    * Schema `sicapai`: `bidang` (3), `periode` ('master' = templat + satu baris per tahun, `terkunci`), `indikator`
      (kolom A–Q sheet; `capaian`/`persen`/`tercapai` = kolom generated dari TW1–TW4, `target`, `cara_hitung` jumlah|maks),
      `pic` (banyak PIC per indikator → `core.orang`). Audit di `core.audit_log`.
    * Admin: fadilasobasita@ (`core.akses` sicapai admin). Akses dasar tetap dosen + tendik; PIC (mis. THL) otomatis boleh membuka.
    * RLS: baca = pengguna SICAPAI/PIC. Tulis hanya RPC: `simpan_capaian` (PIC indikator tsb. & tahun belum dikunci, atau admin;
      `p_versi` mencegah dua PIC saling menimpa), `simpan_penugasan`, `simpan_indikator`, `hapus_indikator`, `tandai_tidak_mungkin`,
      `buat_periode` (salin dari Master/tahun lain), `kunci_periode` (admin), `hapus_periode` (superadmin). `saya()`, `daftar_pic()`,
      `calon_pic()` (admin).
33. `migrations/20261122001100_impor_sicapai.sql` — Master 37, 2025 37 (terkunci), 2026 42 indikator + PIC + definisi
    (dicocokkan per nama). Dibuat `tools/bangun_impor_sicapai.py` dari `tools/data/Database TCK DTGD.xlsx` (xlsx agar rumus
    kolom L =SUM/=MAX terbaca). Koreksi tercatat: 2026 8b1–8b3 bidang kosong → Pendidikan; 1b 2026 format Rp → jumlah.
34. **Data API → Exposed schemas: tambahkan `sicapai`.**
UI: `sicapai/index.html` + `js/hitung.js` + `js/sicapai.js`. Login lama dihapus; `home.html` hanya mengalihkan.
Uji: `tests/db_sicapai.sh` lalu `python3 tests/uji_impor_sicapai.py` (2.207 pemeriksaan round-trip sel sheet → DB, termasuk
L/M/N vs kolom hitung), `psql … -f tests/10_uji_sicapai.sql` (67 pemeriksaan RLS/RPC), `node tests/uji_hitung_sicapai.js`
(476), `tests/uji_ui_sicapai.sh` (79 pemeriksaan UI, Chrome headless).

## Lapor Geodesi (22 Nov 2026)

Desain & keputusan: Project doc `claude/laporgeodesi-supabase.md`. Mengganti *Laporan Pelanggaran DTGD*, *Kumpulan Aspirasi*,
*Transparansi Geodesi*, *Autentifikasi Lapor Geodesi*, sheet S1 *List MK DTGD*, 4 GAS (semuanya web app anonim tanpa token)
dan login sendiri Lapor Geodesi.

35. `migrations/20261122001500_laporgeodesi.sql` (setelah 20261122001400; aman dijalankan ulang):
    * Schema `laporgeodesi`: `pelanggaran` (sesi ujian UTS/UAS + semester + tahun akademik, tanpa pemutihan & self report),
      `aduan` (antrean verifikasi; pelapor tidak pernah dikembalikan ke admin, tidak diaudit), `aspirasi`, `transparansi`
      (+ `_dosen` ≤ 3 dosen, `_lampiran` gambar ≤ 60 KB), `mata_kuliah`, `jenis_ref`, `masa_transparansi`.
    * Admin: nuri_ana@ (`core.akses` laporgeodesi admin) + superadmin. Data pelanggaran: dosen + tendik + pejabat; mahasiswa
      miliknya. Aspirasi: dibaca admin + pejabat, ditanggapi admin. Transparansi semua & masa: superadmin.
36. `_impor_lokal/14_impor_laporgeodesi.sql` — 537 pelanggaran (11 sesi ujian Gasal 22/23 – Genap 25/26, 197 mahasiswa, semua
    cocok di core), 57 transparansi (11 menunggu, 10 gambar), 101 MK. Dibuat `tools/bangun_impor_lapor.py` dari
    `tools/data/lapor_*.json|tsv`. BERISI DATA PRIBADI: hapus setelah dijalankan.
37. **Data API → Exposed schemas: tambahkan `laporgeodesi`.**
UI: `laporgeodesi/index.html` + `css/lapor.css` + `js/lapor.js`. Login lama dihapus; `home.html` hanya mengalihkan.
Uji: `tests/db_lapor.sh` lalu `psql … -f tests/12_uji_laporgeodesi.sql` (84 pemeriksaan RLS/RPC/impor),
`tests/uji_ui_laporgeodesi.sh` (56 pemeriksaan UI, Chrome headless).

## SIGMA (23 Nov 2026)

Desain & keputusan: Project doc `claude/sigma-supabase.md`.

- `migrations/20261123000100_sigma.sql` — schema `sigma` (alumni, mitra, pengguna_lulusan, berhenti, newsletter, broadcast, kirim,
  milis, provinsi, pengaturan) + RPC + gerbang GAS bertoken (`gerbang.sigma_ambil/_lapor/_impor_draf`) + halaman publik
  berhenti berlangganan (`gerbang.sigma_berhenti`). Pengguna SIGMA lama (6 THL, Cecep, Hilmiyati, akun official) = level pengguna.
- `_impor_lokal/15_impor_sigma.sql` — dibuat `python supabase/tools/bangun_impor_sigma.py` dari CSV di `_impor_lokal/sigma/`
  (alumni, non_alumni, user, dosentendik, antrean, log_broadcast). Laporan: `_impor_lokal/laporan_impor_sigma.md`. Sekali jalan.
- GAS pengirim (akun official): `tools/gas/SIGMA_Pengirim.gs` (petunjuk pasang di kepala file).
- Data API → Exposed schemas: tambahkan `sigma` (dan `gerbang` bila belum).
- `migrations/20261125001200_sigma_cek_skrip.sql` lalu `20261126000100_sigma_buang_skrip.sql` — pemeriksaan kode berbahaya di newsletter
  (teks biasa tidak lagi salah ditolak) dan pembuangan `<script>` sisipan server saat simpan & impor draf lama.
- Uji: `tests/db_sigma.sh` + `tests/13_uji_sigma.sql` (94 pemeriksaan), `tests/uji_gas_sigma.sh` (alur GAS: kuota, BCC, personal),
  `tests/uji_ui_sigma.sh` (99 pemeriksaan UI). `pgrest_mini.py` kini mendukung `offset` (.range()).
- 28 Des 2026 (hanya `sigma/js/sigma.js` + `sigma/css/sigma.css`, tanpa migrasi): kategori **Kolega Luar Negeri** di Non-alumni.
  `sigma.mitra.kategori` tetap teks bebas; daftar bakunya `KATEGORI_MITRA` di `sigma.js`. Di Kirim Broadcast kategori ini menjadi kelompok
  penerima sendiri (`{"kelompok":"mitra","kategori":["Kolega Luar Negeri"]}`), sedangkan kelompok Non-alumni mengirim daftar kategori lain
  secara eksplisit (di server daftar kategori kosong berarti semua, termasuk kolega).

## Pesan Ruang (23 Nov 2026)

Desain & keputusan: Project doc `claude/pesanruang-supabase.md`. Pindah dari project Supabase pribadi (cpgnrpdyudoqktjuvfma,
tabel `public.pesanan_ruang`) ke schema `pesanruang` di mydtgd-core.

- `migrations/20261123000200_pesanruang.sql` (setelah 20261123000100; aman dijalankan ulang) — `ruang` (20 ruang lama, kapasitas,
  kelompok, cek_bentrok; "Lainnya" boleh bersamaan), `pengaturan` (jam 07–20, ≥ 5 jam → H-3, CC maks 3, kontak admin, GAS),
  `seri`, `pesanan` (+ constraint EXCLUDE anti-bentrok, extension btree_gist), `notifikasi` (antrean email) + RPC publik
  `referensi/agenda/rincian` (anon: tanpa email & CC), `saya/kontak/pesan/ubah/hapus` (dosen & tendik; ubah/hapus milik sendiri),
  admin `admin_data/simpan_ruang/simpan_pengaturan/kirim_ulang_notifikasi/batalkan_notifikasi`, superadmin `buat_token_gas`,
  gerbang `pesanruang_ambil/_lapor` (bertoken). Admin = dwi.sapto@ (`core.akses`).
- `_impor_lokal/16_impor_pesanruang.sql` — dibuat `python supabase/tools/bangun_impor_pesanruang.py tools/data/pesanan_ruang.csv`
  dari ekspor CSV tabel lama (Table Editor → Export → CSV). Seri dikelompokkan dari order_id, bentrok lama ditandai
  `bentrok_lama`, ruang tak dikenal → Lainnya. Laporan: `_impor_lokal/laporan_impor_pesanruang.md`. Aman dijalankan ulang.
- `migrations/20261123000300_pesanruang_admin.sql` — hanifahdwi@ tetap admin (bersama dwi.sapto@), kontak admin diperbarui,
  `agenda()` lebih cepat (±125 ms → < 10 ms per bulan dengan data asli).
- `_impor_lokal/16b_hapus_duplikat_pesanruang.sql` (opsional, setelah 16) — hapus bentrok lama yang duplikat persis (input ganda).
- `migrations/20261126000300_pesanruang_peserta.sql` (26 Nov) — **Peserta/undangan**: tabel `pesanruang.peserta` (tag seluruh dosen,
  seluruh tendik, dosen per lab, perorangan; kelompok = aturan, bukan daftar email), RPC `atur_peserta` (pemesan & admin; satu/seri;
  email undangan opsional, notifikasi jenis `undangan`), `agenda()`/`rincian()` + tanda `diundang`/peserta, `core.ringkasan_saya()`
  menghitung agenda yang dipesan / di-CC / di-tag (Pengingat portal). Uji: `tests/19_uji_pesanruang_peserta.sql` (setelah 14).
- GAS notifikasi (akun official): `tools/gas/PesanRuang_Notifikasi.gs` (petunjuk pasang di kepala file).
- Data API → Exposed schemas: tambahkan `pesanruang` (dan `gerbang` bila belum).
- Uji: `tests/db_pesanruang.sh` + `tests/14_uji_pesanruang.sql` (88 pemeriksaan; impor dari `tests/data_pesanruang/` contoh),
  `node tests/uji_gas_pesanruang.js` (14), `tests/uji_ui_pesanruang.sh` (57 pemeriksaan UI: anon/TV, dosen, admin, mahasiswa).


## Sistem Asisten (23 Nov 2026)

Desain & keputusan: Project doc `claude/sistemasisten-supabase.md`.

- `migrations/20261123000400_sistemasisten.sql` — schema `sistemasisten` (periode, mata_kuliah [sementara → siporto], kelas +
  kelas_dosen, pendaftaran, logbook, reviu, thl_*, media_pesanan) + RPC; admin nuri_ana@, pemantau THL cecep.pratama@.
  Lalu Data API → Exposed schemas: tambahkan `sistemasisten`.
- `_impor_lokal/17_impor_sistemasisten.sql` — dibuat oleh `tools/bangun_impor_sistemasisten.py` dari CSV di
  `_impor_lokal/sistemasisten/` (unduh tiap tab spreadsheet; nama file bebas). Laporan: `_impor_lokal/laporan_impor_sistemasisten.md`.
- `migrations/20261123001000_sistemasisten_siporto.sql` — **MK dari SIPORTO** (jalankan setelah siporto 0600–0800): formulir kelas
  memakai penawaran SIPORTO semester periode (`mk_siporto`), `simpan_kelas` menolak MK di luar penawaran, `kelas.mk_siporto`,
  RPC admin `sinkron_mk_siporto` (juga dijalankan otomatis di akhir migrasi & di akhir impor 17).
- Uji (tanpa data pribadi): `tests/db_sistemasisten.sh` lalu `tests/15_uji_sistemasisten.sql` (DB baru) dan
  `tests/15b_uji_sistemasisten_siporto.sql` (DB baru); UI: `tests/uji_ui_sistemasisten.sh`.
- `migrations/20261127000100_sistemasisten_eksekutif.sql` — **Dashboard Eksekutif** (Monitor Asisten → tab, superadmin + pejabat
  `core.eksekutif`): serapan kebutuhan, pendaftaran, pemeriksa kedisiplinan logbook (`private.sa_disiplin`), catatan tindak lanjut
  (`catatan_disiplin`), masa kuliah per periode + target pertemuan (14). Uji: `data_sistemasisten/eksekutif_uji.sql` lalu
  `tests/15c_uji_sistemasisten_eksekutif.sql` (DB baru).
- `migrations/20261128000100_sistemasisten_disiplin_akhir.sql` — aturan pemeriksa dilonggarkan (masukan Sekprodi S1): menumpuk di tengah
  semester hanya catatan; pelanggaran utama = log susulan di akhir semester (2 minggu kuliah terakhir & sesudahnya); minggu UTS {8,9}
  tidak dihitung; ukuran baru *tertib tiap pekan*. Pengaturan `minggu_uts`, `minggu_akhir` di Kelola.
- `migrations/20261231001000_sistemasisten_presensi_thl.sql` — **presensi datang/pulang THL berbasis lokasi** (permintaan Sekprodi S1). Jam =
  waktu server; lokasi (GPS browser) diperiksa di `private.sa_cek_lokasi` terhadap titik/radius `pengaturan.presensi_*`. Logbook THL terbentuk
  saat presensi pulang, jadi tidak bisa diketik manual atau diisi mundur; koreksi hanya pemantau THL (`koreksi_presensi`, wajib alasan).
  `thl_presensi` menyimpan jarak & akurasi, bukan koordinat. Asisten/tutor tidak berubah. Syarat: situs HTTPS dan server **tidak** mengirim
  `Permissions-Policy: geolocation=()`. Uji: `tests/15d_uji_sistemasisten_presensi.sql` (DB baru, 90 pemeriksaan), UI 139 pemeriksaan (GPS tiruan).
- `sistemasisten/js/asisten.js` disunting langsung (tidak lagi dirakit dari potongan). Setiap mengubah JS/CSS, naikkan `?v=` di `sistemasisten/index.html`.

## SIPORTO (23 Nov 2026)

Desain & keputusan: Project doc `claude/siporto-supabase.md`. Panduan sinkron MK untuk sistem lain: `supabase/SIPORTO_SINKRON_MK.md`
(juga Project doc `claude/siporto-sinkron-mk.md`).

- `migrations/20261123000600_siporto.sql` — schema `siporto`: kurikulum (S1-2021 a–k, S1-2026 a–j, S2-2021, S3-2021) + CPL/PI +
  padanan PI antar-kurikulum, katalog `mata_kuliah` (+ CPMK→PI, PI MK, BoK, padanan MK lama), `penawaran` per semester +
  `pengampu` (2 dosen per MK), `portofolio` kelas + `asesmen`, `nilai_item`, `capaian_kelas`, `nilai_mahasiswa`. Rumus dihitung di
  database (`private.sp_hitung`, sama dengan buatPorto.js lama). Admin = superadmin + cecep.pratama@ (`core.akses`).
  Lalu Data API → Exposed schemas: tambahkan `siporto`.
- `_impor_lokal/18_impor_siporto_1_katalog.sql` … `_5_cek.sql` — dibuat `python supabase/tools/bangun_impor_siporto.py` dari CSV di
  `_impor_lokal/siporto/` (Portofolio Prodi S1/S2/S3, Portofolio Mahasiswa S1/S2/S3, List MK, Dosen Pengampu, BoK).
  Jalankan berurutan 1 → 5 (tiap berkas < 1 MB, aman untuk SQL Editor). Laporan: `_impor_lokal/laporan_impor_siporto.md`.
- `migrations/20261123000700_siporto_revisi.sql` (setelah 0600) — semester yang dibuka untuk dosen diatur admin (default hanya
  semester aktif), K2026 S1 berlaku semua angkatan, rekap prodi & time series per semester, nilai di luar 0–100 ditandai +
  koreksi admin (`siporto.koreksi_nilai`).
- `migrations/20261123000800_siporto_semester.sql` (setelah 0700) — tabel `siporto.semester` (tambah/ubah/hapus oleh admin, tanggal
  mulai–selesai; penawaran wajib menunjuk semester, dibuat otomatis bila belum), daftar & detail Portofolio MK untuk dosen hanya
  MK yang diampu/dibuatnya.
- `migrations/20261230000100_siporto_cek_nim.sql` (setelah 0800) — RPC `siporto.cek_nim(penawaran, [{nim, nama}])`: NIM isian nilai
  yang belum dikenal tetapi mirip mahasiswa tercatat (NIU sama, kode + nomor fakultas sama, atau angkatan + nama sama). Hanya membaca;
  dipakai Buat Portofolio (`siporto/js/siporto.js`). Jalankan **sebelum** mengunggah `siporto.js` yang baru.
- `migrations/20261230000200_siporto_cek_nama.sql` (setelah 20261230000100) — RPC `siporto.cek_nama` (NIM dikenal tetapi namanya di file
  berbeda) + `simpan_porto` tidak lagi menimpa nama tercatat (parameter baru `p.ganti_nama`). `simpan_porto` ditambal pada satu baris dari
  versi yang terpasang, jadi perbaikan akses 19 Des tetap ada. Bila 20261123000600 atau 20261219000100 dijalankan ulang, jalankan lagi berkas ini.
- Kurikulum 2026 S1: impor dari UI (Kelola → Mata kuliah → Impor batch) memakai `siporto/assets/template/mk_kurikulum2026_S1.csv`.
- Uji (tanpa data pribadi): `tests/db_siporto.sh` lalu `tests/16_uji_siporto.sql` (155 pemeriksaan: akses, katalog, impor, rumus,
  dua pengampu, IUP, lensa kurikulum, time series, mahasiswa, ekspor, NIM mirip & nama berbeda); UI: `tests/uji_ui_siporto.sh` (156 pemeriksaan;
  bagian PDF & ZIP portofolio mahasiswa memakai `tests/data_siporto/mahasiswa_pdf_uji.sql` dan butuh poppler-utils).

### Lapor Geodesi × SIPORTO (23 Nov 2026)

38. `migrations/20261123001100_laporgeodesi_siporto.sql` (setelah SIPORTO 0600–0800; aman dijalankan ulang): MK transparansi
    nilai = MK yang **ditawarkan di SIPORTO** pada semester masa transparansi (`private.sp_mk_semester`; Gasal 2026/2027 →
    `2026-1`), mahasiswa hanya melihat MK jenjangnya; dosen tujuan otomatis = semua pengampu SIPORTO (pilih manual 1–3 bila MK
    belum punya pengampu). RPC baru `laporgeodesi.mk_semester(p_semester)`; kolom `transparansi.mk_siporto`; daftar MK lama
    `laporgeodesi.mata_kuliah` jadi arsip (nonaktif) dan `simpan_mata_kuliah` dihapus. Uji: `tests/db_lapor.sh` (kini termasuk
    SIPORTO + `data_lapor/siporto_uji.sql`) → `12_uji_laporgeodesi.sql` (95 pemeriksaan), `uji_ui_laporgeodesi.sh` (68).

## PRGG — kelola anggota tanpa CSV, tautan per mata kuliah (24 Nov 2026)

25. `migrations/20261124000100_prgg_anggota_tautan.sql` (jalankan setelah 20261122000300; aman dijalankan ulang):
    * Tabel `prgg_tautan` (kelompok × mata kuliah, 6 tautan). Tautan lama dipindah ke mata kuliah pertama periodenya;
      kolom `link_*` di `prgg_kelompok` dihapus. Judul tetap satu per kelompok (sama untuk PRGG I & II).
    * `prgg_simpan_kelompok(kelompok, data, mk)` — judul: admin/pembimbing kelompok; tautan: admin/pembimbing mata kuliah itu.
    * `prgg_kelola_anggota(kelompok, aksi, data)` — `tambah` (NIM; mahasiswa baru dibuat bila perlu, NIM mirip ditolak),
      `ubah` (status; nama/email hanya untuk mahasiswa buatan PRGG), `pindah` (ke nomor kelompok lain, dibuat bila belum ada),
      `keluarkan`. Anggota yang sudah bernilai tidak bisa dipindah/dikeluarkan (tandai "mundur").
    * `v_prgg_anggota` + kolom `data_prgg`, `ada_nilai`; `v_prgg_kartu` mengambil tautan mata kuliah kartu itu.
26. UI: dialog kelompok (admin) — judul, tautan PRGG I | PRGG II, catatan, anggota (tambah/ubah/pindah/keluarkan, langsung
    tersimpan); rincian rekap tanpa tulisan "null"; isi dialog panjang tidak lagi menyusutkan tabel (`.dlg-body > *`).
Uji: `tests/uji_prgg_db.sh` (05_uji_prgg.sql 90 pemeriksaan + regresi KP & KK; kini juga memuat 20261123000900 untuk uji KK),
`tests/uji_ui_prgg.sh` (98 pemeriksaan).

## Kerja Praktik — kelola anggota tanpa CSV (24 Nov 2026)

27. `migrations/20261124000200_kp_kelola_anggota.sql` (jalankan setelah 20261122000200; aman dijalankan ulang):
    * `kp_kelola_anggota(kelompok, aksi, data)` — `tambah` (NIM; mahasiswa baru dibuat bila perlu, NIM mirip ditolak; anggota
      kelompok lain tanpa nilai dipindah; respons Google Form yang belum tertaut ikut dicocokkan), `ubah` (status, keterangan;
      nama/email hanya untuk mahasiswa buatan KP), `pindah` (ke nomor kelompok lain, dibuat bila belum ada), `tukar` (dengan
      anggota kelompok lain), `keluarkan`. Anggota bernilai tidak bisa dipindah/ditukar/dikeluarkan (tandai "mundur"). Data
      pembimbing instansi milik mahasiswa ikut berpindah. Peringatan bila kelompok tujuan sudah final (perlu buka kunci).
    * `v_kp_anggota` + kolom `data_kp`, `ada_nilai`.
28. UI: dialog kelompok (admin) — Data KP (pembimbing, instansi, alamat, tanggal, judul usulan/realisasi, 3 tautan, catatan;
    tombol "Simpan data KP") + Anggota (tambah/ubah/pindah/tukar/keluarkan, langsung tersimpan); rincian rekap tanpa "null".
Uji: `tests/uji_kp_db.sh` (06_uji_kp.sql 99 pemeriksaan + regresi PRGG & KK), `tests/uji_ui_kp.sh` (94 pemeriksaan).
`uji_prgg_db.sh`/`uji_ui_prgg.sh` kini juga memuat migrasi ini (06_uji_kp.sql ikut dijalankan sebagai regresi).

## Kerja Praktik — impor CSV atribut opsional & format pendaftaran Google Form (25 Nov 2026)

29. `migrations/20261125001100_kp_impor_opsional.sql` (jalankan setelah 20261124000200; aman dijalankan ulang):
    * Kolom baru `kp_kelompok.kontak_instansi` (no. telp instansi / contact person) — ikut di `v_kp_kelompok`, `v_kp_kartu`
      (dibuat ulang), `kp_simpan_kelompok`, dialog kelompok admin, "Ubah data KP", dan formulir penilaian.
    * `kp_impor_kelompok` menerima atribut OPSIONAL per kelompok: `instansi, alamat_instansi, kontak_instansi, judul_usulan,
      pembimbing, tanggal_mulai, tanggal_selesai`. Kosong = data lama dipertahankan. Pembimbing: kode, email, atau nama bergelar
      (`private.kp_kandidat_dosen`, gelar dibuang). Yang tidak dapat dipakai (pembimbing tak dikenal/ganda, tanggal tak dikenali
      atau terbalik, terlalu panjang, pembimbing kelompok yang nilainya final) dilewati dengan catatan — tidak menggagalkan impor.
    * Baris tanpa nomor kelompok dengan `grup` (format pendaftaran Google Form, 1 baris = 1 kelompok) → nomor otomatis:
      anggota yang sudah berkelompok di periode itu tetap di kelompoknya (unggah ulang tidak menggandakan), selain itu nomor
      kosong berikutnya. Pratinjau mengembalikan daftar kelompok (`kelompok`) untuk ditampilkan.
30. UI upload: format dikenali otomatis — daftar kelompok (`kelompok, nim, nama, email` + kolom opsional) atau pendaftaran
    (`NAMA MHS 1, NIM 1, EMAIL, … NIM 4, INSTANSI TUJUAN, ALAMAT INSTANSI, NO TELP INSTANSI/CONTACT PERSON, JUDUL/TEMA KP,
    CALON DOSEN PEMBIMBING, TANGGAL MULAI, TANGGAL SELESAI`; kolom lain disebut "diabaikan"); tabel "Pratinjau kelompok";
    template `assets/template/kp_kelompok.csv` + kolom opsional; "Unduh daftar saat ini" ikut membawa atribut KP.
Uji: `tests/uji_kp_db.sh` (06_uji_kp.sql 105 pemeriksaan + regresi PRGG & KK), `tests/uji_ui_kp.sh` (101 pemeriksaan).

## SIPINTAS KP — Hub Pendaftaran KP untuk mahasiswa (jembatan, DRAF superadmin) (8 Des 2026)

31. `migrations/20261208001000_kp_hub_pendaftaran.sql` (jalankan setelah 20261125001100; aman dijalankan ulang; ASCII):
    * Aplikasi core `kpdaftar` → `sipintas/kp.html` dengan `akses_dasar = {}` selama draf: hanya superadmin + mahasiswa uji coba
      (beri akses "kpdaftar" per orang di Pengguna & Akses). Diresmikan: `update core.aplikasi set akses_dasar = '{mahasiswa}' where id = 'kpdaftar'`.
    * Tabel (hanya lewat RPC): `kp_daftar` (pengajuan: ketua, status draf/diajukan/revisi/disetujui/berangkat/selesai/ditolak, instansi,
      alamat, kontak, lat/lng, tanggal, judul, calon & pembimbing, tautan proposal/surat/laporan/poster, kunci anggota, periode, kelompok_id),
      `kp_daftar_anggota` (diundang/diterima/ditolak/minta_keluar; maks. 4 termasuk ketua), `kp_logbook` (per mahasiswa per minggu,
      diperiksa dosen + catatan). Audit di `core.audit_log`.
    * RPC mahasiswa: `kp_hub_saya`, `kp_hub_dosen`, `kp_daftar_buat/undang/batal_undang/respons/kunci/minta_keluar/putus_keluar/
      serah_ketua/simpan/ajukan/hapus/berangkat/selesai`, `kp_logbook_daftar/simpan/hapus`.
    * RPC verifikator (sementara superadmin — `private.kp_daftar_admin()`): `kp_daftar_admin_list`, `kp_daftar_beban`,
      `kp_daftar_putuskan(setujui|revisi|tolak)`. Setujui → `kp_kelompok` + `kp_anggota` dibuat di periode terbuka yang dipilih;
      lokasi/tanggal/data KP & anggota tersinkron sampai "Siap berangkat"; laporan & poster tersalin ke kelompok saat selesai.
    * Dosen pembimbing: `kp_logbook_kelompok`, `kp_logbook_periksa` (dari formulir penilaian SIPINTAS).
32. UI: `sipintas/kp.html` + `js/sipintas-kp-hub.js` + `css/sipintas-kp-hub.css` (berdiri sendiri, `sipintas.js` tidak disentuh);
    SIPINTAS → Admin KP → tab **Pendaftaran (draf)** (superadmin: periksa, arahkan pembimbing dengan beban dosen, revisi/tolak,
    peta sebaran, unduh CSV format Google Form); panel **Logbook mingguan** di formulir penilaian KP; kartu portal "Pendaftaran KP"
    (`js/script.js`, badge Uji coba). Peta memakai `circleMarker` (vendor Leaflet tanpa gambar penanda).
Uji: `tests/db_kp_hub.sh` + `tests/23_uji_kp_hub.sql` (71 pemeriksaan), `tests/uji_ui_kp_hub.sh` (49 pemeriksaan, tanpa error konsol);
regresi 06 KP, 22 hub SIRISMA, UI KP (101) lulus.

## SIPINTAS PRGG — Pendaftaran PRGG di Hub Mahasiswa (jembatan, DRAF superadmin) (8 Des 2026)

`migrations/20261208002000_prgg_hub_pendaftaran.sql` (jalankan setelah `20261208001000_kp_hub_pendaftaran.sql`; aman dijalankan ulang):
- Aplikasi core `prggdaftar` (akses_dasar `{}` = draf) + `kpdaftar.url` → `./sipintas/hub.html#/kp`.
- Tabel (hanya RPC, audit): `prgg_daftar_atur` (per periode: Tahap I / pemasangan tema / Tahap II dibuka, batas, anggota
  min–maks, maks. pilihan, catatan), `prgg_daftar` (+`_anggota`; sumber `mandiri`|`tema`), `prgg_tema` (dosen, kuota mahasiswa,
  1 tema = 1 kelompok), `prgg_bid` (perorangan, prioritas), `prgg_bimbingan` (log bimbingan per mata kuliah).
- Disetujui/ditetapkan → `prgg_kelompok` (nomor berikutnya, judul) + anggota + pembimbing PRGG I & II; anggota tersinkron;
  tautan dokumen mahasiswa langsung ke `prgg_tautan`.
- RPC mahasiswa `hub_mhs_saya`, `prgg_hub_saya/_dosen/_tema`, `prgg_daftar_buat/undang/batal_undang/respons/kunci/minta_keluar/
  putus_keluar/serah_ketua/simpan/ajukan/hapus/tautan`, `prgg_bid_simpan`, `prgg_bimbingan_daftar/simpan/hapus`;
  dosen `prgg_tema_saya/simpan/hapus`, `prgg_bimbingan_kelompok/periksa`; verifikator (superadmin) `prgg_daftar_atur_simpan`,
  `prgg_daftar_admin_data`, `prgg_daftar_beban`, `prgg_daftar_putuskan`, `prgg_tema_tetapkan`, `prgg_tema_batal`.
UI: Hub Mahasiswa `sipintas/hub.html` (+ `js/hub-mahasiswa.js` kerangka, `js/hub-prgg.js`, `css/hub-mahasiswa.css`; tab KP =
`js/sipintas-kp-hub.js` sebagai modul; `kp.html` mengalihkan), portal kartu "Hub Mahasiswa" (`mhshub`, tampil bila punya
`kpdaftar`/`prggdaftar`), SIPINTAS → PRGG → **Tema PRGG** (dosen), Admin PRGG → **Pendaftaran (draf)** (superadmin), log
bimbingan di formulir pembimbing. `sipintas/index.html` kini memuat `sipintas-kp-hub.css` & `hub-mahasiswa.css`.
Uji: `tests/db_prgg_hub.sh` + `tests/24_uji_prgg_hub.sql` (95 pemeriksaan), `tests/uji_ui_prgg_hub.sh` (54, tanpa error konsol);
regresi 23 KP hub, 05 PRGG, UI KP hub (51), UI PRGG (98), UI KP, konfirmasi.

## SIPINTAS KP — Email terima kasih penilaian dosen pembimbing + tanggal penilaian (17 Des 2026)

`migrations/20261217000100_kp_email_penilaian.sql` (jalankan setelah `20261208001000_kp_hub_pendaftaran.sql`; aman dijalankan ulang):
- `sipintas.kp_email_pengaturan` (sakelar **aktif**, bawaan mati; CC & balas-ke bawaan `sigitm@ugm.ac.id`; nama pengirim; URL),
  `sipintas.kp_email_antrean` (isi tersalin: kelompok, mahasiswa + nilai dosen, instansi + alamat, pelaksanaan, judul realisasi,
  tanggal penilaian), `private.kp_email_gerbang` (hash token GAS, detak, kuota, galat). Hanya RPC; pengaturan diaudit.
- Trigger `trg_kp_email` (kp_penilaian: dikunci false → true, komponen `pembimbing`, dikirim pembimbingnya sendiri) →
  `private.kp_email_antrekan`; kirim ulang setelah buka kunci = jenis `pembaruan`; gagal menyusun antrean hanya WARNING.
- RPC admin KP `kp_email_admin/atur/kirim_ulang/batal/buat_token`; formulir `kp_email_status_penilaian`;
  gerbang (anon + token) `kp_email_ambil`, `kp_email_lapor`.
- `kp_rekap.tanggal_penilaian` = tanggal penilaian **dosen pembimbing** (dulu tanggal terakhir dosen/instansi) → CSV Rekap.
GAS: `tools/gas/KP_Email_Penilaian.gs` (akun official; Script Properties SUPABASE_URL, SUPABASE_KEY, KP_EMAIL_TOKEN;
`cekKoneksi()`, `pasangPemicu()` tiap 5 menit; tanpa deployment web app).
UI (`sipintas/js/sipintas-kp.js`): Admin KP → tab **Email penilaian** (sakelar, CC, balas-ke, status GAS + token + langkah,
riwayat: isi, kirim ulang, batalkan); pesan di formulir setelah kirim nilai dosen; rincian Rekap menampilkan **Tanggal penilaian**.
Uji: `tests/db_kp_email.sh` (06 KP + `27_uji_kp_email.sql`, 42 pemeriksaan), `node tests/uji_gas_kp_email.js` (16),
`tests/uji_ui_kp_email.sh` (26, tanpa error konsol); regresi UI KP (102), 23 KP hub, 24 PRGG hub lulus.

## SIPINTAS — baris tab tanpa scroll bar: menu "Lainnya" (17 Des 2026)

`sipintas/js/sipintas.js` (`rapikanTab`, `amatiTab`) + `sipintas/css/sipintas.css` (bagian "Tab rapi"): setiap `.tabs` di SIPINTAS
(Admin KP/KK/PRGG, Rekap, dll.) tidak lagi memakai scroll bar horizontal. Tab yang tidak muat dipindah ke tombol
**"Lainnya (n) ▾"** di ujung kanan (menu tarik-turun; Escape/klik di luar menutup; panah atas/bawah). Tab aktif selalu tetap terlihat.
Tab asli hanya disembunyikan, sehingga handler modul tidak berubah; dihitung ulang saat ukuran layar atau tab aktif berubah.
Uji: `tests/uji_ui_tab_lainnya.py` (34 pemeriksaan: 1600/1280/900/390 px, admin KK/PRGG, tanpa error konsol; jalankan setelah
`tests/db_kp_hub.sh`). `uji_ui_kp_hub.py` kini membuka tab lewat menu bila tersembunyi (`buka_tab`).

## SIPINTAS PRGG — Rekap Nilai untuk dosen biasa (26 Des 2026)

`migrations/20261226000100_prgg_rekap_dosen.sql` (aman dijalankan ulang): RPC `sipintas.prgg_rekap_saya(p_periode_id default null)`
= baris mahasiswa × mata kuliah pada kelompok yang penilainya termasuk pengguna **untuk mata kuliah itu** (seperti
`rekap_saya` Skripsi). Nilai per peran (rerata berbobot, tanpa skor per butir/CPMK): milik sendiri selalu tampil (draf ditandai),
milik penilai lain hanya bila **final**; nilai akhir & huruf hanya bila ketiga peran final. Tanggal responsi = tanggal
penilaian penguji paling awal. ±60 ms untuk 10 tahun data (`prgg_data_besar.sql`).
UI: `sipintas.js` (`REKAP_DOSEN` + `prgg` → menu & kartu "Rekap Nilai" untuk dosen), `sipintas-prgg.js` (`viewRekapSaya`: periode
termasuk "Semua periode", cari nama/NIM/judul/tanggal, filter mata kuliah, kelompok, nilai lengkap/belum, sebagai pembimbing/penguji,
urut tanggal responsi terbaru/terlama, nama A–Z, nilai tertinggi, kelompok; Unduh CSV; rincian kelompok = tim penilai + nilai semua
anggota), `sipintas.css` (`td.prgg-saya`, `tr.prgg-pilih`). Admin/pemantau tetap rekap lama (semua kelompok).
Uji: `tests/31_uji_prgg_rekap_dosen.sql` (22 pemeriksaan, dalam transaksi), `tests/uji_ui_prgg_rekap_dosen.py` (41, tanpa error
konsol; setelah `db_semua.sh`); regresi 05 PRGG, 24 PRGG hub, UI PRGG (98; pemilih tab kini `.tabs > button` karena menu
"Lainnya"), UI PRGG hub (54).

## SIPINTAS KK — Peta Lokasi untuk seluruh dosen (27 Des 2026)

`migrations/20261227000100_kk_peta_dosen.sql` (jalankan setelah `20261223001000_kk_nama_bobot_komponen.sql`; aman dijalankan ulang):
- RPC `sipintas.kk_peta(p_periode_id)` = semua lokasi pada set periode itu (id, kode, luas m², GeoJSON) + **nomor** kelompok yang
  menempatinya + daftar kelompok tanpa lokasi. Tanpa nama mahasiswa, penilai, status, atau nilai; RLS `kk_kelompok` tidak dilonggarkan.
  Penjaga `private.kk_boleh_peta()`: dosen aktif, admin/pemantau KK, superadmin (penguji tamu, mahasiswa, tendik lain ditolak).
- `kelompok.progres` diisi oleh migrasi Monitoring Progress (28 Des, bagian di bawah).
- **Perbaikan** `kk_pakai_lokasi_set` (juga dipakai saat mengunggah set baru): dulu ganti set melepas lokasi SEMUA kelompok
  (`dicocokkan` selalu 0). Kini kelompok pindah ke poligon berkode sama; hanya yang kodenya tidak ada di set baru yang dilepas.
UI: KK → **Peta Lokasi** (`#/kk/peta`, di samping Penilaian Saya; `sipintas-kk.js` `viewPeta`, menu di `sipintas.js`): peta + daftar
(ID, Lokasi, Luas, Kelompok, Progres), hanya-baca. Bawaan = periode berjalan; pilihan periode tampil bila lebih dari satu punya peta.
Uji: `tests/04c_uji_kk_peta.sql` (40 pemeriksaan, dalam transaksi; ikut `tests/uji_kk_db.sh` = 142), `tests/uji_ui_kk.py` (103, tanpa
error konsol; setelah `db_semua.sh`); regresi UI PRGG (98), PRGG rekap dosen (41), KP (102).

## SIPINTAS KK — Monitoring Progress & presensi (28 Des 2026)

Menggantikan spreadsheet *Progres Harian KK*. `migrations/20261228000100_kk_monitoring.sql` (jalankan setelah
`20261227000100_kk_peta_dosen.sql`; aman dijalankan ulang):
- Tabel: `kk_jadwal` (tanggal shift 1–3), `kk_presensi` (per mahasiswa per tanggal: H/T/S/I/A), `kk_kerangka` (Shift 1), `kk_detil`
  (Shift 2), `kk_plot` dan `kk_uji_peta` (Shift 3). Progres dicatat per tanggal dengan angka **kumulatif**; catatan terbaru = keadaan sekarang.
- Kolom terhitung di database: sudut |fs| < toleransi; linier fl > 10.000; KKV `dh_ok` = |`dh_selisih`| ≤ 12 mm √D dengan `dh_selisih` = Δh pergi + Δh pulang (mm, D dalam km);
  % plotting = titik terplot / titik detil terbaru; persen KKH dan KKV (butir berikut).
- **KKV memakai selisih pergi + pulang** (koreksi 31 Des 2026, `migrations/20261231000100_kk_selisih_beda_tinggi.sql`; jalankan setelah `20261230000500_kk_persen_hitungan.sql`, aman dijalankan
  ulang; bila `20261230000500` dijalankan ulang, jalankan lagi file ini). Diukur bolak-balik, jumlahnya seharusnya 0, dan sisanya tidak boleh **lebih dari** 12 mm √D (tepat di batas masih memenuhi).
  Sebelumnya yang dibandingkan reratanya, (pergi − pulang)/2; kolom `dh_rerata` dihapus. Catatan lama ikut dihitung ulang. Tabel hasil migrasinya menandai isian yang tandanya sama atau tampaknya diketik dalam meter;
  formulir juga mengingatkan keduanya (tanda sama hanya bila tidak memenuhi, karena kesalahan penutup jalur tertutup bisa bertanda sama).
- **Persen KKH dan KKV memuat hitungannya** (30 Des 2026, `migrations/20261230000500_kk_persen_hitungan.sql`; jalankan setelah `20261228003000_kk_polut_satu_penilai.sql`,
  aman dijalankan ulang; tidak bergantung pada migrasi SIPORTO, beban mengajar, dan statistik skripsi bertanggal sama). `private.kk_persen_kerangka` = 50% titik terukur
  (rerata % titik poligon dan % titik cabang; tanpa cabang = % poligon saja) + 50% dibagi rata ke hitungan yang **memenuhi** toleransi: KKH sudut 25% dan linier 25%, KKV Δh 50%.
  Yang belum diisi, belum lengkap (mis. fs tanpa toleransi), atau tidak memenuhi bernilai 0, jadi 100% hanya bila semua titik terukur dan semua hitungannya memenuhi. Shift 1 = rerata KKH dan KKV.
  Catatan lama ikut dihitung ulang; isian dan auditnya tidak berubah. Mengubah bobot = mengubah fungsi itu lalu membuat ulang kedua kolomnya (drop + add seperti di migrasi).
- Pratinjau di formulir memakai rumus yang sama (`persenUkur`, `persenKerangka`, `dhSelisih`): ubah keduanya bersamaan.
- **Siapa boleh mengisi** (dijaga server, `private.kk_cek_isi`): dosen pembimbing (= penilai) kelompok itu di shift yang bertugas pada
  tanggal catatan. Pekerjaan shift sebelumnya boleh dilanjutkan (detil di hari Shift 3 → dosen Shift 3), pekerjaan shift sesudahnya tidak.
  Presensi: dosen mana pun yang bertugas di shift tanggal itu, untuk semua kelompok. Admin KK/superadmin: semua kelompok dan tanggal dalam jadwal.
  Melihat: `private.kk_boleh_peta()` (sama dengan Peta Lokasi), termasuk nama, NIM, dan presensi mahasiswa. Periode dikunci: tidak ada yang bisa mengubah.
- Tabel progres & presensi tanpa policy RLS (sengaja): dibaca dan ditulis hanya lewat RPC `kk_monitoring`, `kk_monitoring_kelompok`, `kk_presensi`,
  `kk_simpan_progres`, `kk_hapus_progres`, `kk_simpan_uji_peta`, `kk_simpan_presensi`, `kk_atur_jadwal`. Semua perubahan tercatat di audit.
- `kk_atur_jadwal`: bila ada catatan di luar jadwal baru, tidak menyimpan dan melaporkan jumlahnya; `p_hapus = true` menghapusnya lalu menyimpan.
- **Hari pergantian** (`migrations/20261228001000_kk_pergantian_shift.sql`, jalankan setelah migrasi di atas): shift boleh beririsan, lazimnya hari terakhir
  suatu shift = hari pertama shift berikutnya (27–31, 31–4, 4–8), asal mulai dan selesainya berurutan. Satu tanggal bisa milik dua shift
  (`private.kk_shift_bertugas` → `{1,2}`): dosen kedua shift dapat mengisi, masing-masing sampai pekerjaan shift-nya; presensinya tetap satu per tanggal.
  Di UI tanggal itu tampil sekali ("Shift 1 & 2"; `daftarTanggal`, `perShift`). Aturan urutan ada di server dan di dialog (`masalahJadwal`): ubah keduanya bersamaan.
- `kk_peta` kini berisi `progres {s1, s2, s3, uji}`; `kk_hapus_kelompok` menolak kelompok yang sudah punya catatan progres.
UI: `sipintas/js/sipintas-kk-monitoring.js` (baru; dimuat sebelum `sipintas-kk.js`): `#/kk/monitoring`, `#/kk/monitoring/presensi`,
`#/kk/monitoring/<kelompok_id>`; tombol **Atur jadwal shift** di Admin → Kelompok & progres dan di halaman Monitoring. Di ponsel (≤ 760 px)
submenu semua modul SIPINTAS kini turun baris, tidak digeser ke samping.
Uji: `tests/04d_uji_kk_monitoring.sql` (159 pemeriksaan, termasuk hari pergantian, persen KKH/KKV, selisih beda tinggi, dan pencocokan 28 kelompok KK 2025 tanpa data pribadi; ikut `tests/uji_kk_db.sh` = 433),
`tests/uji_ui_kk_monitoring.py` (137) dan `tests/uji_ui_kk.py` (104), masing-masing setelah `db_semua.sh`; regresi UI PRGG (98), PRGG rekap dosen (41), KP (102).

## SIPINTAS KK — Tim polut di Shift 1 (28 Des 2026)

Penugasan penilainya dan aturan "siapa dinilai di baris mana" diperbarui di bagian berikutnya (satu penilai untuk seluruh tim polut).

Tim polut (tim poligon utama) = satu utusan tiap kelompok yang di Shift 1 mengukur kerangka kontrol utama (GNSS jaring statik, waterpas) terpisah dari
kelompoknya, sehingga Shift 1-nya dinilai dosen lain. `migrations/20261228002000_kk_tim_polut.sql` (jalankan setelah `20261228001000_kk_pergantian_shift.sql`;
aman dijalankan ulang; kelompok tanpa polut, termasuk seluruh periode 2025/2026, dinilai persis seperti sebelumnya):
- `kk_anggota.polut` = penanda, paling banyak satu anggota **aktif** per kelompok (indeks unik `kk_anggota_polut`). `kk_penilaian.polut` = baris penilaian Shift 1
  khusus tim polut; kunci unik kini `(kelompok_id, komponen_id, polut)`. Butir dan bobotnya sama dengan Shift 1.
- `kk_impor_kelompok`: kelompok yang belum punya polut dan belum dinilai Shift 1 → **orang pertama kelompok itu di file** (dikembalikan di `polut`, tampil di pratinjau).
  Polut yang sudah ada tidak diubah oleh unggah ulang.
- `kk_kelola_anggota` aksi `polut` (`{mahasiswa_id, polut, hapus_nilai}` → `private.kk_ganti_polut`): ditolak bila nilai Shift 1 kelompok itu sudah final; bila ada draf yang
  tidak berlaku lagi, dikembalikan `perlu_konfirmasi` dan baru dihapus dengan `hapus_nilai = true`. Tukar anggota → penanda mengikuti posisi; pindah/keluar/mundur → ada peringatan.
- `kk_kirim_polut(p_data, p_final, p_tanggal)` menyimpan nilai beberapa orang sekaligus (semua atau tidak sama sekali).
- `v_kk_kartu` memberi penilai tim polut **satu kartu** untuk semua orangnya (pengingat portal ikut menghitungnya satu); `kk_rekap` dan `v_kk_rekap` + kolom `polut`.
- Monitoring Progress tidak mencatat pekerjaan tim polut (belum ada formulirnya) dan kode dosen Shift 1 tetap dosen kelompok. Penilai tim polut dapat mengisi **presensi** selama Shift 1, bukan progres.
- `eks_data` (Dashboard Eksekutif): beban KK dihitung per mahasiswa yang benar-benar dinilai dosen itu.
UI: `#/kk/polut/<periode_id>?kel=<no>` (`viewPolut`, lima orang per halaman), kolom **Polut** di dialog kelompok,
penanda "Tim polut" di kartu/formulir Shift 1–3, Rekap (saringan "Tim polut saja", kolom CSV terakhir), dan presensi. Formulir nilai kini satu perender (`formulirNilai`) untuk kelompok dan tim polut.
Di ponsel tab Penilaian Saya memakai nama pendek (Shift 1, Shift 2, …) sehingga halaman tidak lagi melebar.
Data awal KK 2026/2027 (25 nama) ditetapkan sekali lewat `_impor_lokal/25_tim_polut_kk_2026.sql` (data pribadi, tidak di-commit).
Formulir Shift 1 lama yang masih terbuka di peramban dosen: skor untuk tim polut ditolak server dengan pesan "Muat ulang halaman", tidak ada yang tersimpan sebagian.
`tests/uji_ui_skripsi_v3.py` (16) kini menunggu halaman berpindah dan keluar dengan kode 1 bila ada yang gagal (sebelumnya selalu 0).

## SIPINTAS KK — Satu penilai untuk seluruh tim polut, opsional di Studio (28 Des 2026)

`migrations/20261228003000_kk_polut_satu_penilai.sql` (jalankan setelah `20261228002000_kk_tim_polut.sql`; aman dijalankan ulang; nilai yang sudah ada tidak berubah):
- `kk_komponen.penilai_polut_id` = dosen yang menilai **seluruh** tim polut di komponen itu; hanya `shift1` (harus ditentukan) dan `studio` (opsional). Baris `kk_penilaian` ber-`polut` tetap satu
  per kelompok, supaya nilai dapat dikirim dan dibuka kuncinya per orang, tetapi penilainya mengikuti kolom ini: disamakan oleh trigger `trg_kk_komponen_polut` dan `trg_kk_anggota_samakan`
  (`private.kk_samakan_polut`), juga saat orangnya diganti atau kelompok baru diunggah. Menulis penilai lain langsung ke barisnya ditolak.
- **Siapa dinilai di baris mana** (dipakai semua view/RPC; kode baru yang menggabungkan anggota dengan penilaian harus memakai aturan ini):
  `(anggota.polut or not penilaian.polut) and (komponen.kode <> 'shift1' or anggota.polut = penilaian.polut)`.
  Shift 1: polut hanya di baris tim polut. Studio: semua anggota di baris kelompok, dan polut juga di baris tim polut. Komponen lain: semua anggota di baris kelompok.
- **Nilai Studio polut** bila penilai tim polutnya ditentukan = rata-rata nilai dosen kelompok dan nilai penilai tim polut (`kk_rekap`, `v_kk_nilai_komponen`, `v_kk_rekap`). `terisi` dan `jumlah_butir`
  dijumlahkan dan `final` hanya bila keduanya final, jadi nilai akhirnya belum lengkap sebelum keduanya mengirim, juga bila dosen Studio kelompoknya belum ditugaskan.
  `kk_rekap` menambahkan `bagian` (nilai tiap penilai). Tanpa penilai tim polut di Studio, hitungannya persis seperti sebelumnya.
- `kk_atur_penilai`: butir `{"tim_polut": true, "komponen_id": …, "penilai_id": …}` untuk seluruh tim polut (menggantikan `polut: true` per kelompok, yang kini ditolak dengan pesan "Muat ulang halaman").
  Ditolak selama ada nilai tim polut yang sudah final. Mengganti dosennya mempertahankan draf; mengosongkan penilai Studio yang sudah punya draf mengembalikan `konfirmasi` dan baru menghapusnya dengan `hapus_nilai: true`.
- Mengganti **orang** tim polut (`private.kk_ganti_polut`) kini juga memeriksa nilai Studio dari penilai tim polut. Impor nilai Studio oleh admin selalu masuk ke penilaian kelompok.
UI: satu baris **Tim Polut** di atas Kel 1 di Kelompok & progres (kemajuan; diklik untuk penugasan dan formulirnya) dan di Atur penilai (Shift 1 dan Studio, strip di komponen lain); tidak ada kolom tambahan.
Formulirnya `#/kk/polut/<periode_id>?komp=shift1|studio&kel=<no>`. Kartu dan formulir Studio kelompok menandai polut dan menyebut penilai keduanya bila ditentukan; Rekap menampilkan rata-ratanya, dan rinciannya kedua nilai asalnya.
Uji: `tests/04e_uji_kk_polut.sql` (130 pemeriksaan; ikut `tests/uji_kk_db.sh` = 415, yang membangun DB dengan `db_semua.sh`), `tests/uji_ui_kk_polut.py` (100);
`tests/uji_ui_kk.py` (104) dan `tests/uji_ui_kk_monitoring.py` (128) tetap lulus, juga dengan berkas tampilan lama di atas database baru (selang antara migrasi dan unggah berkas).

## SIPINTAS — Pembagian Beban Mengajar (30 Des 2026)

Tab ketiga Dashboard Eksekutif, **khusus superadmin**, pengganti `Pembagian Beban Mengajar.xlsx`. `migrations/20261230000300_beban_mengajar.sql`
(jalankan setelah `20261230000200_siporto_cek_nama.sql`; aman dijalankan ulang; tidak mengubah Exposed schemas):
- `sipintas.bm_semester` (kode seperti SIPORTO `2026-2`, `sks_normal` 4, `dikunci`, catatan), `bm_kelas` (satu **kolom** matriks = satu kelas MK per semester dan lembar:
  program S1/IUP/S2/MBR/S3 + semester kurikulum, `jumlah_kelas`, `sks_khusus`/`sifat_khusus`, dosen `luar` + asalnya), `bm_isi` (satu **sel**: `isian` seperti diketik `1`, `0.5`, `4/14`; `nilai` dihitung).
  Mata kuliah merujuk `siporto.mata_kuliah`; nama, kode, SKS, sifat tidak disalin. `sks_khusus` hanya terisi bila berbeda dengan SIPORTO dan ditandai `*` di layar.
- Rumus: jumlah pengampu = jumlah isian kolom, termasuk dosen luar; beban = jumlah kelas × isian × SKS ÷ jumlah pengampu. Dihitung di browser dari data mentah, tidak disimpan.
- RPC `sipintas.bm_*` (`bm_data`, `bm_katalog`, `bm_simpan_isi`, `bm_buat_semester`, `bm_atur_semester`, `bm_hapus_semester`, `bm_tambah_kelas`, `bm_ubah_kelas`, `bm_hapus_kelas`, `bm_urutkan`).
  Semuanya lewat satu pintu `private.bm_cek()` = superadmin. **Membuka akses untuk Kaprodi/Sekprodi**: ubah fungsi itu dan syarat `modul()`/`KHUSUS` di `sipintas-eksekutif.js`.
  Galat: 42501 akses, 55000 semester dikunci, 22023 isian salah, 23505 ganda, P0002 tidak ada. Setiap perubahan tercatat di `core.audit_log`.
- Objek lama yang ikut berubah: `siporto.hapus_mk` (MK yang dipakai matriks dinonaktifkan, tidak dihapus) dan view `sipintas.v_dosen` (purna tugas tanpa email tidak muncul di pilihan
  pembimbing/penguji). Bila `20261123000600` atau `20261119000600` dijalankan ulang, jalankan lagi migrasi ini.

UI: `sipintas/js/sipintas-beban-mengajar.js` (Matriks, Rekap per dosen, Setahun), `sipintas/js/beban-mengajar-xlsx.js` (Unduh Excel dengan rumus hidup; dimuat saat diklik), `sipintas/css/sipintas-beban-mengajar.css`.
`grafikTumpukH` di `sipintas-eksekutif.js` mendapat opsi `fmt`, `satuan`, `garis`, `tik`; bawaannya tetap, grafik lama tidak berubah.
Baris matriks: dosen Aktif selalu tampil; Tugas Belajar dan Pensiun (purna tugas) hanya bila punya isian, dan semuanya muncul saat mengubah.

Impor dari Excel: `python3 supabase/tools/bangun_impor_beban_mengajar.py "<berkas.xlsx>" 2026-2` → `_impor_lokal/27_impor_beban_mengajar_2026-2.sql` + laporan (data dosen, tidak di-commit).
Padanan nama MK Excel ke SIPORTO dan nama dosen ke kode ada di awal skrip; dosen/MK yang tidak dikenal menghentikan skrip. SQL-nya menolak bila semester sudah berisi atau ada MK yang belum ada di SIPORTO
(tidak ada yang tersimpan), menambah purna tugas ke Pengguna & Akses berstatus Pensiun tanpa login, dan diakhiri tabel pembanding: semua dosen harus "cocok".

Uji: `tests/db_beban_mengajar.sh` (data rekaan + `tests/32_uji_beban_mengajar.sql`, 149 pemeriksaan), `tests/uji_ui_beban_mengajar.sh` (59, setelah `db_semua.sh`; angka di layar dan Excel
dibandingkan dengan hitungan pecahan eksak dari database). Regresi: `16_uji_siporto.sql` 155, `uji_ui_eksekutif.py` sama hasilnya dengan kode sebelumnya.

## SIPINTAS — Statistik Skripsi (30 Des 2026)

Tab keempat Dashboard Eksekutif, **khusus superadmin**, pengganti tabel rekap `Statistik Ujian Skripsi Per Tahun.xlsx` (lembar Tahun 2026, baris 99–160).
`migrations/20261230000400_statistik_skripsi.sql` (jalankan setelah `20261230000300_beban_mengajar.sql`; aman dijalankan ulang; tidak mengubah Exposed schemas dan tidak mengubah tabel lama):
- Satu baris = satu mahasiswa. **SIPINTAS sumber utama**: skripsi (bukan batal) yang seminar akhirnya bertanggal dan tidak dibatalkan, percobaan terakhir. Nama, angkatan, dosen, tanggal, judul dibaca langsung, tidak disalin.
  Pembimbing = Ketua Sidang ujian akhir (cadangan: pembimbing 1).
- `sipintas.ss_arsip` = daftar dari Excel untuk tahun sebelum SIPINTAS. Begitu mahasiswanya punya seminar akhir di SIPINTAS, baris arsipnya tidak dihitung lagi (hanya dikirim sebagai pembanding).
  Tautan: `tugas_akhir_id`, cadangan nama sama + angkatan selisih ≤ 1. `pembimbing_kode` dst. dipakai bila orangnya belum ada; menambahkan dosen dengan kode itu di Pengguna & Akses langsung menampilkan namanya.
- Yang tidak ada di SIPINTAS: `ss_kbk` (Lab/KBK per skripsi; bila kosong: dari arsip, lalu perkiraan menurut lab pembimbing yang ditandai), `ss_angkatan` (jumlah mahasiswa per angkatan, penyebut persen), `ss_rekap` (2021, hanya jumlah).
- RPC `sipintas.ss_data()` (tanpa nilai), `ss_atur_kbk(id, kbk)`, `ss_atur_angkatan([{a, n, c}])`. Satu pintu `private.ss_cek()` = superadmin. **Membuka akses untuk pejabat**: ubah fungsi itu dan syarat `modul()`/`KHUSUS` di `sipintas-eksekutif.js`.
  Galat: 42501 akses, 22023 isian salah, P0002 tidak ada. Setiap perubahan tercatat di `core.audit_log`.

UI: `sipintas/js/sipintas-statistik-skripsi.js` (Ringkasan, Per dosen, Daftar ujian), `sipintas/css/sipintas-statistik-skripsi.css`. Semua angka dihitung di browser dari baris `ss_data`. Ujian yang tanggalnya belum lewat
ditampilkan sebagai terjadwal dan tidak dihitung; tahun berjalan dibandingkan dengan tanggal yang sama tahun lalu. `sipintas-eksekutif.js`: tab khusus superadmin kini terdaftar di `KHUSUS`; `kartuGrafik` mendapat opsi `tabelAwal`,
`grafikKolom` memberi angka pada seri `utama: true`; bawaannya tetap, grafik lama tidak berubah.

Impor dari Excel: `python3 supabase/tools/bangun_impor_statistik_skripsi.py "<berkas.xlsx>"` → `_impor_lokal/28_impor_statistik_skripsi.sql` + laporan (data mahasiswa, tidak di-commit). Pembetulan tanggal (`KOREKSI`) dan padanan kode dosen
(`ALIAS`, `NAMA_DOSEN`) ada di awal skrip. SQL-nya aman diulang (baris yang sudah ada tidak ditimpa) dan diakhiri tabel pembanding: semua tahun harus "cocok".

Uji: `tests/db_statistik_skripsi.sh` (data rekaan + `tests/33_uji_statistik_skripsi.sql`, 75 pemeriksaan), `tests/uji_ui_statistik_skripsi.sh` (48, setelah `db_semua.sh`; setiap angka di layar dibandingkan dengan hitungan ulang dari tabel mentah,
dengan arsip asli maupun data rekaan).

## Pesan Ruang — Simulasi Jadwal kuliah & ujian (1 Jan 2027)

Halaman `pesanruang/jadwal.html`, pengganti simulasi jadwal di Excel ("Matrik Ruang … S1.S2.S3.xlsx"). Tombol **Simulasi Jadwal** di header Pesan Ruang hanya terlihat oleh pengelola jadwal.
Desain & keputusan: Project doc `claude/pesanruang-jadwal.md`. `migrations/20270101000100_pesanruang_jadwal.sql` (jalankan setelah `20261206000200_pesanruang_multi_ruang.sql` dan `20261123000800_siporto_semester.sql`,
sebaiknya juga setelah `20261230000300_beban_mengajar.sql`; aman dijalankan ulang; tidak mengubah Exposed schemas karena tetap di schema `pesanruang`):
- **Akses**: aplikasi core baru `jadwal` (akses dasar kosong). Superadmin otomatis; `sigitm@` dan `geodesi@` diberi level admin. Admin Pesan Ruang tidak ikut. Menambah orang: Pengguna & Akses → Simulasi Jadwal.
  Level `pengguna`/`pemantau` = hanya melihat. Query terakhir berkas itu menampilkan siapa saja yang melihat tombolnya.
- Tabel `jd_semester` (kalender: masa kuliah, UTS, UAS, libur, slot tertutup, bawaan kelas), `jd_mk` (MK yang dibuka; merujuk `siporto.mata_kuliah`, nama & kode tidak disalin), `jd_kelas` (teori/praktikum, kuota, `pola` = lama tiap
  pertemuan dalam slot 50 menit), `jd_pengampu`, `jd_ruang` (SGLC dan luar departemen), `jd_simulasi` (kuliah/uts/uas, satu final per jenis), `jd_posisi`, `jd_ujian`, `jd_izin` (bentrok yang dibolehkan + alasan), `jd_terbit`.
  Kolom baru `pesanan.jd_kunci/jd_cap`, `seri.jd_kunci`, `sumber = 'jadwal'`.
- RPC `pesanruang.jd_*` (20 dengan `jd_simpan_aturan` di bawah), semuanya lewat `private.jd_cek()`. Galat: 42501 akses, 40001 simulasi baru saja diubah orang lain, 55000 sudah final/masih terbit, 22023 isian salah, 23505 ganda, P0002 tidak ada.
- **Aturan bentrok ditulis dua kali** dan harus diubah bersama: `pesanruang/js/jadwal-aturan.js` (halaman) dan `private.jd_periksa` / `private.jd_periksa_ujian` (penegakan saat final & terbit). `tests/uji_jadwal_aturan.js` membandingkan keduanya.
- **Terbit** (`jd_terbitkan`) menyamakan Pesan Ruang dengan simulasi final mulai hari ini: hanya ruang departemen, minggu UTS & libur dilewati, pesanan orang lain tidak pernah ditimpa (dilaporkan), agenda terbitan yang diubah/dihapus manual dihormati,
  tanpa email. Agenda terbitan tidak punya pemilik perorangan; semua pengelola jadwal boleh mengubahnya. Dosen pengampu ditandai sebagai peserta (muncul di Pengingat portal; bisa dimatikan sebelum terbit).
- Objek lama yang ikut berubah: `pesanruang.saya()` (+`jadwal`), `private.pr_milik`, `pesanruang.agenda`, `pesanruang.rincian` (+`jumlah_peserta`), `siporto.hapus_mk` (MK yang masih dipakai dinonaktifkan). Bila `20261123000200`, `20261126000300`,
  `20261206000200`, `20261123000600`, atau `20261230000300` dijalankan ulang, jalankan lagi migrasi ini, lalu `20270101000200`, `20270101000300`, `20270101000400`, dan `20270102000100`.

**Aturan & urutan prioritas** — `migrations/20270101000200_pesanruang_jadwal_aturan.sql` (setelah `20270101000100`; aman dijalankan ulang; dari empat chat Sekprodi S1, 1 Jan 2027):
- Semua aturan kini punya **tingkat** per semester: 3 wajib (menghalangi final), 2 diutamakan (kuning), 1 imbauan (biru), 0 tidak diperiksa. Dosen, mahasiswa (wajib lawan wajib seangkatan), ruang, dan jam tertutup selalu wajib.
  Daftar 18 aturan kuliah + 10 aturan ujian beserta urutannya: `ATURAN` di `js/jadwal-aturan.js`; tingkat bawaan juga di `private.jd_aturan_bawaan()`.
- Pengaturannya di kolom `jd_semester.aturan` (jsonb: `bracket`, `iup`, `kosong`, `ruang`, `tingkat`), diubah dari tombol **Aturan jadwal** (RPC `jd_simpan_aturan`). Trigger `trg_aturan` melengkapi kunci yang belum ada dan
  menyalin aturan semester terakhir ke semester baru, jadi aturan baru cukup ditambah di `jd_aturan_bawaan()` lalu jalankan `update pesanruang.jd_semester set aturan = aturan`.
- Aturan baru: `bracket` (jadwal pasti MK bersama FT, dicocokkan menurut nama MK di SIPORTO; jam tampil dan terbitnya memakai jam fakultas 07.00 lewat `private.jd_waktu`), `jambracket`, `pilihanwajib` (dahulu bagian dari `mahasiswa`; izin lama
  ikut dipindah), `ulang` dan `lintas` (MK yang semua kelasnya bersamaan dengan kuliah wajib kelompok mahasiswa semester lain), `jamkosong`, `ruangprioritas`; ujian: `ulang`, `lintas`, `jam` (salat Jumat).
- Jangan menjalankan ulang `20270101000100` tanpa menjalankan berkas ini lagi: `jd_periksa`, `jd_periksa_ujian`, `jd_bolehkan`, dan `jd_sasaran` kembali ke versi lama.

UI: `pesanruang/jadwal.html`, `css/jadwal.css`, `js/jadwal-aturan.js` (aturan), `jadwal.js` (kerangka, antrean simpan), `jadwal-data.js` (kalender, impor SIPORTO, kelas, dosen, ruang luar), `jadwal-atur.js` (dialog Aturan jadwal dan Cek mengulang), `jadwal-plot.js` (papan kuliah),
`jadwal-ujian.js` (papan UTS/UAS), `jadwal-terbit.js` (final, terbit), `jadwal-xlsx.js` (Unduh Excel; dimuat saat diklik). `pesanruang.js`: tombol Simulasi Jadwal, keterangan agenda terbitan di dialog detail,
dan perbaikan "Jumlah Partisipan" yang kosong lalu terhapus saat agenda diubah.

- **Susun otomatis** (tanpa SQL): `pesanruang/js/jadwal-susun.js` (dialog) dan `jadwal-susun-mesin.js` (Web Worker). Mesin tidak punya aturan sendiri; semua penilaian lewat `jadwal-aturan.js`,
  jadi aturan baru cukup ditambah di sana dan di SQL. Kotak terkunci tidak dipindah; yang melanggar aturan wajib dibiarkan di daftar. Uji: `node tests/uji_jadwal_susun.js` (24, tanpa database).

**Istirahat & ambil jadwal semester lain** — `migrations/20270101000300_pesanruang_jadwal_istirahat.sql` (setelah `20270101000200`; aman dijalankan ulang; 1 Jan 2027 malam):
- Empat aturan baru: `maksmhs` dan `jedamhs` (diutamakan), `maksdosen` dan `jedadosen` (imbauan). Angkanya di `jd_semester.aturan -> istirahat` `{maks: 3, maks_dosen: 3, jeda: 40}`, diatur di Aturan jadwal → Batas harian dan jeda.
  Yang dihitung kelas, bukan pertemuan; dua pertemuan kelas yang sama boleh bersambung. Istirahat siang 40 menit dihitung jeda. Kunci masalah: `maksmhs|<program>|<semester>|<hari>`, `maksdosen|<orang>|<hari>`, `jeda…|<blok>|<blok>`.
- `js/jadwal-salin.js`: mengambil hari, jam, dan ruang dari semester lain (kuliah, UTS, UAS). MK dipasangkan menurut MK yang sama, `siporto.mk_ekuivalen` (RPC `jd_setara`), lalu nama. Semester asal dibaca lewat `jd_data`, MK yang belum ada ditambahkan lewat `jd_impor`.
- `js/jadwal-susun-mesin.js` memakai tabel biaya yang diisi dari `jadwal-aturan.js` di awal, lalu simulated annealing (suhu 1,2 ke 0,1). Kecocokan tabel dengan aturannya diuji di `uji_jadwal_susun.js`.
- `pesanruang/jadwal.html`: naikkan `?v=` setiap `css/jadwal.css` atau `js/jadwal*.js` berubah, supaya pengguna tidak memakai berkas lama dari cache.

**Ruang briefing & kuliah di SGLC** — `migrations/20270101000400_pesanruang_jadwal_ruang.sql` (setelah `20270101000300`; aman dijalankan ulang; 1 Jan 2027 malam):
- `jd_semester.aturan -> briefing` (bawaan `["1.1"]`): ruang briefing praktikum, aturan `ruangbriefing` (diutamakan) menandai kuliah teori di sana. Praktikum lapangan (nama memuat terestris, gnss, hidrografi, topografi, lapangan: `keLapangan` di `jadwal-aturan.js`)
  otomatis mendapat ruang briefing yang kosong di jam pertamanya, saat ditaruh sendiri maupun lewat Susun otomatis.
- `jd_semester.aturan -> sglc` `{semester: [1], mk: [nama, …]}`: kuliah teori S1 di SGLC (`private.jd_di_sglc`, di halaman `diSglc`); yang lain di departemen. Aturan `sglc` berlaku dua arah dan kini diutamakan. Diatur di Aturan jadwal → Kuliah di SGLC.

**Unduh draf & jumlah kemungkinan** (2 Jan 2027, tanpa SQL): tombol Unduh Excel di baris simulasi berlaku juga untuk yang belum final. `jadwal-susun-mesin.js` melaporkan `kemungkinan` (log10 hasil kali pilihan letak tiap kotak yang memenuhi
aturan wajibnya sendiri) dan `ditimbang`; dialog Susun otomatis menampilkannya.

**Perkiraan okupansi tiap simulasi** (2 Jan 2027, tanpa SQL): tombol Okupansi di baris simulasi, `js/jadwal-okupansi.js`. Satu minggu jadwal dihitung dengan `okupansi-hitung.js`; angka 1 semester dikalikan banyaknya tanggal kuliah.

**Okupansi Ruang** — `migrations/20270102000100_pesanruang_okupansi.sql` (setelah `20270101000100`; aman dijalankan ulang), `pesanruang/okupansi.html`, `css/okupansi.css`, `js/okupansi-hitung.js` (tanpa DOM), `js/okupansi.js`:
- Aplikasi core `okupansi`, akses dasar kosong: superadmin otomatis, dwi.sapto@ & hanifahdwi@ admin; orang lain lewat Pengguna & Akses. Admin Pesan Ruang dan pengelola jadwal tidak otomatis ikut. `pesanruang.saya()` + `okupansi`.
- RPC `okupansi(dari, sampai)` (paling panjang 800 hari) mengirim pesanan sebagai larik ringkas tanpa PIC/email; semua pengaturan dihitung di browser. Okupansi = menit terpakai / (jam hitung x hari Senin–Sabtu), pesanan bertumpuk dihitung sekali.
- Kategori kegiatan dikenali dari nama acara (`ATURAN` di `okupansi-hitung.js`, urutannya penting); yang dibetulkan manual di tabel `okupansi_kategori` lewat `okupansi_kategori_simpan`.
- Setiap `css/okupansi.css` atau `js/okupansi*.js` berubah, naikkan `?v=` di `okupansi.html`. Uji: `38_uji_okupansi.sql` 21, `node tests/uji_okupansi.js` 19, `UJI=uji_ui_okupansi tests/uji_ui_jadwal.sh` 54.

Uji (data rekaan `tests/data_jadwal/benih.sql`): `tests/db_jadwal.sh` (bangun DB + `tests/34_uji_jadwal.sql` 156, `tests/35_uji_jadwal_aturan.sql` 61, `tests/36_uji_jadwal_istirahat.sql` 25, dan `tests/37_uji_jadwal_ruang.sql` 17 pemeriksaan), lalu `node tests/uji_jadwal_aturan.js t 2026-2` (61; termasuk 240 jadwal
dengan aturan acak halaman = database), `node tests/uji_jadwal_salin.js` (12), `tests/uji_ui_jadwal.sh` (220 + okupansi 54). Regresi dengan migrasi ini: `14` 89, `19` 27, `20` 43, `uji_ui_pesanruang` 77 + multi 17, `16_uji_siporto` 155, `32_uji_beban_mengajar` 149.
