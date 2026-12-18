-- =====================================================================
-- MyDTGD v2.0 — 08 · SIPINTAS Tesis (keputusan Calvin 19 Nov 2026)
--   1. Tahap baru "publikasi" (Penilaian Naskah Publikasi). Untuk tesis, ujian
--      publikasi dibuat otomatis bersama seminar akhir; jadwal & panel mengikuti.
--   2. Slot pembimbing per jenis (data, bukan kode):
--        skripsi → Ketua Sidang = Pembimbing utama (aturan lama, tetap)
--        tesis   → Penguji 2  = Pembimbing utama (bobot 0,5) di SEMUA tahap
--   3. Data publikasi (jenis, status, venue, link) + tabel skor tempat publikasi
--      → saran otomatis butir 10, penguji tetap boleh mengubah.
--   4. Skala huruf per jenis; tesis: A ≥85, A- ≥81, A/B ≥77 … D ≥35, E.
--   5. v_rekap generik: NA = Σ(bobot_tahap × nilai) / Σ bobot, hanya bila SEMUA
--      tahap berbobot lengkap. Tesis: (2·Proposal + 5·Seminar + 1·Publikasi)/8.
--   6. Seed rubrik tesis: proposal 10, seminar 9 (A/B/C/D = 3/3/2/2), publikasi 10.
-- Jalankan SETELAH 01–07. Aman dijalankan ulang.
-- Catatan: setelah file ini, file 04 (seed referensi) jangan dijalankan ulang
-- (kunci skala_huruf kini (jenis, huruf)).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Tahap publikasi
-- ---------------------------------------------------------------------
alter table sipintas.ujian  drop constraint if exists ujian_tahap_check;
alter table sipintas.ujian  add  constraint ujian_tahap_check  check (tahap in ('proposal','akhir','publikasi'));
alter table sipintas.rubrik drop constraint if exists rubrik_tahap_check;
alter table sipintas.rubrik add  constraint rubrik_tahap_check check (tahap in ('proposal','akhir','publikasi'));

-- Butir yang nilainya disarankan sistem (mis. butir 10 publikasi)
alter table sipintas.rubrik add column if not exists saran text check (saran in ('tempat_publikasi'));

-- ---------------------------------------------------------------------
-- 2. Aturan per jenis: slot pembimbing, label peran, jenjang
-- ---------------------------------------------------------------------
create table if not exists sipintas.aturan_jenis (
  jenis             text primary key check (jenis in ('skripsi','tesis','disertasi')),
  peran_pembimbing  text check (peran_pembimbing in ('ketua','penguji1','penguji2')),  -- null = bebas
  label_ketua       text not null,
  label_penguji1    text not null,
  label_penguji2    text not null,
  jenjang           text not null check (jenjang in ('S1','S2','S3'))
);
insert into sipintas.aturan_jenis values
  ('skripsi',   'ketua',    'Ketua Sidang (Pembimbing)', 'Penguji 1', 'Penguji 2',                 'S1'),
  ('tesis',     'penguji2', 'Ketua Tim Penguji',         'Anggota',   'Pembimbing Utama (Anggota)', 'S2'),
  ('disertasi', null,       'Ketua',                     'Penguji 1', 'Penguji 2',                 'S3')
on conflict (jenis) do update set peran_pembimbing = excluded.peran_pembimbing,
  label_ketua = excluded.label_ketua, label_penguji1 = excluded.label_penguji1,
  label_penguji2 = excluded.label_penguji2, jenjang = excluded.jenjang;

-- Tahap per jenis (urutan & nama untuk UI/dokumen)
create table if not exists sipintas.tahap_jenis (
  jenis   text not null references sipintas.aturan_jenis(jenis),
  tahap   text not null check (tahap in ('proposal','akhir','publikasi')),
  label   text not null,
  urutan  smallint not null,
  primary key (jenis, tahap)
);
insert into sipintas.tahap_jenis values
  ('skripsi','proposal','Seminar Proposal',1), ('skripsi','akhir','Seminar Akhir',2),
  ('tesis','proposal','Seminar Proposal Tesis',1), ('tesis','akhir','Seminar Tesis',2),
  ('tesis','publikasi','Naskah Publikasi',3)
on conflict (jenis, tahap) do update set label = excluded.label, urutan = excluded.urutan;

create or replace function private.slot_pembimbing(p_jenis text)
returns text language sql stable security definer set search_path = '' as $$
  select a.peran_pembimbing from sipintas.aturan_jenis a where a.jenis = p_jenis
$$;

-- a) Tolak penguji yang melanggar slot pembimbing (menggantikan cek_ketua_skripsi)
create or replace function private.cek_slot_pembimbing()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_jenis text; v_pb uuid; v_slot text; v_label text;
        v_nama constant jsonb := '{"ketua":"Ketua Sidang","penguji1":"Penguji 1","penguji2":"Penguji 2"}';
