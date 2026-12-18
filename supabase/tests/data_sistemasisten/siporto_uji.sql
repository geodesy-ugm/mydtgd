-- Data SIPORTO REKAAN untuk uji Sistem Asisten: katalog K2026 + penawaran 2026-1 (= Gasal 26/27) + pengampu.
insert into siporto.mata_kuliah (kurikulum_id, kode, nama, sks, semester) values
  ('S1-2026','TKGD262101','Aljabar Linear',3,1), ('S1-2026','TKGD262102','Statistika I',2,1),
  ('S1-2026','TKGD262107','Praktikum Survei Terestris I',1,1), ('S1-2026','TKGD262505','Praktikum Survei Hidrografi I',1,5),
  ('S1-2026','TKGD262199','MK Uji SIPORTO',2,1), ('S1-2026','TKGD262301','Fotogrametri Dasar',3,3),
  ('S1-2026','TKGD262401','Kartografi',3,4), ('S1-2026','UNKU260001','Pendidikan Agama Islam',2,1),
  ('S1-2026','TKGD262777','MK Tidak Ditawarkan',2,7)
on conflict do nothing;
insert into siporto.penawaran (semester, mk_id)
select '2026-1', m.id from siporto.mata_kuliah m where m.kurikulum_id = 'S1-2026' and m.kode <> 'TKGD262777' on conflict do nothing;
insert into siporto.pengampu (penawaran_id, orang_id, urutan)
select w.id, o.id, x.u from (values ('TKGD262101','DWL',1), ('TKGD262101','BKC',2), ('TKGD262102','DWL',1),
  ('TKGD262107','RAN',1), ('TKGD262107','CLV',2), ('TKGD262107','MBS',3), ('TKGD262505','ABS',1), ('TKGD262505','BKC',2),
  ('TKGD262199','DWL',1), ('TKGD262401','HST',1)) x(kode, dsn, u)
join siporto.mata_kuliah m on m.kurikulum_id = 'S1-2026' and m.kode = x.kode
join siporto.penawaran w on w.mk_id = m.id and w.semester = '2026-1'
join core.dosen d on d.kode_dosen = x.dsn join core.orang o on o.id = d.orang_id
on conflict do nothing;
