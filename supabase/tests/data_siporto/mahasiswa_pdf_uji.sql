-- Data REKAAN untuk uji PDF portofolio mahasiswa (uji_ui_siporto.py bagian 8 & 9). Tidak memuat data pribadi.
--   22/111111/TK/11111   S1, nama kapital semua, 6 MK, seluruh 36 PI K2021 terisi, BoK 5 bidang
--   23/222222/PTK/22222  S2, 2 MK, tanpa pemetaan BoK, deskripsi CPL S2 kosong
--   22/333333/TK/33333   S1, nama sangat panjang, 1 MK dengan 4 PI (sebagian besar CPL belum terukur)
--   22/111111/TL/11111   S1, NIU sama dengan mahasiswa pertama (NIM salah ketik), 1 MK
--   24/444444/PTK/44444  S2, hanya PI c1: tidak punya nilai bila lensa S2-2026 (rekaan 16_uji: CPL a–b) dipilih
--   26/555555/PTK/55555  S2 angkatan 2026: kurikulum bawaannya S2-2026, berbeda dari dua mahasiswa S2 lain
insert into siporto.mahasiswa (nim, nama, jenjang) values
  ('22/111111/TK/11111', 'MF. UJI ''AZZAM AL-LENGKAP', 'S1'),
  ('23/222222/PTK/22222', 'Magister Uji', 'S2'),
  ('22/333333/TK/33333', 'Raden Mas Mahasiswa Dengan Nama Yang Sangat Panjang Sekali Kusumaningrat', 'S1'),
  ('22/111111/TL/11111', 'Mf. Uji ''Azzam Al-Lengkap', 'S1'),
  ('24/444444/PTK/44444', 'Magister Kosong', 'S2'),
  ('26/555555/PTK/55555', 'Magister Baru', 'S2')
on conflict (nim) do nothing;

insert into siporto.mata_kuliah (kurikulum_id, kode, nama, sks) values
  ('S1-2021', 'UJIPDF01', 'Uji PDF Hidrografi', 3), ('S1-2021', 'UJIPDF02', 'Uji PDF Fotogrametri', 2),
  ('S1-2021', 'UJIPDF03', 'Uji PDF Kadaster', 3),   ('S1-2021', 'UJIPDF04', 'Uji PDF Geodesi', 2),
  ('S1-2021', 'UJIPDF05', 'Uji PDF Keteknikan', 4), ('S1-2021', 'UJIPDF06', 'Uji PDF Terpadu', 2),
  ('S1-2021', 'UJIPDF07', 'Uji PDF Sedikit', 2),
  ('S2-2021', 'UJIPDF21', 'Uji PDF Magister Satu', 3), ('S2-2021', 'UJIPDF22', 'Uji PDF Magister Dua', 2);

insert into siporto.bok (mk_id, bidang, sub, bobot)
select m.id, b.bidang, b.sub, b.bobot
from (values
  ('UJIPDF01', 'Survei Hidrografi', 'Pemetaan Batimetri', 40), ('UJIPDF01', 'Survei Hidrografi', 'Akustik & Pemodelan', 30), ('UJIPDF01', 'Survei Hidrografi', 'Rekayasa Lepas Pantai', 30),
  ('UJIPDF02', 'Fotogrametri & PJ', 'Fotogrametri Digital', 50), ('UJIPDF02', 'Fotogrametri & PJ', 'Sensor Aktif', 30), ('UJIPDF02', 'Fotogrametri & PJ', 'Pengolahan Citra', 20),
  ('UJIPDF03', 'Kadaster & Geoinformatika', 'Pengukuran Bidang', 40), ('UJIPDF03', 'Kadaster & Geoinformatika', 'Analisis Spasial', 35), ('UJIPDF03', 'Kadaster & Geoinformatika', 'Manajemen Pertanahan', 25),
  ('UJIPDF04', 'Geodesi Geometri & Fisis', 'Matematika Dasar', 30), ('UJIPDF04', 'Geodesi Geometri & Fisis', 'Kerangka Referensi', 30), ('UJIPDF04', 'Geodesi Geometri & Fisis', 'Penentuan Posisi Satelit', 25), ('UJIPDF04', 'Geodesi Geometri & Fisis', 'Medan Gaya Berat', 15),
  ('UJIPDF05', 'Survei Keteknikan', 'Survei Konstruksi', 40), ('UJIPDF05', 'Survei Keteknikan', 'Praktik Terpadu', 40), ('UJIPDF05', 'Survei Keteknikan', 'Survei Jalan & Saluran', 20),
  ('UJIPDF06', 'Survei Keteknikan', 'Riset & Publikasi', 60), ('UJIPDF06', 'Kadaster & Geoinformatika', 'Web GIS', 40),
  ('UJIPDF07', 'Survei Keteknikan', 'Manajemen', 100)
) b(kode, bidang, sub, bobot) join siporto.mata_kuliah m on m.kode = b.kode;

insert into siporto.penawaran (semester, mk_id) select '2025-1', id from siporto.mata_kuliah where kode like 'UJIPDF%';
insert into siporto.portofolio (penawaran_id, kelas, sumber)
select w.id, 'A', 'impor' from siporto.penawaran w join siporto.mata_kuliah m on m.id = w.mk_id where m.kode like 'UJIPDF%';

-- nilai: tiap PI muncul di dua MK (S1: UJIPDF01–06), nilainya tetap dan mudah dihitung ulang
insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
select p.id, '22/111111/TK/11111', x.kode, round(45 + (x.no * 37 % 50) + g.i * 0.25, 2)
from (select kode, row_number() over (order by kode) as no from siporto.pi where kurikulum_id = 'S1-2021') x
cross join generate_series(1, 6) g(i)
join siporto.mata_kuliah m on m.kode = 'UJIPDF0' || g.i
join siporto.penawaran w on w.mk_id = m.id join siporto.portofolio p on p.penawaran_id = w.id
where x.no % 6 in (g.i % 6, (g.i + 2) % 6);

insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
select p.id, '23/222222/PTK/22222', x.kode, round(60 + (x.no * 7 % 35) + 0.5, 2)
from (select kode, row_number() over (order by kode) as no from siporto.pi where kurikulum_id = 'S2-2021') x
join siporto.mata_kuliah m on m.kode = case when x.no % 2 = 0 then 'UJIPDF21' else 'UJIPDF22' end
join siporto.penawaran w on w.mk_id = m.id join siporto.portofolio p on p.penawaran_id = w.id;

insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
select p.id, '22/333333/TK/33333', v.pi, v.nilai
from (values ('a1', 81.25), ('a2', 64.5), ('c1', 88.52), ('c2', 94.31)) v(pi, nilai)   -- rerata c = 91,415 → 91,42; di JavaScript menjadi 91,41499999999999
join siporto.mata_kuliah m on m.kode = 'UJIPDF07'
join siporto.penawaran w on w.mk_id = m.id join siporto.portofolio p on p.penawaran_id = w.id;

insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
select p.id, v.nim, v.pi, v.nilai
from (values ('UJIPDF07', '22/111111/TL/11111', 'a1', 77), ('UJIPDF21', '24/444444/PTK/44444', 'c1', 80),
             ('UJIPDF21', '26/555555/PTK/55555', 'a1', 82), ('UJIPDF21', '26/555555/PTK/55555', 'b1', 68)) v(kode, nim, pi, nilai)
join siporto.mata_kuliah m on m.kode = v.kode
join siporto.penawaran w on w.mk_id = m.id join siporto.portofolio p on p.penawaran_id = w.id;
