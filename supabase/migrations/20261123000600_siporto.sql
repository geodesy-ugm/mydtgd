-- =====================================================================
-- MyDTGD v2.0 — SIPORTO (Sistem Portofolio) · 23 Nov 2026
-- Portofolio mata kuliah (kelas), portofolio mahasiswa, portofolio program studi, dan time series (prodi & MK)
-- Departemen Teknik Geodesi FT UGM
--
-- Pengganti 7 GAS + 5 spreadsheet (Portofolio Prodi, Portofolio Mahasiswa, List MK DTGD, Daftar MK & Dosen
-- Pengampu, Pemetaan MK ke BoK). GAS lama: web app anonim tanpa token — siapa pun yang tahu URL bisa membaca
-- seluruh nilai PI mahasiswa (NIM + nama) dan menulis baris portofolio.
--
-- Tabel:
--   pengaturan                : semester aktif (portofolio baru), standar capaian (70)
--   kurikulum, cpl, pi        : per jenjang & tahun kurikulum (S1-2021 a–k, S1-2026 a–j, S2-2021, S3-2021)
--   pi_ekuivalen              : padanan PI antar-kurikulum (K2021 → K2026) untuk rekap/time series/portofolio mahasiswa
--   mata_kuliah (+ mk_cpmk, mk_pi, mk_ekuivalen, bok)
--                             : KATALOG MK = sumber tunggal MK untuk sistem lain (Lapor Geodesi, Sistem Asisten)
--   penawaran + pengampu      : MK yang berjalan per semester + dosen pengampu (≥1 dosen per MK)
--   mahasiswa                 : register mahasiswa SIPORTO (NIM, nama, jenjang) — termasuk alumni dari data lama
--   portofolio                : portofolio per KELAS (MK × semester × kelas A/B/C/IUP)
--   asesmen, nilai_item       : rencana asesmen + nilai mentah per mahasiswa (portofolio yang dibuat di sistem)
--   capaian_kelas             : capaian CPMK/CPL/PI kelas (dihitung DATABASE dari nilai mentah; impor = nilai sheet lama)
--   nilai_mahasiswa           : capaian PI per mahasiswa per kelas (± 87.000 baris dari sheet lama)
--
-- RUMUS (sama persis dengan buatPorto.js / rekapPorto.js / rekapMahasiswa.js lama):
--   * Item asesmen      : A_k = rerata(skor/maks × 100) atas mahasiswa yang nilainya terisi; tidak ada yang terisi → 0
--   * CPMK / CPL / PI   : rerata A_k atas item yang memetakan CPMK / CPL / PI tersebut (TIDAK dibobot persentase)
--   * PI mahasiswa      : rerata (skor/maks × 100) atas item PI tsb yang terisi untuk mahasiswa itu; tidak ada → 0
--   * Prodi (rekap)     : rerata nilai kelas (tiap kelas berbobot sama) per CPL/PI, per tahun akademik (Gasal+Genap);
--                         MK skripsi/tesis (sumber_sipintas) tidak ikut — sama dengan rekap lama
--   * CPL mahasiswa     : rerata gabungan SEMUA nilai PI (lintas MK) yang termasuk CPL tsb
--   * BoK mahasiswa     : Σ (rerata PI di MK × SKS × bobot BoK%) per bidang/sub-bidang
--   * Evaluasi          : < 60 Kurang · < 70 Cukup · < 80 Baik · ≥ 80 Sangat Baik; standar 70
--   * MK "sudah" (beranda): ada portofolio kelas reguler (bukan IUP) pada semester itu — satu MK diampu ≥2 dosen:
--     bila salah satu dosen sudah membuat, MK tercatat sudah untuk semua pengampunya.
--
-- Hak akses (keputusan Calvin 23 Nov 2026):
--   * Admin = superadmin + cecep.pratama@ugm.ac.id (core.akses level admin).
--   * Dosen: beranda hanya progres MK yang diampunya; membuat portofolio untuk MK yang diampunya (atau MK tanpa
--     pengampu pada semester aktif → otomatis tercatat sebagai pengampu); melihat rekap prodi, portofolio kelas,
--     portofolio mahasiswa, dan time series (sama dengan SIPORTO lama).
--   * Admin: progres departemen S1/S2/S3, kelola katalog MK (tambah satu-satu atau batch CSV), penawaran & pengampu
--     per semester, kurikulum/CPL/PI & ekuivalensi, semester aktif, hapus portofolio.
--   * Tidak ada SELECT/INSERT/UPDATE/DELETE langsung dari browser: semua lewat RPC (diperiksa di database).
--
-- Setelah dijalankan: Data API → Exposed schemas → tambahkan `siporto`.
-- Jalankan SETELAH 20261123000500_sistemasisten_aturan.sql, lalu _impor_lokal/18_impor_siporto_*.sql (berurutan).
-- Aman dijalankan ulang.
-- =====================================================================

create schema if not exists siporto;

-- ---------------------------------------------------------------- pengaturan
create table if not exists siporto.pengaturan (
  id              boolean primary key default true check (id),
  semester_aktif  text not null default '2026-1' check (semester_aktif ~ '^(19|20)[0-9]{2}-[12]$'),
  standar         numeric(5,2) not null default 70 check (standar between 0 and 100),
  diubah_oleh     uuid references core.orang(id),
  updated_at      timestamptz not null default now()
);
comment on column siporto.pengaturan.semester_aktif is 'YYYY-1 = Gasal YYYY/YYYY+1, YYYY-2 = Genap YYYY/YYYY+1 (format kolom "Tahun" di sheet lama).';
insert into siporto.pengaturan (id) values (true) on conflict (id) do nothing;

-- ---------------------------------------------------------------- kurikulum, CPL, PI
create table if not exists siporto.kurikulum (
  id              text primary key check (id ~ '^S[123]-(19|20)[0-9]{2}$'),
  jenjang         text not null check (jenjang in ('S1','S2','S3')),
  tahun           smallint not null check (tahun between 1990 and 2100),
  nama            text not null check (btrim(nama) <> ''),
  angkatan_mulai  smallint check (angkatan_mulai between 1990 and 2100),
  aktif           boolean not null default true,
  catatan         text,
  created_at      timestamptz not null default now(),
  check (id = jenjang || '-' || tahun)
);
comment on column siporto.kurikulum.angkatan_mulai is 'Angkatan pertama yang memakai kurikulum ini (lensa default portofolio mahasiswa). Kosong = kurikulum tertua.';

create table if not exists siporto.cpl (
  kurikulum_id  text not null references siporto.kurikulum(id) on update cascade on delete cascade,
  kode          text not null check (kode ~ '^[a-z]$'),
  deskripsi     text,
  deskripsi_en  text,
  urutan        smallint not null default 0,
  primary key (kurikulum_id, kode)
);

create table if not exists siporto.pi (
  kurikulum_id  text not null,
  kode          text not null check (kode ~ '^[a-z][0-9]{1,2}$'),
  cpl           text not null,
  deskripsi     text,
  deskripsi_en  text,
  urutan        smallint not null default 0,
  primary key (kurikulum_id, kode),
  foreign key (kurikulum_id, cpl) references siporto.cpl (kurikulum_id, kode) on update cascade on delete cascade,
  check (left(kode, 1) = cpl)
);

create table if not exists siporto.pi_ekuivalen (
  kurikulum_asal    text not null,
  pi_asal           text not null,
  kurikulum_tujuan  text not null,
  pi_tujuan         text not null,
  primary key (kurikulum_asal, pi_asal, kurikulum_tujuan, pi_tujuan),
  foreign key (kurikulum_asal, pi_asal) references siporto.pi (kurikulum_id, kode) on update cascade on delete cascade,
  foreign key (kurikulum_tujuan, pi_tujuan) references siporto.pi (kurikulum_id, kode) on update cascade on delete cascade,
  check (kurikulum_asal <> kurikulum_tujuan)
);
comment on table siporto.pi_ekuivalen is 'Padanan PI lama → baru (satu arah disimpan; dipakai dua arah). CPL padanan diturunkan dari PI.';

-- ---------------------------------------------------------------- katalog mata kuliah (SUMBER TUNGGAL MK)
create table if not exists siporto.mata_kuliah (
  id               uuid primary key default gen_random_uuid(),
  kurikulum_id     text not null references siporto.kurikulum(id) on update cascade,
  kode             text not null check (kode ~ '^[A-Z0-9][A-Z0-9_.-]{2,23}$'),
  nama             text not null check (btrim(nama) <> '' and length(nama) <= 200),
  nama_en          text check (length(nama_en) <= 200),
  sks              smallint check (sks between 0 and 24),
  semester         smallint check (semester between 1 and 14),
  sifat            text check (sifat in ('W','P','PW','U')),
  klasifikasi      text check (length(klasifikasi) <= 100),
  jumlah_cpmk      smallint check (jumlah_cpmk between 1 and 30),
  cpl              text[] not null default '{}',
  sumber_sipintas  text check (sumber_sipintas in ('skripsi','tesis','disertasi')),
  aktif            boolean not null default true,
  catatan          text,
  sumber           text not null default 'sistem',
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (kurikulum_id, kode)
);
create unique index if not exists mata_kuliah_nama_uq on siporto.mata_kuliah (kurikulum_id, lower(nama));
create unique index if not exists mata_kuliah_sipintas_uq on siporto.mata_kuliah (kurikulum_id, sumber_sipintas) where sumber_sipintas is not null;
create index if not exists mata_kuliah_kode_idx on siporto.mata_kuliah (kode);
comment on table siporto.mata_kuliah is 'Katalog MK per kurikulum. Sumber tunggal MK untuk Lapor Geodesi (transparansi nilai) & Sistem Asisten — lihat private.sp_mk_semester().';
comment on column siporto.mata_kuliah.sumber_sipintas is 'MK yang capaian PI mahasiswanya diambil dari SIPINTAS (skripsi/tesis/disertasi), bukan dari portofolio kelas.';

create table if not exists siporto.mk_cpmk (
  mk_id      uuid not null references siporto.mata_kuliah(id) on delete cascade,
  nomor      smallint not null check (nomor between 1 and 30),
  deskripsi  text,
  pi         text[] not null default '{}',
  primary key (mk_id, nomor)
);
comment on table siporto.mk_cpmk is 'Pemetaan CPMK → PI dari RPKPS (List MK DTGD kolom "Pemetaan CPMK-PI"): otomatisasi saat membuat portofolio.';

create table if not exists siporto.mk_pi (
  mk_id    uuid not null references siporto.mata_kuliah(id) on delete cascade,
  pi       text not null check (pi ~ '^[a-z][0-9]{1,2}$'),
  tingkat  smallint check (tingkat between 1 and 3),
  primary key (mk_id, pi)
);
comment on table siporto.mk_pi is 'PI yang didukung MK (peta kurikulum; tingkat 1–3 = intensitas). Untuk MK tanpa pemetaan CPMK.';

create table if not exists siporto.mk_ekuivalen (
  mk_id       uuid not null references siporto.mata_kuliah(id) on delete cascade,
  mk_lama_id  uuid not null references siporto.mata_kuliah(id) on delete cascade,
  primary key (mk_id, mk_lama_id),
  check (mk_id <> mk_lama_id)
);
comment on table siporto.mk_ekuivalen is 'MK kurikulum baru ↔ MK kurikulum lama (kolom "Link RPKPS Lama" peta kurikulum 2026). Untuk time series MK lintas kurikulum.';

create table if not exists siporto.bok (
  mk_id   uuid not null references siporto.mata_kuliah(id) on delete cascade,
  bidang  text not null check (btrim(bidang) <> '' and length(bidang) <= 80),
  sub     text not null check (btrim(sub) <> '' and length(sub) <= 80),
  bobot   numeric(5,2) not null check (bobot > 0 and bobot <= 100),
  primary key (mk_id, bidang, sub)
);
comment on table siporto.bok is 'Pemetaan MK ke Body of Knowledge (bidang → sub-bidang : bobot %).';

-- ---------------------------------------------------------------- penawaran per semester + pengampu
create table if not exists siporto.penawaran (
  id          uuid primary key default gen_random_uuid(),
  semester    text not null check (semester ~ '^(19|20)[0-9]{2}-[12]$'),
  mk_id       uuid not null references siporto.mata_kuliah(id) on update cascade,
  catatan     text,
  sumber      text not null default 'sistem',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (semester, mk_id)
);
create index if not exists penawaran_mk_idx on siporto.penawaran (mk_id);

create table if not exists siporto.pengampu (
  penawaran_id  uuid not null references siporto.penawaran(id) on delete cascade,
  orang_id      uuid not null references core.orang(id),
  urutan        smallint not null check (urutan between 1 and 8),
  primary key (penawaran_id, orang_id),
  unique (penawaran_id, urutan)
);
create index if not exists pengampu_orang_idx on siporto.pengampu (orang_id);

