-- =====================================================================
-- MyDTGD v2.0 — impor AKURASI dari spreadsheet lama (dibuat otomatis oleh tools/bangun_impor_akurasi.py)
-- Jalankan SETELAH 20261122000800_akurasi.sql. Aman dijalankan ulang (lihat docstring skrip).
-- Tidak berisi data pribadi selain email pembuat simulasi (calvin.wijaya@).
-- =====================================================================
begin;

-- LAMTEK_Sarjana → akurasi.lamtek jenjang S1: 39 indikator
insert into akurasi.lamtek (id, jenjang, urutan, id_kriteria, no, kelompok, bagian, sub_bagian, kriteria, indikator, simbol, referensi, deskripsi_skor_4, syarat_unggul, prioritas, tipe, bobot, bobot_rumus, var_kuantitatif, rumus_indikator, rumus_kriteria) values
  ('LAMTEK_S1_0001', 'S1', 1, 'VM_S1_01', 1, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Kekhasan VMTS ', 'Pernyataan VMTS yang unik dan spesifik sebagai identitas PT, UPPS, dan visi keilmuan program studi sebagai keunggulan kompetitif yang didukung dengan renstra dan kurikulum yang memadai.', null, '1|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=2002863304#gid=2002863304', 'VMTS UPPS dan visi keilmuan prodi dengan mempertimbangkan:  
(1) Linearitas visi PT yang diturunkan ke VMTS UPPS sebagai identitas UPPS;  
(2) Kesesuaian VMTS UPPS dengan renstra;  
(3) Kesesuaian visi keilmuan program studi dengan kurikulum;  
(4) Tinjau ulang VMTS UPPS dan visi keilmuan prodi secara periodik. ', false, false, 'Kualitatif', 0.8833333333333333, '=2.05/3+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0002', 'S1', 2, 'MK_S1_02', 2, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Mekanisme penyusunan VMTS', 'Mekanisme dan keterlibatan pemangku kepentingan dalam penyusunan VMTS UPPS dan tujuan utama yang ingin dicapai dalam penyusunan visi keilmuan Program Studi  dengan mempertimbangkan kebutuhan masyarakat dan tantangan global. ', null, null, 'Mekanisme dalam penyusunan dan penetapan VMTS dengan mempertimbangkan aspek:  
(1) Keterlibatan pemangku kepentingan internal yang terdiri dari dosen, mahasiswa, dan tenaga kependidikan;  
(2) Pemangku kepentingan eksternal yang terdiri dari lulusan, pengguna lulusan, dan pakar. ', false, false, 'Kualitatif', 0.8833333333333333, '=2.05/3+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0003', 'S1', 3, 'PH_S1_03', 3, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Tingkat pemahaman dan pencapaian VMTS', 'Tingkat pemahaman dan pencapaian VMTS UPPS dan visi keilmuan Program Studi oleh seluruh pemangku kepentingan internal dan eksternal serta pencapaian konkret  jangka pendek dan jangka menengah yang telah ditetapkan dalam VMTS UPPS dan Visi Keilmuan Program Studi.', null, null, 'Tingkat pemahaman dan pencapaian VMTS UPPS dan Visi Keilmuan Program Studi yang mencakup:
(1) Sosialisasi VMTS UPPS dan Visi Keilmuan Program Studi ke seluruh pemangku kepentingan;
(2) Tingkat pemahaman VMTS UPPS dan Visi Keilmuan Program Studi para pemangku kepentingan internal dan eksternal;
(3) Pencapaian konkret jangka pendek dan menengah VMTS UPPS dan Visi Keilmuan Program Studi;
(4) VMTS UPPS dan Visi Keilmuan Program Studi berdampak, berkelanjutan, dan berorientasi pada masa depan.', false, false, 'Kualitatif', 0.8833333333333333, '=2.05/3+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0004', 'S1', 4, 'PM_S1_04', 4, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Sistem tata pamong', 'I. Kelengkapan struktur organisasi dan kebijakan operasional yang berpedoman pada statuta Perguruan Tinggi yang digunakan.', 'I', null, 'Sistem tata pamong UPPS yang mencakup:
(1) Tersedianya statuta Perguruan Tinggi yang mengatur struktur organisasi dan kebijakan operasional;
(2) Tersedianya kewenangan dan tugas yang dijalankan secara efektif;
(3) Bukti sahih pelaksanaan struktur organisasi dan kebijakan operasional;
(4) Aras kewenangan organ pokok dijalankan secara efektif untuk mendukung perkembangan jangka panjang.', true, false, 'Kualitatif', 1.7688888888888887, '=7.06/9*2+0.2', '{}'::text[], null, '((I * 2) + (II)) / 3 '),
  ('LAMTEK_S1_0005', 'S1', 5, 'PM_S1_04', 4, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Sistem tata pamong', 'II. Perwujudan Good University Governance mengacu pada sistem tata kelola yang efektif, transparan, dan akuntabel.', 'II', null, 'UPPS dikelola secara efektif, transparan dan akuntabel dalam mendukung kualitas akademik, menciptakan lingkungan yang kondusif, dan memaksimalkan dampak positif bagi seluruh pemangku kepentingan internal dan eksternal.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '((I * 2) + (II)) / 3 '),
  ('LAMTEK_S1_0006', 'S1', 6, 'KM_S1_05', 5, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Komitmen pimpinan dan kemampuan manajerial', 'I. Pimpinan UPPS memiliki komitmen pada:
(1) Visi dan tujuan organisasi;
(2) Integritas dan transparansi;
(3) Pengembangan sumber daya.', 'I', null, 'Pimpinan UPPS memiliki komitmen pada butir (1), (2), dan (3).', true, false, 'Kualitatif', 1.7688888888888887, '=7.06/9*2+0.2', '{}'::text[], null, '(I + (2 * II)) / 3 '),
  ('LAMTEK_S1_0007', 'S1', 7, 'KM_S1_05', 5, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Komitmen pimpinan dan kemampuan manajerial', 'II. Kemampuan manajerial pimpinan UPPS', 'II', null, 'Pimpinan UPPS memiliki kemampuan dalam:
(1) Kepemimpinan;
(2) Pengambilan keputusan;
(3) Manajemen konflik yang memberikan dampak positif bagi organisasi;
(4) Menyediakan sumber daya, fasilitas, dan PBJJ yang memadai di tempat yang terjangkau oleh mahasiswa.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II)) / 3 '),
  ('LAMTEK_S1_0008', 'S1', 8, 'KR_S1_06', 6, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Kerja Sama', 'I. Relevansi kerja sama pendidikan, penelitian, dan PkM dengan Visi UPPS serta Visi Keilmuan Program Studi.', 'I', '2a1|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=878443150#gid=878443150, 2a2|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1481603220#gid=1481603220, 2a3|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1005106730#gid=1005106730', 'Jika RK ≥ 4, maka skor 4.
RK = ( N1 + N2 + N3) / NDTPS.
N1 = Jumlah kerja sama pendidikan. 
N2 = Jumlah kerja sama penelitian. 
N3 = Jumlah kerja sama PkM.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, true, 'Kuantitatif', 1.7688888888888887, '=7.06/9*2+0.2', array['N1', 'N2', 'N3', 'NDTPS']::text[], 'let {N1, N2, N3, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let RK = (N1 + N2 + N3) / NDTPS;
return RK >= 4 ? 4 : RK;', '((I) + (2 * II)) / 3'),
  ('LAMTEK_S1_0009', 'S1', 9, 'KR_S1_06', 6, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Kerja Sama', 'II. Kerja sama tingkat internasional, nasional, wilayah/lokal yang relevan dengan program studi dan dikelola oleh UPPS dalam 3 tahun terakhir.', 'II', '2a1|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=878443150#gid=878443150, 2a2|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1481603220#gid=1481603220, 2a3|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1005106730#gid=1005106730', 'Jika NI > a dan NN > b, maka Skor = 4
NI = Jumlah kerja sama tingkat internasional. 
NN = Jumlah kerja sama tingkat nasional. 
NW = Jumlah kerja sama tingkat wilayah/lokal.', false, false, 'Kuantitatif', null, null, array['NI', 'NN', 'NW']::text[], 'let {NI, NN, NW} = variabel;
const a = 2, b = 6, c = 8;
if (NI >= a && NN >= b) return 4;
if (NI >= a && NN < b) NI = a;
if (NI < a && NN >= b) NN = b;
if (NW >= c) NW = c;
const A = NI / a;
const B = NN / b;
const C = NW / c;
let skor = 3.75 * ( (A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2) );
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', '((I) + (2 * II)) / 3'),
  ('LAMTEK_S1_0010', 'S1', 10, 'BD_S1_07', 7, 'II. Akuntabilitas', null, '2.2. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Biaya operasional pendidikan (BOP).', null, '2b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1179512265#gid=1179512265', 'Jika BOP ≥ 20.000.000, maka Skor 4. 
BOP = Rata-rata dana operasional pendidikan/mahasiswa/ tahun dalam 3 tahun terakhir (dalam rupiah penuh).', false, false, 'Kuantitatif', 0.9844444444444445, '=7.06/9+0.2', array['BOP']::text[], 'let {BOP} = variabel;
return BOP >= 20000000 ? 4 : (BOP / 5000000);', null),
  ('LAMTEK_S1_0011', 'S1', 11, 'DP_S1_08', 8, 'II. Akuntabilitas', null, '2.2. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Dana Penelitian DTPS (DPD).', null, '2b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1179512265#gid=1179512265', 'Jika DPD ≥ 10.000.000 , maka skor 4. 
DPD = Rata-rata dana penelitian DTPS / tahun dalam 3 tahun terakhir (dalam rupiah penuh).', false, false, 'Kuantitatif', 0.9844444444444445, '=7.06/9+0.2', array['DPD']::text[], 'let {DPD} = variabel;
return DPD >= 10000000 ? 4 : ((2 * DPD) / 5000000);', null),
  ('LAMTEK_S1_0012', 'S1', 12, 'DM_S1_09', 9, 'II. Akuntabilitas', null, '2.2. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Dana PkM (DPkMD).', null, '2b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1179512265#gid=1179512265', 'Jika DPkMD ≥ 5.000.000 , maka Skor 4.
DPkMD = Rata-rata dana PkM DTPS / tahun dalam 3 tahun terakhir (dalam rupiah penuh).                          ', false, false, 'Kuantitatif', 0.9844444444444445, '=7.06/9+0.2', array['DPkMD']::text[], 'let {DPkMD} = variabel;
return DPkMD >= 5000000 ? 4 : ((4 * DPkMD) / 5000000);', null),
  ('LAMTEK_S1_0013', 'S1', 13, 'PL_S1_10', 10, 'III. Relevansi Penelitian dan PkM', null, '3.1. Penelitian', 'Penelitian', 'Kesesuaian penelitian dalam mendukung VMTS UPPS dan visi keilmuan program studi yang mencakup unsur-unsur sebagai berikut: (1) UPPS memiliki peta jalan penelitian yang yang mendukung VMTS UPPS dan visi keilmuan program studi: (2) Peta jalan memayungi tema penelitian dosen dan mahasiswa dalam mendukung pengembangan kapasitas dosen dan mahasiswa; (3) Melakukan evaluasi secara berkala untuk memastikan keselarasan dengan visi;  (4) memberikan dampak positif bagi masyarakat.', null, null, 'Memenuhi empat unsur kesesuaian penelitian.', false, false, 'Kualitatif', 11.424999999999999, '=22.45/2+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0014', 'S1', 14, 'PK_S1_11', 11, 'III. Relevansi Penelitian dan PkM', null, '3.2. Pengabdian kepada Masyarakat (PkM)', 'PkM', 'Kesesuaian PkM dalam mendukung VMTS UPPS dan visi keilmuan program studi yang mencakup unsur-unsur sebagai berikut:
(1) UPPS memiliki peta jalan PkM yang yang mendukung VMTS UPPS dan visi keilmuan program studi;
(2) Peta jalan yang memayungi tema PkM dosen dan mahasiswa dalam mendukung pengembangan kapasitas dosen dan mahasiswa;
(3) Melakukan evaluasi secara berkala untuk memastikan keselarasan dengan visi;
(4) memberikan dampak positif bagi masyarakat.

', null, '3b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=503107765#gid=503107765', 'Memenuhi empat unsur kesesuaian PkM', false, false, 'Kualitatif', 11.424999999999999, '=22.45/2+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0015', 'S1', 15, 'PD_S1_12', 12, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Kinerja DTPS', '4.1. Profil Dosen', 'Profil Dosen', 'Kecukupan Jumlah DTPS.', null, '4a|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=262106575#gid=262106575', 'Jika NDTPS ≥ 12 dan PDTT ≤ 10%, maka Skor = 4.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
NDTT = Jumlah dosen tidak tetap yang ditugaskan sebagai pengampu mata kuliah di program studi yang diakreditasi.
NDT = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah di program studi yang diakreditasi.
PDTT = (NDTT / (NDT + NDTT)) x 100%. A= ((NDTPS – 5) / 7).', false, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NDTPS', 'NDTT', 'NDT']::text[], 'let {NDTPS, NDTT, NDT} = variabel;
if (NDTPS < 5) return 0; 
let totalDosen = NDT + NDTT;
let PDTT = totalDosen > 0 ? (NDTT / totalDosen) : 0;
if (NDTPS >= 12 && PDTT <= 0.10) return 4;
if (NDTPS >= 12 && PDTT > 0.10 && PDTT <= 0.40) {
    let B = (0.40 - PDTT) / 0.30;
    return 2 + (2 * B);
}
if (NDTPS >= 5 && NDTPS < 12 && PDTT <= 0.40) {
    let A = (NDTPS - 5) / 7;
    let B = (0.40 - PDTT) / 0.40;
    return 2 + (2 * A * B);
}
if (NDTPS >= 5 && PDTT > 0.40) return 2;
return 0;', null),
  ('LAMTEK_S1_0016', 'S1', 16, 'KA_S1_13', 13, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Kinerja DTPS', '4.1. Profil Dosen', 'Profil Dosen', 'Kualifikasi akademik DTPS.', null, '4a|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=262106575#gid=262106575', 'Jika PDS3 ≥ 50% , maka Skor = 4. 
NDS3 = Jumlah DTPS yang berpendidikan tertinggi Doktor/Doktor Terapan.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
PDS3 = (NDS3 / NDTPS) x 100%', true, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NDS3', 'NDTPS']::text[], 'let {NDS3, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let PDS3 = NDS3 / NDTPS;
return PDS3 >= 0.50 ? 4 : (2 + (4 * PDS3));', null),
  ('LAMTEK_S1_0017', 'S1', 17, 'JA_S1_14', 14, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Kinerja DTPS', '4.1. Profil Dosen', 'Profil Dosen', 'Jabatan akademik DTPS', null, '4a|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=262106575#gid=262106575', 'Jika PGBLKL ≥ 70% , maka Skor = 4
NDGB = Jumlah DTPS yang memiliki jabatan akademik Guru Besar. 
NDLK = Jumlah DTPS yang memiliki jabatan akademik Lektor Kepala. 
NDL = Jumlah DTPS yang memiliki jabatan akademik Lektor.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
PGBLKL = ((NDGB + NDLK + NDL) / NDTPS) x 100%.', true, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NDGB', 'NDLK', 'NDL', 'NDTPS']::text[], 'let {NDGB, NDLK, NDL, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let PGBLKL = (NDGB + NDLK + NDL) / NDTPS;
return PGBLKL >= 0.70 ? 4 : (2 + ((20 * PGBLKL) / 7));', null),
  ('LAMTEK_S1_0018', 'S1', 18, 'PN_S1_15', 15, 'IV. Sumber Daya Manusia', null, '4.2. Kinerja DTPS', 'Profil Dosen', 'Kegiatan penelitian DTPS yang mendukung Visi UPPS dan Visi Keilmuan program studi dalam 3 tahun terakhir.', null, '3a|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=534217146#gid=534217146', 'Jika RI > a dan RN > b, maka Skor = 4.
RI = NI / 3 / NDTPS.
RN = NN / 3 / NDTPS.
NI = Jumlah penelitian dengan sumber pembiayaan luar negeri dalam 3 tahun terakhir.  
NN = Jumlah penelitian dengan sumber pembiayaan dalam negeri dalam 3 tahun terakhir. 
NL = Jumlah penelitian dengan sumber pembiayaan PT/ mandiri dalam 3 tahun terakhir. 
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NI', 'NN', 'NL', 'NDTPS']::text[], 'let {NI, NN, NL, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.05, b = 0.3, c = 1;
let RI = (NI / 3) / NDTPS;
let RN = (NN / 3) / NDTPS;
let RL = (NL / 3) / NDTPS;

if (RI >= a && RN >= b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RL >= c) RL = c;

let A = RI / a;
let B = RN / b;
let C = RL / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S1_0019', 'S1', 19, 'KP_S1_16', 16, 'IV. Sumber Daya Manusia', null, '4.2. Kinerja DTPS', 'Profil Dosen', 'Kegiatan PkM DTPS yang mendukung Visi UPPS dan Visi Keilmuan program studi dalam 3 tahun terakhir.', null, '3b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=503107765#gid=503107765', 'Jika RI > a dan RN > b, maka Skor = 4
Faktor: a = 0,05 , b = 0,3 , c = 1. 
RI = NI / 3 / NDTPS.
RN = NN / 3 / NDTPS. 
RL = NL / 3 / NDTPS.
NI = Jumlah penelitian dengan sumber pembiayaan luar negeri dalam 3 tahun terakhir.  
NN = Jumlah penelitian dengan sumber pembiayaan dalam negeri dalam 3 tahun terakhir. 
NL = Jumlah penelitian dengan sumber pembiayaan PT/ mandiri dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RL/c.
Jika RI ≥ a dan RN < b, maka RI = a; Jika RI < a dan RN ≥ b, maka RN = b; Jika RL ≥ c, maka RL = c.', false, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NI', 'NN', 'NL', 'NDTPS']::text[], 'let {NI, NN, NL, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.05, b = 0.3, c = 1;
let RI = (NI / 3) / NDTPS;
let RN = (NN / 3) / NDTPS;
let RL = (NL / 3) / NDTPS;

if (RI >= a && RN >= b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RL >= c) RL = c;

let A = RI / a;
let B = RN / b;
let C = RL / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S1_0020', 'S1', 20, 'PI_S1_17', 17, 'IV. Sumber Daya Manusia', null, '4.2. Kinerja DTPS', 'Profil Dosen', 'Publikasi ilmiah dengan tema yang mendukung visi UPPS dan visi keilmuan program studi yang dihasilkan DTPS dalam 3 tahun terakhir.', null, '4b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1469129642#gid=1469129642', 'Jika RI > a dan RN > b maka Skor = 4
Faktor: a = 0,5 ,b = 1 , c = 2
RI = (NA4 + NB3) / NDTPS.
RN = (NA2 + NA3 + NB2) / NDTPS. 
RW = (NA1 + NB1) / NDTPS.
NA1 = Jumlah publikasi di jurnal nasional tidak terakreditasi. 
NA2 = Jumlah publikasi di jurnal nasional terakreditasi.
NA3 = Jumlah publikasi di jurnal internasional.
NA4 = Jumlah publikasi di jurnal internasional bereputasi.
NB1 = Jumlah publikasi di prosiding di seminar nasional/wilayah.
NB2 = Jumlah publikasi di prosiding tidak terindeks di seminar internasional.
NB3 = Jumlah publikasi di prosidng terindeks Scopus / WoS di seminar internasional.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RW/c.
Jika RI ≥ a dan RN < b, maka RI = a; Jika RI < a dan RN ≥ b, maka RN = b; Jika RW ≥ c, maka RW = c.', false, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NA1', 'NA2', 'NA3', 'NA4', 'NB1', 'NB2', 'NB3', 'NB4', 'NDTPS']::text[], 'let {NA1, NA2, NA3, NA4, NB1, NB2, NB3, NB4, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.5, b = 1, c = 2;
let RI = (NA4 + NB3) / NDTPS;
let RN = (NA2 + NA3 + NB2) / NDTPS;
let RW = (NA1 + NB1) / NDTPS;

if (RI >= a && RN >= b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S1_0021', 'S1', 21, 'LP_S1_18', 18, 'IV. Sumber Daya Manusia', null, '4.2. Kinerja DTPS', 'Profil Dosen', 'Luaran penelitian dan PkM yang mendukung Visi UPPS dan Visi Keilmuan program studi yang dihasilkan DTPS dalam 3 tahun terakhir.', null, '4d-1|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=330827935#gid=330827935, 4d-2|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=157301281#gid=157301281, 4d-3|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=670507179#gid=670507179, 4d-4|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1719697345#gid=1719697345', 'Jika RLP ≥ 3, maka Skor 4.
RLP = ((3 x NPaten) + 2 x (NTTG + NBC) + NHKI)) / NDTPS.
NPaten = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Paten, Paten Sederhana). 
NTTG = Jumlah luaran penelitian/PkM dalam bentuk Teknologi Tepat Guna, Produk
NBC = Jumlah  luaran penelitian/PkM yang diterbitkan dalam bentuk Buku ber-ISBN, Book Chapter. 
NHKI = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NPaten', 'NTTG', 'NBC', 'NHKI', 'NDTPS']::text[], 'let {NPaten, NTTG, NBC, NHKI, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let RLP = ((3 * NPaten) + (2 * (NTTG + NBC)) + NHKI) / NDTPS;
return RLP >= 3 ? 4 : (2 + ((2 * RLP) / 3));', null),
  ('LAMTEK_S1_0022', 'S1', 22, 'KD_S1_19', 19, 'IV. Sumber Daya Manusia', null, '4.2. Kinerja DTPS', 'Profil Dosen', 'Kinerja DTPS (KDTPS) dalam mendukung keunggulan kompetitif UPPS dan Program studi.', null, '4f|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=992714410#gid=992714410', 'Jika PKDTPS ≥ 50%, maka skor 4.
PKDTPS = (NKDTPS / NDTPS) x 100%
PKDTPS = Persentase jumlah dosen yang memiliki karya ilmiah sebagai penulis pertama dan/atau penulis korespondensi di jurnal internasional bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE atau paten dalam tiga tahun terakhir.
NKDTPS = Jumlah dosen yang memiliki karya ilmiah sebagai penulis utama dan/atau penulis korespondensi di jurnal internasional bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE atau paten dalam tiga tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', true, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NKDTPS', 'NDTPS']::text[], 'let {NKDTPS, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let PKDTPS = NKDTPS / NDTPS;
return PKDTPS >= 0.50 ? 4 : (1 + (6 * PKDTPS));', null),
  ('LAMTEK_S1_0023', 'S1', 23, 'PS_S1_20', 20, 'IV. Sumber Daya Manusia', null, '4.2. Kinerja DTPS', 'Profil Dosen', 'Persentase Karya ilmiah Bereputasi (PKIB) DTPS pada jurnal bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE yang disitasi dalam 3 tahun terakhir.', null, '4g|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1576960301#gid=1576960301', 'Jika PKIB ≥ 25%, maka Skor = 4. 
PKIB = KIB / NDTPS.
KIB = Jumlah karya ilmiah DTPS pada jurnal bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE yang disitasi dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['KIB', 'NDTPS']::text[], 'let {KIB, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let PKIB = KIB / NDTPS;
return PKIB >= 0.25 ? 4 : (2 + (8 * PKIB));', null),
  ('LAMTEK_S1_0024', 'S1', 24, 'PT_S1_21', 21, 'IV. Sumber Daya Manusia', null, '4.2. Kinerja DTPS', 'Profil Dosen', 'Persentase DTPS yang memiliki pengakuan/ rekognisi sesuai bidang ilmu.', null, '4h|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1814129198#gid=1814129198', 'Jika PRDTPS ≥ 50%, maka Skor = 4.
PRDTPS = NRDTPS / NDTPS.
NRDTPS = Jumlah DTPS yang memiliki pengakuan atas prestasi/kinerja yang relevan dengan bidang keahlian dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 1.545, '=13.45/10+0.2', array['NRDTPS', 'NDTPS']::text[], 'let {NRDTPS, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let PRDTPS = NRDTPS / NDTPS;
return PRDTPS >= 0.50 ? 4 : (2 + (4 * PRDTPS));', null),
  ('LAMTEK_S1_0025', 'S1', 25, 'PA_S1_22', 22, 'V. Mahasiswa dan Luaran Mahasiswa', null, null, 'Prestasi akademik mahasiswa', 'Prestasi mahasiswa di bidang akademik dalam 5 tahun terakhir.', null, '5b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=336755843#gid=336755843', 'Jika RI > a dan RN > b maka Skor = 4
Faktor: a = 0,2% , b = 2% , c = 4%.
RI = NI / NM. 
RN = NN / NM. 
RW = NW / NM.
NI = Jumlah prestasi akademik internasional. 
NN = Jumlah prestasi akademik nasional.
NW = Jumlah prestasi akademik wilayah/lokal. 
NM = Jumlah mahasiswa pada saat TS.
A = RI/a;
B = RN/b;
C = RW/c
Jika RI ≥ a dan RN < b, maka RI = a. Jika RI < a dan RN ≥ b, maka RN = b. Jika RW ≥ c, maka RW = c.', false, false, 'Kuantitatif', 3.752857142857143, '=24.87/7+0.2', array['NI', 'NN', 'NW', 'NM']::text[], 'let {NI, NN, NW, NM} = variabel;
if (NM === 0 || !NM) return 0;
const a = 0.002, b = 0.02, c = 0.04; 
let RI = NI / NM;
let RN = NN / NM;
let RW = NW / NM;
if (RI >= a && RN >= b) return 4;
if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S1_0026', 'S1', 26, 'MS_S1_23', 23, 'V. Mahasiswa dan Luaran Mahasiswa', null, null, 'Masa studi', 'Masa studi. MS = Rata-rata masa studi lulusan (tahun).', null, '5c|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1768818489#gid=1768818489', 'Jika 3,5 < MS ≤ 4,5, maka Skor = 4', false, false, 'Kuantitatif', 3.752857142857143, '=24.87/7+0.2', array['MS']::text[], 'let {MS} = variabel;
if (MS > 3.5 && MS <= 4.5) return 4;
if (MS > 4.5 && MS <= 8) return (55 - (6 * MS)) / 7;
return 0;', null),
  ('LAMTEK_S1_0027', 'S1', 27, 'PL_S1_24', 24, 'V. Mahasiswa dan Luaran Mahasiswa', null, null, 'Persentase lulusan tepat waktu', 'Persentase kelulusan tepat waktu (PTW). Rumus perhitungan: PTW = ((b/a) x 100%)', null, '5c|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1768818489#gid=1768818489', 'Jika PTW ≥ 50%, maka skor = 4.
Rumus perhitungan: PTW = ((b/a) x 100%)', false, false, 'Kuantitatif', 3.752857142857143, '=24.87/7+0.2', array['a', 'b']::text[], 'let {a, b} = variabel;
if (a === 0 || !a) return 0;
let PTW = b / a;
if (PTW >= 0.50) return 4;
if (PTW > 0 && PTW < 0.50) return 1 + (6 * PTW);
return 0;', null),
  ('LAMTEK_S1_0028', 'S1', 28, 'PI_S1_25', 25, 'V. Mahasiswa dan Luaran Mahasiswa', null, null, 'Publikasi ilmiah mahasiswa', 'Publikasi ilmiah mahasiswa, yang dihasilkan secara mandiri atau bersama DTPS, dengan judul yang relevan dengan bidang program studi dalam 3 tahun terakhir.', null, '5d1|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=673209667#gid=673209667', 'Jika RI > a dan RN > b. maka Skor = 4.
Faktor: a = 0,01 ,b = 0,1 , c = 0,5.
RI = (NA4 + NB3) / NM,
RN = (NA2 + NA3 + NB2) / NM,
RW = (NA1 + NB1) / NM.
NA1 = Jumlah publikasi mahasiswa di jurnal nasional tidak terakreditasi. 
NA2 = Jumlah publikasi mahasiswa di jurnal nasional terakreditasi.
NA3 = Jumlah publikasi mahasiswa di jurnal internasional.
NA4 = Jumlah publikasi mahasiswa di jurnal internasional bereputasi.
NB1 = Jumlah publikasi mahasiswa di prosiding di seminar nasional/wilayah.
NB2 = Jumlah publikasi mahasiswa di prosiding tidak terindeks di seminar internasional
NB3 = Jumlah publikasi mahasiswa di prosiding terindeks Scopus / WoS di seminar internasional. 
NM = Jumlah mahasiswa pada saat TS.
A = RI/a;
B = RN/b;
C = RW/c.
Jika RI ≥ a dan RN < b, maka RI = a. Jika RI < a dan RN ≥ b, maka RN = b. Jika RW ≥ c , maka RW = c.        

', false, false, 'Kuantitatif', 3.752857142857143, '=24.87/7+0.2', array['NA1', 'NA2', 'NA3', 'NA4', 'NB1', 'NB2', 'NB3', 'NB4', 'NM']::text[], 'let {NA1, NA2, NA3, NA4, NB1, NB2, NB3, NB4, NM} = variabel;
if (NM === 0 || !NM) return 0;

const a = 0.01, b = 0.1, c = 0.5;
let RI = (NA4 + NB3) / NM;
let RN = (NA2 + NA3 + NB2) / NM;
let RW = (NA1 + NB1) / NM;

if (RI >= a && RN >= b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S1_0029', 'S1', 29, 'PM_S1_26', 26, 'V. Mahasiswa dan Luaran Mahasiswa', null, null, 'Publikasi ilmiah mahasiswa', 'Luaran penelitian dan PkM yang dihasilkan mahasiswa untuk mendukung visi UPPS dan Visi Keilmuan Program Studi, baik secara mandiri atau bersama DTPS dalam 3 tahun terakhir.', null, '5d3-1|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=874557897#gid=874557897, 5d3-2|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1922959244#gid=1922959244, 5d3-3|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1720147660#gid=1720147660, 5d3-4|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=2089023508#gid=2089023508', 'Jika NLP ≥ 10, maka Skor 4.
NLP = ((3 x NPaten) + 2 x (NTTG + NBC) + NHKI))
NPaten = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Paten, Paten Sederhana). 
NTTG = Jumlah luaran penelitian/PkM dalam bentuk Teknologi Tepat Guna, Produk.
NBC = Jumlah  luaran penelitian/PkM yang diterbitkan dalam bentuk Buku ber-ISBN, Book Chapter. 
NHKI = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Pencatatan Ciptaan).                          ', false, false, 'Kuantitatif', 3.752857142857143, '=24.87/7+0.2', array['NPaten', 'NTTG', 'NBC', 'NHKI']::text[], 'let {NPaten, NTTG, NBC, NHKI} = variabel;
let NLP = (3 * NPaten) + (2 * (NTTG + NBC)) + NHKI;
return NLP >= 10 ? 4 : (2 + (0.2 * NLP));', null),
  ('LAMTEK_S1_0030', 'S1', 30, 'WT_S1_27', 27, 'V. Mahasiswa dan Luaran Mahasiswa', null, null, 'Waktu tunggu', 'Waktu tunggu. WT = waktu tunggu lulusan untuk mendapatkan pekerjaan atau berkarya pertama dalam 2 tahun, mulai TS-2 s/d TS-1.', null, '5e1|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1986145145#gid=1986145145', 'Jika WT ≤ 3 bulan, maka Skor = 4. Persentase responden lulusan minimal 30%.', true, false, 'Kuantitatif', 3.752857142857143, '=24.87/7+0.2', array['WT']::text[], 'let {WT} = variabel;
if (WT <= 3) return 4;
if (WT > 3 && WT <= 18) return (23 - WT) / 5;
return 0;', null),
  ('LAMTEK_S1_0031', 'S1', 31, 'BK_S1_28', 28, 'V. Mahasiswa dan Luaran Mahasiswa', null, null, 'Kesesuaian bidang kerja', 'Kesesuaian bidang kerja. KBK = Kesesuaian bidang kerja lulusan saat mendapatkan pekerjaan pertama dalam 2 tahun, mulai TS-2 s.d. TS-1.', null, '5e2|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1023342366#gid=1023342366', 'Jika KBK ≥ 60% , maka Skor = 4. Persentase responden lulusan minimal 30%', true, false, 'Kuantitatif', 3.752857142857143, '=24.87/7+0.2', array['KBK']::text[], 'let {KBK} = variabel;
let val = KBK > 1 ? (KBK / 100) : KBK;
return val >= 0.60 ? 4 : ((20 * val) / 3);', null),
  ('LAMTEK_S1_0032', 'S1', 32, 'SP_S1_29', 29, 'VI. Sistem Penjaminan Mutu', null, null, 'Keberadaan unit penjaminan mutu dan komitmen pimpinan', 'I. Keberadaan unit penjaminan mutu UPPS dan komitmen pimpinan dengan keberadaan 4 aspek:
(1) Dokumen legal pembentukan unsur pelaksana penjaminan mutu;
(2) Dokumen legal bahwa auditor bersifat independen;
(3) Dokumen pelaksanaan audit mutu internal;
(4)Dokumen Rapat Tinjauan Manajemen (RTM).', 'I', null, 'UPPS memiliki aspek nomor (1) sampai dengan nomor (4).', false, false, 'Kualitatif', 6.34, '=15.35/5*2+0.2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S1_0033', 'S1', 33, 'SP_S1_29', 29, 'VI. Sistem Penjaminan Mutu', null, null, 'Ketersediaan perangkat SPMI dan pengakuan mutu eksternal', 'II. Ketersediaan perangkat SPMI yang minimal mencakup: 1. Kebijakan SPMI; 2. Pedoman penerapan siklus PPEPP standar pendidikan tinggi dalam SPMI; 3. Standar dan/atau kriteria, norma, acuan mutu penyelenggaraan pendidikan dan pengelolaan perguruan tinggi; dan 4. Tata cara pendokumentasian implementasi SPMI, serta sistem penjaminan mutu memiliki pengakuan mutu dari lembaga audit eksternal, lembaga akreditasi, dan lembaga sertifikasi.', 'II', '6a|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1704936208#gid=1704936208', 'UPPS memiliki perangkat SPMI yang minimal mencakup: 1. Kebijakan SPMI; 2. Pedoman penerapan siklus PPEPP standar pendidikan tinggi dalam SPMI; 3. Standar dan/atau kriteria, norma, acuan mutu penyelenggaraan pendidikan dan pengelolaan perguruan tinggi; dan 4. Tata cara pendokumentasian implementasi SPMI yang lengkap dan dikembangkan secara berkelanjutan serta memiliki pengakuan mutu internasional.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S1_0034', 'S1', 34, 'IK_S1_30', 30, 'VI. Sistem Penjaminan Mutu', null, null, 'Indikator Kinerja Tambahan (IKT)', 'IKT disusun sesuai dengan unsur:
(1) Tujuan strategis organisasi;
(2) Memberikan dampak positif dan terukur;
(3) Menunjukkan daya saing internasional;
(4) Telah diukur dan dianalisis untuk perbaikan UPPS dan Program studi.', null, null, 'Memenuhi  unsur (1), (2), (3), dan (4)  IKT.', false, false, 'Kualitatif', 3.27, '=15.35/5+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0035', 'S1', 35, 'SM_S1_31', 31, 'VI. Sistem Penjaminan Mutu', null, null, 'Keterlaksanaan Penjaminan Mutu dan Audit Mutu Internal ', 'Keterlaksanaan Sistem Penjaminan Mutu Internal (SPMI) yang memenuhi aspek berikut:
(1) Tersedianya dokumen IKU dan IKT Pendidikan, Penelitian dan PkM;
(2)Terlaksananya siklus penjaminan mutu (siklus PPEPP);
(3) Bukti sahih efektivitas pelaksanaan penjaminan mutu; (4)Tersedianya bukti peningkatan standar.', null, '6b|https://docs.google.com/spreadsheets/d/1ZrgoCM1ua2IUtO6csNO1o6wyGjYFn4p86Q5C-Sk5Wpg/edit?gid=1163300341#gid=1163300341', 'UPPS dan PS telah melaksanakan SPMI yang memenuhi 4 aspek.', true, false, 'Kualitatif', 3.27, '=15.35/5+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0036', 'S1', 36, 'AK_S1_32', 32, 'VI. Sistem Penjaminan Mutu', null, null, 'Evaluasi Capaian Kinerja', 'Analisis ketercapaian atau ketidaktercapaian kinerja UPPS pada budaya, relevansi, akuntabilitas, dan diferensiasi misi yang memenuhi aspek:
 (1) Penggunaan metode yang tepat dalam mengukur kinerja;
 (2) Evaluasi indikator yang tidak tercapai dengan mencari akar masalah dan faktor pendukung ketercapaian;
 (3) Dilakukan proses tinjauan rutin hasil pengukuran kinerja;
 (4) Hasil pengukuran kinerja', null, null, 'Memenuhi keempat aspek evaluasi capaian kinerja.', false, false, 'Kualitatif', 3.27, '=15.35/5+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0037', 'S1', 37, 'KA_S1_33', 33, 'Program Pengembangan Berkelanjutan', null, null, 'Analisis SWOT', 'Ketepatan analisis SWOT', null, null, 'UPPS melakukan analisis SWOT memenuhi aspek-aspek sebagai berikut:
(1) Melakukan identifikasi kekuatan atau faktor pendorong, kelemahan atau faktor penghambat,peluang dan ancaman yang dihadapi UPPS dilakukan secara tepat;
(2) Memiliki keterkaitan dengan hasil analisis capaian kinerja;
(3) Merumuskan strategi pengembangan UPPS yang bersesuaian; dan
(4) Menghasilkan program- program pengembangan alternatif yang tepat.', false, false, 'Kualitatif', 2.6233333333333335, '=7.27/3+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0038', 'S1', 38, 'KD_S1_34', 34, 'Program Pengembangan Berkelanjutan', null, null, 'Tujuan Strategis Pengembangan', 'Ketepatan di dalam menetapkan tujuan strategis pengembangan.', null, null, 'UPPS menetapkan tujuan strategis pengembangan berdasarkan hasil analisis SWOT yang mempertimbangkan:
(1) Rencana aksi pimpinan dan kemampuan sumber daya UPPS;
(2) Kebutuhan jangka pendek dan jangka menengah UPPS;
(3) Tujuan dan rencana strategis UPPS yang berlaku;
(4) Aspirasi dari pemangku kepentingan internal dan eksternal; serta
(5) Program yang menjamin keberlanjutan.', false, false, 'Kualitatif', 2.6233333333333335, '=7.27/3+0.2', '{}'::text[], null, null),
  ('LAMTEK_S1_0039', 'S1', 39, 'PP_S1_35', 35, 'Program Pengembangan Berkelanjutan', null, null, 'Program Pengembangan Berkelanjutan', 'UPPS memiliki kebijakan, ketersediaan sumber daya, kemampuan melaksanakan, dan kerealistikan program pengembangan berkelanjutan.', null, null, 'UPPS memiliki kebijakan dan upaya yang diturunkan ke dalam berbagai peraturan untuk menjamin keberlanjutan program yang mencakup:
(1) Alokasi sumber daya;
(2) Kemampuan melaksanakan program pengembangan;
(3) Rencana penjaminan mutu yang berkelanjutan; dan
(4) Keberadaan dukungan pemangku kepentingan eksternal.', false, false, 'Kualitatif', 2.6233333333333335, '=7.27/3+0.2', '{}'::text[], null, null)
on conflict (id) do update set jenjang = excluded.jenjang, urutan = excluded.urutan, id_kriteria = excluded.id_kriteria, no = excluded.no, kelompok = excluded.kelompok, bagian = excluded.bagian, sub_bagian = excluded.sub_bagian, kriteria = excluded.kriteria, indikator = excluded.indikator, simbol = excluded.simbol, referensi = excluded.referensi, deskripsi_skor_4 = excluded.deskripsi_skor_4, syarat_unggul = excluded.syarat_unggul, tipe = excluded.tipe, bobot = excluded.bobot, bobot_rumus = excluded.bobot_rumus, var_kuantitatif = excluded.var_kuantitatif, rumus_indikator = excluded.rumus_indikator, rumus_kriteria = excluded.rumus_kriteria;

-- LAMTEK_Magister → akurasi.lamtek jenjang S2: 68 indikator
insert into akurasi.lamtek (id, jenjang, urutan, id_kriteria, no, kelompok, bagian, sub_bagian, kriteria, indikator, simbol, referensi, deskripsi_skor_4, syarat_unggul, prioritas, tipe, bobot, bobot_rumus, var_kuantitatif, rumus_indikator, rumus_kriteria) values
  ('LAMTEK_S2_0001', 'S2', 1, 'VM_S2_01', 1, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Kekhasan VMTS ', 'Pernyataan VMTS yang unik dan spesifik sebagai identitas PT, UPPS, dan visi keilmuan program studi sebagai keunggulan kompetitif yang didukung dengan renstra dan kurikulum yang memadai.', null, '1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1418653118#gid=1418653118', 'VMTS UPPS dan visi keilmuan prodi dengan mempertimbangkan:  
(1) Linearitas visi PT yang diturunkan ke VMTS UPPS sebagai identitas UPPS;  
(2) Kesesuaian VMTS UPPS dengan renstra;  
(3) Kesesuaian visi keilmuan program studi dengan kurikulum;  
(4) Tinjau ulang VMTS UPPS dan visi keilmuan prodi secara periodik. ', false, false, 'Kualitatif', 0.6133333333333334, '=1.84/counta($D$2:$D$4)', '{}'::text[], null, null),
  ('LAMTEK_S2_0002', 'S2', 2, 'MK_S2_02', 2, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Mekanisme penyusunan VMTS', 'Mekanisme dan keterlibatan pemangku kepentingan dalam penyusunan VMTS UPPS dan tujuan utama yang ingin dicapai dalam penyusunan visi keilmuan Program Studi  dengan mempertimbangkan kebutuhan masyarakat dan tantangan global. ', null, null, 'Mekanisme dalam penyusunan dan penetapan VMTS dengan mempertimbangkan aspek:  
(1) Keterlibatan pemangku kepentingan internal yang terdiri dari dosen, mahasiswa, dan tenaga kependidikan;  
(2) Pemangku kepentingan eksternal yang terdiri dari lulusan, pengguna lulusan, dan pakar. ', false, false, 'Kualitatif', 0.6133333333333334, '=1.84/counta($D$2:$D$4)', '{}'::text[], null, null),
  ('LAMTEK_S2_0003', 'S2', 3, 'PH_S2_03', 3, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Tingkat pemahaman dan pencapaian VMTS', 'Tingkat pemahaman dan pencapaian VMTS UPPS dan visi keilmuan Program Studi oleh seluruh pemangku kepentingan internal dan eksternal serta pencapaian konkret  jangka pendek dan jangka menengah yang telah ditetapkan dalam VMTS UPPS dan Visi Keilmuan Program Studi.', null, null, 'Tingkat pemahaman dan pencapaian VMTS UPPS dan Visi Keilmuan Program Studi yang mencakup:
(1) Sosialisasi VMTS UPPS dan Visi Keilmuan Program Studi ke seluruh pemangku kepentingan;
(2) Tingkat pemahaman VMTS UPPS dan Visi Keilmuan Program Studi para pemangku kepentingan internal dan eksternal;
(3) Pencapaian konkret jangka pendek dan menengah VMTS UPPS dan Visi Keilmuan Program Studi;
(4) VMTS UPPS dan Visi Keilmuan Program Studi berdampak, berkelanjutan, dan berorientasi pada masa depan.', false, false, 'Kualitatif', 0.6133333333333334, '=1.84/counta($D$2:$D$4)', '{}'::text[], null, null),
  ('LAMTEK_S2_0004', 'S2', 4, 'PM_S2_04', 4, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Sistem tata pamong', 'I. Kelengkapan struktur organisasi dan kebijakan operasional yang berpedoman pada statuta Perguruan Tinggi yang digunakan.', 'I', null, 'Sistem tata pamong UPPS yang mencakup:
(1) Tersedianya statuta Perguruan Tinggi yang mengatur struktur organisasi dan kebijakan operasional;
(2) Tersedianya kewenangan dan tugas yang dijalankan secara efektif;
(3) Bukti sahih pelaksanaan struktur organisasi dan kebijakan operasional;
(4) Aras kewenangan organ pokok dijalankan secara efektif untuk mendukung perkembangan jangka panjang.', true, false, 'Kualitatif', 1.4145454545454546, '=7.78/counta($D$5:$D$15)*2', '{}'::text[], null, '((I * 2) + (II)) / 3 '),
  ('LAMTEK_S2_0005', 'S2', 5, 'PM_S2_04', 4, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Sistem tata pamong', 'II. Perwujudan Good University Governance mengacu pada sistem tata kelola yang efektif, transparan, dan akuntabel.', 'II', null, 'UPPS dikelola secara efektif, transparan dan akuntabel dalam mendukung kualitas akademik, menciptakan lingkungan yang kondusif, dan memaksimalkan dampak positif bagi seluruh pemangku kepentingan internal dan eksternal.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '((I * 2) + (II)) / 3 '),
  ('LAMTEK_S2_0006', 'S2', 6, 'KM_S2_05', 5, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Komitmen pimpinan dan kemampuan manajerial', 'I. Pimpinan UPPS memiliki komitmen pada:
(1) Visi dan tujuan organisasi;
(2) Integritas dan transparansi;
(3) Pengembangan sumber daya.', 'I', null, 'Pimpinan UPPS memiliki komitmen pada butir (1), (2), dan (3).', true, false, 'Kualitatif', 1.4145454545454546, '=7.78/counta($D$5:$D$15)*2', '{}'::text[], null, '(I + (2 * II)) / 3 '),
  ('LAMTEK_S2_0007', 'S2', 7, 'KM_S2_05', 5, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Komitmen pimpinan dan kemampuan manajerial', 'II. Kemampuan manajerial pimpinan UPPS', 'II', null, 'Pimpinan UPPS memiliki kemampuan dalam:
(1) Kepemimpinan;
(2) Pengambilan keputusan;
(3) Manajemen konflik yang memberikan dampak positif bagi organisasi;
(4) Menyediakan sumber daya, fasilitas, dan PBJJ yang memadai di tempat yang terjangkau oleh mahasiswa.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II)) / 3 '),
  ('LAMTEK_S2_0008', 'S2', 8, 'KR_S2_06', 6, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.2 Kerja Sama', 'Relevansi dan Tingkat Kerja Sama', 'I. Relevansi kerja sama pendidikan, penelitian, dan PkM dengan Visi UPPS serta Visi Keilmuan Program Studi.', 'I', '2a1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1881579406#gid=1881579406, 2a2|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=305490691#gid=305490691, 2a3|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=844429386#gid=844429386', 'Jika RK ≥ 4, maka skor 4.
RK = ( N1 + N2 + N3) / NDTPS.
N1 = Jumlah kerja sama pendidikan. 
N2 = Jumlah kerja sama penelitian. 
N3 = Jumlah kerja sama PkM.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, true, 'Kuantitatif', 1.4145454545454546, '=7.78/counta($D$5:$D$15)*2', array['N1', 'N2', 'N3', 'NDTPS']::text[], 'let {N1, N2, N3, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let RK = (N1 + N2 + N3) / NDTPS;
return RK >= 4 ? 4 : RK;', '((I) + (2 * II)) / 3'),
  ('LAMTEK_S2_0009', 'S2', 9, 'KR_S2_06', 6, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.2 Kerja Sama', 'Relevansi dan Tingkat Kerja Sama', 'II. Kerja sama tingkat internasional, nasional, wilayah/lokal yang relevan dengan program studi dan dikelola oleh UPPS dalam 3 tahun terakhir.', 'II', '2a1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1881579406#gid=1881579406, 2a2|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=305490691#gid=305490691, 2a3|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=844429386#gid=844429386', 'Jika NI > a dan NN > b, maka Skor = 4
NI = Jumlah kerja sama tingkat internasional. 
NN = Jumlah kerja sama tingkat nasional. 
NW = Jumlah kerja sama tingkat wilayah/lokal.', false, false, 'Kuantitatif', null, null, array['NI', 'NN', 'NW']::text[], 'let {NI, NN, NW} = variabel;
const a = 2, b = 6, c = 8;

if (NI >= a && NN >= b) return 4;

if (NI >= a && NN < b) NI = a;
if (NI < a && NN >= b) NN = b;
if (NW >= c) NW = c;

let A = NI / a;
let B = NN / b;
let C = NW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', '((I) + (2 * II)) / 3'),
  ('LAMTEK_S2_0010', 'S2', 10, 'PK_S2_07', 7, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.2 Kerja Sama', 'Pelaksanaan kerja sama', 'UPPS memiliki bukti yang sahih terkait kerja sama yang telah memenuhi 3 aspek berikut:
(1) Memberikan manfaat bagi program studi dalam pemenuhan proses pembelajaran, penelitian, PkM;
(2) Memberikan peningkatan kinerja tridharma dan fasilitas pendukung program studi; dan
(3) Memberikan kepuasan kepada mitra industri dan mitra kerja sama lainnya.', null, null, 'UPPS memiliki bukti yang sahih terkait kerja sama yang ada telah memenuhi 3 aspek.
', false, false, 'Kualitatif', 0.7072727272727273, '=7.78/counta($D$5:$D$15)', '{}'::text[], null, null),
  ('LAMTEK_S2_0011', 'S2', 11, 'PL_S2_08', 8, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Pengelolaan keuangan', 'UPPS memiliki praktik pengelolaan sumber daya keuangan secara efektif dan efisien.
', null, null, 'UPPS memiliki bukti sahih pelaksanaan pengelolaan keuangan yang mengacu pada aspek transparansi, kepatuhan terhadap regulasi, efisiensi dan efektivitas, pengelolaan risiko serta audit internal dan eksternal.
', false, false, 'Kualitatif', 0.7072727272727273, '=7.78/counta($D$5:$D$15)', '{}'::text[], null, null),
  ('LAMTEK_S2_0012', 'S2', 12, 'BD_S2_09', 9, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Biaya operasional pendidikan (BOP).', null, '2b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=934001488#gid=934001488', 'Jika BOP ≥ 28.000.000, maka Skor 4. 
BOP = Rata-rata dana operasional pendidikan/mahasiswa/ tahun dalam 3 tahun terakhir (dalam rupiah penuh).', false, false, 'Kuantitatif', 0.7072727272727273, '=7.78/counta($D$5:$D$15)', array['BOP']::text[], 'let {BOP} = variabel;
return BOP >= 28000000 ? 4 : (BOP / 7000000);', null),
  ('LAMTEK_S2_0013', 'S2', 13, 'DP_S2_10', 10, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Dana Penelitian DTPS (DPD).', null, '2b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=934001488#gid=934001488', 'Jika DPD ≥ 20.000.000 , maka skor 4. 
DPD = Rata-rata dana penelitian DTPS / tahun dalam 3 tahun terakhir (dalam rupiah penuh).', false, false, 'Kuantitatif', 0.7072727272727273, '=7.78/counta($D$5:$D$15)', array['DPD']::text[], 'let {DPD} = variabel;
return DPD >= 20000000 ? 4 : ((2 * DPD) / 10000000);', null),
  ('LAMTEK_S2_0014', 'S2', 14, 'DM_S2_11', 11, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Dana PkM (DPkMD).', null, '2b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=934001488#gid=934001488', 'Jika DPkMD ≥ 5.000.000 , maka Skor 4.
DPkMD = Rata-rata dana PkM DTPS / tahun dalam 3 tahun terakhir (dalam rupiah penuh).                          ', false, false, 'Kuantitatif', 0.7072727272727273, '=7.78/counta($D$5:$D$15)', array['DPkMD']::text[], 'let {DPkMD} = variabel;
return DPkMD >= 5000000 ? 4 : ((4 * DPkMD) / 5000000);', null),
  ('LAMTEK_S2_0015', 'S2', 15, 'PT_S2_12', 12, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Pemutakhiran kurikulum', 'Keterlibatan pemangku kepentingan dalam proses evaluasi dan pemutakhiran kurikulum.', null, null, 'Evaluasi dan pemutakhiran kurikulum secara berkala tiap 2 s.d.3 tahun yang melibatkan pemangku kepentingan internal dan eksternal, serta direview oleh pakar bidang ilmu program studi serta  sesuai perkembangan iptek dan kebutuhan pengguna.', true, false, 'Kualitatif', 1.123, '=22.46/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S2_0016', 'S2', 16, 'PF_S2_13', 13, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Profil lulusan dan CPL', 'I. Profil lulusan yang ditetapkan oleh Program Studi.', 'I', null, 'Program Studi menetapkan profil lulusan dengan mempertimbangkan visi UPPS dan visi keilmuan program studi, kebutuhan pengguna, sumber daya yang dimiliki, serta kepentingan lokal, nasional, dan global.', true, false, 'Kualitatif', 2.246, '=22.46/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0017', 'S2', 17, 'PF_S2_13', 13, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Profil lulusan dan CPL', 'II. Kesesuaian Profil lulusan dengan capaian pembelajaran (CPL)', 'II', null, 'CPL diturunkan dari profil lulusan yang mencakup:
(1) Kesesuaian dengan kebutuhan pengguna;
(2) Mengikuti perkembangan iptek dan industri;
(3) Memiliki kompetensi dalam menghadapi persaingan global;
(4) Dilakukan pengukuran dan ditinjau secara rutin.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0018', 'S2', 18, 'KT_S2_14', 14, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kesesuaian dan tinjauan CPL', 'I. Kesesuaian CPL dengan standar kompetensi lulusan yang  mencakup: (1) Konsep  rekayasa terapan yang spesifik dengan disiplin ilmu terkait; (2) kemampuan teknis dan kemampuan beradaptasi dengan standar keteknikan dan Teknologi Baru; (3) Keterampilan komunikasi dan kemampuan kerja tim; (4) kepatuhan terhadap etika profesi.', 'I', null, 'Memenuhi ke empat cakupan', false, false, 'Kualitatif', 2.246, '=22.46/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0019', 'S2', 19, 'KT_S2_14', 14, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kesesuaian dan tinjauan CPL', 'II. Proses tinjauan rutin CPL.', 'II', null, 'Proses tinjauan rutin terhadap pencapaian pembelajaran program dilakukan secara berkala sesuai dengan prosedur yang telah ditetapkan dengan melibatkan pemangku kepentingan internal dan eksternal.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0020', 'S2', 20, 'MR_S2_15', 15, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kualitas input mahasiswa', 'I. Metode rekrutmen dan sistem seleksi.', 'I', null, 'UPPS memiliki dokumen tentang sistem penerimaan mahasiswa baru yang lengkap, mencakup: kebijakan seleksi, kriteria seleksi, sistem pengambilan keputusan, dan prosedur penerimaan, yang dilaksanakan secara konsisten.', false, false, 'Kualitatif', 3.3689999999999998, '=22.46/counta($D$16:$D$35)*3', '{}'::text[], null, '(I + (2 * II) + (2 * III)) / 5'),
  ('LAMTEK_S2_0021', 'S2', 21, 'MR_S2_15', 15, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kualitas input mahasiswa', 'II. Kriteria penerimaan mahasiswa.', 'II', null, 'Persyaratan penerimaan mahasiswa sangat tinggi, ditunjukkan oleh syarat: IPK ≥ 3,00, TPA ≥ 475 (skala 1 - 700) , dan TOEFL ≥ 475 (skala 1 - 677).', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II) + (2 * III)) / 5'),
  ('LAMTEK_S2_0022', 'S2', 22, 'MR_S2_15', 15, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kualitas input mahasiswa', 'III. Proses seleksi.', 'III', null, 'Proses seleksi menggunakan ujian tertulis dan wawancara untuk mengetahui kemampuan intelektual dan motivasi calon mahasiswa.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II) + (2 * III)) / 5'),
  ('LAMTEK_S2_0023', 'S2', 23, 'RP_S2_16', 16, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Rencana proses pembelajaran (RPS)', 'I. Ketersediaan dan kelengkapan dokumen RPS yang terdiri dari:
1. Nama program studi, nama dan kode mata kuliah, semester, sks, nama dosen pengampu;
2. Capaian pembelajaran lulusan yang dibebankan pada capaian pembelajaran mata kuliah;
3. Kemampuan akhir yang direncanakan pada tiap tahap pembelajaran untuk memenuhi capaian pembelajaran lulusan;
4. Bahan kajian yang terkait dengan kemampuan yang akan dicapai;
5. Metode pembelajaran;
6. Waktu yang disediakan untuk mencapai kemampuan pada tiap tahap pembelajaran;
7. Pengalaman belajar mahasiswa yang diwujudkan dalam deskripsi tugas yang harus dikerjakan oleh mahasiswa selama satu semester;
8. Kriteria, indikator, dan bobot penilaian; dan
9. Daftar referensi yang digunakan.', 'I', '3a1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1725885147#gid=1725885147', 'Dokumen RPS mencakup sembilan (9) komponen yang dapat diakses oleh mahasiswa dan dilaksanakan secara konsisten.', false, false, 'Kualitatif', 2.246, '=22.46/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + (2 * II)) / 3'),
  ('LAMTEK_S2_0024', 'S2', 24, 'RP_S2_16', 16, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Rencana proses pembelajaran (RPS)', 'II. Proses tinjauan rutin RPS.', 'II', null, 'Proses tinjauan rutin terhadap RPS dilakukan secara berkala untuk memastikan relevansi, kesesuaian dengan CPL dan perkembangan keilmuan terbaru yang mencakup:
(1) Analisis CPL;
(2) Evaluasi kesesuaian materi dan metode pembelajaran;
(3) Peninjauan metode penilaian;
(4) Penyesuaian kurikulum dan pembaruan materi.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II)) / 3'),
  ('LAMTEK_S2_0025', 'S2', 25, 'PP_S2_17', 17, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Proses pembelajaran', 'I. Proses pembelajaran untuk memastikan efektivitas, kualitas, dan keberhasilan pencapaian CPL.', 'I', null, 'Proses pembelajaran yang efektif dalam mencapai CPL dengan mempertimbangkan:
(1) Metode pembelajaran;
(2) Media dan sumber belajar;
(3) Interaksi dosen dan mahasiswa; dan
(4) Peningkatan daya analisis kritis.', true, false, 'Kualitatif', 2.246, '=22.46/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0026', 'S2', 26, 'PP_S2_17', 17, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Proses pembelajaran', 'II. Tinjauan rutin proses pembelajaran.', 'II', null, 'Terdapat bukti sahih adanya sistem dan pelaksanaan pemantauan proses pembelajaran yang dilakukan secara berkala untuk memastikan kesesuaian dengan RPS. Pelaksanaan pemantauan proses pembelajaran mencakup:
(1) Peninjauan kesesuaian dengan RPS;
(2) Evaluasi metode pembelajaran;
(3) Identifikasi peluang perbaikan; dan
(4) Tindakan perbaikan', true, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0027', 'S2', 27, 'IP_S2_18', 18, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Integrasi penelitian dan PkM dalam pembelajaran', 'Hasil Penelitian dan Pengabdian kepada Masyarakat (PkM) dalam pembelajaran.', null, '3a3|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2062260522#gid=2062260522', 'Hasil Penelitian dan Pengabdian kepada Masyarakat (PkM) dalam pembelajaran mencakup:
(1) Memiliki relevansi dengan CPL;
(2) Mendukung keunggulan kompetitif UPPS dan PS;
(3) Mengandung kebaruan ilmiah; dan
(4) Mengandung dampak sosial yang positif.', false, false, 'Kualitatif', 1.123, '=22.46/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S2_0028', 'S2', 28, 'SA_S2_19', 19, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Suasana akademik', 'I. Pengelolaan suasana akademik', 'I', null, 'Tersedianya kebijakan, program dan fasilitas serta dilakukan evaluasi secara berkala dalam menciptakan atmosfer yang kondusif bagi pembelajaran dan pengembangan ilmu pengetahuan', false, false, 'Kualitatif', 2.246, '=22.46/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0029', 'S2', 29, 'SA_S2_19', 19, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Suasana akademik', 'II. Integritas dan kebebasan ilmiah: Kebebasan akademik, mimbar akademik dan otonomi keilmuan', 'II', null, 'Terlaksananya kebebasan akademik, mimbar akademik dan otonomi keilmuan yang terjadwal setiap satu bulan sampai dengan dua bulan.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0030', 'S2', 30, 'PL_S2_20', 20, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.2. Penelitian', 'Penelitian', 'Kesesuaian penelitian dalam mendukung VMTS UPPS dan visi keilmuan program studi yang mencakup unsur-unsur sebagai berikut: (1) UPPS memiliki peta jalan penelitian yang yang mendukung VMTS UPPS dan visi keilmuan program studi: (2) Peta jalan memayungi tema penelitian dosen dan mahasiswa dalam mendukung pengembangan kapasitas dosen dan mahasiswa; (3) Melakukan evaluasi secara berkala untuk memastikan keselarasan dengan visi;  (4) memberikan dampak positif bagi masyarakat.', null, null, 'Memenuhi empat unsur kesesuaian penelitian.', false, false, 'Kualitatif', 1.123, '=22.46/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S2_0031', 'S2', 31, 'PD_S2_21', 21, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.2. Penelitian', 'Penelitian', 'Penelitian DTPS yang sesuai dengan peta jalan penelitian dan pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.', null, null, 'Jika PPDMhs ≥ 75%, maka Skor = 4
PPDMhs = (NPMhs / NPD) x 100%
NPMhs = Jumlah judul penelitian DTPS yang dalam pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.
NPD = Jumlah judul penelitian DTPS dalam 3 tahun terakhir.           
', false, false, 'Kuantitatif', 1.123, '=22.46/counta($D$16:$D$35)', array['NPMhs', 'NPD']::text[], 'let {NPMhs, NPD} = variabel;
if (NPD === 0 || !NPD) return 0;

let PPDMhs = NPMhs / NPD;
return PPDMhs >= 0.75 ? 4 : 1 + (4 * PPDMhs);', null),
  ('LAMTEK_S2_0032', 'S2', 32, 'PS_S2_22', 22, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.2. Penelitian', 'Penelitian', 'Penelitian DTPS yang menjadi rujukan tema tesis/disertasi mahasiswa program studi dalam 3 tahun terakhir.', null, '3b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1216682079#gid=1216682079, 6h2|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1879145473#gid=1879145473', 'Jika PPTM ≥ 25%, maka Skor = 4.
PPTM = (NTM / NPD) x 100%.
NTM = Jumlah judul penelitian DTPS yang menjadi rujukan tema tesis/disertasi mahasiswa program studi dalam 3 tahun terakhir.
NPD = Jumlah judul penelitian DTPS dalam 3 tahun terakhir. dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.             
', false, false, 'Kuantitatif', 1.123, '=22.46/counta($D$16:$D$35)', array['NTM', 'NPD']::text[], 'let {NTM, NPD} = variabel;
if (NPD === 0 || !NPD) return 0;

let PPTM = NTM / NPD;
return PPTM >= 0.25 ? 4 : 1 + (12 * PPTM);', null),
  ('LAMTEK_S2_0033', 'S2', 33, 'PK_S2_23', 23, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.3. Pengabdian kepada Masyarakat (PkM)', 'PkM', 'Kesesuaian PkM dalam mendukung VMTS UPPS dan visi keilmuan program studi yang mencakup unsur-unsur sebagai berikut:
(1) UPPS memiliki peta jalan PkM yang yang mendukung VMTS UPPS dan visi keilmuan program studi;
(2) Peta jalan yang memayungi tema PkM dosen dan mahasiswa dalam mendukung pengembangan kapasitas dosen dan mahasiswa;
(3) Melakukan evaluasi secara berkala untuk memastikan keselarasan dengan visi;
(4) memberikan dampak positif bagi masyarakat.

', null, null, 'Memenuhi empat unsur kesesuaian PkM', false, false, 'Kualitatif', 1.123, '=22.46/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S2_0034', 'S2', 34, 'PD_S2_24', 24, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.3. Pengabdian kepada Masyarakat (PkM)', 'PkM', 'PkM DTPS yang sesuai dengan peta jalan PkM dan pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.', null, '3c|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1800815386#gid=1800815386, 6i|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1540167401#gid=1540167401', 'Jika PKDMhs ≥ 50%, maka Skor = 4
PKDMhs = (NPKMhs / NPKD) x 100%
NPKMhs = Jumlah judul PkM DTPS yang dalam pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.
NPKD = Jumlah judul PkM DTPS dalam 3 tahun terakhir.                      ', false, false, 'Kuantitatif', 1.123, '=22.46/counta($D$16:$D$35)', array['NPKMhs', 'NPKD']::text[], 'let {NPKMhs, NPKD} = variabel;
if (NPKD === 0 || !NPKD) return 0;

let PKDMhs = NPKMhs / NPKD;
return PKDMhs >= 0.50 ? 4 : 1 + (6 * PKDMhs);', null),
  ('LAMTEK_S2_0035', 'S2', 35, 'PD_S2_25', 25, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.1. Profil Dosen dan Tenaga Kependidikan', 'Profil Dosen', 'Kecukupan Jumlah DTPS.', null, '4a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2020807742#gid=2020807742', 'Jika NDTPS ≥ 8 dan PDTT ≤ 10%, maka Skor = 4.
PDTT = (NDTT / (NDT + NDTT)) x 100%.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
NDTT = Jumlah dosen tidak tetap yang ditugaskan sebagai pengampu mata kuliah di program studi yang diakreditasi.
NDT = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah di program studi yang diakreditasi.', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NDTPS', 'NDTT', 'NDT']::text[], 'let {NDTPS, NDTT, NDT} = variabel;
if (NDTPS < 5) return 0;

let totalDosen = NDT + NDTT;
let PDTT = totalDosen > 0 ? (NDTT / totalDosen) : 0;

if (NDTPS >= 8 && PDTT <= 0.10) return 4;

if (NDTPS >= 8 && PDTT > 0.10 && PDTT <= 0.40) {
    let B = (0.40 - PDTT) / 0.30;
    return 2 + (2 * B);
}

if (NDTPS >= 5 && NDTPS < 8 && PDTT <= 0.40) {
    let A = (NDTPS - 5) / 7;
    let B = 0;
    if (PDTT <= 0.10) {
        B = (0.40 - PDTT) / 0.40;
    } else {
        B = (0.40 - PDTT) / 0.30;
    }
    return 2 + (2 * (A * B));
}

if (NDTPS >= 5 && PDTT > 0.40) return 2;

return 0;', null),
  ('LAMTEK_S2_0036', 'S2', 36, 'JA_S2_26', 26, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.1. Profil Dosen dan Tenaga Kependidikan', 'Profil Dosen', 'Jabatan akademik DTPS', null, '4a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2020807742#gid=2020807742', 'Jika NDTPS ≥ 8 dan PDTT ≤ 10%, Maka Skor = 4.
PGBLK = ((NDGB + NDLK) / NDTPS) x 100%.
NDGB = Jumlah DTPS yang memiliki jabatan akademik Guru Besar. 
NDLK = Jumlah DTPS yang memiliki jabatan akademik Lektor Kepala.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NDGB', 'NDLK', 'NDTPS']::text[], 'let {NDGB, NDLK, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let PGBLK = (NDGB + NDLK) / NDTPS;
return PGBLK >= 0.70 ? 4 : (2 + ((20 * PGBLK) / 7));', null),
  ('LAMTEK_S2_0037', 'S2', 37, 'KA_S2_27', 27, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.1. Profil Dosen dan Tenaga Kependidikan', 'Tenaga Kependidikan', 'Kualifikasi dan kecukupan laboran/teknisi/administrator sistem untuk mendukung proses pembelajaran sesuai dengan kebutuhan program studi.', null, '4b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1884230375#gid=1884230375', 'UPPS memiliki jumlah laboran/teknisi/administr ator sistem/dll yang cukup terhadap jumlah laboratorium yang digunakan program studi, kualifikasi sesuai dengan laboratorium yang menjadi tanggung jawabnya, dan > 70% bersertifikat kompetensi tertentu sesuai bidang tugasnya.', false, false, 'Kualitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', '{}'::text[], null, null),
  ('LAMTEK_S2_0038', 'S2', 38, 'BT_S2_28', 28, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Beban kerja DTPS', 'Rerata Beban Kerja (RBK) DTPS', null, '4c|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=978247501#gid=978247501', 'Jika RBK = 12 - 16 SKS, maka Skor 4.', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['RBK']::text[], 'let {RBK} = variabel;
if (RBK >= 12 && RBK <= 16) return 4;
if (RBK > 16 && RBK <= 20) return (64 - (3 * RBK)) / 4;
return 0;', null),
  ('LAMTEK_S2_0039', 'S2', 39, 'PN_S2_29', 29, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Kegiatan penelitian DTPS yang mendukung Visi UPPS dan Visi Keilmuan program studi dalam 3 tahun terakhir.', null, '3b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1216682079#gid=1216682079, 4a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2020807742#gid=2020807742', 'Jika RI > a dan RN > b, maka Skor = 4
Faktor: a = 0,07 , b = 0,5 , c = 1,5
RI = NI / 3 / NDTPS, RN = NN / 3 / NDTPS, RW = NW / 3 / NDTPS.
NI = Jumlah penelitian dengan sumber pembiayaan luar negeri dalam 3 tahun terakhir.
NN = Jumlah penelitian dengan sumber pembiayaan dalam negeri dalam 3 tahun terakhir.
NW = Jumlah penelitian dengan sumber pembiayaan PT/ mandiri dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RW/c.
Jika RI ≥ a dan RN < b, maka RI = a; Jika RI < a dan RN ≥ b, maka RN = b; Jika RW ≥ c , maka RW = c.                                
', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NI', 'NN', 'NW', 'NDTPS']::text[], 'let {NI, NN, NW, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.07, b = 0.5, c = 1.5;
let RI = (NI / 3) / NDTPS;
let RN = (NN / 3) / NDTPS;
let RW = (NW / 3) / NDTPS;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S2_0040', 'S2', 40, 'KP_S2_30', 30, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Kegiatan PkM DTPS yang mendukung Visi UPPS dan Visi Keilmuan program studi dalam 3 tahun terakhir.', null, '3c|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1800815386#gid=1800815386, 4a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2020807742#gid=2020807742', 'Jika RI > a dan RN > b, maka Skor = 4
Faktor: a = 0,07 , b = 0,5 , c = 1,5
RI = NI / 3 / NDTPS, RN = NN / 3 / NDTPS,
RW = NW / 3 / NDTPS        ,
NI = Jumlah PkM dengan sumber pembiayaan luar negeri dalam 3 tahun terakhir. NN = Jumlah PkM dengan sumber pembiayaan dalam negeri dalam 3 tahun terakhir. NW = Jumlah PkM dengan sumber pembiayaan PT/ mandiri dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RW/c,
Jika RI ≥ a dan RN < b, maka RI = a; Jika RI < a dan RN ≥ b, maka RN = b; Jika RW ≥ c , maka RW = c.                                
', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NI', 'NN', 'NW', 'NDTPS']::text[], 'let {NI, NN, NW, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.07, b = 0.5, c = 1.5;
let RI = (NI / 3) / NDTPS;
let RN = (NN / 3) / NDTPS;
let RW = (NW / 3) / NDTPS;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S2_0041', 'S2', 41, 'PI_S2_31', 31, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Publikasi ilmiah dengan tema yang mendukung visi UPPS dan visi keilmuan program studi yang dihasilkan DTPS dalam 3 tahun terakhir.', null, '4a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2020807742#gid=2020807742, 4d|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=240407962#gid=240407962', 'Jika RI > a dan RN > b, maka Skor = 4
Faktor: a = 0,5 , b= 4 , c = 4.
RI = (NA4 + NB3) / NDTPS,
RN = (NA2 + NA3 + NB2) / NDTPS ,
RW = (NA1 + NB1) / NDTPS.
NA1 = Jumlah publikasi di jurnal nasional tidak terakreditasi. 
NA2 = Jumlah publikasi di jurnal nasional terakreditasi.
NA3 = Jumlah publikasi di jurnal internasional.
NA4 = Jumlah publikasi di jurnal internasional bereputasi.
NB1 = Jumlah publikasi di prosiding di seminar nasional/wilayah. 
NB2 = Jumlah prosiding tidak terindeks di seminar internasional.
NB3 = Jumlah prosiding terindeks Scopus / WoS di seminar internasional.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RW/c.
Jika RI ≥ a dan RN < b, maka RI = a, Jika RI < a dan RN ≥ b, maka RN = b, Jika RW ≥ c , maka RW = c.', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NA1', 'NA2', 'NA3', 'NA4', 'NB1', 'NB2', 'NB3', 'NDTPS']::text[], 'let {NA1, NA2, NA3, NA4, NB1, NB2, NB3, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.5, b = 4, c = 4;
let RI = (NA4 + NB3) / NDTPS;
let RN = (NA2 + NA3 + NB2) / NDTPS;
let RW = (NA1 + NB1) / NDTPS;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S2_0042', 'S2', 42, 'LP_S2_32', 32, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Luaran penelitian dan PkM yang mendukung Visi UPPS dan Visi Keilmuan program studi yang dihasilkan DTPS dalam 3 tahun terakhir.', null, '4f-1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=145654576#gid=145654576, 4f-2|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1543550816#gid=1543550816, 4f-3|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=831795593#gid=831795593, 4f-4|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1054849619#gid=1054849619', 'Jika RLP ≥ 3 , maka Skor 4.
RLP = ((3 x NPaten) + 2 x (NTTG + NBC) + NHKI)) / NDTPS.
NPaten = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Paten, Paten Sederhana). 
NTTG = Jumlah luaran penelitian/PkM dalam bentuk Teknologi Tepat Guna, Produk
NBC = Jumlah  luaran penelitian/PkM yang diterbitkan dalam bentuk Buku ber-ISBN, Book Chapter. 
NHKI = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Pencatatan Ciptaan).
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.                               ', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NPaten', 'NTTG', 'NBC', 'NHKI', 'NDTPS']::text[], 'let {NPaten, NTTG, NBC, NHKI, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let RLP = ((3 * NPaten) + (2 * (NTTG + NBC)) + NHKI) / NDTPS;
return RLP >= 3 ? 4 : 2 + ((2 * RLP) / 3);', null),
  ('LAMTEK_S2_0043', 'S2', 43, 'PD_S2_33', 33, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Persentase DTPS yang memiliki karya ilmiah sebagai penulis pertama dan/atau penulis korespondensi dalam mendukung keunggulan kompetitif UPPS dan Program studi.', null, '4h|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1230950746#gid=1230950746', 'Jika PKDTPS ≥ 50%, maka skor 4.
PKDTPS = (NKDTPS / NDTPS) x 100%
PKDTPS = Persentase jumlah dosen yang memiliki karya ilmiah sebagai penulis pertama dan/atau penulis korespondensi di jurnal internasional bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE atau paten dalam tiga tahun terakhir.
NKDTPS = Jumlah dosen yang memiliki karya ilmiah sebagai penulis utama dan/atau penulis korespondensi di jurnal internasional bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE atau paten dalam tiga tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.                                ', true, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NKDTPS', 'NDTPS']::text[], 'let {NKDTPS, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let PKDTPS = NKDTPS / NDTPS;
return PKDTPS >= 0.50 ? 4 : 1 + (6 * PKDTPS);', null),
  ('LAMTEK_S2_0044', 'S2', 44, 'PS_S2_34', 34, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Persentase Karya ilmiah Bereputasi (PKIB) DTPS pada jurnal bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE yang disitasi dalam 3 tahun terakhir.', null, '4a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2020807742#gid=2020807742, 4i|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1184449376#gid=1184449376', 'Jika PKIB ≥ 50% , maka Skor = 4. 
PKIB = KIB / NDTPS.
KIB = Jumlah karya ilmiah DTPS pada jurnal bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE yang disitasi dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['KIB', 'NDTPS']::text[], 'let {KIB, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let PKIB = KIB / NDTPS;
return PKIB >= 0.50 ? 4 : 2 + (4 * PKIB);', null),
  ('LAMTEK_S2_0045', 'S2', 45, 'RD_S2_35', 35, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Rekognisi DTPS sesuai bidang ilmu.', null, '4a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2020807742#gid=2020807742, 4j|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1393863701#gid=1393863701', 'Jika PRDTPS ≥ 1 , maka Skor = 4.
PRDTPS = NRD / NDTPS.
NRD = Jumlah pengakuan atas prestasi/kinerja DTPS yang relevan dengan bidang keahlian dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 1.7736363636363637, '=19.51/counta($D$36:$D$46)', array['NRD', 'NDTPS']::text[], 'let {NRD, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let PRDTPS = NRD / NDTPS;
return PRDTPS >= 1 ? 4 : 2 + (2 * PRDTPS);', null),
  ('LAMTEK_S2_0046', 'S2', 46, 'SR_S2_36', 36, 'V. Sarana, Prasarana, dan Keselamatan Kesehatan Kerja dan Lingkungan (K3L)', null, null, 'Sarana dan Prasarana', 'I. Kecukupan dan mutu sarana dan prasarana untuk mendukung kegiatan akademik yang meliputi:
(1) Ketersediaan media  pembelajaran, perangkat elektronik, alat praktik laboratorium;
(2) Ketersediaan ruang mukim (residensi), ruang kerja bersama, laboratorium, dan perpustakaan;
(3) Kelayakan sarana dan prasarana; dan
(4) Kemudahan akses sarana dan prasarana.', 'I', '5a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=305028158#gid=305028158', 'Memenuhi empat unsur kecukupan serta mutu sarana dan prasarana kegiatan akademik.', false, false, 'Kualitatif', 4.433333333333334, '=6.65/counta($D$47:$D$49)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0047', 'S2', 47, 'SR_S2_36', 36, 'V. Sarana, Prasarana, dan Keselamatan Kesehatan Kerja dan Lingkungan (K3L)', null, null, 'Sarana dan Prasarana', 'II. Kecukupan dan mutu sarana dan prasarana untuk mendukung kegiatan non akademik yang meliputi:
(1) Pusat kesehatan, pusat layanan karir, pusat layanan konseling, dan fasilitas ibadah;
(2) Kelayakan sarana dan prasarana; dan
(3) Kemudahan akses sarana prasarana.', 'II', '5a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=305028158#gid=305028158', 'Memenuhi tiga unsur kecukupan serta mutu sarana dan prasarana kegiatan non akademik.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0048', 'S2', 48, 'KL_S2_37', 37, 'V. Sarana, Prasarana, dan Keselamatan Kesehatan Kerja dan Lingkungan (K3L)', null, null, 'Keselamatan Kesehatan Kerja dan Lingkungan (K3L) ', 'Keselamatan Kesehatan Kerja dan Lingkungan (K3L) yang meliputi:
(1) UPPS memiliki kebijakan dan tata kelola K3L yang mencakup komitmen untuk memenuhi peraturan K3L;
(2) Fasilitas K3L;
(3) Bukti sahih pelaksanaan K3L; dan
(4) Tinjauan secara berkala K3L dan pelaksanaannya.', null, '5b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=2080445881#gid=2080445881, 5c|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1698138843#gid=1698138843', 'Memenuhi empat unsur K3L.', false, false, 'Kualitatif', 2.216666666666667, '=6.65/counta($D$47:$D$49)', '{}'::text[], null, null),
  ('LAMTEK_S2_0049', 'S2', 49, 'MA_S2_28', 38, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Mahasiswa asing', 'Persentase Mahasiswa Asing (PMA)', null, '6a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1873348411#gid=1873348411', 'Jika PMA ≥ 1%, maka Skor = 4', false, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['PMA']::text[], 'let {PMA} = variabel;
let val = PMA > 1 ? (PMA / 100) : PMA;
return val >= 0.01 ? 4 : 2 + (200 * val);', null),
  ('LAMTEK_S2_0050', 'S2', 50, 'IP_S2_39', 39, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'IPK Lulusan', 'IPK lulusan. RIPK = Rata-rata IPK lulusan dalam 3 tahun terakhir.', null, '6b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1368131020#gid=1368131020', 'Jika RIPK ≥ 3,50, maka Skor = 4', false, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['RIPK']::text[], 'let {RIPK} = variabel;
if (RIPK >= 3.50) return 4;
if (RIPK >= 3.00 && RIPK < 3.50) return (4 * RIPK) - 10;
return 0;', null),
  ('LAMTEK_S2_0051', 'S2', 51, 'PA_S2_40', 40, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Prestasi akademik mahasiswa', 'Prestasi mahasiswa di bidang akademik dalam 3 tahun terakhir.', null, '6a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1873348411#gid=1873348411, 6c1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1224764046#gid=1224764046', 'Jika RI > a dan RN > b, maka Skor = 4.
Faktor: a = 0,2% , b = 2% , c = 4%.
RI = NI / NM. RN = NN / NM. RW = NW / NM.
NI = Jumlah prestasi akademik internasional. 
NN = Jumlah prestasi akademik nasional.
NW = Jumlah prestasi akademik wilayah/lokal. 
NM = Jumlah mahasiswa pada saat TS.
A = RI/a;
B = RN/b;
C = RW/c
Jika RI ≥ a dan RN < b, maka RI = a. Jika RI < a dan RN ≥ b, maka RN = b. Jika RW ≥ c, maka RW = c.                                ', false, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['NI', 'NN', 'NW', 'NM']::text[], 'let {NI, NN, NW, NM} = variabel;
if (NM === 0 || !NM) return 0;

const a = 0.002, b = 0.02, c = 0.04;
let RI = NI / NM;
let RN = NN / NM;
let RW = NW / NM;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S2_0052', 'S2', 52, 'MS_S2_41', 41, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Masa studi', 'Masa studi. MS = Rata-rata masa studi lulusan (tahun).', null, '6d|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1028957927#gid=1028957927', 'Jika 1,5 < MS ≤ 2,5, maka Skor = 4', false, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['MS']::text[], 'let {MS} = variabel;
if (MS > 1.5 && MS <= 2.5) return 4;
if (MS > 2.5 && MS <= 4) return 9 - (2 * MS);
return 0;', null),
  ('LAMTEK_S2_0053', 'S2', 53, 'PL_S2_42', 42, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Persentase lulusan tepat waktu', 'Persentase kelulusan tepat waktu (PTW). Rumus perhitungan: PTW = ((b/a) x 100%)', null, '6d|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1028957927#gid=1028957927', 'PTW ≥ 60%', false, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['a', 'b']::text[], 'let {a, b} = variabel;
if (a === 0 || !a) return 0;

let PTW = b / a;
if (PTW >= 0.60) return 4;
if (PTW >= 0.20 && PTW < 0.60) return 1 + (((30 * PTW) - 6) / 4);
return 0;', null),
  ('LAMTEK_S2_0054', 'S2', 54, 'PI_S2_43', 43, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Publikasi ilmiah mahasiswa', 'Publikasi ilmiah mahasiswa, yang dihasilkan secara mandiri atau bersama DTPS, dengan judul yang relevan dengan bidang program studi dalam 3 tahun terakhir.', null, '6a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1873348411#gid=1873348411, 6e1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=855262026#gid=855262026', 'Jika RI > a dan RN > b maka Skor = 4
Faktor: a = 0,1 ,b = 30% , c = 90%.
RI = (NA4 + NB3) / NM,
RN = (NA2 + NA3 + NB2) / NM, 
RW = (NA1 + NB1) / NM.
NA1 = Jumlah publikasi mahasiswa di jurnal nasional tidak terakreditasi. 
NA2 = Jumlah publikasi mahasiswa di jurnal nasional terakreditasi.
NA3 = Jumlah publikasi mahasiswa di jurnal internasional.
NA4 = Jumlah publikasi mahasiswa di jurnal internasional bereputasi. 
NB1 = Jumlah publikasi di prosiding di seminar nasional/wilayah.
NB2 = Jumlah prosiding tidak terindeks di seminar internasional.
NB3 = Jumlah prosiding terindeks Scopus / WoS di seminar internasional. 
NM = Jumlah mahasiswa pada saat TS.
A = RI/a;
B = RN/b; C=RW/c.
Jika RI ≥ a dan RN < b, maka RI = a. Jika RI < a dan RN ≥ b, maka RN = b.
Jika RW ≥ c , maka RW = c.', true, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['NA1', 'NA2', 'NA3', 'NA4', 'NB1', 'NB2', 'NB3', 'NB4', 'NM']::text[], 'let {NA1, NA2, NA3, NA4, NB1, NB2, NB3, NB4, NM} = variabel;
if (NM === 0 || !NM) return 0;

const a = 0.1, b = 0.3, c = 0.9;
let RI = (NA4 + NB3) / NM;
let RN = (NA2 + NA3 + NB2) / NM;
let RW = (NA1 + NB1) / NM;

if (RI >= a && RN >= b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S2_0055', 'S2', 55, 'PM_S2_44', 44, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Publikasi ilmiah mahasiswa', 'Luaran penelitian dan PkM yang dihasilkan mahasiswa untuk mendukung visi UPPS dan Visi Keilmuan Program Studi, baik secara mandiri atau bersama DTPS dalam 3 tahun terakhir.', null, '6a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1873348411#gid=1873348411, 6e3-1|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1229716976#gid=1229716976, 6e3-2|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1322993814#gid=1322993814, 6e3-3|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=693657814#gid=693657814, 6e3-4|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1542165760#gid=1542165760', 'Jika NLP ≥ 2, maka Skor 4.
NLP = ((3 x NPaten) + 2 x (NTTG + NBC) + NHKI) / NM.
NPaten = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Paten, Paten Sederhana). 
NTTG = Jumlah luaran penelitian/PkM dalam bentuk Teknologi Tepat Guna, Produk
NBC = Jumlah  luaran penelitian/PkM yang diterbitkan dalam bentuk Buku ber-ISBN, Book Chapter.
NHKI = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Pencatatan Ciptaan).
NM = Jumlah mahasiswa pada saat TS.                                ', false, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['NPaten', 'NTTG', 'NBC', 'NHKI', 'NM']::text[], 'let {NPaten, NTTG, NBC, NHKI, NM} = variabel;
if (NM === 0 || !NM) return 0;

let NLP = ((3 * NPaten) + (2 * (NTTG + NBC)) + NHKI) / NM;
return NLP >= 2 ? 4 : 2 + NLP;', null),
  ('LAMTEK_S2_0056', 'S2', 56, 'TS_S2_45', 45, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Tracer Study', 'Pelaksanaan tracer study yang mencakup 5 aspek sebagai berikut:
(1) Pelaksanaan tracer study terkoordinasi di tingkat PT;
(2) Kegiatan tracer study dilakukan secara reguler setiap tahun dan terdokumentasi;
(3) Isi kuesioner mencakup seluruh pertanyaan inti tracer study DIKTI;
(4) Ditargetkan pada seluruh populasi (lulusan TS-2 s.d. TS- 1); dan
(5) Hasilnya disosialisasikan dan digunakan untuk pengembangan kurikulum dan pembelajaran.', null, null, 'Tracer study yang dilakukan telah mencakup 5 aspek.', false, false, 'Kualitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', '{}'::text[], null, null),
  ('LAMTEK_S2_0057', 'S2', 57, 'BK_S2_46', 46, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Kesesuaian bidang kerja', 'Kesesuaian bidang kerja. KBK = Kesesuaian bidang kerja lulusan saat mendapatkan pekerjaan pertama dalam 2 tahun, mulai TS-2 s.d. TS-1.', null, '6f2|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=286481052#gid=286481052', 'Jika KBK ≥ 60% , maka Skor = 4. Persentase responden lulusan minimal 30%.                                ', true, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['KBK']::text[], 'let {KBK} = variabel;
let val = KBK > 1 ? (KBK / 100) : KBK;
return val >= 0.60 ? 4 : (20 * val) / 3;', null),
  ('LAMTEK_S2_0058', 'S2', 58, 'TK_S2_47', 47, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Tingkat kepuasan pengguna lulusan.', 'Tingkat kepuasan pengguna lulusan.', null, '6g2|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=286732035#gid=286732035', 'Skor = ƩTKi / 7.
Tingkat kepuasan aspek ke-i dihitung dengan rumus sebagai berikut:
TKi = (4 x ai) + (3 x bi) + (2 x ci) + di i = 1, 2, 3, 4, 5, 6, 7
ai = persentase “sangat baik”. bi = persentase “baik”.
ci = persentase “cukup”. di = persentase “kurang”
Persentase responden pengguna lulusan minimal 50% dari persentase responden lulusan minimal 30%', false, false, 'Kuantitatif', 1.8219999999999998, '=18.22/counta($D$50:$D$59)', array['ai', 'bi', 'ci', 'di']::text[], 'let {ai, bi, ci, di} = variabel;

let a_val = ai || 0;
let b_val = bi || 0;
let c_val = ci || 0;
let d_val = di || 0;

if ((a_val + b_val + c_val + d_val) > 2) {
    a_val /= 100;
    b_val /= 100;
    c_val /= 100;
    d_val /= 100;
}

let skor = (4 * a_val) + (3 * b_val) + (2 * c_val) + d_val;
return skor > 4 ? 4 : skor;', null),
  ('LAMTEK_S2_0059', 'S2', 59, 'SP_S2_48', 48, 'VII. Sistem Penjaminan Mutu', null, null, 'Keberadaan unit penjaminan mutu dan komitmen pimpinan', 'I. Keberadaan unit penjaminan mutu UPPS dan komitmen pimpinan dengan keberadaan 4 aspek:
(1) Dokumen legal pembentukan unsur pelaksana penjaminan mutu;
(2) Dokumen legal bahwa auditor bersifat independen;
(3) Dokumen pelaksanaan audit mutu internal;
(4)Dokumen Rapat Tinjauan Manajemen (RTM).', 'I', null, 'UPPS memiliki aspek nomor (1) sampai dengan nomor (4).', false, false, 'Kualitatif', 5.496666666666666, '=16.49/counta($D$60:$D$65)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0060', 'S2', 60, 'SP_S2_48', 48, 'VII. Sistem Penjaminan Mutu', null, null, 'Ketersediaan perangkat SPMI dan pengakuan mutu eksternal', 'II. Ketersediaan perangkat SPMI yang minimal mencakup: 1. Kebijakan SPMI; 2. Pedoman penerapan siklus PPEPP standar pendidikan tinggi dalam SPMI; 3. Standar dan/atau kriteria, norma, acuan mutu penyelenggaraan pendidikan dan pengelolaan perguruan tinggi; dan 4. Tata cara pendokumentasian implementasi SPMI, serta sistem penjaminan mutu memiliki pengakuan mutu dari lembaga audit eksternal, lembaga akreditasi, dan lembaga sertifikasi.', 'II', '7a|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=916662420#gid=916662420', 'UPPS memiliki perangkat SPMI yang minimal mencakup: 1. Kebijakan SPMI; 2. Pedoman penerapan siklus PPEPP standar pendidikan tinggi dalam SPMI; 3. Standar dan/atau kriteria, norma, acuan mutu penyelenggaraan pendidikan dan pengelolaan perguruan tinggi; dan 4. Tata cara pendokumentasian implementasi SPMI yang lengkap dan dikembangkan secara berkelanjutan serta memiliki pengakuan mutu internasional.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0061', 'S2', 61, 'IK_S2_49', 49, 'VII. Sistem Penjaminan Mutu', null, null, 'Indikator Kinerja Tambahan (IKT)', 'IKT disusun sesuai dengan unsur:
(1) Tujuan strategis organisasi;
(2) Memberikan dampak positif dan terukur;
(3) Menunjukkan daya saing internasional;
(4) Telah diukur dan dianalisis untuk perbaikan UPPS dan Program studi.', null, null, 'Memenuhi  unsur (1), (2), (3), dan (4) IKT.', false, false, 'Kualitatif', 2.748333333333333, '=16.49/counta($D$60:$D$65)', '{}'::text[], null, null),
  ('LAMTEK_S2_0062', 'S2', 62, 'SM_S2_50', 50, 'VII. Sistem Penjaminan Mutu', null, null, 'Keterlaksanaan Penjaminan Mutu dan Audit Mutu Internal ', 'Keterlaksanaan Sistem Penjaminan Mutu Internal (SPMI) yang memenuhi aspek berikut:
(1) Tersedianya dokumen IKU dan IKT Pendidikan, Penelitian dan PkM;
(2)Terlaksananya siklus penjaminan mutu (siklus PPEPP);
(3) Bukti sahih efektivitas pelaksanaan penjaminan mutu; (4)Tersedianya bukti peningkatan standar.', null, '7b|https://docs.google.com/spreadsheets/d/1Hp3vb_O4Y_xieku3bqnLdjoK-ygN1hizmCNeD93rSc4/edit?gid=1487593377#gid=1487593377', 'UPPS dan PS telah melaksanakan SPMI yang memenuhi 4 aspek.', true, false, 'Kualitatif', 2.748333333333333, '=16.49/counta($D$60:$D$65)', '{}'::text[], null, null),
  ('LAMTEK_S2_0063', 'S2', 63, 'AK_S2_51', 51, 'VII. Sistem Penjaminan Mutu', null, null, 'Evaluasi Capaian Kinerja', 'Analisis ketercapaian atau ketidaktercapaian kinerja UPPS pada budaya, relevansi, akuntabilitas, dan diferensiasi misi yang memenuhi aspek:
 (1) Penggunaan metode yang tepat dalam mengukur kinerja;
 (2) Evaluasi indikator yang tidak tercapai dengan mencari akar masalah dan faktor pendukung ketercapaian;
 (3) Dilakukan proses tinjauan rutin hasil pengukuran kinerja;
 (4) Hasil pengukuran kinerja', null, null, 'Memenuhi  keempat aspek evaluasi capaian kinerja.', false, false, 'Kualitatif', 2.748333333333333, '=16.49/counta($D$60:$D$65)', '{}'::text[], null, null),
  ('LAMTEK_S2_0064', 'S2', 64, 'PK_S2_52', 52, 'VII. Sistem Penjaminan Mutu', null, null, 'Kepuasan Pemangku Kepentingan', 'Pengukuran kepuasan para pemangku kepentingan (mahasiswa, dosen, tenaga kependidikan, lulusan, pengguna, mitra industri, dan mitra lainnya) terhadap layanan manajemen, yang memenuhi aspek- aspek berikut:
(1) Menggunakan instrumen kepuasan yang sahih, andal, mudah digunakan;
(2) Dilaksanakan secara berkala, serta datanya terekam secara komprehensif;
(3) Dianalisis dengan metode yang tepat serta bermanfaat untuk pengambilan keputusan;
(4) Tingkat kepuasan dan umpan balik ditindaklanjuti untuk perbaikan dan peningkatan mutu luaran secara berkala dan tersistem;
(5) Dilakukan review terhadap pelaksanaan pengukuran kepuasan dosen dan mahasiswa, serta
(6) Hasilnya dipublikasikan dan mudah diakses oleh dosen dan mahasiswa.
', null, null, 'Unit pengelola melakukan pengukuran kepuasan layanan manajemen terhadap seluruh pemangku kepentingan dan memenuhi aspek (1) s.d (6).', false, false, 'Kualitatif', 2.748333333333333, '=16.49/counta($D$60:$D$65)', '{}'::text[], null, null),
  ('LAMTEK_S2_0065', 'S2', 65, 'AL_S2_53', 53, 'B. Program Pengembangan Berkelanjutan', null, null, 'Analisis Lingkungan Eksternal dalam Pengembangan UPPS dan Prodi serta analisis SWOT', 'I. Analisis lingkungan eksternal dalam pengembangan UPPS dan Program Studi.', 'I', null, 'UPPS melakukan analisis lingkungan makro dan mikro sebagai dasar menyusun analisis SWOT yang memenuhi aspek:
(1) Memperhatikan kondisi eksternal program studi yang terdiri atas lingkungan makro dan lingkungan mikro di tingkat nasional dan internasional.
(2) Lingkungan makro mencakup aspek kebijakan kebijakan eksternal, perkembangan ilmu pengetahuan dan teknologi serta lingkungan mikro yang mencakup aspek pesaing serta kebutuhan dunia usaha/industri.
(3) UPPS perlu menganalisis aspek- aspek dalam lingkungan makro dan lingkungan mikro yang relevan serta dapat mempengaruhi pengembangan UPPS dan program studi yang diakreditasi.
(4) UPPS harus mampu mengidentifikasi pengembangan program studi yang berkesesuaian untuk menghasilkan program- program pengembangan alternatif yang tepat.
', false, false, 'Kualitatif', 3.52, '=7.04/counta($D$66:$D$69)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0066', 'S2', 66, 'AL_S2_53', 53, 'B. Program Pengembangan Berkelanjutan', null, null, 'Analisis Lingkungan Eksternal dalam Pengembangan UPPS dan Prodi serta analisis SWOT', 'II. Ketepatan analisis SWOT yang mengacu pada lingkungan eksternal dan analisis SWOT setiap kriteria.', 'II', null, 'UPPS melakukan analisis SWOT memenuhi aspek-aspek sebagai berikut:
(1) Melakukan identifikasi kekuatan atau faktor pendorong, kelemahan atau faktor penghambat,peluang dan ancaman yang dihadapi UPPS dilakukan secara tepat;
(2) Memiliki keterkaitan dengan hasil analisis capaian kinerja;
(3) Merumuskan strategi pengembangan UPPS yang bersesuaian; dan
(4) Menghasilkan program- program pengembangan alternatif yang tepat.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S2_0067', 'S2', 67, 'KD_S2_54', 54, 'B. Program Pengembangan Berkelanjutan', null, null, 'Tujuan Strategis Pengembangan', 'Ketepatan di dalam menetapkan tujuan strategis pengembangan.', null, null, 'UPPS menetapkan tujuan strategis pengembangan berdasarkan hasil analisis SWOT yang mempertimbangkan:
(1) Rencana aksi pimpinan dan kemampuan sumber daya UPPS;
(2) Kebutuhan jangka pendek dan jangka menengah UPPS;
(3) Tujuan dan rencana strategis UPPS yang berlaku;
(4) Aspirasi dari pemangku kepentingan internal dan eksternal; serta
(5) Program yang menjamin keberlanjutan.', false, false, 'Kualitatif', 1.76, '=7.04/counta($D$66:$D$69)', '{}'::text[], null, null),
  ('LAMTEK_S2_0068', 'S2', 68, 'PP_S2_55', 55, 'B. Program Pengembangan Berkelanjutan', null, null, 'Program Pengembangan Berkelanjutan', 'UPPS memiliki kebijakan, ketersediaan sumber daya, kemampuan melaksanakan, dan kerealistikan program pengembangan berkelanjutan.', null, null, 'UPPS memiliki kebijakan dan upaya yang diturunkan ke dalam berbagai peraturan untuk menjamin keberlanjutan program yang mencakup:
(1) Alokasi sumber daya;
(2) Kemampuan melaksanakan program pengembangan;
(3) Rencana penjaminan mutu yang berkelanjutan; dan
(4) Keberadaan dukungan pemangku kepentingan eksternal.', false, false, 'Kualitatif', 1.76, '=7.04/counta($D$66:$D$69)', '{}'::text[], null, null)
on conflict (id) do update set jenjang = excluded.jenjang, urutan = excluded.urutan, id_kriteria = excluded.id_kriteria, no = excluded.no, kelompok = excluded.kelompok, bagian = excluded.bagian, sub_bagian = excluded.sub_bagian, kriteria = excluded.kriteria, indikator = excluded.indikator, simbol = excluded.simbol, referensi = excluded.referensi, deskripsi_skor_4 = excluded.deskripsi_skor_4, syarat_unggul = excluded.syarat_unggul, tipe = excluded.tipe, bobot = excluded.bobot, bobot_rumus = excluded.bobot_rumus, var_kuantitatif = excluded.var_kuantitatif, rumus_indikator = excluded.rumus_indikator, rumus_kriteria = excluded.rumus_kriteria;

-- LAMTEK_Doktor → akurasi.lamtek jenjang S3: 66 indikator
insert into akurasi.lamtek (id, jenjang, urutan, id_kriteria, no, kelompok, bagian, sub_bagian, kriteria, indikator, simbol, referensi, deskripsi_skor_4, syarat_unggul, prioritas, tipe, bobot, bobot_rumus, var_kuantitatif, rumus_indikator, rumus_kriteria) values
  ('LAMTEK_S3_0001', 'S3', 1, 'VM_S3_01', 1, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Kekhasan VMTS ', 'Pernyataan VMTS yang unik dan spesifik sebagai identitas PT, UPPS, dan visi keilmuan program studi sebagai keunggulan kompetitif yang didukung dengan renstra dan kurikulum yang memadai.', null, '1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1418653118#gid=1418653118', 'VMTS UPPS dan visi keilmuan prodi dengan mempertimbangkan:  
(1) Linearitas visi PT yang diturunkan ke VMTS UPPS sebagai identitas UPPS;  
(2) Kesesuaian VMTS UPPS dengan renstra;  
(3) Kesesuaian visi keilmuan program studi dengan kurikulum;  
(4) Tinjau ulang VMTS UPPS dan visi keilmuan prodi secara periodik. ', false, false, 'Kualitatif', 0.6066666666666667, '=1.82/counta($D$2:$D$4)', '{}'::text[], null, null),
  ('LAMTEK_S3_0002', 'S3', 2, 'MK_S3_02', 2, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Mekanisme penyusunan VMTS', 'Mekanisme dan keterlibatan pemangku kepentingan dalam penyusunan VMTS UPPS dan tujuan utama yang ingin dicapai dalam penyusunan visi keilmuan Program Studi  dengan mempertimbangkan kebutuhan masyarakat dan tantangan global. ', null, null, 'Mekanisme dalam penyusunan dan penetapan VMTS dengan mempertimbangkan aspek:  
(1) Keterlibatan pemangku kepentingan internal yang terdiri dari dosen, mahasiswa, dan tenaga kependidikan;  
(2) Pemangku kepentingan eksternal yang terdiri dari lulusan, pengguna lulusan, dan pakar. ', false, false, 'Kualitatif', 0.6066666666666667, '=1.82/counta($D$2:$D$4)', '{}'::text[], null, null),
  ('LAMTEK_S3_0003', 'S3', 3, 'PH_S3_03', 3, 'I. Diferensiasi Misi (Visi, Misi, Tujuan, dan Strategi)', 'Visi, Misi Tujuan dan Sasaran', null, 'Tingkat pemahaman dan pencapaian VMTS', 'Tingkat pemahaman dan pencapaian VMTS UPPS dan visi keilmuan Program Studi oleh seluruh pemangku kepentingan internal dan eksternal serta pencapaian konkret  jangka pendek dan jangka menengah yang telah ditetapkan dalam VMTS UPPS dan Visi Keilmuan Program Studi.', null, null, 'Tingkat pemahaman dan pencapaian VMTS UPPS dan Visi Keilmuan Program Studi yang mencakup:
(1) Sosialisasi VMTS UPPS dan Visi Keilmuan Program Studi ke seluruh pemangku kepentingan;
(2) Tingkat pemahaman VMTS UPPS dan Visi Keilmuan Program Studi para pemangku kepentingan internal dan eksternal;
(3) Pencapaian konkret jangka pendek dan menengah VMTS UPPS dan Visi Keilmuan Program Studi;
(4) VMTS UPPS dan Visi Keilmuan Program Studi berdampak, berkelanjutan, dan berorientasi pada masa depan.', false, false, 'Kualitatif', 0.6066666666666667, '=1.82/counta($D$2:$D$4)', '{}'::text[], null, null),
  ('LAMTEK_S3_0004', 'S3', 4, 'PM_S3_04', 4, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Sistem tata pamong', 'I. Kelengkapan struktur organisasi dan kebijakan operasional yang berpedoman pada statuta Perguruan Tinggi yang digunakan.', 'I', null, 'Sistem tata pamong UPPS yang mencakup:
(1) Tersedianya statuta Perguruan Tinggi yang mengatur struktur organisasi dan kebijakan operasional;
(2) Tersedianya kewenangan dan tugas yang dijalankan secara efektif;
(3) Bukti sahih pelaksanaan struktur organisasi dan kebijakan operasional;
(4) Aras kewenangan organ pokok dijalankan secara efektif untuk mendukung perkembangan jangka panjang.', true, false, 'Kualitatif', 1.6327272727272728, '=8.98/counta($D$5:$D$15)*2', '{}'::text[], null, '((I * 2) + (II)) / 3 '),
  ('LAMTEK_S3_0005', 'S3', 5, 'PM_S3_04', 4, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Sistem tata pamong', 'II. Perwujudan Good University Governance mengacu pada sistem tata kelola yang efektif, transparan, dan akuntabel.', 'II', null, 'UPPS dikelola secara efektif, transparan dan akuntabel dalam mendukung kualitas akademik, menciptakan lingkungan yang kondusif, dan memaksimalkan dampak positif bagi seluruh pemangku kepentingan internal dan eksternal.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '((I * 2) + (II)) / 3 '),
  ('LAMTEK_S3_0006', 'S3', 6, 'KM_S3_05', 5, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Komitmen pimpinan dan kemampuan manajerial', 'I. Pimpinan UPPS memiliki komitmen pada:
(1) Visi dan tujuan organisasi;
(2) Integritas dan transparansi;
(3) Pengembangan sumber daya.', 'I', null, 'Pimpinan UPPS memiliki komitmen pada butir (1), (2), dan (3).', true, false, 'Kualitatif', 1.6327272727272728, '=8.98/counta($D$5:$D$15)*2', '{}'::text[], null, '(I + (2 * II)) / 3 '),
  ('LAMTEK_S3_0007', 'S3', 7, 'KM_S3_05', 5, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.1. Tata Pamong dan Tata Kelola', 'Komitmen pimpinan dan kemampuan manajerial', 'II. Kemampuan manajerial pimpinan UPPS', 'II', null, 'Pimpinan UPPS memiliki kemampuan dalam:
(1) Kepemimpinan;
(2) Pengambilan keputusan;
(3) Manajemen konflik yang memberikan dampak positif bagi organisasi;
(4) Menyediakan sumber daya, fasilitas, dan PBJJ yang memadai di tempat yang terjangkau oleh mahasiswa.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II)) / 3 '),
  ('LAMTEK_S3_0008', 'S3', 8, 'KR_S3_06', 6, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.2 Kerja Sama', 'Relevansi dan Tingkat Kerja Sama', 'I. Relevansi kerja sama pendidikan, penelitian, dan PkM dengan Visi UPPS serta Visi Keilmuan Program Studi.', 'I', '2a1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1881579406#gid=1881579406, 2a2|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=305490691#gid=305490691, 2a3|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=844429386#gid=844429386', 'Jika RK ≥ 4, maka skor 4.
RK = ( N1 + N2 + N3) / NDTPS.
N1 = Jumlah kerja sama pendidikan. 
N2 = Jumlah kerja sama penelitian. 
N3 = Jumlah kerja sama PkM.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, true, 'Kuantitatif', 1.6327272727272728, '=8.98/counta($D$5:$D$15)*2', array['N1', 'N2', 'N3', 'NDTPS']::text[], 'let {N1, N2, N3, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;
let RK = (N1 + N2 + N3) / NDTPS;
return RK >= 4 ? 4 : RK;', '((I) + (2 * II)) / 3'),
  ('LAMTEK_S3_0009', 'S3', 9, 'KR_S3_06', 6, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.2 Kerja Sama', 'Relevansi dan Tingkat Kerja Sama', 'II. Kerja sama tingkat internasional, nasional, wilayah/lokal yang relevan dengan program studi dan dikelola oleh UPPS dalam 3 tahun terakhir.', 'II', '2a1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1881579406#gid=1881579406, 2a2|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=305490691#gid=305490691, 2a3|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=844429386#gid=844429386', 'Jika NI > a dan NN > b, maka Skor = 4
NI = Jumlah kerja sama tingkat internasional. 
NN = Jumlah kerja sama tingkat nasional. 
NW = Jumlah kerja sama tingkat wilayah/lokal.', false, false, 'Kuantitatif', null, null, array['NI', 'NN', 'NW']::text[], 'let {NI, NN, NW} = variabel;
const a = 3, b = 8, c = 10;

if (NI >= a && NN >= b) return 4;

if (NI >= a && NN < b) NI = a;
if (NI < a && NN >= b) NN = b;
if (NW >= c) NW = c;

let A = NI / a;
let B = NN / b;
let C = NW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', '((I) + (2 * II)) / 3'),
  ('LAMTEK_S3_0010', 'S3', 10, 'PK_S3_07', 7, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.2 Kerja Sama', 'Pelaksanaan kerja sama', 'UPPS memiliki bukti yang sahih terkait kerja sama yang telah memenuhi 3 aspek berikut:
(1) Memberikan manfaat bagi program studi dalam pemenuhan proses pembelajaran, penelitian, PkM;
(2) Memberikan peningkatan kinerja tridharma dan fasilitas pendukung program studi; dan
(3) Memberikan kepuasan kepada mitra industri dan mitra kerja sama lainnya.', null, null, 'UPPS memiliki bukti yang sahih terkait kerja sama yang ada telah memenuhi 3 aspek.
', false, false, 'Kualitatif', 0.8163636363636364, '=8.98/counta($D$5:$D$15)', '{}'::text[], null, null),
  ('LAMTEK_S3_0011', 'S3', 11, 'PL_S3_08', 8, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Pengelolaan keuangan', 'UPPS memiliki praktik pengelolaan sumber daya keuangan secara efektif dan efisien.
', null, null, 'UPPS memiliki bukti sahih pelaksanaan pengelolaan keuangan yang mengacu pada aspek transparansi, kepatuhan terhadap regulasi, efisiensi dan efektivitas, pengelolaan risiko serta audit internal dan eksternal.
', false, false, 'Kualitatif', 0.8163636363636364, '=8.98/counta($D$5:$D$15)', '{}'::text[], null, null),
  ('LAMTEK_S3_0012', 'S3', 12, 'BD_S3_09', 9, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Biaya operasional pendidikan (BOP).', null, '2b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=934001488#gid=934001488', 'Jika BOP ≥ 40.000.000, maka Skor 4. 
BOP = Rata-rata dana operasional pendidikan/mahasiswa/ tahun dalam 3 tahun terakhir (dalam rupiah penuh).', false, false, 'Kuantitatif', 0.8163636363636364, '=8.98/counta($D$5:$D$15)', array['BOP']::text[], 'let {BOP} = variabel;
return BOP >= 40000000 ? 4 : (BOP / 10000000);', null),
  ('LAMTEK_S3_0013', 'S3', 13, 'DP_S3_10', 10, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Dana Penelitian DTPS (DPD).', null, '2b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=934001488#gid=934001488', 'Jika DPD ≥ 30.000.000 , maka skor 4. 
DPD = Rata-rata dana penelitian DTPS / tahun dalam 3 tahun terakhir (dalam rupiah penuh).', false, false, 'Kuantitatif', 0.8163636363636364, '=8.98/counta($D$5:$D$15)', array['DPD']::text[], 'let {DPD} = variabel;
return DPD >= 30000000 ? 4 : ((2 * DPD) / 15000000);', null),
  ('LAMTEK_S3_0014', 'S3', 14, 'DM_S3_11', 11, 'II. Akuntabilitas', 'Tata Pamong, Tata Kelola, dan Keuangan', '2.3. Keuangan', 'Biaya operasional, dana penelitian dan PkM', 'Dana PkM (DPkMD).', null, '2b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=934001488#gid=934001488', 'Jika DPkMD ≥ 5.000.000 , maka Skor 4.
DPkMD = Rata-rata dana PkM DTPS / tahun dalam 3 tahun terakhir (dalam rupiah penuh).                          ', false, false, 'Kuantitatif', 0.8163636363636364, '=8.98/counta($D$5:$D$15)', array['DPkMD']::text[], 'let {DPkMD} = variabel;
return DPkMD >= 5000000 ? 4 : ((4 * DPkMD) / 5000000);', null),
  ('LAMTEK_S3_0015', 'S3', 15, 'PT_S3_12', 12, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Pemutakhiran kurikulum', 'Keterlibatan pemangku kepentingan dalam proses evaluasi dan pemutakhiran kurikulum.', null, null, 'Evaluasi dan pemutakhiran kurikulum secara berkala tiap 3 s.d.4 tahun yang melibatkan pemangku kepentingan internal dan eksternal, serta direview oleh pakar bidang ilmu program studi serta  sesuai perkembangan iptek dan kebutuhan pengguna.', true, false, 'Kualitatif', 1.109, '=22.18/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S3_0016', 'S3', 16, 'PF_S3_13', 13, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Profil lulusan dan CPL', 'I. Profil lulusan yang ditetapkan oleh Program Studi.', 'I', null, 'Program Studi menetapkan profil lulusan dengan mempertimbangkan visi UPPS dan visi keilmuan program studi, kebutuhan pengguna, sumber daya yang dimiliki, serta kepentingan lokal, nasional, dan global.', true, false, 'Kualitatif', 2.218, '=22.18/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0017', 'S3', 17, 'PF_S3_13', 13, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Profil lulusan dan CPL', 'II. Kesesuaian Profil lulusan dengan capaian pembelajaran (CPL)', 'II', null, 'CPL diturunkan dari profil lulusan yang mencakup:
(1) Kesesuaian dengan kebutuhan pengguna;
(2) Mengikuti perkembangan iptek dan industri;
(3) Memiliki kompetensi dalam menghadapi persaingan global;
(4) Dilakukan pengukuran dan ditinjau secara rutin.', true, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0018', 'S3', 18, 'KT_S3_14', 14, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kesesuaian dan tinjauan CPL', 'I. Kesesuaian CPL dengan standar kompetensi lulusan yang  mencakup: (1) Konsep  rekayasa terapan yang spesifik dengan disiplin ilmu terkait; (2) kemampuan teknis dan kemampuan beradaptasi dengan standar keteknikan dan Teknologi Baru; (3) Keterampilan komunikasi dan kemampuan kerja tim; (4) kepatuhan terhadap etika profesi.', 'I', null, 'Memenuhi ke empat cakupan', false, false, 'Kualitatif', 2.218, '=22.18/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0019', 'S3', 19, 'KT_S3_14', 14, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kesesuaian dan tinjauan CPL', 'II. Proses tinjauan rutin CPL.', 'II', null, 'Proses tinjauan rutin terhadap pencapaian pembelajaran program dilakukan secara berkala sesuai dengan prosedur yang telah ditetapkan dengan melibatkan pemangku kepentingan internal dan eksternal.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0020', 'S3', 20, 'MR_S3_15', 15, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kualitas input mahasiswa', 'I. Metode rekrutmen dan sistem seleksi.', 'I', null, 'UPPS memiliki dokumen tentang sistem penerimaan mahasiswa baru yang lengkap, mencakup: kebijakan seleksi, kriteria seleksi, sistem pengambilan keputusan, dan prosedur penerimaan, yang dilaksanakan secara konsisten.', false, false, 'Kualitatif', 3.327, '=22.18/counta($D$16:$D$35)*3', '{}'::text[], null, '(I + (2 * II) + (2 * III)) / 5'),
  ('LAMTEK_S3_0021', 'S3', 21, 'MR_S3_15', 15, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kualitas input mahasiswa', 'II. Kriteria penerimaan mahasiswa.', 'II', null, 'Persyaratan penerimaan mahasiswa sangat tinggi, ditunjukkan oleh syarat: IPK ≥ 3,50, TPA ≥ 475 (skala 1 - 700) , dan TOEFL ≥ 475 (skala 1 - 677).', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II) + (2 * III)) / 5'),
  ('LAMTEK_S3_0022', 'S3', 22, 'MR_S3_15', 15, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Kualitas input mahasiswa', 'III. Proses seleksi.', 'III', null, 'Proses seleksi menggunakan ujian tertulis dan wawancara untuk mengetahui kemampuan intelektual dan motivasi calon mahasiswa.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II) + (2 * III)) / 5'),
  ('LAMTEK_S3_0023', 'S3', 23, 'RP_S3_16', 16, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Rencana proses pembelajaran (RPS)', 'I. Ketersediaan dan kelengkapan dokumen RPS yang terdiri dari:
1. Nama program studi, nama dan kode mata kuliah, semester, sks, nama dosen pengampu;
2. Capaian pembelajaran lulusan yang dibebankan pada capaian pembelajaran mata kuliah;
3. Kemampuan akhir yang direncanakan pada tiap tahap pembelajaran untuk memenuhi capaian pembelajaran lulusan;
4. Bahan kajian yang terkait dengan kemampuan yang akan dicapai;
5. Metode pembelajaran;
6. Waktu yang disediakan untuk mencapai kemampuan pada tiap tahap pembelajaran;
7. Pengalaman belajar mahasiswa yang diwujudkan dalam deskripsi tugas yang harus dikerjakan oleh mahasiswa selama satu semester;
8. Kriteria, indikator, dan bobot penilaian; dan
9. Daftar referensi yang digunakan.', 'I', '3a1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1725885147#gid=1725885147', 'Dokumen RPS mencakup sembilan (9) komponen yang dapat diakses oleh mahasiswa dan dilaksanakan secara konsisten.', false, false, 'Kualitatif', 2.218, '=22.18/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + (2 * II)) / 3'),
  ('LAMTEK_S3_0024', 'S3', 24, 'RP_S3_16', 16, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Rencana proses pembelajaran (RPS)', 'II. Proses tinjauan rutin RPS.', 'II', null, 'Proses tinjauan rutin terhadap RPS dilakukan secara berkala untuk memastikan relevansi, kesesuaian dengan CPL dan perkembangan keilmuan terbaru yang mencakup:
(1) Analisis CPL;
(2) Evaluasi kesesuaian materi dan metode pembelajaran;
(3) Peninjauan metode penilaian;
(4) Penyesuaian kurikulum dan pembaruan materi.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + (2 * II)) / 3'),
  ('LAMTEK_S3_0025', 'S3', 25, 'PP_S3_17', 17, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Proses pembelajaran', 'I. Proses pembelajaran untuk memastikan efektivitas, kualitas, dan keberhasilan pencapaian CPL.', 'I', null, 'Proses pembelajaran yang efektif dalam mencapai CPL dengan mempertimbangkan:
(1) Metode pembelajaran;
(2) Media dan sumber belajar;
(3) Interaksi dosen dan mahasiswa; dan
(4) Peningkatan daya analisis kritis.', true, false, 'Kualitatif', 2.218, '=22.18/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0026', 'S3', 26, 'PP_S3_17', 17, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Proses pembelajaran', 'II. Tinjauan rutin proses pembelajaran.', 'II', null, 'Terdapat bukti sahih adanya sistem dan pelaksanaan pemantauan proses pembelajaran yang dilakukan secara berkala untuk memastikan kesesuaian dengan RPS. Pelaksanaan pemantauan proses pembelajaran mencakup:
(1) Peninjauan kesesuaian dengan RPS;
(2) Evaluasi metode pembelajaran;
(3) Identifikasi peluang perbaikan; dan
(4) Tindakan perbaikan', true, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0027', 'S3', 27, 'IP_S3_18', 18, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Integrasi penelitian dan PkM dalam pembelajaran', 'Hasil Penelitian dan Pengabdian kepada Masyarakat (PkM) dalam pembelajaran.', null, '3a3|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2062260522#gid=2062260522', 'Hasil Penelitian dan Pengabdian kepada Masyarakat (PkM) dalam pembelajaran mencakup:
(1) Memiliki relevansi dengan CPL;
(2) Mendukung keunggulan kompetitif UPPS dan PS;
(3) Mengandung kebaruan ilmiah; dan
(4) Mengandung dampak sosial yang positif.', false, false, 'Kualitatif', 1.109, '=22.18/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S3_0028', 'S3', 28, 'SA_S3_19', 19, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Suasana akademik', 'I. Pengelolaan suasana akademik', 'I', null, 'Tersedianya kebijakan, program dan fasilitas serta dilakukan evaluasi secara berkala dalam menciptakan atmosfer yang kondusif bagi pembelajaran dan pengembangan ilmu pengetahuan', false, false, 'Kualitatif', 2.218, '=22.18/counta($D$16:$D$35)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0029', 'S3', 29, 'SA_S3_19', 19, 'III. Relevansi Pendidikan, Penelitian, dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.1 Pendidikan', 'Suasana akademik', 'II. Integritas dan kebebasan ilmiah: Kebebasan akademik, mimbar akademik dan otonomi keilmuan', 'II', null, 'Terlaksananya kebebasan akademik, mimbar akademik dan otonomi keilmuan yang terjadwal setiap satu bulan sampai dengan dua bulan.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0030', 'S3', 30, 'PL_S3_20', 20, 'III. Relevansi Penelitian dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.2. Penelitian', 'Penelitian', 'Kesesuaian penelitian dalam mendukung VMTS UPPS dan visi keilmuan program studi yang mencakup unsur-unsur sebagai berikut: (1) UPPS memiliki peta jalan penelitian yang yang mendukung VMTS UPPS dan visi keilmuan program studi: (2) Peta jalan memayungi tema penelitian dosen dan mahasiswa dalam mendukung pengembangan kapasitas dosen dan mahasiswa; (3) Melakukan evaluasi secara berkala untuk memastikan keselarasan dengan visi;  (4) memberikan dampak positif bagi masyarakat.', null, null, 'Memenuhi empat unsur kesesuaian penelitian.', false, false, 'Kualitatif', 1.109, '=22.18/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S3_0031', 'S3', 31, 'PD_S3_21', 21, 'III. Relevansi Penelitian dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.2. Penelitian', 'Penelitian', 'Penelitian DTPS yang sesuai dengan peta jalan penelitian dan pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.', null, '3b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1216682079#gid=1216682079, 6h1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1194116403#gid=1194116403', 'Jika PPDMhs ≥ 100%, maka Skor = 4
PPDMhs = (NPMhs / NPD) x 100%
NPMhs = Jumlah judul penelitian DTPS yang dalam pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.
NPD = Jumlah judul penelitian DTPS dalam 3 tahun terakhir.           
', false, false, 'Kuantitatif', 1.109, '=22.18/counta($D$16:$D$35)', array['NPMhs', 'NPD']::text[], 'let {NPMhs, NPD} = variabel;
if (NPD === 0 || !NPD) return 0;

let PPDMhs = NPMhs / NPD;
return PPDMhs >= 1.00 ? 4 : 1 + (3 * PPDMhs);', null),
  ('LAMTEK_S3_0032', 'S3', 32, 'PS_S3_22', 22, 'III. Relevansi Penelitian dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.2. Penelitian', 'Penelitian', 'Penelitian DTPS yang menjadi rujukan tema tesis/disertasi mahasiswa program studi dalam 3 tahun terakhir.', null, '3b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1216682079#gid=1216682079, 6h2|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1879145473#gid=1879145473', 'Jika PPTM ≥ 50%, maka Skor = 4.
PPTM = (NTM / NPD) x 100%.
NTM = Jumlah judul penelitian DTPS yang menjadi rujukan tema tesis/disertasi mahasiswa program studi dalam 3 tahun terakhir.
NPD = Jumlah judul penelitian DTPS dalam 3 tahun terakhir. dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.             
', false, false, 'Kuantitatif', 1.109, '=22.18/counta($D$16:$D$35)', array['NTM', 'NPD']::text[], 'let {NTM, NPD} = variabel;
if (NPD === 0 || !NPD) return 0;

let PPTM = NTM / NPD;
return PPTM >= 0.50 ? 4 : 1 + (6 * PPTM);', null),
  ('LAMTEK_S3_0033', 'S3', 33, 'PK_S3_23', 23, 'III. Relevansi Penelitian dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.3. Pengabdian kepada Masyarakat (PkM)', 'PkM', 'Kesesuaian PkM dalam mendukung VMTS UPPS dan visi keilmuan program studi yang mencakup unsur-unsur sebagai berikut:
(1) UPPS memiliki peta jalan PkM yang yang mendukung VMTS UPPS dan visi keilmuan program studi;
(2) Peta jalan yang memayungi tema PkM dosen dan mahasiswa dalam mendukung pengembangan kapasitas dosen dan mahasiswa;
(3) Melakukan evaluasi secara berkala untuk memastikan keselarasan dengan visi;
(4) memberikan dampak positif bagi masyarakat.

', null, null, 'Memenuhi empat unsur kesesuaian PkM', false, false, 'Kualitatif', 1.109, '=22.18/counta($D$16:$D$35)', '{}'::text[], null, null),
  ('LAMTEK_S3_0034', 'S3', 34, 'PD_S3_24', 24, 'III. Relevansi Penelitian dan PkM', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '3.3. Pengabdian kepada Masyarakat (PkM)', 'PkM', 'PkM DTPS yang sesuai dengan peta jalan PkM dan pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.', null, '3c|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1800815386#gid=1800815386, 6i|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1540167401#gid=1540167401', 'Jika PKDMhs ≥ 50%, maka Skor = 4
PKDMhs = (NPKMhs / NPKD) x 100%
NPKMhs = Jumlah judul PkM DTPS yang dalam pelaksanaannya melibatkan mahasiswa program studi dalam 3 tahun terakhir.
NPKD = Jumlah judul PkM DTPS dalam 3 tahun terakhir.                      ', false, false, 'Kuantitatif', 1.109, '=22.18/counta($D$16:$D$35)', array['NPKMhs', 'NPKD']::text[], 'let {NPKMhs, NPKD} = variabel;
if (NPKD === 0 || !NPKD) return 0;

let PKDMhs = NPKMhs / NPKD;
return PKDMhs >= 0.50 ? 4 : 1 + (6 * PKDMhs);', null),
  ('LAMTEK_S3_0035', 'S3', 35, 'PD_S3_25', 25, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.1. Profil Dosen dan Tenaga Kependidikan', 'Profil Dosen', 'Kecukupan Jumlah DTPS.', null, '4a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2020807742#gid=2020807742', 'Jika NDTPS ≥ 8 dan PDTT ≤ 10%, maka Skor = 4.
PDTT = (NDTT / (NDT + NDTT)) x 100%.
PGB = (NDGB / NDTPS) x 100%. 
NDGB = Jumlah DTPS yang memiliki jabatan akademik Guru Besar. 
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
NDTT = Jumlah dosen tidak tetap yang ditugaskan sebagai pengampu mata kuliah di program studi yang diakreditasi.
NDT = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah di program studi yang diakreditasi.', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NDTPS', 'NDTT', 'NDGB', 'NDT']::text[], 'let {NDTPS, NDTT, NDGB, NDT} = variabel;

if (NDGB < 2) return 0;
if (NDTPS === 0 || !NDTPS) return 0;

let PGB = NDGB / NDTPS;
let totalDosen = NDT + NDTT;
let PDTT = totalDosen > 0 ? (NDTT / totalDosen) : 0;

if (NDTPS >= 8 && PDTT <= 0.10) return 4;

let A = (NDTPS - 3) / 5;
let B = (PGB - 0.40) / 0.10;

if (PGB >= 0.40 && PGB < 0.50 && NDTPS > 5 && NDTPS < 8) {
    return 2 + 2 * (A * B);
}

if (NDTPS > 8 && PGB > 0.40 && PGB < 0.50) {
    return 2 + (2 * B);
}

return 0;', null),
  ('LAMTEK_S3_0036', 'S3', 36, 'JA_S3_26', 26, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.1. Profil Dosen dan Tenaga Kependidikan', 'Profil Dosen', 'Jabatan akademik DTPS', null, '4a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2020807742#gid=2020807742', 'Jika NDGB ≥ 50% dan NDTPS ≥ 8, maka Skor = 4.
NDGB = Jumlah DTPS yang memiliki jabatan akademik Guru Besar. 
NDLK = Jumlah DTPS yang memiliki jabatan akademik Lektor Kepala. 
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi. 
PGBLK = ((NDGB + NDLK) / NDTPS) x 100%.', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NDGB', 'NDLK', 'NDTPS']::text[], 'let {NDGB, NDTPS, NDLK} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let PGB = NDGB / NDTPS;
let PGBLK = (NDGB + NDLK) / NDTPS;

if (PGB >= 0.50 && NDTPS >= 8) return 4;

// Jika PGBLK < 70%
if (PGBLK < 0.70) {
    return 2 + ((20 * PGBLK) / 7);
}

return 4;', null),
  ('LAMTEK_S3_0037', 'S3', 37, 'KA_S3_27', 27, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.1. Profil Dosen dan Tenaga Kependidikan', 'Tenaga Kependidikan', 'Kualifikasi dan kecukupan laboran/teknisi/administrator sistem untuk mendukung proses pembelajaran sesuai dengan kebutuhan program studi.', null, '4b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1884230375#gid=1884230375', 'UPPS memiliki jumlah laboran/teknisi/administr ator sistem/dll yang cukup terhadap jumlah laboratorium yang digunakan program studi, kualifikasi sesuai dengan laboratorium yang menjadi tanggung jawabnya, dan > 70% bersertifikat kompetensi tertentu sesuai bidang tugasnya.', false, false, 'Kualitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', '{}'::text[], null, null),
  ('LAMTEK_S3_0038', 'S3', 38, 'BT_S3_28', 28, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Beban kerja DTPS', 'Rerata Beban Kerja (RBK) DTPS', null, '4c|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=978247501#gid=978247501', 'Jika RBK = 12 - 16 SKS, maka Skor 4.', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['RBK']::text[], 'let {RBK} = variabel;
if (RBK >= 12 && RBK <= 16) return 4;
if (RBK > 16 && RBK <= 20) return (64 - (3 * RBK)) / 4;
return 0;', null),
  ('LAMTEK_S3_0039', 'S3', 39, 'PN_S3_29', 29, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Kegiatan penelitian DTPS yang mendukung Visi UPPS dan Visi Keilmuan program studi dalam 3 tahun terakhir.', null, '3b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1216682079#gid=1216682079, 4a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2020807742#gid=2020807742', 'Jika RI > a dan RN > b, maka Skor = 4
Faktor: a = 0,1 , b = 1 , c = 2
RI = NI / 3 / NDTPS, RN = NN / 3 / NDTPS, RW = NW / 3 / NDTPS.
NI = Jumlah penelitian dengan sumber pembiayaan luar negeri dalam 3 tahun terakhir.
NN = Jumlah penelitian dengan sumber pembiayaan dalam negeri dalam 3 tahun terakhir.
NW = Jumlah penelitian dengan sumber pembiayaan PT/ mandiri dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RW/c.
Jika RI ≥ a dan RN < b, maka RI = a; Jika RI < a dan RN ≥ b, maka RN = b; Jika RW ≥ c , maka RW = c.                                
', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NI', 'NN', 'NW', 'NDTPS']::text[], 'let {NI, NN, NW, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.1, b = 1, c = 2;
let RI = (NI / 3) / NDTPS;
let RN = (NN / 3) / NDTPS;
let RW = (NW / 3) / NDTPS;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S3_0040', 'S3', 40, 'KP_S3_30', 30, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Kegiatan PkM DTPS yang mendukung Visi UPPS dan Visi Keilmuan program studi dalam 3 tahun terakhir.', null, '3c|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1800815386#gid=1800815386, 4a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2020807742#gid=2020807742', 'Jika RI > a dan RN > b, maka Skor = 4
Faktor: a = 0,1 , b = 1 , c = 2
RI = NI / 3 / NDTPS, RN = NN / 3 / NDTPS,
RW = NW / 3 / NDTPS        ,
NI = Jumlah PkM dengan sumber pembiayaan luar negeri dalam 3 tahun terakhir. NN = Jumlah PkM dengan sumber pembiayaan dalam negeri dalam 3 tahun terakhir. NW = Jumlah PkM dengan sumber pembiayaan PT/ mandiri dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RW/c,
Jika RI ≥ a dan RN < b, maka RI = a; Jika RI < a dan RN ≥ b, maka RN = b; Jika RW ≥ c , maka RW = c.                                
', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NI', 'NN', 'NW', 'NDTPS']::text[], 'let {NI, NN, NW, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.1, b = 1, c = 2;
let RI = (NI / 3) / NDTPS;
let RN = (NN / 3) / NDTPS;
let RW = (NW / 3) / NDTPS;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S3_0041', 'S3', 41, 'PI_S3_31', 31, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Publikasi ilmiah dengan tema yang mendukung visi UPPS dan visi keilmuan program studi yang dihasilkan DTPS dalam 3 tahun terakhir.', null, '4a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2020807742#gid=2020807742, 4d|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=240407962#gid=240407962', 'Jika RI > a dan RN > b, maka Skor = 4
Faktor: a = 0,5 , b= 6 , c = 4.
RI = (NA4 + NB3) / NDTPS,
RN = (NA2 + NA3 + NB2) / NDTPS , 
RW = (NA1 + NB1) / NDTPS.
NA1 = Jumlah publikasi di jurnal nasional tidak terakreditasi. 
NA2 = Jumlah publikasi di jurnal nasional terakreditasi.
NA3 = Jumlah publikasi di jurnal internasional.
NA4 = Jumlah publikasi di jurnal internasional bereputasi.
NB1 = Jumlah publikasi di prosiding di seminar nasional/wilayah. 
NB2 = Jumlah prosiding tidak terindeks di seminar internasional.
NB3 = Jumlah prosiding terindeks Scopus / WoS di seminar internasional.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.
A = RI/a;
B = RN/b;
C = RW/c.
Jika RI ≥ a dan RN < b, maka RI = a, Jika RI < a dan RN ≥ b, maka RN = b, Jika RW ≥ c , maka RW = c.', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NA1', 'NA2', 'NA3', 'NA4', 'NB1', 'NB2', 'NB3', 'NDTPS']::text[], 'let {NA1, NA2, NA3, NA4, NB1, NB2, NB3, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

const a = 0.5, b = 6, c = 4;
let RI = (NA4 + NB3) / NDTPS;
let RN = (NA2 + NA3 + NB2) / NDTPS;
let RW = (NA1 + NB1) / NDTPS;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S3_0042', 'S3', 42, 'LP_S3_32', 32, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Luaran penelitian dan PkM yang mendukung Visi UPPS dan Visi Keilmuan program studi yang dihasilkan DTPS dalam 3 tahun terakhir.', null, '4a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2020807742#gid=2020807742, 4f-1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=145654576#gid=145654576, 4f-2|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1543550816#gid=1543550816, 4f-3|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=831795593#gid=831795593, 4f-4|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1054849619#gid=1054849619', 'Jika RLP ≥ 3 , maka Skor 4.
RLP = ((3 x NPaten) + 2 x (NTTG + NBC) + NHKI)) / NDTPS.
NPaten = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Paten, Paten Sederhana). 
NTTG = Jumlah luaran penelitian/PkM dalam bentuk Teknologi Tepat Guna, Produk
NBC = Jumlah  luaran penelitian/PkM yang diterbitkan dalam bentuk Buku ber-ISBN, Book Chapter. 
NHKI = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Pencatatan Ciptaan).
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.                               ', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NPaten', 'NTTG', 'NBC', 'NHKI', 'NDTPS']::text[], 'let {NPaten, NTTG, NBC, NHKI, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let RLP = ((3 * NPaten) + (2 * (NTTG + NBC)) + NHKI) / NDTPS;
return RLP >= 3 ? 4 : 2 + ((2 * RLP) / 3);', null),
  ('LAMTEK_S3_0043', 'S3', 43, 'PD_S3_33', 33, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Publikasi ilmiah dengan tema yang mendukung visi UPPS dan visi keilmuan program studi yang dihasilkan DTPS dalam 3 tahun terakhir.', null, '4d|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=240407962#gid=240407962', 'Jika PKDTPS ≥ 50%, maka skor 4.
PKDTPS = (NKDTPS / NDTPS) x 100%
PKDTPS = Persentase jumlah dosen yang memiliki karya ilmiah sebagai penulis pertama dan/atau penulis korespondensi di jurnal internasional bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE atau paten dalam tiga tahun terakhir.
NKDTPS = Jumlah dosen yang memiliki karya ilmiah sebagai penulis utama dan/atau penulis korespondensi di jurnal internasional bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE atau paten dalam tiga tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.                                ', true, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NKDTPS', 'NDTPS']::text[], 'let {NKDTPS, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let PKDTPS = NKDTPS / NDTPS;
return PKDTPS >= 0.50 ? 4 : 1 + (6 * PKDTPS);', null),
  ('LAMTEK_S3_0044', 'S3', 44, 'PS_S3_34', 34, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Persentase Karya ilmiah Bereputasi (PKIB) DTPS pada jurnal bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE yang disitasi dalam 3 tahun terakhir.', null, '4a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2020807742#gid=2020807742, 4i|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1184449376#gid=1184449376', 'Jika PKIB ≥ 50% , maka Skor = 4. 
PKIB = KIB / NDTPS.
KIB = Jumlah karya ilmiah DTPS pada jurnal bereputasi atau publikasi dalam prosiding internasional ber-ISSN/ISBN terindeks Scopus/IEEE Explore/SPIE yang disitasi dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['KIB', 'NDTPS']::text[], 'let {KIB, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let PKIB = KIB / NDTPS;
return PKIB >= 0.50 ? 4 : 2 + (4 * PKIB);', null),
  ('LAMTEK_S3_0045', 'S3', 45, 'RD_S3_35', 35, 'IV. Sumber Daya Manusia', 'Profil Dosen dan Tenaga Kependidikan, Beban Kerja dan Kinerja DTPS', '4.2. Beban kerja dan Kinerja DTPS', 'Kinerja DTPS', 'Persentase DTPS yang memiliki karya ilmiah sebagai penulis pertama dan/atau penulis korespondensi dalam mendukung keunggulan kompetitif UPPS dan Program studi.', null, '4h|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1230950746#gid=1230950746', 'Jika PRDTPS ≥ 2 , maka Skor = 4.
PRDTPS = NRD / NDTPS.
NRD = Jumlah pengakuan atas prestasi/kinerja DTPS yang relevan dengan bidang keahlian dalam 3 tahun terakhir.
NDTPS = Jumlah dosen tetap yang ditugaskan sebagai pengampu mata kuliah dengan bidang keahlian yang sesuai dengan kompetensi inti program studi yang diakreditasi.', false, false, 'Kuantitatif', 2.401818181818182, '=26.42/counta($D$36:$D$46)', array['NRD', 'NDTPS']::text[], 'let {NRD, NDTPS} = variabel;
if (NDTPS === 0 || !NDTPS) return 0;

let PRDTPS = NRD / NDTPS;
return PRDTPS >= 2 ? 4 : 2 + PRDTPS;', null),
  ('LAMTEK_S3_0046', 'S3', 46, 'SR_S3_36', 36, 'V. Sarana, Prasarana, dan Keselamatan Kesehatan Kerja dan Lingkungan (K3L)', null, null, 'Sarana dan Prasarana', 'I. Kecukupan dan mutu sarana dan prasarana untuk mendukung kegiatan akademik yang meliputi:
(1) Ketersediaan media  pembelajaran, perangkat elektronik, alat praktik laboratorium;
(2) Ketersediaan ruang mukim (residensi), ruang kerja bersama, laboratorium, dan perpustakaan;
(3) Kelayakan sarana dan prasarana; dan
(4) Kemudahan akses sarana dan prasarana.', 'I', '5a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=305028158#gid=305028158', 'Memenuhi empat unsur kecukupan serta mutu sarana dan prasarana kegiatan akademik.', false, false, 'Kualitatif', 4.373333333333333, '=6.56/counta($D$47:$D$49)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0047', 'S3', 47, 'SR_S3_36', 36, 'V. Sarana, Prasarana, dan Keselamatan Kesehatan Kerja dan Lingkungan (K3L)', null, null, 'Sarana dan Prasarana', 'II. Kecukupan dan mutu sarana dan prasarana untuk mendukung kegiatan non akademik yang meliputi:
(1) Pusat kesehatan, pusat layanan karir, pusat layanan konseling, dan fasilitas ibadah;
(2) Kelayakan sarana dan prasarana; dan
(3) Kemudahan akses sarana prasarana.', 'II', '5a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=305028158#gid=305028158', 'Memenuhi tiga unsur kecukupan serta mutu sarana dan prasarana kegiatan non akademik.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0048', 'S3', 48, 'KL_S3_37', 37, 'V. Sarana, Prasarana, dan Keselamatan Kesehatan Kerja dan Lingkungan (K3L)', null, null, 'Keselamatan Kesehatan Kerja dan Lingkungan (K3L) ', 'Keselamatan Kesehatan Kerja dan Lingkungan (K3L) yang meliputi:
(1) UPPS memiliki kebijakan dan tata kelola K3L yang mencakup komitmen untuk memenuhi peraturan K3L;
(2) Fasilitas K3L;
(3) Bukti sahih pelaksanaan K3L; dan
(4) Tinjauan secara berkala K3L dan pelaksanaannya.', null, '5b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=2080445881#gid=2080445881, 5c|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1698138843#gid=1698138843', 'Memenuhi empat unsur K3L.', false, false, 'Kualitatif', 2.1866666666666665, '=6.56/counta($D$47:$D$49)', '{}'::text[], null, null),
  ('LAMTEK_S3_0049', 'S3', 49, 'MA_S3_28', 38, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Mahasiswa asing', 'Persentase Mahasiswa Asing (PMA)', null, '6a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1873348411#gid=1873348411', 'Jika PMA ≥ 1%, maka Skor = 4', false, false, 'Kuantitatif', 1.43, '=11.44/counta($D$50:$D$57)', array['PMA']::text[], 'let {PMA} = variabel;
let val = PMA > 1 ? (PMA / 100) : PMA;
return val >= 0.01 ? 4 : 2 + (200 * val);', null),
  ('LAMTEK_S3_0050', 'S3', 50, 'IP_S3_39', 39, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'IPK Lulusan', 'IPK lulusan. RIPK = Rata-rata IPK lulusan dalam 3 tahun terakhir.', null, '6b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1368131020#gid=1368131020', 'Jika RIPK ≥ 3,50, maka Skor = 4', false, false, 'Kuantitatif', 1.43, '=11.44/counta($D$50:$D$57)', array['RIPK']::text[], 'let {RIPK} = variabel;
if (RIPK >= 3.50) return 4;
if (RIPK >= 3.00 && RIPK < 3.50) return (4 * RIPK) - 10;
return 0;', null),
  ('LAMTEK_S3_0051', 'S3', 51, 'PA_S3_40', 40, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Prestasi akademik mahasiswa', 'Prestasi mahasiswa di bidang akademik dalam 3 tahun terakhir.', null, '6a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1873348411#gid=1873348411, 6c1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1224764046#gid=1224764046', 'Jika RI > a dan RN > b, maka Skor = 4.
Faktor: a = 0,2% , b = 2% , c = 4%.
RI = NI / NM. RN = NN / NM. RW = NW / NM.
NI = Jumlah prestasi akademik internasional. 
NN = Jumlah prestasi akademik nasional.
NW = Jumlah prestasi akademik wilayah/lokal. 
NM = Jumlah mahasiswa pada saat TS.
A = RI/a;
B = RN/b;
C = RW/c
Jika RI ≥ a dan RN < b, maka RI = a. Jika RI < a dan RN ≥ b, maka RN = b. Jika RW ≥ c, maka RW = c.                                ', false, false, 'Kuantitatif', 1.43, '=11.44/counta($D$50:$D$57)', array['NI', 'NN', 'NW', 'NM']::text[], 'let {NI, NN, NW, NM} = variabel;
if (NM === 0 || !NM) return 0;

const a = 0.002, b = 0.02, c = 0.04;
let RI = NI / NM;
let RN = NN / NM;
let RW = NW / NM;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S3_0052', 'S3', 52, 'MS_S3_41', 41, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Masa studi', 'Masa studi. MS = Rata-rata masa studi lulusan (tahun).', null, '6d|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1028957927#gid=1028957927', 'Jika 2,5 < MS ≤ 3,5, maka Skor = 4', false, false, 'Kuantitatif', 1.43, '=11.44/counta($D$50:$D$57)', array['MS']::text[], 'let {MS} = variabel;
if (MS > 2.5 && MS <= 3.5) return 4;
if (MS > 3.5 && MS <= 6) return 1 + ((36 - ( 6 * MS)) / 5);
if (MS <= 2.5) return 0;
return 0;', null),
  ('LAMTEK_S3_0053', 'S3', 53, 'PL_S3_42', 42, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Persentase lulusan tepat waktu', 'Persentase kelulusan tepat waktu (PTW). Rumus perhitungan: PTW = ((b/a) x 100%)', null, '6d|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1028957927#gid=1028957927', 'PTW ≥ 60%', false, false, 'Kuantitatif', 1.43, '=11.44/counta($D$50:$D$57)', array['a', 'b']::text[], 'let {a, b} = variabel;
if (a === 0 || !a) return 0;

let PTW = b / a;
if (PTW >= 0.60) return 4;
if (PTW >= 0.10 && PTW < 0.60) return 1 + (((30 * PTW) - 3) / 5);
return 0;', null),
  ('LAMTEK_S3_0054', 'S3', 54, 'PI_S3_43', 43, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Publikasi ilmiah mahasiswa', 'Publikasi ilmiah mahasiswa, yang dihasilkan secara mandiri atau bersama DTPS, dengan judul yang relevan dengan bidang program studi dalam 3 tahun terakhir.', null, '6a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1873348411#gid=1873348411, 6e1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=855262026#gid=855262026', 'Jika RI > a dan RN > b maka Skor = 4
Faktor: a = 0,25 ,b = 30% , c = 90%.
RI = (NA4 + NB3) / NM,
RN = (NA2 + NA3 + NB2) / NM, RW = (NA1 + NB1) / NM.
NA1 = Jumlah publikasi mahasiswa di jurnal nasional tidak terakreditasi. 
NA2 = Jumlah publikasi mahasiswa di jurnal nasional terakreditasi.
NA3 = Jumlah publikasi mahasiswa di jurnal internasional.
NA4 = Jumlah publikasi mahasiswa di jurnal internasional bereputasi. 
NB1 = Jumlah publikasi di prosiding di seminar nasional/wilayah.
NB2 = Jumlah prosiding tidak terindeks di seminar internasional.
NB3 = Jumlah prosiding terindeks Scopus / WoS di seminar internasional. 
NM = Jumlah mahasiswa pada saat TS.
A = RI/a;
B = RN/b; C=RW/c.
Jika RI ≥ a dan RN < b, maka RI = a. Jika RI < a dan RN ≥ b, maka RN = b.
Jika RW ≥ c , maka RW = c.', true, false, 'Kuantitatif', 1.43, '=11.44/counta($D$50:$D$57)', array['NA1', 'NA2', 'NA3', 'NA4', 'NB1', 'NB2', 'NB3', 'NB4', 'NM']::text[], 'let {NA1, NA2, NA3, NA4, NB1, NB2, NB3, NB4, NM} = variabel;
if (NM === 0 || !NM) return 0;

const a = 0.25, b = 0.3, c = 0.9;
let RI = (NA4 + NB3) / NM;
let RN = (NA2 + NA3 + NB2) / NM;
let RW = (NA1 + NB1) / NM;

if (RI > a && RN > b) return 4;

if (RI >= a && RN < b) RI = a;
if (RI < a && RN >= b) RN = b;
if (RW >= c) RW = c;

let A = RI / a;
let B = RN / b;
let C = RW / c;

let skor = 3.75 * ((A + B + (C/2)) - (A * B) - ((A * C)/2) - ((B * C)/2) + ((A * B * C)/2));
return skor < 0 ? 0 : (skor > 4 ? 4 : skor);', null),
  ('LAMTEK_S3_0055', 'S3', 55, 'PM_S3_44', 44, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Publikasi ilmiah mahasiswa', 'Luaran penelitian dan PkM yang dihasilkan mahasiswa untuk mendukung visi UPPS dan Visi Keilmuan Program Studi, baik secara mandiri atau bersama DTPS dalam 3 tahun terakhir.', null, '6a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1873348411#gid=1873348411, 6e3-1|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1229716976#gid=1229716976, 6e3-2|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1322993814#gid=1322993814, 6e3-3|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=693657814#gid=693657814, 6e3-4|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1542165760#gid=1542165760', 'Jika NLP ≥ 3, maka Skor 4.
NLP = ((3 x NPaten) + 2 x (NTTG + NBC) + NHKI) / NM.
NPaten = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Paten, Paten Sederhana). 
NTTG = Jumlah luaran penelitian/PkM dalam bentuk Teknologi Tepat Guna, Produk
NBC = Jumlah  luaran penelitian/PkM yang diterbitkan dalam bentuk Buku ber-ISBN, Book Chapter.
NHKI = Jumlah luaran penelitian/PkM yang mendapat pengakuan HKI (Pencatatan Ciptaan).
NM = Jumlah mahasiswa pada saat TS.                                ', false, false, 'Kuantitatif', 1.43, '=11.44/counta($D$50:$D$57)', array['NPaten', 'NTTG', 'NBC', 'NHKI', 'NM']::text[], 'let {NPaten, NTTG, NBC, NHKI, NM} = variabel;
if (NM === 0 || !NM) return 0;

let NLP = ((3 * NPaten) + (2 * (NTTG + NBC)) + NHKI) / NM;
return NLP >= 3 ? 4 : ( 2 + (( 2 * NLP) / 3);', null),
  ('LAMTEK_S3_0056', 'S3', 56, 'TS_S3_45', 45, 'VI. Mahasiswa dan Luaran Mahasiswa', null, null, 'Tracer Study', 'Pelaksanaan tracer study yang mencakup 5 aspek sebagai berikut:
(1) Pelaksanaan tracer study terkoordinasi di tingkat PT;
(2) Kegiatan tracer study dilakukan secara reguler setiap tahun dan terdokumentasi;
(3) Isi kuesioner mencakup seluruh pertanyaan inti tracer study DIKTI;
(4) Ditargetkan pada seluruh populasi (lulusan TS-2 s.d. TS- 1); dan
(5) Hasilnya disosialisasikan dan digunakan untuk pengembangan kurikulum dan pembelajaran.', null, null, 'Tracer study yang dilakukan telah mencakup 5 aspek.', false, false, 'Kualitatif', 1.43, '=11.44/counta($D$50:$D$57)', '{}'::text[], null, null),
  ('LAMTEK_S3_0057', 'S3', 57, 'SP_S3_48', 46, 'VII. Sistem Penjaminan Mutu', null, null, 'Keberadaan unit penjaminan mutu dan komitmen pimpinan', 'I. Keberadaan unit penjaminan mutu UPPS dan komitmen pimpinan dengan keberadaan 4 aspek:
(1) Dokumen legal pembentukan unsur pelaksana penjaminan mutu;
(2) Dokumen legal bahwa auditor bersifat independen;
(3) Dokumen pelaksanaan audit mutu internal;
(4)Dokumen Rapat Tinjauan Manajemen (RTM).', 'I', null, 'UPPS memiliki aspek nomor (1) sampai dengan nomor (4).', false, false, 'Kualitatif', 5.53, '=16.59/counta($D$58:$D$63)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0058', 'S3', 58, 'SP_S3_48', 46, 'VII. Sistem Penjaminan Mutu', null, null, 'Ketersediaan perangkat SPMI dan pengakuan mutu eksternal', 'II. Ketersediaan perangkat SPMI yang minimal mencakup: 1. Kebijakan SPMI; 2. Pedoman penerapan siklus PPEPP standar pendidikan tinggi dalam SPMI; 3. Standar dan/atau kriteria, norma, acuan mutu penyelenggaraan pendidikan dan pengelolaan perguruan tinggi; dan 4. Tata cara pendokumentasian implementasi SPMI, serta sistem penjaminan mutu memiliki pengakuan mutu dari lembaga audit eksternal, lembaga akreditasi, dan lembaga sertifikasi.', 'II', '7a|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=916662420#gid=916662420', 'UPPS memiliki perangkat SPMI yang minimal mencakup: 1. Kebijakan SPMI; 2. Pedoman penerapan siklus PPEPP standar pendidikan tinggi dalam SPMI; 3. Standar dan/atau kriteria, norma, acuan mutu penyelenggaraan pendidikan dan pengelolaan perguruan tinggi; dan 4. Tata cara pendokumentasian implementasi SPMI yang lengkap dan dikembangkan secara berkelanjutan serta memiliki pengakuan mutu internasional.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0059', 'S3', 59, 'IK_S3_49', 47, 'VII. Sistem Penjaminan Mutu', null, null, 'Indikator Kinerja Tambahan (IKT)', 'IKT disusun sesuai dengan unsur:
(1) Tujuan strategis organisasi;
(2) Memberikan dampak positif dan terukur;
(3) Menunjukkan daya saing internasional;
(4) Telah diukur dan dianalisis untuk perbaikan UPPS dan Program studi.', null, null, 'Memenuhi  unsur (1), (2), (3), dan (4) IKT.', false, false, 'Kualitatif', 2.765, '=16.59/counta($D$58:$D$63)', '{}'::text[], null, null),
  ('LAMTEK_S3_0060', 'S3', 60, 'SM_S3_50', 48, 'VII. Sistem Penjaminan Mutu', null, null, 'Keterlaksanaan Penjaminan Mutu dan Audit Mutu Internal ', 'Keterlaksanaan Sistem Penjaminan Mutu Internal (SPMI) yang memenuhi aspek berikut:
(1) Tersedianya dokumen IKU dan IKT Pendidikan, Penelitian dan PkM;
(2)Terlaksananya siklus penjaminan mutu (siklus PPEPP);
(3) Bukti sahih efektivitas pelaksanaan penjaminan mutu; (4)Tersedianya bukti peningkatan standar.', null, '7b|https://docs.google.com/spreadsheets/d/1j-mRsPMhihlKAiMmVVjuNCnlc3Xi0vz1hLgNU8B2-4w/edit?gid=1487593377#gid=1487593377', 'UPPS dan PS telah melaksanakan SPMI yang memenuhi 4 aspek.', true, false, 'Kualitatif', 2.765, '=16.59/counta($D$58:$D$63)', '{}'::text[], null, null),
  ('LAMTEK_S3_0061', 'S3', 61, 'AK_S3_51', 49, 'VII. Sistem Penjaminan Mutu', null, null, 'Evaluasi Capaian Kinerja', 'Analisis ketercapaian atau ketidaktercapaian kinerja UPPS pada budaya, relevansi, akuntabilitas, dan diferensiasi misi yang memenuhi aspek:
 (1) Penggunaan metode yang tepat dalam mengukur kinerja;
 (2) Evaluasi indikator yang tidak tercapai dengan mencari akar masalah dan faktor pendukung ketercapaian;
 (3) Dilakukan proses tinjauan rutin hasil pengukuran kinerja;
 (4) Hasil pengukuran kinerja', null, null, 'Memenuhi  keempat aspek evaluasi capaian kinerja.', false, false, 'Kualitatif', 2.765, '=16.59/counta($D$58:$D$63)', '{}'::text[], null, null),
  ('LAMTEK_S3_0062', 'S3', 62, 'PK_S3_52', 50, 'VII. Sistem Penjaminan Mutu', null, null, 'Kepuasan Pemangku Kepentingan', 'Pengukuran kepuasan para pemangku kepentingan (mahasiswa, dosen, tenaga kependidikan, lulusan, pengguna, mitra industri, dan mitra lainnya) terhadap layanan manajemen, yang memenuhi aspek- aspek berikut:
(1) Menggunakan instrumen kepuasan yang sahih, andal, mudah digunakan;
(2) Dilaksanakan secara berkala, serta datanya terekam secara komprehensif;
(3) Dianalisis dengan metode yang tepat serta bermanfaat untuk pengambilan keputusan;
(4) Tingkat kepuasan dan umpan balik ditindaklanjuti untuk perbaikan dan peningkatan mutu luaran secara berkala dan tersistem;
(5) Dilakukan review terhadap pelaksanaan pengukuran kepuasan dosen dan mahasiswa, serta
(6) Hasilnya dipublikasikan dan mudah diakses oleh dosen dan mahasiswa.
', null, null, 'Unit pengelola melakukan pengukuran kepuasan layanan manajemen terhadap seluruh pemangku kepentingan dan memenuhi aspek (1) s.d (6).', false, false, 'Kualitatif', 2.765, '=16.59/counta($D$58:$D$63)', '{}'::text[], null, null),
  ('LAMTEK_S3_0063', 'S3', 63, 'AL_S3_53', 51, 'B. Program Pengembangan Berkelanjutan', null, null, 'Analisis Lingkungan Eksternal dalam Pengembangan UPPS dan Prodi serta analisis SWOT', 'I. Analisis lingkungan eksternal dalam pengembangan UPPS dan Program Studi.', 'I', null, 'UPPS melakukan analisis lingkungan makro dan mikro sebagai dasar menyusun analisis SWOT yang memenuhi aspek:
(1) Memperhatikan kondisi eksternal program studi yang terdiri atas lingkungan makro dan lingkungan mikro di tingkat nasional dan internasional.
(2) Lingkungan makro mencakup aspek kebijakan kebijakan eksternal, perkembangan ilmu pengetahuan dan teknologi serta lingkungan mikro yang mencakup aspek pesaing serta kebutuhan dunia usaha/industri.
(3) UPPS perlu menganalisis aspek- aspek dalam lingkungan makro dan lingkungan mikro yang relevan serta dapat mempengaruhi pengembangan UPPS dan program studi yang diakreditasi.
(4) UPPS harus mampu mengidentifikasi pengembangan program studi yang berkesesuaian untuk menghasilkan program- program pengembangan alternatif yang tepat.
', false, false, 'Kualitatif', 3.495, '=6.99/counta($D$64:$D$67)*2', '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0064', 'S3', 64, 'AL_S3_53', 51, 'B. Program Pengembangan Berkelanjutan', null, null, 'Analisis Lingkungan Eksternal dalam Pengembangan UPPS dan Prodi serta analisis SWOT', 'II. Ketepatan analisis SWOT yang mengacu pada lingkungan eksternal dan analisis SWOT setiap kriteria.', 'II', null, 'UPPS melakukan analisis SWOT memenuhi aspek-aspek sebagai berikut:
(1) Melakukan identifikasi kekuatan atau faktor pendorong, kelemahan atau faktor penghambat,peluang dan ancaman yang dihadapi UPPS dilakukan secara tepat;
(2) Memiliki keterkaitan dengan hasil analisis capaian kinerja;
(3) Merumuskan strategi pengembangan UPPS yang bersesuaian; dan
(4) Menghasilkan program- program pengembangan alternatif yang tepat.', false, false, 'Kualitatif', null, null, '{}'::text[], null, '(I + II) / 2'),
  ('LAMTEK_S3_0065', 'S3', 65, 'KD_S3_54', 52, 'B. Program Pengembangan Berkelanjutan', null, null, 'Tujuan Strategis Pengembangan', 'Ketepatan di dalam menetapkan tujuan strategis pengembangan.', null, null, 'UPPS menetapkan tujuan strategis pengembangan berdasarkan hasil analisis SWOT yang mempertimbangkan:
(1) Rencana aksi pimpinan dan kemampuan sumber daya UPPS;
(2) Kebutuhan jangka pendek dan jangka menengah UPPS;
(3) Tujuan dan rencana strategis UPPS yang berlaku;
(4) Aspirasi dari pemangku kepentingan internal dan eksternal; serta
(5) Program yang menjamin keberlanjutan.', false, false, 'Kualitatif', 1.7475, '=6.99/counta($D$64:$D$67)', '{}'::text[], null, null),
  ('LAMTEK_S3_0066', 'S3', 66, 'PP_S3_55', 53, 'B. Program Pengembangan Berkelanjutan', null, null, 'Program Pengembangan Berkelanjutan', 'UPPS memiliki kebijakan, ketersediaan sumber daya, kemampuan melaksanakan, dan kerealistikan program pengembangan berkelanjutan.', null, null, 'UPPS memiliki kebijakan dan upaya yang diturunkan ke dalam berbagai peraturan untuk menjamin keberlanjutan program yang mencakup:
(1) Alokasi sumber daya;
(2) Kemampuan melaksanakan program pengembangan;
(3) Rencana penjaminan mutu yang berkelanjutan; dan
(4) Keberadaan dukungan pemangku kepentingan eksternal.', false, false, 'Kualitatif', 1.7475, '=6.99/counta($D$64:$D$67)', '{}'::text[], null, null)
on conflict (id) do update set jenjang = excluded.jenjang, urutan = excluded.urutan, id_kriteria = excluded.id_kriteria, no = excluded.no, kelompok = excluded.kelompok, bagian = excluded.bagian, sub_bagian = excluded.sub_bagian, kriteria = excluded.kriteria, indikator = excluded.indikator, simbol = excluded.simbol, referensi = excluded.referensi, deskripsi_skor_4 = excluded.deskripsi_skor_4, syarat_unggul = excluded.syarat_unggul, tipe = excluded.tipe, bobot = excluded.bobot, bobot_rumus = excluded.bobot_rumus, var_kuantitatif = excluded.var_kuantitatif, rumus_indikator = excluded.rumus_indikator, rumus_kriteria = excluded.rumus_kriteria;

-- KOREKSI rumus rusak di spreadsheet (lihat docstring): LAMTEK_S3_0055 kurung tutup kurang satu
update akurasi.lamtek set rumus_indikator = replace(rumus_indikator, 'return NLP >= 3 ? 4 : ( 2 + (( 2 * NLP) / 3);', 'return NLP >= 3 ? 4 : (2 + ((2 * NLP) / 3));')
 where id = 'LAMTEK_S3_0055' and strpos(rumus_indikator, 'return NLP >= 3 ? 4 : ( 2 + (( 2 * NLP) / 3);') > 0;

-- IABEE → akurasi.iabee: 52 item
insert into akurasi.iabee (id, no_item, kriteria, sub_kriteria, sub_sub_kriteria, kriteria_evaluasi, referensi, bobot_perhatian) values
  ('IABEE_S1_0001', 1, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.1 Program harus menetapkan Profil Profesional Mandiri (PPM) yang digagaskan sebagai Tujuan Pendidikan Program, yang didasarkan pada konteks internal dan eksternal, dengan mempertimbangkan sumber daya, masukan pemangku kepentingan, kebutuhan, dan kepentingan lokal dan nasional.', null, 'Uraikan konteks internal dan eksternal yang melatarbelakangi penetapan PPM, misalnya visi misi dan nilai, arah strategi, kinerja dan kematangan, sumber daya, relevansi, kecenderungan ekonomi dan teknologi, standar dan regulasi, dan globalisasi.', null, null),
  ('IABEE_S1_0002', 2, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.1 Program harus menetapkan Profil Profesional Mandiri (PPM) yang digagaskan sebagai Tujuan Pendidikan Program, yang didasarkan pada konteks internal dan eksternal, dengan mempertimbangkan sumber daya, masukan pemangku kepentingan, kebutuhan, dan kepentingan lokal dan nasional.', null, 'Sebutkan pernyataan PPM Program yang mencakup penjelasan tentang kualifikasi dan atribut profesional yang dicita-citakan Progam untuk dicapai oleh lulusannya pada awal-awal masa karir sebagai profesional. ', null, null),
  ('IABEE_S1_0003', 3, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.1 Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) berdasarkan PPM yang hendak diwujudkan. CPL harus dikuasai oleh mahasiswa pada saat menyelesaikan studi.', 'Dengan mengacu pada Tabel Suplemen A1, jelaskan bagaimana CPL dapat mendukung terhadap PPM yang hendak diwujudkan.', 'Tabel Suplemen A1|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing', null),
  ('IABEE_S1_0004', 4, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.a.1 dan 1.2.a.2, jelaskan bagaimana CPL mencakup butir (a), yaitu kemampuan menerapkan pengetahuan matematika, ilmu-ilmu alam dan/atau ilmu material, teknologi informasi, dan keteknikan untuk membangun pemahaman tentang prinsip-prinsip keteknikan secara utuh.', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.a.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.a.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0005', 5, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.b.1 dan 1.2.b.2, jelaskan bagaimana CPL mencakup butir (b), yaitu kemampuan merancang komponen, sistem, dan/atau proses untuk memenuhi kebutuhan tertentu, yang memiliki kendala-kendala realistik berupa aspek legal, ekonomi, lingkungan, sosial-politik, kesehatan dan keselamatan, keberlanjutan, dan sumberdaya', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.b.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.b.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0006', 6, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.c.1 dan 1.2.c.2, jelaskan bagaimana CPL mencakup butir (c), yaitu kemampuan merancang dan melaksanakan percobaan laboratorium dan/atau lapangan, serta menganalisis dan menginterpretasikan data untuk menghasilkan keputusan keteknikan yang valid. ', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.d.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.c.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0007', 7, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.d.1 dan 1.2.d.2, jelaskan bagaimana CPL mencakup butir (d), yaitu kemampuan mengidentifikasi, merumuskan, menganalisa, dan memberikan solusi terhadap permasalahan keteknikan kompleks.', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.d.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.d.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0008', 8, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.e.1, jelaskan bagaimana CPL mencakup butir (e), yaitu kemampuan menerapkan metode, kecakapan, dan piranti keteknikan mutakhir yang diperlukan untuk praktik keteknikan, termasuk memahami keterbatasannya.', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.e.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.e.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0009', 9, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria  1.2.f.1 dan 1.2.f.2, jelaskan bagaimana CPL mencakup butir (f), yaitu kemampuan berkomunikasi secafa efektif dengan komunitas keteknikan maupun masyarakat umum, baik secara verbal maupun tertulis.', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.f.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.f.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0010', 10, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.g.1 dan 1.2.g.2, jelaskan bagaimana CPL mencakup butir (g), yaitu kemampuan untuk memahami dan menerapkan prinsip-prinsip manajemen keteknikan dan pengambilan keputusan berdasarkan prinsip ekonomi.', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.g.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.g.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0011', 11, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.h.1 dan 1.2.h.2, jelaskan bagaimana CPL mencakup butir (h) Kemampuan untuk bekerja sebagai ketua maupun anggota dalam tim multidisiplin dan multibudaya.', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.h.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.h.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0012', 12, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.i.1, jelaskan bagaimana CPL mencakup butir (i), yaitu kemampuan untuk bersikap akuntabel dan bertanggung jawab kepada masyarakat dan berpegang pada etika profesional dalam memberikan solusi terhadap permasalahan keteknikan.', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.i.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.i.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0013', 13, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.2 CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, dengan mengacu kepada penjelasan Panduan Kriteria.', 'Mengacu pada Tabel Suplemen A2 dan Panduan Kriteria 1.2.j.1 dan 1.2.j.2, jelaskan bagaimana CPL mencakup butir (j) yaitu kemampuan memahami kebutuhan, mempersiapkan, dan turut serta dalam pembelajaran sepanjang hayat, termasuk akses ke pengetahuan tentang isu-isu kontemporer yang relevan', 'Tabel Suplemen A2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Panduan Kriteria 1.2.j.1|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123, Panduan Kriteria 1.2.j.2|https://docs.google.com/spreadsheets/d/1ppBPFngYfAxipg9ARDFj_32UCR_-_2XVc2KhCRZntgQ/edit?gid=1645665123#gid=1645665123', null),
  ('IABEE_S1_0014', 14, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.2 Berdasarkan PPM yang digagaskan, Program harus menetapkan Capaian Pembelajaran Lulusan (CPL) yang harus dikuasai oleh mahasiswa pada saat menyelesaikan studi. CPL dimaksud harus mencakup aspek pengetahuan, kecakapan, dan sikap dengan tingkat kedalaman dan keluasan sebagaimana diuraikan dalam kompetensi-kompetensi lulusan butir (a) hingga (j) berikut, serta kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', '1.2.3 CPL dimaksud harus mencakup kompetensi tambahan yang diminta di dalam Kriteria Disiplin (bila ada).', 'Jelaskan apakah CPL telah mencakup capaian pembelajaran tambahan yang diminta oleh Kriteria Disiplin yang relevan (bila ada).', null, null),
  ('IABEE_S1_0015', 15, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.3 Program harus mempublikasikan PPM dan CPL kepada masyarakat luas dan harus menetapkan kebijakan dan prosedur kaji ulang berkala serta menindaklanjutinya secara konsisten.', null, 'Jelaskan bagaimana Program menyebarluaskan PPM dan CPL secara efektif kepada calon mahasiswa, mahasiswa, dosen, dan masyarakat umum.', null, null),
  ('IABEE_S1_0016', 16, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.3 Program harus mempublikasikan PPM dan CPL kepada masyarakat luas dan harus menetapkan kebijakan dan prosedur kaji ulang berkala serta menindaklanjutinya secara konsisten.', null, 'Uraikan kebijakan dan prosedur kaji ulang PPM dan CPL, mencakup input kaji ulang, interval waktu, dan keterlibatan pemangku kepentingan.', null, null),
  ('IABEE_S1_0017', 17, '1. Orientasi Profil Profesional dan Kompetensi Lulusan', '1.3 Program harus mempublikasikan PPM dan CPL kepada masyarakat luas dan harus menetapkan kebijakan dan prosedur kaji ulang berkala serta menindaklanjutinya secara konsisten.', null, 'Berikan bukti bahwa Program merekam dan memelihara input, proses, output, dan tindak lanjut kaji ulang dalam suatu sistem yang terdokumentasi.', null, null),
  ('IABEE_S1_0018', 18, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.1 Kurikulum telah mencakup bidang-bidang kajian berikut:
(a) Matematika dan ilmu alam yang sesuai dengan disiplin Program,
(b) Ilmu keteknikan dan teknologi yang sesuai dengan disiplin Program,
(c) Perancangan keteknikan dan eksperimen berbasis permasalahan,
(d) Teknologi informasi dan komunikasi, dan
(e) Pendidikan umum, yang mencakup kajian moralitas, etika, sosial-budaya, lingkungan, dan manajemen,
dengan proporsi beban pembelajaran (terhadap total SKS) untuk matematika dan ilmu alam minimum 20%, topik-topik keteknikan (ilmu keteknikan dan desain keteknikan) minimum 40%, dan pendidikan umum maksimum 30%, terlepas dari nama mata kuliahnya. Pengertian dan batasan tentang bidang-bidang kajian di atas merujuk pada penjelasan dalam Panduan Kriteria', 'Dengan mengacu pada Tabel Suplemen B1 dan dokumen kurikulum Program, jelaskan bidang-bidang kajian dan proporsi beban pembelajaran yang dicakup di dalam kurikulum Program.', 'Tabel Suplemen B1|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Dokumen Kurikulum Program', null),
  ('IABEE_S1_0019', 19, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.2 Kurikulum Program telah mencakup struktur kurikulum, kontribusi dan peta jalan setiap mata kuliah dalam membangun ketercapaian CPL selama masa studi, perencanaan proses pembelajaran, materi, organisasi, metode pembelajaran dan penyampaian, serta metode dan kriteria asesmennya.', 'Berikan bukti bahwa dokumen kurikulum Program telah mencakup struktur kurikulum, kontribusi dan peta jalan setiap mata kuliah dalam membangun ketercapaian CPL selama masa studi, perencanaan proses pembelajaran, materi, organisasi, metode pembelajaran dan penyampaian, serta metode dan kriteria asesmennya. Gunakan Tabel Suplemen B2 untuk menggambarkan peta jalan pembentukan CPL melalui mata kuliah dalam kurikulum.', 'Tabel Suplemen B2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing', null),
  ('IABEE_S1_0020', 20, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.2 Kurikulum Program telah mencakup struktur kurikulum, kontribusi dan peta jalan setiap mata kuliah dalam membangun ketercapaian CPL selama masa studi, perencanaan proses pembelajaran, materi, organisasi, metode pembelajaran dan penyampaian, serta metode dan kriteria asesmennya.', 'Demonstrasikan bagaimana kedalaman dan keluasan materi mata kuliah dan capaian pembelajaran mata kuliah (CPMK), beban SKS, silabus, metode pembelajaran dan penyampaian, serta metode asesmen dirancang dan dilaksanakan selaras dengan CPL yang ditetapkan.', null, null),
  ('IABEE_S1_0021', 21, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.2 Kurikulum Program telah mencakup struktur kurikulum, kontribusi dan peta jalan setiap mata kuliah dalam membangun ketercapaian CPL selama masa studi, perencanaan proses pembelajaran, materi, organisasi, metode pembelajaran dan penyampaian, serta metode dan kriteria asesmennya.', 'Demonstrasikan bagaimana kedalaman dan keluasan muatan dan persyaratan-persyaratan khusus di setiap bidang kajian kurikuler yang diuraikan dalam Kriteria Disiplin (bila ada) telah dipenuhi.', null, null),
  ('IABEE_S1_0022', 22, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.2 Kurikulum Program telah mencakup struktur kurikulum, kontribusi dan peta jalan setiap mata kuliah dalam membangun ketercapaian CPL selama masa studi, perencanaan proses pembelajaran, materi, organisasi, metode pembelajaran dan penyampaian, serta metode dan kriteria asesmennya.', 'Jelaskan bagaimana kurikulum memberikan kepada mahasiswa pengalaman praktik dan desain keteknikan dan pengalaman praktis di lingkungan kerja nyata.', null, null),
  ('IABEE_S1_0023', 23, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.2 Kurikulum Program telah mencakup struktur kurikulum, kontribusi dan peta jalan setiap mata kuliah dalam membangun ketercapaian CPL selama masa studi, perencanaan proses pembelajaran, materi, organisasi, metode pembelajaran dan penyampaian, serta metode dan kriteria asesmennya.', 'Demonstrasikan bagaimana kurikulum memberikan pengalaman kepada mahasiswa untuk mengintegrasikan pengetahuan, kecakapan, dan sikap yang telah diperoleh selama proses pembelajaran dalam suatu proyek desain utama (capstone project) sebagai kulminasi kurikulum, yang di dalamnya mahasiswa mendemonstrasikan kemampuan untuk mengembangkan solusi terhadap permasalahan keteknikan kompleks. Proyek ini seyogyanya memiliki beban kredit semester yang cukup signifikan dan menjadi salah satu pembuktian bagi ketercapaian banyak CPL', null, null),
  ('IABEE_S1_0024', 24, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.3 Pelaksanaan proses pembelajaran, asesmen ketercapaian CPMK, evaluasi dan tindak lanjut perbaikan mutu pembelajaran direkam dan dipelihara dalam suatu sistem yang terdokumentasi untuk memastikan implementasi kurikulum yang konsisten dan terkendali.', 'Berikan bukti bahwa pelaksanaan proses pembelajaran, asesmen ketercapaian CPMK, evaluasi dan tindak lanjut perbaikan mutu pembelajaran direkam dan dipelihara dalam suatu sistem yang terdokumentasi untuk memastikan implementasi kurikulum yang konsisten dan terkendali.', null, null),
  ('IABEE_S1_0025', 25, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.4 Program harus mengkomunikasikan kurikulum kepada dosen dan mahasiswa dan harus menetapkan kebijakan dan prosedur kaji ulang secara berkala serta menjalankannya secara konsisten.', 'Jelaskan bagaimana Program mengkomunikasikan kurikulum secara efektif kepada dosen dan mahasiswa.', null, null),
  ('IABEE_S1_0026', 26, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.4 Program harus mengkomunikasikan kurikulum kepada dosen dan mahasiswa dan harus menetapkan kebijakan dan prosedur kaji ulang secara berkala serta menjalankannya secara konsisten.', 'Uraikan kebijakan dan prosedur kaji ulang kurikulum secara berkala, mencakup input, proses, dan output kaji ulang, termasuk keterlibatan pemangku kepentingan.', null, null),
  ('IABEE_S1_0027', 27, '2. Implementasi Pembelajaran', '2.1 Program harus memastikan bahwa kurikulum akademik dirancang agar mencakup bidang-bidang kajian sebagaimana disebutkan dalam 2.1.1 butir (a)-(e) dan proses pembelajarannya dilaksanakan secara konsisten untuk mengantarkan mahasiswa mencapai CPL. Kurikulum dikomunikasikan secara memadai kepada dosen dan mahasiswa. Rancangan kurikulum dan bukti pelaksanaannya direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', '2.1.4 Program harus mengkomunikasikan kurikulum kepada dosen dan mahasiswa dan harus menetapkan kebijakan dan prosedur kaji ulang secara berkala serta menjalankannya secara konsisten.', 'Berikan bukti pelaksanaan kebijakan dan prosedur kaji ulang kurikulum secara berkala yang direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', null, null),
  ('IABEE_S1_0028', 28, '2. Implementasi Pembelajaran', '2.2 Program harus didukung dengan jumlah, kualifikasi dan kompetensi dosen yang memadai untuk menyelenggarakan kegiatan akademik. Program harus memastikan peran dan kontribusi dosen, memfasilitasi komunikasi antar dosen, dan memanfaatkan pengalaman akademik dan kompetensi dosen dalam rangka mendukung ketercapaian CPL.', '2.2.1 Program harus menyediakan jumlah, kualifikasi, dan kompetensi dosen yang memadai untuk mendukung kegiatan akademik dan penunjangnya.', 'Berikan analisis tentang kecukupan jumlah, kualifikasi dan kompetensi dosen untuk melayani kegiatan akademik dan pendukungnya sesuai dengan lingkup kurikulum Program dan permintaan Kriteria Disiplin (bila ada). Sebagai dasar analisis, gunakan Tabel Suplemen B4 yang merangkum informasi kegiatan dosen dan Tabel Suplemen B5 yang menyajikan curriculum vitae singkat  dosen.', 'Tabel Suplemen B4|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Tabel Suplemen B5|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing', null),
  ('IABEE_S1_0029', 29, '2. Implementasi Pembelajaran', '2.2 Program harus didukung dengan jumlah, kualifikasi dan kompetensi dosen yang memadai untuk menyelenggarakan kegiatan akademik. Program harus memastikan peran dan kontribusi dosen, memfasilitasi komunikasi antar dosen, dan memanfaatkan pengalaman akademik dan kompetensi dosen dalam rangka mendukung ketercapaian CPL.', '2.2.2 Program memastikan bahwa dosen berperan dan berkontribusi dalam pencapaian CPL melalui perencanaan, pelaksanaan, evaluasi dan perbaikan perkuliahan, serta pembimbingan mahasiswa dan bentuk kontribusi lainnya.', 'Program memastikan bahwa dosen berperan dan berkontribusi dalam pencapaian CPL melalui perencanaan, pelaksanaan, evaluasi dan perbaikan perkuliahan, serta pembimbingan mahasiswa dan bentuk kontribusi lainnya.', null, null),
  ('IABEE_S1_0030', 30, '2. Implementasi Pembelajaran', '2.2 Program harus didukung dengan jumlah, kualifikasi dan kompetensi dosen yang memadai untuk menyelenggarakan kegiatan akademik. Program harus memastikan peran dan kontribusi dosen, memfasilitasi komunikasi antar dosen, dan memanfaatkan pengalaman akademik dan kompetensi dosen dalam rangka mendukung ketercapaian CPL.', '2.2.3 Program harus memfasilitasi komunikasi yang baik antar dosen untuk membangun kerja sama yang erat dalam menyelenggarakan kegiatan akademik guna meningkatkan pencapaian CPL.', 'Jelaskan bagaimana Program memfasilitasi komunikasi antar dosen untuk membangun kerjasama yang erat dalam penyelenggaraan kegiatan akademik untuk meningkatkan penguasaan CPL.', null, null),
  ('IABEE_S1_0031', 31, '2. Implementasi Pembelajaran', '2.2 Program harus didukung dengan jumlah, kualifikasi dan kompetensi dosen yang memadai untuk menyelenggarakan kegiatan akademik. Program harus memastikan peran dan kontribusi dosen, memfasilitasi komunikasi antar dosen, dan memanfaatkan pengalaman akademik dan kompetensi dosen dalam rangka mendukung ketercapaian CPL.', '2.2.4 Program mendorong pemanfaatan pengetahuan dan pengalaman dosen dalam kegiatan penelitian, pengabdian kepada masyarakat, dan pengembangan kompetensi lainnya untuk meningkatkan kualitas pembelajaran.', 'Jelaskan bagaimana Program mendorong pemanfaatan pengetahuan dan pengalaman dosen dalam kegiatan-kegiatan penelitian, pengabdian kepada masyarakat, dan pengembangan kompetensi lainnya untuk meningkatkan kualitas pembelajaran.', null, null),
  ('IABEE_S1_0032', 32, '2. Implementasi Pembelajaran', '2.3 Program harus menetapkan sistem penerimaan mahasiswa, pemantauan kemajuan studi, dan penciptaan suasana akademik yang kondusif.', '2.3.1 Program harus memiliki kebijakan dan prosedur penerimaan mahasiswa, yang mencakup penetapan persyaratan dan proses seleksi mahasiswa baru, mahasiswa pindahan, pengakuan kredit, dan menjalankan kebijakan dan prosedur tersebut secara konsisten.', 'Jelaskan kebijakan dan prosedur untuk menerima mahasiswa, mencakup penetapan persyaratan dan proses seleksi mahasiswa baru, mahasiswa pindahan, dan pengakuan kredit, berikut bukti pelaksanaannya.', null, null),
  ('IABEE_S1_0033', 33, '2. Implementasi Pembelajaran', '2.3 Program harus menetapkan sistem penerimaan mahasiswa, pemantauan kemajuan studi, dan penciptaan suasana akademik yang kondusif.', '2.3.2 Program harus menetapkan dan menjalankan sistem pemantauan kemajuan studi dan evaluasi kinerja mahasiswa, serta memelihara rekaman proses dan hasilnya.', 'Jelaskan sistem yang diterapkan Program untuk memonitor dan mengevaluasi kemajuan belajar dan kinerja mahasiswa serta memelihara rekaman proses dan hasilnya.', null, null),
  ('IABEE_S1_0034', 34, '2. Implementasi Pembelajaran', '2.3 Program harus menetapkan sistem penerimaan mahasiswa, pemantauan kemajuan studi, dan penciptaan suasana akademik yang kondusif.', '2.3.3 Program harus membangun dan memelihara suasana akademik yang kondusif untuk keberhasilan pembelajaran.', 'Jelaskan bagaimana Program membangun dan memelihara suasana akademik yang kondusif bagi keberhasilan pembelajaran, antara lain melalui penyediaan layanan bimbingan dan konseling mahasiswa, bimbingan karir, mendorong kegiatan ko-kurikuler untuk membangun karakter dan soft-skills melalui kuliah tamu, studium generale, pelibatan mahasiswa dalam penelitian dosen, dan partisipasi dalam kegiatan kompetitif dan forum ilmiah.', null, null),
  ('IABEE_S1_0035', 35, '2. Implementasi Pembelajaran', '2.3 Program harus menetapkan sistem penerimaan mahasiswa, pemantauan kemajuan studi, dan penciptaan suasana akademik yang kondusif.', '2.3.4 Program harus berupaya menumbuhkan jiwa kewirausahaan mahasiswa guna membentuk dan memperkuat keterampilan-keterampilan hidup mereka.', 'Jelaskan bagaimana Program berupaya menumbuhkan jiwa kewirausahaan mahasiswa guna membentuk dan memperkuat keterampilan-keterampilan hidup mereka.', null, null),
  ('IABEE_S1_0036', 36, '2. Implementasi Pembelajaran', '2.4 Program harus memastikan ketersediaan, keterpeliharaan, kemutakhiran, dan keamanan sarana dan prasarana serta menumbuhkan budaya keselamatan dan kesehatan kerja dan lingkungan untuk mendukung proses pembelajaran yang efektif.', '2.4.1 Program harus memastikan penyediaan prasarana dan sarana fisik yang digunakan dalam proses pembelajaran dan kegiatan penunjang untuk menciptakan suasana akademik yang kondusif.', 'Paparkan prasarana dan fasilitas fisik yang digunakan dalam proses pembelajaran dan kegiatan pendukung terciptanya suasana akademik yang kondusif, misalnya perkantoran beserta perlengkapan pendukungnya (tata usaha dan kesekretariatan, dosen dan asisten), ruang kelas dan perlengkapan pendukungnya, laboratorium dan workshop, fasilitas komputasi, laboratorium lapangan dan teaching industry, perpustakaan, fasilitas olah raga, dan tempat ibadah.', null, null),
  ('IABEE_S1_0037', 37, '2. Implementasi Pembelajaran', '2.4 Program harus memastikan ketersediaan, keterpeliharaan, kemutakhiran, dan keamanan sarana dan prasarana serta menumbuhkan budaya keselamatan dan kesehatan kerja dan lingkungan untuk mendukung proses pembelajaran yang efektif.', '2.4.2 Program harus mengevaluasi fasilitas yang disediakan dari segi kecukupan, kemutakhiran, dan aksesibilitasnya oleh mahasiswa guna memastikan pembelajaran yang efektif dalam rangka pencapaian CPL.', 'Jelaskan hasil evaluasi Program tentang kecukupan, status keterpeliharaan, kemutakhiran fasilitas dan aksesibilitasnya oleh mahasiswa untuk menjamin pembelajaran yang efektif sesuai lingkup kurikulum menuju terpenuhinya CPL.', null, null),
  ('IABEE_S1_0038', 38, '2. Implementasi Pembelajaran', '2.4 Program harus memastikan ketersediaan, keterpeliharaan, kemutakhiran, dan keamanan sarana dan prasarana serta menumbuhkan budaya keselamatan dan kesehatan kerja dan lingkungan untuk mendukung proses pembelajaran yang efektif.', '2.4.3 Program harus menerapkan kebijakan dan prosedur untuk pemeliharaan dan pembaruan fasilitas serta prasarana.', 'Jelaskan bagaimana Program melaksanakan kebijakan dan prosedur pemeliharaan dan pemutakhiran sarana dan prasarana yang dipergunakan di dalam proses pembelajaran Program.', null, null),
  ('IABEE_S1_0039', 39, '2. Implementasi Pembelajaran', '2.4 Program harus memastikan ketersediaan, keterpeliharaan, kemutakhiran, dan keamanan sarana dan prasarana serta menumbuhkan budaya keselamatan dan kesehatan kerja dan lingkungan untuk mendukung proses pembelajaran yang efektif.', '2.4.4 Program harus memastikan bahwa fasilitas dan prasarana aman untuk digunakan serta berupaya membangun budaya keselamatan dan lingkungan kerja yang sehat.', 'Jelaskan bagaimana Program memastikan fasilitas dan prasarana pembelajaran dalam keadaan aman untuk digunakan dan mengupayakan terciptanya budaya keselamatan dan lingkungan kerja yang sehat.', null, null),
  ('IABEE_S1_0040', 40, '2. Implementasi Pembelajaran', '2.5 Institusi Pengelola Program (Institusi) harus berkomitmen dan bertanggung jawab untuk memastikan kegiatan pendidikan Program berjalan dengan efektif dan terjamin keberlanjutannya melalui suatu sistem tata kelola yang baik dan penyediaan sumber daya dan pendanaan yang memadai.', '2.5.1 Institusi harus membangun sistem tata kelola yang memastikan keterlibatan efektif para pimpinan Program dalam pengambilan keputusan yang berdampak pada mutu, keberlanjutan, dan pemenuhan Kriteria Akreditasi ini.', 'Jelaskan bagaimana Institusi membangun sistem tata kelola yang menjamin keterlibatan pimpinan Program secara efektif dalam pengambilan keputusan yang berdampak kepada mutu, keberlanjutan, dan pemenuhan Kriteria Akreditasi ini.', null, null),
  ('IABEE_S1_0041', 41, '2. Implementasi Pembelajaran', '2.5 Institusi Pengelola Program (Institusi) harus berkomitmen dan bertanggung jawab untuk memastikan kegiatan pendidikan Program berjalan dengan efektif dan terjamin keberlanjutannya melalui suatu sistem tata kelola yang baik dan penyediaan sumber daya dan pendanaan yang memadai.', '2.5.2 Institusi harus menetapkan dan melaksanakan kebijakan serta prosedur penganggaran untuk pelaksanaan kegiatan Program dan penyediaan sarana serta prasarana yang diperlukan.', 'Jelaskan bagaimana Institusi menetapkan dan melaksanakan kebijakan dan prosedur penganggaran untuk penyelenggaraan kegiatan Program serta penyediaan, pemeliharaan, pembaruan, dan penjaminan praktik berkeselamatan pada pemanfaatan sarana dan prasarana yang diperlukan.', null, null),
  ('IABEE_S1_0042', 42, '2. Implementasi Pembelajaran', '2.5 Institusi Pengelola Program (Institusi) harus berkomitmen dan bertanggung jawab untuk memastikan kegiatan pendidikan Program berjalan dengan efektif dan terjamin keberlanjutannya melalui suatu sistem tata kelola yang baik dan penyediaan sumber daya dan pendanaan yang memadai.', '2.5.3 Institusi harus mendukung penyediaan tenaga kependidikan serta pengembangan kompetensi profesional mereka.', 'Jelaskan bagaimana Institusi mendukung penyediaan tenaga kependidikan (administratif, instruksional, maupun teknikal) dan pengembangan kompetensi profesional mereka.', null, null),
  ('IABEE_S1_0043', 43, '2. Implementasi Pembelajaran', '2.5 Institusi Pengelola Program (Institusi) harus berkomitmen dan bertanggung jawab untuk memastikan kegiatan pendidikan Program berjalan dengan efektif dan terjamin keberlanjutannya melalui suatu sistem tata kelola yang baik dan penyediaan sumber daya dan pendanaan yang memadai.', '2.5.4 Institusi harus memfasilitasi Program dalam membangun jejaring dan kolaborasi dengan berbagai pihak, baik di dalam negeri maupun di luar negeri, untuk mendukung mutu pendidikan, penelitian, dan pengabdian kepada masyarakat.', 'Jelaskan bagaimana Institusi memfasilitasi Program dalam pengembangan jejaring dan kerjasama dengan berbagai pihak baik dalam dan luar negeri untuk mendukung kualitas pendidikan, penelitian, dan pengabdian kepada masyarakat.', null, 'Tinggi'),
  ('IABEE_S1_0044', 44, '3. Asesmen Capaian Pembelajaran', '3.1 Program harus memastikan bahwa proses asesmen CPL direncanakan dan dijalankan secara berkala dengan menggunakan metode yang tepat untuk setiap butir CPL. Metode tersebut mencakup penentuan indikator-indikator kinerja, cara pengukuran, jadwal rencana pengukuran, dan kriteria pemenuhannya.', '3.1.1 Program harus menetapkan indikator kinerja dan kriteria keberterimaan untuk setiap CPL yang telah ditetapkan sebagai acuan penilaian dan bukti pencapaian CPL.', 'Berdasarkan Tabel Suplemen C1, jelaskan indikator-indikator kinerja dan kriteria pemenuhan untuk setiap CPL yang telah ditetapkan oleh Program sebagai acuan pengukuran dan bukti ketercapaian CPL.', 'Tabel Suplemen C1|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing', null),
  ('IABEE_S1_0045', 45, '3. Asesmen Capaian Pembelajaran', '3.1 Program harus memastikan bahwa proses asesmen CPL direncanakan dan dijalankan secara berkala dengan menggunakan metode yang tepat untuk setiap butir CPL. Metode tersebut mencakup penentuan indikator-indikator kinerja, cara pengukuran, jadwal rencana pengukuran, dan kriteria pemenuhannya.', '3.1.2 Program harus menetapkan metode asesmen yang sesuai dan jadwal asesmen yang terencana untuk setiap CPL.', 'Berdasarkan Tabel Suplemen C1 dan C2, jelaskan metode pengukuran dan rencana jadwal asesmen untuk setiap butir CPL.', 'Tabel Suplemen C1|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing, Tabel Suplemen C2|https://docs.google.com/document/d/1oVokc6JrzGg2O-4vJ2A8c3Z6mE2PWij0xW8lUnxBYfM/edit?usp=sharing', null),
  ('IABEE_S1_0046', 46, '3. Asesmen Capaian Pembelajaran', '3.1 Program harus memastikan bahwa proses asesmen CPL direncanakan dan dijalankan secara berkala dengan menggunakan metode yang tepat untuk setiap butir CPL. Metode tersebut mencakup penentuan indikator-indikator kinerja, cara pengukuran, jadwal rencana pengukuran, dan kriteria pemenuhannya.', '3.1.3 Program harus memastikan bahwa proses dan hasil asemen CPL direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', 'Berikan bukti bahwa proses dan hasil asesmen CPL direkam dan dipelihara dalam suatu sistem terdokumentasi.', null, null),
  ('IABEE_S1_0047', 47, '3. Asesmen Capaian Pembelajaran', '3.2 Program harus menjamin bahwa setiap lulusannya memenuhi seluruh CPL yang ditetapkan dan persyaratan kelulusan lainnya.', '3.2.1 Program harus menerapkan kebijakan dan mekanisme untuk memastikan setiap lulusan mencapai CPL dan memenuhi persyaratan kelulusan lainnya.', 'Jelaskan kebijakan yang ditetapkan dan mekanisme yang dijalankan Program untuk memastikan setiap lulusan memenuhi CPL dan semua persyaratan kelulusan lainnya.', null, null),
  ('IABEE_S1_0048', 48, '3. Asesmen Capaian Pembelajaran', '3.2 Program harus menjamin bahwa setiap lulusannya memenuhi seluruh CPL yang ditetapkan dan persyaratan kelulusan lainnya.', '3.2.2 Pemenuhan persyaratan kelulusan direkam dan disimpan dalam suatu sistem yang terdokumentasi.', 'Berikan bukti bahwa pemenuhan persyaratan kelulusan direkam dan dipelihara dalam suatu sistem yang terdokumentasi.', null, null),
  ('IABEE_S1_0049', 49, '4. Perbaikan Mutu Berkelanjutan', '4.1 Program harus memastikan terjadinya proses peningkatan mutu secara berkala dan berkelanjutan, yang didasarkan pada hasil pengukuran ketercapaian CPL.', '4.1.1 Program harus melakukan analisis dan evaluasi secara berkala terhadap asesmen CPL, yang mencakup identifikasi permasalahan, tingkat pencapaian terhadap target kinerja yang telah ditetapkan, serta akar penyebabnya.', 'Berikan bukti bahwa Program telah melakukan analisis dan evaluasi periodik terhadap hasil pengukuran CPL yang mencakup identifikasi isu, pemenuhan target kinerja, dan akar masalahnya.', null, null),
  ('IABEE_S1_0050', 50, '4. Perbaikan Mutu Berkelanjutan', '4.1 Program harus memastikan terjadinya proses peningkatan mutu secara berkala dan berkelanjutan, yang didasarkan pada hasil pengukuran ketercapaian CPL.', '4.1.2 Program harus memanfaatkan hasil evaluasi pencapaian CPL untuk mengambil keputusan dalam rangka peningkatan mutu dan kinerja secara berkelanjutan.', 'Demonstrasikan bagaimana hasil evaluasi ketercapaian CPL digunakan oleh Program untuk mengambil keputusan-keputusan peningkatan mutu dan kinerja secara berkelanjutan, misalnya terkait capaian pembelajaran, kurikulum, metode pembelajaran dan asesmen, sumber daya, dan yang selainnya.', null, null),
  ('IABEE_S1_0051', 51, '4. Perbaikan Mutu Berkelanjutan', '4.2 Program harus memastikan bahwa keputusan-keputusan peningkatan mutu dilaksanakan dan dievaluasi efektivitasnya. Bukti implementasi peningkatan mutu dan evaluasi efektivitasnya direkam dan dipelihara dalam suatu sistem terdokumentasi dan dapat diakses oleh pihak-pihak yang berkepentingan.', '4.2.1 Program harus melaksanakan keputusan peningkatan mutu dan mengevaluasi efektivitasnya sebagai bukti penerapan siklus PDCA secara konsisten.', 'Berikan bukti bahwa keputusan-keputusan perbaikan mutu berkelanjutan berbasis CPL telah dilaksanakan dan dievaluasi efektivitasnya untuk menunjukkan bahwa siklus PDCA telah berjalan secara penuh.', null, null),
  ('IABEE_S1_0052', 52, '4. Perbaikan Mutu Berkelanjutan', '4.2 Program harus memastikan bahwa keputusan-keputusan peningkatan mutu dilaksanakan dan dievaluasi efektivitasnya. Bukti implementasi peningkatan mutu dan evaluasi efektivitasnya direkam dan dipelihara dalam suatu sistem terdokumentasi dan dapat diakses oleh pihak-pihak yang berkepentingan.', '4.2.2 Program harus memelihara sistem terdokumentasi atas pelaksanaan keputusan peningkatan mutu dan memastikan aksesibilitasnya.', 'Berikan bukti bahwa analisis, evaluasi, implementasi tindakan perbaikan, dan hasil evaluasi efektivitasnya terpelihara dalam suatu sistem terdokumentasi dan dapat diakses oleh pihak-pihak yang berkepentingan.', null, null)
on conflict (id) do update set no_item = excluded.no_item, kriteria = excluded.kriteria, sub_kriteria = excluded.sub_kriteria, sub_sub_kriteria = excluded.sub_sub_kriteria, kriteria_evaluasi = excluded.kriteria_evaluasi, referensi = excluded.referensi;

-- IABEExLAMTEK → akurasi.relasi: 7 grup (hanya bila tabel masih kosong)
do $$
begin
  if exists (select 1 from akurasi.relasi) then
    raise notice 'akurasi.relasi sudah berisi data — impor relasi dilewati.';
    return;
  end if;
  insert into akurasi.relasi (urutan, topik, iabee, lamtek_s1, lamtek_s2, lamtek_s3, tipe_dukungan, keterangan) values
    (1, 'Keterlibatan Pemangku Kepentingan (Kerja Sama)', array['IABEE_S1_0001', 'IABEE_S1_0016', 'IABEE_S1_0026', 'IABEE_S1_0043']::text[], '{}'::text[], array['LAMTEK_S2_0008', 'LAMTEK_S2_0009']::text[], '{}'::text[], 'Kuantitatif', null),
    (2, 'Dukungan Finansial & Penganggaran', array['IABEE_S1_0041']::text[], '{}'::text[], array['LAMTEK_S2_0012', 'LAMTEK_S2_0013', 'LAMTEK_S2_0014']::text[], '{}'::text[], 'Kuantitatif', null),
    (3, 'Kecukupan dan Kualifikasi Dosen (DTPS)', array['IABEE_S1_0028']::text[], '{}'::text[], array['LAMTEK_S2_0035', 'LAMTEK_S2_0036', 'LAMTEK_S2_0038', 'LAMTEK_S2_0045']::text[], '{}'::text[], 'Kuantitatif', null),
    (4, 'Integrasi Riset/PkM ke Pembelajaran', array['IABEE_S1_0031', 'IABEE_S1_0034']::text[], '{}'::text[], array['LAMTEK_S2_0031', 'LAMTEK_S2_0032', 'LAMTEK_S2_0034']::text[], '{}'::text[], 'Kuantitatif', null),
    (5, 'Produktivitas & Kinerja Dosen', array['IABEE_S1_0029', 'IABEE_S1_0040']::text[], '{}'::text[], array['LAMTEK_S2_0039', 'LAMTEK_S2_0040', 'LAMTEK_S2_0041', 'LAMTEK_S2_0042', 'LAMTEK_S2_0043', 'LAMTEK_S2_0044']::text[], '{}'::text[], 'Kuantitatif', null),
    (6, 'Prestasi & Luaran Mahasiswa', array['IABEE_S1_0034']::text[], '{}'::text[], array['LAMTEK_S2_0051', 'LAMTEK_S2_0055']::text[], '{}'::text[], 'Kuantitatif', null),
    (7, 'Kinerja dan Evaluasi Lulusan', array['IABEE_S1_0001', 'IABEE_S1_0049']::text[], '{}'::text[], array['LAMTEK_S2_0050', 'LAMTEK_S2_0052', 'LAMTEK_S2_0053', 'LAMTEK_S2_0057', 'LAMTEK_S2_0058']::text[], '{}'::text[], 'Kuantitatif', null);
end $$;

-- Link_Prioritas → akurasi.tautan_bukti: 0 tautan

-- Status Akreditasi → akurasi.status_akreditasi: 4 baris
insert into akurasi.status_akreditasi (urutan, prodi, lembaga, level, status, tanggal_diperoleh, tanggal_berakhir, sertifikat_drive_id) values
  (1, 'S1', 'IABEE', 'Internasional', 'Accredited', '2024-04-01', '2029-03-31', '1vfG4IvQuk62ylqJgUmEtz1HOWiqfpkYi'),
  (2, 'S1', 'LAM Teknik', 'Nasional', 'Unggul', '2024-12-21', '2029-12-20', '1fPSx0ixEBqujgxeIDZ7pYjh1U1VBGLGa'),
  (3, 'S2', 'LAM Teknik', 'Nasional', 'Unggul', '2025-08-14', '2030-08-20', '1aT-2tcFH9BlttlKMNcmb2hJY5MyT-ivV'),
  (4, 'S3', 'LAM Teknik', 'Nasional', 'Unggul', '2025-08-14', '2030-08-20', '1Gxy5088cXgbv95epsAafnymHMXOwQ44L')
on conflict (prodi, lembaga) do nothing;

-- Transaksi AKURASI → akurasi.simulasi: 4 simulasi
insert into akurasi.simulasi (kode, nama, instrumen, jenjang, total_skor, hasil, parameter, detail, dibuat_oleh, email_pembuat, created_at)
select 'SIM-20260501193457', 'Simulasi S2 Unggul', 'LAMTEK', 'S2', 399.96::numeric, 'UNGGUL 5 TAHUN', '{"NDTPS": 10, "NM": 5}'::jsonb, '{"LAMTEK_S2_0001": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0002": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0003": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0004": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0005": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0006": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0007": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0008": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "N1": 15, "N2": 15, "N3": 10}}, "LAMTEK_S2_0009": {"nilai": 4, "link": "", "vars": {"NI": 10, "NN": 10, "NW": 5, "NDTPS": 10}}, "LAMTEK_S2_0010": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0011": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0012": {"nilai": 4, "link": "", "vars": {"BOP": 30000000, "NDTPS": 10}}, "LAMTEK_S2_0013": {"nilai": 4, "link": "", "vars": {"DPD": 20000000, "NDTPS": 10}}, "LAMTEK_S2_0014": {"nilai": 4, "link": "", "vars": {"DPkMD": 4999998, "NDTPS": 10}}, "LAMTEK_S2_0015": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0016": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0017": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0018": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0019": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0020": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0021": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0022": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0023": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0024": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0025": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0026": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0027": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0028": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0029": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0030": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0031": {"nilai": 4, "link": "", "vars": {"NPMhs": 25, "NPD": 5, "NDTPS": 10}}, "LAMTEK_S2_0032": {"nilai": 4, "link": "", "vars": {"NTM": 5, "NPD": 5, "NDTPS": 10}}, "LAMTEK_S2_0033": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0034": {"nilai": 4, "link": "", "vars": {"NPKMhs": 5, "NPKD": 5, "NDTPS": 10}}, "LAMTEK_S2_0035": {"nilai": 4, "link": "", "vars": {"NDTPS": 10}}, "LAMTEK_S2_0036": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "NDGB": 7, "NDLK": 3}}, "LAMTEK_S2_0037": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0038": {"nilai": 4, "link": "", "vars": {"RBK": 12, "NDTPS": 10}}, "LAMTEK_S2_0039": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "NI": 15, "NN": 20, "NW": 5}}, "LAMTEK_S2_0040": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "NI": 10, "NN": 20, "NW": 5}}, "LAMTEK_S2_0041": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "NA1": 10, "NA2": 20, "NA3": 15, "NA4": 10, "NB1": 5, "NB2": 10, "NB3": 5}}, "LAMTEK_S2_0042": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "NPaten": 5, "NTTG": 4, "NBC": 5, "NHKI": 1}}, "LAMTEK_S2_0043": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "NKDTPS": 15}}, "LAMTEK_S2_0044": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "KIB": 10}}, "LAMTEK_S2_0045": {"nilai": 4, "link": "", "vars": {"NDTPS": 10, "NRD": 10}}, "LAMTEK_S2_0046": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0047": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0048": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0049": {"nilai": 4, "link": "", "vars": {"PMA": 1, "NDTPS": 10}}, "LAMTEK_S2_0050": {"nilai": 4, "link": "", "vars": {"RIPK": 3.5, "NDTPS": 10}}, "LAMTEK_S2_0051": {"nilai": 4, "link": "", "vars": {"NI": 10, "NN": 20, "NW": 25, "NM": 10, "NDTPS": 10}}, "LAMTEK_S2_0052": {"nilai": 4, "link": "", "vars": {"MS": 2, "NDTPS": 10}}, "LAMTEK_S2_0053": {"nilai": 4, "link": "", "vars": {"a": 10, "b": 60, "NDTPS": 10}}, "LAMTEK_S2_0054": {"nilai": 4, "link": "", "vars": {"NA1": 10, "NA2": 15, "NA3": 20, "NA4": 15, "NB1": 0, "NB2": 0, "NB3": 0, "NB4": 0, "NM": 5, "NDTPS": 10}}, "LAMTEK_S2_0055": {"nilai": 4, "link": "", "vars": {"NPaten": 5, "NTTG": 10, "NBC": 0, "NHKI": 0, "NM": 5, "NDTPS": 10}}, "LAMTEK_S2_0056": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0057": {"nilai": 4, "link": "", "vars": {"KBK": 60, "NDTPS": 10}}, "LAMTEK_S2_0058": {"nilai": 4, "link": "", "vars": {"ai": 50, "bi": 50, "ci": 20, "di": 20, "NDTPS": 10}}, "LAMTEK_S2_0059": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0060": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0061": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0062": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0063": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0064": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0065": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0066": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0067": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0068": {"nilai": 4, "link": "", "vars": {}}}'::jsonb, (select id from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id'), 'calvin.wijaya@mail.ugm.ac.id', timestamp '2026-05-01 19:34:58' at time zone 'Asia/Jakarta'
union all select 'SIM-20260505063653', 'Simulasi S2 Terakreditasi', 'LAMTEK', 'S2', 344.87::numeric, 'TERAKREDITASI', '{"NDTPS": 17, "NM": 80}'::jsonb, '{"LAMTEK_S2_0001": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0002": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0003": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0004": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0005": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0006": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0007": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0008": {"nilai": 2.94, "link": "", "vars": {"NDTPS": 17, "N1": 50, "N2": 0, "N3": 0, "NM": 80}}, "LAMTEK_S2_0009": {"nilai": 2.81, "link": "", "vars": {"NI": 0, "NN": 3, "NW": 50, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0010": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0011": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0012": {"nilai": 2.86, "link": "", "vars": {"BOP": 20000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0013": {"nilai": 2.8, "link": "", "vars": {"DPD": 14000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0014": {"nilai": 2.4, "link": "", "vars": {"DPkMD": 3000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0015": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0016": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0017": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0018": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0019": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0020": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0021": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0022": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0023": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0024": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0025": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0026": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0027": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0028": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0029": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0030": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0031": {"nilai": 2.71, "link": "", "vars": {"NPMhs": 30, "NPD": 70, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0032": {"nilai": 2.71, "link": "", "vars": {"NTM": 10, "NPD": 70, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0033": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0034": {"nilai": 2.67, "link": "", "vars": {"NPKMhs": 25, "NPKD": 90, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0035": {"nilai": 2, "link": "", "vars": {"NDTPS": 17, "NDTT": 1, "NDT": 0, "NM": 80}}, "LAMTEK_S2_0036": {"nilai": 2.5, "link": "", "vars": {"NDTPS": 17, "NDGB": 1, "NDLK": 2, "NM": 80}}, "LAMTEK_S2_0037": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0038": {"nilai": 3.25, "link": "", "vars": {"RBK": 17, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0039": {"nilai": 2.91, "link": "", "vars": {"NDTPS": 17, "NI": 1, "NN": 17, "NW": 10, "NM": 80}}, "LAMTEK_S2_0040": {"nilai": 2.94, "link": "", "vars": {"NDTPS": 17, "NI": 1, "NN": 17, "NW": 16, "NM": 80}}, "LAMTEK_S2_0041": {"nilai": 2.96, "link": "", "vars": {"NDTPS": 17, "NA1": 25, "NA2": 10, "NA3": 35, "NA4": 2, "NB1": 0, "NB2": 0, "NB3": 0, "NM": 80}}, "LAMTEK_S2_0042": {"nilai": 2.94, "link": "", "vars": {"NDTPS": 17, "NPaten": 1, "NTTG": 9, "NBC": 1, "NHKI": 1, "NM": 80}}, "LAMTEK_S2_0043": {"nilai": 2.76, "link": "", "vars": {"NDTPS": 17, "NKDTPS": 5, "NM": 80}}, "LAMTEK_S2_0044": {"nilai": 2.94, "link": "", "vars": {"NDTPS": 17, "KIB": 4, "NM": 80}}, "LAMTEK_S2_0045": {"nilai": 2.94, "link": "", "vars": {"NDTPS": 17, "NRD": 8, "NM": 80}}, "LAMTEK_S2_0046": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0047": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0048": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0049": {"nilai": 2, "link": "", "vars": {"PMA": 0, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0050": {"nilai": 2.8, "link": "", "vars": {"RIPK": 3.2, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0051": {"nilai": 2.78, "link": "", "vars": {"NM": 80, "NI": 0, "NN": 1, "NW": 2, "NDTPS": 17}}, "LAMTEK_S2_0052": {"nilai": 2.8, "link": "", "vars": {"MS": 3.1, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0053": {"nilai": 2.96, "link": "", "vars": {"a": 65, "b": 30, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0054": {"nilai": 2.88, "link": "", "vars": {"NM": 80, "NA1": 10, "NA2": 15, "NA3": 3, "NA4": 0, "NB1": 0, "NB2": 0, "NB3": 0, "NB4": 0, "NDTPS": 17}}, "LAMTEK_S2_0055": {"nilai": 0, "link": "", "vars": {"NM": 80}}, "LAMTEK_S2_0056": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0057": {"nilai": 2.93, "link": "", "vars": {"KBK": 44, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0058": {"nilai": 2.99, "link": "", "vars": {"ai": 20, "bi": 30, "ci": 40, "di": 49, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0059": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0060": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0061": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0062": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0063": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0064": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0065": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0066": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0067": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0068": {"nilai": 4, "link": "", "vars": {}}}'::jsonb, (select id from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id'), 'calvin.wijaya@mail.ugm.ac.id', timestamp '2026-05-05 06:36:54' at time zone 'Asia/Jakarta'
union all select 'SIM-20260505063706', 'UNGGUL 3 TAHUN', 'LAMTEK', 'S2', 371.43::numeric, 'UNGGUL 3 TAHUN', '{"NDTPS": 17, "NM": 80}'::jsonb, '{"LAMTEK_S2_0001": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0002": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0003": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0004": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0005": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0006": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0007": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0008": {"nilai": 3.47, "link": "", "vars": {"NDTPS": 17, "N1": 50, "N2": 9, "N3": 0, "NM": 80}}, "LAMTEK_S2_0009": {"nilai": 3.44, "link": "", "vars": {"NI": 0, "NN": 5, "NW": 50, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0010": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0011": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0012": {"nilai": 3.14, "link": "", "vars": {"BOP": 22000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0013": {"nilai": 3.2, "link": "", "vars": {"DPD": 16000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0014": {"nilai": 3.2, "link": "", "vars": {"DPkMD": 4000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0015": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0016": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0017": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0018": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0019": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0020": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0021": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0022": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0023": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0024": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0025": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0026": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0027": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0028": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0029": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0030": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0031": {"nilai": 3.17, "link": "", "vars": {"NPMhs": 38, "NPD": 70, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0032": {"nilai": 3.23, "link": "", "vars": {"NTM": 13, "NPD": 70, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0033": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0034": {"nilai": 3.13, "link": "", "vars": {"NPKMhs": 32, "NPKD": 90, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0035": {"nilai": 3.33, "link": "", "vars": {"NDTPS": 17, "NDTT": 1, "NDT": 4, "NM": 80}}, "LAMTEK_S2_0036": {"nilai": 3.18, "link": "", "vars": {"NDTPS": 17, "NDGB": 5, "NDLK": 2, "NM": 80}}, "LAMTEK_S2_0037": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0038": {"nilai": 3.25, "link": "", "vars": {"RBK": 17, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0039": {"nilai": 3.24, "link": "", "vars": {"NDTPS": 17, "NI": 2, "NN": 17, "NW": 10, "NM": 80}}, "LAMTEK_S2_0040": {"nilai": 3.26, "link": "", "vars": {"NDTPS": 17, "NI": 2, "NN": 17, "NW": 16, "NM": 80}}, "LAMTEK_S2_0041": {"nilai": 3.02, "link": "", "vars": {"NDTPS": 17, "NA1": 33, "NA2": 10, "NA3": 35, "NA4": 2, "NB1": 0, "NB2": 0, "NB3": 0, "NM": 80}}, "LAMTEK_S2_0042": {"nilai": 3.41, "link": "", "vars": {"NDTPS": 17, "NPaten": 5, "NTTG": 9, "NBC": 1, "NHKI": 1, "NM": 80}}, "LAMTEK_S2_0043": {"nilai": 3.47, "link": "", "vars": {"NDTPS": 17, "NKDTPS": 7, "NM": 80}}, "LAMTEK_S2_0044": {"nilai": 3.41, "link": "", "vars": {"NDTPS": 17, "KIB": 6, "NM": 80}}, "LAMTEK_S2_0045": {"nilai": 3.41, "link": "", "vars": {"NDTPS": 17, "NRD": 12, "NM": 80}}, "LAMTEK_S2_0046": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0047": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0048": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0049": {"nilai": 4, "link": "", "vars": {"PMA": 1, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0050": {"nilai": 3.2, "link": "", "vars": {"RIPK": 3.3, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0051": {"nilai": 3.05, "link": "", "vars": {"NM": 80, "NI": 0, "NN": 1, "NW": 9, "NDTPS": 17}}, "LAMTEK_S2_0052": {"nilai": 3.2, "link": "", "vars": {"MS": 2.9, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0053": {"nilai": 3.45, "link": "", "vars": {"a": 57, "b": 30, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0054": {"nilai": 3.45, "link": "", "vars": {"NM": 80, "NA1": 19, "NA2": 15, "NA3": 3, "NA4": 2, "NB1": 3, "NB2": 3, "NB3": 0, "NB4": 0, "NDTPS": 17}}, "LAMTEK_S2_0055": {"nilai": 3.11, "link": "", "vars": {"NM": 80, "NPaten": 10, "NTTG": 7, "NBC": 9, "NHKI": 27, "NDTPS": 17}}, "LAMTEK_S2_0056": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0057": {"nilai": 3.47, "link": "", "vars": {"KBK": 52, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0058": {"nilai": 3.15, "link": "", "vars": {"ai": 24, "bi": 30, "ci": 40, "di": 49, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0059": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0060": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0061": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0062": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0063": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0064": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0065": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0066": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0067": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0068": {"nilai": 4, "link": "", "vars": {}}}'::jsonb, (select id from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id'), 'calvin.wijaya@mail.ugm.ac.id', timestamp '2026-05-05 06:37:06' at time zone 'Asia/Jakarta'
union all select 'SIM-20260505063726', 'UNGGUL 5 TAHUN', 'LAMTEK', 'S2', 372.87::numeric, 'UNGGUL 5 TAHUN', '{"NDTPS": 17, "NM": 80}'::jsonb, '{"LAMTEK_S2_0001": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0002": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0003": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0004": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0005": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0006": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0007": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0008": {"nilai": 3.47, "link": "", "vars": {"NDTPS": 17, "N1": 50, "N2": 9, "N3": 0, "NM": 80}}, "LAMTEK_S2_0009": {"nilai": 3.44, "link": "", "vars": {"NI": 0, "NN": 5, "NW": 50, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0010": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0011": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0012": {"nilai": 3.14, "link": "", "vars": {"BOP": 22000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0013": {"nilai": 3.2, "link": "", "vars": {"DPD": 16000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0014": {"nilai": 3.2, "link": "", "vars": {"DPkMD": 4000000, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0015": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0016": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0017": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0018": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0019": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0020": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0021": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0022": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0023": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0024": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0025": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0026": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0027": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0028": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0029": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0030": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0031": {"nilai": 3.17, "link": "", "vars": {"NPMhs": 38, "NPD": 70, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0032": {"nilai": 3.23, "link": "", "vars": {"NTM": 13, "NPD": 70, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0033": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0034": {"nilai": 3.13, "link": "", "vars": {"NPKMhs": 32, "NPKD": 90, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0035": {"nilai": 3.33, "link": "", "vars": {"NDTPS": 17, "NDTT": 1, "NDT": 4, "NM": 80}}, "LAMTEK_S2_0036": {"nilai": 3.18, "link": "", "vars": {"NDTPS": 17, "NDGB": 5, "NDLK": 2, "NM": 80}}, "LAMTEK_S2_0037": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0038": {"nilai": 3.25, "link": "", "vars": {"RBK": 17, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0039": {"nilai": 3.24, "link": "", "vars": {"NDTPS": 17, "NI": 2, "NN": 17, "NW": 10, "NM": 80}}, "LAMTEK_S2_0040": {"nilai": 3.26, "link": "", "vars": {"NDTPS": 17, "NI": 2, "NN": 17, "NW": 16, "NM": 80}}, "LAMTEK_S2_0041": {"nilai": 3.02, "link": "", "vars": {"NDTPS": 17, "NA1": 33, "NA2": 10, "NA3": 35, "NA4": 2, "NB1": 0, "NB2": 0, "NB3": 0, "NM": 80}}, "LAMTEK_S2_0042": {"nilai": 3.41, "link": "", "vars": {"NDTPS": 17, "NPaten": 5, "NTTG": 9, "NBC": 1, "NHKI": 1, "NM": 80}}, "LAMTEK_S2_0043": {"nilai": 3.82, "link": "", "vars": {"NDTPS": 17, "NKDTPS": 8, "NM": 80}}, "LAMTEK_S2_0044": {"nilai": 3.41, "link": "", "vars": {"NDTPS": 17, "KIB": 6, "NM": 80}}, "LAMTEK_S2_0045": {"nilai": 3.41, "link": "", "vars": {"NDTPS": 17, "NRD": 12, "NM": 80}}, "LAMTEK_S2_0046": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0047": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0048": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0049": {"nilai": 4, "link": "", "vars": {"PMA": 1, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0050": {"nilai": 3.2, "link": "", "vars": {"RIPK": 3.3, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0051": {"nilai": 3.05, "link": "", "vars": {"NM": 80, "NI": 0, "NN": 1, "NW": 9, "NDTPS": 17}}, "LAMTEK_S2_0052": {"nilai": 3.2, "link": "", "vars": {"MS": 2.9, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0053": {"nilai": 3.45, "link": "", "vars": {"a": 57, "b": 30, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0054": {"nilai": 3.7, "link": "", "vars": {"NM": 80, "NA1": 24, "NA2": 15, "NA3": 3, "NA4": 2, "NB1": 3, "NB2": 3, "NB3": 5, "NB4": 0, "NDTPS": 17}}, "LAMTEK_S2_0055": {"nilai": 3.11, "link": "", "vars": {"NM": 80, "NPaten": 10, "NTTG": 7, "NBC": 9, "NHKI": 27, "NDTPS": 17}}, "LAMTEK_S2_0056": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0057": {"nilai": 3.67, "link": "", "vars": {"KBK": 55, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0058": {"nilai": 3.15, "link": "", "vars": {"ai": 24, "bi": 30, "ci": 40, "di": 49, "NDTPS": 17, "NM": 80}}, "LAMTEK_S2_0059": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0060": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0061": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0062": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0063": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0064": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0065": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0066": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0067": {"nilai": 4, "link": "", "vars": {}}, "LAMTEK_S2_0068": {"nilai": 4, "link": "", "vars": {}}}'::jsonb, (select id from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id'), 'calvin.wijaya@mail.ugm.ac.id', timestamp '2026-05-05 06:37:27' at time zone 'Asia/Jakarta'
on conflict (kode) do nothing;
-- pembuat yang baru terdaftar di core.orang setelah impor pertama
update akurasi.simulasi s set dibuat_oleh = o.id from core.orang o where s.dibuat_oleh is null and o.email = s.email_pembuat;

commit;
