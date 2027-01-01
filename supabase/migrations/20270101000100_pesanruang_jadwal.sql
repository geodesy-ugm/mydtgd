-- =====================================================================
-- MyDTGD v2.0 - PESAN RUANG: SIMULASI JADWAL KULIAH & UJIAN (1 Jan 2027)
-- Pengganti "Matrik Ruang ... S1.S2.S3.xlsx" (simulasi jadwal Pak Sigit di Excel).
--
-- Alur (chat Calvin - Sekprodi S1, 1 Jan 2027):
--   1. Impor mata kuliah yang dibuka semester itu dari SIPORTO (sumber tunggal MK). Bawaan kelas: wajib A & B (kuota 70),
--      pilihan A (70), IUP satu kelas IUP (15). Bila MK itu sudah ada di Pembagian Beban Mengajar (SIPINTAS), jumlah kelas
--      dan dosen pengampunya diambil dari sana. Semua bisa diubah.
--   2. Atur kelas: kuota, teori/praktikum (boleh gabungan, mis. Pemrograman Komputer 2 SKS teori + 1 SKS praktikum), dosen.
--   3. Plot: tiap pertemuan mingguan (blok) ditaruh di hari x slot x ruang. Satu slot = 50 menit = 1 SKS teori;
--      1 SKS praktikum = 3 slot (satu sesi).
--   4. Simpan beberapa simulasi, pilih satu FINAL, lalu TERBITKAN sebagai agenda berulang di Pesan Ruang
--      (hanya ruang departemen; ruang SGLC tidak). Input ke SIMASTER tetap manual dari daftar yang bisa diunduh.
--   5. Simulasi UTS/UAS: satu MK (semua kelasnya) per sesi ujian, lalu diterbitkan juga ke Pesan Ruang.
--
-- Aturan (sama dengan pesanruang/js/jadwal-aturan.js; ubah keduanya bersama-sama):
--   bentrok   : dosen, mahasiswa (angkatan + kelas), ruang, kapasitas (teori), jam tutup/jeda siang, jatah ruang luar.
--   perhatian : dua MK pilihan seangkatan bersamaan, kapasitas praktikum, teori di lab / praktikum di kelas, tahun pertama di luar SGLC.
--   Simulasi hanya bisa difinalkan dan diterbitkan bila tidak ada bentrok yang belum "dibolehkan" (jd_izin, dengan alasan).
--
-- Akses: aplikasi core 'jadwal' (akses dasar kosong). Superadmin otomatis; admin: sigitm@ & geodesi@. Admin Pesan Ruang TIDAK ikut.
--   Menambah pengelola lain: Pengguna & Akses -> orangnya -> Simulasi Jadwal -> Admin. Level pengguna/pemantau = hanya melihat.
--   Semua tabel RLS tanpa grant; baca & tulis lewat RPC pesanruang.jd_*. Tidak perlu mengubah Exposed schemas.
--
-- Jalankan SETELAH 20261206000200_pesanruang_multi_ruang.sql dan 20261123000800_siporto_semester.sql.
--   20261230000300_beban_mengajar.sql disarankan sudah dijalankan (bila belum, impor tetap jalan tanpa isian dosen dari matriks).
-- Aman dijalankan ulang. Uji: supabase/tests/34_uji_jadwal.sql (db_jadwal.sh).
-- =====================================================================

do $$
begin
  if to_regclass('siporto.mata_kuliah') is null or to_regprocedure('private.sp_label_semester(text)') is null then
    raise exception 'Jalankan dahulu migrasi SIPORTO (20261123000600 sampai 20261123000800).';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'pesanruang' and table_name = 'pesanan' and column_name = 'grup_id') then
    raise exception 'Jalankan dahulu 20261206000200_pesanruang_multi_ruang.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------- 1. aplikasi & akses
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('jadwal', 'Simulasi Jadwal', './pesanruang/jadwal.html', '{}')
on conflict (id) do nothing;

insert into core.akses (orang_id, aplikasi_id, level, catatan)
select o.id, 'jadwal', 'admin', 'Pengelola simulasi jadwal kuliah & ujian (keputusan 1 Jan 2027)'
from core.orang o where o.email in ('sigitm@ugm.ac.id', 'geodesi@ugm.ac.id')
on conflict (orang_id, aplikasi_id) do nothing;

