# AKURASI v2 (MyDTGD)

Sistem Informasi Prediksi, Simulasi, dan Manajemen Indikator Kurikulum Departemen Teknik Geodesi FT UGM.

- **Login**: tidak ada login sendiri. Sesi diambil dari portal MyDTGD (`../js/mydtgd-auth.js`); tanpa sesi → portal
  `?next=./akurasi/…` lalu kembali otomatis.
- **Data**: Supabase schema `akurasi` (lihat `supabase/README.md` langkah 29–31 dan Project doc `claude/akurasi-supabase.md`).
  Referensi tabel LKPS/suplemen tetap berupa tautan spreadsheet/Google Doc di Drive resmi Departemen.
- **Hak**: semua dosen membuka AKURASI, menjalankan & menyimpan simulasi, dan melihat Riwayat. Admin `akurasi` / superadmin:
  Manajemen Komponen (buat/ubah/hapus grup relasi, prioritas), tautan data bukti di Beranda, status akreditasi — diperiksa di
  database (RPC), bukan hanya di tampilan. Hapus simulasi: pembuatnya atau admin.
- **Rute**: `#/` Beranda · `#/lamtek/S1|S2|S3` · `#/iabee` · `#/komponen` · `#/riwayat` · `#/ami` (segera).
- **Mesin hitung**: `js/hitung.js` (tanpa DOM, diuji dengan Node). Rumus kolom Q/R spreadsheet dijalankan apa adanya.
- **Draf**: simulasi yang sedang dikerjakan tersimpan di sessionStorage per akun (tidak hilang saat halaman dimuat ulang).
- **Pratinjau**: admin bisa "Lihat sebagai dosen" (menu akun) — hanya tampilan.
- **File**: `index.html`, `css/akurasi.css` (senada SIPINTAS v2/Dokumen Geodesi v2), `js/hitung.js`, `js/akurasi.js`.
  `home.html` hanya mengalihkan tautan lama (`home.html?page=simulatorlamtek` → `#/lamtek`).
- File lama (`index.html` login, `js/auth.js`, `js/config.js` berisi URL GAS, `js/home.js`, `js/01–03_*.js`, `01–03_*.html`,
  `css/login.css`, `css/dashboard.css`, `templatepengembangan.html`) sudah dipindah ke `Claude outputs/_to_delete/akurasi/`
  dan jangan di-upload lagi.
