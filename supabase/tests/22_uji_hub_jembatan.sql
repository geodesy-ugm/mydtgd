-- Uji Jurnal & Event Hub: usulan + verifikasi admin + JEMBATAN mahasiswa (migrasi 20261208000100).
-- DB uji: tests/db_publikasi.sh (semua migrasi). Orang uji: calvin (superadmin), dediatunggal (DAT, dosen),
-- nabilaarinurhasanah & diazdaniswara1304 (mahasiswa), myt@ (tendik tanpa akses).
\set ON_ERROR_STOP 1
\pset tuples_only on
create or replace function pg_temp.sebagai(p_email text) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated')::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.cek(ok boolean, pesan text) returns void language plpgsql as $$
begin if not coalesce(ok, false) then raise exception 'GAGAL: %', pesan; end if; raise notice 'OK  %', pesan; end $$;
create or replace function pg_temp.galat(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return null; exception when others then return sqlerrm; end $$;
create temp table x (k text primary key, v text);
grant all on x to authenticated, anon;
insert into x select 'konf', id::text from sirisma.konferensi where nama like 'The 2nd International Conference on Data Science and Geoinformatics%';
insert into x select 'jur', id::text from sirisma.jurnal order by nama limit 1;

-- 0. aplikasi jembatan
reset role;
select pg_temp.cek((select url = './sirisma/hub.html' and akses_dasar = '{mahasiswa}' from core.aplikasi where id = 'jurnalhub'), 'core.aplikasi jurnalhub: akses dasar mahasiswa');

-- 1. mahasiswa lewat jembatan
select pg_temp.sebagai('nabilaarinurhasanah@mail.ugm.ac.id');
select pg_temp.cek(private.level_akses('jurnalhub') = 'pengguna' and private.level_akses('sirisma') is null, 'mahasiswa: akses jurnalhub, bukan SIRISMA');
select pg_temp.cek((sirisma.hub_saya()->>'peran_hub') = 'jembatan' and not (sirisma.hub_saya()->>'boleh_ubah')::boolean and not (sirisma.hub_saya()->>'sirisma')::boolean,
  'hub_saya mahasiswa: peran jembatan, tidak boleh ajukan perubahan, tanpa SIRISMA');
select pg_temp.cek(sirisma.saya() is null, 'sirisma.saya() tetap null untuk mahasiswa');
select pg_temp.cek((select count(*) from sirisma.jurnal) > 100 and (select count(*) from sirisma.konferensi) > 0, 'mahasiswa membaca jurnal & konferensi');
select pg_temp.cek((select count(*) from sirisma.artikel) = 0 and (select count(*) from sirisma.penulis) = 0, 'mahasiswa tidak melihat artikel/penulis SIRISMA');
select pg_temp.cek(pg_temp.galat('select sirisma.data_artikel()') like '%akses SIRISMA%', 'data_artikel ditolak untuk mahasiswa');
select pg_temp.cek(pg_temp.galat($q$select sirisma.simpan_konferensi(null, '{"nama":"X Conference"}')$q$) like '%admin SIRISMA%', 'mahasiswa tidak bisa simpan langsung');
select pg_temp.cek(pg_temp.galat($q$select sirisma.hub_usul(null,'konferensi','tambah',null,'{"nama":"Geo Konferensi Uji","batas_akhir":"2027-03-01"}')$q$) like '%URL situs resmi%', 'usulan tanpa URL ditolak');
select pg_temp.cek(pg_temp.galat($q$select sirisma.hub_usul(null,'konferensi','tambah',null,'{"nama":"Geo Konferensi Uji","url":"https://geo.example.org"}')$q$) like '%Batas akhir%wajib%', 'usulan konferensi tanpa batas akhir ditolak');
select pg_temp.cek(pg_temp.galat($q$select sirisma.hub_usul(null,'konferensi','tambah',null,'{"nama":"Geo Konferensi Uji","url":"https://geo.example.org","batas_akhir":"2020-01-01"}')$q$) like '%sudah lewat%', 'batas akhir lampau ditolak');
select pg_temp.cek(pg_temp.galat($q$select sirisma.hub_usul(null,'konferensi','tambah',null,'{"nama":"Geo Konferensi Uji","url":"javascript:alert(1)","batas_akhir":"2027-03-01"}')$q$) like '%https://%', 'URL bukan http(s) ditolak');
select pg_temp.cek(pg_temp.galat($q$select sirisma.hub_usul(null,'jurnal','tambah',null,'{"nama":"Jurnal Uji","url":"https://j.example.org","indeksasi":"Q0"}')$q$) like '%Indeksasi%', 'indeksasi tidak dikenal ditolak');
insert into x values ('u1', sirisma.hub_usul(null, 'konferensi', 'tambah', null,
  '{"nama":"International Symposium on Geospatial Digital Twins 2027","url":"https://gdt2027.example.org","batas_akhir":"2027-03-01","lingkup":"Internasional","negara":"Jepang","catatan":"  spasi   berlebih  "}', 'Dari CFP di milis')::text);
select pg_temp.cek(pg_temp.galat(format($q$select sirisma.hub_usul(null,'konferensi','ubah',%L,'{"nama":"x","url":"https://x.org","batas_akhir":"2027-01-01"}','x')$q$, (select v from x where k = 'konf'))) like '%hanya untuk dosen%',
  'mahasiswa tidak bisa mengajukan perubahan data tampil');
insert into x values ('u_dup', sirisma.hub_usul(null, 'konferensi', 'tambah', null,
  '{"nama":"The 2nd International Conference on Data Science and Geoinformatics (ICDSG 2026)","url":"https://icdsg.example.org","batas_akhir":"2026-12-20"}', null)::text);
select pg_temp.cek(jsonb_array_length(sirisma.hub_mirip('konferensi', 'The 2nd International Conference on Data Science and Geoinformatics (ICDSG 2026)', null, null)) >= 1, 'hub_mirip menemukan konferensi yang sudah ada');
select pg_temp.cek(jsonb_array_length(sirisma.hub_usulan_saya()) = 2, 'usulan saya: 2');
select pg_temp.cek((select (e->'data'->>'catatan') = 'spasi berlebih' from jsonb_array_elements(sirisma.hub_usulan_saya()) e where e->>'id' = (select v from x where k = 'u1')), 'spasi berlebih dirapikan server');
select sirisma.hub_usul((select v::uuid from x where k = 'u1'), 'konferensi', 'tambah', null,
  '{"nama":"International Symposium on Geospatial Digital Twins (GDT 2027)","url":"https://gdt2027.example.org","batas_akhir":"2027-03-01","lingkup":"Internasional"}', 'Dari CFP');
select pg_temp.cek((select e->'data'->>'nama' = 'International Symposium on Geospatial Digital Twins (GDT 2027)' from jsonb_array_elements(sirisma.hub_usulan_saya()) e where e->>'id' = (select v from x where k = 'u1')),
  'pengusul mengubah usulannya sendiri selama menunggu');
select pg_temp.cek(pg_temp.galat('select sirisma.hub_antrean()') like '%admin SIRISMA%', 'mahasiswa tidak bisa membuka antrean verifikasi');
select pg_temp.cek(pg_temp.galat(format('select sirisma.hub_putuskan(%L, true)', (select v from x where k = 'u1'))) like '%admin SIRISMA%', 'mahasiswa tidak bisa memutuskan');

-- 2. mahasiswa lain: tidak melihat/mengubah/menarik usulan orang lain
select pg_temp.sebagai('diazdaniswara1304@mail.ugm.ac.id');
select pg_temp.cek(jsonb_array_length(sirisma.hub_usulan_saya()) = 0, 'mahasiswa lain tidak melihat usulan orang lain');
select pg_temp.cek(pg_temp.galat(format($q$select sirisma.hub_usul(%L,'konferensi','tambah',null,'{"nama":"Diubah Orang Lain","url":"https://x.org","batas_akhir":"2027-01-01"}')$q$, (select v from x where k = 'u1'))) like '%tidak ditemukan%',
  'mahasiswa lain tidak bisa mengubah usulan orang lain');
select pg_temp.cek(pg_temp.galat(format('select sirisma.hub_tarik(%L)', (select v from x where k = 'u1'))) like '%tidak ditemukan%', 'mahasiswa lain tidak bisa menarik usulan orang lain');
select pg_temp.cek(pg_temp.galat('select count(*) from sirisma.hub_usulan') is not null, 'tabel hub_usulan tidak bisa dibaca langsung');
insert into x values ('u_diaz', sirisma.hub_usul(null, 'jurnal', 'tambah', null, '{"nama":"Jurnal Geomatika Usulan Mahasiswa","url":"https://www.degruyter.com/journal/key/jag/html","indeksasi":"Q2","pembayaran":"Hybrid","sjr":"0,45"}', null)::text);

-- 3. tendik tanpa akses
select pg_temp.sebagai('myt@ugm.ac.id');
select pg_temp.cek(sirisma.hub_saya() is null and (select count(*) from sirisma.jurnal) = 0, 'tendik tanpa akses: tidak ada profil hub & tidak membaca jurnal');
select pg_temp.cek(pg_temp.galat($q$select sirisma.hub_usul(null,'jurnal','tambah',null,'{"nama":"J","url":"https://j.org"}')$q$) like '%tidak memiliki akses%', 'tendik tanpa akses tidak bisa mengusulkan');

-- 4. dosen: usul + ajukan perubahan, tanpa hapus
select pg_temp.sebagai('dediatunggal@ugm.ac.id');
select pg_temp.cek((sirisma.hub_saya()->>'peran_hub') = 'dosen' and (sirisma.hub_saya()->>'boleh_ubah')::boolean, 'hub_saya dosen: boleh ajukan perubahan');
insert into x values ('u_ubah', sirisma.hub_usul(null, 'konferensi', 'ubah', (select v::uuid from x where k = 'konf'),
  (select to_jsonb(k) - 'id' - 'created_at' - 'updated_at' || '{"batas_akhir":"2026-12-31","biaya":"IDR 2.500.000"}'::jsonb from sirisma.konferensi k where k.id = (select v::uuid from x where k = 'konf')),
  'Tenggat diperpanjang (pengumuman panitia 1 Des)')::text);
select pg_temp.cek(pg_temp.galat(format($q$select sirisma.hub_usul(null,'konferensi','ubah',%L,'{"nama":"x xxxx","url":"https://x.org","batas_akhir":"2027-01-01"}','lagi')$q$, (select v from x where k = 'konf'))) like '%sudah mengajukan perubahan%',
  'dosen tidak bisa menggandakan pengajuan perubahan untuk data yang sama');
select pg_temp.cek(pg_temp.galat(format($q$select sirisma.hapus_hub('konferensi', %L)$q$, (select v from x where k = 'konf'))) like '%admin SIRISMA%', 'dosen tidak bisa menghapus');
select pg_temp.cek((select batas_akhir = '2026-09-05' from sirisma.konferensi where id = (select v::uuid from x where k = 'konf')), 'data tampil belum berubah sebelum verifikasi');

-- 5. admin: antrean, tolak, terima
select pg_temp.sebagai('calvin.wijaya@mail.ugm.ac.id');
select pg_temp.cek((sirisma.hub_saya()->>'menunggu_semua')::int = 4, 'admin: 4 usulan menunggu');
insert into x values ('antre', sirisma.hub_antrean()::text);
select pg_temp.cek((select jsonb_array_length(v::jsonb) = 4 from x where k = 'antre'), 'antrean berisi 4 usulan');
select pg_temp.cek((select e->'pengusul'->>'peran' = 'mahasiswa' and e->'pengusul'->>'nim' is not null from x, jsonb_array_elements(v::jsonb) e where k = 'antre' and e->>'id' = (select v from x where k = 'u1')),
  'antrean menampilkan pengusul (mahasiswa + NIM)');
select pg_temp.cek((select jsonb_array_length(e->'mirip') >= 1 from x, jsonb_array_elements(v::jsonb) e where k = 'antre' and e->>'id' = (select v from x where k = 'u_dup')), 'antrean menandai kemungkinan duplikat');
select pg_temp.cek((select e->'sekarang'->>'batas_akhir' = '2026-09-05' and e->'data'->>'batas_akhir' = '2026-12-31' from x, jsonb_array_elements(v::jsonb) e where k = 'antre' and e->>'id' = (select v from x where k = 'u_ubah')),
  'pengajuan perubahan menyertakan data sekarang untuk dibandingkan');
select pg_temp.cek(pg_temp.galat(format('select sirisma.hub_putuskan(%L, false, null)', (select v from x where k = 'u_dup'))) like '%alasan penolakan%', 'tolak tanpa alasan ditolak');
select sirisma.hub_putuskan((select v::uuid from x where k = 'u_dup'), false, 'Sudah ada di Hub (ICDSG 2026).');
select sirisma.hub_putuskan((select v::uuid from x where k = 'u1'), true, 'Terima kasih', '{"nama":"International Symposium on Geospatial Digital Twins (GDT 2027)","url":"https://gdt2027.example.org","batas_akhir":"2027-03-15","lingkup":"Internasional","negara":"Jepang"}');
select sirisma.hub_putuskan((select v::uuid from x where k = 'u_ubah'), true);
select sirisma.hub_putuskan((select v::uuid from x where k = 'u_diaz'), true);
select pg_temp.cek(pg_temp.galat(format('select sirisma.hub_putuskan(%L, true)', (select v from x where k = 'u1'))) like '%sudah diterima%', 'usulan yang sudah diputuskan tidak bisa diputuskan lagi');
reset role;
select pg_temp.cek((select batas_akhir = '2027-03-15' and diusulkan_oleh = (select id from core.orang where email = 'nabilaarinurhasanah@mail.ugm.ac.id')
  from sirisma.konferensi where nama = 'International Symposium on Geospatial Digital Twins (GDT 2027)'), 'terima usulan baru: tampil (dengan suntingan admin), pengusul tercatat');
select pg_temp.cek((select batas_akhir = '2026-12-31' and biaya = 'IDR 2.500.000' from sirisma.konferensi where id = (select v::uuid from x where k = 'konf')), 'terima perubahan: data tampil diperbarui');
select pg_temp.cek((select sjr = 0.45 and indeksasi = 'Q2' from sirisma.jurnal where nama = 'Jurnal Geomatika Usulan Mahasiswa'), 'terima usulan jurnal mahasiswa (SJR koma desimal)');
select pg_temp.cek((select count(*) from sirisma.hub_usulan where status = 'diterima' and hasil_id is not null) = 3, '3 usulan diterima dengan hasil_id');
select pg_temp.cek((select count(*) from core.audit_log where skema = 'sirisma' and tabel = 'hub_usulan') >= 8, 'usulan & keputusan tercatat di audit log');

-- 6. pengusul melihat keputusan; tidak bisa mengubah/menarik yang sudah diputuskan
select pg_temp.sebagai('nabilaarinurhasanah@mail.ugm.ac.id');
select pg_temp.cek((select e->>'status' = 'ditolak' and e->>'catatan_admin' = 'Sudah ada di Hub (ICDSG 2026).' from jsonb_array_elements(sirisma.hub_usulan_saya()) e where e->>'id' = (select v from x where k = 'u_dup')),
  'pengusul melihat alasan penolakan');
select pg_temp.cek(pg_temp.galat(format('select sirisma.hub_tarik(%L)', (select v from x where k = 'u1'))) like '%sudah diputuskan%', 'usulan yang sudah diputuskan tidak bisa ditarik');
select pg_temp.cek(pg_temp.galat(format($q$select sirisma.hub_usul(%L,'konferensi','tambah',null,'{"nama":"Ubah Setelah Diterima","url":"https://x.org","batas_akhir":"2027-01-01"}')$q$, (select v from x where k = 'u1'))) like '%sudah diputuskan%',
  'usulan yang sudah diputuskan tidak bisa diubah');
select pg_temp.cek((select count(*) from sirisma.konferensi where nama = 'International Symposium on Geospatial Digital Twins (GDT 2027)') = 1, 'mahasiswa melihat konferensi yang sudah diterima');
insert into x values ('u_tarik', sirisma.hub_usul(null, 'jurnal', 'tambah', null, '{"nama":"Jurnal Tarik Uji","url":"https://tarik.example.org"}', null)::text);
select sirisma.hub_tarik((select v::uuid from x where k = 'u_tarik'));
select pg_temp.cek((select e->>'status' = 'ditarik' from jsonb_array_elements(sirisma.hub_usulan_saya()) e where e->>'id' = (select v from x where k = 'u_tarik')), 'pengusul menarik usulannya sendiri');
-- batas 15 usulan menunggu
do $$ begin for i in 1..15 loop perform sirisma.hub_usul(null, 'jurnal', 'tambah', null, jsonb_build_object('nama', 'Jurnal Banjir ' || i, 'url', 'https://banjir' || i || '.example.org'), null); end loop; end $$;
select pg_temp.cek(pg_temp.galat($q$select sirisma.hub_usul(null,'jurnal','tambah',null,'{"nama":"Jurnal ke-16","url":"https://j16.example.org"}')$q$) like '%15 usulan%', 'maks. 15 usulan menunggu per orang');
\echo 'SEMUA UJI HUB JEMBATAN LULUS'