begin
  select t.jenis, pb.orang_id into v_jenis, v_pb
  from sipintas.ujian u
  join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
  left join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.urutan = 1
  where u.id = new.ujian_id;
  v_slot := private.slot_pembimbing(v_jenis);
  if v_slot is null then return new; end if;
  v_label := v_nama ->> v_slot;
  if new.peran = v_slot and (v_pb is null or new.orang_id <> v_pb) then
    raise exception 'Untuk %, % harus diisi Pembimbing utama mahasiswa. Atur pembimbing terlebih dahulu.', v_jenis, v_label
      using errcode = '23514';
  end if;
  if new.peran <> v_slot and new.orang_id = v_pb then
    raise exception 'Untuk %, Pembimbing utama hanya boleh menjadi %.', v_jenis, v_label
      using errcode = '23514';
  end if;
  return new;
end $$;

-- b) Ujian baru → slot pembimbing otomatis diisi pembimbing utama
create or replace function private.isi_slot_pembimbing()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into sipintas.penguji (ujian_id, peran, orang_id)
  select new.id, a.peran_pembimbing, pb.orang_id
  from sipintas.tugas_akhir t
  join sipintas.aturan_jenis a on a.jenis = t.jenis and a.peran_pembimbing is not null
  join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.urutan = 1
  where t.id = new.tugas_akhir_id
  on conflict (ujian_id, peran) do nothing;
  return new;
end $$;

-- c) Pembimbing utama diganti → slot pada ujian yang masih terbuka ikut diganti
create or replace function private.sinkron_slot_pembimbing()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_slot text;
begin
  if new.urutan <> 1 then return new; end if;
  v_slot := private.slot_pembimbing(private.jenis_ta(new.tugas_akhir_id));
  if v_slot is null then return new; end if;
  if exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id = u.id
             where u.tugas_akhir_id = new.tugas_akhir_id and u.status = 'dijadwalkan' and not u.dikunci
               and g.peran <> v_slot and g.orang_id = new.orang_id) then
    raise exception 'Pembimbing baru sudah tercatat sebagai penguji lain pada ujian yang masih terbuka. Ganti penguji tersebut dulu.'
      using errcode = '23505';
  end if;
  insert into sipintas.penguji (ujian_id, peran, orang_id)
  select u.id, v_slot, new.orang_id
  from sipintas.ujian u
  where u.tugas_akhir_id = new.tugas_akhir_id and u.status = 'dijadwalkan' and not u.dikunci
  on conflict (ujian_id, peran) do update set orang_id = excluded.orang_id;
  return new;
end $$;

drop trigger if exists trg_cek_ketua      on sipintas.penguji;
drop trigger if exists trg_isi_ketua      on sipintas.ujian;
drop trigger if exists trg_sinkron_ketua  on sipintas.pembimbing;
drop trigger if exists trg_cek_pembimbing     on sipintas.penguji;
drop trigger if exists trg_isi_pembimbing     on sipintas.ujian;
drop trigger if exists trg_sinkron_pembimbing on sipintas.pembimbing;
create trigger trg_cek_pembimbing before insert or update on sipintas.penguji
  for each row execute function private.cek_slot_pembimbing();
create trigger trg_isi_pembimbing after insert on sipintas.ujian
  for each row execute function private.isi_slot_pembimbing();
create trigger trg_sinkron_pembimbing after insert or update on sipintas.pembimbing
  for each row execute function private.sinkron_slot_pembimbing();
drop function if exists private.cek_ketua_skripsi();
drop function if exists private.isi_ketua_otomatis();
drop function if exists private.sinkron_ketua();