-- ---------------------------------------------------------------- mahasiswa (register SIPORTO)
create table if not exists siporto.mahasiswa (
  nim         text primary key check (nim ~ '^[0-9]{2}/[0-9]{4,7}/[A-Z]{2,4}/[0-9]{3,6}$'),
  nama        text not null check (btrim(nama) <> ''),
  jenjang     text check (jenjang in ('S1','S2','S3')),
  angkatan    smallint generated always as ((2000 + left(nim, 2)::int)::smallint) stored,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists mahasiswa_jenjang_idx on siporto.mahasiswa (jenjang, angkatan);
comment on table siporto.mahasiswa is 'Mahasiswa yang punya nilai portofolio (termasuk alumni dari data lama). Dihubungkan ke core.mahasiswa lewat NIM.';

-- ---------------------------------------------------------------- portofolio kelas
create table if not exists siporto.portofolio (
  id                uuid primary key default gen_random_uuid(),
  penawaran_id      uuid not null references siporto.penawaran(id) on delete restrict,
  kelas             text not null check (kelas ~ '^[A-Z0-9]{1,5}$'),
  jumlah_cpmk       smallint check (jumlah_cpmk between 1 and 30),
  cpl               text[] not null default '{}',
  bobot_kategori    jsonb,
  jumlah_mahasiswa  int check (jumlah_mahasiswa between 0 and 1000),
  evaluasi          text check (length(evaluasi) <= 20000),
  rencana           text check (length(rencana) <= 20000),
  sumber            text not null default 'sistem' check (sumber in ('sistem','impor','impor_mhs')),
  dibuat_oleh       uuid references core.orang(id),
  diubah_oleh       uuid references core.orang(id),
  versi             int not null default 1,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (penawaran_id, kelas)
);
comment on column siporto.portofolio.sumber is 'sistem = dibuat di SIPORTO v2 (dihitung DB); impor = baris Portofolio Prodi lama; impor_mhs = hanya ada di Portofolio Mahasiswa lama (capaian kelas = rerata nilai mahasiswa).';

create table if not exists siporto.asesmen (
  portofolio_id  uuid not null references siporto.portofolio(id) on delete cascade,
  urutan         smallint not null check (urutan between 1 and 200),
  cpmk           smallint not null check (cpmk between 1 and 30),
  tipe           text not null check (tipe in ('TUGAS','KUIS','LAPORAN','UTS','UAS','PROJECT')),
  deskripsi      text not null check (btrim(deskripsi) <> '' and length(deskripsi) <= 40),
  bobot          numeric(6,2) not null check (bobot >= 0 and bobot <= 100),
  maks           numeric(8,2) not null check (maks > 0),
  cpl            text not null,
  pi             text not null,
  primary key (portofolio_id, urutan)
);

create table if not exists siporto.nilai_item (
  portofolio_id  uuid not null references siporto.portofolio(id) on delete cascade,
  nim            text not null references siporto.mahasiswa(nim) on update cascade,
  urutan         smallint not null,
  skor           numeric(8,2) check (skor >= 0),
  primary key (portofolio_id, nim, urutan)
);

create table if not exists siporto.capaian_kelas (
  portofolio_id  uuid not null references siporto.portofolio(id) on delete cascade,
  jenis          text not null check (jenis in ('cpmk','cpl','pi')),
  kode           text not null,
  nilai          numeric(6,2) not null check (nilai between -1000 and 1000),   -- data lama memuat nilai negatif (salah input)
  bobot          numeric(6,2),
  primary key (portofolio_id, jenis, kode)
);

create table if not exists siporto.nilai_mahasiswa (
  portofolio_id  uuid not null references siporto.portofolio(id) on delete cascade,
  nim            text not null references siporto.mahasiswa(nim) on update cascade,
  pi             text not null,
  nilai          numeric(6,2) not null check (nilai between -1000 and 1000),   -- data lama memuat nilai negatif (salah input)
  primary key (portofolio_id, nim, pi)
);
create index if not exists nilai_mahasiswa_nim_idx on siporto.nilai_mahasiswa (nim);

-- ---------------------------------------------------------------- trigger: updated_at + audit
do $$
declare t text;
begin
  foreach t in array array['mata_kuliah','penawaran','mahasiswa','portofolio'] loop
    execute format('drop trigger if exists trg_upd on siporto.%I', t);
    execute format('create trigger trg_upd before update on siporto.%I for each row execute function private.set_updated_at()', t);
  end loop;
end $$;
drop trigger if exists trg_audit on siporto.portofolio;
create trigger trg_audit after insert or update or delete on siporto.portofolio for each row execute function private.catat_audit();
drop trigger if exists trg_audit on siporto.mata_kuliah;
create trigger trg_audit after insert or update or delete on siporto.mata_kuliah for each row execute function private.catat_audit();
drop trigger if exists trg_audit on siporto.penawaran;
create trigger trg_audit after insert or update or delete on siporto.penawaran for each row execute function private.catat_audit();
drop trigger if exists trg_audit on siporto.pengampu;
create trigger trg_audit after insert or update or delete on siporto.pengampu for each row execute function private.catat_audit('penawaran_id');
drop trigger if exists trg_audit on siporto.pengaturan;
create trigger trg_audit after update on siporto.pengaturan for each row execute function private.catat_audit('id');

-- ---------------------------------------------------------------- akses: katalog aplikasi + admin
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('siporto', 'SIPORTO', './siporto/', '{dosen}')
on conflict (id) do update set url = excluded.url,
  akses_dasar = (select array(select distinct unnest(core.aplikasi.akses_dasar || '{dosen}'::text[])));

insert into core.akses (orang_id, aplikasi_id, level, catatan)
select o.id, 'siporto', 'admin', 'Admin SIPORTO (keputusan 23 Nov 2026)'
from core.orang o where o.email = 'cecep.pratama@ugm.ac.id'
on conflict (orang_id, aplikasi_id) do update set level = 'admin'
  where core.akses.level not in ('cabut');

-- ---------------------------------------------------------------- kurikulum awal (S1/S2/S3 2021 dari config.js lama; S1 2026 dari Peta Kurikulum 2026)
insert into siporto.kurikulum (id, jenjang, tahun, nama, angkatan_mulai, catatan) values
  ('S1-2021','S1',2021,'Kurikulum 2021 Sarjana Teknik Geodesi',null,'CPL a–k (36 PI). Dipakai SIPORTO lama (config.js).'),
  ('S2-2021','S2',2021,'Kurikulum 2021 Magister Teknik Geomatika',null,'CPL a–h (30 PI).'),
  ('S3-2021','S3',2021,'Kurikulum 2021 Doktor Teknik Geomatika',null,'CPL a–h (25 PI).'),
  ('S1-2026','S1',2026,'Kurikulum 2026 Sarjana Teknik Geodesi',2026,'CPL a–j (36 PI). Sumber: Peta Kurikulum 2026.xlsx, tab SO_PI_IABEE_K26.')
on conflict (id) do nothing;
insert into siporto.cpl (kurikulum_id, kode, deskripsi, deskripsi_en, urutan) values
  ('S1-2021','a','Mampu mengaplikasikan pengetahuan matematik, ilmu alam, teknologi informasi, dan keteknikan dalam bidang Teknik Geodesi dan Geomatik.',null,1),
  ('S1-2021','b','Mampu melakukan desain dan melaksanakan praktik pengukuran/pengambilan data, analisis dan interpretasi data geospasial.',null,2),
  ('S1-2021','c','Mampu melakukan desain sistem, komponen, atau proses untuk memenuhi kebutuhan industri geospasial berdasarkan batasan-batasan yang logis, di antaranya batasan ekonomi, lingkungan, sosial, kebijakan, etik, kesehatan dan keselamatan, manufakturabilitas, dan keberlanjutan.',null,3),
  ('S1-2021','d','Mampu bekerja sama dalam kelompok multi disiplin dan multi budaya.',null,4),
  ('S1-2021','e','Mampu mengidentifikasi, memformulasi dan menyelesaikan permasalahan Teknik Geodesi dan Geomatika',null,5),
  ('S1-2021','f','Mempunyai pemahaman tanggung jawab profesi dan etik berdasarkan pada nilai-nilai Pancasila.',null,6),
  ('S1-2021','g','Mampu berkomunikasi secara efektif dalam Bahasa Indonesia dan Inggris.',null,7),
  ('S1-2021','h','Mempunyai pemahaman pengetahuan yang luas tentang dampak solusi rekayasa dalam konteks global, ekonomi, lingkungan, dan sosial.',null,8),
  ('S1-2021','i','Mengetahui kebutuhan, mempunyai kemampuan pembelajar sepanjang hayat, yang menunjang kesuksesan dalam mendapatkan pekerjaan profesional, memperoleh lisensi profesional, dan/atau melanjutkan studi jenjang akademik.',null,9),
  ('S1-2021','j','Memiliki pengetahuan isu kontemporer.',null,10),
  ('S1-2021','k','Mampu menggunakan teknik, metode, dan peralatan modern yang diperlukan pada praktik keteknikan, khususnya memiliki pengetahuan lanjut pada salah satu bidang keahlian Teknik Geodesi dan Geomatika, yaitu a. Survei dan Pemetaan, b. Fotogrametri dan Penginderaan Jauh, c. Survei Hidrografi, d. Geodesi Geometri dan Geodesi Fisis, e. Geoinformatika dan Infrastruktur Informasi Geospasial.',null,11),
  ('S2-2021','a',null,null,1),
  ('S2-2021','b',null,null,2),
  ('S2-2021','c',null,null,3),
  ('S2-2021','d',null,null,4),
  ('S2-2021','e',null,null,5),
  ('S2-2021','f',null,null,6),
  ('S2-2021','g',null,null,7),
  ('S2-2021','h',null,null,8),
  ('S3-2021','a',null,null,1),
  ('S3-2021','b',null,null,2),
  ('S3-2021','c',null,null,3),
  ('S3-2021','d',null,null,4),
  ('S3-2021','e',null,null,5),
  ('S3-2021','f',null,null,6),
  ('S3-2021','g',null,null,7),
  ('S3-2021','h',null,null,8),
  ('S1-2026','a','Mampu mengaplikasikan prinsip dasar matematika, ilmu alam, teknologi informasi, dan keteknikan dalam bidang Teknik Geodesi dan Geoinformatika.','Ability to apply the basic principle of mathematics, science, information technology, and engineering in Geodetic and Geoinformatics Engineering field.',1),
  ('S1-2026','b','Mampu mendesain dan melaksanakan praktik pengukuran/observasi, analisis, dan interpretasi serta representasi data dan informasi geospasial.','An ability to design and conduct practical experiment, analyze and interpret geospatial data.',2),
  ('S1-2026','c','Mampu mendesain sistem, komponen, atau proses untuk memenuhi kebutuhan industri geospasial dengan mempertimbangkan aspek ekonomi, lingkungan, sosial, hukum, kebijakan, kesehatan, keselamatan, dan keberlanjutan.','An ability to design system, component, or process to meet the needs in geospatial industry while considering economic, environmental, social, legal, policy, health, safety, and sustainability aspects.',3),
  ('S1-2026','d','Mampu bekerja sama secara efektif dalam kelompok multidisiplin dan multi budaya.','Be able to effectively cooperate in a multidisciplinary and multicultural team',4),
  ('S1-2026','e','Mampu mengidentifikasi, memformulasi dan menyelesaikan permasalahan keteknikan geospasial kompleks','Be able to identify, formulate, and solve complex geospatial engineering problems.',5),
  ('S1-2026','f','Memiliki tanggung jawab profesi dan etika berdasarkan pada nilai-nilai Pancasila.','An understanding of professional and ethical responsibility according to the values of Pancasila.',6),
  ('S1-2026','g','Mampu berkomunikasi secara efektif dalam Bahasa Indonesia dan Inggris, baik tertulis maupun lisan.','An ability to communicate effectively in Bahasa Indonesia and English, both in writing and orally.',7),
  ('S1-2026','h','Mampu menerapkan pengetahuan geospasial komprehensif, termasuk manajemen keteknikan dan pengambilan keputusan dengan memperhatikan prinsip ekonomi dalam isu kontemporer dan global.','An ability to apply comprehensive geospatial knowledge, including engineering management and decision-making, while considering economic principles in contemporary and global issues.',8),
  ('S1-2026','i','Mengetahui kebutuhan, mempunyai kemampuan pembelajar sepanjang hayat, yang menunjang kesuksesan dalam mendapatkan pekerjaan profesional, memperoleh lisensi profesional, dan/atau melanjutkan studi jenjang akademik.','A recognition of the need for, and an ability to engage in life-long learning – specifically: graduates will be successful in finding professional employment, attaining professional licensure, and/or pursuing further academic studies.',9),
  ('S1-2026','j','Mampu menggunakan teknik, metode, dan peralatan modern yang diperlukan pada praktik keteknikan, khususnya memiliki pengetahuan lanjut pada salah satu bidang keahlian Teknik Geodesi dan Geoinformatika, yaitu: Survei Keteknikan, Teknik Fotogrametri dan Penginderaan Jauh, Survei Hidrografi, Geodesi Geometri dan Geodesi Fisis, dan Kadaster dan Teknik Geoinformatika.',null,10)
on conflict (kurikulum_id, kode) do nothing;
insert into siporto.pi (kurikulum_id, kode, cpl, deskripsi, deskripsi_en, urutan) values
  ('S1-2021','a1','a','Menjelaskan konsep matematika, ilmu alam, teknologi informasi, dan keteknikan sesuai kondisi yang ditentukan.',null,11),
  ('S1-2021','a2','a','Mengaplikasikan konsep matematika, ilmu alam, teknologi informasi, dan keteknikan dalam kondisi nyata bidang geodesi dan geomatika.',null,12),
  ('S1-2021','a3','a','Membuat kesimpulan hasil aplikasi konsep matematika, ilmu alam, teknologi informasi, dan keteknikan dalam kondisi nyata bidang geodesi dan geomatika.',null,13),
  ('S1-2021','b1','b','Mendesain rencana eksperimen/model.',null,21),
  ('S1-2021','b2','b','Mengambil data dengan variabel yang tepat berdasarkan prosedur eksperimen',null,22),
  ('S1-2021','b3','b','Mengolah data menggunakan metode yang tepat berdasarkan prosedur eksperimen',null,23),
  ('S1-2021','b4','b','Menjelaskan perbedaan antara model dan hasil eksperimen',null,24),
  ('S1-2021','c1','c','Memformulasikan masalah yang kompleks (mengidentifikasi kebutuhan) dan menganalisis batasan',null,31),
  ('S1-2021','c2','c','Menetapkan spesifikasi teknis untuk mengevaluasi solusi alternatif dan hambatan',null,32),
  ('S1-2021','c3','c','Pengambilan data variabel yang sesuai berdasarkan pada spesifikasi teknis yang digunakan',null,33),
  ('S1-2021','c4','c','Menghasilkan solusi alternatif.',null,34),
  ('S1-2021','c5','c','Membuat model dan menganalisis kinerja untuk mengembangkan model.',null,35),
  ('S1-2021','d1','d','Mengenal peran anggota dalam kelompok dan memenuhi peran yang sesuai untuk memastikan kesuksesan tim',null,41),
  ('S1-2021','d2','d','Memadukan masukan dari semua anggota kelompok dan membuat keputusan terkait dengan kriteria objektif',null,42),
  ('S1-2021','d3','d','Mengembangkan komunikasi antar rekan kelompok, mencari umpan balik, dan menggunakan saran.',null,43),
  ('S1-2021','e1','e','Memformulasikan masalah dan mengidentifikasi isu/variabel kunci.',null,51),
  ('S1-2021','e2','e','Mengetahui kebutuhan akan berbagai solusi.',null,52),
  ('S1-2021','e3','e','Menganalisis solusi alternatif untuk permasalahan keteknikan yang kompleks.',null,53),
  ('S1-2021','e4','e','Memberikan justifikasi untuk solusi masalah keteknikan.',null,54),
  ('S1-2021','f1','f','Mengetahui kode dan etika profesi',null,61),
  ('S1-2021','f2','f','Mampu mengevaluasi dimensi profesional dan etik dari permasalahan pada bidang disiplin',null,62),
  ('S1-2021','g1','g','Mempresentasikan konten dengan bahasa sendiri untuk mendemonstrasikan pemahaman baik secara tulisan maupun lisan.',null,71),
  ('S1-2021','g2','g','Memberikan data untuk mendukung klaim atau memberi informasi pada peserta baik secara tulisan maupun lisan',null,72),
  ('S1-2021','g3','g','Menunjukan penggunaan yang tepat dari Bahasa Indonesia dan Inggris',null,73),
  ('S1-2021','g4','g','Melaksanakan presentasi lisan',null,74),
  ('S1-2021','g5','g','Mengkomunikasikan data dan informasi saintifik secara visual',null,75),
  ('S1-2021','h1','h','Mengidentifikasi konteks global, ekonomi, lingkungan, dan sosial dari permasalahan keteknikan',null,81),
  ('S1-2021','h2','h','Menjelaskan dampak keputusan keteknikan terhadap konteks global, ekonomi, lingkungan, dan sosial',null,82),
  ('S1-2021','i1','i','Menunjukkan kesadaran bahwa pendidikan terus berlanjut setelah lulus',null,91),
  ('S1-2021','i2','i','Mendapatkan informasi yang relevan dalam menyelesaikan masalah tanpa pendampingan',null,92),
  ('S1-2021','j1','j','Mengidentifikasi isu-isu kontemporer terkait bidang Teknik Geodesi dan Geomatika.',null,101),
  ('S1-2021','j2','j','Menjelaskan solusi potensial berdasarkan pengetahuan Teknik Geodesi dan Geomatika.',null,102),
  ('S1-2021','k1','k','Mengidentifikasi teknik, metode, dan alat praktis keteknikan modern untuk kondisi tertentu.',null,111),
  ('S1-2021','k2','k','Menjelaskan penggunaan teknik, metode, dan alat praktis keteknikan modern.',null,112),
  ('S1-2021','k3','k','Mengaplikasikan teknik, metode, dan alat praktis keteknikan modern yang dipilih pada kondisi tertentu',null,113),
  ('S1-2021','k4','k','Merefleksikan teknik, metode, dan alat praktis keteknikan modern yang dipilih pada kondisi tertentu',null,114),
  ('S2-2021','a1','a',null,null,11),
  ('S2-2021','a2','a',null,null,12),
  ('S2-2021','a3','a',null,null,13),
  ('S2-2021','b1','b',null,null,21),
  ('S2-2021','b2','b',null,null,22),
  ('S2-2021','b3','b',null,null,23),
  ('S2-2021','b4','b',null,null,24),
  ('S2-2021','c1','c',null,null,31),
  ('S2-2021','c2','c',null,null,32),
  ('S2-2021','c3','c',null,null,33),
  ('S2-2021','d1','d',null,null,41),
  ('S2-2021','d2','d',null,null,42),
  ('S2-2021','d3','d',null,null,43),
  ('S2-2021','d4','d',null,null,44),
  ('S2-2021','d5','d',null,null,45),
  ('S2-2021','e1','e',null,null,51),
  ('S2-2021','e2','e',null,null,52),
  ('S2-2021','f1','f',null,null,61),
  ('S2-2021','f2','f',null,null,62),
  ('S2-2021','f3','f',null,null,63),
  ('S2-2021','f4','f',null,null,64),
  ('S2-2021','g1','g',null,null,71),
  ('S2-2021','g2','g',null,null,72),
  ('S2-2021','g3','g',null,null,73),
  ('S2-2021','g4','g',null,null,74),
  ('S2-2021','g5','g',null,null,75),
  ('S2-2021','h1','h',null,null,81),
  ('S2-2021','h2','h',null,null,82),
  ('S2-2021','h3','h',null,null,83),
  ('S2-2021','h4','h',null,null,84),
  ('S3-2021','a1','a',null,null,11),
  ('S3-2021','a2','a',null,null,12),
  ('S3-2021','b1','b',null,null,21),
  ('S3-2021','b2','b',null,null,22),
  ('S3-2021','c1','c',null,null,31),
  ('S3-2021','c2','c',null,null,32),
  ('S3-2021','c3','c',null,null,33),
  ('S3-2021','d1','d',null,null,41),
  ('S3-2021','d2','d',null,null,42),
  ('S3-2021','d3','d',null,null,43),
  ('S3-2021','d4','d',null,null,44),
  ('S3-2021','e1','e',null,null,51),
  ('S3-2021','e2','e',null,null,52),
  ('S3-2021','e3','e',null,null,53),
  ('S3-2021','e4','e',null,null,54),
  ('S3-2021','f1','f',null,null,61),
  ('S3-2021','f2','f',null,null,62),
  ('S3-2021','f3','f',null,null,63),
  ('S3-2021','g1','g',null,null,71),
  ('S3-2021','g2','g',null,null,72),
  ('S3-2021','g3','g',null,null,73),
  ('S3-2021','h1','h',null,null,81),
  ('S3-2021','h2','h',null,null,82),
  ('S3-2021','h3','h',null,null,83),
  ('S3-2021','h4','h',null,null,84),
  ('S1-2026','a1','a','Menjelaskan konsep matematika, ilmu alam, teknologi informasi, dan keteknikan sesuai kondisi yang ditentukan.','Explain the concepts of mathematics, science, information technology, and engineering needed for a given situation',11),
  ('S1-2026','a2','a','Mengaplikasikan konsep matematika, ilmu alam, teknologi informasi, dan keteknikan dalam kondisi nyata bidang geodesi dan geoinformatika.','Apply the concepts of mathematics, science, information technology, and engineering to solve real-world situations in the field of geodesy and geoinformatics.',12),
  ('S1-2026','a3','a','Memvalidasi dan menyimpulkan hasil aplikasi konsep matematika, ilmu alam, teknologi informasi, dan keteknikan dalam kondisi nyata bidang geodesi dan geoinformatika.','Able to validate and conclude the results of the application of the concepts of math, science, information technology and engineering in the field of geodesy and geoinformatics',13),
  ('S1-2026','b1','b','Mendesain rencana praktikum/model','Design an Experiment Plan or a model',21),
  ('S1-2026','b2','b','Mengambil data dengan variabel yang tepat berdasarkan prosedur praktikum','Acquire data on appropriate variables based on practicum procedures',22),
  ('S1-2026','b3','b','Mengolah data menggunakan metode yang tepat berdasarkan prosedur eksperimen','Process data using appropriate methods based on experimental procedures',23),
  ('S1-2026','b4','b','Menjelaskan perbedaan antara model dan hasil eksperimen','Explain discrepancies between model and experiment',24),
  ('S1-2026','c1','c','Memformulasikan masalah yang kompleks (mengidentifikasi kebutuhan) dan menganalisis batasan','Formulate the complex problem (identify the “need”) and analyze constraints',31),
  ('S1-2026','c2','c','Menetapkan spesifikasi teknis untuk mengevaluasi solusi alternatif dan hambatan','Establish “fitness” criteria for evaluating potential solutions and tradeoffs',32),
  ('S1-2026','c3','c','Pengambilan data variabel yang sesuai berdasarkan pada spesifikasi teknis yang digunakan','Acquire data on appropriate variables based on technical specifications',33),
  ('S1-2026','c4','c','Menghasilkan solusi alternatif.','Generate alternative solutions',34),
  ('S1-2026','c5','c','Membuat model dan menganalisis kinerja untuk mengembangkan model.','Develop a model and analyze performance to improve model',35),
  ('S1-2026','d1','d','Mengenal peran anggota dalam kelompok dan memenuhi peran yang sesuai untuk memastikan kesuksesan tim','Recognizes participant roles in a team setting and fulfills appropriate roles to assure team success',41),
  ('S1-2026','d2','d','Memadukan masukan dari semua anggota kelompok dan membuat keputusan terkait dengan kriteria objektif','Integrates input from all team members and makes decisions in relation to objective criteria',42),
  ('S1-2026','d3','d','Mengembangkan komunikasi antar rekan kelompok, mencari umpan balik, dan menggunakan saran.','Improves communication among teammates and asks for feedback and uses suggestions',43),
  ('S1-2026','e1','e','Memformulasikan masalah dan mengidentifikasi isu/variabel kunci.','Formulate the problem and identify key issues/variables',51),
  ('S1-2026','e2','e','Mengetahui kebutuhan akan berbagai solusi.','Recognize the need for multiple solutions',52),
  ('S1-2026','e3','e','Menganalisis solusi alternatif untuk permasalahan keteknikan yang kompleks.','Analyze alternative solutions to a complex engineering problem',53),
  ('S1-2026','e4','e','Memberikan justifikasi untuk solusi masalah keteknikan.','Justify a solution to an engineering problem',54),
  ('S1-2026','f1','f','Mengetahui kode dan etika profesi','Knows codes of profession and ethics for the discipline',61),
  ('S1-2026','f2','f','Mampu mengevaluasi dimensi profesional dan etik dari permasalahan pada bidang disiplin','Able to evaluate the professional and ethical dimensions of a problem in the discipline',62),
  ('S1-2026','g1','g','Menjelaskan konten geospasial secara lisan dan tertulis menggunakan Bahasa Indonesia dan Inggris.','Explaining geospatial content orally and in writing using Indonesian and English.',71),
  ('S1-2026','g2','g','Memberikan data untuk mendukung klaim atau memberi informasi pada peserta baik secara tulisan maupun lisan','Provide data to support claims or inform audience either written or spoken',72),
  ('S1-2026','g3','g','Menunjukan penggunaan yang tepat dari Bahasa Indonesia dan Inggris','Demonstrate proper use of Bahasa Indonesia or English',73),
  ('S1-2026','g4','g','Melaksanakan presentasi lisan','Deliver an oral presentation',74),
  ('S1-2026','g5','g','Mengkomunikasikan data dan informasi saintifik secara visual','Communicate scientific data and information visually',75),
  ('S1-2026','h1','h','Mengidentifikasi konteks global, ekonomi, lingkungan, dan sosial dari permasalahan keteknikan','Identify the global, economic, environmental, and societal context of an engineering problem',81),
  ('S1-2026','h2','h','Menjelaskan dampak keputusan keteknikan terhadap konteks global, ekonomi, lingkungan, dan sosial','Explain the impact of engineering decisions in a global, economic, environmental and societal context',82),
  ('S1-2026','h3','h','Mengidentifikasi isu-isu kontemporer terkait bidang Teknik Geodesi dan Geoinformatika.','Identify contemporary issues related to geodetic and geoinformatics engineering',83),
  ('S1-2026','h4','h','Menjelaskan solusi potensial berdasarkan pengetahuan Teknik Geodesi dan Geoinformatika.','Explain potential solutions based on geodetic and geoinformatics engineering knowledge',84),
  ('S1-2026','i1','i','Mampu mengevaluasi diri, mengelola waktu, dan pengembangan informasi bidang Teknik Geodesi dan Geoinformatika serta bidang terkait lainnya.','Be able to perform self-evaluation, manage time effectively, and pursue continuous learning on geodetic and geoinformatics engineering or related fields.',91),
  ('S1-2026','i2','i','Menemukan informasi yang relevan dalam menyelesaikan masalah tanpa pendampingan.','Able to find relevant information related to the problem solution without guidance',92),
  ('S1-2026','j1','j','Mengidentifikasi teknik, metode, dan alat praktis teknologi geospasial modern.','Identify necessary techniques, skills and tools of modern geospatial engineering practice',101),
  ('S1-2026','j2','j','Menjelaskan penggunaan teknik, metode, dan alat praktis teknologi geospasial modern.','Explain the use of specific techniques, skills and tools of modern geospatial engineering practice',102),
  ('S1-2026','j3','j','Mengaplikasikan teknik, metode, dan alat praktis teknologi geospasial modern','Apply the chosen techniques, skills and tools of modern geospatial engineering practice',103),
  ('S1-2026','j4','j','Merefleksikan teknik, metode, dan alat praktis teknologi geospasial modern yang dipilih pada kondisi tertentu.','Reflect on the choice of techniques, skills and tools of modern engineering practice applied to the given situation',104)
on conflict (kurikulum_id, kode) do nothing;
-- Ekuivalensi bawaan K2021 → K2026 (S1): a1–i2 sama kode; j1→h3, j2→h4 (isu kontemporer pindah ke CPL h); k1–k4→j1–j4 (teknik & alat modern).
-- Dapat diubah admin di menu Kelola → Kurikulum.
insert into siporto.pi_ekuivalen (kurikulum_asal, pi_asal, kurikulum_tujuan, pi_tujuan) values
  ('S1-2021','a1','S1-2026','a1'),
  ('S1-2021','a2','S1-2026','a2'),
  ('S1-2021','a3','S1-2026','a3'),
  ('S1-2021','b1','S1-2026','b1'),
  ('S1-2021','b2','S1-2026','b2'),
  ('S1-2021','b3','S1-2026','b3'),
  ('S1-2021','b4','S1-2026','b4'),
  ('S1-2021','c1','S1-2026','c1'),
  ('S1-2021','c2','S1-2026','c2'),
  ('S1-2021','c3','S1-2026','c3'),
  ('S1-2021','c4','S1-2026','c4'),
  ('S1-2021','c5','S1-2026','c5'),
  ('S1-2021','d1','S1-2026','d1'),
  ('S1-2021','d2','S1-2026','d2'),
  ('S1-2021','d3','S1-2026','d3'),
  ('S1-2021','e1','S1-2026','e1'),
  ('S1-2021','e2','S1-2026','e2'),
  ('S1-2021','e3','S1-2026','e3'),
  ('S1-2021','e4','S1-2026','e4'),
  ('S1-2021','f1','S1-2026','f1'),
  ('S1-2021','f2','S1-2026','f2'),
  ('S1-2021','g1','S1-2026','g1'),
  ('S1-2021','g2','S1-2026','g2'),
  ('S1-2021','g3','S1-2026','g3'),
  ('S1-2021','g4','S1-2026','g4'),
  ('S1-2021','g5','S1-2026','g5'),
  ('S1-2021','h1','S1-2026','h1'),
  ('S1-2021','h2','S1-2026','h2'),
  ('S1-2021','i1','S1-2026','i1'),
  ('S1-2021','i2','S1-2026','i2'),
  ('S1-2021','j1','S1-2026','h3'),
  ('S1-2021','j2','S1-2026','h4'),
  ('S1-2021','k1','S1-2026','j1'),
  ('S1-2021','k2','S1-2026','j2'),
  ('S1-2021','k3','S1-2026','j3'),
  ('S1-2021','k4','S1-2026','j4')
on conflict do nothing;

-- =====================================================================
-- Fungsi bantu (private.sp_*)
-- =====================================================================
create or replace function private.sp_level()
returns text language sql stable security definer set search_path = '' as $$
  select private.level_akses('siporto')
$$;

create or replace function private.sp_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.sp_level() in ('admin','superadmin'), false)
$$;

