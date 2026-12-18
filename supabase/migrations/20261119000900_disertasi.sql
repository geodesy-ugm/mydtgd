-- =====================================================================
-- MyDTGD v2.0 — 09 · SIPINTAS Disertasi + penguji eksternal (tamu)
--
-- Keputusan Calvin (19 Nov 2026):
--   * Disertasi = 8 komponen yang dinilai sendiri-sendiri (tanpa nilai akhir
--     gabungan): Ujian Komprehensif, Seminar 1, Seminar 2, Kelayakan Naskah,
--     Publikasi (1–3 naskah), Ujian Tertutup, Naskah Akhir, Kinerja.
--   * Satu orang hanya satu peran per ujian (unique (ujian_id, orang_id) tetap).
--   * Nilai < 50 tidak punya huruf (tampil "-"), seperti rekap lama.
--   * Tim Penilai Publikasi boleh berbeda dari Tim Penilai Kelayakan Naskah.
--   * Panel Naskah Akhir & Ujian Tertutup sesuai header sheet Penilaian Disertasi.
--   * PI ke SIPORTO: menyusul (kolom rubrik.pi disertasi masih kosong).
--
-- Perubahan generik (skripsi/tesis tidak berubah perilaku — diuji):
--   1. Penguji eksternal: core.tamu + masa berlaku ditegakkan di orang_saya(),
--      RPC tambah_tamu, masa berlaku otomatis diperpanjang saat ditugaskan.
--   2. Peran jadi data: sipintas.peran + sipintas.peran_tahap (siapa menilai di
--      tahap apa, label, slot otomatis dari pembimbing, penulis BA).
--   3. Tahap disertasi, ujian.ke (publikasi ke-1..3), status disertasi.
--   4. Hasil ujian sebagai data (opsi_hasil), BA rapat (pendahuluan & pleno).
--   5. Komentar/saran/alasan penolakan per penilai disimpan.
--   6. Publikasi per naskah (ke) + skor tempat publikasi per jenis tugas akhir.
--   7. Rubrik, bobot, skala huruf disertasi; v_rekap_disertasi.
--
-- Jalankan SETELAH 08 + impor 09. Aman dijalankan ulang.
-- =====================================================================

-- =====================================================================
-- 1. PENGUJI EKSTERNAL (TAMU)
-- =====================================================================
alter table core.tamu add column if not exists nama_gelar text;

-- Orang yang HANYA tercatat sebagai tamu dan masa berlakunya sudah lewat
create or replace function private.hanya_tamu_kedaluwarsa(p_orang uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from core.tamu g where g.orang_id = p_orang
                 and g.berlaku_sampai is not null and g.berlaku_sampai < current_date)
     and not exists (select 1 from core.dosen d     where d.orang_id = p_orang and d.status in ('Aktif',''))
     and not exists (select 1 from core.tendik t    where t.orang_id = p_orang and t.status in ('Aktif',''))
     and not exists (select 1 from core.mahasiswa m where m.orang_id = p_orang and m.status in ('Aktif',''))
     and not exists (select 1 from core.thl h       where h.orang_id = p_orang and h.status in ('Aktif',''))
$$;

-- Tamu kedaluwarsa dianggap tidak terdaftar → semua RLS/RPC menolak
create or replace function private.orang_saya()
returns uuid language sql stable security definer set search_path = '' as $$
  select o.id from core.orang o
  where o.email = private.email_saya() and o.aktif
    and not private.hanya_tamu_kedaluwarsa(o.id)
  limit 1
$$;

create or replace function public.hook_cek_pengguna_mydtgd(event jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(event -> 'user' ->> 'email');
begin
  if exists (select 1 from core.orang o where o.email = v_email and o.aktif
             and not private.hanya_tamu_kedaluwarsa(o.id)) then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('error', jsonb_build_object(
    'http_code', 403,
    'message', 'Email ini belum terdaftar di MyDTGD atau masa aksesnya sudah berakhir. Hubungi admin Departemen Teknik Geodesi.'));
end $$;
revoke execute on function public.hook_cek_pengguna_mydtgd(jsonb) from public, anon, authenticated;
grant  execute on function public.hook_cek_pengguna_mydtgd(jsonb) to supabase_auth_admin;

-- Tamu aktif boleh membuka SIPINTAS (datanya tetap hanya ujian yang ia uji, lewat RLS)
update core.aplikasi set akses_dasar = akses_dasar || array['tamu']
 where id = 'sipintas' and not ('tamu' = any (akses_dasar));

-- Admin SIPINTAS (jenis apa pun) menambah/memperbarui penguji atau promotor eksternal
create or replace function sipintas.tambah_tamu(
  p_email text, p_nama text, p_nama_gelar text default null,
  p_instansi text default null, p_berlaku_sampai date default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(btrim(p_email));
  v_id    uuid;
  v_aktif boolean;
begin
  if not (private.admin_sipintas('skripsi') or private.admin_sipintas('tesis') or private.admin_sipintas('disertasi')) then
    raise exception 'Hanya admin SIPINTAS.' using errcode = '42501';
  end if;
  if v_email is null or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'Email penguji eksternal tidak valid.' using errcode = '22023';
  end if;
  if coalesce(btrim(p_nama), '') = '' then raise exception 'Nama wajib diisi.' using errcode = '22023'; end if;

  select id, aktif into v_id, v_aktif from core.orang where email = v_email;
  if v_id is not null then
    if not v_aktif then
      raise exception 'Email ini dinonaktifkan di MyDTGD. Hubungi superadmin.' using errcode = '42501';
    end if;
    -- Sudah warga departemen → tidak perlu dicatat sebagai tamu
    if exists (select 1 from core.dosen  d where d.orang_id = v_id)
       or exists (select 1 from core.tendik t where t.orang_id = v_id) then
      return v_id;
    end if;
    if exists (select 1 from core.mahasiswa m where m.orang_id = v_id) then
      raise exception 'Email ini terdaftar sebagai mahasiswa.' using errcode = '23514';
    end if;
  else
    insert into core.orang (email, nama) values (v_email, btrim(p_nama)) returning id into v_id;
  end if;

  insert into core.tamu (orang_id, nama_gelar, instansi, keperluan, berlaku_sampai)
  values (v_id, nullif(btrim(p_nama_gelar), ''), nullif(btrim(p_instansi), ''),
          'Penguji/promotor eksternal SIPINTAS', coalesce(p_berlaku_sampai, current_date + 90))
  on conflict (orang_id) do update
     set nama_gelar     = coalesce(excluded.nama_gelar, core.tamu.nama_gelar),
         instansi       = coalesce(excluded.instansi, core.tamu.instansi),
         berlaku_sampai = case when core.tamu.berlaku_sampai is null then null
                               else greatest(core.tamu.berlaku_sampai, excluded.berlaku_sampai) end;
  return v_id;
end $$;

-- Tamu yang ditugaskan di suatu ujian: akses diperpanjang s.d. tanggal ujian + 30 hari
create or replace function private.perpanjang_tamu_ujian(p_ujian uuid)
returns void language sql security definer set search_path = '' as $$
  update core.tamu g
     set berlaku_sampai = greatest(g.berlaku_sampai, coalesce(u.tanggal, current_date) + 30)
    from sipintas.penguji p join sipintas.ujian u on u.id = p.ujian_id
   where p.ujian_id = p_ujian and g.orang_id = p.orang_id
     and g.berlaku_sampai is not null
     and g.berlaku_sampai < coalesce(u.tanggal, current_date) + 30
$$;

create or replace function private.trg_perpanjang_tamu()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'ujian' then
    perform private.perpanjang_tamu_ujian(new.id);
  else
    perform private.perpanjang_tamu_ujian(new.ujian_id);
  end if;
  return null;
end $$;

-- Penanda & nama bergelar tamu (dipakai view; tabel tamu sendiri tetap dibatasi RLS)
create or replace function private.gelar_tamu(p_orang uuid)
returns text language sql stable security definer set search_path = '' as $$
  select g.nama_gelar from core.tamu g where g.orang_id = p_orang
$$;
create or replace function private.instansi_tamu(p_orang uuid)
returns text language sql stable security definer set search_path = '' as $$
  select g.instansi from core.tamu g where g.orang_id = p_orang
$$;
create or replace function private.is_tamu(p_orang uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from core.tamu g where g.orang_id = p_orang)
     and not exists (select 1 from core.dosen d where d.orang_id = p_orang)
$$;

-- =====================================================================
-- 2. PERAN SEBAGAI DATA
-- =====================================================================
create table if not exists sipintas.peran (
  kode    text primary key check (kode ~ '^[a-z0-9_]+$'),
  label   text not null,
  urutan  smallint not null
);
insert into sipintas.peran values
  ('ketua',       'Ketua',               1),
  ('penguji1',    'Penguji 1',           2),
  ('penguji2',    'Penguji 2',           3),
  ('promotor',    'Promotor',            4),
  ('kopromotor1', 'Ko-Promotor 1',       5),
  ('kopromotor2', 'Ko-Promotor 2',       6),
  ('pembahas1',   'Pembahas 1',          7),
  ('pembahas2',   'Pembahas 2',          8),
  ('eksternal1',  'Penguji Eksternal 1', 9),
  ('eksternal2',  'Penguji Eksternal 2', 10)
on conflict (kode) do update set label = excluded.label, urutan = excluded.urutan;

alter table sipintas.penguji     drop constraint if exists penguji_peran_check;
alter table sipintas.penilaian   drop constraint if exists penilaian_peran_check;
alter table sipintas.bobot_peran drop constraint if exists bobot_peran_peran_check;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'penguji_peran_fkey') then
    alter table sipintas.penguji add constraint penguji_peran_fkey foreign key (peran) references sipintas.peran(kode);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'penilaian_peran_fkey') then
    alter table sipintas.penilaian add constraint penilaian_peran_fkey foreign key (peran) references sipintas.peran(kode);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'bobot_peran_peran_fkey') then
    alter table sipintas.bobot_peran add constraint bobot_peran_peran_fkey foreign key (peran) references sipintas.peran(kode);
  end if;
