# Dokumen Geodesi v2 (MyDTGD)

Katalog dokumen, panduan, dan tautan Departemen Teknik Geodesi FT UGM.

- **Login**: tidak ada login sendiri. Sesi diambil dari portal MyDTGD (`../js/mydtgd-auth.js`); tanpa sesi → portal
  `?next=./dokumengeodesi/…` lalu kembali otomatis.
- **Data**: Supabase schema `dokumen` (lihat `supabase/README.md` langkah 25–27). Berkas tetap di Google Drive resmi
  Departemen — pastikan akses berkas "Siapa saja yang memiliki link — Viewer" agar sampul & pratinjau tampil.
- **Hak**: dosen melihat semua kategori; mahasiswa hanya Panduan & Tautan Eksternal; pemantau melihat semua + halaman
  Daftar (CSV); admin `dokumengeodesi` / superadmin menambah, mengubah (koreksi atau versi baru), dan menghapus — diperiksa
  di database, bukan hanya di tampilan.
- **Pratinjau**: superadmin/admin/pemantau bisa "Lihat sebagai dosen" atau "Lihat sebagai mahasiswa" (menu akun). Hanya
  mengubah tampilan di browser; hak database tidak berubah.
- **File**: `index.html`, `css/dokumen.css` (senada SIPINTAS v2), `js/dokumen.js`. `home.html` hanya mengalihkan tautan lama.
- File lama (`js/auth.js`, `js/config.js` berisi URL GAS, `js/home.js`, `css/login.css`, `css/home.css`) sudah dipindah ke
  `Claude outputs/_to_delete/dokumengeodesi/` dan jangan di-upload lagi.
