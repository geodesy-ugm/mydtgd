-- Data REKAAN untuk uji Simulasi Jadwal (34_uji_jadwal.sql, uji_jadwal_aturan.js, uji_ui_jadwal.py). Tanpa data pribadi.
-- Dijalankan sebagai postgres di DB "t" buatan db_jadwal.sh. Aman dijalankan ulang.
insert into core.orang (email, nama) values
 ('sigitm@ugm.ac.id','Sigit Uji'), ('geodesi@ugm.ac.id','Official Uji'), ('adminruang@ugm.ac.id','Admin Ruang Uji'), ('lihatjadwal@ugm.ac.id','Pemantau Uji'),
 ('dosen.aaa@ugm.ac.id','Andi Rekaan'), ('dosen.bbb@ugm.ac.id','Budi Rekaan'), ('dosen.ccc@ugm.ac.id','Citra Rekaan')
on conflict do nothing;
insert into core.orang (nama, aktif) select 'Purnama Rekaan', false where not exists (select 1 from core.orang where nama = 'Purnama Rekaan');
insert into core.tendik (orang_id) select id from core.orang where email in ('sigitm@ugm.ac.id','adminruang@ugm.ac.id','lihatjadwal@ugm.ac.id') on conflict do nothing;
insert into core.dosen (orang_id, kode_dosen, nama_gelar, status)
select o.id, v.k, v.n, v.s from (values ('Andi Rekaan','AAA','Dr. Andi Rekaan','Aktif'), ('Budi Rekaan','BBB','Dr. Budi Rekaan','Aktif'), ('Citra Rekaan','CCC','Dr. Citra Rekaan','Aktif'),
  ('Purnama Rekaan',null,'Dr. Purnama Rekaan','Pensiun')) v(o,k,n,s) join core.orang o on o.nama = v.o on conflict do nothing;
insert into core.akses (orang_id, aplikasi_id, level) select id, 'pesanruang', 'admin' from core.orang where email = 'adminruang@ugm.ac.id' on conflict do nothing;
insert into core.akses (orang_id, aplikasi_id, level) select id, 'jadwal', 'pemantau' from core.orang where email = 'lihatjadwal@ugm.ac.id' on conflict do nothing;

insert into siporto.mata_kuliah (kurikulum_id, kode, nama, sks, semester, sifat, sumber_sipintas)
select v.* from (values
 ('S1-2026','TKGD262101','Fisika Uji',2,1,'W',null), ('S1-2026','TKGD262301','Kartografi Uji',2,3,'W',null),
 ('S1-2026','TKGD262201','Kalkulus Uji',2,2,'W',null), ('S1-2026','TKGD262204','Hitung Perataan Uji',3,2,'W',null),
 ('S1-2026','TKGD262205','Pemrograman Komputer',3,2,'W',null), ('S1-2026','TKGD262207','Praktikum Survei Uji',1,2,'W',null),
 ('S1-2026','TKGD262401','Proyeksi Peta Uji',3,4,'W',null), ('S1-2026','TKGD262402','Sistem Informasi Geografis',2,4,'W',null),
 ('S1-2026','TKGD262403','Praktikum Sistem Informasi Geografis',1,4,'W',null), ('S1-2026','TKGD262404','Geodesi Uji',2,4,'W',null),
 ('S1-2026','TKGD262601','Kecerdasan Uji',2,null,'PW',null), ('S1-2026','TKGD262602','Infrastruktur Uji',2,null,'PW',null), ('S1-2026','TKGD262603','Aplikasi Uji',3,null,'P',null),
 ('S1-2026','UNKU260001','Agama Uji Satu',2,6,'U',null), ('S1-2026','UNKU260002','Agama Uji Dua',2,6,'U',null),
 ('S1-2026','TKGD262802','Skripsi',4,8,'W','skripsi'), ('S1-2026','TKGD262299','MK Uji Tanpa SKS',null,2,'W',null),
 ('S1-2021','TKD214711','Pilihan Lama Uji',2,null,null,null),
 ('S2-2021','TKD226104','Estimasi Uji',2,null,null,null), ('S2-2021','TKD226201','Referensi Uji',3,null,null,null), ('S3-2021','TKD228101','Metodologi Doktor Uji',3,null,null,null)
) v(kurikulum_id, kode, nama, sks, semester, sifat, sumber_sipintas)
where not exists (select 1 from siporto.mata_kuliah m where m.kurikulum_id = v.kurikulum_id and m.kode = v.kode);