end $$;

-- =====================================================================
-- 3. TAHAP, STATUS & NOMOR PUBLIKASI
-- =====================================================================
alter table sipintas.ujian       drop constraint if exists ujian_tahap_check;
alter table sipintas.ujian       add  constraint ujian_tahap_check check (tahap in
  ('proposal','akhir','publikasi','komprehensif','seminar1','seminar2','kelayakan','tertutup','naskah_akhir','kinerja'));
alter table sipintas.rubrik      drop constraint if exists rubrik_tahap_check;
alter table sipintas.rubrik      add  constraint rubrik_tahap_check check (tahap in
  ('proposal','akhir','publikasi','komprehensif','seminar1','seminar2','kelayakan','tertutup','naskah_akhir','kinerja'));
alter table sipintas.tahap_jenis drop constraint if exists tahap_jenis_tahap_check;
alter table sipintas.tahap_jenis add  constraint tahap_jenis_tahap_check check (tahap in
  ('proposal','akhir','publikasi','komprehensif','seminar1','seminar2','kelayakan','tertutup','naskah_akhir','kinerja'));

insert into sipintas.tahap_jenis values
  ('disertasi','komprehensif','Ujian Komprehensif',1),
  ('disertasi','seminar1',    'Seminar Hasil 1',2),
  ('disertasi','seminar2',    'Seminar Hasil 2',3),
  ('disertasi','kelayakan',   'Kelayakan Naskah Disertasi',4),
  ('disertasi','publikasi',   'Publikasi',5),
  ('disertasi','tertutup',    'Ujian Tertutup',6),
  ('disertasi','naskah_akhir','Naskah Akhir',7),
  ('disertasi','kinerja',     'Kinerja',8)
on conflict (jenis, tahap) do update set label = excluded.label, urutan = excluded.urutan;

update sipintas.aturan_jenis
   set label_ketua = 'Ketua Sidang', label_penguji1 = 'Anggota Tim Penilai 1', label_penguji2 = 'Anggota Tim Penilai 2'
 where jenis = 'disertasi';

-- Publikasi ke-1..3 (disertasi); tahap lain selalu ke = 1
alter table sipintas.ujian add column if not exists ke smallint not null default 1;
alter table sipintas.ujian drop constraint if exists ujian_ke_check;
alter table sipintas.ujian add constraint ujian_ke_check check (ke between 1 and 3 and (ke = 1 or tahap = 'publikasi'));
alter table sipintas.ujian drop constraint if exists ujian_tugas_akhir_id_tahap_percobaan_key;
alter table sipintas.ujian drop constraint if exists ujian_ta_tahap_ke_percobaan_key;
alter table sipintas.ujian add constraint ujian_ta_tahap_ke_percobaan_key unique (tugas_akhir_id, tahap, ke, percobaan);

-- Catatan BA bebas (Seminar 1/2: "Hasil Ujian" & "Catatan Lain" berupa teks)
alter table sipintas.ujian add column if not exists hasil_teks text;
alter table sipintas.ujian add column if not exists catatan_ba text;

-- Status tugas akhir: status disertasi hanya untuk disertasi
alter table sipintas.tugas_akhir drop constraint if exists tugas_akhir_status_check;
alter table sipintas.tugas_akhir add constraint tugas_akhir_status_check check (status in
  ('seminar_proposal','revisi_proposal','seminar_akhir','revisi_akhir','selesai','batal',
   'komprehensif','seminar1','seminar2','kelayakan','tertutup','naskah_akhir','kinerja'));
alter table sipintas.tugas_akhir drop constraint if exists tugas_akhir_status_jenis_check;
alter table sipintas.tugas_akhir add constraint tugas_akhir_status_jenis_check check (
  status in ('selesai','batal')
  or (jenis = 'disertasi') = (status in ('komprehensif','seminar1','seminar2','kelayakan','tertutup','naskah_akhir','kinerja')));

create or replace function private.status_awal_disertasi()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.jenis = 'disertasi' and new.status = 'seminar_proposal' then new.status := 'komprehensif'; end if;
  return new;
end $$;
drop trigger if exists trg_status_awal on sipintas.tugas_akhir;
create trigger trg_status_awal before insert on sipintas.tugas_akhir
  for each row execute function private.status_awal_disertasi();

-- =====================================================================
-- 4. PERAN PER TAHAP + SLOT OTOMATIS DARI PEMBIMBING
-- =====================================================================
create table if not exists sipintas.peran_tahap (
  jenis            text not null,
  tahap            text not null,
  peran            text not null references sipintas.peran(kode),
  label            text not null,
  urutan           smallint not null,
  wajib            boolean not null default true,      -- untuk peringatan di UI admin
  dari_pembimbing  smallint check (dari_pembimbing between 1 and 3),  -- slot = pembimbing urutan ke-n
  penulis_ba       boolean not null default false,     -- mengisi BA & melihat semua nilai ujian itu
  primary key (jenis, tahap, peran),
  foreign key (jenis, tahap) references sipintas.tahap_jenis(jenis, tahap)
);

insert into sipintas.peran_tahap (jenis, tahap, peran, label, urutan, wajib, dari_pembimbing, penulis_ba) values
  -- Skripsi: Ketua Sidang = Pembimbing utama
  ('skripsi','proposal','ketua',   'Ketua Sidang (Pembimbing)',1,true,1,true),
  ('skripsi','proposal','penguji1','Penguji 1',2,true,null,false),
  ('skripsi','proposal','penguji2','Penguji 2',3,true,null,false),
  ('skripsi','akhir',   'ketua',   'Ketua Sidang (Pembimbing)',1,true,1,true),
  ('skripsi','akhir',   'penguji1','Penguji 1',2,true,null,false),
  ('skripsi','akhir',   'penguji2','Penguji 2',3,true,null,false),
  -- Tesis: Penguji 2 = Pembimbing utama
  ('tesis','proposal', 'ketua',   'Ketua Tim Penguji',1,true,null,true),
  ('tesis','proposal', 'penguji1','Anggota',2,true,null,false),
  ('tesis','proposal', 'penguji2','Pembimbing (Anggota)',3,true,1,false),
  ('tesis','akhir',    'ketua',   'Ketua Tim Penguji',1,true,null,true),
  ('tesis','akhir',    'penguji1','Anggota',2,true,null,false),
  ('tesis','akhir',    'penguji2','Pembimbing (Anggota)',3,true,1,false),
  ('tesis','publikasi','ketua',   'Ketua Tim Penguji',1,true,null,true),
  ('tesis','publikasi','penguji1','Anggota',2,true,null,false),
  ('tesis','publikasi','penguji2','Pembimbing (Anggota)',3,true,1,false),
  -- Disertasi: Promotor/Ko-Promotor = pembimbing urutan 1/2/3
  ('disertasi','komprehensif','ketua',      'Ketua Sidang',1,true,null,true),
  ('disertasi','komprehensif','promotor',   'Promotor',2,true,1,false),
  ('disertasi','komprehensif','kopromotor1','Ko-Promotor 1',3,false,2,false),
  ('disertasi','komprehensif','kopromotor2','Ko-Promotor 2',4,false,3,false),
  ('disertasi','komprehensif','pembahas1',  'Pembahas 1',5,true,null,false),
  ('disertasi','seminar1','ketua',      'Ketua Sidang',1,true,null,true),
  ('disertasi','seminar1','promotor',   'Promotor',2,true,1,false),
  ('disertasi','seminar1','kopromotor1','Ko-Promotor 1',3,false,2,false),
  ('disertasi','seminar1','kopromotor2','Ko-Promotor 2',4,false,3,false),
  ('disertasi','seminar2','ketua',      'Ketua Sidang',1,true,null,true),
  ('disertasi','seminar2','promotor',   'Promotor',2,true,1,false),
  ('disertasi','seminar2','kopromotor1','Ko-Promotor 1',3,false,2,false),
  ('disertasi','seminar2','kopromotor2','Ko-Promotor 2',4,false,3,false),
  ('disertasi','seminar2','pembahas1',  'Pembahas 1',5,true,null,false),
  ('disertasi','seminar2','pembahas2',  'Pembahas 2',6,false,null,false),
  ('disertasi','kelayakan','ketua',   'Ketua Tim Penilai',1,true,null,true),
  ('disertasi','kelayakan','penguji1','Anggota Tim Penilai 1',2,true,null,false),
  ('disertasi','kelayakan','penguji2','Anggota Tim Penilai 2',3,true,null,false),
  ('disertasi','publikasi','ketua',   'Ketua Tim Penilai',1,true,null,true),
  ('disertasi','publikasi','penguji1','Anggota Tim Penilai 1',2,true,null,false),
  ('disertasi','publikasi','penguji2','Anggota Tim Penilai 2',3,true,null,false),
  ('disertasi','tertutup','ketua',      'Ketua Sidang',1,true,null,true),
  ('disertasi','tertutup','promotor',   'Promotor',2,true,1,false),
  ('disertasi','tertutup','kopromotor1','Ko-Promotor 1',3,false,2,false),
  ('disertasi','tertutup','kopromotor2','Ko-Promotor 2',4,false,3,false),
  ('disertasi','tertutup','pembahas1',  'Pembahas 1',5,true,null,false),
  ('disertasi','tertutup','pembahas2',  'Pembahas 2',6,false,null,false),
  ('disertasi','tertutup','eksternal1', 'Penguji Eksternal 1',7,true,null,false),
  ('disertasi','tertutup','eksternal2', 'Penguji Eksternal 2',8,false,null,false),
  ('disertasi','naskah_akhir','ketua',      'Ketua Sidang',1,true,null,true),
  ('disertasi','naskah_akhir','promotor',   'Promotor',2,true,1,false),
  ('disertasi','naskah_akhir','kopromotor1','Ko-Promotor 1',3,false,2,false),
  ('disertasi','naskah_akhir','kopromotor2','Ko-Promotor 2',4,false,3,false),
  ('disertasi','naskah_akhir','pembahas1',  'Pembahas 1',5,true,null,false),
  ('disertasi','naskah_akhir','pembahas2',  'Pembahas 2',6,false,null,false),
  ('disertasi','kinerja','promotor',   'Promotor',1,true,1,true),
  ('disertasi','kinerja','kopromotor1','Ko-Promotor 1',2,false,2,false),
  ('disertasi','kinerja','kopromotor2','Ko-Promotor 2',3,false,3,false)
