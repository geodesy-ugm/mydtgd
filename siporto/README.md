# SIPORTO v2 — Sistem Portofolio (MyDTGD)

Portofolio mata kuliah (per kelas), portofolio program studi, portofolio mahasiswa, dan time series (prodi & MK)
berbasis OBE untuk Departemen Teknik Geodesi FT UGM.

- Login tunggal dari portal MyDTGD (`../js/mydtgd-auth.js`); peran dibaca dari database (dosen, admin SIPORTO, superadmin).
- Data di Supabase schema `siporto` — lihat `supabase/migrations/20261123000600_siporto.sql`, `supabase/README.md`
  (bagian SIPORTO) dan `supabase/SIPORTO_SINKRON_MK.md` (SIPORTO sebagai sumber tunggal MK untuk sistem lain).
- Berkas: `index.html`, `dashboard.html` (pengalih tautan lama), `css/siporto.css`, `js/siporto.js`,
  `js/pdf-mahasiswa.js` (PDF portofolio mahasiswa), `js/vendor/` (sweetalert2, docx, jspdf + autotable, d3-hierarchy,
  pizzip — dihosting lokal, tanpa CDN), `assets/` (foto hero, logo UGM: PNG untuk DOCX, SVG untuk PDF; template CSV MK & penawaran,
  template Word portofolio mahasiswa).
- Rumus capaian dihitung database (`private.sp_hitung`) dan identik dengan versi lama (buatPorto.js / rekapPorto.js /
  rekapMahasiswa.js).

## Pemeriksaan NIM dan nama saat unggah nilai

Buat Portofolio → **2. Unggah nilai (CSV)** memeriksa NIM dan nama di server, dan sekali lagi saat **Simpan portofolio**. "Dikenal"
berarti sudah punya nilai di SIPORTO atau ada di data mahasiswa MyDTGD. Yang ditanyakan ke dosen:

1. **NIM dikenal, tetapi namanya di file berbeda** (RPC `siporto.cek_nama`), mis. kolom NIM dan nama bergeser. Pilihannya:
   - *Ganti NIM dengan* NIM pemilik nama itu (bila namanya dikenal): nama di file benar, NIM-nya keliru.
   - *Pakai nama tercatat*: NIM di file benar, namanya keliru.
   - *Perbarui nama tercatat*: keduanya benar. Nama di semua portofolio mahasiswa itu ikut berubah (hanya di SIPORTO; data induk
     diubah di Pengguna & Akses). Lebih dari dua sekaligus → diminta konfirmasi.
   - Nama yang disingkat, terpotong, dibalik, atau sedikit salah ketik tidak ditanyakan. Banyak yang tidak cocok (≥ 3 dan ≥ 20% kelas)
     → dialog menyebutkan kemungkinan kolom bergeser dan menyarankan memperbaiki file.
2. **NIM belum dikenal, tetapi mirip** mahasiswa tercatat (RPC `siporto.cek_nim`): NIU sama, kode + nomor fakultas sama, atau angkatan
   dan namanya sama. Pilihannya *Ganti dengan* NIM tercatat (NIM dan nama mengikuti yang tercatat) atau *Tetap pakai* NIM di file. Bila
   ternyata NIM yang tercatat yang salah, pilih Tetap pakai, lalu gabungkan NIM lamanya lewat SQL.

- Tidak ada pilihan bawaan. Dialog boleh ditutup (nilai tetap terbaca, peringatan tertinggal di kartu Nilai mahasiswa), tetapi harus
  dijawab sebelum menyimpan.
- Bila pemeriksaan tidak bisa berjalan (jaringan, atau migrasi belum dijalankan), dosen diberi tahu dan tetap bisa mengunggah serta menyimpan.
- Saat menyimpan, `simpan_porto` **tidak lagi menimpa nama tercatat** dengan nama di file, kecuali mahasiswa itu belum punya nilai di
  kelas lain, nama di file lebih lengkap, atau dosen memilih memperbaruinya.
- Migrasi: `20261230000100_siporto_cek_nim.sql`, lalu `20261230000200_siporto_cek_nama.sql`.

## PDF portofolio mahasiswa