-- Pembagian Beban Mengajar Genap 2026/2027 (rekaan): SIG A & B dosen sama, SIG IUP berbeda, Geodesi Uji diajar dosen luar
insert into sipintas.bm_semester (kode) select '2026-2' where to_regclass('sipintas.bm_semester') is not null on conflict do nothing;
with k as (
  insert into sipintas.bm_kelas (semester, program, semester_ke, mk_id, kelas, luar, luar_dari, sifat_khusus, sks_khusus)
  select '2026-2', v.p, v.ke, m.id, v.kls, v.luar, v.dari, v.sifat, v.sks from (values
    ('S1',2,'TKGD262201','A',null,null,null,null), ('S1',2,'TKGD262201','B',null,null,null,null), ('S1',2,'TKGD262204','A',null,null,null,null), ('S1',2,'TKGD262204','B',null,null,null,null),
    ('S1',2,'TKGD262205','A',null,null,null,null), ('S1',2,'TKGD262205','B',null,null,null,null), ('S1',4,'TKGD262402','A',null,null,null,null), ('S1',4,'TKGD262402','B',null,null,null,null),
    ('S1',4,'TKGD262403','A',null,null,null,null), ('S1',4,'TKGD262403','B',null,null,null,null), ('S1',4,'TKGD262404','A','1','MIPA',null,null), ('S1',4,'TKGD262404','B','1',null,null,null),
    ('S1',6,'TKGD262601','A',null,null,null,3), ('S1',8,'TKGD262802','A','1',null,null,null), ('IUP',4,'TKGD262402','IUP',null,null,null,null), ('S2',null,'TKD226201','A',null,null,'W',null)
  ) v(p,ke,kode,kls,luar,dari,sifat,sks) join siporto.mata_kuliah m on m.kode = v.kode
  where not exists (select 1 from sipintas.bm_kelas x where x.semester = '2026-2')
  returning id, mk_id, program)
insert into sipintas.bm_isi (kelas_id, orang_id, isian)
select k.id, d.orang_id, '1' from k join siporto.mata_kuliah m on m.id = k.mk_id
join (values ('S1','TKGD262201','AAA'), ('S1','TKGD262201','BBB'), ('S1','TKGD262204','TAD'), ('S1','TKGD262204','HST'), ('S1','TKGD262204','DYN'), ('S1','TKGD262205','CLV'), ('S1','TKGD262205','CPT'),
  ('S1','TKGD262402','CLV'), ('S1','TKGD262402','HST'), ('S1','TKGD262403','CLV'), ('S1','TKGD262601','CCC'), ('IUP','TKGD262402','TAD'), ('S2','TKD226201','BBB')) v(p,kode,d) on v.p = k.program and v.kode = m.kode
join core.dosen d on d.kode_dosen = v.d;
-- penawaran SIPORTO (dipakai bila MK tidak ada di Beban Mengajar)
insert into siporto.penawaran (semester, mk_id) select '2026-2', id from siporto.mata_kuliah where kode = 'TKGD262401' on conflict do nothing;
insert into siporto.pengampu (penawaran_id, orang_id, urutan) select p.id, d.orang_id, 1 from siporto.penawaran p join siporto.mata_kuliah m on m.id = p.mk_id and m.kode = 'TKGD262401', core.dosen d where d.kode_dosen = 'DYN' and p.semester = '2026-2' on conflict do nothing;