on conflict (jenis, tahap, peran) do update
  set label = excluded.label, urutan = excluded.urutan, wajib = excluded.wajib,
      dari_pembimbing = excluded.dari_pembimbing, penulis_ba = excluded.penulis_ba;

-- a) Peran harus berlaku untuk tahap ujian tsb
create or replace function private.cek_peran_tahap()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_jenis text; v_tahap text;
begin
  select t.jenis, u.tahap into v_jenis, v_tahap
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = new.ujian_id;
  if not exists (select 1 from sipintas.peran_tahap pt
                 where pt.jenis = v_jenis and pt.tahap = v_tahap and pt.peran = new.peran) then
    raise exception 'Peran "%" tidak berlaku untuk tahap % (%).', new.peran, v_tahap, v_jenis using errcode = '23514';
  end if;
  return new;
end $$;
drop trigger if exists trg_cek_peran on sipintas.penguji;
create trigger trg_cek_peran before insert or update on sipintas.penguji
  for each row execute function private.cek_peran_tahap();

-- b) Slot pembimbing (generik, menggantikan versi 08 yang hanya urutan 1)
create or replace function private.cek_slot_pembimbing()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_ta uuid; v_jenis text; v_tahap text;
  v_dari smallint; v_label text; v_pb uuid; v_lain text;
begin
  select u.tugas_akhir_id, t.jenis, u.tahap into v_ta, v_jenis, v_tahap
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = new.ujian_id;

  select pt.dari_pembimbing, pt.label into v_dari, v_label
  from sipintas.peran_tahap pt where pt.jenis = v_jenis and pt.tahap = v_tahap and pt.peran = new.peran;
  if v_dari is not null then
    select pb.orang_id into v_pb from sipintas.pembimbing pb where pb.tugas_akhir_id = v_ta and pb.urutan = v_dari;
    if v_pb is null or new.orang_id <> v_pb then
      raise exception 'Untuk %, % harus diisi %. Atur data pembimbing terlebih dahulu.', v_jenis, v_label,
        case v_dari when 1 then 'pembimbing utama' else 'pembimbing urutan ke-' || v_dari end
        using errcode = '23514';
    end if;
  end if;

  -- Pembimbing yang punya slot sendiri di tahap ini tidak boleh memegang peran lain
  select pt.label into v_lain
  from sipintas.pembimbing pb
  join sipintas.peran_tahap pt on pt.jenis = v_jenis and pt.tahap = v_tahap and pt.dari_pembimbing = pb.urutan
  where pb.tugas_akhir_id = v_ta and pb.orang_id = new.orang_id and pt.peran <> new.peran
  limit 1;
  if v_lain is not null then
    raise exception 'Untuk %, pembimbing ini hanya boleh menjadi %.', v_jenis, v_lain using errcode = '23514';
  end if;
  return new;
end $$;

-- c) Ujian baru → semua slot pembimbing terisi otomatis
create or replace function private.isi_slot_pembimbing()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into sipintas.penguji (ujian_id, peran, orang_id)
  select new.id, pt.peran, pb.orang_id
  from sipintas.tugas_akhir t
  join sipintas.peran_tahap pt on pt.jenis = t.jenis and pt.tahap = new.tahap and pt.dari_pembimbing is not null
  join sipintas.pembimbing pb  on pb.tugas_akhir_id = t.id and pb.urutan = pt.dari_pembimbing
  where t.id = new.tugas_akhir_id
  on conflict (ujian_id, peran) do nothing;
  return new;
end $$;

-- d) Pembimbing ditambah/diganti → slot pada ujian yang masih terbuka ikut
create or replace function private.sinkron_slot_pembimbing()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_jenis text := private.jenis_ta(new.tugas_akhir_id);
begin
  if exists (select 1 from sipintas.ujian u
             join sipintas.peran_tahap pt on pt.jenis = v_jenis and pt.tahap = u.tahap and pt.dari_pembimbing = new.urutan
             join sipintas.penguji g on g.ujian_id = u.id
             where u.tugas_akhir_id = new.tugas_akhir_id and u.status = 'dijadwalkan' and not u.dikunci
               and g.peran <> pt.peran and g.orang_id = new.orang_id) then
    raise exception 'Pembimbing ini sudah tercatat dengan peran lain pada ujian yang masih terbuka. Ganti penguji tersebut dulu.'
      using errcode = '23505';
  end if;
  if tg_op = 'UPDATE' and old.urutan <> new.urutan then
    delete from sipintas.penguji g
     using sipintas.ujian u, sipintas.peran_tahap pt
     where g.ujian_id = u.id and u.tugas_akhir_id = old.tugas_akhir_id
       and u.status = 'dijadwalkan' and not u.dikunci
       and pt.jenis = v_jenis and pt.tahap = u.tahap and pt.dari_pembimbing = old.urutan
       and g.peran = pt.peran and g.orang_id = old.orang_id;
  end if;
  insert into sipintas.penguji (ujian_id, peran, orang_id)
  select u.id, pt.peran, new.orang_id
  from sipintas.ujian u
  join sipintas.peran_tahap pt on pt.jenis = v_jenis and pt.tahap = u.tahap and pt.dari_pembimbing = new.urutan
  where u.tugas_akhir_id = new.tugas_akhir_id and u.status = 'dijadwalkan' and not u.dikunci
  on conflict (ujian_id, peran) do update set orang_id = excluded.orang_id;
  return new;
end $$;

-- e) Pembimbing dihapus → slotnya pada ujian terbuka ikut dihapus
create or replace function private.hapus_slot_pembimbing()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_jenis text := private.jenis_ta(old.tugas_akhir_id);
begin
  delete from sipintas.penguji g
   using sipintas.ujian u, sipintas.peran_tahap pt
   where g.ujian_id = u.id and u.tugas_akhir_id = old.tugas_akhir_id
     and u.status = 'dijadwalkan' and not u.dikunci
     and pt.jenis = v_jenis and pt.tahap = u.tahap and pt.dari_pembimbing = old.urutan
     and g.peran = pt.peran and g.orang_id = old.orang_id;
  return old;
end $$;
drop trigger if exists trg_hapus_pembimbing on sipintas.pembimbing;
create trigger trg_hapus_pembimbing after delete on sipintas.pembimbing
  for each row execute function private.hapus_slot_pembimbing();

-- Masa berlaku tamu mengikuti penugasan & jadwal
drop trigger if exists trg_perpanjang_tamu on sipintas.penguji;
create trigger trg_perpanjang_tamu after insert or update of orang_id on sipintas.penguji
  for each row execute function private.trg_perpanjang_tamu();