-- ---------------------------------------------------------------------
-- 3. Ujian publikasi tesis mengikuti seminar akhir
-- ---------------------------------------------------------------------
create or replace function private.ujian_publikasi_aktif(p_ta uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select u.id from sipintas.ujian u
  where u.tugas_akhir_id = p_ta and u.tahap = 'publikasi' and u.status = 'dijadwalkan' and not u.dikunci
  order by u.percobaan desc limit 1
$$;

-- Seminar akhir tesis dibuat → ujian publikasi dibuat (bila belum ada yang aktif/selesai).
-- Ujian publikasi dibuat manual → panel disalin dari seminar akhir terbaru.
create or replace function private.tesis_buat_publikasi()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_pub uuid; v_ak uuid;
begin
  if private.jenis_ta(new.tugas_akhir_id) <> 'tesis' then return new; end if;
  if new.tahap = 'akhir' then
    if exists (select 1 from sipintas.ujian u where u.tugas_akhir_id = new.tugas_akhir_id
               and u.tahap = 'publikasi' and u.status <> 'dibatalkan') then
      return new;
    end if;
    insert into sipintas.ujian (tugas_akhir_id, tahap, percobaan, tanggal, jam_mulai, jam_selesai, ruang)
    select new.tugas_akhir_id, 'publikasi', coalesce(max(u.percobaan), 0) + 1,
           new.tanggal, new.jam_mulai, new.jam_selesai, new.ruang
    from sipintas.ujian u where u.tugas_akhir_id = new.tugas_akhir_id and u.tahap = 'publikasi';
  elsif new.tahap = 'publikasi' then
    select u.id into v_ak from sipintas.ujian u
     where u.tugas_akhir_id = new.tugas_akhir_id and u.tahap = 'akhir' and u.status <> 'dibatalkan'
     order by u.percobaan desc limit 1;
    if v_ak is not null then
      insert into sipintas.penguji (ujian_id, peran, orang_id)
      select new.id, g.peran, g.orang_id from sipintas.penguji g where g.ujian_id = v_ak
      on conflict (ujian_id, peran) do nothing;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_buat_publikasi on sipintas.ujian;
create trigger trg_buat_publikasi after insert on sipintas.ujian     -- "b…" berjalan sebelum "trg_isi_…"
  for each row execute function private.tesis_buat_publikasi();

-- Jadwal seminar akhir berubah → ujian publikasi yang masih terbuka ikut
create or replace function private.tesis_sinkron_jadwal()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.tahap <> 'akhir' or private.jenis_ta(new.tugas_akhir_id) <> 'tesis' then return new; end if;
  update sipintas.ujian p
     set tanggal = new.tanggal, jam_mulai = new.jam_mulai, jam_selesai = new.jam_selesai, ruang = new.ruang
   where p.id = private.ujian_publikasi_aktif(new.tugas_akhir_id);
  return new;
end $$;
drop trigger if exists trg_sinkron_jadwal_publikasi on sipintas.ujian;
create trigger trg_sinkron_jadwal_publikasi after update of tanggal, jam_mulai, jam_selesai, ruang on sipintas.ujian
  for each row execute function private.tesis_sinkron_jadwal();

-- Panel seminar akhir berubah → panel ujian publikasi yang masih terbuka ikut
create or replace function private.tesis_sinkron_panel()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_ujian uuid := coalesce(new.ujian_id, old.ujian_id); v_ta uuid; v_tahap text; v_pub uuid;
begin
  select u.tugas_akhir_id, u.tahap into v_ta, v_tahap from sipintas.ujian u where u.id = v_ujian;
  if v_tahap is distinct from 'akhir' or private.jenis_ta(v_ta) <> 'tesis' then return null; end if;
  v_pub := private.ujian_publikasi_aktif(v_ta);
  if v_pub is null then return null; end if;
  if tg_op = 'DELETE' then
    delete from sipintas.penguji where ujian_id = v_pub and peran = old.peran and orang_id = old.orang_id;
    return null;
  end if;
  if tg_op = 'UPDATE' and old.peran <> new.peran then
    delete from sipintas.penguji where ujian_id = v_pub and peran = old.peran and orang_id = old.orang_id;
  end if;
  delete from sipintas.penguji where ujian_id = v_pub and orang_id = new.orang_id and peran <> new.peran;
  insert into sipintas.penguji (ujian_id, peran, orang_id) values (v_pub, new.peran, new.orang_id)
  on conflict (ujian_id, peran) do update set orang_id = excluded.orang_id;
  return null;
end $$;
drop trigger if exists trg_sinkron_panel_publikasi on sipintas.penguji;
create trigger trg_sinkron_panel_publikasi after insert or update or delete on sipintas.penguji
  for each row execute function private.tesis_sinkron_panel();

-- ---------------------------------------------------------------------
-- 4. Data publikasi
-- ---------------------------------------------------------------------
create table if not exists sipintas.jenis_publikasi (
  kode    text primary key,
  label   text not null,
  urutan  smallint not null
);
insert into sipintas.jenis_publikasi values
  ('konferensi_nasional',      'Konferensi/seminar nasional',                 1),
  ('konferensi_internasional', 'Konferensi/seminar internasional',            2),
  ('jurnal_nasional',          'Jurnal nasional',                             3),
  ('jurnal_sinta_3_4',         'Jurnal nasional terakreditasi Sinta 3 dan 4', 4),
  ('jurnal_sinta_1_2',         'Jurnal nasional terakreditasi Sinta 1 dan 2', 5),
  ('jurnal_internasional',     'Jurnal internasional bereputasi',             6)
on conflict (kode) do update set label = excluded.label, urutan = excluded.urutan;

-- Skor butir "Nilai tempat publikasi" (dari form). Kombinasi yang tidak ada
-- (Submitted, Dipresentasikan) → tanpa saran; penguji mengisi sendiri.
create table if not exists sipintas.skor_tempat_publikasi (
  jenis_publikasi  text not null references sipintas.jenis_publikasi(kode),
  status_publikasi text not null check (status_publikasi in ('submitted','diterima','dipublikasikan','dipresentasikan')),
  skor             numeric(5,2) not null check (skor between 0 and 100),
  primary key (jenis_publikasi, status_publikasi)
);
insert into sipintas.skor_tempat_publikasi values
  ('konferensi_nasional','diterima',80),      ('konferensi_nasional','dipublikasikan',85),
  ('konferensi_internasional','diterima',85), ('konferensi_internasional','dipublikasikan',90),
  ('jurnal_nasional','diterima',80),          ('jurnal_nasional','dipublikasikan',85),
  ('jurnal_sinta_3_4','diterima',85),         ('jurnal_sinta_3_4','dipublikasikan',90),
  ('jurnal_sinta_1_2','diterima',90),         ('jurnal_sinta_1_2','dipublikasikan',95),
  ('jurnal_internasional','diterima',95),     ('jurnal_internasional','dipublikasikan',100)
on conflict (jenis_publikasi, status_publikasi) do update set skor = excluded.skor;

create table if not exists sipintas.publikasi (
  tugas_akhir_id   uuid primary key references sipintas.tugas_akhir(id) on delete cascade,
  jenis_publikasi  text references sipintas.jenis_publikasi(kode),
  status_publikasi text check (status_publikasi in ('submitted','diterima','dipublikasikan','dipresentasikan')),
  nama_venue       text,                                     -- nama jurnal / konferensi
  link_naskah      text check (link_naskah ~ '^https://'),   -- naskah publikasi (Drive)
  link_bukti       text check (link_bukti  ~ '^https://'),   -- DOI / LoA (opsional)
  diubah_oleh      uuid references core.orang(id),
  updated_at       timestamptz not null default now()
);
drop trigger if exists trg_upd on sipintas.publikasi;
create trigger trg_upd before update on sipintas.publikasi for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on sipintas.publikasi;
create trigger trg_audit after insert or update or delete on sipintas.publikasi
  for each row execute function private.catat_audit('tugas_akhir_id');

-- Admin, atau penguji ujian publikasi yang masih terbuka, menyimpan data publikasi
create or replace function sipintas.simpan_publikasi(
  p_tugas_akhir_id uuid, p_jenis text, p_status text, p_nama_venue text,
  p_link_naskah text default null, p_link_bukti text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_saya uuid := private.orang_saya();
begin
  if v_saya is null then raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501'; end if;
  if not (private.admin_sipintas(private.jenis_ta(p_tugas_akhir_id))
          or exists (select 1 from sipintas.penguji g
                     where g.ujian_id = private.ujian_publikasi_aktif(p_tugas_akhir_id) and g.orang_id = v_saya)) then
    raise exception 'Hanya admin atau penguji naskah publikasi (sebelum dikunci) yang dapat mengubah data publikasi.'
      using errcode = '42501';
  end if;
  insert into sipintas.publikasi (tugas_akhir_id, jenis_publikasi, status_publikasi, nama_venue, link_naskah, link_bukti, diubah_oleh)
  values (p_tugas_akhir_id, nullif(p_jenis, ''), nullif(p_status, ''), nullif(btrim(p_nama_venue), ''),
          nullif(btrim(p_link_naskah), ''), nullif(btrim(p_link_bukti), ''), v_saya)
  on conflict (tugas_akhir_id) do update
    set jenis_publikasi = excluded.jenis_publikasi, status_publikasi = excluded.status_publikasi,
        nama_venue = excluded.nama_venue,
        link_naskah = coalesce(excluded.link_naskah, sipintas.publikasi.link_naskah),
        link_bukti  = coalesce(excluded.link_bukti,  sipintas.publikasi.link_bukti),
        diubah_oleh = excluded.diubah_oleh;
end $$;

create or replace view sipintas.v_publikasi with (security_invoker = true) as
select p.tugas_akhir_id, p.jenis_publikasi, j.label as jenis_label, p.status_publikasi, p.nama_venue,
       p.link_naskah, p.link_bukti, s.skor as saran_skor_tempat, p.updated_at
from sipintas.publikasi p
left join sipintas.jenis_publikasi j on j.kode = p.jenis_publikasi
left join sipintas.skor_tempat_publikasi s
       on s.jenis_publikasi = p.jenis_publikasi and s.status_publikasi = p.status_publikasi;

-- ---------------------------------------------------------------------
-- 5. Skala huruf per jenis
-- ---------------------------------------------------------------------
alter table sipintas.skala_huruf add column if not exists jenis text not null default 'skripsi';
do $$
begin
  if not exists (select 1 from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
                 where c.conrelid = 'sipintas.skala_huruf'::regclass and c.contype = 'p' and a.attname = 'jenis') then
    alter table sipintas.skala_huruf drop constraint skala_huruf_pkey;
    alter table sipintas.skala_huruf drop constraint if exists skala_huruf_batas_bawah_key;
    alter table sipintas.skala_huruf add primary key (jenis, huruf);
    alter table sipintas.skala_huruf add constraint skala_huruf_jenis_batas_key unique (jenis, batas_bawah);
  end if;
end $$;
alter table sipintas.skala_huruf alter column jenis drop default;
alter table sipintas.skala_huruf drop constraint if exists skala_huruf_jenis_check;
alter table sipintas.skala_huruf add constraint skala_huruf_jenis_check check (jenis in ('skripsi','tesis','disertasi'));

insert into sipintas.skala_huruf (jenis, huruf, batas_bawah) values
  ('tesis','A',85), ('tesis','A-',81), ('tesis','A/B',77), ('tesis','B+',73), ('tesis','B',69),
  ('tesis','B-',65), ('tesis','B/C',61), ('tesis','C+',57), ('tesis','C',53), ('tesis','C-',49),
  ('tesis','C/D',45), ('tesis','D+',41), ('tesis','D',35), ('tesis','E',0)
on conflict (jenis, huruf) do update set batas_bawah = excluded.batas_bawah;

create or replace function sipintas.huruf(p_nilai numeric, p_jenis text)
returns text language sql stable set search_path = '' as $$
  select s.huruf from sipintas.skala_huruf s
  where p_nilai is not null and s.jenis = p_jenis and s.batas_bawah <= round(p_nilai, 2)
  order by s.batas_bawah desc limit 1
$$;
-- versi lama (1 argumen) tetap ada = skala skripsi
create or replace function sipintas.huruf(p_nilai numeric)
returns text language sql stable set search_path = '' as $$
  select sipintas.huruf(p_nilai, 'skripsi')
$$;

-- ---------------------------------------------------------------------
-- 6. Rubrik & bobot tesis
-- ---------------------------------------------------------------------
insert into sipintas.rubrik (jenis, tahap, no, kelompok, uraian, cpmk, pi) values
  ('tesis','proposal', 1,'U','Judul mendeskripsikan rencana penelitian dengan baik',4,'d3'),
  ('tesis','proposal', 2,'U','Masalah penelitian dirumuskan dengan jelas dan baik',1,'g5'),
  ('tesis','proposal', 3,'U','Tujuan penelitian dinyatakan dengan jelas, rinci dan dapat dicapai',1,'g5'),
  ('tesis','proposal', 4,'U','Tinjauan pustaka menyajikan penelitian terkait dengan jelas dan lengkap serta membahasnya dengan kritis',4,'d3'),
  ('tesis','proposal', 5,'U','Landasan teori menyajikan semua teori yang relevan, dengan sumber pustaka yang memiliki kredibilitas tinggi',1,'g5'),
  ('tesis','proposal', 6,'U','Usulan penelitian secara ilmiah valid, didukung teori yang berlaku, dan secara teknis dapat dilaksanakan',1,'g5'),
  ('tesis','proposal', 7,'U','Peralatan dan bahan penelitian telah disiapkan dengan baik',1,'g5'),
  ('tesis','proposal', 8,'U','Tahapan penelitian disajikan dengan lengkap, rinci dan jelas',5,'e1'),
  ('tesis','proposal', 9,'U','Jadwal penelitian disusun secara realistis',6,'f1'),
  ('tesis','proposal',10,'U','Usulan penelitian ditulis dengan bahasa yang baik, jelas dan mudah dipahami',4,'d3'),

  ('tesis','akhir', 1,'A','Perumusan masalah',2,'c3'),
  ('tesis','akhir', 2,'A','Hasil dan pembahasan',2,'c3'),
  ('tesis','akhir', 3,'A','Koherensi',2,'c3'),
  ('tesis','akhir', 4,'B','Penguasaan materi tesis',1,'g5'),
  ('tesis','akhir', 5,'B','Penguasaan materi komprehensif',1,'g5'),
  ('tesis','akhir', 6,'C','Sistematika',4,'d3'),
  ('tesis','akhir', 7,'C','Redaksional',4,'d3'),
  ('tesis','akhir', 8,'D','Materi presentasi',5,'e1'),
  ('tesis','akhir', 9,'D','Teknik penyampaian',5,'e1'),

  ('tesis','publikasi', 1,'U','Judul dan abstrak mendeskripsikan isi makalah dengan baik',1,'g5'),
  ('tesis','publikasi', 2,'U','Masalah memiliki tingkat kebaruan yang tinggi',1,'g5'),
  ('tesis','publikasi', 3,'U','Penelitian terkait telah dibahas dan diacu dengan baik',3,'g5'),
  ('tesis','publikasi', 4,'U','Parameter dan asumsi yang digunakan dinyatakan dengan jelas dan lengkap',3,'g5'),
  ('tesis','publikasi', 5,'U','Gambar dan tabel disajikan dengan jelas, relevan terhadap pembahasan dan jumlahnya memadai',4,'d3'),
  ('tesis','publikasi', 6,'U','Kesimpulan didukung dengan pembahasan yang baik dan konsisten',4,'d3'),
  ('tesis','publikasi', 7,'U','Referensi/pustaka telah disajikan dengan lengkap',4,'d3'),
  ('tesis','publikasi', 8,'U','Naskah publikasi berkontribusi dalam peningkatan ilmu pengetahuan geomatika atau mempromosikan diskusi penting bidang geomatika',6,'f1'),
  ('tesis','publikasi', 9,'U','Naskah publikasi ditulis dengan bahasa yang baik dan mudah dipahami',4,'d3'),
  ('tesis','publikasi',10,'U','Nilai tempat publikasi',4,'d3')
on conflict (jenis, tahap, no) do update
  set kelompok = excluded.kelompok, uraian = excluded.uraian, cpmk = excluded.cpmk, pi = excluded.pi;
update sipintas.rubrik set saran = 'tempat_publikasi' where jenis = 'tesis' and tahap = 'publikasi' and no = 10;

insert into sipintas.bobot_kelompok (jenis, tahap, kelompok, nama, bobot) values
  ('tesis','proposal','U','Unsur penilaian proposal',1),
  ('tesis','akhir','A','Metodologi',3),
  ('tesis','akhir','B','Materi',3),
  ('tesis','akhir','C','Penulisan laporan',2),
  ('tesis','akhir','D','Presentasi',2),
  ('tesis','publikasi','U','Unsur penilaian naskah publikasi',1)
on conflict (jenis, tahap, kelompok) do update set nama = excluded.nama, bobot = excluded.bobot;

-- Nilai tahap = 0,25·Ketua + 0,25·Anggota + 0,50·Pembimbing (Penguji 2)
insert into sipintas.bobot_peran (jenis, tahap, peran, bobot) values
  ('tesis','proposal','ketua',1),  ('tesis','proposal','penguji1',1),  ('tesis','proposal','penguji2',2),
  ('tesis','akhir','ketua',1),     ('tesis','akhir','penguji1',1),     ('tesis','akhir','penguji2',2),
  ('tesis','publikasi','ketua',1), ('tesis','publikasi','penguji1',1), ('tesis','publikasi','penguji2',2)
on conflict (jenis, tahap, peran) do update set bobot = excluded.bobot;

-- NA Tesis = (2·Proposal + 5·Seminar + 1·Publikasi) / 8
insert into sipintas.bobot_tahap (jenis, tahap, bobot) values
  ('tesis','proposal',2), ('tesis','akhir',5), ('tesis','publikasi',1)
on conflict (jenis, tahap) do update set bobot = excluded.bobot;

-- ---------------------------------------------------------------------
-- 7. View rekap & kartu (generik untuk semua tahap)
-- ---------------------------------------------------------------------
create or replace view sipintas.v_rekap with (security_invoker = true) as
with akhir_per_tahap as (
  select distinct on (v.tugas_akhir_id, v.tahap) v.*
  from sipintas.v_nilai_ujian v
  order by v.tugas_akhir_id, v.tahap, v.percobaan desc
),
na as (
  select t.id,
         case when count(*) filter (where a.nilai_ujian is null) = 0
              then round(sum(bt.bobot * a.nilai_ujian) / sum(bt.bobot), 2) end as nilai_ta
  from sipintas.tugas_akhir t
  join sipintas.bobot_tahap bt on bt.jenis = t.jenis
  left join akhir_per_tahap a on a.tugas_akhir_id = t.id and a.tahap = bt.tahap
  group by t.id
)
select t.id as tugas_akhir_id, t.jenis, t.status, t.mahasiswa_id, m.nim, o.nama,
       t.judul_proposal, t.judul_akhir,
       pr.nilai_ujian as nilai_proposal,
       ak.nilai_ujian as nilai_akhir,
       na.nilai_ta,
       sipintas.huruf(na.nilai_ta, t.jenis) as huruf,
       pu.nilai_ujian as nilai_publikasi
from sipintas.tugas_akhir t
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o     on o.id = t.mahasiswa_id
left join na on na.id = t.id
left join akhir_per_tahap pr on pr.tugas_akhir_id = t.id and pr.tahap = 'proposal'
left join akhir_per_tahap ak on ak.tugas_akhir_id = t.id and ak.tahap = 'akhir'
left join akhir_per_tahap pu on pu.tugas_akhir_id = t.id and pu.tahap = 'publikasi';

create or replace view sipintas.v_kartu_ujian with (security_invoker = true) as
select u.id as ujian_id, u.tahap, u.percobaan, u.tanggal, u.jam_mulai, u.ruang, u.status as status_ujian, u.dikunci,
       t.id as tugas_akhir_id, t.jenis, t.status as status_ta,
       o.nama, m.nim,
       case when u.tahap = 'proposal' then t.judul_proposal else coalesce(t.judul_akhir, t.judul_proposal) end as judul,
       case u.tahap when 'proposal' then t.link_proposal
                    when 'publikasi' then (select p.link_naskah from sipintas.publikasi p where p.tugas_akhir_id = t.id)
                    else t.link_naskah end as link_naskah,
       (select string_agg(coalesce(d.nama_gelar, po.nama), '; ' order by pb.urutan)
          from sipintas.pembimbing pb join core.orang po on po.id = pb.orang_id
          left join core.dosen d on d.orang_id = pb.orang_id
         where pb.tugas_akhir_id = t.id) as pembimbing,
       private.peran_saya_di_ujian(u.id) as peran_saya,
       (select p.dikunci from sipintas.penilaian p
         where p.ujian_id = u.id and p.peran = private.peran_saya_di_ujian(u.id)) as penilaian_saya_final,
       (select count(*) from sipintas.penilaian p where p.ujian_id = u.id and p.dikunci) as jumlah_final
from sipintas.ujian u
join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o     on o.id = t.mahasiswa_id;

-- v_ta: kolom publikasi ditambahkan di akhir
create or replace view sipintas.v_ta with (security_invoker = true) as
select t.id, t.jenis, t.status, t.judul_proposal, t.judul_akhir, t.link_proposal, t.link_naskah,
       t.catatan_admin, t.sumber, t.created_at, t.updated_at,
       t.mahasiswa_id, m.nim, o.nama, o.email, m.angkatan,
       pb.orang_id as pembimbing_id, coalesce(pd.nama_gelar, po.nama) as pembimbing, pd.kode_dosen as pembimbing_kode,
       pr.id as proposal_id, pr.tanggal as proposal_tanggal, pr.status as proposal_status, pr.dikunci as proposal_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = pr.id and x.dikunci) as proposal_final,
       ak.id as akhir_id, ak.tanggal as akhir_tanggal, ak.status as akhir_status, ak.dikunci as akhir_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = ak.id and x.dikunci) as akhir_final,
       pu.id as publikasi_id, pu.status as publikasi_status, pu.dikunci as publikasi_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = pu.id and x.dikunci) as publikasi_final,
       pub.jenis_publikasi, pub.status_publikasi, pub.nama_venue, pub.link_naskah as link_publikasi,
       pb2.orang_id as pembimbing2_id, coalesce(pd2.nama_gelar, po2.nama) as pembimbing2