create or replace function private.sp_dosen()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from core.dosen d where d.orang_id = private.orang_saya() and d.status in ('Aktif',''))
$$;

create or replace function private.sp_cek_boleh()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if private.orang_saya() is null or private.sp_level() is null then
    raise exception 'Anda tidak memiliki akses ke SIPORTO.' using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;

create or replace function private.sp_cek_admin(p_aksi text)
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.sp_admin() then
    raise exception 'Hanya admin SIPORTO yang dapat %.', p_aksi using errcode = '42501';
  end if;
  return private.orang_saya();
end $$;

create or replace function private.sp_teks(p text, p_maks int)
returns text language sql immutable set search_path = '' as $$
  select nullif(left(btrim(regexp_replace(coalesce(p, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F]', '', 'g')), p_maks), '')
$$;

-- '2025-2' → 'Genap 2025/2026'
create or replace function private.sp_label_semester(p text)
returns text language sql immutable set search_path = '' as $$
  select case when p ~ '^[0-9]{4}-[12]$' then
    (case when right(p, 1) = '1' then 'Gasal ' else 'Genap ' end) || left(p, 4) || '/' || (left(p, 4)::int + 1)
  else p end
$$;

-- tanggal → kode semester (Agustus–Januari = Gasal; Februari–Juli = Genap tahun akademik sebelumnya)
create or replace function private.sp_semester_tanggal(p date)
returns text language sql immutable set search_path = '' as $$
  select case
    when p is null then null
    when extract(month from p) >= 8 then extract(year from p)::int || '-1'
    when extract(month from p) = 1 then (extract(year from p)::int - 1) || '-1'
    else (extract(year from p)::int - 1) || '-2' end
$$;

create or replace function private.sp_semester_aktif()
returns text language sql stable security definer set search_path = '' as $$
  select g.semester_aktif from siporto.pengaturan g where g.id
$$;

-- semester sebelum p ('2026-1' → '2025-2')
create or replace function private.sp_semester_sebelum(p text)
returns text language sql immutable set search_path = '' as $$
  select case when right(p, 1) = '2' then left(p, 4) || '-1' else (left(p, 4)::int - 1) || '-2' end
$$;

create or replace function private.sp_pengampu(p_penawaran uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from siporto.pengampu g where g.penawaran_id = p_penawaran and g.orang_id = private.orang_saya())
$$;

-- Kurikulum default (lensa) untuk seorang mahasiswa: kurikulum terbaru jenjangnya dengan angkatan_mulai ≤ angkatan.
create or replace function private.sp_kurikulum_mhs(p_nim text, p_jenjang text)
returns text language sql stable security definer set search_path = '' as $$
  select k.id from siporto.kurikulum k
  where k.jenjang = p_jenjang
    and (k.angkatan_mulai is null or k.angkatan_mulai <= 2000 + left(p_nim, 2)::int)
  order by coalesce(k.angkatan_mulai, 0) desc, k.tahun desc
  limit 1
$$;

-- Peta padanan PI ke lensa kurikulum p_lensa: (kurikulum asal k, PI asal p) → PI lensa q. Kurikulum sama → identitas.
create or replace function private.sp_peta_pi(p_lensa text)
returns table (k text, p text, q text) language sql stable security definer set search_path = '' as $$
  select x.kurikulum_id, x.kode, x.kode from siporto.pi x where x.kurikulum_id = p_lensa
  union
  select e.kurikulum_asal, e.pi_asal, e.pi_tujuan from siporto.pi_ekuivalen e where e.kurikulum_tujuan = p_lensa
  union
  select e.kurikulum_tujuan, e.pi_tujuan, e.pi_asal from siporto.pi_ekuivalen e where e.kurikulum_asal = p_lensa
$$;

-- Peta padanan CPL, diturunkan dari padanan PI-nya (mis. K2021 j → K2026 h; K2021 k → K2026 j).
create or replace function private.sp_peta_cpl(p_lensa text)
returns table (k text, c text, d text) language sql stable security definer set search_path = '' as $$
  select distinct s.kurikulum_id, s.cpl, t.cpl
  from private.sp_peta_pi(p_lensa) x
  join siporto.pi s on s.kurikulum_id = x.k and s.kode = x.p
  join siporto.pi t on t.kurikulum_id = p_lensa and t.kode = x.q
$$;

-- Capaian kelas (CPL & PI) dalam lensa kurikulum p_lensa. Beberapa kode asal → satu kode lensa: dirata-rata.
create or replace function private.sp_capaian_lensa(p_lensa text)
returns table (portofolio_id uuid, jenis text, kode text, nilai numeric)
language sql stable security definer set search_path = '' as $$
  with pp as (select * from private.sp_peta_pi(p_lensa)),
       pc as (select * from private.sp_peta_cpl(p_lensa)),
       src as (
         select c.portofolio_id, c.jenis, c.kode, c.nilai, m.kurikulum_id
         from siporto.capaian_kelas c
         join siporto.portofolio p on p.id = c.portofolio_id
         join siporto.penawaran w on w.id = p.penawaran_id
         join siporto.mata_kuliah m on m.id = w.mk_id
         where c.jenis in ('pi','cpl'))
  select s.portofolio_id, s.jenis, x.kode, avg(s.nilai)
  from src s
  join lateral (
    select pp.q from pp where s.jenis = 'pi' and pp.k = s.kurikulum_id and pp.p = s.kode
    union all
    select pc.d from pc where s.jenis = 'cpl' and pc.k = s.kurikulum_id and pc.c = s.kode
  ) x(kode) on true
  group by s.portofolio_id, s.jenis, x.kode
$$;

create or replace function private.sp_eval(p numeric)
returns text language sql immutable set search_path = '' as $$
  select case when p is null then null when p < 60 then 'Kurang' when p < 70 then 'Cukup' when p < 80 then 'Baik' else 'Sangat Baik' end
$$;

-- ---------------------------------------------------------------------
-- MESIN HITUNG portofolio kelas (port 1:1 dari buatPorto.js generateCPMKPortfolio + sendToSheet).
--   p_asesmen : [{urutan, cpmk, tipe, deskripsi, bobot, maks, cpl, pi}]
--   p_mhs     : [{nim, nama, skor: {"<urutan>": angka|null}}]
-- Hasil: {item:[{urutan,rata}], cpmk:[{kode,nilai,bobot}], cpl:[{kode,nilai}], pi:[{kode,nilai}],
--         mahasiswa:[{nim, pi:{kode:nilai}}]}  — semua dibulatkan 2 desimal (toFixed(2) lama).
-- ---------------------------------------------------------------------
create or replace function private.sp_hitung(p_asesmen jsonb, p_mhs jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  with a as (
    select x.urutan, x.cpmk, x.bobot, x.maks, nullif(x.cpl, '') as cpl, nullif(x.pi, '') as pi
    from jsonb_to_recordset(coalesce(p_asesmen, '[]')) as x(urutan int, cpmk int, bobot numeric, maks numeric, cpl text, pi text)
  ),
  m as (
    select x.nim, x.skor from jsonb_to_recordset(coalesce(p_mhs, '[]')) as x(nim text, skor jsonb)
  ),
  s as (   -- skor/maks × 100 untuk setiap mahasiswa × item yang terisi
    select m.nim, a.urutan, (m.skor ->> a.urutan::text)::numeric / a.maks * 100 as v
    from m cross join a
    where m.skor ? a.urutan::text and jsonb_typeof(m.skor -> a.urutan::text) = 'number'
  ),
  item as (
    select a.urutan, a.cpmk, a.bobot, a.cpl, a.pi, coalesce((select avg(s.v) from s where s.urutan = a.urutan), 0) as rata
    from a
  ),
  mhs_pi as (
    select m.nim, pp.pi, coalesce(avg(s.v), 0) as v
    from m cross join (select distinct a.pi from a where a.pi is not null) pp
    join a ai on ai.pi = pp.pi
    left join s on s.nim = m.nim and s.urutan = ai.urutan
    group by m.nim, pp.pi
  )
  select jsonb_build_object(
    'item', coalesce((select jsonb_agg(jsonb_build_object('urutan', urutan, 'rata', round(rata, 2)) order by urutan) from item), '[]'),
    'cpmk', coalesce((select jsonb_agg(jsonb_build_object('kode', cpmk::text, 'nilai', round(avg_r, 2), 'bobot', round(sum_b, 2)) order by cpmk)
                      from (select cpmk, avg(rata) avg_r, sum(bobot) sum_b from item group by cpmk) q), '[]'),
    'cpl', coalesce((select jsonb_agg(jsonb_build_object('kode', cpl, 'nilai', round(avg_r, 2)) order by cpl)
                     from (select cpl, avg(rata) avg_r from item where cpl is not null group by cpl) q), '[]'),
    'pi', coalesce((select jsonb_agg(jsonb_build_object('kode', pi, 'nilai', round(avg_r, 2)) order by pi)
                    from (select pi, avg(rata) avg_r from item where pi is not null group by pi) q), '[]'),
    'mahasiswa', coalesce((select jsonb_agg(jsonb_build_object('nim', nim, 'pi', pis) order by nim)
                           from (select nim, jsonb_object_agg(pi, round(v, 2)) pis from mhs_pi group by nim) q), '[]'))
$$;

-- Validasi + normalisasi isian portofolio. Mengembalikan objek bersih atau melempar galat yang jelas.
create or replace function private.sp_validasi_porto(p jsonb, p_kurikulum text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  r record; v_n int := 0; v_tot numeric := 0; v_jml int; v_cpl text[];
  v_des text[] := '{}'; v_nim text[] := '{}'; v_as jsonb := '[]'; v_mh jsonb := '[]';
  v_key text; v_val jsonb; v_sk jsonb;
begin
  v_jml := nullif(p ->> 'jumlah_cpmk', '')::int;
  if v_jml is null or v_jml < 1 or v_jml > 30 then raise exception 'Jumlah CPMK harus 1–30.'; end if;
  if jsonb_typeof(p -> 'asesmen') <> 'array' or jsonb_array_length(p -> 'asesmen') = 0 then
    raise exception 'Rencana asesmen masih kosong.';
  end if;
  if jsonb_array_length(p -> 'asesmen') > 200 then raise exception 'Rencana asesmen maksimal 200 baris.'; end if;
  for r in select * from jsonb_to_recordset(p -> 'asesmen') as x(cpmk int, tipe text, deskripsi text, bobot numeric, maks numeric, cpl text, pi text) loop
    v_n := v_n + 1;
    r.deskripsi := private.sp_teks(r.deskripsi, 40);
    if r.deskripsi is null then raise exception 'Baris asesmen %: deskripsi wajib diisi.', v_n; end if;
    if lower(r.deskripsi) = any (v_des) then raise exception 'Baris asesmen %: deskripsi "%" sudah dipakai — deskripsi harus unik.', v_n, r.deskripsi; end if;
    v_des := v_des || lower(r.deskripsi);
    if r.deskripsi ~ '[,;/"]' then raise exception 'Baris asesmen %: deskripsi tidak boleh memuat koma, titik koma, garis miring, atau tanda kutip.', v_n; end if;
    if r.cpmk is null or r.cpmk < 1 or r.cpmk > v_jml then raise exception 'Baris asesmen %: CPMK harus 1–%.', v_n, v_jml; end if;
    if r.tipe is null or upper(r.tipe) not in ('TUGAS','KUIS','LAPORAN','UTS','UAS','PROJECT') then raise exception 'Baris asesmen %: tipe tidak dikenal.', v_n; end if;
    if r.bobot is null or r.bobot < 0 or r.bobot > 100 then raise exception 'Baris asesmen %: bobot harus 0–100.', v_n; end if;
    if r.maks is null or r.maks <= 0 or r.maks > 100000 then raise exception 'Baris asesmen %: nilai maksimal harus > 0.', v_n; end if;
    if not exists (select 1 from siporto.pi x where x.kurikulum_id = p_kurikulum and x.kode = lower(r.pi) and x.cpl = lower(r.cpl)) then
      raise exception 'Baris asesmen %: pasangan CPL "%" dan PI "%" tidak ada di kurikulum %.', v_n, coalesce(r.cpl, '-'), coalesce(r.pi, '-'), p_kurikulum;
    end if;
    v_tot := v_tot + r.bobot;
    v_as := v_as || jsonb_build_object('urutan', v_n, 'cpmk', r.cpmk, 'tipe', upper(r.tipe), 'deskripsi', r.deskripsi,
                                       'bobot', round(r.bobot, 2), 'maks', r.maks, 'cpl', lower(r.cpl), 'pi', lower(r.pi));
  end loop;
  if abs(v_tot - 100) > 0.1 then raise exception 'Total bobot rencana asesmen %%% — harus 100%%.', round(v_tot, 2); end if;

  if jsonb_typeof(p -> 'mahasiswa') <> 'array' or jsonb_array_length(p -> 'mahasiswa') = 0 then
    raise exception 'Nilai mahasiswa belum diunggah.';
  end if;
  if jsonb_array_length(p -> 'mahasiswa') > 1000 then raise exception 'Maksimal 1000 mahasiswa per kelas.'; end if;
  v_n := 0;
  for r in select * from jsonb_to_recordset(p -> 'mahasiswa') as x(nim text, nama text, skor jsonb) loop
    v_n := v_n + 1;
    r.nim := upper(regexp_replace(coalesce(r.nim, ''), '\s', '', 'g'));
    if r.nim !~ '^[0-9]{2}/[0-9]{4,7}/[A-Z]{2,4}/[0-9]{3,6}$' then
      raise exception 'Mahasiswa baris %: NIM "%" tidak valid (contoh 22/123456/TK/54321).', v_n, left(coalesce(r.nim, ''), 30);
    end if;
    if r.nim = any (v_nim) then raise exception 'NIM % muncul lebih dari sekali.', r.nim; end if;
    v_nim := v_nim || r.nim;
    r.nama := private.sp_teks(r.nama, 150);
    if r.nama is null then raise exception 'Mahasiswa baris % (%): nama wajib diisi.', v_n, r.nim; end if;
    v_sk := '{}';
    for v_key, v_val in select * from jsonb_each(coalesce(r.skor, '{}')) loop
      if v_key !~ '^[0-9]+$' or v_key::int < 1 or v_key::int > jsonb_array_length(v_as) then continue; end if;
      if jsonb_typeof(v_val) = 'number' then
        if (v_val #>> '{}')::numeric < 0 or (v_val #>> '{}')::numeric > 100000 then
          raise exception 'Nilai % (%) di luar rentang.', r.nim, v_val;
        end if;
        v_sk := v_sk || jsonb_build_object(v_key, round((v_val #>> '{}')::numeric, 2));
      elsif jsonb_typeof(v_val) <> 'null' then
        raise exception 'Nilai % untuk item % bukan angka.', r.nim, v_key;
      end if;
    end loop;
    v_mh := v_mh || jsonb_build_object('nim', r.nim, 'nama', r.nama, 'skor', v_sk);
  end loop;

  select array(select distinct lower(btrim(x)) from jsonb_array_elements_text(coalesce(p -> 'cpl', '[]')) x
               where exists (select 1 from siporto.cpl c where c.kurikulum_id = p_kurikulum and c.kode = lower(btrim(x)))
               order by 1) into v_cpl;
  return jsonb_build_object('jumlah_cpmk', v_jml, 'cpl', to_jsonb(v_cpl), 'asesmen', v_as, 'mahasiswa', v_mh,
                            'bobot_kategori', case when jsonb_typeof(p -> 'bobot_kategori') = 'object' then p -> 'bobot_kategori' end,
                            'evaluasi', private.sp_teks(p ->> 'evaluasi', 20000), 'rencana', private.sp_teks(p ->> 'rencana', 20000));
end $$;

-- Boleh mengisi/mengganti portofolio untuk penawaran ini?
--   admin: semua; pengampu: semester aktif & satu semester sebelumnya; penawaran tanpa pengampu pada semester aktif:
--   semua dosen (otomatis dicatat sebagai pengampu saat menyimpan).
create or replace function private.sp_boleh_isi(p_penawaran uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare w record; v_akt text := private.sp_semester_aktif();
begin
  select * into w from siporto.penawaran where id = p_penawaran;
  if not found then return null; end if;
  if private.sp_admin() then return 'admin'; end if;
  if not private.sp_dosen() then return null; end if;
  if w.semester not in (v_akt, private.sp_semester_sebelum(v_akt)) then return null; end if;
  if private.sp_pengampu(p_penawaran) then return 'pengampu'; end if;
  if not exists (select 1 from siporto.pengampu g where g.penawaran_id = p_penawaran) then return 'tanpa_pengampu'; end if;
  return null;
end $$;

-- Satu MK per semester untuk sistem lain (Lapor Geodesi transparansi nilai, Sistem Asisten). SECURITY DEFINER,
-- TIDAK diberikan ke authenticated: panggil dari RPC schema lain (lihat claude/siporto-sinkron-mk.md).
create or replace function private.sp_mk_semester(p_semester text default null)
returns table (semester text, jenjang text, kurikulum_id text, mk_id uuid, kode text, nama text, sks smallint,
               semester_kurikulum smallint, pengampu jsonb)
language sql stable security definer set search_path = '' as $$
  select w.semester, k.jenjang, m.kurikulum_id, m.id, m.kode, m.nama, m.sks, m.semester,
         coalesce((select jsonb_agg(jsonb_build_object('orang_id', o.id, 'email', o.email, 'kode_dosen', d.kode_dosen,
                                                        'nama', coalesce(d.nama_gelar, o.nama), 'urutan', g.urutan) order by g.urutan)
                   from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                   where g.penawaran_id = w.id), '[]')
  from siporto.penawaran w
  join siporto.mata_kuliah m on m.id = w.mk_id
  join siporto.kurikulum k on k.id = m.kurikulum_id
  where w.semester = coalesce(p_semester, (select g.semester_aktif from siporto.pengaturan g where g.id))
$$;
comment on function private.sp_mk_semester(text) is 'Daftar MK berjalan (default: semester aktif SIPORTO) + pengampu. Sumber tunggal MK untuk sistem lain.';

-- ---------------------------------------------------------------- RLS + grant (tanpa akses tabel langsung)
do $$
declare t text;
begin
  foreach t in array array['pengaturan','kurikulum','cpl','pi','pi_ekuivalen','mata_kuliah','mk_cpmk','mk_pi','mk_ekuivalen','bok',
                           'penawaran','pengampu','mahasiswa','portofolio','asesmen','nilai_item','capaian_kelas','nilai_mahasiswa'] loop
    execute format('alter table siporto.%I enable row level security', t);
  end loop;
end $$;
revoke all on schema siporto from public, anon;
revoke all on all tables in schema siporto from public, anon, authenticated;
revoke all on all functions in schema siporto from public, anon, authenticated;
alter default privileges in schema siporto revoke execute on functions from public;
alter default privileges in schema siporto revoke all on tables from anon, authenticated;
grant usage on schema siporto to authenticated;

-- ---------------------------------------------------------------------
-- Baris nilai PI mahasiswa (portofolio kelas + SIPINTAS skripsi/tesis/disertasi), dikonversi ke lensa kurikulum.
-- MK dengan sumber_sipintas: bila SIPINTAS punya nilai terkunci untuk mahasiswa tsb, baris impor lama diabaikan.
-- ---------------------------------------------------------------------
create or replace function private.sp_baris_mhs(p_nims text[], p_lensa text)
returns table (nim text, ref text, semester text, mk_id uuid, kode text, nama text, kelas text, sks smallint,
               kurikulum_id text, sumber text, pi text, nilai numeric, tanpa_padanan int)
language sql stable security definer set search_path = '' as $$
  with pp as (select * from private.sp_peta_pi(p_lensa)),
  ta as (   -- capaian PI tugas akhir dari SIPINTAS (pengganti tulisan GAS SIPINTAS ke sheet Portofolio Mahasiswa)
    select cm.nim, t.id as ta_id, t.jenis, lower(btrim(r.pi)) as pi, round(avg(i.skor), 2) as nilai
    from sipintas.tugas_akhir t
    join core.mahasiswa cm on cm.orang_id = t.mahasiswa_id and cm.nim = any (p_nims)
    join sipintas.ujian u on u.tugas_akhir_id = t.id and u.status <> 'dibatalkan'
    join sipintas.penilaian pn on pn.ujian_id = u.id and pn.dikunci
    join sipintas.penilaian_item i on i.penilaian_id = pn.id and i.skor is not null
    join sipintas.rubrik r on r.id = i.rubrik_id and lower(btrim(r.pi)) ~ '^[a-z][0-9]{1,2}$'
    where t.status <> 'batal'
    group by cm.nim, t.id, t.jenis, lower(btrim(r.pi))
  ),
  ta_mk as (
    select distinct on (ta.ta_id) ta.ta_id, m.id as mk_id
    from (select distinct ta_id, jenis, nim from ta) ta
    join siporto.mata_kuliah m on m.sumber_sipintas = ta.jenis
    join siporto.kurikulum k on k.id = m.kurikulum_id
    left join siporto.mahasiswa sm on sm.nim = ta.nim
    where k.jenjang = coalesce(sm.jenjang, case ta.jenis when 'skripsi' then 'S1' when 'tesis' then 'S2' else 'S3' end)
    order by ta.ta_id, k.tahun
  ),
  src as (
    select nm.nim, p.id::text as ref, w.semester, m.id as mk_id, m.kode, m.nama, p.kelas, m.sks, m.kurikulum_id,
           'portofolio'::text as sumber, nm.pi, nm.nilai
    from siporto.nilai_mahasiswa nm
    join siporto.portofolio p on p.id = nm.portofolio_id
    join siporto.penawaran w on w.id = p.penawaran_id
    join siporto.mata_kuliah m on m.id = w.mk_id
    where nm.nim = any (p_nims)
      and not (m.sumber_sipintas is not null and exists (select 1 from ta where ta.nim = nm.nim and ta.jenis = m.sumber_sipintas))
    union all
    select ta.nim, 'sipintas:' || ta.ta_id, private.sp_semester_tanggal(
             (select max(u.tanggal) from sipintas.ujian u where u.tugas_akhir_id = ta.ta_id and u.tahap = 'akhir' and u.status <> 'dibatalkan')),
           m.id, m.kode, m.nama, '-', m.sks, m.kurikulum_id, 'sipintas', ta.pi, ta.nilai
    from ta join ta_mk on ta_mk.ta_id = ta.ta_id join siporto.mata_kuliah m on m.id = ta_mk.mk_id
  )
  select s.nim, s.ref, s.semester, s.mk_id, s.kode, s.nama, s.kelas, s.sks, s.kurikulum_id, s.sumber,
         x.q, round(avg(s.nilai), 2), 0
  from src s join pp x on x.k = s.kurikulum_id and x.p = s.pi
  group by s.nim, s.ref, s.semester, s.mk_id, s.kode, s.nama, s.kelas, s.sks, s.kurikulum_id, s.sumber, x.q
  union all   -- jumlah nilai yang tidak punya padanan di lensa (dilaporkan ke UI)
  select s.nim, s.ref, s.semester, s.mk_id, s.kode, s.nama, s.kelas, s.sks, s.kurikulum_id, s.sumber, null, null, count(*)::int
  from src s where not exists (select 1 from pp x where x.k = s.kurikulum_id and x.p = s.pi)
  group by s.nim, s.ref, s.semester, s.mk_id, s.kode, s.nama, s.kelas, s.sks, s.kurikulum_id, s.sumber
$$;

do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sp\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;

-- =====================================================================
-- RPC — umum
-- =====================================================================
create or replace function siporto.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.orang_saya(); v_lvl text; g siporto.pengaturan;
begin
  if v_id is null then return null; end if;
  v_lvl := private.sp_level();
  if v_lvl is null then return null; end if;
  select * into g from siporto.pengaturan where id;
  return (select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama, 'nama_gelar', coalesce(d.nama_gelar, o.nama),
      'level', v_lvl, 'admin', v_lvl in ('admin','superadmin'), 'superadmin', v_lvl = 'superadmin',
      'dosen', d.orang_id is not null and d.status in ('Aktif',''), 'kode_dosen', d.kode_dosen,
      'semester_aktif', g.semester_aktif, 'label_semester', private.sp_label_semester(g.semester_aktif),
      'standar', g.standar)
    from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = v_id);
end $$;

create or replace function siporto.referensi()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g siporto.pengaturan;
begin
  perform private.sp_cek_boleh();
  select * into g from siporto.pengaturan where id;
  return jsonb_build_object(
    'pengaturan', jsonb_build_object('semester_aktif', g.semester_aktif, 'standar', g.standar, 'updated_at', g.updated_at),
    'kurikulum', coalesce((select jsonb_agg(jsonb_build_object(
        'id', k.id, 'jenjang', k.jenjang, 'tahun', k.tahun, 'nama', k.nama, 'angkatan_mulai', k.angkatan_mulai, 'aktif', k.aktif, 'catatan', k.catatan,
        'cpl', coalesce((select jsonb_agg(jsonb_build_object('kode', c.kode, 'deskripsi', c.deskripsi, 'deskripsi_en', c.deskripsi_en) order by c.urutan, c.kode)
                         from siporto.cpl c where c.kurikulum_id = k.id), '[]'),
        'pi', coalesce((select jsonb_agg(jsonb_build_object('kode', x.kode, 'cpl', x.cpl, 'deskripsi', x.deskripsi, 'deskripsi_en', x.deskripsi_en) order by x.urutan, x.kode)
                        from siporto.pi x where x.kurikulum_id = k.id), '[]'),
        'jumlah_mk', (select count(*) from siporto.mata_kuliah m where m.kurikulum_id = k.id and m.aktif))
      order by k.jenjang, k.tahun) from siporto.kurikulum k), '[]'),
    'ekuivalen', coalesce((select jsonb_agg(jsonb_build_object('asal', e.kurikulum_asal, 'pi_asal', e.pi_asal, 'tujuan', e.kurikulum_tujuan, 'pi_tujuan', e.pi_tujuan)
                                   order by e.kurikulum_asal, e.pi_asal) from siporto.pi_ekuivalen e), '[]'),
    'semester', coalesce((select jsonb_agg(jsonb_build_object('kode', s, 'label', private.sp_label_semester(s)) order by s desc)
                          from (select distinct w.semester s from siporto.penawaran w union select g.semester_aktif) q), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama), 'nama_pendek', o.nama, 'email', o.email)
                                order by o.nama)
                       from core.dosen d join core.orang o on o.id = d.orang_id where o.aktif and d.status in ('Aktif','')), '[]'));
end $$;

-- ---------------------------------------------------------------- BERANDA: progres portofolio per semester
-- Dosen: hanya MK yang diampunya. Admin: semua MK (p_sebagai_dosen = true → tampilan dosen).
create or replace function siporto.beranda(p_semester text default null, p_sebagai_dosen boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := private.sp_cek_boleh();
  v_sem text := coalesce(nullif(p_semester, ''), private.sp_semester_aktif());
  v_semua boolean := private.sp_admin() and not coalesce(p_sebagai_dosen, false);
begin
  return jsonb_build_object(
    'semester', v_sem, 'label', private.sp_label_semester(v_sem), 'lingkup', case when v_semua then 'departemen' else 'saya' end,
    'rows', coalesce((
      select jsonb_agg(r order by r ->> 'jenjang', r ->> 'nama')
      from (
        select jsonb_build_object(
          'penawaran_id', w.id, 'mk_id', m.id, 'kode', m.kode, 'nama', m.nama, 'sks', m.sks, 'jenjang', k.jenjang,
          'kurikulum_id', m.kurikulum_id, 'semester_kurikulum', m.semester,
          'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama)) order by g.urutan)
                             from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                             where g.penawaran_id = w.id), '[]'),
          'saya', exists (select 1 from siporto.pengampu g where g.penawaran_id = w.id and g.orang_id = v_me),
          'kelas', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'kelas', p.kelas, 'sumber', p.sumber) order by p.kelas)
                             from siporto.portofolio p where p.penawaran_id = w.id), '[]'),
          'sudah', exists (select 1 from siporto.portofolio p where p.penawaran_id = w.id and p.kelas <> 'IUP')) as r
        from siporto.penawaran w
        join siporto.mata_kuliah m on m.id = w.mk_id
        join siporto.kurikulum k on k.id = m.kurikulum_id
        where w.semester = v_sem and m.sumber_sipintas is null
          and (v_semua or exists (select 1 from siporto.pengampu g where g.penawaran_id = w.id and g.orang_id = v_me))
      ) q), '[]'));
end $$;

-- ---------------------------------------------------------------- BUAT PORTOFOLIO
-- MK yang bisa diisi pengguna pada semester tsb (+ pemetaan CPMK–PI, PI MK, CPL MK, kelas yang sudah ada).
create or replace function siporto.mk_pilihan(p_semester text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_boleh(); v_sem text := coalesce(nullif(p_semester, ''), private.sp_semester_aktif());
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'penawaran_id', w.id, 'semester', w.semester, 'boleh', private.sp_boleh_isi(w.id),
      'mk_id', m.id, 'kode', m.kode, 'nama', m.nama, 'sks', m.sks, 'jenjang', k.jenjang, 'kurikulum_id', m.kurikulum_id,
      'jumlah_cpmk', m.jumlah_cpmk, 'cpl', to_jsonb(m.cpl),
      'cpmk', coalesce((select jsonb_agg(jsonb_build_object('nomor', c.nomor, 'deskripsi', c.deskripsi, 'pi', to_jsonb(c.pi)) order by c.nomor)
                        from siporto.mk_cpmk c where c.mk_id = m.id), '[]'),
      'pi', coalesce((select jsonb_agg(jsonb_build_object('pi', x.pi, 'tingkat', x.tingkat) order by x.pi) from siporto.mk_pi x where x.mk_id = m.id), '[]'),
      'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama)) order by g.urutan)
                         from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                         where g.penawaran_id = w.id), '[]'),
      'kelas_ada', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'kelas', p.kelas) order by p.kelas)
                             from siporto.portofolio p where p.penawaran_id = w.id), '[]'))
      order by k.jenjang, m.nama)
    from siporto.penawaran w
    join siporto.mata_kuliah m on m.id = w.mk_id
    join siporto.kurikulum k on k.id = m.kurikulum_id
    where w.semester = v_sem and m.sumber_sipintas is null and private.sp_boleh_isi(w.id) is not null), '[]');