-- ---------------------------------------------------------------- 2. tabel
create table if not exists pesanruang.jd_semester (
  kode            text primary key check (kode ~ '^(19|20)[0-9]{2}-[12]$'),
  kuliah_mulai    date not null,
  kuliah_selesai  date not null,
  uts_mulai       date not null,
  uts_selesai     date not null,
  uas_mulai       date not null,
  uas_selesai     date not null,
  libur           jsonb not null default '[]' check (jsonb_typeof(libur) = 'array'),
  sabtu           boolean not null default false,
  slot_tutup      smallint[] not null default '{506}',
  bawaan          jsonb not null default '{"S1W":[2,70],"S1P":[1,70],"IUP":[1,15],"S2":[1,40],"MBR":[1,15],"S3":[1,15]}',
  diubah_oleh     uuid references core.orang(id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint jd_semester_urut_cek check (kuliah_selesai >= kuliah_mulai and uts_selesai >= uts_mulai and uas_selesai >= uas_mulai
    and uts_mulai > kuliah_mulai and uts_selesai < kuliah_selesai and uas_mulai > kuliah_selesai and uas_selesai < kuliah_mulai + 300)
);
comment on table pesanruang.jd_semester is 'Semester yang dijadwalkan + kalendernya. Kode sama dengan SIPORTO: 2026-2 = Genap 2026/2027.';
comment on column pesanruang.jd_semester.libur is 'Tanggal tanpa kuliah/ujian: [{"t":"2027-03-08","k":"Nyepi"}]. Diisi dari kalender libur nasional + tambahan admin.';
comment on column pesanruang.jd_semester.slot_tutup is 'Slot yang tidak dipakai: hari x 100 + slot. 506 = Jumat slot 6 (11.30-12.20, salat Jumat).';
comment on column pesanruang.jd_semester.bawaan is 'Bawaan [jumlah kelas, kuota] saat impor: S1W = S1 wajib, S1P = S1 pilihan, IUP, S2, MBR, S3.';

create table if not exists pesanruang.jd_mk (
  id             uuid primary key default gen_random_uuid(),
  semester       text not null references pesanruang.jd_semester(kode) on update cascade on delete cascade,
  program        text not null check (program in ('S1','IUP','S2','MBR','S3')),
  mk_id          uuid not null references siporto.mata_kuliah(id),
  semester_ke    smallint check (semester_ke between 1 and 14),
  sifat          text not null default 'W' check (sifat in ('W','PW','P','U')),
  sks_teori      smallint not null default 2 check (sks_teori between 0 and 12),
  sks_praktikum  smallint not null default 0 check (sks_praktikum between 0 and 6),
  ujian          boolean not null default true,
  catatan        text check (length(catatan) <= 500),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (semester, program, mk_id),
  check (sks_teori + sks_praktikum > 0)
);
create index if not exists jd_mk_mk_idx on pesanruang.jd_mk (mk_id);
comment on table pesanruang.jd_mk is 'MK yang dijadwalkan pada satu semester. Nama & kode dibaca dari SIPORTO, tidak disalin. semester_ke = angkatan pengambilnya (mahasiswa semester ke-).';

create table if not exists pesanruang.jd_kelas (
  id          uuid primary key default gen_random_uuid(),
  jd_mk       uuid not null references pesanruang.jd_mk(id) on delete cascade,
  jenis       text not null check (jenis in ('teori','praktikum')),
  label       text not null check (label ~ '^[A-Z0-9]{1,5}$'),
  kuota       smallint not null check (kuota between 1 and 1000),
  pola        smallint[] not null check (cardinality(pola) between 1 and 6 and 1 <= all (pola) and 6 >= all (pola)),
  peserta     text[] check (peserta is null or cardinality(peserta) between 1 and 10),
  dosen_luar  text check (length(dosen_luar) <= 80),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (jd_mk, jenis, label)
);
comment on column pesanruang.jd_kelas.pola is 'Lama tiap pertemuan dalam seminggu, dalam slot 50 menit. 3 SKS teori bawaan {2,1}; praktikum {3}.';
comment on column pesanruang.jd_kelas.peserta is 'Label kelas mahasiswa yang ikut (mis. {A}). Kosong = otomatis: menurut label; satu-satunya kelas atau label tambahan (3C) = semua.';

create table if not exists pesanruang.jd_pengampu (
  kelas_id  uuid not null references pesanruang.jd_kelas(id) on delete cascade,
  orang_id  uuid not null references core.orang(id),
  urutan    smallint not null default 1,
  primary key (kelas_id, orang_id)
);
create index if not exists jd_pengampu_orang_idx on pesanruang.jd_pengampu (orang_id);

create table if not exists pesanruang.jd_ruang (
  id          uuid primary key default gen_random_uuid(),
  semester    text not null references pesanruang.jd_semester(kode) on update cascade on delete cascade,
  nama        text not null check (btrim(nama) <> '' and length(nama) <= 60),
  gedung      text not null default 'SGLC' check (btrim(gedung) <> '' and length(gedung) <= 40),
  kapasitas   int check (kapasitas between 1 and 5000),
  jatah       smallint[] not null default '{}',
  bebas       boolean not null default false,
  catatan     text check (length(catatan) <= 300),
  urutan      smallint not null default 50,
  updated_at  timestamptz not null default now()
);
create unique index if not exists jd_ruang_uq on pesanruang.jd_ruang (semester, lower(gedung), lower(nama));
comment on table pesanruang.jd_ruang is 'Ruang di luar departemen (SGLC dll.) per semester. Tidak diterbitkan ke Pesan Ruang. Ruang departemen = pesanruang.ruang.';
comment on column pesanruang.jd_ruang.jatah is 'Waktu yang dijatah fakultas: hari x 10 + sesi (21 = Selasa sesi 1). Kosong = semua waktu.';
comment on column pesanruang.jd_ruang.bebas is 'Boleh dipakai bersamaan (ruang belum ditentukan, lapangan).';

create table if not exists pesanruang.jd_simulasi (
  id           uuid primary key default gen_random_uuid(),
  semester     text not null references pesanruang.jd_semester(kode) on update cascade on delete cascade,
  jenis        text not null check (jenis in ('kuliah','uts','uas')),
  nama         text not null check (btrim(nama) <> '' and length(nama) <= 80),
  catatan      text check (length(catatan) <= 1000),
  pengaturan   jsonb not null default '{}' check (jsonb_typeof(pengaturan) = 'object'),
  final        boolean not null default false,
  final_at     timestamptz,
  final_oleh   uuid references core.orang(id) on delete set null,
  terbit_at    timestamptz,
  terbit_oleh  uuid references core.orang(id) on delete set null,
  versi        int not null default 1,
  dibuat_oleh  uuid references core.orang(id) on delete set null,
  diubah_oleh  uuid references core.orang(id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create unique index if not exists jd_simulasi_nama_uq on pesanruang.jd_simulasi (semester, jenis, lower(nama));
create unique index if not exists jd_simulasi_final_uq on pesanruang.jd_simulasi (semester, jenis) where final;
comment on column pesanruang.jd_simulasi.pengaturan is 'Ujian: {"sesi":[["07:15","09:15"],...],"maks":2,"isi":100,"sabtu":false}. isi = persen kapasitas ruang yang dipakai saat ujian.';

create table if not exists pesanruang.jd_posisi (
  simulasi_id  uuid not null references pesanruang.jd_simulasi(id) on delete cascade,
  kelas_id     uuid not null references pesanruang.jd_kelas(id) on delete cascade,
  ke           smallint not null check (ke between 1 and 6),
  hari         smallint not null check (hari between 1 and 6),
  slot         smallint not null check (slot between 1 and 12),
  ruang        text references pesanruang.ruang(kode) on update cascade on delete set null,
  ruang_luar   uuid references pesanruang.jd_ruang(id) on delete set null,
  arah         text references pesanruang.ruang(kode) on update cascade on delete set null,
  kunci        boolean not null default false,
  primary key (simulasi_id, kelas_id, ke),
  check (ruang is null or ruang_luar is null)
);
create index if not exists jd_posisi_kelas_idx on pesanruang.jd_posisi (kelas_id);
comment on column pesanruang.jd_posisi.arah is 'Ruang pengarahan praktikum: dipakai pada slot pertama blok, bersamaan dengan laboratorium/lapangan.';

create table if not exists pesanruang.jd_ujian (
  simulasi_id  uuid not null references pesanruang.jd_simulasi(id) on delete cascade,
  jd_mk        uuid not null references pesanruang.jd_mk(id) on delete cascade,
  tanggal      date not null,
  sesi         smallint not null check (sesi between 1 and 8),
  ruang        text[] not null default '{}',
  ruang_luar   uuid[] not null default '{}',
  kunci        boolean not null default false,
  primary key (simulasi_id, jd_mk)
);
comment on table pesanruang.jd_ujian is 'Posisi ujian: satu MK (semua kelas teorinya serentak) pada satu tanggal & sesi, di satu atau beberapa ruang.';

create table if not exists pesanruang.jd_izin (
  simulasi_id  uuid not null references pesanruang.jd_simulasi(id) on delete cascade,
  kunci        text not null check (length(kunci) <= 300),
  alasan       text not null check (btrim(alasan) <> '' and length(alasan) <= 200),
  oleh         uuid references core.orang(id) on delete set null,
  created_at   timestamptz not null default now(),
  primary key (simulasi_id, kunci)
);
comment on table pesanruang.jd_izin is 'Bentrok yang sengaja dibolehkan beserta alasannya (mis. dosen mengajar bergantian). Bentrok ruang tidak bisa dibolehkan.';

-- Jejak terbit: agenda Pesan Ruang mana yang berasal dari simulasi, dan isi aslinya (cap) untuk mengenali perubahan manual.
alter table pesanruang.pesanan add column if not exists jd_kunci text;
alter table pesanruang.pesanan add column if not exists jd_cap text;
alter table pesanruang.seri    add column if not exists jd_kunci text;
create index if not exists pesanan_jd_idx on pesanruang.pesanan (jd_kunci, tanggal) where jd_kunci is not null;
create unique index if not exists seri_jd_uq on pesanruang.seri (jd_kunci) where jd_kunci is not null;
alter table pesanruang.pesanan drop constraint if exists pesanan_sumber_check;
alter table pesanruang.pesanan add constraint pesanan_sumber_check check (sumber in ('v2','impor','jadwal'));
comment on column pesanruang.pesanan.jd_kunci is 'Terbit dari Simulasi Jadwal: K|semester|kelas|pertemuan|R atau P (pengarahan); U|semester|uts atau uas|MK|ruang.';

create table if not exists pesanruang.jd_terbit (
  kunci    text not null,
  tanggal  date not null,
  cap      text not null,
  at       timestamptz not null default now(),
  primary key (kunci, tanggal)
);
comment on table pesanruang.jd_terbit is 'Agenda yang pernah diterbitkan. Dipakai agar terbit ulang tidak mengembalikan pertemuan yang sengaja dihapus di Pesan Ruang.';

do $$
declare t text;
begin
  foreach t in array array['jd_semester','jd_mk','jd_kelas','jd_pengampu','jd_ruang','jd_simulasi','jd_posisi','jd_ujian','jd_izin','jd_terbit'] loop
    execute format('alter table pesanruang.%I enable row level security', t);
    execute format('revoke all on pesanruang.%I from public, anon, authenticated', t);
  end loop;
  foreach t in array array['jd_semester','jd_mk','jd_kelas','jd_ruang'] loop
    execute format('drop trigger if exists trg_upd on pesanruang.%I', t);
    execute format('create trigger trg_upd before update on pesanruang.%I for each row execute function private.set_updated_at()', t);
  end loop;
end $$;
-- Audit untuk hal yang menentukan (bukan tiap geseran blok): semester, MK, kelas, simulasi (buat/hapus/final/terbit), izin bentrok.
drop trigger if exists trg_audit on pesanruang.jd_semester;
create trigger trg_audit after insert or update or delete on pesanruang.jd_semester for each row execute function private.catat_audit('kode');
drop trigger if exists trg_audit on pesanruang.jd_mk;
create trigger trg_audit after insert or update or delete on pesanruang.jd_mk for each row execute function private.catat_audit();
drop trigger if exists trg_audit on pesanruang.jd_kelas;
create trigger trg_audit after insert or update or delete on pesanruang.jd_kelas for each row execute function private.catat_audit();
drop trigger if exists trg_audit on pesanruang.jd_izin;
create trigger trg_audit after insert or delete on pesanruang.jd_izin for each row execute function private.catat_audit('kunci');
drop trigger if exists trg_audit on pesanruang.jd_simulasi;
create trigger trg_audit after insert or delete on pesanruang.jd_simulasi for each row execute function private.catat_audit();
drop trigger if exists trg_audit_final on pesanruang.jd_simulasi;
create trigger trg_audit_final after update of final, terbit_at on pesanruang.jd_simulasi for each row
  when (old.final is distinct from new.final or old.terbit_at is distinct from new.terbit_at) execute function private.catat_audit();

-- ---------------------------------------------------------------- 3. fungsi bantu
-- Satu-satunya pintu akses. Mengembalikan id orang.
create or replace function private.jd_cek(p_ubah boolean default true)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v_lvl text := private.level_akses('jadwal'); v_id uuid := private.orang_saya();
begin
  if v_id is null or v_lvl is null then
    raise exception 'Simulasi Jadwal hanya untuk pengelola jadwal. Akses diatur superadmin di Pengguna & Akses.' using errcode = '42501';
  end if;
  if p_ubah and v_lvl not in ('admin','superadmin') then
    raise exception 'Akun Anda hanya dapat melihat simulasi jadwal.' using errcode = '42501';
  end if;
  return v_id;
end $$;

-- Jam slot (satu-satunya tempat). Halaman membacanya dari jd_data.
create or replace function private.jd_slot()
returns table (no smallint, mulai time, selesai time) language sql immutable set search_path = '' as $$
  select v.no::smallint, v.mulai::time, v.selesai::time from (values
    (1,'07:15','08:05'), (2,'08:05','08:55'), (3,'09:00','09:50'), (4,'09:50','10:40'), (5,'10:40','11:30'), (6,'11:30','12:20'),
    (7,'13:00','13:50'), (8,'13:50','14:40'), (9,'14:40','15:30'), (10,'15:35','16:25'), (11,'16:25','17:15'), (12,'17:15','18:05')) v(no, mulai, selesai)
$$;

-- Pembagian pertemuan bawaan. Teori 3 SKS = 2 + 1 (kebiasaan jadwal DTGD), 4 SKS = 2 + 2; praktikum 1 SKS = satu sesi (3 slot).
create or replace function private.jd_pola(p_jenis text, p_sks int)
returns smallint[] language sql immutable set search_path = '' as $$
  select case
    when p_jenis = 'praktikum' then array_fill(3::smallint, array[least(greatest(p_sks, 1), 6)])
    when p_sks <= 2 then array[greatest(p_sks, 1)]::smallint[]
    when p_sks = 3 then '{2,1}'::smallint[]
    when p_sks = 4 then '{2,2}'::smallint[]
    else array(select least(3, p_sks - 3 * i)::smallint from generate_series(0, ceil(p_sks / 3.0)::int - 1) i) end
$$;

-- SKS praktikum bawaan: pengaturan terakhir MK itu; lalu "Praktikum ..." = seluruhnya praktikum; lalu dua MK gabungan yang sudah diketahui.
create or replace function private.jd_praktikum(p_mk uuid, p_nama text, p_sks int)
returns int language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select m.sks_praktikum::int from pesanruang.jd_mk m where m.mk_id = p_mk order by m.semester desc, m.updated_at desc limit 1),
    case when p_nama ~* '^praktikum\M' then p_sks
         when p_sks = 3 and lower(p_nama) in ('pemrograman komputer', 'visualisasi kartografis') then 1
         else 0 end)
$$;

-- Semester kurikulum bawaan: kolom semester SIPORTO; bila kosong (MK pilihan) dibaca dari kodenya (TKGD262603 -> 6, TKD214711 -> 7).
create or replace function private.jd_ke(p_semester smallint, p_kode text)
returns int language sql immutable set search_path = '' as $$
  select coalesce(p_semester::int, substring(p_kode from '^TKGD262([1-8])[0-9]{2}$')::int, substring(p_kode from '^TKD21[1-4]([1-8])[0-9]{2}$')::int)
$$;

-- Nama kelas seperti di agenda Pak Sigit: "4A Sistem Informasi Geografis", "2IUP Fisika II", "Metodologi Penelitian S2".
create or replace function private.jd_judul(p_program text, p_ke int, p_label text, p_jenis text, p_nama text, p_banyak boolean)
returns text language sql immutable set search_path = '' as $$
  select case when p_program in ('S1','IUP') then coalesce(p_ke::text, '') || p_label || ' ' else '' end
      || case when p_jenis = 'praktikum' and p_nama !~* '^praktikum\M' then 'Praktikum ' else '' end || p_nama
      || case p_program when 'S2' then ' S2' when 'MBR' then ' S2 MBR' when 'S3' then ' S3' else '' end
      || case when p_program not in ('S1','IUP') and p_banyak then ' (' || p_label || ')' else '' end
$$;

create or replace function private.jd_kode_dosen(p_orang uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(d.kode_dosen, ''), split_part(o.nama, ' ', 1)) from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = p_orang
$$;

-- Masa kuliah bawaan: Sistem Asisten (masa perkuliahan periode itu) bila ada, selain itu kalender akademik UGM 2026/2027.
create or replace function private.jd_kalender(p_kode text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare a int := left(p_kode, 4)::int; v_genap boolean := right(p_kode, 1) = '2'; m date; s date; v_senin date; v_uas date;
begin
  begin
    select p.kuliah_mulai, p.kuliah_selesai into m, s from sistemasisten.periode p
    where p.nama = case when v_genap then 'Genap ' else 'Gasal ' end || lpad((a % 100)::text, 2, '0') || '/' || lpad(((a + 1) % 100)::text, 2, '0');
  exception when undefined_table or undefined_column or invalid_schema_name then m := null;
  end;
  m := coalesce(m, case when v_genap then make_date(a + 1, 2, 8) else make_date(a, 8, 18) end);
  s := coalesce(s, case when v_genap then make_date(a + 1, 6, 4) else make_date(a, 12, 4) end);
  v_senin := date_trunc('week', m)::date;
  v_uas := date_trunc('week', s)::date + 7;
  return jsonb_build_object('kuliah_mulai', m, 'kuliah_selesai', s, 'uts_mulai', v_senin + 49, 'uts_selesai', v_senin + 60,
                            'uas_mulai', v_uas, 'uas_selesai', v_uas + 11);
end $$;

-- Semester harus ada. Dikunci bersama (share) selama transaksi; jd_terbitkan menguncinya penuh, jadi kelas tidak berubah di tengah terbit.
create or replace function private.jd_cek_semester(p_kode text)
returns pesanruang.jd_semester language plpgsql volatile security definer set search_path = '' as $$
declare c pesanruang.jd_semester;
begin
  select * into c from pesanruang.jd_semester where kode = p_kode for share;
  if not found then raise exception 'Semester % belum disiapkan di Simulasi Jadwal.', coalesce(p_kode, '-') using errcode = 'P0002'; end if;
  return c;
end $$;

-- Simulasi yang boleh diubah (dikunci baris; belum final; versi cocok bila diberikan).
create or replace function private.jd_cek_simulasi(p_id uuid, p_versi int, p_jenis text[])
returns pesanruang.jd_simulasi language plpgsql volatile security definer set search_path = '' as $$
declare s pesanruang.jd_simulasi;
begin
  select * into s from pesanruang.jd_simulasi where id = p_id for update;
  if not found then raise exception 'Simulasi tidak ditemukan (mungkin sudah dihapus). Muat ulang halaman.' using errcode = 'P0002'; end if;
  if not s.jenis = any (p_jenis) then raise exception 'Jenis simulasi tidak sesuai.' using errcode = '22023'; end if;
  if s.final then raise exception 'Simulasi "%" sudah final. Buka kembali dahulu untuk mengubah.', s.nama using errcode = '55000'; end if;
  if p_versi is not null and p_versi <> s.versi then
    raise exception 'Simulasi "%" baru saja diubah%. Muat ulang agar perubahan tidak saling menimpa.', s.nama,
      coalesce(' oleh ' || (select o.nama from core.orang o where o.id = s.diubah_oleh), '') using errcode = '40001';
  end if;
  return s;
end $$;

-- ---------------------------------------------------------------- 4. pemeriksaan (sama dengan jadwal-aturan.js)
create or replace function private.jd_blok(p_sim uuid)
returns table (b text, kelas uuid, hari smallint, slot smallint, lama smallint, ruang text, ruang_luar uuid, arah text, jenis text, kuota int,
               program text, ke smallint, sifat text, mk uuid, kel text[], judul text)
language sql stable security definer set search_path = '' as $$
  with k as (
    select x.*, m.program, m.semester_ke, m.sifat, c.nama as nama_mk, count(*) over (partition by x.jd_mk, x.jenis) as n
    from pesanruang.jd_simulasi s join pesanruang.jd_mk m on m.semester = s.semester join siporto.mata_kuliah c on c.id = m.mk_id
    join pesanruang.jd_kelas x on x.jd_mk = m.id where s.id = p_sim
  ), dasar as (select distinct k.program, coalesce(k.semester_ke, 0) as ke, k.label from k where k.jenis = 'teori' and k.n >= 2)
  select k.id::text || ':' || p.ke, k.id, p.hari, p.slot, k.pola[p.ke], p.ruang, p.ruang_luar, p.arah, k.jenis, k.kuota::int, k.program, k.semester_ke, k.sifat, k.jd_mk,
         case when k.peserta is not null then k.peserta when k.n = 1 then null
              when exists (select 1 from dasar d where d.program = k.program and d.ke = coalesce(k.semester_ke, 0) and d.label = k.label) then array[k.label] end,
         private.jd_judul(k.program, k.semester_ke, k.label, k.jenis, k.nama_mk, k.n > 1)
  from pesanruang.jd_posisi p join k on k.id = p.kelas_id where p.simulasi_id = p_sim and p.ke <= cardinality(k.pola)
$$;

-- Daftar masalah satu simulasi kuliah: kunci (sama dengan halaman), jenis, keras, blok a & b.
create or replace function private.jd_periksa(p_sim uuid)
returns table (kunci text, jenis text, keras boolean, a text, b text)
language sql stable security definer set search_path = '' as $$
  with x as materialized (select * from private.jd_blok(p_sim)),
  c as (select t.* from pesanruang.jd_simulasi s join pesanruang.jd_semester t on t.kode = s.semester where s.id = p_sim),
  r as (select x.b, x.hari, x.slot, x.lama, x.jenis, x.kuota, x.program, x.ke, 'D:' || q.kode as rk, q.kapasitas, q.kelompok, null::smallint[] as jatah, false as luar
        from x join pesanruang.ruang q on q.kode = x.ruang
        union all
        select x.b, x.hari, x.slot, x.lama, x.jenis, x.kuota, x.program, x.ke, 'L:' || q.id, q.kapasitas, 'luar', nullif(q.jatah, '{}'), true
        from x join pesanruang.jd_ruang q on q.id = x.ruang_luar),
  pakai as (select x.b, x.hari, 'D:' || x.ruang as rk, x.slot as s, x.slot + x.lama as e from x join pesanruang.ruang q on q.kode = x.ruang and q.cek_bentrok
            union all select x.b, x.hari, 'L:' || x.ruang_luar, x.slot, x.slot + x.lama from x join pesanruang.jd_ruang q on q.id = x.ruang_luar and not q.bebas
            union all select x.b, x.hari, 'D:' || x.arah, x.slot, x.slot + 1 from x join pesanruang.ruang q on q.kode = x.arah and q.cek_bentrok),
  p as (select u.b as a, v.b as b, u.kelas as ka, v.kelas as kb, u.mk as ma, v.mk as mb, u.jenis as ja, v.jenis as jb, u.sifat as sa, v.sifat as sb,
               (u.program = v.program and coalesce(u.ke, 0) = coalesce(v.ke, 0)) as seangkatan, u.kel as la, v.kel as lb
        from x u join x v on v.hari = u.hari and u.b collate "C" < v.b collate "C" and u.slot < v.slot + v.lama and v.slot < u.slot + u.lama)
  select 'jam|' || x.b, 'jam', true, x.b, null from x, c
    where x.slot + x.lama - 1 > 12 or (x.slot <= 6 and x.slot + x.lama - 1 > 6)
       or exists (select 1 from generate_series(x.slot::int, x.slot + x.lama - 1) g where (x.hari * 100 + g)::smallint = any (c.slot_tutup))
  union all
  select 'tanparuang|' || x.b, 'tanparuang', false, x.b, null from x where x.ruang is null and x.ruang_luar is null
  union all
  select 'jatah|' || r.b, 'jatah', true, r.b, null from r where r.jatah is not null
     and exists (select 1 from generate_series(r.slot::int, least(r.slot + r.lama - 1, 12)) g where not (r.hari * 10 + ceil(g / 3.0))::smallint = any (r.jatah))
  union all
  select 'kapasitas|' || r.b || '|' || r.rk, 'kapasitas', r.jenis = 'teori', r.b, null from r where r.kapasitas is not null and r.kuota > r.kapasitas
  union all
  select 'jenisruang|' || r.b, 'jenisruang', false, r.b, null from r
    where (r.jenis = 'praktikum' and r.kelompok in ('kuliah','sidang')) or (r.jenis = 'teori' and r.kelompok = 'lab')
  union all
  select 'sglc|' || r.b, 'sglc', false, r.b, null from r where r.jenis = 'teori' and r.program = 'S1' and r.ke <= 2 and not r.luar
  union all
  select 'dosen|' || p.a || '|' || p.b, 'dosen', true, p.a, p.b from p
    where exists (select 1 from pesanruang.jd_pengampu g join pesanruang.jd_pengampu h on h.orang_id = g.orang_id where g.kelas_id = p.ka and h.kelas_id = p.kb)
  union all
  select case when q.bebas then 'pilihan|' else 'mahasiswa|' end || q.a || '|' || q.b, case when q.bebas then 'pilihan' else 'mahasiswa' end, not q.bebas, q.a, q.b
  from (select p.*, (p.ma <> p.mb and ((p.sa in ('P','PW') and p.sb in ('P','PW')) or (p.sa = 'U' and p.sb = 'U'))) as bebas
        from p where p.seangkatan and not (p.ma = p.mb and p.ja = p.jb and p.ka <> p.kb) and (p.la is null or p.lb is null or p.la && p.lb)) q
  union all
  select distinct 'ruang|' || u.rk || '|' || u.b || '|' || v.b, 'ruang', true, u.b, v.b
  from pakai u join pakai v on v.hari = u.hari and v.rk = u.rk and u.b collate "C" < v.b collate "C" and u.s < v.e and v.s < u.e
$$;

-- Pengaturan ujian: bawaan 3 sesi, maksimal 2 ujian sehari per angkatan.
create or replace function private.jd_atur_ujian(p jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select '{"sesi":[["07:15","09:15"],["09:30","11:30"],["13:00","15:00"]],"maks":2,"isi":100,"sabtu":false}'::jsonb || coalesce(p, '{}')
$$;

create or replace function private.jd_periksa_ujian(p_sim uuid)
returns table (kunci text, jenis text, keras boolean, a text, b text)
language sql stable security definer set search_path = '' as $$
  with s as (select q.*, private.jd_atur_ujian(q.pengaturan) as atur from pesanruang.jd_simulasi q where q.id = p_sim),
  c as (select t.*, case when s.jenis = 'uts' then t.uts_mulai else t.uas_mulai end as dari, case when s.jenis = 'uts' then t.uts_selesai else t.uas_selesai end as sampai
        from s join pesanruang.jd_semester t on t.kode = s.semester),
  u as materialized (
    select j.jd_mk, j.tanggal, j.sesi, m.program, coalesce(m.semester_ke, 0) as ke, k.kuota,
           (select coalesce(array_agg('D:' || z), '{}') from unnest(j.ruang) z) || (select coalesce(array_agg('L:' || z), '{}') from unnest(j.ruang_luar) z) as rk,
           k.ids
    from s join pesanruang.jd_ujian j on j.simulasi_id = s.id join pesanruang.jd_mk m on m.id = j.jd_mk and m.ujian
    join lateral (select sum(x.kuota)::int as kuota, array_agg(x.id) as ids from pesanruang.jd_kelas x where x.jd_mk = m.id and x.jenis = 'teori') k on k.kuota is not null),
  daya as (select u.jd_mk, bool_or(d.kapasitas is null) as bebas, sum(floor(d.kapasitas * (s.atur ->> 'isi')::numeric / 100)) as n
           from s, u cross join lateral unnest(u.rk) z
           left join lateral (select q.kapasitas from pesanruang.ruang q where 'D:' || q.kode = z union all select q.kapasitas from pesanruang.jd_ruang q where 'L:' || q.id = z) d on true
           group by u.jd_mk),
  p as (select x.jd_mk as a, y.jd_mk as b, x.rk as ra, y.rk as rb, x.ids as ia, y.ids as ib, (x.program = y.program and x.ke = y.ke) as seangkatan
        from u x join u y on y.tanggal = x.tanggal and y.sesi = x.sesi and x.jd_mk < y.jd_mk)
  select 'libur|' || u.jd_mk, 'libur', true, u.jd_mk::text, null from u, c, s
    where u.tanggal not between c.dari and c.sampai or extract(isodow from u.tanggal) = 7 or (extract(isodow from u.tanggal) = 6 and not (s.atur ->> 'sabtu')::boolean)
       or exists (select 1 from jsonb_array_elements(c.libur) l where (l ->> 't')::date = u.tanggal) or u.sesi > jsonb_array_length(s.atur -> 'sesi')
  union all
  select 'tanparuang|' || u.jd_mk, 'tanparuang', false, u.jd_mk::text, null from u where cardinality(u.rk) = 0
  union all
  select 'kapasitas|' || u.jd_mk, 'kapasitas', true, u.jd_mk::text, null from u join daya d on d.jd_mk = u.jd_mk where not d.bebas and d.n < u.kuota
  union all
  select 'mahasiswa|' || p.a || '|' || p.b, 'mahasiswa', true, p.a::text, p.b::text from p where p.seangkatan
  union all
  select 'ruang|' || z || '|' || p.a || '|' || p.b, 'ruang', true, p.a::text, p.b::text from p cross join lateral unnest(p.ra) z
    where z = any (p.rb) and not exists (select 1 from pesanruang.jd_ruang q where 'L:' || q.id = z and q.bebas) and not exists (select 1 from pesanruang.ruang q where 'D:' || q.kode = z and not q.cek_bentrok)
  union all
  select 'dosen|' || p.a || '|' || p.b, 'dosen', false, p.a::text, p.b::text from p
    where exists (select 1 from pesanruang.jd_pengampu g join pesanruang.jd_pengampu h on h.orang_id = g.orang_id where g.kelas_id = any (p.ia) and h.kelas_id = any (p.ib))
  union all
  select 'padat|' || u.jd_mk || '|' || u.program || '|' || u.ke || '|' || u.tanggal, 'padat', false, u.jd_mk::text, null
  from (select u.*, count(*) over (partition by u.program, u.ke, u.tanggal) as n from u) u, s where u.n > (s.atur ->> 'maks')::int
$$;

-- Bentrok yang masih menghalangi final/terbit.
create or replace function private.jd_penghalang(p_sim uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('kunci', m.kunci, 'jenis', m.jenis)), '[]')
  from pesanruang.jd_simulasi s cross join lateral (
    select * from private.jd_periksa(s.id) where s.jenis = 'kuliah' union all select * from private.jd_periksa_ujian(s.id) where s.jenis <> 'kuliah') m
  where s.id = p_sim and m.keras and not exists (select 1 from pesanruang.jd_izin i where i.simulasi_id = s.id and i.kunci = m.kunci)
$$;

-- ---------------------------------------------------------------- 5. RPC baca
create or replace function pesanruang.jd_data(p_semester text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(false); v_lvl text := private.level_akses('jadwal'); c pesanruang.jd_semester; v_aktif text; v_usul text;
begin
  select * into c from pesanruang.jd_semester s order by (s.kode = p_semester) desc nulls last, s.kode desc limit 1;
  select g.semester_aktif into v_aktif from siporto.pengaturan g where g.id;
  v_aktif := coalesce(v_aktif, private.sp_semester_tanggal(private.pr_hari_ini()));
  -- semester berikutnya setelah semester aktif SIPORTO (jadwal disusun sebelum semester berjalan)
  v_usul := case when right(v_aktif, 1) = '1' then left(v_aktif, 4) || '-2' else (left(v_aktif, 4)::int + 1)::text || '-1' end;
  return jsonb_build_object(
    'saya', jsonb_build_object('nama', (select o.nama from core.orang o where o.id = v_saya), 'email', private.email_saya(), 'level', v_lvl, 'ubah', v_lvl in ('admin','superadmin'),
                               'superadmin', v_lvl = 'superadmin'),
    'hari_ini', private.pr_hari_ini(),
    'slot', (select jsonb_agg(jsonb_build_object('no', t.no, 'mulai', to_char(t.mulai, 'HH24:MI'), 'selesai', to_char(t.selesai, 'HH24:MI')) order by t.no) from private.jd_slot() t),
    'semester_siporto', v_aktif,
    'usulan', jsonb_build_object('kode', v_usul, 'label', private.sp_label_semester(v_usul)) || private.jd_kalender(v_usul),
    'daftar', coalesce((select jsonb_agg(jsonb_build_object('kode', s.kode, 'label', private.sp_label_semester(s.kode)) order by s.kode desc) from pesanruang.jd_semester s), '[]'),
    'semester', case when c.kode is not null then to_jsonb(c) - 'diubah_oleh' || jsonb_build_object('label', private.sp_label_semester(c.kode)) end,
    'ruang', coalesce((select jsonb_agg(jsonb_build_object('kode', r.kode, 'nama', r.nama, 'kapasitas', r.kapasitas, 'kelompok', r.kelompok, 'urutan', r.urutan,
                                         'bebas', not r.cek_bentrok, 'aktif', r.aktif) order by r.urutan, r.kode)
                       from pesanruang.ruang r where r.aktif or exists (select 1 from pesanruang.jd_posisi p join pesanruang.jd_simulasi s on s.id = p.simulasi_id
                                                                         where s.semester = c.kode and r.kode in (p.ruang, p.arah))), '[]'),
    'ruang_luar', coalesce((select jsonb_agg(to_jsonb(r) - 'semester' - 'updated_at' order by r.bebas desc, r.gedung, r.urutan, length(r.nama), r.nama) from pesanruang.jd_ruang r where r.semester = c.kode), '[]'),
    'mk', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'mk_id', m.mk_id, 'kode', k.kode, 'nama', k.nama, 'kurikulum', k.kurikulum_id, 'sks', k.sks, 'program', m.program,
                       'ke', m.semester_ke, 'sifat', m.sifat, 'sks_teori', m.sks_teori, 'sks_praktikum', m.sks_praktikum, 'ujian', m.ujian, 'catatan', m.catatan,
                       'judul_ujian', k.nama || case m.program when 'IUP' then ' (IUP)' when 'S2' then ' S2' when 'MBR' then ' S2 MBR' when 'S3' then ' S3' else '' end)
                       order by array_position('{S1,IUP,S2,MBR,S3}'::text[], m.program), m.semester_ke nulls last, k.kode)
                    from pesanruang.jd_mk m join siporto.mata_kuliah k on k.id = m.mk_id where m.semester = c.kode), '[]'),
    'kelas', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'mk', x.jd_mk, 'jenis', x.jenis, 'label', x.label, 'kuota', x.kuota, 'pola', x.pola, 'peserta', x.peserta, 'luar', x.dosen_luar,
                          'judul', private.jd_judul(x.program, x.semester_ke, x.label, x.jenis, x.nama, x.n > 1),
                          'dosen', coalesce((select jsonb_agg(g.orang_id order by g.urutan) from pesanruang.jd_pengampu g where g.kelas_id = x.id), '[]'))
                          order by x.jd_mk, x.jenis desc, x.label)
                       from (select y.*, m.program, m.semester_ke, k.nama, count(*) over (partition by y.jd_mk, y.jenis) as n
                             from pesanruang.jd_kelas y join pesanruang.jd_mk m on m.id = y.jd_mk join siporto.mata_kuliah k on k.id = m.mk_id where m.semester = c.kode) x), '[]'),
    'dosen', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kode', private.jd_kode_dosen(o.id), 'nama', coalesce(nullif(d.nama_gelar, ''), o.nama), 'status', coalesce(nullif(d.status, ''), 'Aktif'))
                          order by private.jd_kode_dosen(o.id))
                       from core.orang o join core.dosen d on d.orang_id = o.id
                       where (d.status <> 'Nonaktif' and (o.aktif or d.status = 'Pensiun'))
                          or exists (select 1 from pesanruang.jd_pengampu g join pesanruang.jd_kelas x on x.id = g.kelas_id join pesanruang.jd_mk m on m.id = x.jd_mk
                                     where g.orang_id = o.id and m.semester = c.kode)), '[]'),
    'simulasi', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'jenis', s.jenis, 'nama', s.nama, 'catatan', s.catatan, 'final', s.final, 'final_at', s.final_at,
                            'terbit_at', s.terbit_at, 'terbit_oleh', (select o.nama from core.orang o where o.id = s.terbit_oleh), 'versi', s.versi,
                            'oleh', (select o.nama from core.orang o where o.id = s.dibuat_oleh), 'pengubah', (select o.nama from core.orang o where o.id = s.diubah_oleh),
                            'dibuat', s.created_at, 'diubah', s.updated_at,
                            'pengaturan', case when s.jenis = 'kuliah' then s.pengaturan else private.jd_atur_ujian(s.pengaturan) end,
                            'posisi', coalesce((select jsonb_agg(jsonb_build_array(p.kelas_id, p.ke, p.hari, p.slot, coalesce('D:' || p.ruang, 'L:' || p.ruang_luar), p.arah, p.kunci))
                                                from pesanruang.jd_posisi p where p.simulasi_id = s.id), '[]'),
                            'ujian', coalesce((select jsonb_agg(jsonb_build_array(u.jd_mk, u.tanggal, u.sesi,
                                                  to_jsonb((select coalesce(array_agg('D:' || z), '{}') from unnest(u.ruang) z) || (select coalesce(array_agg('L:' || z), '{}') from unnest(u.ruang_luar) z)), u.kunci))
                                               from pesanruang.jd_ujian u where u.simulasi_id = s.id), '[]'),
                            'izin', coalesce((select jsonb_agg(jsonb_build_object('kunci', i.kunci, 'alasan', i.alasan, 'oleh', (select o.nama from core.orang o where o.id = i.oleh)))
                                              from pesanruang.jd_izin i where i.simulasi_id = s.id), '[]')) order by s.created_at)
                          from pesanruang.jd_simulasi s where s.semester = c.kode), '[]'),
    'terbit', case when c.kode is not null then jsonb_build_object(
        'kuliah', (select count(*) from pesanruang.pesanan p where p.jd_kunci like 'K|' || c.kode || '|%' and p.tanggal >= private.pr_hari_ini()),
        'uts', (select count(*) from pesanruang.pesanan p where p.jd_kunci like 'U|' || c.kode || '|uts|%' and p.tanggal >= private.pr_hari_ini()),
        'uas', (select count(*) from pesanruang.pesanan p where p.jd_kunci like 'U|' || c.kode || '|uas|%' and p.tanggal >= private.pr_hari_ini())) end);
