# SIPORTO v2 — Sistem Portofolio (MyDTGD)

Portofolio mata kuliah (per kelas), portofolio program studi, portofolio mahasiswa, dan time series (prodi & MK)
berbasis OBE untuk Departemen Teknik Geodesi FT UGM.

- Login tunggal dari portal MyDTGD (`../js/mydtgd-auth.js`); peran dibaca dari database (dosen, admin SIPORTO, superadmin).
- Data di Supabase schema `siporto` — lihat `supabase/migrations/20261123000600_siporto.sql`, `supabase/README.md`
  (bagian SIPORTO) dan `supabase/SIPORTO_SINKRON_MK.md` (SIPORTO sebagai sumber tunggal MK untuk sistem lain).
- Berkas: `index.html`, `dashboard.html` (pengalih tautan lama), `css/siporto.css`, `js/siporto.js`,
  `js/vendor/` (sweetalert2, docx, jspdf + autotable, d3-hierarchy — dihosting lokal, tanpa CDN),
  `assets/` (foto hero, logo UGM untuk DOCX/PDF, template CSV MK & penawaran).
- Rumus capaian dihitung database (`private.sp_hitung`) dan identik dengan versi lama (buatPorto.js / rekapPorto.js /
  rekapMahasiswa.js).
