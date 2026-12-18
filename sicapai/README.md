# SICAPAI v2 (MyDTGD)

Sistem Informasi Capaian Kinerja — memantau, menganalisis, dan mengevaluasi Target Capaian Kinerja (TCK) Departemen Teknik
Geodesi FT UGM per triwulan.

- **Login**: tidak ada login sendiri. Sesi diambil dari portal MyDTGD (`../js/mydtgd-auth.js`); tanpa sesi → portal
  `?next=./sicapai/…` lalu kembali otomatis.
- **Data**: Supabase schema `sicapai` (`periode`, `bidang`, `indikator`, `pic`); lihat `supabase/README.md` langkah 32–34 dan
  Project doc `claude/sicapai-supabase.md`. Tautan bukti tetap berupa tautan Google Drive yang diisi PIC.
- **Hitungan**: Capaian TCK (=SUM atau =MAX per indikator), persentase (capaian/target; target 0 → 100 %) dan status
  (≥ 100 % = tercapai) dihitung database (kolom generated). `js/hitung.js` memakai aturan yang sama untuk pratinjau dan
  tampilan "s.d. triwulan" (diuji `supabase/tests/uji_hitung_sicapai.js`).
- **Hak** (diperiksa di database, bukan hanya tampilan):
  - dosen & tendik: melihat Beranda, Pengisian TCK, Assign PIC & Target, Tren (hanya-baca);
  - PIC (biasanya tendik; boleh lebih dari satu per indikator): mengisi TW1–TW4 + tautan bukti indikator miliknya selama
    tahun belum dikunci;
  - admin `sicapai` (fadilasobasita@) + superadmin: Assign PIC & Set Target, Kelola (buka tahun dari Master/tahun lain,
    kunci/buka, tambah/ubah/hapus indikator & definisi), tandai "tidak mungkin tercapai", mengisi semua indikator.
    Hapus satu tahun hanya superadmin.
- **Rute**: `#/` / `#/beranda/<tahun>` · `#/tck/<tahun>[?saya=1]` · `#/pic/<tahun|master>[?ubah=1]` · `#/tren` · `#/kelola/<periode>`.
- **Grafik interaktif** (tanpa pustaka, pola sama dengan Lapor Geodesi/SIRISMA/AKURASI): arahkan kursor ke baris bidang, irisan
  donut, kolom tahun, legenda, atau sel % di tabel Tren → tooltip rincian + elemen lain diredupkan; legenda menyorot satu
  status/bidang di semua baris/tahun. Bisa juga lewat Tab (keyboard). Ponsel: ketuk untuk menampilkan, ketuk di luar/gulir untuk menutup.
- **Pratinjau**: admin bisa "Lihat sebagai pengguna" (menu akun) — hanya tampilan.
- **File**: `index.html`, `home.html` (pengalih tautan lama `home.html?page=…`), `css/sicapai.css`, `js/hitung.js`, `js/sicapai.js`,
  `assets/`. File lama (login `index.html`, `01–03_*.html`, `js/config.js` berisi URL GAS & daftar admin, `js/auth.js`,
  `js/home.js`, `js/01–03_*.js`, `css/*.css` lama) dipindah ke `Claude outputs/_to_delete/sicapai/` — jangan di-upload lagi.