end $$;
comment on function pesanruang.jd_data(text) is 'Semua data Simulasi Jadwal satu semester (pengelola jadwal saja).';

-- Katalog MK SIPORTO untuk impor. bm = pembagian kelas & pengampu dari Pembagian Beban Mengajar (tanpa angka beban).
create or replace function pesanruang.jd_katalog(p_semester text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_bm jsonb := '{}';
begin
  perform private.jd_cek(true);
  if to_regclass('sipintas.bm_isi') is not null then
    execute $q$
      select coalesce(jsonb_object_agg(x.program || '|' || x.mk_id, x.j), '{}') from (
        select k.program, k.mk_id, jsonb_build_object('ke', max(k.semester_ke), 'sks', max(k.sks_khusus), 'sifat', max(k.sifat_khusus),
                 'kelas', jsonb_agg(jsonb_build_object('label', k.kelas, 'n', k.jumlah_kelas, 'luar', case when k.luar is not null then coalesce(nullif(k.luar_dari, ''), 'Dosen luar') end,
                   'dosen', coalesce((select jsonb_agg(i.orang_id order by i.nilai desc, private.jd_kode_dosen(i.orang_id)) from sipintas.bm_isi i join core.dosen d on d.orang_id = i.orang_id where i.kelas_id = k.id), '[]')) order by k.kelas)) as j
        from sipintas.bm_kelas k where k.semester = $1 group by k.program, k.mk_id) x $q$ into v_bm using p_semester;
  end if;
  return jsonb_build_object('bm', v_bm, 'mk', coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'kode', m.kode, 'nama', m.nama, 'sks', m.sks, 'ke', private.jd_ke(m.semester, m.kode), 'sifat', m.sifat, 'kurikulum', m.kurikulum_id,
             'jenjang', c.jenjang, 'tahun', c.tahun, 'ta', m.sumber_sipintas is not null, 'praktikum', private.jd_praktikum(m.id, m.nama, m.sks),
             'tawar', w.id is not null, 'pengampu', coalesce((select jsonb_agg(g.orang_id order by g.urutan) from siporto.pengampu g join core.dosen d on d.orang_id = g.orang_id where g.penawaran_id = w.id), '[]'),
             'ada', coalesce((select jsonb_agg(j.program) from pesanruang.jd_mk j where j.semester = p_semester and j.mk_id = m.id), '[]'))
             order by c.jenjang, c.tahun desc, private.jd_ke(m.semester, m.kode) nulls last, m.kode)
    from siporto.mata_kuliah m join siporto.kurikulum c on c.id = m.kurikulum_id
    left join siporto.penawaran w on w.mk_id = m.id and w.semester = p_semester
    where m.aktif), '[]'));