end $$;

-- Katalog MK aktif (untuk memilih MK yang belum ada di daftar penawaran).
create or replace function siporto.katalog_mk(p_jenjang text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_boleh();
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'kode', m.kode, 'nama', m.nama, 'sks', m.sks, 'jenjang', k.jenjang,
                                        'kurikulum_id', m.kurikulum_id, 'semester', m.semester) order by k.jenjang, k.tahun desc, m.nama)
    from siporto.mata_kuliah m join siporto.kurikulum k on k.id = m.kurikulum_id
    where m.aktif and k.aktif and m.sumber_sipintas is null and (p_jenjang is null or k.jenjang = p_jenjang)), '[]');
end $$;

-- Dosen mengambil MK yang belum ada di daftar penawaran semester (atau belum ada pengampunya) → tercatat sebagai pengampu.
create or replace function siporto.ambil_mk(p_semester text, p_mk_id uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_boleh(); v_adm boolean := private.sp_admin(); v_w uuid; v_akt text := private.sp_semester_aktif();
begin
  if p_semester !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester tidak valid.'; end if;
  if not v_adm then
    if not private.sp_dosen() then raise exception 'Hanya dosen yang dapat mengambil mata kuliah.' using errcode = '42501'; end if;
    if p_semester not in (v_akt, private.sp_semester_sebelum(v_akt)) then
      raise exception 'Hanya semester aktif (%) atau satu semester sebelumnya.', private.sp_label_semester(v_akt);
    end if;
  end if;
  if not exists (select 1 from siporto.mata_kuliah m where m.id = p_mk_id and m.aktif and m.sumber_sipintas is null) then
    raise exception 'Mata kuliah tidak ditemukan atau tidak aktif.';
  end if;
  insert into siporto.penawaran (semester, mk_id, sumber) values (p_semester, p_mk_id, 'dosen')
  on conflict (semester, mk_id) do nothing;
  select id into v_w from siporto.penawaran where semester = p_semester and mk_id = p_mk_id;
  if exists (select 1 from siporto.pengampu g where g.penawaran_id = v_w and g.orang_id = v_me) then return v_w; end if;
  if exists (select 1 from siporto.pengampu g where g.penawaran_id = v_w) and not v_adm then
    raise exception 'Mata kuliah ini sudah memiliki dosen pengampu pada semester tersebut. Hubungi admin SIPORTO bila Anda juga mengampu.';
  end if;
  if not v_adm or private.sp_dosen() then
    insert into siporto.pengampu (penawaran_id, orang_id, urutan)
    values (v_w, v_me, coalesce((select max(urutan) from siporto.pengampu where penawaran_id = v_w), 0) + 1)
    on conflict do nothing;
  end if;
  return v_w;
end $$;

-- Cek apakah portofolio kelas sudah ada (pengganti tombol "Cek" lama).
create or replace function siporto.cek_porto(p_penawaran uuid, p_kelas text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare p record;
begin
  perform private.sp_cek_boleh();
  select x.*, o.nama as pembuat into p from siporto.portofolio x left join core.orang o on o.id = x.dibuat_oleh
  where x.penawaran_id = p_penawaran and x.kelas = upper(btrim(p_kelas));
  if not found then return jsonb_build_object('ada', false); end if;
  return jsonb_build_object('ada', true, 'id', p.id, 'sumber', p.sumber, 'pembuat', p.pembuat, 'updated_at', p.updated_at);
end $$;

-- Hitung tanpa menyimpan (pratinjau grafik CPMK/CPL/PI).
create or replace function siporto.hitung_porto(p_penawaran uuid, p jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_k text; v jsonb;
begin
  perform private.sp_cek_boleh();
  if private.sp_boleh_isi(p_penawaran) is null then
    raise exception 'Anda tidak dapat membuat portofolio untuk mata kuliah ini.' using errcode = '42501';
  end if;
  select m.kurikulum_id into v_k from siporto.penawaran w join siporto.mata_kuliah m on m.id = w.mk_id where w.id = p_penawaran;
  v := private.sp_validasi_porto(p, v_k);
  return private.sp_hitung(v -> 'asesmen', v -> 'mahasiswa');
end $$;

-- Simpan portofolio kelas: validasi → hitung di database → simpan asesmen, nilai mentah, capaian kelas & PI mahasiswa.
create or replace function siporto.simpan_porto(p_penawaran uuid, p_kelas text, p jsonb, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := private.sp_cek_boleh(); v_boleh text := private.sp_boleh_isi(p_penawaran);
  v_kelas text := upper(btrim(coalesce(p_kelas, ''))); v_k text; v_jen text; v jsonb; r jsonb; v_id uuid; v_lama record;
begin
  if v_boleh is null then raise exception 'Anda tidak dapat membuat portofolio untuk mata kuliah ini.' using errcode = '42501'; end if;
  if v_kelas !~ '^[A-Z0-9]{1,5}$' then raise exception 'Kelas tidak valid (contoh: A, B, C, IUP).'; end if;
  select m.kurikulum_id, k.jenjang into v_k, v_jen
  from siporto.penawaran w join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id where w.id = p_penawaran;
  v := private.sp_validasi_porto(p, v_k);
  r := private.sp_hitung(v -> 'asesmen', v -> 'mahasiswa');

  select * into v_lama from siporto.portofolio where penawaran_id = p_penawaran and kelas = v_kelas for update;
  if found then
    if not coalesce(p_ganti, false) then
      raise exception 'Portofolio kelas % untuk mata kuliah ini sudah ada. Pilih "Ganti" untuk memperbarui.', v_kelas;
    end if;
    if not (private.sp_admin() or private.sp_pengampu(p_penawaran) or v_lama.dibuat_oleh = v_me) then
      raise exception 'Hanya pembuat, dosen pengampu, atau admin yang dapat mengganti portofolio ini.' using errcode = '42501';
    end if;
    v_id := v_lama.id;
    delete from siporto.asesmen where portofolio_id = v_id;
    delete from siporto.nilai_item where portofolio_id = v_id;
    delete from siporto.capaian_kelas where portofolio_id = v_id;
    delete from siporto.nilai_mahasiswa where portofolio_id = v_id;
    update siporto.portofolio set jumlah_cpmk = (v ->> 'jumlah_cpmk')::int, cpl = array(select jsonb_array_elements_text(v -> 'cpl')),
      bobot_kategori = v -> 'bobot_kategori', jumlah_mahasiswa = jsonb_array_length(v -> 'mahasiswa'),
      evaluasi = v ->> 'evaluasi', rencana = v ->> 'rencana', sumber = 'sistem', diubah_oleh = v_me, versi = versi + 1
    where id = v_id;
  else
    insert into siporto.portofolio (penawaran_id, kelas, jumlah_cpmk, cpl, bobot_kategori, jumlah_mahasiswa, evaluasi, rencana, sumber, dibuat_oleh, diubah_oleh)
    values (p_penawaran, v_kelas, (v ->> 'jumlah_cpmk')::int, array(select jsonb_array_elements_text(v -> 'cpl')), v -> 'bobot_kategori',
            jsonb_array_length(v -> 'mahasiswa'), v ->> 'evaluasi', v ->> 'rencana', 'sistem', v_me, v_me)
    returning id into v_id;
  end if;

  if v_boleh = 'tanpa_pengampu' then
    insert into siporto.pengampu (penawaran_id, orang_id, urutan) values (p_penawaran, v_me, 1) on conflict do nothing;
  end if;

  insert into siporto.asesmen (portofolio_id, urutan, cpmk, tipe, deskripsi, bobot, maks, cpl, pi)
  select v_id, x.urutan, x.cpmk, x.tipe, x.deskripsi, x.bobot, x.maks, x.cpl, x.pi
  from jsonb_to_recordset(v -> 'asesmen') as x(urutan int, cpmk int, tipe text, deskripsi text, bobot numeric, maks numeric, cpl text, pi text);

  insert into siporto.mahasiswa (nim, nama, jenjang)
  select x.nim, x.nama, v_jen from jsonb_to_recordset(v -> 'mahasiswa') as x(nim text, nama text)
  on conflict (nim) do update set nama = excluded.nama, jenjang = coalesce(siporto.mahasiswa.jenjang, excluded.jenjang);

  insert into siporto.nilai_item (portofolio_id, nim, urutan, skor)
  select v_id, x.nim, e.key::int, (e.value #>> '{}')::numeric
  from jsonb_to_recordset(v -> 'mahasiswa') as x(nim text, skor jsonb) cross join jsonb_each(x.skor) e;

  insert into siporto.capaian_kelas (portofolio_id, jenis, kode, nilai, bobot)
  select v_id, 'cpmk', x.kode, x.nilai, x.bobot from jsonb_to_recordset(r -> 'cpmk') as x(kode text, nilai numeric, bobot numeric)
  union all select v_id, 'cpl', x.kode, x.nilai, null from jsonb_to_recordset(r -> 'cpl') as x(kode text, nilai numeric)
  union all select v_id, 'pi', x.kode, x.nilai, null from jsonb_to_recordset(r -> 'pi') as x(kode text, nilai numeric);

  insert into siporto.nilai_mahasiswa (portofolio_id, nim, pi, nilai)
  select v_id, x.nim, e.key, (e.value #>> '{}')::numeric
  from jsonb_to_recordset(r -> 'mahasiswa') as x(nim text, pi jsonb) cross join jsonb_each(x.pi) e;

  return jsonb_build_object('id', v_id, 'hasil', r);
end $$;

create or replace function siporto.hapus_porto(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('menghapus portofolio');
  delete from siporto.portofolio where id = p_id;
  if not found then raise exception 'Portofolio tidak ditemukan.'; end if;
end $$;

-- Ubah teks evaluasi & rencana pengembangan (tanpa menghitung ulang).
create or replace function siporto.simpan_narasi(p_id uuid, p_evaluasi text, p_rencana text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_boleh(); p record;
begin
  select * into p from siporto.portofolio where id = p_id;
  if not found then raise exception 'Portofolio tidak ditemukan.'; end if;
  if not (private.sp_admin() or private.sp_pengampu(p.penawaran_id) or p.dibuat_oleh = v_me) then
    raise exception 'Hanya pembuat, dosen pengampu, atau admin yang dapat mengubah portofolio ini.' using errcode = '42501';
  end if;
  update siporto.portofolio set evaluasi = private.sp_teks(p_evaluasi, 20000), rencana = private.sp_teks(p_rencana, 20000), diubah_oleh = v_me
  where id = p_id;
end $$;

-- ---------------------------------------------------------------- PORTOFOLIO KELAS: daftar & detail
create or replace function siporto.daftar_porto(p_semester text default null, p_jenjang text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_boleh();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'semester', w.semester, 'kelas', p.kelas, 'sumber', p.sumber, 'mk_id', m.id, 'kode', m.kode, 'nama', m.nama,
      'jenjang', k.jenjang, 'kurikulum_id', m.kurikulum_id, 'jumlah_mahasiswa', coalesce(p.jumlah_mahasiswa,
         (select count(distinct nm.nim) from siporto.nilai_mahasiswa nm where nm.portofolio_id = p.id)),
      'pembuat', (select o.nama from core.orang o where o.id = p.dibuat_oleh), 'updated_at', p.updated_at,
      'dosen', coalesce((select jsonb_agg(coalesce(d.kode_dosen, o.nama) order by g.urutan)
                         from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                         where g.penawaran_id = w.id), '[]'),
      'cpl', coalesce((select jsonb_object_agg(c.kode, c.nilai) from siporto.capaian_kelas c where c.portofolio_id = p.id and c.jenis = 'cpl'), '{}'),
      'saya', private.sp_pengampu(w.id) or p.dibuat_oleh = private.orang_saya())
      order by w.semester desc, m.nama, p.kelas)
    from siporto.portofolio p
    join siporto.penawaran w on w.id = p.penawaran_id
    join siporto.mata_kuliah m on m.id = w.mk_id
    join siporto.kurikulum k on k.id = m.kurikulum_id
    where (nullif(p_semester, '') is null or w.semester = p_semester)
      and (nullif(p_jenjang, '') is null or k.jenjang = p_jenjang)), '[]');
end $$;

create or replace function siporto.porto_detail(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_boleh(); p record; v_lihat_mhs boolean;
begin
  select x.*, w.semester, w.id as wid, m.id as mk_id, m.kode, m.nama, m.nama_en, m.sks, m.kurikulum_id, k.jenjang
  into p
  from siporto.portofolio x join siporto.penawaran w on w.id = x.penawaran_id
  join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
  where x.id = p_id;
  if not found then raise exception 'Portofolio tidak ditemukan.'; end if;
  v_lihat_mhs := private.sp_admin() or private.sp_pengampu(p.wid) or p.dibuat_oleh = v_me;
  return jsonb_build_object(
    'id', p.id, 'semester', p.semester, 'label_semester', private.sp_label_semester(p.semester), 'kelas', p.kelas,
    'penawaran_id', p.wid, 'mk', jsonb_build_object('id', p.mk_id, 'kode', p.kode, 'nama', p.nama, 'nama_en', p.nama_en, 'sks', p.sks,
                                                    'kurikulum_id', p.kurikulum_id, 'jenjang', p.jenjang),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama)) order by g.urutan)
                       from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                       where g.penawaran_id = p.wid), '[]'),
    'jumlah_cpmk', p.jumlah_cpmk, 'cpl', to_jsonb(p.cpl), 'bobot_kategori', p.bobot_kategori, 'jumlah_mahasiswa', p.jumlah_mahasiswa,
    'evaluasi', p.evaluasi, 'rencana', p.rencana, 'sumber', p.sumber, 'versi', p.versi,
    'pembuat', (select o.nama from core.orang o where o.id = p.dibuat_oleh), 'created_at', p.created_at, 'updated_at', p.updated_at,
    'asesmen', coalesce((select jsonb_agg(jsonb_build_object('urutan', a.urutan, 'cpmk', a.cpmk, 'tipe', a.tipe, 'deskripsi', a.deskripsi,
                                                              'bobot', a.bobot, 'maks', a.maks, 'cpl', a.cpl, 'pi', a.pi) order by a.urutan)
                         from siporto.asesmen a where a.portofolio_id = p.id), '[]'),
    'capaian', jsonb_build_object(
      'cpmk', coalesce((select jsonb_agg(jsonb_build_object('kode', c.kode, 'nilai', c.nilai, 'bobot', c.bobot) order by c.kode::int)
                        from siporto.capaian_kelas c where c.portofolio_id = p.id and c.jenis = 'cpmk'), '[]'),
      'cpl', coalesce((select jsonb_agg(jsonb_build_object('kode', c.kode, 'nilai', c.nilai) order by c.kode)
                       from siporto.capaian_kelas c where c.portofolio_id = p.id and c.jenis = 'cpl'), '[]'),
      'pi', coalesce((select jsonb_agg(jsonb_build_object('kode', c.kode, 'nilai', c.nilai) order by c.kode)
                      from siporto.capaian_kelas c where c.portofolio_id = p.id and c.jenis = 'pi'), '[]')),
    'jumlah_nilai_mhs', (select count(distinct nm.nim) from siporto.nilai_mahasiswa nm where nm.portofolio_id = p.id),
    'mahasiswa', case when v_lihat_mhs then coalesce((
        select jsonb_agg(jsonb_build_object('nim', q.nim, 'nama', sm.nama, 'pi', q.pi,
                                            'skor', (select jsonb_object_agg(ni.urutan::text, ni.skor) from siporto.nilai_item ni
                                                     where ni.portofolio_id = p.id and ni.nim = q.nim)) order by q.nim)
        from (select nm.nim, jsonb_object_agg(nm.pi, nm.nilai) pi from siporto.nilai_mahasiswa nm where nm.portofolio_id = p.id group by nm.nim) q
        join siporto.mahasiswa sm on sm.nim = q.nim), '[]') end,
    'boleh_ubah', private.sp_admin() or private.sp_pengampu(p.wid) or p.dibuat_oleh = v_me,
    'boleh_hapus', private.sp_admin());
end $$;

-- ---------------------------------------------------------------- REKAP PRODI & TIME SERIES
create or replace function siporto.rekap_prodi(p_jenjang text, p_tahun int, p_lensa text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lensa text;
begin
  perform private.sp_cek_boleh();
  v_lensa := coalesce(nullif(p_lensa, ''), (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang and k.tahun <= p_tahun order by k.tahun desc limit 1),
                      (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang order by k.tahun limit 1));
  if not exists (select 1 from siporto.kurikulum k where k.id = v_lensa and k.jenjang = p_jenjang) then raise exception 'Kurikulum lensa tidak valid.'; end if;
  return (
    with kls as (
      select p.id, w.semester, m.kode, m.nama, p.kelas, m.kurikulum_id, p.sumber
      from siporto.portofolio p join siporto.penawaran w on w.id = p.penawaran_id
      join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
      where k.jenjang = p_jenjang and left(w.semester, 4)::int = p_tahun and m.sumber_sipintas is null),
    cap as (select c.* from private.sp_capaian_lensa(v_lensa) c join kls on kls.id = c.portofolio_id)
    select jsonb_build_object(
      'jenjang', p_jenjang, 'tahun', p_tahun, 'lensa', v_lensa,
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', kls.id, 'semester', kls.semester, 'kode', kls.kode, 'nama', kls.nama, 'kelas', kls.kelas,
                                 'kurikulum_id', kls.kurikulum_id, 'sumber', kls.sumber,
                                 'cpl', coalesce((select jsonb_object_agg(c.kode, round(c.nilai, 2)) from cap c where c.portofolio_id = kls.id and c.jenis = 'cpl'), '{}'),
                                 'pi', coalesce((select jsonb_object_agg(c.kode, round(c.nilai, 2)) from cap c where c.portofolio_id = kls.id and c.jenis = 'pi'), '{}'))
                                 order by kls.semester, kls.nama, kls.kelas) from kls), '[]'),
      'rata', jsonb_build_object(
        'cpl', coalesce((select jsonb_object_agg(kode, n) from (select c.kode, round(avg(round(c.nilai, 2)), 2) n from cap c where c.jenis = 'cpl' group by c.kode) q), '{}'),
        'pi', coalesce((select jsonb_object_agg(kode, n) from (select c.kode, round(avg(round(c.nilai, 2)), 2) n from cap c where c.jenis = 'pi' group by c.kode) q), '{}')),
      'n_konversi', (select count(*) from kls where kls.kurikulum_id <> v_lensa)));