from sipintas.tugas_akhir t
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o on o.id = t.mahasiswa_id
left join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.urutan = 1
left join core.orang po on po.id = pb.orang_id
left join core.dosen pd on pd.orang_id = pb.orang_id
left join sipintas.pembimbing pb2 on pb2.tugas_akhir_id = t.id and pb2.urutan = 2
left join core.orang po2 on po2.id = pb2.orang_id
left join core.dosen pd2 on pd2.orang_id = pb2.orang_id
left join sipintas.publikasi pub on pub.tugas_akhir_id = t.id
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'proposal'
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) pr on true
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'akhir'
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) ak on true
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'publikasi'
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) pu on true;

-- Ringkasan nilai (Riwayat → Lihat Catatan): + nilai publikasi
create or replace function sipintas.ringkasan_nilai(p_tugas_akhir_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_saya uuid := private.orang_saya();
  r      record;
begin
  if v_saya is null then
    raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501';
  end if;
  if not (
       private.pantau_sipintas(private.jenis_ta(p_tugas_akhir_id))
    or exists (select 1 from sipintas.pembimbing p where p.tugas_akhir_id = p_tugas_akhir_id and p.orang_id = v_saya)
    or exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id = u.id
               where u.tugas_akhir_id = p_tugas_akhir_id and g.orang_id = v_saya)
  ) then
    raise exception 'Hanya pembimbing, penguji, admin, atau pemantau yang dapat melihat ringkasan nilai.' using errcode = '42501';
  end if;

  select v.nilai_proposal, v.nilai_akhir, v.nilai_publikasi, v.nilai_ta, v.huruf into r
  from sipintas.v_rekap v where v.tugas_akhir_id = p_tugas_akhir_id;

  return jsonb_build_object(
    'nilai_proposal',  round(r.nilai_proposal, 2),
    'nilai_akhir',     round(r.nilai_akhir, 2),
    'nilai_publikasi', round(r.nilai_publikasi, 2),
    'nilai_ta',        r.nilai_ta,
    'huruf',           r.huruf);