end $$;

-- ---------------------------------------------------------------- 6. RPC semester, ruang luar
-- p: kuliah_mulai, kuliah_selesai, uts_*, uas_*, libur [{t,k}], sabtu, jumat_tutup, bawaan. Semester baru: ruang luar disalin dari semester terakhir (tanpa jatah),
-- atau "SGLC (ruang menyusul)" dan "Lapangan" bila ini semester pertama, serta satu simulasi kosong.
create or replace function pesanruang.jd_simpan_semester(p_kode text, p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true); v_baru boolean; v_lama text; v_libur jsonb; v_bawaan jsonb; k text;
begin
  if coalesce(p_kode, '') !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Kode semester tidak valid (contoh 2026-2 = Genap 2026/2027).' using errcode = '22023'; end if;
  v_baru := not exists (select 1 from pesanruang.jd_semester where kode = p_kode);
  begin
    select coalesce(jsonb_agg(jsonb_build_object('t', x.t, 'k', x.k) order by x.t), '[]') into v_libur
    from (select (l ->> 't')::date as t, left(coalesce(nullif(btrim(max(l ->> 'k')), ''), 'Libur'), 120) as k from jsonb_array_elements(coalesce(p -> 'libur', '[]')) l group by 1) x;
    if jsonb_array_length(v_libur) > 120 then raise exception 'Daftar libur terlalu panjang (maksimal 120 tanggal).' using errcode = '22023'; end if;
    v_bawaan := p -> 'bawaan';
    if v_bawaan is not null then
      foreach k in array array['S1W','S1P','IUP','S2','MBR','S3'] loop
        if coalesce((v_bawaan -> k ->> 0)::int, 0) not between 1 and 10 or coalesce((v_bawaan -> k ->> 1)::int, 0) not between 1 and 1000 then
          raise exception 'Bawaan kelas tidak valid: jumlah kelas 1-10, kuota 1-1000.' using errcode = '22023';
        end if;
      end loop;
    end if;
    insert into pesanruang.jd_semester as s (kode, kuliah_mulai, kuliah_selesai, uts_mulai, uts_selesai, uas_mulai, uas_selesai, libur, diubah_oleh)
    values (p_kode, (p ->> 'kuliah_mulai')::date, (p ->> 'kuliah_selesai')::date, (p ->> 'uts_mulai')::date, (p ->> 'uts_selesai')::date,
            (p ->> 'uas_mulai')::date, (p ->> 'uas_selesai')::date, v_libur, v_saya)
    on conflict (kode) do update set kuliah_mulai = excluded.kuliah_mulai, kuliah_selesai = excluded.kuliah_selesai, uts_mulai = excluded.uts_mulai, uts_selesai = excluded.uts_selesai,
      uas_mulai = excluded.uas_mulai, uas_selesai = excluded.uas_selesai, libur = excluded.libur, diubah_oleh = excluded.diubah_oleh;
    update pesanruang.jd_semester s set
      sabtu = case when p ? 'sabtu' then (p ->> 'sabtu')::boolean else s.sabtu end,
      slot_tutup = case when p ? 'jumat_tutup' then case when (p ->> 'jumat_tutup')::boolean then array(select distinct e from unnest(s.slot_tutup || 506::smallint) e order by e)
                                                         else array_remove(s.slot_tutup, 506::smallint) end else s.slot_tutup end,
      bawaan = coalesce(v_bawaan, s.bawaan)
    where s.kode = p_kode;
  exception
    when check_violation or not_null_violation then
      raise exception 'Kalender tidak urut. Semua tanggal wajib diisi: UTS di dalam masa kuliah, dan UAS setelah minggu terakhir kuliah.' using errcode = '22023';
    when invalid_datetime_format or datetime_field_overflow or invalid_text_representation then
      raise exception 'Ada tanggal atau angka yang tidak valid.' using errcode = '22023';
  end;
  if v_baru then
    select max(s.kode) into v_lama from pesanruang.jd_semester s where s.kode < p_kode and exists (select 1 from pesanruang.jd_ruang r where r.semester = s.kode);
    insert into pesanruang.jd_ruang (semester, nama, gedung, kapasitas, bebas, catatan, urutan)
    select p_kode, r.nama, r.gedung, r.kapasitas, r.bebas, r.catatan, r.urutan from pesanruang.jd_ruang r where r.semester = v_lama
    union all select p_kode, 'SGLC (ruang menyusul)', 'SGLC', null, true, 'Jam sudah pasti, ruang SGLC belum ditentukan fakultas', 1 where v_lama is null
    union all select p_kode, 'Lapangan', 'Luar ruang', null, true, 'Praktikum lapangan', 1 where v_lama is null;
    insert into pesanruang.jd_simulasi (semester, jenis, nama, dibuat_oleh, diubah_oleh)
    values (p_kode, 'kuliah', 'Simulasi 1', v_saya, v_saya);
  end if;
  return jsonb_build_object('ok', true, 'baru', v_baru, 'kode', p_kode);
end $$;

create or replace function pesanruang.jd_hapus_semester(p_kode text)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.jd_cek(true);
  if exists (select 1 from pesanruang.pesanan p where (p.jd_kunci like 'K|' || p_kode || '|%' or p.jd_kunci like 'U|' || p_kode || '|%') and p.tanggal >= private.pr_hari_ini()) then
    raise exception 'Jadwal semester ini masih terbit di Pesan Ruang. Tarik dahulu agendanya.' using errcode = '55000';
  end if;
  delete from pesanruang.jd_semester where kode = p_kode;
end $$;