end $$;

create or replace function siporto.tren_prodi(p_jenjang text, p_awal int, p_akhir int, p_lensa text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lensa text;
begin
  perform private.sp_cek_boleh();
  if p_awal > p_akhir then raise exception 'Tahun awal melebihi tahun akhir.'; end if;
  v_lensa := coalesce(nullif(p_lensa, ''), (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang and k.tahun <= p_akhir order by k.tahun desc limit 1),
                      (select k.id from siporto.kurikulum k where k.jenjang = p_jenjang order by k.tahun limit 1));
  if not exists (select 1 from siporto.kurikulum k where k.id = v_lensa and k.jenjang = p_jenjang) then raise exception 'Kurikulum lensa tidak valid.'; end if;
  return (
    with kls as (
      select p.id, left(w.semester, 4)::int th
      from siporto.portofolio p join siporto.penawaran w on w.id = p.penawaran_id
      join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
      where k.jenjang = p_jenjang and left(w.semester, 4)::int between p_awal and p_akhir and m.sumber_sipintas is null),
    agg as (   -- sama dengan rekap_prodi: rerata nilai kelas (2 desimal) per CPL per tahun akademik
      select kls.th, c.jenis, c.kode, round(avg(round(c.nilai, 2)), 2) v
      from private.sp_capaian_lensa(v_lensa) c join kls on kls.id = c.portofolio_id
      group by kls.th, c.jenis, c.kode)
    select jsonb_build_object('lensa', v_lensa, 'tahun', coalesce((
      select jsonb_agg(jsonb_build_object('tahun', t.th, 'kelas', t.n,
               'cpl', coalesce((select jsonb_object_agg(a.kode, a.v) from agg a where a.th = t.th and a.jenis = 'cpl'), '{}'),
               'pi', coalesce((select jsonb_object_agg(a.kode, a.v) from agg a where a.th = t.th and a.jenis = 'pi'), '{}')) order by t.th)
      from (select th, count(*) n from kls group by th) t), '[]')));
end $$;

-- Time series satu MK (+ MK padanannya di kurikulum lain) per semester.
create or replace function siporto.tren_mk(p_mk_id uuid, p_awal int, p_akhir int, p_lensa text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lensa text; v_ids uuid[];
begin
  perform private.sp_cek_boleh();
  if p_awal > p_akhir then raise exception 'Tahun awal melebihi tahun akhir.'; end if;
  select coalesce(nullif(p_lensa, ''), m.kurikulum_id) into v_lensa from siporto.mata_kuliah m where m.id = p_mk_id;
  if v_lensa is null then raise exception 'Mata kuliah tidak ditemukan.'; end if;
  with recursive g(id) as (
    select p_mk_id
    union
    select case when e.mk_id = g.id then e.mk_lama_id else e.mk_id end
    from siporto.mk_ekuivalen e join g on e.mk_id = g.id or e.mk_lama_id = g.id)
  select array_agg(id) into v_ids from g;
  return (
    with kls as (
      select p.id, w.semester s
      from siporto.portofolio p join siporto.penawaran w on w.id = p.penawaran_id
      where w.mk_id = any (v_ids) and left(w.semester, 4)::int between p_awal and p_akhir),
    agg as (
      select kls.s, c.jenis, c.kode, round(avg(round(c.nilai, 2)), 2) v
      from private.sp_capaian_lensa(v_lensa) c join kls on kls.id = c.portofolio_id
      group by kls.s, c.jenis, c.kode)
    select jsonb_build_object('lensa', v_lensa,
      'mk', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'kode', m.kode, 'nama', m.nama, 'kurikulum_id', m.kurikulum_id) order by m.kurikulum_id)
                      from siporto.mata_kuliah m where m.id = any (v_ids)), '[]'),
      'semester', coalesce((
        select jsonb_agg(jsonb_build_object('semester', t.s, 'label', private.sp_label_semester(t.s), 'kelas', t.n,
                 'cpl', coalesce((select jsonb_object_agg(a.kode, a.v) from agg a where a.s = t.s and a.jenis = 'cpl'), '{}'),
                 'pi', coalesce((select jsonb_object_agg(a.kode, a.v) from agg a where a.s = t.s and a.jenis = 'pi'), '{}')) order by t.s)
        from (select s, count(*) n from kls group by s) t), '[]')));
