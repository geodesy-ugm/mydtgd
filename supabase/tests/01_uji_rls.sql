\set ON_ERROR_STOP 0
-- data uji (sebagai postgres = pemilik, melewati RLS)
insert into core.orang (id,email,nama) values
 ('00000000-0000-0000-0000-00000000000a','ketua@ugm.ac.id','Dosen Ketua'),
 ('00000000-0000-0000-0000-00000000000b','p1@ugm.ac.id','Dosen P1'),
 ('00000000-0000-0000-0000-00000000000c','p2@ugm.ac.id','Dosen P2'),
 ('00000000-0000-0000-0000-00000000000d','lain@ugm.ac.id','Dosen Lain'),
 ('00000000-0000-0000-0000-000000000001','m1@mail.ugm.ac.id','Mhs Satu'),
 ('00000000-0000-0000-0000-000000000002','m2@mail.ugm.ac.id','Mhs Dua'),
 ('00000000-0000-0000-0000-0000000000e1','tendik@ugm.ac.id','Tendik Admin'),
 ('00000000-0000-0000-0000-0000000000e2','tendik2@ugm.ac.id','Tendik Biasa');
insert into core.dosen (orang_id,kode_dosen) values
 ('00000000-0000-0000-0000-00000000000a','KTA'),('00000000-0000-0000-0000-00000000000b','PSA'),
 ('00000000-0000-0000-0000-00000000000c','PSB'),('00000000-0000-0000-0000-00000000000d','LNA');
insert into core.mahasiswa (orang_id,nim) values
 ('00000000-0000-0000-0000-000000000001','21/483023/TK/53398'),('00000000-0000-0000-0000-000000000002','22/111111/TK/22222');
insert into core.tendik (orang_id) values ('00000000-0000-0000-0000-0000000000e1'),('00000000-0000-0000-0000-0000000000e2');
insert into core.akses (orang_id,aplikasi_id,level) values ('00000000-0000-0000-0000-0000000000e1','sipintas','admin');
insert into sipintas.tugas_akhir (id,mahasiswa_id,status,judul_proposal) values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','seminar_akhir','Judul M1'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','seminar_proposal','Judul M2');
insert into sipintas.pembimbing values ('10000000-0000-0000-0000-000000000001',1,'00000000-0000-0000-0000-00000000000a'),
 ('10000000-0000-0000-0000-000000000002',1,'00000000-0000-0000-0000-00000000000d');
insert into core.orang (id,email,nama) values ('00000000-0000-0000-0000-0000000000f1','pemantau@ugm.ac.id','Dosen Pemantau');
insert into core.dosen (orang_id,kode_dosen) values ('00000000-0000-0000-0000-0000000000f1','PMT');
insert into core.akses (orang_id,aplikasi_id,level) values ('00000000-0000-0000-0000-0000000000f1','sipintas','pemantau');
insert into sipintas.ujian (id,tugas_akhir_id,tahap,tanggal) values
 ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','proposal','2026-01-07'),
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','akhir','2026-01-08'),
 ('20000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000002','proposal','2026-11-20');
\echo '--- ketua otomatis = pembimbing'
select u.tahap, g.peran, o.nama from sipintas.penguji g join sipintas.ujian u on u.id=g.ujian_id join core.orang o on o.id=g.orang_id order by 1,2;
\echo '--- ketua bukan pembimbing (harus DITOLAK)'
update sipintas.penguji set orang_id='00000000-0000-0000-0000-00000000000b' where ujian_id='20000000-0000-0000-0000-000000000003' and peran='ketua';
insert into sipintas.penguji values
 ('20000000-0000-0000-0000-000000000001','penguji1','00000000-0000-0000-0000-00000000000b'),
 ('20000000-0000-0000-0000-000000000001','penguji2','00000000-0000-0000-0000-00000000000c'),
 ('20000000-0000-0000-0000-000000000002','penguji1','00000000-0000-0000-0000-00000000000b'),
 ('20000000-0000-0000-0000-000000000002','penguji2','00000000-0000-0000-0000-00000000000c');

create or replace function pg_temp.sebagai(e text) returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('email',e)::text, false) $$;