drop trigger if exists trg_perpanjang_tamu on sipintas.ujian;
create trigger trg_perpanjang_tamu after update of tanggal on sipintas.ujian
  for each row execute function private.trg_perpanjang_tamu();

-- =====================================================================
-- 5. HASIL UJIAN SEBAGAI DATA + BA RAPAT
-- =====================================================================
create table if not exists sipintas.opsi_hasil (
  jenis   text not null,
  tahap   text not null,
  kode    text not null check (kode ~ '^[a-z0-9_]+$'),
  label   text not null,
  urutan  smallint not null,
  primary key (jenis, tahap, kode),
  foreign key (jenis, tahap) references sipintas.tahap_jenis(jenis, tahap)
);
insert into sipintas.opsi_hasil values
  ('skripsi','proposal','diterima','Diterima',1),
  ('skripsi','proposal','diterima_perbaikan','Diterima dengan perbaikan',2),
  ('skripsi','proposal','tidak_diterima','Tidak diterima',3),
  ('skripsi','akhir','lulus','Lulus tanpa perbaikan',1),
  ('skripsi','akhir','lulus_perbaikan','Lulus dengan perbaikan',2),
  ('skripsi','akhir','ujian_ulang','Ujian ulang',3),
  ('skripsi','akhir','tidak_lulus','Tidak lulus',4),
  ('tesis','proposal','diterima','Diterima',1),
  ('tesis','proposal','diterima_perbaikan','Diterima dengan perbaikan',2),
  ('tesis','proposal','tidak_diterima','Tidak diterima',3),
  ('tesis','akhir','lulus','Lulus tanpa perbaikan',1),
  ('tesis','akhir','lulus_perbaikan','Lulus dengan perbaikan',2),
  ('tesis','akhir','ujian_ulang','Ujian ulang',3),
  ('tesis','akhir','tidak_lulus','Tidak lulus',4),
  ('disertasi','komprehensif','lulus','Lulus, tanpa perbaikan usulan dan tanpa sidang lagi',1),
  ('disertasi','komprehensif','lulus_perbaikan','Lulus, dengan perbaikan usulan dan tanpa sidang lagi',2),
  ('disertasi','komprehensif','lulus_perbaikan_sidang','Lulus, dengan perbaikan usulan dan dengan sidang lagi',3),
  ('disertasi','komprehensif','tidak_lulus','Tidak lulus',4),
  ('disertasi','tertutup','lulus','Lulus, tanpa perbaikan',1),
  ('disertasi','tertutup','lulus_perbaikan','Lulus, dengan perbaikan',2),
  ('disertasi','tertutup','tidak_lulus','Tidak lulus',3)
on conflict (jenis, tahap, kode) do update set label = excluded.label, urutan = excluded.urutan;

alter table sipintas.ujian drop constraint if exists ujian_hasil_check;
create or replace function private.cek_hasil_ujian()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.hasil is not null and not exists (
       select 1 from sipintas.opsi_hasil o join sipintas.tugas_akhir t on t.jenis = o.jenis
       where t.id = new.tugas_akhir_id and o.tahap = new.tahap and o.kode = new.hasil) then
    raise exception 'Hasil "%" tidak berlaku untuk tahap %.', new.hasil, new.tahap using errcode = '23514';
  end if;
  return new;
end $$;
drop trigger if exists trg_cek_hasil on sipintas.ujian;
create trigger trg_cek_hasil before insert or update of hasil, tahap on sipintas.ujian
  for each row execute function private.cek_hasil_ujian();

-- Berita acara Rapat Pendahuluan & Rapat Pleno Tim Penilai (tahap kelayakan)
create table if not exists sipintas.rapat (
  ujian_id     uuid not null references sipintas.ujian(id) on delete cascade,
  jenis        text not null check (jenis in ('pendahuluan','pleno')),
  tanggal      date,
  jam_mulai    time,
  jam_selesai  time,
  ruang        text,
  hasil        text,
  catatan      text,
  diubah_oleh  uuid references core.orang(id),
  updated_at   timestamptz not null default now(),
  primary key (ujian_id, jenis)
);
drop trigger if exists trg_upd on sipintas.rapat;
create trigger trg_upd before update on sipintas.rapat for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on sipintas.rapat;
create trigger trg_audit after insert or update or delete on sipintas.rapat
  for each row execute function private.catat_audit('ujian_id');

-- =====================================================================
-- 6. PENULIS BA, KOMENTAR PENILAI & RPC
-- =====================================================================
alter table sipintas.penilaian add column if not exists komentar          text;
alter table sipintas.penilaian add column if not exists saran             text;
alter table sipintas.penilaian add column if not exists alasan_penolakan  text;
alter table sipintas.penilaian add column if not exists rekomendasi_hasil text;

-- Apakah saya pemegang peran "penulis BA" pada ujian ini (Ketua Sidang/Tim; Promotor untuk Kinerja)?
create or replace function private.penulis_ba_saya(p_ujian uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from sipintas.penguji g
    join sipintas.ujian u        on u.id = g.ujian_id
    join sipintas.tugas_akhir t  on t.id = u.tugas_akhir_id
    join sipintas.peran_tahap pt on pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = g.peran
    where g.ujian_id = p_ujian and g.orang_id = private.orang_saya() and pt.penulis_ba)
$$;

