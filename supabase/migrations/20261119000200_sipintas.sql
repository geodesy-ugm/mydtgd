-- =====================================================================
-- MyDTGD v2.0 — 02 · Schema SIPINTAS (mulai dari Skripsi)
-- Dirancang generik: jenis = skripsi | tesis | disertasi, tahap = proposal | akhir,
-- rubrik & bobot disimpan sebagai data (bukan di kode), sehingga tesis/disertasi
-- tinggal menambah baris rubrik/bobot.
-- =====================================================================

create schema if not exists sipintas;

-- ---------------------------------------------------------------------
-- Tugas akhir (1 baris = 1 mahasiswa × 1 jenis). Pengganti kolom A–O sheet.
-- ---------------------------------------------------------------------
create table sipintas.tugas_akhir (
  id              uuid primary key default gen_random_uuid(),
  jenis           text not null default 'skripsi' check (jenis in ('skripsi','tesis','disertasi')),
  mahasiswa_id    uuid not null references core.mahasiswa(orang_id),
  status          text not null default 'seminar_proposal' check (status in
                    ('seminar_proposal','revisi_proposal','seminar_akhir','revisi_akhir','selesai','batal')),
  judul_proposal  text,
  judul_akhir     text,
  link_proposal   text check (link_proposal ~ '^https://'),
  link_naskah     text check (link_naskah  ~ '^https://'),
  no_urut         integer,                 -- kolom "No" lama (hanya untuk penelusuran)
  sumber          text not null default 'sipintas' check (sumber in ('sipintas','impor_sheet')),
  catatan_admin   text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (mahasiswa_id, jenis)
);
create index on sipintas.tugas_akhir (status);

create table sipintas.pembimbing (
  tugas_akhir_id  uuid not null references sipintas.tugas_akhir(id) on delete cascade,
  urutan          smallint not null default 1 check (urutan between 1 and 3),   -- 1 = utama
  orang_id        uuid not null references core.orang(id),
  primary key (tugas_akhir_id, urutan),
  unique (tugas_akhir_id, orang_id)
);
create index on sipintas.pembimbing (orang_id);

-- ---------------------------------------------------------------------
-- Ujian/seminar (proposal / akhir). "percobaan" untuk kasus Ujian ulang.
-- ---------------------------------------------------------------------
create table sipintas.ujian (
  id              uuid primary key default gen_random_uuid(),
  tugas_akhir_id  uuid not null references sipintas.tugas_akhir(id) on delete cascade,
  tahap           text not null check (tahap in ('proposal','akhir')),
  percobaan       smallint not null default 1 check (percobaan >= 1),
  tanggal         date,
  jam_mulai       time,
  jam_selesai     time,
  ruang           text,
  hasil           text check (hasil in (
                    'diterima','diterima_perbaikan','tidak_diterima',                -- proposal
                    'lulus','lulus_perbaikan','ujian_ulang','tidak_lulus')),         -- akhir
  status          text not null default 'dijadwalkan' check (status in ('dijadwalkan','selesai','dibatalkan')),
  dikunci         boolean not null default false,   -- true = semua nilai ujian ini final
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (tugas_akhir_id, tahap, percobaan)
);
create index on sipintas.ujian (tugas_akhir_id);

create table sipintas.penguji (
  ujian_id  uuid not null references sipintas.ujian(id) on delete cascade,
  peran     text not null check (peran in ('ketua','penguji1','penguji2')),
  orang_id  uuid not null references core.orang(id),   -- dosen atau tamu (penguji eksternal)
  primary key (ujian_id, peran),
  unique (ujian_id, orang_id)
);
create index on sipintas.penguji (orang_id);

-- ---------------------------------------------------------------------
-- Rubrik & bobot (data, bukan kode)
-- ---------------------------------------------------------------------
create table sipintas.rubrik (
  id        integer generated always as identity primary key,
  jenis     text not null,
  tahap     text not null check (tahap in ('proposal','akhir')),
  no        smallint not null,
  kelompok  text not null default 'U',     -- A/B/C untuk seminar akhir; U = satu kelompok
  uraian    text not null,
  cpmk      smallint,
  pi        text,                          -- performance indicator, mis. c1, e1 (untuk SIPORTO)
  aktif     boolean not null default true,
  unique (jenis, tahap, no)
);

