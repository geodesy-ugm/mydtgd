-- Data SIPORTO REKAAN untuk uji Lapor Geodesi × SIPORTO: penawaran 2026-1 (= Gasal 2026/2027, semester masa transparansi uji).
insert into siporto.semester (kode) values ('2026-1') on conflict do nothing;
insert into siporto.mata_kuliah (kurikulum_id, kode, nama, sks, semester) values
  ('S1-2026','TKGD269001','Sistem Koordinat',3,1), ('S1-2026','TKGD269002','Hitung Perataan',3,2),
  ('S1-2026','TKGD269003','Sistem Basisdata',2,3), ('S1-2026','TKGD269004','Praktikum Sistem Basisdata',1,3),
  ('S1-2026','TKGD269005','Proyek Tim Lima Pengampu',2,7), ('S1-2026','TKGD269009','MK Tidak Ditawarkan',2,7),
  ('S2-2021','TKD279901','Komputasi Geospasial Lanjut',2,1)
on conflict do nothing;
insert into siporto.penawaran (semester, mk_id)
select '2026-1', m.id from siporto.mata_kuliah m
where (m.kurikulum_id, m.kode) in (('S1-2026','TKGD269001'), ('S1-2026','TKGD269002'), ('S1-2026','TKGD269003'), ('S1-2026','TKGD269004'),
                                    ('S1-2026','TKGD269005'), ('S2-2021','TKD279901'))
on conflict do nothing;
insert into siporto.pengampu (penawaran_id, orang_id, urutan)
select w.id, d.orang_id, x.u from (values ('TKGD269001','CLV',1), ('TKGD269001','TAD',2), ('TKGD269002','CLV',1), ('TKGD269003','CLV',1),
  ('TKGD269005','CLV',1), ('TKGD269005','TAD',2), ('TKGD269005','HST',3), ('TKGD269005','RAN',4), ('TKGD269005','CPT',5),
  ('TKD279901','CLV',1)) x(kode, dsn, u)
join siporto.mata_kuliah m on m.kode = x.kode
join siporto.penawaran w on w.mk_id = m.id and w.semester = '2026-1'
join core.dosen d on d.kode_dosen = x.dsn
on conflict do nothing;