create or replace function private.boleh_lihat_penilaian(p_ujian uuid, p_penilai uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.pantau_sipintas(private.jenis_ujian(p_ujian))
      or p_penilai = private.orang_saya()
      or private.penulis_ba_saya(p_ujian)
$$;

-- Kirim/simpan nilai (+ komentar, saran, alasan penolakan, rekomendasi hasil)
--   p_catatan: {"komentar": "...", "saran": "...", "alasan_penolakan": "...", "rekomendasi_hasil": "lulus"}
drop function if exists sipintas.kirim_nilai(uuid, jsonb, boolean, text);
create or replace function sipintas.kirim_nilai(
  p_ujian_id uuid, p_skor jsonb, p_final boolean default true, p_peran text default null, p_catatan jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_saya    uuid := private.orang_saya();
  v_u       record;
  v_peran   text;
  v_penilai uuid;
  v_pen     record;
  v_id      uuid;
  v_nilai   numeric;
  v_salah   text;
  v_rek     text;
begin
  if v_saya is null then
    raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501';
  end if;

  select u.id, u.tahap, u.status, u.dikunci, t.jenis into v_u
  from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
  where u.id = p_ujian_id
  for update of u;
  if not found then raise exception 'Ujian tidak ditemukan.' using errcode = 'P0002'; end if;
  if v_u.status <> 'dijadwalkan' or v_u.dikunci then
    raise exception 'Ujian sudah ditutup; nilai tidak dapat diubah.' using errcode = '42501';
  end if;

  if p_peran is not null then
    if not private.admin_sipintas(v_u.jenis) then
      raise exception 'Hanya admin SIPINTAS yang dapat menginput atas nama penguji.' using errcode = '42501';
    end if;
    v_peran := p_peran;
    select g.orang_id into v_penilai from sipintas.penguji g where g.ujian_id = p_ujian_id and g.peran = v_peran;
    if v_penilai is null then raise exception 'Penguji untuk peran % belum ditetapkan.', v_peran using errcode = 'P0002'; end if;
  else
    v_penilai := v_saya;
    select g.peran into v_peran from sipintas.penguji g where g.ujian_id = p_ujian_id and g.orang_id = v_saya;
    if v_peran is null then raise exception 'Anda bukan penguji pada ujian ini.' using errcode = '42501'; end if;
  end if;

  select * into v_pen from sipintas.penilaian where ujian_id = p_ujian_id and peran = v_peran for update;
  if found and v_pen.dikunci then
    raise exception 'Nilai untuk peran ini sudah terkirim dan terkunci. Minta admin membuka kunci bila perlu koreksi.' using errcode = '42501';
  end if;

  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;
  select string_agg(coalesce(r.no::text, s.key), ', ' order by coalesce(r.no, 999), s.key) into v_salah
  from (select key, value from jsonb_each(p_skor)) s
  full join (select no from sipintas.rubrik where jenis = v_u.jenis and tahap = v_u.tahap and aktif) r
    on s.key = r.no::text
  where r.no is null or s.key is null
     or case when jsonb_typeof(s.value) = 'number' then (s.value)::numeric not between 0 and 100 else true end;
  if v_salah is not null then
    raise exception 'Skor belum lengkap atau di luar rentang 0–100 pada butir: %', v_salah using errcode = '22023';
  end if;

  if p_catatan is not null and jsonb_typeof(p_catatan) <> 'object' then
    raise exception 'Format catatan tidak valid.' using errcode = '22023';
  end if;
  v_rek := nullif(btrim(p_catatan ->> 'rekomendasi_hasil'), '');
  if v_rek is not null and not exists (select 1 from sipintas.opsi_hasil o
                                       where o.jenis = v_u.jenis and o.tahap = v_u.tahap and o.kode = v_rek) then
    raise exception 'Rekomendasi hasil "%" tidak berlaku untuk tahap ini.', v_rek using errcode = '22023';
  end if;

  if v_pen.id is null then
    insert into sipintas.penilaian (ujian_id, peran, penilai_id, diisi_oleh, sumber)
    values (p_ujian_id, v_peran, v_penilai, v_saya, case when p_peran is null then 'sipintas' else 'admin' end)
    returning id into v_id;
  else
    v_id := v_pen.id;
    delete from sipintas.penilaian_item where penilaian_id = v_id;
  end if;

  insert into sipintas.penilaian_item (penilaian_id, rubrik_id, skor)
  select v_id, r.id, (p_skor ->> r.no::text)::numeric
  from sipintas.rubrik r where r.jenis = v_u.jenis and r.tahap = v_u.tahap and r.aktif;

  v_nilai := private.hitung_penilaian(v_id);
  update sipintas.penilaian
     set nilai = v_nilai, dikunci = p_final, diisi_oleh = v_saya,
         sumber = case when p_peran is null then 'sipintas' else 'admin' end,
         dikirim_at = case when p_final then now() else dikirim_at end,
         komentar          = case when p_catatan ? 'komentar'          then nullif(btrim(p_catatan ->> 'komentar'), '')          else komentar end,
         saran             = case when p_catatan ? 'saran'             then nullif(btrim(p_catatan ->> 'saran'), '')             else saran end,
         alasan_penolakan  = case when p_catatan ? 'alasan_penolakan'  then nullif(btrim(p_catatan ->> 'alasan_penolakan'), '')  else alasan_penolakan end,
         rekomendasi_hasil = case when p_catatan ? 'rekomendasi_hasil' then v_rek else rekomendasi_hasil end
   where id = v_id;

  return jsonb_build_object('penilaian_id', v_id, 'peran', v_peran, 'nilai', v_nilai, 'final', p_final);
end $$;

create or replace function sipintas.simpan_catatan_revisi(
  p_ujian_id uuid, p_judul text, p_metode text, p_penulisan text, p_saran text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (private.admin_sipintas(private.jenis_ujian(p_ujian_id)) or private.penulis_ba_saya(p_ujian_id)) then
    raise exception 'Hanya ketua sidang atau admin yang dapat menyimpan catatan revisi.' using errcode = '42501';
  end if;
  insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran, diubah_oleh)
  values (p_ujian_id, p_judul, p_metode, p_penulisan, p_saran, private.orang_saya())
  on conflict (ujian_id) do update
    set judul = excluded.judul, metode = excluded.metode, penulisan = excluded.penulisan,
        saran = excluded.saran, diubah_oleh = excluded.diubah_oleh;
end $$;

drop function if exists sipintas.simpan_berita_acara(uuid, time, time, text, text);
create or replace function sipintas.simpan_berita_acara(
  p_ujian_id uuid, p_jam_mulai time, p_jam_selesai time, p_ruang text, p_hasil text,
  p_hasil_teks text default null, p_catatan_ba text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (private.admin_sipintas(private.jenis_ujian(p_ujian_id)) or private.penulis_ba_saya(p_ujian_id)) then
    raise exception 'Hanya ketua sidang atau admin.' using errcode = '42501';
  end if;
  update sipintas.ujian
     set jam_mulai = p_jam_mulai, jam_selesai = p_jam_selesai, ruang = p_ruang, hasil = nullif(p_hasil, ''),
         hasil_teks = nullif(btrim(p_hasil_teks), ''), catatan_ba = nullif(btrim(p_catatan_ba), '')
   where id = p_ujian_id and not dikunci;
  if not found then raise exception 'Ujian tidak ditemukan atau sudah dikunci.' using errcode = 'P0002'; end if;
end $$;

-- BA Rapat Pendahuluan / Pleno (Ketua Tim Penilai atau admin)
create or replace function sipintas.simpan_rapat(
  p_ujian_id uuid, p_jenis text, p_tanggal date, p_jam_mulai time, p_jam_selesai time,
  p_ruang text, p_hasil text, p_catatan text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_tahap text; v_dikunci boolean;
begin
  if not (private.admin_sipintas(private.jenis_ujian(p_ujian_id)) or private.penulis_ba_saya(p_ujian_id)) then
    raise exception 'Hanya Ketua Tim Penilai atau admin.' using errcode = '42501';
  end if;
  select u.tahap, u.dikunci into v_tahap, v_dikunci from sipintas.ujian u where u.id = p_ujian_id;
  if v_tahap is distinct from 'kelayakan' then
    raise exception 'Berita acara rapat hanya untuk tahap Kelayakan Naskah.' using errcode = '22023';
  end if;
  if v_dikunci then raise exception 'Ujian sudah dikunci.' using errcode = '42501'; end if;
  insert into sipintas.rapat (ujian_id, jenis, tanggal, jam_mulai, jam_selesai, ruang, hasil, catatan, diubah_oleh)
  values (p_ujian_id, p_jenis, p_tanggal, p_jam_mulai, p_jam_selesai, nullif(btrim(p_ruang), ''),
          nullif(btrim(p_hasil), ''), nullif(btrim(p_catatan), ''), private.orang_saya())
  on conflict (ujian_id, jenis) do update
    set tanggal = excluded.tanggal, jam_mulai = excluded.jam_mulai, jam_selesai = excluded.jam_selesai,
        ruang = excluded.ruang, hasil = excluded.hasil, catatan = excluded.catatan, diubah_oleh = excluded.diubah_oleh;
end $$;

-- =====================================================================
-- 7. PUBLIKASI PER NASKAH + SKOR TEMPAT PER JENIS TUGAS AKHIR
-- =====================================================================
alter table sipintas.publikasi add column if not exists ke    smallint not null default 1;
alter table sipintas.publikasi add column if not exists judul text;
alter table sipintas.publikasi drop constraint if exists publikasi_ke_check;
alter table sipintas.publikasi add constraint publikasi_ke_check check (ke between 1 and 3);
do $$
begin
  if not exists (select 1 from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
                 where c.conrelid = 'sipintas.publikasi'::regclass and c.contype = 'p' and a.attname = 'ke') then
    alter table sipintas.publikasi drop constraint publikasi_pkey;
    alter table sipintas.publikasi add primary key (tugas_akhir_id, ke);
  end if;
end $$;

alter table sipintas.skor_tempat_publikasi add column if not exists jenis_ta text not null default 'tesis'
  references sipintas.aturan_jenis(jenis);
alter table sipintas.skor_tempat_publikasi alter column jenis_ta drop default;
do $$
begin
  if not exists (select 1 from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
                 where c.conrelid = 'sipintas.skor_tempat_publikasi'::regclass and c.contype = 'p' and a.attname = 'jenis_ta') then
    alter table sipintas.skor_tempat_publikasi drop constraint skor_tempat_publikasi_pkey;
    alter table sipintas.skor_tempat_publikasi add primary key (jenis_ta, jenis_publikasi, status_publikasi);
  end if;
end $$;

update sipintas.jenis_publikasi set urutan = urutan * 10 where urutan < 10;
insert into sipintas.jenis_publikasi values
  ('jurnal_terakreditasi', 'Jurnal nasional terakreditasi', 55)
on conflict (kode) do update set label = excluded.label, urutan = excluded.urutan;

-- Nilai tempat publikasi disertasi (form 5_Form Penilaian Publikasi)
insert into sipintas.skor_tempat_publikasi (jenis_ta, jenis_publikasi, status_publikasi, skor) values
  ('disertasi','konferensi_nasional','diterima',80),      ('disertasi','konferensi_nasional','dipublikasikan',85),
  ('disertasi','konferensi_internasional','diterima',85), ('disertasi','konferensi_internasional','dipublikasikan',90),
  ('disertasi','jurnal_nasional','diterima',85),          ('disertasi','jurnal_nasional','dipublikasikan',90),
  ('disertasi','jurnal_terakreditasi','diterima',90),     ('disertasi','jurnal_terakreditasi','dipublikasikan',95),
  ('disertasi','jurnal_internasional','diterima',95),     ('disertasi','jurnal_internasional','dipublikasikan',100)
on conflict (jenis_ta, jenis_publikasi, status_publikasi) do update set skor = excluded.skor;

create or replace function private.ujian_publikasi_aktif(p_ta uuid, p_ke smallint)
returns uuid language sql stable security definer set search_path = '' as $$
  select u.id from sipintas.ujian u
  where u.tugas_akhir_id = p_ta and u.tahap = 'publikasi' and u.ke = p_ke
    and u.status = 'dijadwalkan' and not u.dikunci
  order by u.percobaan desc limit 1
$$;

drop function if exists sipintas.simpan_publikasi(uuid, text, text, text, text, text);
create or replace function sipintas.simpan_publikasi(
  p_tugas_akhir_id uuid, p_jenis text, p_status text, p_nama_venue text,
  p_link_naskah text default null, p_link_bukti text default null,
  p_ke smallint default 1, p_judul text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_saya  uuid := private.orang_saya();
  v_jenis text := private.jenis_ta(p_tugas_akhir_id);
begin
  if v_saya is null then raise exception 'Anda belum masuk atau email tidak terdaftar.' using errcode = '42501'; end if;
  if coalesce(p_ke, 1) not between 1 and 3 or (coalesce(p_ke, 1) > 1 and v_jenis <> 'disertasi') then
    raise exception 'Nomor publikasi tidak valid.' using errcode = '22023';
  end if;
  if not (private.admin_sipintas(v_jenis)
          or exists (select 1 from sipintas.penguji g
                     where g.ujian_id = private.ujian_publikasi_aktif(p_tugas_akhir_id, coalesce(p_ke, 1)::smallint)
                       and g.orang_id = v_saya)) then
    raise exception 'Hanya admin atau penilai naskah publikasi (sebelum dikunci) yang dapat mengubah data publikasi.'
      using errcode = '42501';
  end if;
  if nullif(p_jenis, '') is not null and not exists (
       select 1 from sipintas.skor_tempat_publikasi s where s.jenis_ta = v_jenis and s.jenis_publikasi = p_jenis) then
    raise exception 'Jenis publikasi "%" tidak berlaku untuk %.', p_jenis, v_jenis using errcode = '22023';
  end if;
  insert into sipintas.publikasi (tugas_akhir_id, ke, judul, jenis_publikasi, status_publikasi, nama_venue,
                                  link_naskah, link_bukti, diubah_oleh)
  values (p_tugas_akhir_id, coalesce(p_ke, 1), nullif(btrim(p_judul), ''), nullif(p_jenis, ''), nullif(p_status, ''),
          nullif(btrim(p_nama_venue), ''), nullif(btrim(p_link_naskah), ''), nullif(btrim(p_link_bukti), ''), v_saya)
  on conflict (tugas_akhir_id, ke) do update
    set jenis_publikasi = excluded.jenis_publikasi, status_publikasi = excluded.status_publikasi,
        nama_venue  = excluded.nama_venue,
        judul       = coalesce(excluded.judul, sipintas.publikasi.judul),
        link_naskah = coalesce(excluded.link_naskah, sipintas.publikasi.link_naskah),
        link_bukti  = coalesce(excluded.link_bukti,  sipintas.publikasi.link_bukti),
        diubah_oleh = excluded.diubah_oleh;
end $$;

create or replace view sipintas.v_publikasi with (security_invoker = true) as
select p.tugas_akhir_id, p.jenis_publikasi, j.label as jenis_label, p.status_publikasi, p.nama_venue,
       p.link_naskah, p.link_bukti, s.skor as saran_skor_tempat, p.updated_at,
       p.ke, p.judul, t.jenis as jenis_ta
from sipintas.publikasi p
join sipintas.tugas_akhir t on t.id = p.tugas_akhir_id
left join sipintas.jenis_publikasi j on j.kode = p.jenis_publikasi
left join sipintas.skor_tempat_publikasi s
       on s.jenis_ta = t.jenis and s.jenis_publikasi = p.jenis_publikasi and s.status_publikasi = p.status_publikasi;

-- =====================================================================
-- 8. RUBRIK, BOBOT & SKALA HURUF DISERTASI
-- =====================================================================
alter table sipintas.rubrik add column if not exists keterangan text;   -- pemetaan CPMK/CPL lengkap

insert into sipintas.rubrik (jenis, tahap, no, kelompok, uraian, cpmk, keterangan) values
  ('disertasi','komprehensif',1,'U','Kualitas (termasuk unsur kebaruan) dan tata penulisan proposal',1,'CPMK 1/CPL a, b; CPMK 2/CPL c, d'),
  ('disertasi','komprehensif',2,'U','Penguasaan materi, yang ditunjukkan saat presentasi dan tanya-jawab',3,'CPMK 3/CPL e'),
  ('disertasi','seminar1',1,'U','Hasil Penelitian',2,'CPMK 2/CPL c, d; CPMK 3/CPL e, f'),
  ('disertasi','seminar1',2,'U','Penguasaan materi, yang ditunjukkan saat presentasi dan tanya-jawab',1,'CPMK 1/CPL a, b; CPMK 4/CPL g'),
  ('disertasi','seminar2',1,'U','Hasil Penelitian',2,'CPMK 2/CPL c, d; CPMK 3/CPL e, f'),
  ('disertasi','seminar2',2,'U','Penguasaan materi, yang ditunjukkan saat presentasi dan tanya-jawab',1,'CPMK 1/CPL a, b; CPMK 4/CPL g'),
  ('disertasi','kelayakan',1,'U','Materi Naskah Disertasi (kebaruan, orisinalitas temuan, dan signifikansi kontribusi)',1,'CPMK 1/CPL a, b'),
  ('disertasi','kelayakan',2,'U','Kemampuan penalaran',2,'CPMK 2/CPL d'),
  ('disertasi','kelayakan',3,'U','Metode Penelitian',3,'CPMK 3/CPL e, f'),
  ('disertasi','kelayakan',4,'U','Tata Tulis Naskah Disertasi',4,'CPMK 4/CPL g'),
  ('disertasi','kelayakan',5,'U','Konsistensi Uraian Naskah Disertasi',4,'CPMK 4/CPL g'),
  ('disertasi','publikasi',1,'U','Sistematika dan Kualitas Penulisan Publikasi',2,'CPMK 2/CPL c, d · bobot 25%'),
  ('disertasi','publikasi',2,'U','Media Publikasi (nilai tempat publikasi)',3,'CPMK 3/CPL e, f · bobot 25%'),
  ('disertasi','publikasi',3,'U','Keaslian Penelitian',1,'CPMK 1/CPL a, b · bobot 25%'),
  ('disertasi','publikasi',4,'U','Kontribusi terhadap kebaruan penelitian bidang kajian',4,'CPMK 4/CPL g · bobot 25%'),
  ('disertasi','tertutup',1,'U','Materi Disertasi termasuk kebaruan, orisinalitas temuan, metode penelitian, dan signifikansi kontribusi dalam ilmu',3,'CPMK 3/CPL e'),
  ('disertasi','tertutup',2,'U','Penguasaan materi, yang ditunjukkan saat presentasi dan tanya-jawab',4,'CPMK 4/CPL g'),
  ('disertasi','tertutup',3,'U','Kekuatan penalaran atau cara penyusunan argumentasi dalam pengambilan keputusan',2,'CPMK 2/CPL c, d'),
  ('disertasi','tertutup',4,'U','Tata Penulisan serta konsistensi uraian',1,'CPMK 1/CPL a, b'),
  ('disertasi','naskah_akhir',1,'U','Naskah Disertasi',2,'CPMK 2/CPL c, d; CPMK 3/CPL e'),
  ('disertasi','kinerja',1,'U','Kinerja mahasiswa selama penelitian dan penulisan disertasi',1,'CPMK 1/CPL a, b')
on conflict (jenis, tahap, no) do update
  set kelompok = excluded.kelompok, uraian = excluded.uraian, cpmk = excluded.cpmk, keterangan = excluded.keterangan;
update sipintas.rubrik set saran = 'tempat_publikasi' where jenis = 'disertasi' and tahap = 'publikasi' and no = 2;

insert into sipintas.bobot_kelompok (jenis, tahap, kelompok, nama, bobot)
select 'disertasi', t, 'U', 'Unsur penilaian', 1
from unnest(array['komprehensif','seminar1','seminar2','kelayakan','publikasi','tertutup','naskah_akhir','kinerja']) t
on conflict (jenis, tahap, kelompok) do update set nama = excluded.nama, bobot = excluded.bobot;
-- Disertasi sengaja TIDAK punya bobot_peran (panel bervariasi; nilai tahap = rata-rata penilai)
-- dan TIDAK punya bobot_tahap (tidak ada nilai akhir gabungan).

-- Skala huruf disertasi (form & rekap lama); < 50 tidak punya huruf → "-"
insert into sipintas.skala_huruf (jenis, huruf, batas_bawah) values
  ('disertasi','A',80), ('disertasi','A-',76.25), ('disertasi','A/B',72.5), ('disertasi','B+',68.75),
  ('disertasi','B',65), ('disertasi','B-',61.25), ('disertasi','B/C',57.5), ('disertasi','C+',53.75), ('disertasi','C',50)
on conflict (jenis, huruf) do update set batas_bawah = excluded.batas_bawah;

-- =====================================================================
-- 9. VIEW
-- =====================================================================

-- Nilai per ujian. Jenis dengan bobot_peran (skripsi/tesis): aturan lama, tidak berubah.
-- Jenis tanpa bobot_peran (disertasi): lengkap bila SEMUA penguji yang ditetapkan sudah final;
-- nilai = rata-rata penilai.
create or replace view sipintas.v_nilai_ujian with (security_invoker = true) as
select u.id as ujian_id, u.tugas_akhir_id, t.jenis, u.tahap, u.percobaan, u.tanggal, u.status, u.hasil,
       max(p.nilai) filter (where p.peran = 'ketua'    and p.dikunci) as nilai_ketua,
       max(p.nilai) filter (where p.peran = 'penguji1' and p.dikunci) as nilai_penguji1,
       max(p.nilai) filter (where p.peran = 'penguji2' and p.dikunci) as nilai_penguji2,
       count(p.id)  filter (where p.dikunci) as jumlah_final,
       case
         when bpn.n > 0 then
           case when count(p.id) filter (where p.dikunci) = bpn.n
                then round(sum(bp.bobot * p.nilai) filter (where p.dikunci)
                         / sum(bp.bobot) filter (where p.dikunci), 4) end
         else
           case when pg.n > 0 and count(p.id) filter (where p.dikunci and p.peran = any (pg.peran)) = pg.n
                then round(avg(p.nilai) filter (where p.dikunci and p.peran = any (pg.peran)), 4) end
       end as nilai_ujian,
       u.ke,
       pg.n as jumlah_penguji
from sipintas.ujian u
join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
cross join lateral (select count(*) as n from sipintas.bobot_peran x where x.jenis = t.jenis and x.tahap = u.tahap) bpn
cross join lateral (select count(*) as n, coalesce(array_agg(g.peran), '{}') as peran
                    from sipintas.penguji g where g.ujian_id = u.id) pg
left join sipintas.penilaian p   on p.ujian_id = u.id
left join sipintas.bobot_peran bp on bp.jenis = t.jenis and bp.tahap = u.tahap and bp.peran = p.peran
where u.status <> 'dibatalkan'
group by u.id, t.jenis, bpn.n, pg.n, pg.peran;

-- Rekap disertasi: 8 komponen, masing-masing nilai & huruf; tanpa nilai akhir gabungan
create or replace view sipintas.v_rekap_disertasi with (security_invoker = true) as
with terakhir as (
  select distinct on (v.tugas_akhir_id, v.tahap, v.ke) v.*
  from sipintas.v_nilai_ujian v
  where v.jenis = 'disertasi'
  order by v.tugas_akhir_id, v.tahap, v.ke, v.percobaan desc
),
k as (
  select x.tugas_akhir_id,
         max(x.nilai_ujian) filter (where x.tahap = 'komprehensif') as komprehensif,
         max(x.nilai_ujian) filter (where x.tahap = 'seminar1')     as seminar1,
         max(x.nilai_ujian) filter (where x.tahap = 'seminar2')     as seminar2,
         max(x.nilai_ujian) filter (where x.tahap = 'kelayakan')    as kelayakan,
         case when count(*) filter (where x.tahap = 'publikasi') > 0
               and count(*) filter (where x.tahap = 'publikasi' and x.nilai_ujian is null) = 0
              then avg(x.nilai_ujian) filter (where x.tahap = 'publikasi') end as publikasi,
         count(*) filter (where x.tahap = 'publikasi') as jumlah_publikasi,
         max(x.nilai_ujian) filter (where x.tahap = 'tertutup')     as tertutup,
         max(x.nilai_ujian) filter (where x.tahap = 'naskah_akhir') as naskah_akhir,
         max(x.nilai_ujian) filter (where x.tahap = 'kinerja')      as kinerja,
         max(x.tanggal)     filter (where x.tahap = 'tertutup')     as tanggal_tertutup
  from terakhir x group by x.tugas_akhir_id
)
select t.id as tugas_akhir_id, t.status, t.mahasiswa_id, m.nim, o.nama, t.judul_proposal, t.judul_akhir,
       (select coalesce(d.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama)
          from sipintas.pembimbing pb join core.orang po on po.id = pb.orang_id
          left join core.dosen d on d.orang_id = pb.orang_id
         where pb.tugas_akhir_id = t.id and pb.urutan = 1) as promotor,
       round(k.komprehensif, 2) as nilai_komprehensif, sipintas.huruf(k.komprehensif, 'disertasi') as huruf_komprehensif,
       round(k.seminar1, 2)     as nilai_seminar1,     sipintas.huruf(k.seminar1, 'disertasi')     as huruf_seminar1,
       round(k.seminar2, 2)     as nilai_seminar2,     sipintas.huruf(k.seminar2, 'disertasi')     as huruf_seminar2,
       round(k.kelayakan, 2)    as nilai_kelayakan,    sipintas.huruf(k.kelayakan, 'disertasi')    as huruf_kelayakan,
       round(k.publikasi, 2)    as nilai_publikasi,    sipintas.huruf(k.publikasi, 'disertasi')    as huruf_publikasi,
       round(k.tertutup, 2)     as nilai_tertutup,     sipintas.huruf(k.tertutup, 'disertasi')     as huruf_tertutup,
       round(k.naskah_akhir, 2) as nilai_naskah_akhir, sipintas.huruf(k.naskah_akhir, 'disertasi') as huruf_naskah_akhir,
       round(k.kinerja, 2)      as nilai_kinerja,      sipintas.huruf(k.kinerja, 'disertasi')      as huruf_kinerja,
       coalesce(k.jumlah_publikasi, 0) as jumlah_publikasi,
       k.tanggal_tertutup,
       (k.komprehensif is not null)::int + (k.seminar1 is not null)::int + (k.seminar2 is not null)::int
         + (k.kelayakan is not null)::int + (k.publikasi is not null)::int + (k.tertutup is not null)::int
         + (k.naskah_akhir is not null)::int + (k.kinerja is not null)::int as komponen_lengkap
from sipintas.tugas_akhir t
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o     on o.id = t.mahasiswa_id
left join k on k.tugas_akhir_id = t.id
where t.jenis = 'disertasi';

-- Kartu dashboard: + komprehensif memakai judul/link proposal, publikasi per naskah, label
create or replace view sipintas.v_kartu_ujian with (security_invoker = true) as
select u.id as ujian_id, u.tahap, u.percobaan, u.tanggal, u.jam_mulai, u.ruang, u.status as status_ujian, u.dikunci,
       t.id as tugas_akhir_id, t.jenis, t.status as status_ta,
       o.nama, m.nim,
       case when u.tahap = 'publikasi' and t.jenis = 'disertasi'
              then coalesce((select p.judul from sipintas.publikasi p where p.tugas_akhir_id = t.id and p.ke = u.ke),
                            coalesce(t.judul_akhir, t.judul_proposal))
            when u.tahap in ('proposal','komprehensif') then t.judul_proposal
            else coalesce(t.judul_akhir, t.judul_proposal) end as judul,
       case when u.tahap in ('proposal','komprehensif') then t.link_proposal
            when u.tahap = 'publikasi' then (select p.link_naskah from sipintas.publikasi p
                                             where p.tugas_akhir_id = t.id and p.ke = u.ke)
            else t.link_naskah end as link_naskah,
       (select string_agg(coalesce(d.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama), '; ' order by pb.urutan)
          from sipintas.pembimbing pb join core.orang po on po.id = pb.orang_id
          left join core.dosen d on d.orang_id = pb.orang_id
         where pb.tugas_akhir_id = t.id) as pembimbing,
       private.peran_saya_di_ujian(u.id) as peran_saya,
       (select p.dikunci from sipintas.penilaian p
         where p.ujian_id = u.id and p.peran = private.peran_saya_di_ujian(u.id)) as penilaian_saya_final,
       (select count(*) from sipintas.penilaian p where p.ujian_id = u.id and p.dikunci) as jumlah_final,
       u.ke,
       tj.label as label_tahap,
       tj.urutan as urutan_tahap,
       (select pt.label from sipintas.peran_tahap pt
         where pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = private.peran_saya_di_ujian(u.id)) as label_peran_saya,
       private.penulis_ba_saya(u.id) as penulis_ba_saya,
       (select count(*) from sipintas.penguji g where g.ujian_id = u.id) as jumlah_penguji
from sipintas.ujian u
join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o     on o.id = t.mahasiswa_id
left join sipintas.tahap_jenis tj on tj.jenis = t.jenis and tj.tahap = u.tahap;

-- Penguji: + label per tahap, tamu, komentar (komentar mengikuti RLS penilaian)
create or replace view sipintas.v_penguji with (security_invoker = true) as
select g.ujian_id, g.peran, g.orang_id, o.nama,
       coalesce(d.nama_gelar, private.gelar_tamu(g.orang_id), o.nama) as nama_gelar, d.kode_dosen, o.email,
       p.id as penilaian_id, p.nilai, p.dikunci, p.dikirim_at, p.sumber, p.catatan,
       pt.label as label_peran, pt.urutan as urutan_peran, pt.penulis_ba,
       private.is_tamu(g.orang_id) as tamu, private.instansi_tamu(g.orang_id) as instansi,
       p.komentar, p.saran, p.alasan_penolakan, p.rekomendasi_hasil
from sipintas.penguji g
join core.orang o on o.id = g.orang_id
join sipintas.ujian u on u.id = g.ujian_id
join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
left join sipintas.peran_tahap pt on pt.jenis = t.jenis and pt.tahap = u.tahap and pt.peran = g.peran
left join core.dosen d on d.orang_id = g.orang_id
left join sipintas.penilaian p on p.ujian_id = g.ujian_id and p.peran = g.peran;

-- v_ta: publikasi naskah ke-1 saja (tesis); disertasi memakai v_rekap_disertasi + ujian
create or replace view sipintas.v_ta with (security_invoker = true) as
select t.id, t.jenis, t.status, t.judul_proposal, t.judul_akhir, t.link_proposal, t.link_naskah,
       t.catatan_admin, t.sumber, t.created_at, t.updated_at,
       t.mahasiswa_id, m.nim, o.nama, o.email, m.angkatan,
       pb.orang_id as pembimbing_id, coalesce(pd.nama_gelar, private.gelar_tamu(pb.orang_id), po.nama) as pembimbing, pd.kode_dosen as pembimbing_kode,
       pr.id as proposal_id, pr.tanggal as proposal_tanggal, pr.status as proposal_status, pr.dikunci as proposal_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = pr.id and x.dikunci) as proposal_final,
       ak.id as akhir_id, ak.tanggal as akhir_tanggal, ak.status as akhir_status, ak.dikunci as akhir_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = ak.id and x.dikunci) as akhir_final,
       pu.id as publikasi_id, pu.status as publikasi_status, pu.dikunci as publikasi_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = pu.id and x.dikunci) as publikasi_final,
       pub.jenis_publikasi, pub.status_publikasi, pub.nama_venue, pub.link_naskah as link_publikasi,
       pb2.orang_id as pembimbing2_id, coalesce(pd2.nama_gelar, private.gelar_tamu(pb2.orang_id), po2.nama) as pembimbing2,
       pb3.orang_id as pembimbing3_id, coalesce(pd3.nama_gelar, private.gelar_tamu(pb3.orang_id), po3.nama) as pembimbing3,
       m.jenjang
from sipintas.tugas_akhir t
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o on o.id = t.mahasiswa_id
left join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.urutan = 1
left join core.orang po on po.id = pb.orang_id
left join core.dosen pd on pd.orang_id = pb.orang_id
left join sipintas.pembimbing pb2 on pb2.tugas_akhir_id = t.id and pb2.urutan = 2
left join core.orang po2 on po2.id = pb2.orang_id
left join core.dosen pd2 on pd2.orang_id = pb2.orang_id
left join sipintas.pembimbing pb3 on pb3.tugas_akhir_id = t.id and pb3.urutan = 3
left join core.orang po3 on po3.id = pb3.orang_id
left join core.dosen pd3 on pd3.orang_id = pb3.orang_id
left join sipintas.publikasi pub on pub.tugas_akhir_id = t.id and pub.ke = 1
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'proposal'
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) pr on true
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'akhir'
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) ak on true
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'publikasi' and u.ke = 1
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) pu on true;