-- p: {id?, nama | nama_banyak[], gedung, kapasitas, jatah[], bebas, catatan}
create or replace function pesanruang.jd_simpan_ruang(p_semester text, p jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare v_id uuid := nullif(p ->> 'id', '')::uuid; v_nama text[]; v_jatah smallint[]; n int := 0; x text; v_gedung text := coalesce(nullif(btrim(p ->> 'gedung'), ''), 'SGLC');
begin
  perform private.jd_cek(true); perform private.jd_cek_semester(p_semester);
  v_nama := case when jsonb_typeof(p -> 'nama_banyak') = 'array'
                 then array(select min(btrim(e)) from jsonb_array_elements_text(p -> 'nama_banyak') with ordinality t(e, o) where btrim(e) <> '' group by lower(btrim(e)) order by min(o))
                 else array[btrim(coalesce(p ->> 'nama', ''))] end;
  if coalesce(cardinality(v_nama), 0) = 0 or '' = any (v_nama) then raise exception 'Nama ruang wajib diisi.' using errcode = '22023'; end if;
  if cardinality(v_nama) > 40 then raise exception 'Maksimal 40 ruang sekali tambah.' using errcode = '22023'; end if;
  v_jatah := array(select distinct e::smallint from jsonb_array_elements_text(coalesce(p -> 'jatah', '[]')) e where e ~ '^[1-6][1-4]$' order by 1);
  begin
    if v_id is not null then
      update pesanruang.jd_ruang set nama = v_nama[1], gedung = v_gedung, kapasitas = nullif(p ->> 'kapasitas', '')::int, jatah = v_jatah,
        bebas = coalesce((p ->> 'bebas')::boolean, false), catatan = nullif(btrim(p ->> 'catatan'), '') where id = v_id and semester = p_semester;
      if not found then raise exception 'Ruang tidak ditemukan. Muat ulang halaman.' using errcode = 'P0002'; end if;
      return 1;
    end if;
    foreach x in array v_nama loop
      insert into pesanruang.jd_ruang (semester, nama, gedung, kapasitas, jatah, bebas, catatan)
      values (p_semester, x, v_gedung, nullif(p ->> 'kapasitas', '')::int, v_jatah, coalesce((p ->> 'bebas')::boolean, false), nullif(btrim(p ->> 'catatan'), ''));
      n := n + 1;
    end loop;
  exception
    when unique_violation then raise exception 'Ruang "%" di % sudah ada di daftar semester ini.', coalesce(x, v_nama[1]), v_gedung using errcode = '23505';
    when check_violation or invalid_text_representation or numeric_value_out_of_range then raise exception 'Data ruang tidak valid (kapasitas 1-5000 atau kosong; nama maksimal 60 karakter).' using errcode = '22023';
  end;
  return n;
end $$;

-- Ruang yang dihapus: blok & ujian yang memakainya tetap pada jamnya, hanya ruangnya dikosongkan.
create or replace function pesanruang.jd_hapus_ruang(p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.jd_cek(true);
  if exists (select 1 from pesanruang.jd_simulasi s where s.final and (exists (select 1 from pesanruang.jd_posisi p where p.simulasi_id = s.id and p.ruang_luar = p_id)
             or exists (select 1 from pesanruang.jd_ujian u where u.simulasi_id = s.id and p_id = any (u.ruang_luar)))) then
    raise exception 'Ruang ini dipakai simulasi yang sudah final. Buka kembali simulasinya dahulu.' using errcode = '55000';
  end if;
  update pesanruang.jd_ujian set ruang_luar = array_remove(ruang_luar, p_id) where p_id = any (ruang_luar);
  delete from pesanruang.jd_ruang where id = p_id;
end $$;

-- ---------------------------------------------------------------- 7. RPC mata kuliah & kelas
-- Tulis satu kelas. Hanya kunci yang ada di p yang diubah (kecuali kelas baru). dosen = [orang_id].
create or replace function private.jd_tulis_kelas(p_mk pesanruang.jd_mk, p_id uuid, p jsonb)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare v_id uuid := p_id; v_pola smallint[]; v_peserta text[]; v_dosen uuid[]; v_jenis text := p ->> 'jenis'; v_nama text;
begin
  select m.nama into v_nama from siporto.mata_kuliah m where m.id = p_mk.mk_id;
  if jsonb_typeof(p -> 'pola') = 'array' then v_pola := array(select e::smallint from jsonb_array_elements_text(p -> 'pola') with ordinality t(e, o) order by o); end if;
  if jsonb_typeof(p -> 'peserta') = 'array' then
    v_peserta := nullif(array(select distinct upper(btrim(e)) from jsonb_array_elements_text(p -> 'peserta') e where upper(btrim(e)) ~ '^[A-Z0-9]{1,5}$' order by 1), '{}');
  end if;
  begin
    if v_id is null then
      insert into pesanruang.jd_kelas (jd_mk, jenis, label, kuota, pola, peserta, dosen_luar)
      values (p_mk.id, v_jenis, upper(btrim(p ->> 'label')), (p ->> 'kuota')::int,
              coalesce(v_pola, private.jd_pola(v_jenis, case v_jenis when 'teori' then p_mk.sks_teori else p_mk.sks_praktikum end)), v_peserta, nullif(btrim(p ->> 'luar'), ''))
      returning id into v_id;
    else
      update pesanruang.jd_kelas k set
        label = case when p ? 'label' then upper(btrim(p ->> 'label')) else k.label end,
        kuota = case when p ? 'kuota' then (p ->> 'kuota')::int else k.kuota end,
        pola = coalesce(v_pola, k.pola),
        peserta = case when p ? 'peserta' then v_peserta else k.peserta end,
        dosen_luar = case when p ? 'luar' then nullif(btrim(p ->> 'luar'), '') else k.dosen_luar end
      where k.id = v_id and k.jd_mk = p_mk.id;
      if not found then raise exception 'Kelas tidak ditemukan. Muat ulang halaman.' using errcode = 'P0002'; end if;
      if v_pola is not null then
        -- pertemuan yang hilang atau kini melewati jam terakhir kembali ke daftar "belum dijadwalkan"
        delete from pesanruang.jd_posisi q where q.kelas_id = v_id and (q.ke > cardinality(v_pola) or q.slot + v_pola[q.ke] - 1 > 12);
      end if;
    end if;
  exception
    when unique_violation then raise exception '%: label kelas "%" dipakai dua kali.', v_nama, upper(btrim(p ->> 'label')) using errcode = '23505';
    when check_violation or not_null_violation or invalid_text_representation or numeric_value_out_of_range then
      raise exception '%: data kelas tidak valid (label huruf/angka 1-5 karakter, kuota 1-1000, lama pertemuan 1-6 slot).', v_nama using errcode = '22023';
  end;
  if jsonb_typeof(p -> 'dosen') = 'array' then
    v_dosen := array(select e::uuid from jsonb_array_elements_text(p -> 'dosen') with ordinality t(e, o) group by e order by min(o));
    if cardinality(v_dosen) > 6 then raise exception '%: maksimal 6 dosen per kelas.', v_nama using errcode = '22023'; end if;
    if exists (select 1 from unnest(v_dosen) d where not exists (select 1 from core.dosen x where x.orang_id = d)) then
      raise exception '%: ada dosen yang tidak dikenal. Dosen diambil dari Pengguna & Akses.', v_nama using errcode = '22023';
    end if;
    delete from pesanruang.jd_pengampu where kelas_id = v_id and not orang_id = any (v_dosen);
    insert into pesanruang.jd_pengampu (kelas_id, orang_id, urutan) select v_id, d, o from unnest(v_dosen) with ordinality t(d, o)
    on conflict (kelas_id, orang_id) do update set urutan = excluded.urutan;
  end if;
  return v_id;
end $$;

-- p_rows = [{program, mk_id, ke, sifat, teori, praktikum, kelas:[{jenis,label,kuota,dosen[],luar}]}]. MK yang sudah ada di semester itu dilewati.
create or replace function pesanruang.jd_impor(p_semester text, p_rows jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb; k jsonb; m pesanruang.jd_mk; v_jenjang text; v_kode text; n int := 0; nk int := 0; lewat int := 0;
begin
  perform private.jd_cek(true); perform private.jd_cek_semester(p_semester);
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Pilih minimal satu mata kuliah.' using errcode = '22023'; end if;
  if jsonb_array_length(p_rows) > 300 then raise exception 'Maksimal 300 mata kuliah sekali impor.' using errcode = '22023'; end if;
  for r in select x from jsonb_array_elements(p_rows) x loop
    select c.jenjang, q.kode into v_jenjang, v_kode from siporto.mata_kuliah q join siporto.kurikulum c on c.id = q.kurikulum_id where q.id = (r ->> 'mk_id')::uuid;
    if v_jenjang is null or v_jenjang is distinct from (case r ->> 'program' when 'IUP' then 'S1' when 'MBR' then 'S2' else r ->> 'program' end) then
      raise exception 'Ada mata kuliah yang tidak ditemukan di SIPORTO untuk program %.', coalesce(r ->> 'program', '-') using errcode = '22023';
    end if;
    begin
      insert into pesanruang.jd_mk (semester, program, mk_id, semester_ke, sifat, sks_teori, sks_praktikum, ujian)
      values (p_semester, r ->> 'program', (r ->> 'mk_id')::uuid, nullif(r ->> 'ke', '')::int, coalesce(nullif(r ->> 'sifat', ''), 'W'),
              (r ->> 'teori')::int, coalesce((r ->> 'praktikum')::int, 0), (r ->> 'teori')::int > 0)
      on conflict (semester, program, mk_id) do nothing returning * into m;
    exception when check_violation or not_null_violation or numeric_value_out_of_range or invalid_text_representation then
      raise exception '%: SKS, sifat, atau semester tidak valid.', v_kode using errcode = '22023';
    end;
    if m.id is null then lewat := lewat + 1; continue; end if;
    for k in select x from jsonb_array_elements(coalesce(r -> 'kelas', '[]')) x loop
      perform private.jd_tulis_kelas(m, null, k); nk := nk + 1;
    end loop;
    if not exists (select 1 from pesanruang.jd_kelas x where x.jd_mk = m.id) then raise exception '%: minimal satu kelas.', v_kode using errcode = '22023'; end if;
    n := n + 1; m := null;
  end loop;
  return jsonb_build_object('mk', n, 'kelas', nk, 'dilewati', lewat);
end $$;

-- Simpan MK beserta seluruh kelasnya (keadaan penuh dari dialog). Kelas yang tidak disebut dihapus, posisinya ikut hilang.
-- p: {ke, sifat, teori, praktikum, ujian, catatan, kelas:[{id?,jenis,label,kuota,pola,peserta,luar,dosen[]}]}
create or replace function pesanruang.jd_simpan_mk(p_id uuid, p jsonb)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare m pesanruang.jd_mk; k jsonb; v_ids uuid[] := '{}';
begin
  perform private.jd_cek(true);
  select * into m from pesanruang.jd_mk where id = p_id for update;
  if not found then raise exception 'Mata kuliah tidak ditemukan. Muat ulang halaman.' using errcode = 'P0002'; end if;
  perform private.jd_cek_semester(m.semester);
  begin
    update pesanruang.jd_mk set semester_ke = nullif(p ->> 'ke', '')::int, sifat = p ->> 'sifat', sks_teori = (p ->> 'teori')::int, sks_praktikum = (p ->> 'praktikum')::int,
      ujian = coalesce((p ->> 'ujian')::boolean, true), catatan = nullif(btrim(p ->> 'catatan'), '') where id = p_id returning * into m;
  exception when check_violation or not_null_violation or numeric_value_out_of_range or invalid_text_representation then
    raise exception 'SKS, sifat, atau semester tidak valid.' using errcode = '22023';
  end;
  if jsonb_typeof(p -> 'kelas') is distinct from 'array' or jsonb_array_length(p -> 'kelas') not between 1 and 40 then raise exception 'Minimal satu kelas (maksimal 40).' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_array_elements(p -> 'kelas') x where (x ->> 'jenis' = 'teori' and m.sks_teori = 0) or (x ->> 'jenis' = 'praktikum' and m.sks_praktikum = 0)) then
    raise exception 'Kelas teori/praktikum tidak sesuai dengan pembagian SKS.' using errcode = '22023';
  end if;
  select coalesce(array_agg((x ->> 'id')::uuid), '{}') into v_ids from jsonb_array_elements(p -> 'kelas') x where nullif(x ->> 'id', '') is not null;
  delete from pesanruang.jd_kelas x where x.jd_mk = p_id and not x.id = any (v_ids);
  -- label sementara bagi kelas yang berganti label, agar menukar label (A <-> B) tidak tertahan batas unik
  update pesanruang.jd_kelas x set label = 'ZZZ' || o.n
  from (select y.id, row_number() over (order by y.id) as n from pesanruang.jd_kelas y join jsonb_array_elements(p -> 'kelas') e on e ->> 'id' = y.id::text
        where y.jd_mk = p_id and upper(btrim(e ->> 'label')) is distinct from y.label) o where o.id = x.id;
  for k in select x from jsonb_array_elements(p -> 'kelas') x loop
    perform private.jd_tulis_kelas(m, nullif(k ->> 'id', '')::uuid, k);
  end loop;
end $$;

-- Ubah cepat beberapa kelas sekaligus (dosen, kuota, pola, peserta, luar) tanpa membuka dialog.
create or replace function pesanruang.jd_atur_kelas(p_ids uuid[], p jsonb)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare x uuid; m pesanruang.jd_mk;
begin
  perform private.jd_cek(true);
  if coalesce(cardinality(p_ids), 0) not between 1 and 300 then raise exception 'Pilih minimal satu kelas.' using errcode = '22023'; end if;
  foreach x in array p_ids loop
    select q.* into m from pesanruang.jd_mk q join pesanruang.jd_kelas k on k.jd_mk = q.id where k.id = x;
    if not found then raise exception 'Kelas tidak ditemukan. Muat ulang halaman.' using errcode = 'P0002'; end if;
    perform private.jd_cek_semester(m.semester);
    perform private.jd_tulis_kelas(m, x, p - 'label' - 'jenis');
  end loop;
end $$;

create or replace function pesanruang.jd_hapus_mk(p_ids uuid[])
returns int language plpgsql volatile security definer set search_path = '' as $$
declare n int;
begin
  perform private.jd_cek(true);
  delete from pesanruang.jd_mk where id = any (p_ids);
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- 8. RPC simulasi
create or replace function pesanruang.jd_buat_simulasi(p_semester text, p_jenis text, p_nama text, p_salin uuid default null)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true); a pesanruang.jd_simulasi; v_id uuid; v_nama text := btrim(coalesce(p_nama, ''));
begin
  perform private.jd_cek_semester(p_semester);
  if p_jenis not in ('kuliah','uts','uas') then raise exception 'Jenis simulasi tidak dikenal.' using errcode = '22023'; end if;
  if v_nama = '' or length(v_nama) > 80 then raise exception 'Nama simulasi wajib diisi (maksimal 80 karakter).' using errcode = '22023'; end if;
  if p_salin is not null then
    select * into a from pesanruang.jd_simulasi where id = p_salin and semester = p_semester;
    if not found or (a.jenis = 'kuliah') <> (p_jenis = 'kuliah') then raise exception 'Simulasi yang disalin tidak ditemukan.' using errcode = 'P0002'; end if;
  end if;
  begin
    insert into pesanruang.jd_simulasi (semester, jenis, nama, pengaturan, dibuat_oleh, diubah_oleh) values (p_semester, p_jenis, v_nama, coalesce(a.pengaturan, '{}'), v_saya, v_saya) returning id into v_id;
  exception when unique_violation then raise exception 'Nama simulasi "%" sudah dipakai di semester ini.', v_nama using errcode = '23505';
  end;
  if a.id is not null then
    insert into pesanruang.jd_posisi select v_id, p.kelas_id, p.ke, p.hari, p.slot, p.ruang, p.ruang_luar, p.arah, p.kunci from pesanruang.jd_posisi p where p.simulasi_id = a.id;
    if a.jenis = p_jenis then                    -- tanggal UTS tidak berlaku untuk UAS: hanya pengaturannya yang disalin
      insert into pesanruang.jd_ujian select v_id, u.jd_mk, u.tanggal, u.sesi, u.ruang, u.ruang_luar, u.kunci from pesanruang.jd_ujian u where u.simulasi_id = a.id;
      insert into pesanruang.jd_izin select v_id, i.kunci, i.alasan, i.oleh, i.created_at from pesanruang.jd_izin i where i.simulasi_id = a.id;
    end if;
  end if;
  return v_id;
end $$;

-- p: {nama, catatan, pengaturan} - hanya kunci yang ada. Pengaturan ujian hanya bila belum final.
create or replace function pesanruang.jd_ubah_simulasi(p_id uuid, p jsonb)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true); v jsonb; e jsonb; s pesanruang.jd_simulasi; v_akhir text := '';
begin
  select * into s from pesanruang.jd_simulasi where id = p_id for update;
  if not found then raise exception 'Simulasi tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if p ? 'nama' and (btrim(coalesce(p ->> 'nama', '')) = '' or length(btrim(p ->> 'nama')) > 80) then raise exception 'Nama simulasi wajib diisi (maksimal 80 karakter).' using errcode = '22023'; end if;
  if p ? 'pengaturan' then
    perform private.jd_cek_simulasi(p_id, null, '{uts,uas}');
    v := private.jd_atur_ujian(p -> 'pengaturan');
    if jsonb_typeof(v -> 'sesi') <> 'array' or jsonb_array_length(v -> 'sesi') not between 1 and 8 then raise exception 'Isi 1-8 sesi ujian.' using errcode = '22023'; end if;
    for e in select x from jsonb_array_elements(v -> 'sesi') x loop
      if coalesce(e ->> 0, '') !~ '^([01][0-9]|2[0-3]):[0-5][05]$' or coalesce(e ->> 1, '') !~ '^([01][0-9]|2[0-3]):[0-5][05]$' or (e ->> 1) <= (e ->> 0) or (e ->> 0) < v_akhir then
        raise exception 'Jam sesi ujian harus berurutan, tidak tumpang-tindih, dan kelipatan 5 menit.' using errcode = '22023';
      end if;
      v_akhir := e ->> 1;
    end loop;
    if (v ->> 'maks')::int not between 1 and 8 or (v ->> 'isi')::int not between 10 and 100 then raise exception 'Maksimal ujian per hari 1-8, isi ruang 10-100%%.' using errcode = '22023'; end if;
    v := jsonb_build_object('sesi', v -> 'sesi', 'maks', (v ->> 'maks')::int, 'isi', (v ->> 'isi')::int, 'sabtu', (v ->> 'sabtu')::boolean);
  end if;
  begin
    update pesanruang.jd_simulasi q set nama = case when p ? 'nama' then btrim(p ->> 'nama') else q.nama end,
      catatan = case when p ? 'catatan' then nullif(btrim(p ->> 'catatan'), '') else q.catatan end, pengaturan = coalesce(v, q.pengaturan),
      diubah_oleh = v_saya, updated_at = now() where q.id = p_id;
  exception when unique_violation then raise exception 'Nama simulasi sudah dipakai di semester ini.' using errcode = '23505';
  end;
