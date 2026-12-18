-- Data REKAAN untuk uji Dashboard Eksekutif Sistem Asisten (pola logbook). Dijalankan sebagai postgres setelah db_sistemasisten.sh.
-- Masa kuliah Gasal 26/27 digeser relatif terhadap hari ini (hari ini = minggu ke-15 dari 16; minggu 8–9 UTS; jendela akhir = minggu 15–16)
-- agar hasil uji stabil kapan pun dijalankan.

-- ---------------------------------------------------------------- pejabat (tiruan migrasi 20261122000400 bila belum ada)
create table if not exists core.eksekutif (
  email text primary key, jabatan text, berlaku_sampai date, sumber text not null default 'manual',
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
do $$ begin
  if to_regprocedure('private.is_eksekutif()') is null then
    execute $f$create function private.is_eksekutif() returns boolean language sql stable security definer set search_path = '' as $b$
      select private.orang_saya() is not null and (private.is_superadmin() or exists (select 1 from core.eksekutif e
        where e.email = private.email_saya() and (e.berlaku_sampai is null or e.berlaku_sampai >= current_date))) $b$ $f$;
    execute $f$create function private.jabatan_eksekutif() returns text language sql stable security definer set search_path = '' as $b$
      select coalesce((select e.jabatan from core.eksekutif e where e.email = private.email_saya()
        and (e.berlaku_sampai is null or e.berlaku_sampai >= current_date)), case when private.is_superadmin() then 'Superadmin' end) $b$ $f$;
  end if;
end $$;
insert into core.eksekutif (email, jabatan) values ('dwilestari@ugm.ac.id', 'Sekretaris Departemen'), ('tendik.lain@ugm.ac.id', 'Kepala Tata Usaha (uji)')
on conflict (email) do nothing;
insert into core.eksekutif (email, jabatan, berlaku_sampai) values ('ruliandaru@ugm.ac.id', 'Ketua Departemen (lama)', current_date - 1)
on conflict (email) do nothing;

-- ---------------------------------------------------------------- masa kuliah relatif hari ini
update sistemasisten.periode set kuliah_mulai = private.sa_hari_ini() - 100, kuliah_selesai = private.sa_hari_ini() - 100 + 108 where nama = 'Gasal 26/27';

-- ---------------------------------------------------------------- mahasiswa rekaan
insert into core.orang (email, nama) select 'eks.a' || i || '@mail.ugm.ac.id', x from (values
  (1, 'Asisten Rajin'), (2, 'Asisten Kumpul Sehari'), (3, 'Asisten Isi Di Muka'), (4, 'Asisten Sistem Lama'),
  (5, 'Tutor Fleksibel'), (6, 'Asisten Jarak Rapat'), (7, 'Asisten Belum Mengisi'), (8, 'Tutor Materi Sama'),
  (9, 'Pendaftar Ditolak'), (10, 'Pendaftar Menunggu'), (11, 'Asisten Tumpuk Tengah')) v(i, x)
on conflict (email) do nothing;
insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
select o.id, '23/6000' || lpad(i::text, 2, '0') || '/TK/600' || lpad(i::text, 2, '0'), 2023, 'S1'
from generate_series(1, 11) i join core.orang o on o.email = 'eks.a' || i || '@mail.ugm.ac.id' on conflict do nothing;

-- ---------------------------------------------------------------- kelas: Fotogrametri Dasar A & B (praktikum Jumat), Kartografi A (tutor), Agama A (tutor, tanpa pendaftar)
insert into sistemasisten.kelas (periode_id, kode_mk, nama_mk, mk_siporto, kebutuhan, kelas, hari, jam_mulai, jam_selesai, kuota_asisten)
select p.id, x.kode, m.nama, s.id, x.keb, x.kls, x.hari, x.jm::time, x.js::time, x.kuota
from sistemasisten.periode p
cross join (values ('TKGD262301','A','Asisten Praktikum','Jumat','13:00','15:30',3), ('TKGD262301','B','Asisten Praktikum','Jumat','13:00','15:30',3),
                   ('TKGD262401','A','Tutor', null, null, null, 2), ('UNKU260001','A','Tutor', null, null, null, 1)) x(kode, kls, keb, hari, jm, js, kuota)
join sistemasisten.mata_kuliah m on m.kode = x.kode
left join siporto.mata_kuliah s on s.kurikulum_id = 'S1-2026' and s.kode = x.kode
where p.nama = 'Gasal 26/27'
on conflict do nothing;
insert into sistemasisten.kelas_dosen (kelas_id, orang_id, urutan)
select k.id, o.id, 1 from sistemasisten.kelas k join sistemasisten.periode p on p.id = k.periode_id and p.nama = 'Gasal 26/27'
join core.orang o on o.email = case k.kode_mk when 'TKGD262301' then 'ruliandaru@ugm.ac.id' else 'herisutanta@ugm.ac.id' end
where k.kode_mk in ('TKGD262301','TKGD262401','UNKU260001') on conflict do nothing;

insert into sistemasisten.pendaftaran (kelas_id, orang_id, no_hp, status, alasan, created_at)
select k.id, o.id, '081200000' || lpad(x.i::text, 3, '0'), x.st, x.al, now() - interval '110 days'
from (values (1,'TKGD262301','A','diterima',null), (2,'TKGD262301','A','diterima',null), (6,'TKGD262301','A','diterima',null),
             (3,'TKGD262301','B','diterima',null), (4,'TKGD262301','B','diterima',null), (7,'TKGD262301','B','diterima',null),
             (5,'TKGD262401','A','diterima',null), (8,'TKGD262401','A','diterima',null), (11,'TKGD262301','A','diterima',null),
             (9,'TKGD262301','A','ditolak','Kuota penuh'), (9,'TKGD262301','B','ditolak','Otomatis: periode pendaftaran ditutup tanpa keputusan dosen pengampu.'),
             (10,'TKGD262401','A','menunggu',null)) x(i, kode, kls, st, al)
join sistemasisten.periode p on p.nama = 'Gasal 26/27'
join sistemasisten.kelas k on k.periode_id = p.id and k.kode_mk = x.kode and k.kelas = x.kls
join core.orang o on o.email = 'eks.a' || x.i || '@mail.ugm.ac.id'
on conflict do nothing;

-- ---------------------------------------------------------------- logbook rekaan
-- f0 = Jumat pertama ≥ kuliah_mulai; minggu w → f0 + 7(w−1). Waktu isi = created_at (WIB 18:00 pada tanggal tsb).
create or replace function pg_temp.uji_log(p_email text, p_kode text, p_kls text, p_tgl date, p_isi date, p_materi text,
                                         p_jenis text default 'Praktikum', p_sumber text default 'sistem', p_lama text default null, p_link text default null)
returns void language sql as $$
  insert into sistemasisten.logbook (pendaftaran_id, tanggal, minggu_ke, jam_mulai, jam_selesai, materi, jenis, jumlah_hadir, link_dokumentasi, sumber, log_lama, created_at)
  select d.id, p_tgl, least(5, (extract(day from p_tgl)::int - 1) / 7 + 1), '13:00', '15:30', p_materi, p_jenis, 40,
         coalesce(p_link, 'https://drive.google.com/file/d/' || md5(p_email || p_tgl || p_materi) || '/view'), p_sumber, p_lama,
         (p_isi + time '18:00') at time zone 'Asia/Jakarta'
  from sistemasisten.pendaftaran d join sistemasisten.kelas k on k.id = d.kelas_id join sistemasisten.periode p on p.id = k.periode_id and p.nama = 'Gasal 26/27'
  join core.orang o on o.id = d.orang_id where o.email = p_email and k.kode_mk = p_kode and k.kelas = p_kls
$$;

do $$
declare
  m date := (select kuliah_mulai from sistemasisten.periode where nama = 'Gasal 26/27');
  f0 date; hi date := private.sa_hari_ini(); w int; t date; mg int[] := array[1,2,3,4,5,6,7,10,11,12,13,14];   -- minggu kuliah (8–9 UTS)
begin
  f0 := m + ((5 - extract(dow from m)::int + 7) % 7);
  -- 1. rajin: praktikum Jumat tiap minggu kuliah, diisi hari itu juga
  foreach w in array mg loop
    t := f0 + 7 * (w - 1);
    perform pg_temp.uji_log('eks.a1@mail.ugm.ac.id', 'TKGD262301', 'A', t, t, 'Praktikum Fotogrametri pertemuan ' || w);
  end loop;
  -- 2. kumpul sehari di akhir semester (seperti gambar): 5 log bertanggal hari ini, diisi hari ini
  for w in 1 .. 5 loop
    perform pg_temp.uji_log('eks.a2@mail.ugm.ac.id', 'TKGD262301', 'A', hi, hi, 'Materi pertemuan ' || w);
  end loop;
  -- 11. menumpuk di TENGAH semester (diperbolehkan): pertemuan minggu 3–5 diisi sekaligus di minggu 5, lainnya tertib
  foreach w in array mg loop
    t := f0 + 7 * (w - 1);
    if w in (3, 4) then continue; end if;
    if w = 5 then
      perform pg_temp.uji_log('eks.a11@mail.ugm.ac.id', 'TKGD262301', 'A', t, t, 'Pertemuan 3 (susulan)');
      perform pg_temp.uji_log('eks.a11@mail.ugm.ac.id', 'TKGD262301', 'A', t, t, 'Pertemuan 4 (susulan)');
    end if;
    perform pg_temp.uji_log('eks.a11@mail.ugm.ac.id', 'TKGD262301', 'A', t, t, 'Pertemuan minggu ' || w);
  end loop;
  -- 3. diisi di muka: minggu 1–6 wajar; minggu 7 & 10–14 diisi sekaligus pada minggu 7 (tanggal ke depan)
  foreach w in array mg loop
    t := f0 + 7 * (w - 1);
    perform pg_temp.uji_log('eks.a3@mail.ugm.ac.id', 'TKGD262301', 'B', t, case when w <= 6 then t else f0 + 42 end, 'Fotogrametri B pertemuan ' || w);
  end loop;
  -- 4. sistem lama (impor, Log-ID bercap waktu): tanggal tiap minggu kuliah, semuanya diisi 2 hari lalu (akhir semester)
  foreach w in array mg loop
    t := f0 + 7 * (w - 1);
    perform pg_temp.uji_log('eks.a4@mail.ugm.ac.id', 'TKGD262301', 'B', t, hi - 2, 'Impor pertemuan ' || w, 'Praktikum', 'impor',
                            'X' || w || (extract(epoch from (hi - 2 + time '18:00') at time zone 'Asia/Jakarta') * 1000)::bigint);
  end loop;
  -- 5. tutor fleksibel: Senin & Kamis di minggu ganjil, Rabu di minggu genap (selalu diisi hari itu)
  foreach w in array mg loop
    t := m + 7 * (w - 1) - extract(dow from m)::int + 1;   -- Senin minggu w
    if t < m + 7 * (w - 1) then t := t + 7; end if;
    if w % 2 = 1 then
      perform pg_temp.uji_log('eks.a5@mail.ugm.ac.id', 'TKGD262401', 'A', t, t, 'Tutorial kartografi ' || w || 'a', 'Tutor');
      if t + 3 <= hi then perform pg_temp.uji_log('eks.a5@mail.ugm.ac.id', 'TKGD262401', 'A', t + 3, t + 3, 'Tutorial kartografi ' || w || 'b', 'Tutor'); end if;
    else perform pg_temp.uji_log('eks.a5@mail.ugm.ac.id', 'TKGD262401', 'A', t + 2, t + 2, 'Tutorial kartografi ' || w, 'Tutor');
    end if;
  end loop;
  -- 6. jarak rapat + jeda: minggu 1–4 Jumat, minggu 5 & 6 Rabu+Jumat, kosong minggu 7 & 10–11, minggu 12–13 Jumat
  foreach t in array array[f0, f0+7, f0+14, f0+21, f0+26, f0+28, f0+33, f0+35, f0+77, f0+84] loop
    perform pg_temp.uji_log('eks.a6@mail.ugm.ac.id', 'TKGD262301', 'A', t, t, 'Praktikum ' || to_char(t, 'DD Mon'));
  end loop;
  -- 8. tutor materi sama: 8 log (minggu 1–7 & 10) materi "Asistensi", satu tautan untuk semua
  foreach w in array array[1,2,3,4,5,6,7,10] loop
    t := m + 7 * (w - 1) + 1;
    perform pg_temp.uji_log('eks.a8@mail.ugm.ac.id', 'TKGD262401', 'A', t, t, 'Asistensi', 'Tutor', 'sistem', null, 'https://drive.google.com/drive/folders/sama');
  end loop;
end $$;