set role authenticated;
\echo '--- ANON-ish (tanpa email): jumlah TA terlihat'
select pg_temp.sebagai('');  select count(*) from sipintas.tugas_akhir;
\echo '--- Dosen Lain: hanya TA M2 (penguji ketua di ujian 3)'
select pg_temp.sebagai('lain@ugm.ac.id'); select judul_proposal from sipintas.tugas_akhir;
select count(*) as mhs_terlihat from core.mahasiswa;
\echo '--- Dosen Lain mencoba kirim nilai ujian M1 (harus DITOLAK)'
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":80,"2":80,"3":80,"4":80,"5":80,"6":80,"7":80}');
\echo '--- Dosen Lain mencoba INSERT langsung ke penilaian (harus DITOLAK)'
insert into sipintas.penilaian (ujian_id,peran,penilai_id) values ('20000000-0000-0000-0000-000000000001','ketua','00000000-0000-0000-0000-00000000000d');
\echo '--- Ketua kirim proposal (I Gede contoh: 82,81,80,80,79,79,80 -> 80.14)'
select pg_temp.sebagai('ketua@ugm.ac.id');
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":82,"2":81,"3":80,"4":80,"5":79,"6":79,"7":80}');
\echo '--- Ketua kirim ulang (harus DITOLAK, terkunci)'
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":90,"2":81,"3":80,"4":80,"5":79,"6":79,"7":80}');
\echo '--- Skor tidak lengkap / di luar rentang (harus DITOLAK)'
select pg_temp.sebagai('p1@ugm.ac.id');
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":79,"2":79,"3":179}');
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":79,"2":79,"3":79,"4":80,"5":80,"6":80,"7":"x"}');
\echo '--- P1 simpan draf lalu kirim final (79.57)'
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":70,"2":79,"3":79,"4":80,"5":80,"6":80,"7":80}', false);
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":79,"2":79,"3":79,"4":80,"5":80,"6":80,"7":80}');
\echo '--- P1 melihat penilaian: hanya miliknya'
select peran, nilai from sipintas.penilaian;
select pg_temp.sebagai('p2@ugm.ac.id');
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000001','{"1":80,"2":80,"3":80,"4":80,"5":80,"6":80,"7":80}');
\echo '--- Seminar akhir: ketua 80x12, P1 contoh weighted, P2 78x12'
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000002','{"1":78,"2":78,"3":78,"4":78,"5":78,"6":78,"7":78,"8":78,"9":78,"10":78,"11":78,"12":78}');
select pg_temp.sebagai('p1@ugm.ac.id');
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000002','{"1":75,"2":76,"3":75,"4":77,"5":76,"6":75,"7":76,"8":76,"9":76,"10":77,"11":77,"12":75}');
select pg_temp.sebagai('ketua@ugm.ac.id');
select sipintas.kirim_nilai('20000000-0000-0000-0000-000000000002','{"1":80,"2":80,"3":80,"4":80,"5":80,"6":80,"7":80,"8":80,"9":80,"10":80,"11":80,"12":80}');
\echo '--- Ketua melihat semua penilaian ujiannya + rekap'
select u.tahap, p.peran, p.nilai from sipintas.penilaian p join sipintas.ujian u on u.id=p.ujian_id order by 1,2;
select nama, nilai_proposal, nilai_akhir, nilai_ta, huruf from sipintas.v_rekap;
select pi, rata from sipintas.v_pi order by pi;
select nama, tahap, peran_saya, penilaian_saya_final, jumlah_final from sipintas.v_kartu_ujian order by tahap;
\echo '--- Mahasiswa M1: lihat TA & catatan, tidak lihat butir nilai'
select pg_temp.sebagai('m1@mail.ugm.ac.id');
select judul_proposal from sipintas.tugas_akhir; select count(*) as penilaian_terlihat from sipintas.penilaian;
select nama, nilai_ta from sipintas.v_rekap;
\echo '--- Tendik biasa: tidak lihat apa pun, tidak bisa tulis'
select pg_temp.sebagai('tendik2@ugm.ac.id');
select count(*) from sipintas.tugas_akhir;
update sipintas.tugas_akhir set status='selesai';
\echo '--- Tendik admin SIPINTAS: lihat semua, ubah status, tambah mahasiswa, buka kunci'
select pg_temp.sebagai('tendik@ugm.ac.id');
select count(*) from sipintas.tugas_akhir;
update sipintas.tugas_akhir set status='revisi_akhir' where id='10000000-0000-0000-0000-000000000001';
select sipintas.tambah_mahasiswa('23/123456/tk/12345','Mhs Baru','baru@mail.ugm.ac.id') is not null as ok_tambah;
select sipintas.buka_kunci_penilaian((select id from sipintas.penilaian where peran='penguji2' and nilai=80), 'Salah ketik butir 3');
select peran, dikunci, catatan from sipintas.penilaian where catatan is not null;
\echo '--- Pemantau: lihat semua & nilai, tidak bisa ubah'
select pg_temp.sebagai('pemantau@ugm.ac.id');
select count(*) ta, (select count(*) from sipintas.penilaian) penilaian from sipintas.tugas_akhir;
update sipintas.tugas_akhir set status='selesai';
select sipintas.buka_kunci_penilaian((select id from sipintas.penilaian limit 1), 'coba');
\echo '--- Ganti pembimbing TA2 -> ketua ujian terbuka ikut berganti'
reset role;
update sipintas.pembimbing set orang_id='00000000-0000-0000-0000-00000000000c' where tugas_akhir_id='10000000-0000-0000-0000-000000000002';
select g.peran, o.nama from sipintas.penguji g join core.orang o on o.id=g.orang_id where ujian_id='20000000-0000-0000-0000-000000000003';
set role authenticated;
select pg_temp.sebagai('tendik@ugm.ac.id');
\echo '--- Tendik admin coba ubah core.akses (harus DITOLAK: superadmin saja)'
insert into core.akses (orang_id,aplikasi_id,level) values ('00000000-0000-0000-0000-0000000000e2','sipintas','admin');
select count(*) as audit_sipintas from core.audit_log;
reset role;
\echo '--- audit (pemilik)'
select tabel, aksi, aktor_email from core.audit_log where skema='sipintas' order by id desc limit 5;
\echo '--- hook'
select public.hook_cek_pengguna_mydtgd('{"user":{"email":"KETUA@ugm.ac.id"}}'), public.hook_cek_pengguna_mydtgd('{"user":{"email":"asing@gmail.com"}}');
\echo '--- anon role: akses schema'
set role anon; select count(*) from sipintas.tugas_akhir; reset role;