-- Daftar penguji eksternal untuk admin (RLS core.tamu: admin SIPINTAS & superadmin)
create or replace view sipintas.v_tamu with (security_invoker = true) as
select g.orang_id, o.nama, coalesce(g.nama_gelar, o.nama) as nama_gelar, o.email, g.instansi, g.berlaku_sampai,
       (g.berlaku_sampai is null or g.berlaku_sampai >= current_date) as aktif
from core.tamu g join core.orang o on o.id = g.orang_id;

-- Ringkasan nilai (Riwayat → Lihat Catatan): disertasi = 8 komponen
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

  if private.jenis_ta(p_tugas_akhir_id) = 'disertasi' then
    select * into r from sipintas.v_rekap_disertasi v where v.tugas_akhir_id = p_tugas_akhir_id;
    return jsonb_build_object(
      'nilai_komprehensif', r.nilai_komprehensif, 'huruf_komprehensif', r.huruf_komprehensif,
      'nilai_seminar1',     r.nilai_seminar1,     'huruf_seminar1',     r.huruf_seminar1,
      'nilai_seminar2',     r.nilai_seminar2,     'huruf_seminar2',     r.huruf_seminar2,
      'nilai_kelayakan',    r.nilai_kelayakan,    'huruf_kelayakan',    r.huruf_kelayakan,
      'nilai_publikasi',    r.nilai_publikasi,    'huruf_publikasi',    r.huruf_publikasi,
      'nilai_tertutup',     r.nilai_tertutup,     'huruf_tertutup',     r.huruf_tertutup,
      'nilai_naskah_akhir', r.nilai_naskah_akhir, 'huruf_naskah_akhir', r.huruf_naskah_akhir,
      'nilai_kinerja',      r.nilai_kinerja,      'huruf_kinerja',      r.huruf_kinerja,
      'jumlah_publikasi',   r.jumlah_publikasi);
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