end $$;

-- ---------------------------------------------------------------------
-- 8. Tambah mahasiswa: jenjang (S2 untuk tesis)
-- ---------------------------------------------------------------------
drop function if exists sipintas.tambah_mahasiswa(text, text, text, smallint);
create or replace function sipintas.tambah_mahasiswa(
  p_nim text, p_nama text, p_email text default null, p_angkatan smallint default null, p_jenjang text default 'S1')
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_nim text := upper(regexp_replace(btrim(p_nim), '\s', '', 'g'));
begin
  if not (private.admin_sipintas('skripsi') or private.admin_sipintas('tesis') or private.admin_sipintas('disertasi')) then
    raise exception 'Hanya admin SIPINTAS.' using errcode = '42501';
  end if;
  if coalesce(p_jenjang, 'S1') not in ('S1','S2','S3') then raise exception 'Jenjang tidak valid.' using errcode = '22023'; end if;
  select orang_id into v_id from core.mahasiswa where nim = v_nim;
  if v_id is not null then return v_id; end if;
  insert into core.orang (email, nama) values (nullif(lower(btrim(p_email)), ''), btrim(p_nama)) returning id into v_id;
  insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
  values (v_id, v_nim, coalesce(p_angkatan, (2000 + left(v_nim, 2)::int)::smallint), coalesce(p_jenjang, 'S1'));
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 9. Hak akses (RLS) tabel baru + grant
-- ---------------------------------------------------------------------
alter table sipintas.aturan_jenis          enable row level security;
alter table sipintas.tahap_jenis           enable row level security;
alter table sipintas.jenis_publikasi       enable row level security;
alter table sipintas.skor_tempat_publikasi enable row level security;
alter table sipintas.publikasi             enable row level security;