end $$;

create or replace function pesanruang.jd_hapus_simulasi(p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.jd_cek(true);
  if exists (select 1 from pesanruang.jd_simulasi where id = p_id and final) then raise exception 'Simulasi final tidak dapat dihapus. Buka kembali dahulu.' using errcode = '55000'; end if;
  delete from pesanruang.jd_simulasi where id = p_id;
end $$;

-- p_baris = [{k: kelas, n: pertemuan ke, h: hari | null (kembali ke daftar), s: slot, r: "D:kode" | "L:uuid" | null, a: ruang pengarahan, q: terkunci}]
-- Mengembalikan versi baru. Bentrok tidak ditolak di sini (ini simulasi), tetapi menghalangi final.
create or replace function pesanruang.jd_simpan_posisi(p_simulasi uuid, p_versi int, p_baris jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true); s pesanruang.jd_simulasi; x jsonb; k pesanruang.jd_kelas; v_n int; v_h int; v_s int; v_r text; v_a text;
begin
  s := private.jd_cek_simulasi(p_simulasi, p_versi, '{kuliah}');
  if jsonb_typeof(p_baris) is distinct from 'array' or jsonb_array_length(p_baris) not between 1 and 2000 then raise exception 'Tidak ada perubahan.' using errcode = '22023'; end if;
  for x in select y from jsonb_array_elements(p_baris) y loop
    v_n := (x ->> 'n')::int;
    if nullif(x ->> 'h', '') is null then
      delete from pesanruang.jd_posisi where simulasi_id = s.id and kelas_id = (x ->> 'k')::uuid and ke = v_n;
      continue;
    end if;
    select q.* into k from pesanruang.jd_kelas q join pesanruang.jd_mk m on m.id = q.jd_mk and m.semester = s.semester where q.id = (x ->> 'k')::uuid;
    if not found or v_n not between 1 and cardinality(k.pola) then raise exception 'Kelas sudah berubah atau dihapus. Muat ulang halaman.' using errcode = 'P0002'; end if;
    v_h := (x ->> 'h')::int; v_s := (x ->> 's')::int; v_r := nullif(x ->> 'r', ''); v_a := case when k.jenis = 'praktikum' then nullif(x ->> 'a', '') end;
    if v_h not between 1 and 6 or v_s < 1 or v_s + k.pola[v_n] - 1 > 12 then raise exception 'Hari atau jam tidak valid.' using errcode = '22023'; end if;
    if (v_r like 'D:%' and not exists (select 1 from pesanruang.ruang r where r.kode = substr(v_r, 3)))
       or (v_r like 'L:%' and not exists (select 1 from pesanruang.jd_ruang r where r.id::text = substr(v_r, 3) and r.semester = s.semester))
       or (v_r is not null and v_r !~ '^[DL]:') or (v_a is not null and not exists (select 1 from pesanruang.ruang r where r.kode = v_a)) then
      raise exception 'Ruang tidak ditemukan. Muat ulang halaman.' using errcode = 'P0002';
    end if;
    insert into pesanruang.jd_posisi (simulasi_id, kelas_id, ke, hari, slot, ruang, ruang_luar, arah, kunci)
    values (s.id, k.id, v_n, v_h, v_s, case when v_r like 'D:%' then substr(v_r, 3) end, case when v_r like 'L:%' then substr(v_r, 3)::uuid end, v_a, coalesce((x ->> 'q')::boolean, false))
    on conflict (simulasi_id, kelas_id, ke) do update set hari = excluded.hari, slot = excluded.slot, ruang = excluded.ruang, ruang_luar = excluded.ruang_luar, arah = excluded.arah, kunci = excluded.kunci;
  end loop;
  update pesanruang.jd_simulasi set versi = versi + 1, diubah_oleh = v_saya, updated_at = now() where id = s.id returning versi into v_n;
  return v_n;
end $$;

-- p_baris = [{m: jd_mk, t: tanggal | null, i: sesi, r: ["D:..","L:.."], q: terkunci}]
create or replace function pesanruang.jd_simpan_ujian(p_simulasi uuid, p_versi int, p_baris jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true); s pesanruang.jd_simulasi; x jsonb; v_m uuid; v_d text[]; v_l uuid[]; v_n int;
begin
  s := private.jd_cek_simulasi(p_simulasi, p_versi, '{uts,uas}');
  if jsonb_typeof(p_baris) is distinct from 'array' or jsonb_array_length(p_baris) not between 1 and 1000 then raise exception 'Tidak ada perubahan.' using errcode = '22023'; end if;
  for x in select y from jsonb_array_elements(p_baris) y loop
    v_m := (x ->> 'm')::uuid;
    if nullif(x ->> 't', '') is null then delete from pesanruang.jd_ujian where simulasi_id = s.id and jd_mk = v_m; continue; end if;
    if not exists (select 1 from pesanruang.jd_mk m where m.id = v_m and m.semester = s.semester) then raise exception 'Mata kuliah sudah dihapus. Muat ulang halaman.' using errcode = 'P0002'; end if;
    v_d := array(select substr(e, 3) from jsonb_array_elements_text(coalesce(x -> 'r', '[]')) with ordinality t(e, o) where e like 'D:%' group by e order by min(o));
    v_l := array(select substr(e, 3)::uuid from jsonb_array_elements_text(coalesce(x -> 'r', '[]')) with ordinality t(e, o) where e like 'L:%' group by e order by min(o));
    if exists (select 1 from unnest(v_d) d where not exists (select 1 from pesanruang.ruang r where r.kode = d))
       or exists (select 1 from unnest(v_l) l where not exists (select 1 from pesanruang.jd_ruang r where r.id = l and r.semester = s.semester)) then
      raise exception 'Ruang tidak ditemukan. Muat ulang halaman.' using errcode = 'P0002';
    end if;
    begin
      insert into pesanruang.jd_ujian (simulasi_id, jd_mk, tanggal, sesi, ruang, ruang_luar, kunci)
      values (s.id, v_m, (x ->> 't')::date, (x ->> 'i')::int, v_d, v_l, coalesce((x ->> 'q')::boolean, false))
      on conflict (simulasi_id, jd_mk) do update set tanggal = excluded.tanggal, sesi = excluded.sesi, ruang = excluded.ruang, ruang_luar = excluded.ruang_luar, kunci = excluded.kunci;
    exception when check_violation or not_null_violation or invalid_datetime_format or datetime_field_overflow or numeric_value_out_of_range then
      raise exception 'Tanggal atau sesi ujian tidak valid.' using errcode = '22023';
    end;
  end loop;
  update pesanruang.jd_simulasi set versi = versi + 1, diubah_oleh = v_saya, updated_at = now() where id = s.id returning versi into v_n;
  return v_n;
end $$;

-- Bolehkan satu bentrok (alasan wajib) atau batalkan izinnya (alasan null).
create or replace function pesanruang.jd_bolehkan(p_simulasi uuid, p_kunci text, p_alasan text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true);
begin
  perform private.jd_cek_simulasi(p_simulasi, null, '{kuliah,uts,uas}');
  if p_alasan is null then delete from pesanruang.jd_izin where simulasi_id = p_simulasi and kunci = p_kunci; return; end if;
  if split_part(p_kunci, '|', 1) not in ('dosen','mahasiswa','kapasitas') then raise exception 'Hanya bentrok dosen, mahasiswa, dan kapasitas yang bisa dibolehkan.' using errcode = '22023'; end if;
  if btrim(p_alasan) = '' or length(btrim(p_alasan)) > 200 then raise exception 'Alasan wajib diisi (maksimal 200 karakter).' using errcode = '22023'; end if;
  insert into pesanruang.jd_izin (simulasi_id, kunci, alasan, oleh) values (p_simulasi, p_kunci, btrim(p_alasan), v_saya)
  on conflict (simulasi_id, kunci) do update set alasan = excluded.alasan, oleh = excluded.oleh, created_at = now();
end $$;

-- Jadikan final (satu per semester & jenis) atau buka kembali. Ditolak bila masih ada bentrok yang belum dibolehkan.
create or replace function pesanruang.jd_final(p_simulasi uuid, p_final boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_saya uuid := private.jd_cek(true); s pesanruang.jd_simulasi; v jsonb;
begin
  select * into s from pesanruang.jd_simulasi where id = p_simulasi for update;
  if not found then raise exception 'Simulasi tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if p_final then
    v := private.jd_penghalang(s.id);
    if jsonb_array_length(v) > 0 then return jsonb_build_object('ok', false, 'bentrok', v); end if;
    update pesanruang.jd_simulasi set final = false where semester = s.semester and jenis = s.jenis and final and id <> s.id;
  end if;
  update pesanruang.jd_simulasi set final = p_final, final_at = case when p_final then now() end, final_oleh = case when p_final then v_saya end where id = s.id;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------- 9. terbitkan ke Pesan Ruang
create or replace function private.jd_cap(p_tgl date, p_mulai time, p_selesai time, p_ruang text, p_acara text, p_pic text, p_peserta int)
returns text language sql immutable set search_path = '' as $$
  select md5(concat_ws('|', p_tgl::text, p_mulai::text, p_selesai::text, p_ruang, p_acara, p_pic, coalesce(p_peserta::text, '-')))
$$;

-- Agenda yang seharusnya ada di Pesan Ruang untuk simulasi ini. Hanya ruang departemen. Kuliah: tiap minggu dalam masa kuliah,
-- dikurangi masa UTS dan tanggal libur. Ujian: satu kali, satu baris per ruang.
create or replace function private.jd_sasaran(p_sim uuid)
returns table (kunci text, tanggal date, mulai time, selesai time, ruang text, acara text, pic text, peserta int, dosen uuid[], hari int, grup uuid)
language plpgsql stable security definer set search_path = '' as $$
declare s pesanruang.jd_simulasi; c pesanruang.jd_semester; v_atur jsonb;
begin
  select * into s from pesanruang.jd_simulasi where id = p_sim;
  select * into c from pesanruang.jd_semester where kode = s.semester;
  if s.jenis = 'kuliah' then
    return query
    with b as (
      select x.*, split_part(x.b, ':', 2) as n, d.ids, left(coalesce(nullif(concat_ws('/', d.kode, k.dosen_luar), ''), 'Pengajaran DTGD'), 150) as pic
      from private.jd_blok(p_sim) x join pesanruang.jd_kelas k on k.id = x.kelas
      left join lateral (select array_agg(g.orang_id) as ids, string_agg(private.jd_kode_dosen(g.orang_id), '/' order by g.urutan) as kode from pesanruang.jd_pengampu g where g.kelas_id = x.kelas) d on true
    ), r as (
      select b.*, 'R' as bag, b.ruang as rg, b.slot + b.lama - 1 as akhir from b where b.ruang is not null
      union all select b.*, 'P', b.arah, b.slot::int from b where b.arah is not null and b.arah is distinct from b.ruang
    )
    select 'K|' || s.semester || '|' || r.kelas || '|' || r.n || '|' || r.bag, h.t, a.mulai, z.selesai, r.rg,
           left(r.judul || case when r.bag = 'P' then ' (pengarahan)' else '' end, 500), r.pic, r.kuota, r.ids, r.hari::int, null::uuid
    from r join private.jd_slot() a on a.no = r.slot join private.jd_slot() z on z.no = r.akhir
    join (select g::date as t from generate_series(c.kuliah_mulai, c.kuliah_selesai, interval '1 day') g) h on extract(isodow from h.t) = r.hari
    where h.t not between c.uts_mulai and c.uts_selesai and not exists (select 1 from jsonb_array_elements(c.libur) l where (l ->> 't')::date = h.t);
  else
    v_atur := private.jd_atur_ujian(s.pengaturan);
    return query
    select 'U|' || s.semester || '|' || s.jenis || '|' || m.id || '|' || z.kode, u.tanggal, (v_atur -> 'sesi' -> (u.sesi - 1) ->> 0)::time, (v_atur -> 'sesi' -> (u.sesi - 1) ->> 1)::time, z.kode,
           left(upper(s.jenis) || ' ' || q.nama || case when m.program in ('S1','IUP') then ' (' || k.label || ')' when m.program = 'MBR' then ' S2 MBR' else ' ' || m.program end, 500),
           left(coalesce(nullif(k.pic, ''), 'Pengajaran DTGD'), 150), case when cardinality(u.ruang) + cardinality(u.ruang_luar) = 1 then k.kuota end, k.ids, null::int,
           case when cardinality(u.ruang) > 1 then md5('ujian|' || s.semester || '|' || s.jenis || '|' || m.id)::uuid end
    from pesanruang.jd_ujian u join pesanruang.jd_mk m on m.id = u.jd_mk and m.ujian join siporto.mata_kuliah q on q.id = m.mk_id
    cross join lateral (
      select sum(x.kuota)::int as kuota, string_agg(coalesce(m.semester_ke::text, '') || x.label, ', ' order by x.label) as label,
             (select array_agg(distinct g.orang_id) from pesanruang.jd_pengampu g join pesanruang.jd_kelas y on y.id = g.kelas_id where y.jd_mk = m.id and y.jenis = 'teori') as ids,
             (select string_agg(distinct private.jd_kode_dosen(g.orang_id), '/') from pesanruang.jd_pengampu g join pesanruang.jd_kelas y on y.id = g.kelas_id where y.jd_mk = m.id and y.jenis = 'teori') as pic
      from pesanruang.jd_kelas x where x.jd_mk = m.id and x.jenis = 'teori') k
    cross join lateral unnest(u.ruang) z(kode)
    where u.simulasi_id = p_sim and k.kuota is not null and u.sesi <= jsonb_array_length(v_atur -> 'sesi');
  end if;
end $$;

-- Samakan Pesan Ruang dengan simulasi final. p_simpan = false -> hanya menghitung (pratinjau).
--   * Hanya agenda mulai hari ini; yang sudah lewat tidak disentuh.
--   * Agenda terbitan yang diubah manual di Pesan Ruang dibiarkan; yang dihapus manual tidak dikembalikan kecuali p_opsi.pulihkan.
--   * Ruang yang sudah dipesan pihak lain pada jam itu dilewati dan dilaporkan (pesanan orang lain tidak pernah dihapus).
--   * Agenda terbitan tidak punya pemilik perorangan (pemilik_id kosong): semua pengelola jadwal boleh mengubahnya (pr_milik), dan
--     Pengingat portal orang yang menekan "Terbitkan" tidak dipenuhi puluhan kuliah orang lain.
-- statement_timeout 60 detik: diteruskan PostgREST ke transaksi, supaya terbit satu semester (ribuan baris) tidak terpotong batas bawaan 8 detik.
-- p_opsi: {tandai: true (dosen pengampu jadi peserta -> muncul di Pengingat portal), pulihkan: false}
create or replace function pesanruang.jd_terbitkan(p_simulasi uuid, p_simpan boolean default false, p_opsi jsonb default '{}')
returns jsonb language plpgsql volatile security definer set search_path = '' set statement_timeout = '60s' as $$
declare
  v_saya uuid := private.jd_cek(true); s pesanruang.jd_simulasi; v_awalan text; v_kini date := private.pr_hari_ini();
  v_hapus bigint[]; v_hasil jsonb; v_bentrok jsonb; v_hilang int; v_tambah int; k text; v_tandai boolean := coalesce((p_opsi ->> 'tandai')::boolean, true); v_pulih boolean := coalesce((p_opsi ->> 'pulihkan')::boolean, false);
begin
  select * into s from pesanruang.jd_simulasi where id = p_simulasi for update;
  if not found then raise exception 'Simulasi tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  if not s.final then raise exception 'Jadikan simulasi ini final dahulu sebelum diterbitkan.' using errcode = '55000'; end if;
  perform 1 from pesanruang.jd_semester where kode = s.semester for update;
  v_bentrok := private.jd_penghalang(s.id);
  if jsonb_array_length(v_bentrok) > 0 then return jsonb_build_object('ok', false, 'alasan', 'bentrok', 'bentrok', v_bentrok); end if;
  v_awalan := case when s.jenis = 'kuliah' then 'K|' || s.semester || '|' else 'U|' || s.semester || '|' || s.jenis || '|' end;

  drop table if exists pg_temp.jd_t;
  create temp table jd_t on commit drop as
    select t.*, private.jd_cap(t.tanggal, t.mulai, t.selesai, t.ruang, t.acara, t.pic, t.peserta) as cap, 'tambah'::text as aksi
    from private.jd_sasaran(s.id) t where t.tanggal >= v_kini;
  if p_simpan then                              -- kunci ruang dalam urutan tetap, sama dengan pesanruang.pesan()
    for k in select distinct t.ruang from pg_temp.jd_t t order by 1 loop perform pg_advisory_xact_lock(hashtext('pesanruang:' || k)); end loop;
  end if;

  drop table if exists pg_temp.jd_l;
  create temp table jd_l on commit drop as
    select p.id, p.jd_kunci as kunci, p.tanggal, p.jd_cap as cap, private.jd_cap(p.tanggal, p.mulai, p.selesai, p.ruang_kode, p.acara, p.pic, p.peserta) is distinct from p.jd_cap as manual
    from pesanruang.pesanan p where p.jd_kunci like v_awalan || '%' and p.tanggal >= v_kini;

  update pg_temp.jd_t t set aksi = 'tetap' from pg_temp.jd_l l where l.kunci = t.kunci and l.tanggal = t.tanggal and (l.manual or l.cap = t.cap);
  update pg_temp.jd_t t set aksi = 'hilang' from pesanruang.jd_terbit j
    where t.aksi = 'tambah' and j.kunci = t.kunci and j.tanggal = t.tanggal and j.cap = t.cap
      and not exists (select 1 from pg_temp.jd_l l where l.kunci = t.kunci and l.tanggal = t.tanggal);
  get diagnostics v_hilang = row_count;
  if v_pulih then update pg_temp.jd_t set aksi = 'tambah' where aksi = 'hilang'; end if;
  select coalesce(array_agg(l.id), '{}') into v_hapus from pg_temp.jd_l l
    where not l.manual and not exists (select 1 from pg_temp.jd_t t where t.kunci = l.kunci and t.tanggal = l.tanggal and t.aksi = 'tetap');

  with q as (
    select t.kunci, t.tanggal, t.mulai, t.selesai, t.ruang, t.acara, string_agg(distinct p.acara || ' (' || to_char(p.mulai, 'HH24.MI') || '-' || to_char(p.selesai, 'HH24.MI') || ', PIC ' || p.pic || ')', '; ') as dengan
    from pg_temp.jd_t t join pesanruang.ruang r on r.kode = t.ruang and r.cek_bentrok
    join pesanruang.pesanan p on p.ruang_kode = t.ruang and p.tanggal = t.tanggal and p.mulai < t.selesai and p.selesai > t.mulai and not p.id = any (v_hapus)
    where t.aksi = 'tambah' group by 1, 2, 3, 4, 5, 6
  ), u as (update pg_temp.jd_t t set aksi = 'bentrok' from q where q.kunci = t.kunci and q.tanggal = t.tanggal returning 1)
  select coalesce(jsonb_agg(jsonb_build_object('tanggal', q.tanggal, 'mulai', to_char(q.mulai, 'HH24:MI'), 'selesai', to_char(q.selesai, 'HH24:MI'), 'ruang', q.ruang, 'acara', q.acara, 'dengan', q.dengan)
                   order by q.tanggal, q.mulai, q.ruang), '[]') into v_bentrok from q, (select count(*) from u) paksa;

  select count(*) into v_tambah from pg_temp.jd_t where aksi = 'tambah';
  v_hasil := jsonb_build_object('ok', true, 'disimpan', p_simpan, 'tambah', v_tambah, 'seri', (select count(distinct t.kunci) from pg_temp.jd_t t),
    'tetap', (select count(*) from pg_temp.jd_t where aksi = 'tetap'), 'hapus', cardinality(v_hapus), 'manual', (select count(*) from pg_temp.jd_l where manual), 'dihapus_manual', v_hilang,
    'dari', (select min(t.tanggal) from pg_temp.jd_t t), 'sampai', (select max(t.tanggal) from pg_temp.jd_t t), 'bentrok', v_bentrok);
  if not p_simpan then return v_hasil; end if;

  delete from pesanruang.jd_terbit j using pesanruang.pesanan p where p.id = any (v_hapus) and j.kunci = p.jd_kunci and j.tanggal = p.tanggal;
  delete from pesanruang.pesanan where id = any (v_hapus);
  if s.jenis = 'kuliah' then
    insert into pesanruang.seri (mode, tanggal_awal, tanggal_akhir, hari_ulang, dibuat_oleh, jd_kunci)
    select 'berulang', min(t.tanggal), max(t.tanggal), array[t.hari]::smallint[], v_saya, t.kunci from pg_temp.jd_t t where t.aksi in ('tambah','tetap') group by t.kunci, t.hari
    on conflict (jd_kunci) where jd_kunci is not null do update set tanggal_awal = least(pesanruang.seri.tanggal_awal, excluded.tanggal_awal), tanggal_akhir = excluded.tanggal_akhir, hari_ulang = excluded.hari_ulang;
  end if;
  insert into pesanruang.pesanan (seri_id, grup_id, tipe, tanggal, mulai, selesai, ruang_kode, acara, pic, peserta, pemilik_id, email_pemilik, sumber, dibuat_oleh, jd_kunci, jd_cap)
  select (select r.id from pesanruang.seri r where r.jd_kunci = t.kunci), t.grup, case when s.jenis = 'kuliah' then 'berulang' else 'harian' end, t.tanggal, t.mulai, t.selesai, t.ruang, t.acara, t.pic, t.peserta,
         null, null, 'jadwal', v_saya, t.kunci, t.cap
  from pg_temp.jd_t t where t.aksi = 'tambah';
  if v_tandai then
    insert into pesanruang.peserta (pesanan_id, jenis, nilai, dibuat_oleh)
    select p.id, 'orang', o.email, v_saya from pg_temp.jd_t t join pesanruang.pesanan p on p.jd_kunci = t.kunci and p.tanggal = t.tanggal and p.jd_cap = t.cap
    cross join lateral unnest(t.dosen) d join core.orang o on o.id = d and o.aktif and o.email is not null
    where t.aksi = 'tambah' on conflict (pesanan_id, jenis, nilai) do nothing;
  end if;
  insert into pesanruang.jd_terbit (kunci, tanggal, cap) select t.kunci, t.tanggal, t.cap from pg_temp.jd_t t where t.aksi = 'tambah'
  on conflict (kunci, tanggal) do update set cap = excluded.cap, at = now();
  delete from pesanruang.seri r where r.jd_kunci like v_awalan || '%' and not exists (select 1 from pesanruang.pesanan p where p.seri_id = r.id);
  update pesanruang.jd_simulasi set terbit_at = now(), terbit_oleh = v_saya where id = s.id;
  return v_hasil;
end $$;

-- Tarik agenda terbitan (mulai hari ini) dari Pesan Ruang. Yang sudah diubah manual dibiarkan dan dilaporkan.
create or replace function pesanruang.jd_tarik(p_semester text, p_jenis text)
returns jsonb language plpgsql volatile security definer set search_path = '' set statement_timeout = '60s' as $$
declare v_awalan text; v_ids bigint[]; v_manual int;
begin
  perform private.jd_cek(true);
  if p_jenis not in ('kuliah','uts','uas') or coalesce(p_semester, '') !~ '^(19|20)[0-9]{2}-[12]$' then raise exception 'Jenis jadwal tidak dikenal.' using errcode = '22023'; end if;
  v_awalan := case when p_jenis = 'kuliah' then 'K|' || p_semester || '|' else 'U|' || p_semester || '|' || p_jenis || '|' end;
  select coalesce(array_agg(x.id) filter (where not x.manual), '{}'), count(*) filter (where x.manual) into v_ids, v_manual
  from (select p.id, private.jd_cap(p.tanggal, p.mulai, p.selesai, p.ruang_kode, p.acara, p.pic, p.peserta) is distinct from p.jd_cap as manual
        from pesanruang.pesanan p where p.jd_kunci like v_awalan || '%' and p.tanggal >= private.pr_hari_ini()) x;
  delete from pesanruang.pesanan where id = any (v_ids);
  delete from pesanruang.jd_terbit where kunci like v_awalan || '%' and tanggal >= private.pr_hari_ini();
  delete from pesanruang.seri r where r.jd_kunci like v_awalan || '%' and not exists (select 1 from pesanruang.pesanan p where p.seri_id = r.id);
  update pesanruang.jd_simulasi set terbit_at = null, terbit_oleh = null where semester = p_semester and jenis = p_jenis and terbit_at is not null;
  return jsonb_build_object('ok', true, 'dihapus', cardinality(v_ids), 'manual', v_manual);
end $$;

-- ---------------------------------------------------------------- 10. Pesan Ruang: tombol "Simulasi Jadwal" hanya untuk pengelola jadwal
create or replace function pesanruang.saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid := private.orang_saya(); v_lvl text := private.pr_level();
begin
  return jsonb_build_object(
    'email', private.email_saya(),
    'terdaftar', v_id is not null,
    'nama', (select o.nama from core.orang o where o.id = v_id),
    'nama_gelar', (select d.nama_gelar from core.dosen d where d.orang_id = v_id),
    'jenis', to_jsonb(private.jenis_saya()),
    'level', v_lvl,
    'boleh_pesan', v_lvl is not null,
    'admin', coalesce(v_lvl in ('admin','superadmin'), false),
    'superadmin', coalesce(v_lvl = 'superadmin', false),
    'jadwal', private.level_akses('jadwal') is not null);
end $$;

-- Agenda terbitan boleh diubah semua pengelola jadwal; agenda lain tetap hanya oleh pemiliknya (atau admin Pesan Ruang).
create or replace function private.pr_milik(p pesanruang.pesanan)
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when private.email_saya() is null then false
    when p.pemilik_id is not null then p.pemilik_id = private.orang_saya()
    when p.sumber = 'jadwal' then coalesce(private.level_akses('jadwal') in ('admin','superadmin'), false)
    else coalesce(p.email_pemilik = private.email_saya(), false)
  end
$$;
revoke all on function private.pr_milik(pesanruang.pesanan) from public, anon, authenticated;

-- Sama dengan 20261206000200, tetapi agenda tanpa pemilik dihitung "bukan milik saya" (bukan null), sehingga tanda "Diundang" tetap muncul.
create or replace function pesanruang.agenda(p_dari date, p_sampai date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_admin boolean := private.pr_admin();
  v_id    uuid    := private.orang_saya();
  v_email text    := private.email_saya();
  v_jenis text[]  := case when private.orang_saya() is not null then private.jenis_saya() else '{}' end;
  v_lab   text    := (select nullif(btrim(d.lab), '') from core.dosen d where d.orang_id = private.orang_saya());
begin
  if p_dari is null or p_sampai is null or p_sampai < p_dari then
    raise exception 'Rentang tanggal tidak valid.' using errcode = '22023';
  end if;
  if p_sampai - p_dari > 100 then
    raise exception 'Rentang agenda maksimal 100 hari per permintaan.' using errcode = '22023';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', x.id, 'seri_id', x.seri_id, 'grup_id', x.grup_id, 'tipe', x.tipe, 'tanggal', x.tanggal,
            'mulai', to_char(x.mulai, 'HH24:MI'), 'selesai', to_char(x.selesai, 'HH24:MI'),
            'ruang', x.ruang_kode, 'acara', x.acara, 'pic', x.pic, 'peserta', x.peserta, 'versi', x.versi,
            'saya', x.saya, 'ubah', v_admin or x.saya, 'bentrok_lama', x.bentrok_lama,
            'diundang', not x.saya and v_id is not null and (v_email = any (x.cc) or exists (
               select 1 from pesanruang.peserta t where t.pesanan_id = x.id and (
                 (t.jenis = 'dosen' and 'dosen' = any (v_jenis)) or (t.jenis = 'tendik' and 'tendik' = any (v_jenis))
                 or (t.jenis = 'lab' and 'dosen' = any (v_jenis) and t.nilai = v_lab) or (t.jenis = 'orang' and t.nilai = v_email)))),
            'bertag', exists (select 1 from pesanruang.peserta t where t.pesanan_id = x.id))
          order by x.tanggal, x.mulai, x.ruang_kode), '[]')
    from (select p.*, coalesce(v_email is not null and case when p.pemilik_id is not null then p.pemilik_id = v_id
                                                  else p.email_pemilik = v_email end, false) as saya
          from pesanruang.pesanan p where p.tanggal between p_dari and p_sampai) x);