-- Profil & hak saya: + penanda tamu
create or replace function sipintas.saya()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.orang_saya() is null then null else jsonb_build_object(
    'orang_id',   o.id,
    'email',      o.email,
    'nama',       o.nama,
    'nama_gelar', coalesce(d.nama_gelar, g.nama_gelar),
    'jenis',      to_jsonb(private.jenis_saya()),
    'tamu',       'tamu' = any (private.jenis_saya()),
    'instansi',   g.instansi,
    'superadmin', private.is_superadmin(),
    'akses', jsonb_build_object(
       'skripsi',   private.level_sipintas('skripsi'),
       'tesis',     private.level_sipintas('tesis'),
       'disertasi', private.level_sipintas('disertasi'))
  ) end
  from core.orang o
  left join core.dosen d on d.orang_id = o.id
  left join core.tamu g  on g.orang_id = o.id
  where o.id = private.orang_saya()
$$;

-- =====================================================================
-- 10. RLS & GRANT
-- =====================================================================
alter table sipintas.peran       enable row level security;
alter table sipintas.peran_tahap enable row level security;
alter table sipintas.opsi_hasil  enable row level security;
alter table sipintas.rapat       enable row level security;

do $$
declare t text;
begin
  foreach t in array array['peran','peran_tahap','opsi_hasil'] loop
    execute format('drop policy if exists ref_baca on sipintas.%I', t);
    execute format('drop policy if exists ref_tulis on sipintas.%I', t);
    execute format('create policy ref_baca on sipintas.%I for select to authenticated using ((select private.orang_saya()) is not null)', t);
    execute format('create policy ref_tulis on sipintas.%I for all to authenticated using ((select private.is_superadmin())) '
                   'with check ((select private.is_superadmin()))', t);
  end loop;