do $$
declare t text;
begin
  foreach t in array array['aturan_jenis','tahap_jenis','jenis_publikasi','skor_tempat_publikasi'] loop
    execute format('drop policy if exists ref_baca on sipintas.%I', t);
    execute format('drop policy if exists ref_tulis on sipintas.%I', t);
    execute format('create policy ref_baca on sipintas.%I for select to authenticated using ((select private.orang_saya()) is not null)', t);
    execute format('create policy ref_tulis on sipintas.%I for all to authenticated using ((select private.is_superadmin())) '
                   'with check ((select private.is_superadmin()))', t);
  end loop;
end $$;

drop policy if exists pub_baca  on sipintas.publikasi;
drop policy if exists pub_tulis on sipintas.publikasi;
create policy pub_baca on sipintas.publikasi for select to authenticated
  using (private.boleh_lihat_ta(tugas_akhir_id));
create policy pub_tulis on sipintas.publikasi for all to authenticated
  using (private.admin_sipintas(private.jenis_ta(tugas_akhir_id)))
  with check (private.admin_sipintas(private.jenis_ta(tugas_akhir_id)));

grant select on sipintas.aturan_jenis, sipintas.tahap_jenis, sipintas.jenis_publikasi,
  sipintas.skor_tempat_publikasi, sipintas.publikasi, sipintas.v_publikasi to authenticated;
grant insert, update, delete on sipintas.aturan_jenis, sipintas.tahap_jenis, sipintas.jenis_publikasi,
  sipintas.skor_tempat_publikasi, sipintas.publikasi to authenticated;   -- dibatasi RLS
grant all on sipintas.aturan_jenis, sipintas.tahap_jenis, sipintas.jenis_publikasi,
  sipintas.skor_tempat_publikasi, sipintas.publikasi to service_role;

grant execute on function private.slot_pembimbing(text), private.ujian_publikasi_aktif(uuid) to authenticated;
revoke execute on function sipintas.simpan_publikasi(uuid, text, text, text, text, text) from public, anon;
revoke execute on function sipintas.tambah_mahasiswa(text, text, text, smallint, text) from public, anon;
revoke execute on function sipintas.huruf(numeric, text) from public, anon;
grant execute on function
  sipintas.simpan_publikasi(uuid, text, text, text, text, text),
  sipintas.tambah_mahasiswa(text, text, text, smallint, text),
  sipintas.huruf(numeric, text)
to authenticated;
grant execute on all functions in schema sipintas, private to service_role;