end $$;

-- Perbaikan: kunci 'peserta' (jumlah partisipan) tertimpa daftar undangan, sehingga kolom "Jumlah Partisipan" di detail agenda kosong dan
-- ikut terhapus saat agenda diubah. Jumlahnya kini dikirim terpisah; selebihnya sama dengan 20261206000200.
create or replace function pesanruang.rincian(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  p       pesanruang.pesanan;
  v_admin boolean := private.pr_admin();
  v_hak   boolean;
  v       jsonb;
  s       pesanruang.seri;
begin
  select * into p from pesanruang.pesanan where id = p_id;
  if not found then raise exception 'Agenda tidak ditemukan (mungkin sudah dihapus).' using errcode = 'P0002'; end if;
  v_hak := v_admin or private.pr_milik(p);
  v := private.pr_json(p, v_admin);
  if p.seri_id is not null then
    select * into s from pesanruang.seri where id = p.seri_id;
    v := v || jsonb_build_object('seri', jsonb_build_object('mode', s.mode, 'tanggal_awal', s.tanggal_awal,
            'tanggal_akhir', s.tanggal_akhir, 'hari_ulang', s.hari_ulang,
            'jumlah', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id),
            'berikutnya', (select count(*) from pesanruang.pesanan x where x.seri_id = p.seri_id and x.tanggal >= p.tanggal)));
  end if;
  if p.grup_id is not null then
    v := v || jsonb_build_object('grup', (
      with q as (select z.ruang_kode, z.tanggal from pesanruang.pesanan z where z.grup_id = p.grup_id),
      rr as (select r.kode, r.urutan from pesanruang.ruang r where r.kode in (select q.ruang_kode from q))
      select jsonb_build_object('id', p.grup_id,
               'ruang', (select jsonb_agg(rr.kode order by rr.urutan, rr.kode) from rr),
               'ruang_teks', (select private.pr_ringkas_ruang(array_agg(rr.kode order by rr.urutan, rr.kode)) from rr),
               'jumlah', (select count(*) from q),
               'berikutnya', (select count(*) from q where q.tanggal >= p.tanggal),
               'tanggal_berikutnya', (select count(distinct q.tanggal) from q where q.tanggal >= p.tanggal))));
  end if;
  v := v || jsonb_build_object('jumlah_peserta', p.peserta, 'peserta', private.pr_peserta_json(p.id, private.pr_level() is not null),
                               'peran', private.pr_terlibat(p.id, p.pemilik_id, p.email_pemilik, p.cc));
  if v_hak then
    v := v || jsonb_build_object(
      'pemilik', jsonb_build_object('email', coalesce((select o.email from core.orang o where o.id = p.pemilik_id), p.email_pemilik),
                                   'nama', (select o.nama from core.orang o where o.id = p.pemilik_id)),
      'cc', to_jsonb(p.cc), 'cc_label', p.cc_label,
      'cc_nama', (select coalesce(jsonb_agg(jsonb_build_object('email', e, 'nama', o.nama) order by u.n), '[]')
                  from unnest(p.cc) with ordinality u(e, n) left join core.orang o on o.email = u.e),
      'dibuat', jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.dibuat_oleh), 'at', p.created_at, 'sumber', p.sumber),
      'diubah', case when p.diubah_oleh is not null then jsonb_build_object('oleh', (select o.nama from core.orang o where o.id = p.diubah_oleh), 'at', p.updated_at) end);
  end if;
  return v;
