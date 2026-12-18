-- Orang DUMMY untuk uji Sistem Asisten (bukan data asli). Email/kode meniru pola nyata agar impor contoh bisa dicocokkan.
insert into core.orang (email, nama) values
  ('calvin.wijaya@mail.ugm.ac.id', 'Calvin Wijaya'),
  ('cecep.pratama@ugm.ac.id', 'Cecep Pratama'),
  ('rochmad_mury@ugm.ac.id', 'Rochmad Muryamto'),
  ('herisutanta@ugm.ac.id', 'Heri Sutanta'),
  ('mohamad.bagas.s@mail.ugm.ac.id', 'Mohamad Bagas Setiawan'),
  ('ruliandaru@ugm.ac.id', 'Ruli Andaru'),
  ('dwilestari@ugm.ac.id', 'Dwi Lestari'),
  ('bambangkun@ugm.ac.id', 'Bambang Kun Cahyono'),
  ('abd_basith@ugm.ac.id', 'Abdul Basith'),
  ('dediatunggal@ugm.ac.id', 'Dedi Atunggal'),
  ('nuri_ana@ugm.ac.id', 'Nuri Ana'),
  ('fadilasobasita@mail.ugm.ac.id', 'Fadila Sobasita'),
  ('i.hanun.azizi@mail.ugm.ac.id', 'Iqbal Hanun Azizi'),
  ('tendik.lain@ugm.ac.id', 'Tendik Lain'),
  ('mhs.satu@mail.ugm.ac.id', 'Mahasiswa Satu'),
  ('mhs.dua@mail.ugm.ac.id', 'Mahasiswa Dua'),
  ('mhs.tiga@mail.ugm.ac.id', 'Mahasiswa Tiga'),
  ('mhs.empat@mail.ugm.ac.id', 'Mahasiswa Empat'),
  ('mhs.lima@mail.ugm.ac.id', 'Mahasiswa Lima'),
  ('krishna.dut2002@mail.ugm.ac.id', 'Krishna Duta Wibisono'),
  ('davinamarsya@mail.ugm.ac.id', 'Davina Marsya'),
  ('nabilaarinurhasanah@mail.ugm.ac.id', 'Nabila Ari Nur Hasanah');

insert into core.dosen (orang_id, kode_dosen, nama_gelar, nip)
select o.id, x.kode, x.gelar, x.nip from core.orang o join (values
  ('calvin.wijaya@mail.ugm.ac.id', 'CLV', 'Calvin Wijaya, S.T., M.Eng.', null),
  ('cecep.pratama@ugm.ac.id', 'CPT', 'Cecep Pratama, S.Si., M.Si., D.Sc.', null),
  ('rochmad_mury@ugm.ac.id', 'RMY', 'Ir. Rochmad Muryamto, M.Eng.Sc.', '196001011990031001'),
  ('herisutanta@ugm.ac.id', 'HST', 'Ir. Heri Sutanta, S.T., M.Sc., Ph.D.', null),
  ('mohamad.bagas.s@mail.ugm.ac.id', 'MBS', 'Mohamad Bagas Setiawan, S.T., M.Eng.', null),
  ('ruliandaru@ugm.ac.id', 'RAN', 'Ir. Ruli Andaru, S.T., M.Eng., Ph.D.', null),
  ('dwilestari@ugm.ac.id', 'DWL', 'Dr. Ir. Dwi Lestari, S.T., M.E., IPM.', null),
  ('bambangkun@ugm.ac.id', 'BKC', 'Dr. Ir. Bambang Kun Cahyono, S.T., M.Sc., IPU.', null),
  ('abd_basith@ugm.ac.id', 'ABS', 'Ir. Abdul Basith, S.T., M.Si., Ph.D.', null),
  ('dediatunggal@ugm.ac.id', 'DAT', 'Dr. Dedi Atunggal S.P., S.T., M.Sc.', null)
) x(email, kode, gelar, nip) on x.email = o.email;

insert into core.tendik (orang_id, jabatan)
select id, 'Tendik' from core.orang where email in ('nuri_ana@ugm.ac.id', 'fadilasobasita@mail.ugm.ac.id', 'i.hanun.azizi@mail.ugm.ac.id', 'tendik.lain@ugm.ac.id');

insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
select o.id, x.nim, x.ang, 'S1' from core.orang o join (values
  ('mhs.satu@mail.ugm.ac.id', '23/500001/TK/50001', 2023),
  ('mhs.dua@mail.ugm.ac.id', '23/500002/TK/50002', 2023),
  ('mhs.tiga@mail.ugm.ac.id', '24/500003/TK/50003', 2024),
  ('mhs.empat@mail.ugm.ac.id', '24/500004/TK/50004', 2024),
  ('mhs.lima@mail.ugm.ac.id', '22/500005/TK/50005', 2022)
) x(email, nim, ang) on x.email = o.email;

insert into core.thl (orang_id, unit)
select id, 'SIGMA (broadcast)' from core.orang where email in ('krishna.dut2002@mail.ugm.ac.id', 'davinamarsya@mail.ugm.ac.id', 'nabilaarinurhasanah@mail.ugm.ac.id');

insert into core.akses (orang_id, aplikasi_id, level, catatan)
select id, '*', 'superadmin', 'uji' from core.orang where email = 'calvin.wijaya@mail.ugm.ac.id';