end $$;

-- Rapat: dibaca yang boleh melihat TA (bukan mahasiswa? → boleh_lihat_ta mencakup mahasiswa ybs,
-- sama seperti catatan revisi); ditulis hanya lewat RPC simpan_rapat
drop policy if exists rapat_baca on sipintas.rapat;
create policy rapat_baca on sipintas.rapat for select to authenticated
  using (private.boleh_lihat_ta(private.ta_dari_ujian(ujian_id)));

grant select on sipintas.peran, sipintas.peran_tahap, sipintas.opsi_hasil, sipintas.rapat,
  sipintas.v_rekap_disertasi, sipintas.v_tamu, sipintas.v_nilai_ujian, sipintas.v_kartu_ujian,
  sipintas.v_penguji, sipintas.v_ta, sipintas.v_publikasi to authenticated;
grant insert, update, delete on sipintas.peran, sipintas.peran_tahap, sipintas.opsi_hasil to authenticated;  -- RLS: superadmin
grant all on sipintas.peran, sipintas.peran_tahap, sipintas.opsi_hasil, sipintas.rapat to service_role;

grant execute on function
  private.hanya_tamu_kedaluwarsa(uuid), private.gelar_tamu(uuid), private.instansi_tamu(uuid), private.is_tamu(uuid),
  private.penulis_ba_saya(uuid), private.ujian_publikasi_aktif(uuid, smallint)
to authenticated;

revoke execute on function
  sipintas.tambah_tamu(text, text, text, text, date),
  sipintas.kirim_nilai(uuid, jsonb, boolean, text, jsonb),
  sipintas.simpan_berita_acara(uuid, time, time, text, text, text, text),
  sipintas.simpan_rapat(uuid, text, date, time, time, text, text, text),
  sipintas.simpan_publikasi(uuid, text, text, text, text, text, smallint, text),
  sipintas.ringkasan_nilai(uuid), sipintas.saya()
from public, anon;
grant execute on function
  sipintas.tambah_tamu(text, text, text, text, date),
  sipintas.kirim_nilai(uuid, jsonb, boolean, text, jsonb),
  sipintas.simpan_berita_acara(uuid, time, time, text, text, text, text),
  sipintas.simpan_rapat(uuid, text, date, time, time, text, text, text),
  sipintas.simpan_publikasi(uuid, text, text, text, text, text, smallint, text),
  sipintas.ringkasan_nilai(uuid), sipintas.saya()
to authenticated;

-- Fungsi trigger/private baru tidak perlu dipanggil langsung oleh browser
revoke execute on function private.perpanjang_tamu_ujian(uuid) from public, anon, authenticated;
grant execute on all functions in schema sipintas, private to service_role;
