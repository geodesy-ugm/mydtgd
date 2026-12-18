-- =====================================================================
-- MyDTGD v2.0 — 04 · Data referensi (katalog aplikasi, rubrik, bobot, skala)
-- Data orang (dosen, tendik, mahasiswa, akses) diimpor terpisah dari
-- spreadsheet "Autentifikasi MyDTGD" milik akun geodesi@ugm.ac.id.
-- =====================================================================

-- ---------- Katalog aplikasi (sama dengan tab Aplikasi) ----------
insert into core.aplikasi (id, nama, url, akses_dasar) values
  ('*',              'Semua aplikasi (superadmin)', null,               '{}'),
  ('sipintas',       'SIPINTAS',        './sipintas/',       '{dosen}'),
  ('siporto',        'SIPORTO',         './siporto/',        '{dosen}'),
  ('sistemasisten',  'Sistem Asisten',  './sistemasisten/',  '{dosen,mahasiswa,thl}'),
  ('akurasi',        'AKURASI',         './akurasi/',        '{}'),
  ('sirisma',        'SIRISMA',         './sirisma/',        '{dosen}'),
  ('sicapai',        'SICAPAI',         './sicapai/',        '{dosen,tendik}'),
  ('dokumengeodesi', 'Dokumen Geodesi', './dokumengeodesi/', '{dosen,mahasiswa}'),
  ('pesanruang',     'Pesan Ruang',     './pesanruang/',     '{dosen,tendik}'),
  ('sigma',          'SIGMA',           './sigma/',          '{}'),
  ('laporgeodesi',   'Lapor Geodesi',   './laporgeodesi/',   '{dosen,tendik,mahasiswa}')
on conflict (id) do update set nama = excluded.nama, url = excluded.url, akses_dasar = excluded.akses_dasar;

-- ---------- Rubrik Seminar Proposal Skripsi (7 butir, 1 kelompok) ----------
insert into sipintas.rubrik (jenis, tahap, no, kelompok, uraian, cpmk, pi) values
  ('skripsi','proposal',1,'U','Judul mendeskripsikan rencana penelitian dengan baik',1,'c1'),
  ('skripsi','proposal',2,'U','Masalah, Tujuan, dan Pertanyaan Penelitian dirumuskan dengan jelas, rinci, dan baik',2,'e1'),
  ('skripsi','proposal',3,'U','Landasan teori menyajikan semua teori yang relevan, dengan sumber pustaka yang memiliki kredibilitas baik',10,'k1'),
  ('skripsi','proposal',4,'U','Peralatan dan bahan penelitian telah disiapkan dengan baik',8,'k3'),
  ('skripsi','proposal',5,'U','Tahapan penelitian disajikan dengan lengkap, rinci, dan jelas',5,'c3'),
  ('skripsi','proposal',6,'U','Usulan penelitian secara ilmiah valid, didukung teori yang berlaku, dan secara teknis dapat dilaksanakan',3,'j2'),
  ('skripsi','proposal',7,'U','Usulan penelitian ditulis dengan bahasa yang baik, jelas, dan mudah dipahami',11,'g1')
on conflict (jenis, tahap, no) do nothing;

-- ---------- Rubrik Seminar Akhir Skripsi (12 butir, kelompok A/B/C) ----------
insert into sipintas.rubrik (jenis, tahap, no, kelompok, uraian, cpmk, pi) values
  ('skripsi','akhir', 1,'A','Latar Belakang',1,'c1'),
  ('skripsi','akhir', 2,'A','Perumusan Masalah dan Hipotesis',2,'e1'),
  ('skripsi','akhir', 3,'A','Penentuan Tujuan Skripsi/ Proyek',3,'j2'),
  ('skripsi','akhir', 4,'A','Data (pengumpulan, proses, analisis) dan Pelaksanaan Penerapan Metode',4,'c3'),
  ('skripsi','akhir', 5,'A','Pembahasan',5,'e3'),
  ('skripsi','akhir', 6,'A','Kesimpulan',6,'h2'),
  ('skripsi','akhir', 7,'A','Koherensi (butir 1–7)',7,'i1'),
  ('skripsi','akhir', 8,'B','Penguasaan materi',8,'k3'),
  ('skripsi','akhir', 9,'B','Teknik Penyajian/ Komunikasi Hasil',9,'g2'),
  ('skripsi','akhir',10,'B','Penguasaan Materi Komprehensif',10,'k1'),
  ('skripsi','akhir',11,'C','Sistematika',11,'g1'),
  ('skripsi','akhir',12,'C','Redaksional dan Bahasa Indonesia',12,'f2')
on conflict (jenis, tahap, no) do nothing;

-- ---------- Bobot ----------
insert into sipintas.bobot_kelompok (jenis, tahap, kelompok, nama, bobot) values
  ('skripsi','proposal','U','Unsur penilaian proposal',1),
  ('skripsi','akhir','A','Metodologi',2),
  ('skripsi','akhir','B','Presentasi',2),
  ('skripsi','akhir','C','Penulisan laporan',1)
on conflict do nothing;

-- Nilai ujian = (2×Ketua + Penguji 1 + Penguji 2) / 4  (≡ 0,5 / 0,25 / 0,25 di sheet)
insert into sipintas.bobot_peran (jenis, tahap, peran, bobot) values
  ('skripsi','proposal','ketua',2), ('skripsi','proposal','penguji1',1), ('skripsi','proposal','penguji2',1),
  ('skripsi','akhir','ketua',2),    ('skripsi','akhir','penguji1',1),    ('skripsi','akhir','penguji2',1)
on conflict do nothing;

-- Nilai akhir skripsi = (Proposal + 3×Seminar Akhir) / 4
insert into sipintas.bobot_tahap (jenis, tahap, bobot) values
  ('skripsi','proposal',1), ('skripsi','akhir',3)
on conflict do nothing;

-- ---------- Skala huruf ----------
-- PERLU KONFIRMASI: rumus sheet berhenti di "C" (<62,5 → C), sedangkan halaman
-- rekap JS turun sampai D. Di bawah ini skala JS (lebih lengkap); ubah bila
-- skala resmi departemen berbeda.
insert into sipintas.skala_huruf (huruf, batas_bawah) values
  ('A',80), ('A-',77.5), ('A/B',75), ('B+',72.5), ('B',70), ('B-',67.5), ('B/C',65),
  ('C+',62.5), ('C',60), ('C-',57.5), ('C/D',55), ('D+',52.5), ('D',50), ('E',0)
on conflict (huruf) do update set batas_bawah = excluded.batas_bawah;