end $$;

-- SIPORTO: MK yang masih dipakai (jadwal, matriks beban mengajar, atau tabel lain yang menunjuk ke sana) dinonaktifkan, bukan dihapus.
-- Sama dengan 20261230000300, tetapi mengandalkan foreign key sehingga berlaku untuk semua pemakai katalog.
create or replace function siporto.hapus_mk(p_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
begin
  perform private.sp_cek_admin('menghapus mata kuliah');
  if not exists (select 1 from siporto.penawaran where mk_id = p_id) then
    begin
      delete from siporto.mata_kuliah where id = p_id;
      if not found then raise exception 'MK tidak ditemukan.'; end if;
      return 'dihapus';
    exception when foreign_key_violation then null;      -- masih dipakai: lanjut menonaktifkan
    end;
  end if;
  update siporto.mata_kuliah set aktif = false where id = p_id;
  return 'nonaktif';
end $$;

-- ---------------------------------------------------------------- 11. hak panggil
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where (n.nspname = 'private' and p.proname like 'jd\_%') or (n.nspname = 'pesanruang' and p.proname like 'jd\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.nspname = 'pesanruang' then execute format('grant execute on function %s to authenticated, service_role', f.sig); end if;
  end loop;
end $$;
revoke all on function pesanruang.saya(), siporto.hapus_mk(uuid) from public, anon;
grant execute on function siporto.hapus_mk(uuid) to authenticated, service_role;
grant execute on function pesanruang.saya() to authenticated, service_role;
grant execute on function pesanruang.agenda(date, date), pesanruang.rincian(bigint) to anon, authenticated, service_role;

notify pgrst, 'reload schema';

-- Yang melihat tombol "Simulasi Jadwal" (hasil ini tampil di SQL Editor; periksa daftarnya).
select o.nama, o.email, a.level, case a.aplikasi_id when '*' then 'superadmin MyDTGD' else 'akses Simulasi Jadwal' end as dari
from core.akses a join core.orang o on o.id = a.orang_id where a.aplikasi_id in ('*', 'jadwal') order by a.aplikasi_id, o.nama;