create table sipintas.bobot_kelompok (
  jenis text, tahap text, kelompok text,
  nama  text,
  bobot numeric not null check (bobot > 0),
  primary key (jenis, tahap, kelompok)
);

create table sipintas.bobot_peran (
  jenis text, tahap text,
  peran text check (peran in ('ketua','penguji1','penguji2')),
  bobot numeric not null check (bobot > 0),
  primary key (jenis, tahap, peran)
);

create table sipintas.bobot_tahap (
  jenis text, tahap text,
  bobot numeric not null check (bobot > 0),
  primary key (jenis, tahap)
);

create table sipintas.skala_huruf (
  huruf        text primary key,
  batas_bawah  numeric not null unique
);

-- ---------------------------------------------------------------------
-- Penilaian (1 baris per penguji per ujian) + skor per butir rubrik
-- ---------------------------------------------------------------------
create table sipintas.penilaian (
  id          uuid primary key default gen_random_uuid(),
  ujian_id    uuid not null references sipintas.ujian(id) on delete cascade,
  peran       text not null check (peran in ('ketua','penguji1','penguji2')),
  penilai_id  uuid not null references core.orang(id),
  nilai       numeric(6,2),                 -- rata-rata berbobot milik penilai ini (2 desimal)
  dikunci     boolean not null default false,  -- false = draf, true = terkirim/final
  dikirim_at  timestamptz,
  diisi_oleh  uuid references core.orang(id),  -- berbeda dari penilai bila diinput admin
  sumber      text not null default 'sipintas' check (sumber in ('sipintas','admin','impor_sheet')),
  catatan     text,                          -- mis. alasan buka kunci
  updated_at  timestamptz not null default now(),
  unique (ujian_id, peran)
);
create index on sipintas.penilaian (penilai_id);

create table sipintas.penilaian_item (
  penilaian_id  uuid not null references sipintas.penilaian(id) on delete cascade,
  rubrik_id     integer not null references sipintas.rubrik(id),
  skor          numeric(5,2) not null check (skor between 0 and 100),
  primary key (penilaian_id, rubrik_id)
);

-- Catatan revisi (pengganti spreadsheet "Catatan Skripsi")
create table sipintas.catatan_revisi (
  ujian_id    uuid primary key references sipintas.ujian(id) on delete cascade,
  judul       text,
  metode      text,
  penulisan   text,
  saran       text,
  diubah_oleh uuid references core.orang(id),
  updated_at  timestamptz not null default now()
);

-- Trigger updated_at & audit
create trigger trg_upd before update on sipintas.tugas_akhir    for each row execute function private.set_updated_at();
create trigger trg_upd before update on sipintas.ujian          for each row execute function private.set_updated_at();
create trigger trg_upd before update on sipintas.penilaian      for each row execute function private.set_updated_at();
create trigger trg_upd before update on sipintas.catatan_revisi for each row execute function private.set_updated_at();

create trigger trg_audit after insert or update or delete on sipintas.tugas_akhir    for each row execute function private.catat_audit();
create trigger trg_audit after insert or update or delete on sipintas.ujian          for each row execute function private.catat_audit();
create trigger trg_audit after insert or update or delete on sipintas.penguji        for each row execute function private.catat_audit('ujian_id');
create trigger trg_audit after insert or update or delete on sipintas.pembimbing     for each row execute function private.catat_audit('tugas_akhir_id');
create trigger trg_audit after insert or update or delete on sipintas.penilaian      for each row execute function private.catat_audit();
create trigger trg_audit after insert or update or delete on sipintas.penilaian_item for each row execute function private.catat_audit('penilaian_id');
create trigger trg_audit after insert or update or delete on sipintas.catatan_revisi for each row execute function private.catat_audit('ujian_id');

-- =====================================================================
-- Fungsi bantu visibilitas (private)
-- =====================================================================

-- Apakah pengguna terlibat di tugas akhir ini (mahasiswa ybs, pembimbing, atau penguji)?
create or replace function private.terlibat_ta(p_ta uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.tugas_akhir t where t.id = p_ta and t.mahasiswa_id = private.orang_saya())
      or exists (select 1 from sipintas.pembimbing p where p.tugas_akhir_id = p_ta and p.orang_id = private.orang_saya())
      or exists (select 1 from sipintas.ujian u join sipintas.penguji g on g.ujian_id = u.id
                 where u.tugas_akhir_id = p_ta and g.orang_id = private.orang_saya())