end $$;

-- ---------------------------------------------------------------- PORTOFOLIO MAHASISWA
create or replace function siporto.daftar_mahasiswa(p_jenjang text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_boleh();
  return coalesce((
    select jsonb_agg(jsonb_build_object('nim', s.nim, 'nama', s.nama, 'angkatan', s.angkatan,
                                        'mk', (select count(distinct nm.portofolio_id) from siporto.nilai_mahasiswa nm where nm.nim = s.nim),
                                        'status', (select cm.status from core.mahasiswa cm where cm.nim = s.nim))
           order by s.angkatan desc, s.nama)
    from siporto.mahasiswa s where s.jenjang = p_jenjang
      and exists (select 1 from siporto.nilai_mahasiswa nm where nm.nim = s.nim)), '[]');
end $$;

create or replace function siporto.portofolio_mahasiswa(p_nim text, p_lensa text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s record; v_lensa text;
begin
  perform private.sp_cek_boleh();
  select * into s from siporto.mahasiswa where nim = p_nim;
  if not found then
    select cm.nim, o.nama, cm.jenjang, cm.angkatan into s from core.mahasiswa cm join core.orang o on o.id = cm.orang_id where cm.nim = p_nim;
    if not found then raise exception 'Mahasiswa % tidak ditemukan.', p_nim; end if;
  end if;
  v_lensa := coalesce(nullif(p_lensa, ''), private.sp_kurikulum_mhs(s.nim, coalesce(s.jenjang, 'S1')));
  return (
    with b as (select * from private.sp_baris_mhs(array[s.nim], v_lensa))
    select jsonb_build_object(
      'mahasiswa', jsonb_build_object('nim', s.nim, 'nama', s.nama, 'jenjang', s.jenjang, 'angkatan', s.angkatan),
      'lensa', v_lensa, 'lensa_default', private.sp_kurikulum_mhs(s.nim, coalesce(s.jenjang, 'S1')),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('ref', q.ref, 'semester', q.semester, 'mk_id', q.mk_id, 'kode', q.kode, 'nama', q.nama,
                                   'kelas', q.kelas, 'sks', q.sks, 'kurikulum_id', q.kurikulum_id, 'sumber', q.sumber, 'pi', q.pi)
                                   order by q.semester nulls last, q.nama)
                        from (select b.ref, b.semester, b.mk_id, b.kode, b.nama, b.kelas, b.sks, b.kurikulum_id, b.sumber,
                                     coalesce(jsonb_object_agg(b.pi, b.nilai) filter (where b.pi is not null), '{}') pi
                              from b group by b.ref, b.semester, b.mk_id, b.kode, b.nama, b.kelas, b.sks, b.kurikulum_id, b.sumber) q), '[]'),
      'tanpa_padanan', coalesce((select sum(b.tanpa_padanan) from b), 0),
      -- BoK MK; MK kurikulum baru tanpa BoK mewarisi BoK MK lama padanannya (rerata bila padanannya lebih dari satu)
      'bok', coalesce((select jsonb_agg(jsonb_build_object('mk_id', z.mk_id, 'bidang', z.bidang, 'sub', z.sub, 'bobot', z.bobot, 'warisan', z.warisan))
                       from (select x.mk_id, x.bidang, x.sub, x.bobot, false as warisan from siporto.bok x where x.mk_id in (select b.mk_id from b)
                             union all
                             select e.mk_id, x.bidang, x.sub,
                                    round(sum(x.bobot) / (select count(*) from siporto.mk_ekuivalen e2 where e2.mk_id = e.mk_id), 2), true
                             from siporto.mk_ekuivalen e join siporto.bok x on x.mk_id = e.mk_lama_id
                             where e.mk_id in (select b.mk_id from b) and not exists (select 1 from siporto.bok y where y.mk_id = e.mk_id)
                             group by e.mk_id, x.bidang, x.sub) z), '[]')));