Satu mahasiswa: menu **Mahasiswa** → pilih mahasiswa → (pilih lensa kurikulum) → **Unduh PDF**.

Banyak mahasiswa: menu **Mahasiswa** → panel **Unduh banyak mahasiswa** → saring angkatan/nama → **Pilih semua hasil
saringan** (atau centang satu-satu) → **Unduh PDF (ZIP)**.

- Nama ZIP `Portofolio_Mahasiswa_{jenjang}[_Angkatan_{tahun}][_K{kurikulum}].zip`. Lebih dari satu angkatan → satu folder per angkatan.
- Lensa "Bawaan" = kurikulum bawaan tiap angkatan, diatur di Kelola → Kurikulum → "Mulai angkatan" (sekarang S1 = Kurikulum
  2026 untuk semua angkatan). Lensa lain berlaku untuk semua PDF di dalam ZIP. Ekspor CPL (CSV) memakai pilihan lensa yang sama.
- PDF disusun di browser: 680 mahasiswa S1 ± 24 MB, ± 30 detik pada uji lokal (tergantung jaringan). Bisa dibatalkan. Halaman harus tetap terbuka.
- Mahasiswa yang gagal dimuat (jaringan) disebutkan dan tetap terpilih, jadi tinggal klik lagi. Yang tidak punya nilai pada
  kurikulum itu dilewati dan disebutkan.
- NIU ganda (NIM salah ketik): NIM dengan kelas terbanyak memakai nama biasa, lainnya ditambah `_NIM_…` supaya tidak saling menimpa.

Isi & format (sama untuk keduanya):

- **Nama berkas** `Portofolio_Mahasiswa_{NIU}.pdf`. NIM = angkatan/NIU/fakultas/NIF, mis. 22/497308/TK/54499 → `Portofolio_Mahasiswa_497308.pdf`.
- **Format** = SIPORTO v1, acuannya `assets/template/template_portofolio_mahasiswa.docx`: sampul → A. Deskripsi + Tabel 1
  (No, SO, Deskripsi, Capaian, Standar) → B. Hasil Asesmen (Gambar 1 radar CPL, Gambar 2 batang PI, Gambar 3 BoK).
  Rincian PI per mata kuliah hanya di layar. Tanpa data BoK → tanpa Gambar 3. CPL belum terukur ditulis "–".
- **Template Word hanya acuan bentuk**; dokumennya digambar `js/pdf-mahasiswa.js`. Mengubah kalimat/kolom di Word tidak
  mengubah PDF — ubah juga di `js/pdf-mahasiswa.js`.

  | Isian di template | Isi |
  |---|---|
  | `{Nama_Mahasiswa}`, `{NIM_Mahasiswa}`, `{Tahun}` | nama (kapital di sampul), NIM lengkap, tahun PDF dibuat |
  | `{Program}`, `{Program_Studi}`, `{Singkatan_Prodi}` | S1 Sarjana · Teknik Geodesi · PSPSTGD; S2 Magister · Teknik Geomatika · PMPSTGM; S3 Doktor · Teknik Geomatika · PDPSTGM |
  | `{Jumlah_CPL}` | terbilang + angka, mis. "Sepuluh (10)" |
  | `{Deskripsi_CPL}`, `{Nilai}` | dari Kelola → Kurikulum; capaian CPL 2 desimal |
  | `{Gambar_Radarchart_CPL}`, `{Gambar_Barchart_PI}`, `{Gambar_BoK}` | grafik |

- **Lensa kurikulum** menentukan CPL yang dipakai: bawaan S1 = Kurikulum 2026 (10 CPL, a–j); Kurikulum 2021 (11 CPL, a–k)
  menghasilkan angka yang sama dengan PDF SIPORTO v1. Kurikulum yang dipakai tercatat di properti PDF (Subject).
- **Ukuran** ± 40 KB: logo & grafik berupa vektor (tajam diperbesar berapa pun) dan isi berkas dikompres. Jangan memakai
  `doc.addImage(PNG)` untuk grafik — PNG transparan disimpan jsPDF tanpa kompresi (± 9,5 MB per berkas).
