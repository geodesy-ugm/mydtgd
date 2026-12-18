-- Orang dummy untuk uji SIPORTO (data rekaan, bukan data pribadi)
insert into core.orang (email, nama) values
 ('calvin.wijaya@mail.ugm.ac.id','Calvin Wijaya'), ('cecep.pratama@ugm.ac.id','Cecep Pratama'),
 ('triasaditya@ugm.ac.id','Trias Aditya'), ('herisutanta@ugm.ac.id','Heri Sutanta'), ('diyono@ugm.ac.id','Diyono'),
 ('dosenlain@ugm.ac.id','Dosen Lain'), ('tendik@ugm.ac.id','Tendik Satu'), ('mhs1@mail.ugm.ac.id','Mahasiswa Satu');
insert into core.dosen (orang_id, kode_dosen, nama_gelar)
select id, k, n from (values ('calvin.wijaya@mail.ugm.ac.id','CLV','Calvin Wijaya, S.T., M.Eng.'), ('cecep.pratama@ugm.ac.id','CPT','Cecep Pratama, S.Si., M.Si., D.Sc.'),
  ('triasaditya@ugm.ac.id','TAD','Prof. Trias Aditya'), ('herisutanta@ugm.ac.id','HST','Heri Sutanta, Ph.D.'), ('diyono@ugm.ac.id','DYN','Dr. Diyono'),
  ('dosenlain@ugm.ac.id','DLN','Dosen Lain, M.T.')) v(e,k,n) join core.orang o on o.email = v.e;
insert into core.tendik (orang_id) select id from core.orang where email = 'tendik@ugm.ac.id';
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) select id, '22/999999/TK/99999', 2022, 'S1' from core.orang where email = 'mhs1@mail.ugm.ac.id';
insert into core.akses (orang_id, aplikasi_id, level) select id, '*', 'superadmin' from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id';