end $$;

-- Ekspor CPL banyak mahasiswa sekaligus (rumus sama: rerata gabungan semua nilai PI per CPL).
create or replace function siporto.ekspor_cpl(p_nims text[], p_lensa text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_boleh();
  if coalesce(array_length(p_nims, 1), 0) > 3000 then raise exception 'Maksimal 3000 mahasiswa per ekspor.'; end if;
  if not exists (select 1 from siporto.kurikulum where id = p_lensa) then raise exception 'Kurikulum tidak valid.'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('nim', q.nim, 'nama', sm.nama, 'cpl', q.cpl) order by q.nim)
    from (select b.nim, jsonb_object_agg(x.cpl, x.v) cpl
          from (select b.nim, pi.cpl, round(avg(b.nilai), 2) v
                from private.sp_baris_mhs(p_nims, p_lensa) b join siporto.pi pi on pi.kurikulum_id = p_lensa and pi.kode = b.pi
                group by b.nim, pi.cpl) x
          join (select distinct unnest(p_nims) nim) b on b.nim = x.nim
          group by b.nim) q
    join siporto.mahasiswa sm on sm.nim = q.nim), '[]');
end $$;

-- =====================================================================
-- RPC — KELOLA (admin SIPORTO)
-- =====================================================================
create or replace function siporto.simpan_pengaturan(p jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.sp_cek_admin('mengubah pengaturan');
begin
  if (p ->> 'semester_aktif') !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester aktif tidak valid (format 2026-1).'; end if;
  update siporto.pengaturan set semester_aktif = p ->> 'semester_aktif',
    standar = coalesce(nullif(p ->> 'standar', '')::numeric, standar), diubah_oleh = v_me, updated_at = now()
  where id;
end $$;

-- Daftar MK satu kurikulum (lengkap untuk admin).
create or replace function siporto.mk_admin(p_kurikulum text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('mengelola mata kuliah');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'kurikulum_id', m.kurikulum_id, 'kode', m.kode, 'nama', m.nama, 'nama_en', m.nama_en, 'sks', m.sks, 'semester', m.semester,
      'sifat', m.sifat, 'klasifikasi', m.klasifikasi, 'jumlah_cpmk', m.jumlah_cpmk, 'cpl', to_jsonb(m.cpl), 'aktif', m.aktif,
      'sumber_sipintas', m.sumber_sipintas, 'catatan', m.catatan, 'sumber', m.sumber, 'updated_at', m.updated_at,
      'cpmk', coalesce((select jsonb_agg(jsonb_build_object('nomor', c.nomor, 'deskripsi', c.deskripsi, 'pi', to_jsonb(c.pi)) order by c.nomor)
                        from siporto.mk_cpmk c where c.mk_id = m.id), '[]'),
      'pi', coalesce((select jsonb_agg(jsonb_build_object('pi', x.pi, 'tingkat', x.tingkat) order by x.pi) from siporto.mk_pi x where x.mk_id = m.id), '[]'),
      'bok', coalesce((select jsonb_agg(jsonb_build_object('bidang', b.bidang, 'sub', b.sub, 'bobot', b.bobot) order by b.bidang, b.sub)
                       from siporto.bok b where b.mk_id = m.id), '[]'),
      'lama', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'kode', l.kode, 'nama', l.nama, 'kurikulum_id', l.kurikulum_id) order by l.kode)
                        from siporto.mk_ekuivalen e join siporto.mata_kuliah l on l.id = e.mk_lama_id where e.mk_id = m.id), '[]'),
      'baru', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'kode', l.kode, 'nama', l.nama, 'kurikulum_id', l.kurikulum_id) order by l.kode)
                        from siporto.mk_ekuivalen e join siporto.mata_kuliah l on l.id = e.mk_id where e.mk_lama_id = m.id), '[]'),
      'dipakai', (select count(*) from siporto.penawaran w where w.mk_id = m.id),
      'portofolio', (select count(*) from siporto.portofolio p join siporto.penawaran w on w.id = p.penawaran_id where w.mk_id = m.id))
      order by m.semester nulls last, m.nama)
    from siporto.mata_kuliah m where m.kurikulum_id = p_kurikulum), '[]');
end $$;

-- Simpan satu MK beserta pemetaan (dipakai form & impor batch). p = {kurikulum_id, kode, nama, nama_en, sks, semester,
-- sifat, klasifikasi, jumlah_cpmk, cpl[], cpmk[{nomor, pi[]}], pi[{pi, tingkat}], bok[{bidang, sub, bobot}], kode_lama[], aktif,
-- sumber_sipintas, catatan}. p_id null → cari berdasarkan (kurikulum, kode) → tambah/perbarui.
create or replace function private.sp_simpan_mk(p_id uuid, p jsonb, p_sumber text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_k text := btrim(p ->> 'kurikulum_id'); v_jen text; v_kode text := upper(regexp_replace(coalesce(p ->> 'kode', ''), '\s', '', 'g'));
  v_nama text := private.sp_teks(p ->> 'nama', 200); v_id uuid; v_cpl text[]; v_jml int; v_lama uuid; v_x text; v_tot numeric;
begin
  select jenjang into v_jen from siporto.kurikulum where id = v_k;
  if v_jen is null then raise exception 'Kurikulum "%" tidak ada.', coalesce(v_k, '-'); end if;
  if v_kode !~ '^[A-Z0-9][A-Z0-9_.-]{2,23}$' then raise exception 'Kode MK "%" tidak valid (huruf besar/angka, 3–24 karakter).', coalesce(p ->> 'kode', ''); end if;
  if v_nama is null then raise exception 'Nama MK wajib diisi (%).', v_kode; end if;
  v_jml := nullif(p ->> 'jumlah_cpmk', '')::int;
  if v_jml is not null and (v_jml < 1 or v_jml > 30) then raise exception '%: jumlah CPMK harus 1–30.', v_kode; end if;
  if nullif(p ->> 'sks', '') is not null and ((p ->> 'sks')::int < 0 or (p ->> 'sks')::int > 24) then raise exception '%: SKS harus 0–24.', v_kode; end if;
  if nullif(p ->> 'semester', '') is not null and ((p ->> 'semester')::int < 1 or (p ->> 'semester')::int > 14) then raise exception '%: semester harus 1–14.', v_kode; end if;
  if nullif(upper(p ->> 'sifat'), '') is not null and upper(p ->> 'sifat') not in ('W','P','PW','U') then raise exception '%: sifat harus W, P, PW, atau U.', v_kode; end if;

  -- CPL MK
  v_cpl := array(select distinct lower(btrim(x)) from jsonb_array_elements_text(coalesce(p -> 'cpl', '[]')) x where btrim(x) <> '' order by 1);
  foreach v_x in array v_cpl loop
    if not exists (select 1 from siporto.cpl c where c.kurikulum_id = v_k and c.kode = v_x) then
      raise exception '%: CPL "%" tidak ada di kurikulum %.', v_kode, v_x, v_k;
    end if;
  end loop;
  -- PI pada pemetaan CPMK & PI MK harus ada di kurikulum
  for v_x in select distinct lower(btrim(y)) from jsonb_array_elements(coalesce(p -> 'cpmk', '[]')) c, jsonb_array_elements_text(coalesce(c -> 'pi', '[]')) y
             union select lower(btrim(x ->> 'pi')) from jsonb_array_elements(coalesce(p -> 'pi', '[]')) x loop
    if not exists (select 1 from siporto.pi x where x.kurikulum_id = v_k and x.kode = v_x) then
      raise exception '%: PI "%" tidak ada di kurikulum %.', v_kode, v_x, v_k;
    end if;
  end loop;
  -- CPL kosong → turunkan dari PI
  if coalesce(array_length(v_cpl, 1), 0) = 0 then
    v_cpl := array(select distinct x.cpl from siporto.pi x where x.kurikulum_id = v_k and x.kode in (
               select lower(btrim(y)) from jsonb_array_elements(coalesce(p -> 'cpmk', '[]')) c, jsonb_array_elements_text(coalesce(c -> 'pi', '[]')) y
               union select lower(btrim(z ->> 'pi')) from jsonb_array_elements(coalesce(p -> 'pi', '[]')) z) order by 1);
  end if;
  if jsonb_array_length(coalesce(p -> 'bok', '[]')) > 0 then
    if exists (select 1 from jsonb_array_elements(p -> 'bok') b
               where btrim(coalesce(b ->> 'bidang', '')) = '' or btrim(coalesce(b ->> 'sub', '')) = ''
                  or coalesce(b ->> 'bobot', '') !~ '^[0-9]+(\.[0-9]+)?$' or (b ->> 'bobot')::numeric > 100) then
      raise exception '%: format BoK harus "Bidang > Sub: bobot" (bobot 0–100), dipisah titik koma.', v_kode;
    end if;
    select sum((b ->> 'bobot')::numeric) into v_tot from jsonb_array_elements(p -> 'bok') b;
    if v_tot > 100.01 then raise exception '%: total bobot BoK % > 100.', v_kode, v_tot; end if;
  end if;

  v_id := p_id;
  if v_id is null then select id into v_id from siporto.mata_kuliah where kurikulum_id = v_k and kode = v_kode; end if;
  if exists (select 1 from siporto.mata_kuliah m where m.kurikulum_id = v_k and lower(m.nama) = lower(v_nama) and m.id is distinct from v_id) then
    raise exception '%: nama "%" sudah dipakai MK lain di kurikulum %.', v_kode, v_nama, v_k;
  end if;
  if exists (select 1 from siporto.mata_kuliah m where m.kurikulum_id = v_k and m.kode = v_kode and m.id is distinct from v_id) then
    raise exception 'Kode % sudah dipakai MK lain di kurikulum %.', v_kode, v_k;
  end if;

  if v_id is null then
    insert into siporto.mata_kuliah (kurikulum_id, kode, nama, nama_en, sks, semester, sifat, klasifikasi, jumlah_cpmk, cpl, aktif, sumber_sipintas, catatan, sumber)
    values (v_k, v_kode, v_nama, private.sp_teks(p ->> 'nama_en', 200), nullif(p ->> 'sks', '')::int, nullif(p ->> 'semester', '')::int,
            nullif(upper(p ->> 'sifat'), ''), private.sp_teks(p ->> 'klasifikasi', 100), v_jml, v_cpl,
            coalesce((p ->> 'aktif')::boolean, true), nullif(p ->> 'sumber_sipintas', ''), private.sp_teks(p ->> 'catatan', 1000), p_sumber)
    returning id into v_id;
  else
    update siporto.mata_kuliah set kode = v_kode, nama = v_nama, nama_en = private.sp_teks(p ->> 'nama_en', 200),
      sks = nullif(p ->> 'sks', '')::int, semester = nullif(p ->> 'semester', '')::int, sifat = nullif(upper(p ->> 'sifat'), ''),
      klasifikasi = private.sp_teks(p ->> 'klasifikasi', 100), jumlah_cpmk = v_jml, cpl = v_cpl,
      aktif = coalesce((p ->> 'aktif')::boolean, aktif), sumber_sipintas = case when p ? 'sumber_sipintas' then nullif(p ->> 'sumber_sipintas', '') else sumber_sipintas end,
      catatan = private.sp_teks(p ->> 'catatan', 1000)
    where id = v_id and kurikulum_id = v_k;
    if not found then raise exception 'MK tidak ditemukan di kurikulum %.', v_k; end if;
  end if;

  if p ? 'cpmk' then
    -- nomor ganda di input digabung; deskripsi CPMK lama dipertahankan bila input tidak membawa deskripsi
    delete from siporto.mk_cpmk where mk_id = v_id
      and nomor not in (select (c ->> 'nomor')::int from jsonb_array_elements(p -> 'cpmk') c where (c ->> 'nomor') ~ '^[0-9]{1,2}$');
    insert into siporto.mk_cpmk (mk_id, nomor, deskripsi, pi)
    select v_id, n.nomor,
           (select max(private.sp_teks(c2 ->> 'deskripsi', 2000)) from jsonb_array_elements(p -> 'cpmk') c2 where c2 ->> 'nomor' = n.nomor::text),
           array(select distinct lower(btrim(y)) from jsonb_array_elements(p -> 'cpmk') c2, jsonb_array_elements_text(coalesce(c2 -> 'pi', '[]')) y
                 where c2 ->> 'nomor' = n.nomor::text and btrim(y) <> '' order by 1)
    from (select distinct (c ->> 'nomor')::int nomor from jsonb_array_elements(p -> 'cpmk') c where (c ->> 'nomor') ~ '^[0-9]{1,2}$') n
    where n.nomor between 1 and 30
    on conflict (mk_id, nomor) do update set pi = excluded.pi, deskripsi = coalesce(excluded.deskripsi, siporto.mk_cpmk.deskripsi);
  end if;
  if p ? 'pi' then
    delete from siporto.mk_pi where mk_id = v_id;
    insert into siporto.mk_pi (mk_id, pi, tingkat)
    select v_id, lower(btrim(x ->> 'pi')), nullif(x ->> 'tingkat', '')::int from jsonb_array_elements(p -> 'pi') x
    on conflict (mk_id, pi) do update set tingkat = greatest(siporto.mk_pi.tingkat, excluded.tingkat);
  end if;
  if p ? 'bok' then
    delete from siporto.bok where mk_id = v_id;
    insert into siporto.bok (mk_id, bidang, sub, bobot)
    select v_id, private.sp_teks(b ->> 'bidang', 80), private.sp_teks(b ->> 'sub', 80), (b ->> 'bobot')::numeric from jsonb_array_elements(p -> 'bok') b
    on conflict do nothing;
  end if;
  if p ? 'kode_lama' then
    delete from siporto.mk_ekuivalen where mk_id = v_id;
    for v_x in select distinct upper(btrim(x)) from jsonb_array_elements_text(p -> 'kode_lama') x where btrim(x) <> '' loop
      v_lama := null;
      select m.id into v_lama from siporto.mata_kuliah m join siporto.kurikulum k on k.id = m.kurikulum_id
      where m.kode = v_x and k.jenjang = v_jen and m.kurikulum_id <> v_k order by k.tahun desc limit 1;
      if v_lama is null then raise exception '%: MK lama "%" tidak ditemukan di kurikulum lain jenjang %.', v_kode, v_x, v_jen; end if;
      insert into siporto.mk_ekuivalen (mk_id, mk_lama_id) values (v_id, v_lama) on conflict do nothing;
    end loop;
  end if;
  return v_id;
end $$;
revoke all on function private.sp_simpan_mk(uuid, jsonb, text) from public, anon, authenticated;

create or replace function siporto.simpan_mk(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('mengelola mata kuliah');
  return private.sp_simpan_mk(p_id, p, 'sistem');
end $$;

-- Impor batch MK (dari CSV yang sudah diurai di browser). p_simpan = false → hanya validasi (pratinjau).
-- Setiap baris divalidasi sendiri-sendiri (savepoint); baris galat dilaporkan, baris valid disimpan bila p_simpan.
create or replace function siporto.impor_mk(p_kurikulum text, p_rows jsonb, p_simpan boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; i int := 0; v_ok jsonb := '[]'; v_gal jsonb := '[]'; v_ada boolean; v_kode text; v_id uuid;
begin
  perform private.sp_cek_admin('mengimpor mata kuliah');
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Tidak ada baris untuk diimpor.'; end if;
  if jsonb_array_length(p_rows) > 500 then raise exception 'Maksimal 500 baris per impor.'; end if;
  -- kode/nama ganda di dalam file
  for r in select x from jsonb_array_elements(p_rows) x loop
    i := i + 1;
    v_kode := upper(regexp_replace(coalesce(r ->> 'kode', ''), '\s', '', 'g'));
    if (select count(*) from jsonb_array_elements(p_rows) y where upper(regexp_replace(coalesce(y ->> 'kode', ''), '\s', '', 'g')) = v_kode) > 1 then
      v_gal := v_gal || jsonb_build_object('baris', i, 'kode', v_kode, 'pesan', 'Kode ' || v_kode || ' muncul lebih dari sekali di file.');
      continue;
    end if;
    if (select count(*) from jsonb_array_elements(p_rows) y where lower(btrim(y ->> 'nama')) = lower(btrim(r ->> 'nama'))) > 1 then
      v_gal := v_gal || jsonb_build_object('baris', i, 'kode', v_kode, 'pesan', 'Nama "' || (r ->> 'nama') || '" muncul lebih dari sekali di file.');
      continue;
    end if;
    v_ada := exists (select 1 from siporto.mata_kuliah m where m.kurikulum_id = p_kurikulum and m.kode = v_kode);
    begin
      v_id := private.sp_simpan_mk(null, r || jsonb_build_object('kurikulum_id', p_kurikulum), 'impor_csv');
      v_ok := v_ok || jsonb_build_object('baris', i, 'kode', v_kode, 'nama', r ->> 'nama', 'aksi', case when v_ada then 'perbarui' else 'tambah' end);
      if not p_simpan then raise exception using errcode = 'P0099', message = 'batal'; end if;
    exception
      when sqlstate 'P0099' then null;
      when others then
        v_gal := v_gal || jsonb_build_object('baris', i, 'kode', v_kode, 'pesan', sqlerrm);
        v_ok := (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(v_ok) x where (x ->> 'baris')::int <> i);
    end;
  end loop;
  return jsonb_build_object('ok', v_ok, 'galat', v_gal, 'disimpan', p_simpan);
end $$;

create or replace function siporto.hapus_mk(p_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('menghapus mata kuliah');
  if exists (select 1 from siporto.penawaran where mk_id = p_id) then
    update siporto.mata_kuliah set aktif = false where id = p_id;
    return 'nonaktif';
  end if;
  delete from siporto.mata_kuliah where id = p_id;
  if not found then raise exception 'MK tidak ditemukan.'; end if;
  return 'dihapus';
end $$;

-- ---------------------------------------------------------------- penawaran & pengampu
create or replace function siporto.daftar_penawaran(p_semester text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('mengelola penawaran');
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', w.id, 'semester', w.semester, 'mk_id', m.id, 'kode', m.kode, 'nama', m.nama, 'jenjang', k.jenjang,
      'kurikulum_id', m.kurikulum_id, 'sks', m.sks, 'catatan', w.catatan, 'sumber', w.sumber,
      'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, o.nama), 'email', o.email) order by g.urutan)
                         from siporto.pengampu g join core.orang o on o.id = g.orang_id left join core.dosen d on d.orang_id = o.id
                         where g.penawaran_id = w.id), '[]'),
      'portofolio', (select count(*) from siporto.portofolio p where p.penawaran_id = w.id))
      order by k.jenjang, m.nama)
    from siporto.penawaran w join siporto.mata_kuliah m on m.id = w.mk_id join siporto.kurikulum k on k.id = m.kurikulum_id
    where w.semester = p_semester and m.sumber_sipintas is null), '[]');