$$;

create or replace function private.boleh_lihat_ta(p_ta uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.is_admin('sipintas') or private.terlibat_ta(p_ta)
$$;

create or replace function private.ta_dari_ujian(p_ujian uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select u.tugas_akhir_id from sipintas.ujian u where u.id = p_ujian
$$;

create or replace function private.peran_saya_di_ujian(p_ujian uuid)
returns text language sql stable security definer set search_path = '' as $$
  select g.peran from sipintas.penguji g where g.ujian_id = p_ujian and g.orang_id = private.orang_saya()
$$;

-- Nilai per butir hanya untuk: admin, penilai ybs, dan ketua sidang ujian tsb (untuk BA)
create or replace function private.boleh_lihat_penilaian(p_ujian uuid, p_penilai uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.is_admin('sipintas')
      or p_penilai = private.orang_saya()
      or private.peran_saya_di_ujian(p_ujian) = 'ketua'
$$;

-- Data orang boleh dilihat: diri sendiri, direktori staf (dosen/tendik/tamu/thl),
-- admin SIPINTAS, atau mahasiswa yang dibimbing/diuji oleh pengguna.
create or replace function private.boleh_lihat_orang(p_orang uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_orang = private.orang_saya()
      or (private.orang_saya() is not null and (
            exists (select 1 from core.dosen  d where d.orang_id = p_orang)
         or exists (select 1 from core.tendik t where t.orang_id = p_orang)
         or exists (select 1 from core.tamu   g where g.orang_id = p_orang)
         or exists (select 1 from core.thl    h where h.orang_id = p_orang)))
      or private.is_admin('sipintas')
      or exists (select 1 from sipintas.tugas_akhir t
                 where t.mahasiswa_id = p_orang and private.terlibat_ta(t.id))
$$;

-- =====================================================================
-- Fungsi nilai
-- =====================================================================
create or replace function sipintas.huruf(p_nilai numeric)
returns text language sql stable set search_path = '' as $$
  select s.huruf from sipintas.skala_huruf s
  where p_nilai is not null and s.batas_bawah <= round(p_nilai, 2)
  order by s.batas_bawah desc limit 1
$$;

-- Hitung ulang nilai satu penilaian dari butir-butirnya: Σ(bobot_k × rerata_k) / Σ bobot_k
create or replace function private.hitung_penilaian(p_penilaian uuid)
returns numeric language sql stable security definer set search_path = '' as $$
  select round(sum(bk.bobot * g.rata) / sum(bk.bobot), 2)
  from (
    select r.jenis, r.tahap, r.kelompok, avg(i.skor) as rata
    from sipintas.penilaian_item i join sipintas.rubrik r on r.id = i.rubrik_id
    where i.penilaian_id = p_penilaian
    group by r.jenis, r.tahap, r.kelompok
  ) g
  join sipintas.bobot_kelompok bk using (jenis, tahap, kelompok)
$$;

-- =====================================================================
-- VIEW (security_invoker → RLS tabel dasar tetap berlaku)
-- =====================================================================

-- Nilai per ujian; nilai_ujian hanya muncul bila SEMUA penguji sudah final
create view sipintas.v_nilai_ujian with (security_invoker = true) as
select u.id as ujian_id, u.tugas_akhir_id, t.jenis, u.tahap, u.percobaan, u.tanggal, u.status, u.hasil,
       max(p.nilai) filter (where p.peran = 'ketua'    and p.dikunci) as nilai_ketua,
       max(p.nilai) filter (where p.peran = 'penguji1' and p.dikunci) as nilai_penguji1,
       max(p.nilai) filter (where p.peran = 'penguji2' and p.dikunci) as nilai_penguji2,
       count(p.id)  filter (where p.dikunci) as jumlah_final,
       case when count(p.id) filter (where p.dikunci)
                 = (select count(*) from sipintas.bobot_peran x where x.jenis = t.jenis and x.tahap = u.tahap)
            then round(sum(bp.bobot * p.nilai) filter (where p.dikunci)
                     / sum(bp.bobot) filter (where p.dikunci), 4)
       end as nilai_ujian
from sipintas.ujian u
join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
left join sipintas.penilaian p   on p.ujian_id = u.id
left join sipintas.bobot_peran bp on bp.jenis = t.jenis and bp.tahap = u.tahap and bp.peran = p.peran
where u.status <> 'dibatalkan'
group by u.id, t.jenis;

-- Rekap per tugas akhir (ujian terakhir per tahap). Nilai akhir & huruf hanya
-- bila nilai proposal DAN akhir lengkap — tidak ada lagi "19.84 / C" palsu.
create view sipintas.v_rekap with (security_invoker = true) as
with akhir_per_tahap as (
  select distinct on (v.tugas_akhir_id, v.tahap) v.*
  from sipintas.v_nilai_ujian v
  order by v.tugas_akhir_id, v.tahap, v.percobaan desc
)
select t.id as tugas_akhir_id, t.jenis, t.status, t.mahasiswa_id, m.nim, o.nama,
       t.judul_proposal, t.judul_akhir,
       pr.nilai_ujian as nilai_proposal,
       ak.nilai_ujian as nilai_akhir,
       case when pr.nilai_ujian is not null and ak.nilai_ujian is not null then
         round((bp.bobot * pr.nilai_ujian + ba.bobot * ak.nilai_ujian) / (bp.bobot + ba.bobot), 2) end as nilai_ta,
       sipintas.huruf(case when pr.nilai_ujian is not null and ak.nilai_ujian is not null then
         (bp.bobot * pr.nilai_ujian + ba.bobot * ak.nilai_ujian) / (bp.bobot + ba.bobot) end) as huruf
from sipintas.tugas_akhir t
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o     on o.id = t.mahasiswa_id
left join akhir_per_tahap pr on pr.tugas_akhir_id = t.id and pr.tahap = 'proposal'
left join akhir_per_tahap ak on ak.tugas_akhir_id = t.id and ak.tahap = 'akhir'
left join sipintas.bobot_tahap bp on bp.jenis = t.jenis and bp.tahap = 'proposal'
left join sipintas.bobot_tahap ba on ba.jenis = t.jenis and ba.tahap = 'akhir';

-- Performance Indicator per tugas akhir (pengganti script_rekappi.js → SIPORTO)
create view sipintas.v_pi with (security_invoker = true) as
select u.tugas_akhir_id, r.pi, round(avg(i.skor), 2) as rata, count(*) as jumlah_skor
from sipintas.penilaian_item i
join sipintas.penilaian p on p.id = i.penilaian_id and p.dikunci
join sipintas.ujian u     on u.id = p.ujian_id and u.status <> 'dibatalkan'
join sipintas.rubrik r    on r.id = i.rubrik_id
where r.pi is not null
group by u.tugas_akhir_id, r.pi;

-- Kartu dashboard: semua ujian yang boleh dilihat + peran saya + status penilaian saya
create view sipintas.v_kartu_ujian with (security_invoker = true) as
select u.id as ujian_id, u.tahap, u.percobaan, u.tanggal, u.jam_mulai, u.ruang, u.status as status_ujian, u.dikunci,
       t.id as tugas_akhir_id, t.jenis, t.status as status_ta,
       o.nama, m.nim,
       case when u.tahap = 'proposal' then t.judul_proposal else coalesce(t.judul_akhir, t.judul_proposal) end as judul,
       case when u.tahap = 'proposal' then t.link_proposal else t.link_naskah end as link_naskah,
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

-- =====================================================================
-- RPC (satu-satunya jalur menulis nilai)
-- =====================================================================

-- Kirim/simpan nilai.
--   p_skor  : {"1": 80, "2": 78, ...}  (kunci = nomor butir rubrik)
--   p_final : true = kirim & kunci; false = simpan draf
--   p_peran : hanya untuk admin yang menginput atas nama penguji
create or replace function sipintas.kirim_nilai(
  p_ujian_id uuid, p_skor jsonb, p_final boolean default true, p_peran text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_saya    uuid := private.orang_saya();
  v_admin   boolean := private.is_admin('sipintas');
  v_u       record;
  v_peran   text;
  v_penilai uuid;
  v_pen     record;
  v_id      uuid;
  v_nilai   numeric;
  v_salah   text;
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
    if not v_admin then raise exception 'Hanya admin SIPINTAS yang dapat menginput atas nama penguji.' using errcode = '42501'; end if;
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

  -- Validasi: kunci harus tepat sama dengan butir rubrik aktif, nilai angka 0–100
  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;
  select string_agg(coalesce(r.no::text, s.key), ', ' order by coalesce(r.no, 999), s.key) into v_salah
  from (select key, value from jsonb_each(p_skor)) s
  full join (select no from sipintas.rubrik where jenis = v_u.jenis and tahap = v_u.tahap and aktif) r
    on s.key = r.no::text
  where r.no is null or s.key is null
     or case when jsonb_typeof(s.value) = 'number'
             then (s.value)::numeric not between 0 and 100
             else true end;
  if v_salah is not null then
    raise exception 'Skor belum lengkap atau di luar rentang 0–100 pada butir: %', v_salah using errcode = '22023';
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
         dikirim_at = case when p_final then now() else dikirim_at end
   where id = v_id;

  return jsonb_build_object('penilaian_id', v_id, 'peran', v_peran, 'nilai', v_nilai, 'final', p_final);
end $$;

-- Admin membuka kunci satu penilaian (alasan wajib, tercatat di audit)
create or replace function sipintas.buka_kunci_penilaian(p_penilaian_id uuid, p_alasan text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin('sipintas') then raise exception 'Hanya admin SIPINTAS.' using errcode = '42501'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan wajib diisi.' using errcode = '22023'; end if;
  update sipintas.penilaian set dikunci = false,
         catatan = concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI') || ' dibuka: ' || p_alasan)
   where id = p_penilaian_id;
  if not found then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;
end $$;

-- Ketua sidang / admin menyimpan catatan revisi
create or replace function sipintas.simpan_catatan_revisi(
  p_ujian_id uuid, p_judul text, p_metode text, p_penulisan text, p_saran text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (private.is_admin('sipintas') or private.peran_saya_di_ujian(p_ujian_id) = 'ketua') then
    raise exception 'Hanya ketua sidang atau admin yang dapat menyimpan catatan revisi.' using errcode = '42501';
  end if;
  insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran, diubah_oleh)
  values (p_ujian_id, p_judul, p_metode, p_penulisan, p_saran, private.orang_saya())
  on conflict (ujian_id) do update
    set judul = excluded.judul, metode = excluded.metode, penulisan = excluded.penulisan,
        saran = excluded.saran, diubah_oleh = excluded.diubah_oleh;
end $$;

-- Ketua sidang / admin menyimpan data berita acara (jam, ruang, hasil)
create or replace function sipintas.simpan_berita_acara(
  p_ujian_id uuid, p_jam_mulai time, p_jam_selesai time, p_ruang text, p_hasil text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (private.is_admin('sipintas') or private.peran_saya_di_ujian(p_ujian_id) = 'ketua') then
    raise exception 'Hanya ketua sidang atau admin.' using errcode = '42501';
  end if;
  update sipintas.ujian set jam_mulai = p_jam_mulai, jam_selesai = p_jam_selesai, ruang = p_ruang, hasil = p_hasil
   where id = p_ujian_id and not dikunci;
  if not found then raise exception 'Ujian tidak ditemukan atau sudah dikunci.' using errcode = 'P0002'; end if;
end $$;

-- Admin SIPINTAS menambah mahasiswa baru tanpa akses tulis ke seluruh tabel core
create or replace function sipintas.tambah_mahasiswa(
  p_nim text, p_nama text, p_email text default null, p_angkatan smallint default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_nim text := upper(regexp_replace(btrim(p_nim), '\s', '', 'g'));
begin
  if not private.is_admin('sipintas') then raise exception 'Hanya admin SIPINTAS.' using errcode = '42501'; end if;
  select orang_id into v_id from core.mahasiswa where nim = v_nim;
  if v_id is not null then return v_id; end if;
  insert into core.orang (email, nama) values (nullif(lower(btrim(p_email)), ''), btrim(p_nama)) returning id into v_id;
  insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
  values (v_id, v_nim, coalesce(p_angkatan, (2000 + left(v_nim, 2)::int)::smallint), 'S1');
  return v_id;
end $$;