end $$;

-- p = {semester, mk_id, dosen: [orang_id…] (urut), catatan}
create or replace function siporto.simpan_penawaran(p_id uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid := p_id; v_sem text := p ->> 'semester'; v_mk uuid := nullif(p ->> 'mk_id', '')::uuid; v_o uuid; n int := 0;
begin
  perform private.sp_cek_admin('mengelola penawaran');
  if v_id is null then
    if v_sem !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester tidak valid.'; end if;
    if not exists (select 1 from siporto.mata_kuliah where id = v_mk) then raise exception 'Pilih mata kuliah.'; end if;
    insert into siporto.penawaran (semester, mk_id, catatan) values (v_sem, v_mk, private.sp_teks(p ->> 'catatan', 500))
    on conflict (semester, mk_id) do update set catatan = coalesce(excluded.catatan, siporto.penawaran.catatan)
    returning id into v_id;
  else
    update siporto.penawaran set catatan = private.sp_teks(p ->> 'catatan', 500) where id = v_id;
    if not found then raise exception 'Penawaran tidak ditemukan.'; end if;
  end if;
  if p ? 'dosen' then
    if jsonb_array_length(p -> 'dosen') > 8 then raise exception 'Maksimal 8 dosen pengampu.'; end if;
    delete from siporto.pengampu where penawaran_id = v_id;
    for v_o in select (x #>> '{}')::uuid from jsonb_array_elements(p -> 'dosen') x loop
      if not exists (select 1 from core.dosen d where d.orang_id = v_o) then raise exception 'Dosen tidak dikenal.'; end if;
      n := n + 1;
      insert into siporto.pengampu (penawaran_id, orang_id, urutan) values (v_id, v_o, n) on conflict do nothing;
    end loop;
  end if;
  return v_id;
end $$;

create or replace function siporto.hapus_penawaran(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('menghapus penawaran');
  if exists (select 1 from siporto.portofolio where penawaran_id = p_id) then
    raise exception 'Penawaran ini sudah memiliki portofolio — hapus portofolionya dahulu.';
  end if;
  delete from siporto.penawaran where id = p_id;
end $$;

-- Impor batch penawaran: p_rows = [{kode_mk, kurikulum_id?, dosen: ["CLV","TAD"| email…], catatan?}] untuk satu semester.
-- MK dicari berdasarkan kode (kurikulum terbaru yang memuat kode itu, kecuali kurikulum_id diisi).
create or replace function siporto.impor_penawaran(p_semester text, p_rows jsonb, p_simpan boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; i int := 0; v_ok jsonb := '[]'; v_gal jsonb := '[]'; v_mk record; v_dsn uuid[]; v_x text; v_o uuid; v_id uuid;
begin
  perform private.sp_cek_admin('mengimpor penawaran');
  if p_semester !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Semester tidak valid.'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Tidak ada baris untuk diimpor.'; end if;
  if jsonb_array_length(p_rows) > 500 then raise exception 'Maksimal 500 baris per impor.'; end if;
  for r in select x from jsonb_array_elements(p_rows) x loop
    i := i + 1;
    select m.id, m.kode, m.nama, m.kurikulum_id into v_mk
    from siporto.mata_kuliah m join siporto.kurikulum k on k.id = m.kurikulum_id
    where m.kode = upper(btrim(r ->> 'kode_mk')) and (nullif(r ->> 'kurikulum_id', '') is null or m.kurikulum_id = r ->> 'kurikulum_id')
    order by m.aktif desc, k.tahun desc limit 1;
    if v_mk.id is null then
      v_gal := v_gal || jsonb_build_object('baris', i, 'kode', r ->> 'kode_mk', 'pesan', 'Kode MK tidak ada di katalog.'); continue;
    end if;
    v_dsn := '{}';
    for v_x in select btrim(x) from jsonb_array_elements_text(coalesce(r -> 'dosen', '[]')) x where btrim(x) <> '' loop
      select d.orang_id into v_o from core.dosen d join core.orang o on o.id = d.orang_id
      where d.kode_dosen = upper(v_x) or o.email = lower(v_x) limit 1;
      if v_o is null then
        v_gal := v_gal || jsonb_build_object('baris', i, 'kode', v_mk.kode, 'pesan', 'Dosen "' || v_x || '" tidak dikenal (pakai kode dosen 3 huruf atau email UGM).');
        v_dsn := null; exit;
      end if;
      if not v_o = any (v_dsn) then v_dsn := v_dsn || v_o; end if;
    end loop;
    if v_dsn is null then continue; end if;
    v_ok := v_ok || jsonb_build_object('baris', i, 'kode', v_mk.kode, 'nama', v_mk.nama, 'kurikulum_id', v_mk.kurikulum_id, 'dosen', cardinality(v_dsn),
                                       'aksi', case when exists (select 1 from siporto.penawaran w where w.semester = p_semester and w.mk_id = v_mk.id) then 'perbarui' else 'tambah' end);
    if p_simpan then
      insert into siporto.penawaran (semester, mk_id, catatan, sumber) values (p_semester, v_mk.id, private.sp_teks(r ->> 'catatan', 500), 'impor_csv')
      on conflict (semester, mk_id) do update set catatan = coalesce(excluded.catatan, siporto.penawaran.catatan)
      returning id into v_id;
      if cardinality(v_dsn) > 0 then
        delete from siporto.pengampu where penawaran_id = v_id;
        insert into siporto.pengampu (penawaran_id, orang_id, urutan) select v_id, d, n from unnest(v_dsn) with ordinality u(d, n);
      end if;
    end if;
  end loop;
  return jsonb_build_object('ok', v_ok, 'galat', v_gal, 'disimpan', p_simpan);
end $$;

-- ---------------------------------------------------------------- kurikulum & ekuivalensi
-- p = {id?, jenjang, tahun, nama, angkatan_mulai, aktif, catatan, cpl:[{kode, deskripsi}], pi:[{kode, deskripsi}]}
-- CPL/PI baru ditambahkan, deskripsi diperbarui; CPL/PI yang sudah dipakai tidak dihapus.
create or replace function siporto.simpan_kurikulum(p jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare v_jen text := upper(p ->> 'jenjang'); v_th int := nullif(p ->> 'tahun', '')::int; v_id text; x jsonb; n int := 0;
begin
  perform private.sp_cek_admin('mengelola kurikulum');
  if v_jen not in ('S1','S2','S3') then raise exception 'Jenjang harus S1, S2, atau S3.'; end if;
  if v_th is null or v_th < 1990 or v_th > 2100 then raise exception 'Tahun kurikulum tidak valid.'; end if;
  v_id := v_jen || '-' || v_th;
  insert into siporto.kurikulum (id, jenjang, tahun, nama, angkatan_mulai, aktif, catatan)
  values (v_id, v_jen, v_th, coalesce(private.sp_teks(p ->> 'nama', 200), 'Kurikulum ' || v_th || ' ' || v_jen),
          nullif(p ->> 'angkatan_mulai', '')::int, coalesce((p ->> 'aktif')::boolean, true), private.sp_teks(p ->> 'catatan', 1000))
  on conflict (id) do update set nama = excluded.nama, angkatan_mulai = excluded.angkatan_mulai, aktif = excluded.aktif, catatan = excluded.catatan;
  for x in select y from jsonb_array_elements(coalesce(p -> 'cpl', '[]')) y loop
    n := n + 1;
    if lower(btrim(x ->> 'kode')) !~ '^[a-z]$' then raise exception 'Kode CPL "%" tidak valid (satu huruf).', x ->> 'kode'; end if;
    insert into siporto.cpl (kurikulum_id, kode, deskripsi, deskripsi_en, urutan)
    values (v_id, lower(btrim(x ->> 'kode')), private.sp_teks(x ->> 'deskripsi', 2000), private.sp_teks(x ->> 'deskripsi_en', 2000), n)
    on conflict (kurikulum_id, kode) do update set deskripsi = coalesce(excluded.deskripsi, siporto.cpl.deskripsi),
      deskripsi_en = coalesce(excluded.deskripsi_en, siporto.cpl.deskripsi_en), urutan = excluded.urutan;
  end loop;
  n := 0;
  for x in select y from jsonb_array_elements(coalesce(p -> 'pi', '[]')) y loop
    n := n + 1;
    if lower(btrim(x ->> 'kode')) !~ '^[a-z][0-9]{1,2}$' then raise exception 'Kode PI "%" tidak valid (mis. a1).', x ->> 'kode'; end if;
    if not exists (select 1 from siporto.cpl c where c.kurikulum_id = v_id and c.kode = left(lower(btrim(x ->> 'kode')), 1)) then
      raise exception 'PI % tidak punya CPL "%".', x ->> 'kode', left(lower(btrim(x ->> 'kode')), 1);
    end if;
    insert into siporto.pi (kurikulum_id, kode, cpl, deskripsi, deskripsi_en, urutan)
    values (v_id, lower(btrim(x ->> 'kode')), left(lower(btrim(x ->> 'kode')), 1), private.sp_teks(x ->> 'deskripsi', 2000), private.sp_teks(x ->> 'deskripsi_en', 2000),
            (select urutan from siporto.cpl where kurikulum_id = v_id and kode = left(lower(btrim(x ->> 'kode')), 1)) * 10 + n % 10)
    on conflict (kurikulum_id, kode) do update set deskripsi = coalesce(excluded.deskripsi, siporto.pi.deskripsi),
      deskripsi_en = coalesce(excluded.deskripsi_en, siporto.pi.deskripsi_en);
  end loop;
  return v_id;
end $$;

-- Ganti seluruh padanan PI dari kurikulum p_asal ke p_tujuan. p_pasangan = [{asal: 'k1', tujuan: 'j1'}, …]
create or replace function siporto.simpan_ekuivalen(p_asal text, p_tujuan text, p_pasangan jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform private.sp_cek_admin('mengubah ekuivalensi');
  if (select jenjang from siporto.kurikulum where id = p_asal) is distinct from (select jenjang from siporto.kurikulum where id = p_tujuan) then
    raise exception 'Ekuivalensi hanya antar-kurikulum pada jenjang yang sama.';
  end if;
  delete from siporto.pi_ekuivalen where kurikulum_asal = p_asal and kurikulum_tujuan = p_tujuan;
  insert into siporto.pi_ekuivalen (kurikulum_asal, pi_asal, kurikulum_tujuan, pi_tujuan)
  select p_asal, lower(btrim(x ->> 'asal')), p_tujuan, lower(btrim(x ->> 'tujuan'))
  from jsonb_array_elements(coalesce(p_pasangan, '[]')) x
  where btrim(coalesce(x ->> 'asal', '')) <> '' and btrim(coalesce(x ->> 'tujuan', '')) <> ''
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- grant RPC
do $$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'siporto' loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'private' and p.proname like 'sp\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
