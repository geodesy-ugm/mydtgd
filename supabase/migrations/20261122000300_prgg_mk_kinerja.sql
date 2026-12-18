-- =====================================================================
-- MyDTGD v2.0 — PRGG: PRGG I & PRGG II, kinerja, penilai interaktif, hapus (22 Nov 2026)
-- 1) MATA KULIAH. Kurikulum baru punya PRGG I (semester 7) dan PRGG II (semester 8).
--    Kelompoknya SAMA (satu daftar kelompok per periode/angkatan), tetapi masing-masing
--    punya penilaian, rubrik/PI, nilai akhir & huruf sendiri — TIDAK digabung.
--    Tabel baru sipintas.prgg_mk (periode → PRGG I, PRGG II); prgg_komponen & prgg_butir
--    kini milik satu mata kuliah (mk_id). Periode lama (2025/2026) = satu mk "PRGG".
--    Periode baru otomatis berisi PRGG I & PRGG II; rubrik sementara disamakan (disalin).
--    Satu dosen satu peran per kelompok PER MATA KULIAH (boleh membimbing PRGG I & II).
-- 2) KINERJA. Policy baca prgg_* memanggil fungsi per BARIS dan view v_prgg_rekap menghitung
--    semua periode sebelum disaring (rekap 136 mahasiswa ±1,7 detik, terus tumbuh tiap tahun).
--    Kini policy berbasis himpunan (dihitung sekali per query, pola KK/KP) dan rekap lewat
--    RPC sipintas.prgg_rekap(mk) / prgg_capaian(mk) yang menyaring di awal.
--    View v_prgg_nilai_komponen & v_prgg_rekap dihapus (diganti RPC).
-- 3) CSV kelompok hanya: kelompok, nim, nama, email, judul. Pembimbing & penguji diatur admin
--    (RPC prgg_atur_penilai, banyak sekaligus); tautan dokumen diisi di sistem (admin/pembimbing).
-- 4) Hapus kelompok (prgg_hapus_kelompok) & hapus periode (prgg_hapus_periode), konfirmasi ketik.
-- Jalankan SETELAH 20261120000300_prgg.sql (+ impor 12). Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- 1. mata kuliah
create table if not exists sipintas.prgg_mk (
  id           integer generated always as identity primary key,
  periode_id   uuid not null references sipintas.prgg_periode(id) on delete cascade,
  kode         text not null check (kode ~ '^[a-z][a-z0-9_]*$'),   -- prgg (kurikulum lama), prgg1, prgg2
  nama         text not null check (btrim(nama) <> ''),           -- PRGG, PRGG I, PRGG II
  urutan       smallint not null,
  semester_ke  smallint check (semester_ke between 1 and 14),     -- 7 untuk PRGG I, 8 untuk PRGG II
  catatan      text,
  unique (periode_id, kode),
  unique (periode_id, urutan),
  unique (id, periode_id)
);
comment on table sipintas.prgg_mk is 'Mata kuliah PRGG dalam satu periode: PRGG I & PRGG II (kurikulum baru) atau PRGG (lama). Kelompok dipakai bersama; nilai terpisah.';

alter table sipintas.prgg_komponen add column if not exists mk_id integer;
alter table sipintas.prgg_butir    add column if not exists mk_id integer;

-- isi data lama: setiap periode yang belum punya mk → satu mk "PRGG"
insert into sipintas.prgg_mk (periode_id, kode, nama, urutan)
select p.id, 'prgg', 'PRGG', 1 from sipintas.prgg_periode p
where not exists (select 1 from sipintas.prgg_mk m where m.periode_id = p.id);
update sipintas.prgg_komponen k set mk_id = m.id from sipintas.prgg_mk m
 where k.mk_id is null and m.periode_id = k.periode_id and m.urutan = 1;
update sipintas.prgg_butir b set mk_id = m.id from sipintas.prgg_mk m
 where b.mk_id is null and m.periode_id = b.periode_id and m.urutan = 1;
alter table sipintas.prgg_komponen alter column mk_id set not null;
alter table sipintas.prgg_butir    alter column mk_id set not null;

alter table sipintas.prgg_komponen drop constraint if exists prgg_komponen_mk_fk;
alter table sipintas.prgg_komponen add constraint prgg_komponen_mk_fk
  foreign key (mk_id, periode_id) references sipintas.prgg_mk (id, periode_id) on delete cascade;
alter table sipintas.prgg_butir drop constraint if exists prgg_butir_mk_fk;
alter table sipintas.prgg_butir add constraint prgg_butir_mk_fk
  foreign key (mk_id, periode_id) references sipintas.prgg_mk (id, periode_id) on delete cascade;
alter table sipintas.prgg_komponen drop constraint if exists prgg_komponen_periode_id_kode_key;
alter table sipintas.prgg_komponen drop constraint if exists prgg_komponen_periode_id_urutan_key;
alter table sipintas.prgg_butir    drop constraint if exists prgg_butir_periode_id_no_key;
alter table sipintas.prgg_komponen drop constraint if exists prgg_komponen_mk_kode_key;
alter table sipintas.prgg_komponen add constraint prgg_komponen_mk_kode_key unique (mk_id, kode);
alter table sipintas.prgg_komponen drop constraint if exists prgg_komponen_mk_urutan_key;
alter table sipintas.prgg_komponen add constraint prgg_komponen_mk_urutan_key unique (mk_id, urutan);
alter table sipintas.prgg_butir drop constraint if exists prgg_butir_mk_no_key;
alter table sipintas.prgg_butir add constraint prgg_butir_mk_no_key unique (mk_id, no);
create index if not exists prgg_komponen_mk on sipintas.prgg_komponen (mk_id);
create index if not exists prgg_butir_mk on sipintas.prgg_butir (mk_id);
create index if not exists prgg_penilaian_komponen on sipintas.prgg_penilaian (komponen_id);

drop trigger if exists trg_audit on sipintas.prgg_mk;
create trigger trg_audit after insert or update or delete on sipintas.prgg_mk for each row execute function private.catat_audit();

-- Satu dosen satu peran per kelompok PER MATA KULIAH (deferred: tukar peran tetap bisa)
create or replace function private.prgg_cek_peran_unik()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from sipintas.prgg_penilaian p
             join sipintas.prgg_komponen k on k.id = p.komponen_id
             where p.kelompok_id = new.kelompok_id and p.penilai_id = new.penilai_id and p.id <> new.id
               and k.mk_id = (select x.mk_id from sipintas.prgg_komponen x where x.id = new.komponen_id)) then
    raise exception 'Dosen ini sudah memegang peran lain di kelompok yang sama untuk mata kuliah ini (pembimbing/penguji harus berbeda).'
      using errcode = '23505';
  end if;
  return null;
end $$;
drop trigger if exists trg_prgg_peran_unik on sipintas.prgg_penilaian;
create constraint trigger trg_prgg_peran_unik after insert or update of penilai_id, kelompok_id, komponen_id on sipintas.prgg_penilaian
  deferrable initially deferred for each row execute function private.prgg_cek_peran_unik();

-- ---------------------------------------------------------------- 2. kinerja RLS (himpunan, sekali per query)
create or replace function private.prgg_kelompok_saya()
returns setof uuid language sql stable security definer set search_path = '' rows 20 as $$
  select distinct p.kelompok_id from sipintas.prgg_penilaian p where p.penilai_id = private.orang_saya()
$$;
create or replace function private.prgg_penilaian_saya()
returns setof uuid language sql stable security definer set search_path = '' rows 20 as $$
  select p.id from sipintas.prgg_penilaian p where p.penilai_id = private.orang_saya()
$$;

alter table sipintas.prgg_mk enable row level security;
drop policy if exists prgg_mk_baca on sipintas.prgg_mk;
create policy prgg_mk_baca on sipintas.prgg_mk for select to authenticated using ((select private.orang_saya()) is not null);
drop policy if exists prgg_mk_tulis on sipintas.prgg_mk;
create policy prgg_mk_tulis on sipintas.prgg_mk for update to authenticated
  using ((select private.prgg_admin())) with check ((select private.prgg_admin()));
revoke all on sipintas.prgg_mk from public, anon, authenticated;
grant select on sipintas.prgg_mk to authenticated;
grant update (nama, semester_ke, catatan) on sipintas.prgg_mk to authenticated;
grant all on sipintas.prgg_mk to service_role;

drop policy if exists prgg_kelompok_baca on sipintas.prgg_kelompok;
create policy prgg_kelompok_baca on sipintas.prgg_kelompok for select to authenticated
  using ((select private.prgg_pantau()) or id in (select private.prgg_kelompok_saya()));
drop policy if exists prgg_anggota_baca on sipintas.prgg_anggota;
create policy prgg_anggota_baca on sipintas.prgg_anggota for select to authenticated
  using ((select private.prgg_pantau()) or kelompok_id in (select private.prgg_kelompok_saya()));
drop policy if exists prgg_penilaian_baca on sipintas.prgg_penilaian;
create policy prgg_penilaian_baca on sipintas.prgg_penilaian for select to authenticated
  using ((select private.prgg_pantau()) or kelompok_id in (select private.prgg_kelompok_saya()));
drop policy if exists prgg_nilai_baca on sipintas.prgg_nilai;
create policy prgg_nilai_baca on sipintas.prgg_nilai for select to authenticated
  using ((select private.prgg_pantau()) or penilaian_id in (select private.prgg_penilaian_saya()));

-- ---------------------------------------------------------------- 3. view (dibuat ulang dengan kolom mata kuliah)
drop view if exists sipintas.v_prgg_rekap;
drop view if exists sipintas.v_prgg_nilai_komponen;
drop view if exists sipintas.v_prgg_pi;
drop view if exists sipintas.v_prgg_kartu;
drop view if exists sipintas.v_prgg_kelompok;
drop view if exists sipintas.v_prgg_penilaian;
drop view if exists sipintas.v_prgg_komponen;

create view sipintas.v_prgg_komponen with (security_invoker = true) as
select k.id, k.periode_id, k.mk_id, m.kode as mk_kode, m.nama as mk_nama, m.urutan as mk_urutan,
       k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, k.dibuka, k.petunjuk,
       (select count(*) from sipintas.prgg_butir b where b.mk_id = k.mk_id)::int as jumlah_butir,
       (select sum(x.bobot) from sipintas.prgg_komponen x where x.mk_id = k.mk_id) as total_bobot_mk
from sipintas.prgg_komponen k join sipintas.prgg_mk m on m.id = k.mk_id;

create view sipintas.v_prgg_penilaian with (security_invoker = true) as
select p.id, kl.periode_id, p.kelompok_id, kl.no as kelompok_no, kl.judul,
       k.mk_id, m.kode as mk_kode, m.nama as mk_nama, m.urutan as mk_urutan,
       p.komponen_id, k.kode as komponen_kode, k.nama as komponen_nama, k.urutan as komponen_urutan,
       k.peran_penilai, k.dibuka,
       p.penilai_id, coalesce(d.nama_gelar, o.nama) as penilai_nama, d.kode_dosen as penilai_kode, o.email as penilai_email,
       p.tanggal, p.dikunci, p.dikirim_at, p.diisi_oleh, p.sumber, p.catatan, p.updated_at,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = p.kelompok_id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.prgg_butir b where b.mk_id = k.mk_id)::int as jumlah_butir,
       (select count(*) from sipintas.prgg_nilai n
          join sipintas.prgg_anggota a on a.kelompok_id = p.kelompok_id and a.mahasiswa_id = n.mahasiswa_id and a.status = 'aktif'
         where n.penilaian_id = p.id)::int as jumlah_terisi,
       case when p.dikunci then 'final'
            when exists (select 1 from sipintas.prgg_nilai n where n.penilaian_id = p.id) then 'draf'
            else 'belum' end as status
from sipintas.prgg_penilaian p
join sipintas.prgg_kelompok kl on kl.id = p.kelompok_id
join sipintas.prgg_komponen k on k.id = p.komponen_id
join sipintas.prgg_mk m on m.id = k.mk_id
left join core.orang o on o.id = p.penilai_id
left join core.dosen d on d.orang_id = p.penilai_id;

create view sipintas.v_prgg_kelompok with (security_invoker = true) as
select kl.id, kl.periode_id, kl.no, kl.judul,
       kl.link_proposal, kl.link_lap_pendahuluan, kl.link_lap_antara, kl.link_lap_akhir, kl.link_poster, kl.link_produk,
       kl.catatan, kl.updated_at,
       (select string_agg(distinct v.penilai_nama, '; ') from sipintas.v_prgg_penilaian v
         where v.kelompok_id = kl.id and v.komponen_kode = 'pembimbing') as pembimbing,
       (select jsonb_agg(jsonb_build_object('penilaian_id', v.id, 'mk', v.mk_kode, 'mk_nama', v.mk_nama, 'komponen', v.komponen_kode,
                                            'peran', v.peran_penilai, 'penilai_id', v.penilai_id, 'nama', v.penilai_nama,
                                            'kode', v.penilai_kode, 'status', v.status, 'tanggal', v.tanggal)
                         order by v.mk_urutan, v.komponen_urutan)
          from sipintas.v_prgg_penilaian v where v.kelompok_id = kl.id) as penilai,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = kl.id and a.status = 'aktif')::int as jumlah_anggota,
       (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = kl.id and a.status = 'mundur')::int as jumlah_mundur
from sipintas.prgg_kelompok kl;

create view sipintas.v_prgg_kartu with (security_invoker = true) as
select v.*, per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       kl.link_proposal, kl.link_lap_pendahuluan, kl.link_lap_antara, kl.link_lap_akhir, kl.link_poster, kl.link_produk,
       (select x.penilai_nama from sipintas.v_prgg_penilaian x
         where x.kelompok_id = v.kelompok_id and x.mk_id = v.mk_id and x.komponen_kode = 'pembimbing') as pembimbing,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status)
                         order by a.urutan nulls last, o.nama)
          from sipintas.prgg_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.kelompok_id) as anggota
from sipintas.v_prgg_penilaian v
join sipintas.prgg_periode per on per.id = v.periode_id
join sipintas.prgg_kelompok kl on kl.id = v.kelompok_id
where v.penilai_id = private.orang_saya() and v.dibuka;

grant select on sipintas.v_prgg_komponen, sipintas.v_prgg_penilaian, sipintas.v_prgg_kelompok, sipintas.v_prgg_kartu to authenticated;

-- ---------------------------------------------------------------- 4. rekap & capaian (RPC, satu mata kuliah)
create or replace function sipintas.prgg_rekap(p_mk_id integer)
returns table (kelompok_id uuid, kelompok_no smallint, judul text, pembimbing_kode text, pembimbing_nama text,
               mahasiswa_id uuid, nim text, nama text, status text,
               komponen jsonb, lengkap boolean, semua_final boolean, nilai_akhir numeric, huruf text)
language sql stable security definer set search_path = '' as $$
  with ok as (select private.prgg_pantau() as boleh),
  mk as (select m.id, m.periode_id from sipintas.prgg_mk m, ok where m.id = p_mk_id and ok.boleh),
  kom as (
    select k.id, k.kode, k.bobot,
           (select sum(b.bobot) from sipintas.prgg_butir b where b.mk_id = k.mk_id) as sb,
           (select count(*) from sipintas.prgg_butir b where b.mk_id = k.mk_id)::int as nb
    from sipintas.prgg_komponen k where k.mk_id in (select id from mk)),
  kel as (select kl.id, kl.no, kl.judul from sipintas.prgg_kelompok kl where kl.periode_id in (select periode_id from mk)),
  ang as (
    select a.kelompok_id, a.mahasiswa_id, a.status from sipintas.prgg_anggota a
    where a.periode_id in (select periode_id from mk)),
  pen as (
    select p.id, p.kelompok_id, p.komponen_id, p.dikunci, p.penilai_id from sipintas.prgg_penilaian p
    where p.komponen_id in (select id from kom)),
  nil as (
    select n.penilaian_id, n.mahasiswa_id, count(*)::int as terisi, sum(b.bobot * n.skor) as sbs, sum(b.bobot) as sbi
    from sipintas.prgg_nilai n join sipintas.prgg_butir b on b.id = n.butir_id
    where n.penilaian_id in (select id from pen)
    group by n.penilaian_id, n.mahasiswa_id),
  per as (
    select ang.kelompok_id, ang.mahasiswa_id, kom.kode, kom.nb,
           coalesce(nil.terisi, 0) as terisi, coalesce(pen.dikunci, false) as final,
           round(nil.sbs / nullif(nil.sbi, 0), 2) as nilai,
           nil.sbs / nullif(kom.sb, 0) * kom.bobot / 100 as kontribusi
    from ang cross join kom
    left join pen on pen.kelompok_id = ang.kelompok_id and pen.komponen_id = kom.id
    left join nil on nil.penilaian_id = pen.id and nil.mahasiswa_id = ang.mahasiswa_id),
  agg as (
    select per.kelompok_id, per.mahasiswa_id,
           jsonb_object_agg(per.kode, jsonb_build_object('nilai', per.nilai, 'kontribusi', round(per.kontribusi, 4),
              'terisi', per.terisi, 'jumlah_butir', per.nb, 'final', per.final)) as komponen,
           bool_and(per.terisi = per.nb) as lengkap, bool_and(per.final) as semua_final, sum(per.kontribusi) as total
    from per group by per.kelompok_id, per.mahasiswa_id),
  pemb as (
    select pen.kelompok_id, pen.penilai_id from pen join kom on kom.id = pen.komponen_id where kom.kode = 'pembimbing')
  select kel.id, kel.no, kel.judul, d.kode_dosen, coalesce(d.nama_gelar, od.nama),
         ang.mahasiswa_id, m.nim, o.nama, ang.status,
         agg.komponen, agg.lengkap and ang.status = 'aktif', agg.semua_final,
         case when agg.lengkap and ang.status = 'aktif' then round(agg.total, 2) end,
         case when agg.lengkap and ang.status = 'aktif' then sipintas.huruf(agg.total, 'prgg') end
  from ang join kel on kel.id = ang.kelompok_id
  join agg on agg.kelompok_id = ang.kelompok_id and agg.mahasiswa_id = ang.mahasiswa_id
  join core.orang o on o.id = ang.mahasiswa_id join core.mahasiswa m on m.orang_id = ang.mahasiswa_id
  left join pemb on pemb.kelompok_id = kel.id
  left join core.dosen d on d.orang_id = pemb.penilai_id left join core.orang od on od.id = pemb.penilai_id
  order by kel.no, o.nama
$$;

-- Capaian per butir (CPMK/PI) per mahasiswa aktif = rerata berbobot peran → SIPORTO
create or replace function sipintas.prgg_capaian(p_mk_id integer)
returns table (kelompok_no smallint, mahasiswa_id uuid, nim text, nama text, butir_no smallint, pi text, skor numeric, jumlah_penilai int)
language sql stable security definer set search_path = '' as $$
  with ok as (select private.prgg_pantau() as boleh),
  kom as (select k.id, k.bobot from sipintas.prgg_komponen k, ok where k.mk_id = p_mk_id and ok.boleh),
  pen as (select p.id, p.kelompok_id, p.komponen_id from sipintas.prgg_penilaian p where p.komponen_id in (select id from kom))
  select kl.no, a.mahasiswa_id, m.nim, o.nama, b.no, b.pi,
         round(sum(kom.bobot * n.skor) / nullif(sum(kom.bobot), 0), 2), count(n.skor)::int
  from pen join kom on kom.id = pen.komponen_id
  join sipintas.prgg_nilai n on n.penilaian_id = pen.id
  join sipintas.prgg_anggota a on a.kelompok_id = pen.kelompok_id and a.mahasiswa_id = n.mahasiswa_id and a.status = 'aktif'
  join sipintas.prgg_kelompok kl on kl.id = pen.kelompok_id
  join sipintas.prgg_butir b on b.id = n.butir_id
  join core.orang o on o.id = a.mahasiswa_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
  group by kl.no, a.mahasiswa_id, m.nim, o.nama, b.no, b.pi
  order by kl.no, o.nama, b.no
$$;

-- ---------------------------------------------------------------- 5. kirim nilai (butir milik mata kuliah komponen)
create or replace function sipintas.prgg_kirim_nilai(
  p_penilaian_id uuid, p_skor jsonb, p_final boolean default false, p_tanggal date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_admin boolean := private.prgg_admin();
  v       record;
  m       record;
  b       record;
  v_mhs   uuid;
  v_butir integer;
  v_skor  numeric;
  v_kurang integer;
begin
  if v_me is null then raise exception 'Belum login.' using errcode = '42501'; end if;
  select p.*, k.dibuka, k.periode_id, k.mk_id, per.dikunci as per_dikunci
    into v
  from sipintas.prgg_penilaian p
  join sipintas.prgg_komponen k on k.id = p.komponen_id
  join sipintas.prgg_periode per on per.id = k.periode_id
  where p.id = p_penilaian_id
  for update of p;
  if not found then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;
  if not v_admin then
    if v.penilai_id is distinct from v_me then
      raise exception 'Anda bukan penilai kelompok ini untuk peran tersebut.' using errcode = '42501';
    end if;
    if not v.dibuka then raise exception 'Penilaian untuk peran ini belum/tidak dibuka.' using errcode = '55000'; end if;
  end if;
  if v.per_dikunci then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if v.dikunci then raise exception 'Nilai sudah final. Minta admin PRGG membuka kunci bila perlu diubah.' using errcode = '55000'; end if;
  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;

  for m in select key, value from jsonb_each(p_skor) loop
    begin v_mhs := m.key::uuid;
    exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
    if not exists (select 1 from sipintas.prgg_anggota a
                   where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
      raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
    end if;
    if jsonb_typeof(m.value) <> 'object' then raise exception 'Format skor tidak valid.' using errcode = '22023'; end if;
    for b in select key, value from jsonb_each(m.value) loop
      begin v_butir := b.key::integer;
      exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.prgg_butir x where x.id = v_butir and x.mk_id = v.mk_id) then
        raise exception 'Butir % bukan bagian rubrik mata kuliah ini.', b.key using errcode = '22023';
      end if;
      if b.value is null or jsonb_typeof(b.value) = 'null' or (jsonb_typeof(b.value) = 'string' and btrim(b.value #>> '{}') = '') then
        delete from sipintas.prgg_nilai n where n.penilaian_id = v.id and n.mahasiswa_id = v_mhs and n.butir_id = v_butir;
        continue;
      end if;
      begin v_skor := replace(b.value #>> '{}', ',', '.')::numeric;
      exception when others then raise exception 'Skor harus angka 0–100.' using errcode = '22023'; end;
      if v_skor < 0 or v_skor > 100 then raise exception 'Skor harus 0–100 (ditemukan %).', v_skor using errcode = '22023'; end if;
      insert into sipintas.prgg_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
      values (v.id, v_mhs, v_butir, round(v_skor, 2))
      on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    end loop;
  end loop;

  if p_final then
    select count(*) into v_kurang
    from sipintas.prgg_anggota a cross join sipintas.prgg_butir bt
    where a.kelompok_id = v.kelompok_id and a.status = 'aktif' and bt.mk_id = v.mk_id
      and not exists (select 1 from sipintas.prgg_nilai n
                      where n.penilaian_id = v.id and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bt.id);
    if v_kurang > 0 then
      raise exception 'Masih ada % skor kosong. Lengkapi semua butir untuk semua anggota sebelum mengirim.', v_kurang
        using errcode = '22023';
    end if;
  end if;

  update sipintas.prgg_penilaian set
    dikunci    = p_final,
    dikirim_at = case when p_final then now() else dikirim_at end,
    tanggal    = case when p_final then coalesce(p_tanggal, tanggal, private.kk_hari_ini()) else coalesce(p_tanggal, tanggal) end,
    diisi_oleh = v_me,
    sumber     = case when v.penilai_id = v_me then 'sipintas' else 'admin' end
  where id = v.id;

  return (select to_jsonb(x) from sipintas.v_prgg_penilaian x where x.id = v.id);
end $$;

-- ---------------------------------------------------------------- 6. periode baru: PRGG I & PRGG II
-- p_struktur = 'prgg12' (kurikulum baru: PRGG I sem. 7 & PRGG II sem. 8) atau 'prgg' (satu mata kuliah).
-- Peran, bobot & rubrik disalin dari periode sumber (mata kuliah berkode sama, atau mata kuliah pertama).
drop function if exists sipintas.prgg_buat_periode(text, text, uuid, text, date, date);
create or replace function sipintas.prgg_buat_periode(
  p_kode text, p_nama text, p_salin_dari uuid default null, p_semester text default null,
  p_tanggal_mulai date default null, p_tanggal_selesai date default null, p_struktur text default 'prgg12')
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_src uuid := p_salin_dari; s record; v_mk integer; v_src_mk integer;
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  if p_struktur not in ('prgg12', 'prgg') then raise exception 'Struktur tidak dikenal.' using errcode = '22023'; end if;
  insert into sipintas.prgg_periode (kode, nama, semester, tanggal_mulai, tanggal_selesai)
  values (btrim(p_kode), btrim(p_nama), p_semester, p_tanggal_mulai, p_tanggal_selesai)
  returning id into v_id;
  if v_src is null then
    select p.id into v_src from sipintas.prgg_periode p where p.id <> v_id
    order by coalesce(p.tanggal_mulai, p.created_at::date) desc, p.created_at desc limit 1;
  end if;
  for s in select * from (values ('prgg1', 'PRGG I', 1, 7), ('prgg2', 'PRGG II', 2, 8), ('prgg', 'PRGG', 1, null::int)) t(kode, nama, urutan, sem)
           where (p_struktur = 'prgg12' and t.kode <> 'prgg') or (p_struktur = 'prgg' and t.kode = 'prgg') loop
    insert into sipintas.prgg_mk (periode_id, kode, nama, urutan, semester_ke) values (v_id, s.kode, s.nama, s.urutan, s.sem)
    returning id into v_mk;
    select m.id into v_src_mk from sipintas.prgg_mk m where m.periode_id = v_src
    order by (m.kode = s.kode) desc, m.urutan limit 1;
    insert into sipintas.prgg_komponen (periode_id, mk_id, kode, nama, urutan, bobot, peran_penilai, dibuka, petunjuk)
    select v_id, v_mk, k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, false, k.petunjuk
    from sipintas.prgg_komponen k where k.mk_id = v_src_mk order by k.urutan;
    insert into sipintas.prgg_butir (periode_id, mk_id, no, pi, clo, uraian, rubrik, bobot)
    select v_id, v_mk, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.bobot from sipintas.prgg_butir b where b.mk_id = v_src_mk;
  end loop;
  return v_id;
end $$;

-- ---------------------------------------------------------------- 7. penilai interaktif (banyak sekaligus)
-- p_data = [ { "kelompok_id": "…", "komponen_id": 12, "penilai_id": "…" | null }, … ]
-- null menghapus penugasan yang belum punya nilai. Penilaian final dilewati (galat).
create or replace function sipintas.prgg_atur_penilai(p_periode_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_kel uuid; v_komp int; v_pen uuid; v_ada record; n int := 0; galat jsonb := '[]';
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  if private.prgg_periode_terkunci(p_periode_id) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for r in select value from jsonb_array_elements(p_data) loop
    begin
      v_kel := (r ->> 'kelompok_id')::uuid; v_komp := (r ->> 'komponen_id')::int; v_pen := nullif(r ->> 'penilai_id', '')::uuid;
    exception when others then raise exception 'Format tidak valid.' using errcode = '22023'; end;
    if not exists (select 1 from sipintas.prgg_kelompok where id = v_kel and periode_id = p_periode_id)
       or not exists (select 1 from sipintas.prgg_komponen where id = v_komp and periode_id = p_periode_id) then
      raise exception 'Kelompok/peran tidak termasuk periode ini.' using errcode = '22023';
    end if;
    if v_pen is not null and not exists (select 1 from core.dosen d where d.orang_id = v_pen)
       and not exists (select 1 from core.tamu g where g.orang_id = v_pen) then
      raise exception 'Penilai harus dosen atau tamu terdaftar.' using errcode = '22023';
    end if;
    select p.*, kl.no, k.peran_penilai as peran, m.nama as mk into v_ada from sipintas.prgg_penilaian p
      join sipintas.prgg_kelompok kl on kl.id = p.kelompok_id join sipintas.prgg_komponen k on k.id = p.komponen_id
      join sipintas.prgg_mk m on m.id = k.mk_id
     where p.kelompok_id = v_kel and p.komponen_id = v_komp;
    if found then
      if v_ada.penilai_id is not distinct from v_pen then continue; end if;
      if v_ada.dikunci then
        galat := galat || jsonb_build_object('pesan', format('Kelompok %s – %s %s: nilai sudah final; buka kunci dulu untuk mengganti penilai.', v_ada.no, v_ada.mk, v_ada.peran));
        continue;
      end if;
      if v_pen is null then
        if exists (select 1 from sipintas.prgg_nilai where penilaian_id = v_ada.id) then
          galat := galat || jsonb_build_object('pesan', format('Kelompok %s – %s %s: sudah ada skor; penugasan tidak dihapus.', v_ada.no, v_ada.mk, v_ada.peran));
          continue;
        end if;
        delete from sipintas.prgg_penilaian where id = v_ada.id;
      else
        update sipintas.prgg_penilaian set penilai_id = v_pen where id = v_ada.id;
      end if;
    elsif v_pen is not null then
      insert into sipintas.prgg_penilaian (kelompok_id, komponen_id, penilai_id) values (v_kel, v_komp, v_pen);
    else
      continue;
    end if;
    n := n + 1;
  end loop;
  -- keunikan peran diperiksa sekarang agar galatnya kembali ke pemanggil (bukan saat commit)
  set constraints sipintas.trg_prgg_peran_unik immediate;
  return jsonb_build_object('diubah', n, 'galat', galat);
end $$;

-- ---------------------------------------------------------------- 8. impor CSV: kelompok, nim, nama, email, judul
--   p_baris = [ { "baris": 2, "kelompok": "1", "nim": "…", "nama": "…", "email": "…", "judul": "…" }, … ]
--   Judul cukup di satu baris kelompok (bila berbeda dipakai baris pertama, ada peringatan).
--   p_simpan = false → pratinjau. p_ganti = true → anggota periode yang tidak ada di file dikeluarkan
--   (atau ditandai "mundur" bila sudah punya nilai). Tidak menyimpan apa pun bila ada galat.
create or replace function sipintas.prgg_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; i int := 0; v_baris int; v_kel int; v_nim text; v_nama text; v_email text; v_judul text; v_mhs uuid; v_teks text;
  v_ada record; v_kid uuid; g record; v_n int;
  galat jsonb := '[]'; warn jsonb := '[]';
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0; n_judul int := 0;
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.prgg_periode where id = p_periode_id) then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.prgg_periode_terkunci(p_periode_id) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists prgg_imp (baris int, kelompok int, nim text, nama text, email text, judul text, mahasiswa_id uuid) on commit drop;
  truncate pg_temp.prgg_imp;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    if jsonb_typeof(r) <> 'object' then galat := galat || jsonb_build_object('baris', i + 1, 'pesan', 'Baris tidak valid'); continue; end if;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1–999)', v_teks)); continue;
    end if;
    v_kel := v_teks::int;
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 22/498460/TK/54677', r ->> 'nim')); continue;
    end if;
    if exists (select 1 from pg_temp.prgg_imp t where t.nim = v_nim) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali di file', v_nim)); continue;
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(r ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(r ->> 'email', ''))), '');
    v_judul := nullif(btrim(regexp_replace(coalesce(r ->> 'judul', ''), '\s+', ' ', 'g')), '');
    if v_judul is not null and length(v_judul) > 500 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', 'Judul terlalu panjang (maks. 500 karakter)'); continue;
    end if;
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email "%s" tidak valid', v_email)); continue;
    end if;
    select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
    if v_mhs is null then
      if v_nama is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s belum terdaftar; kolom nama wajib diisi', v_nim)); continue;
      end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email %s sudah dipakai orang lain', v_email)); continue;
      end if;
      v_teks := (select string_agg(m.nim, ', ') from core.mahasiswa m
                 where m.niu = split_part(v_nim, '/', 2)
                    or (split_part(m.nim, '/', 1) = split_part(v_nim, '/', 1) and split_part(m.nim, '/', 3) = split_part(v_nim, '/', 3)
                        and split_part(m.nim, '/', 4) = split_part(v_nim, '/', 4)));
      if v_teks is not null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan',
                   format('NIM %s belum terdaftar, tetapi mirip dengan %s — kemungkinan salah ketik NIM', v_nim, v_teks)); continue;
      end if;
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Mahasiswa baru akan dibuat: %s – %s', v_nim, v_nama));
    elsif v_nama is not null and lower(v_nama) <> lower((select o.nama from core.orang o where o.id = v_mhs)) then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan',
                format('Nama di file "%s" berbeda dengan data "%s" (dipakai data yang ada)', v_nama, (select o.nama from core.orang o where o.id = v_mhs)));
    end if;
    insert into pg_temp.prgg_imp values (v_baris, v_kel, v_nim, v_nama, v_email, v_judul, v_mhs);
  end loop;

  -- judul per kelompok harus seragam bila diisi berulang
  for g in select t.kelompok, count(distinct t.judul) as n from pg_temp.prgg_imp t where t.judul is not null group by t.kelompok having count(distinct t.judul) > 1 loop
    warn := warn || jsonb_build_object('baris', null, 'pesan', format('Kelompok %s: judul berbeda antar baris; dipakai judul baris pertama', g.kelompok));
  end loop;
  -- pindah kelompok / keluar
  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.prgg_imp t
           join sipintas.prgg_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.prgg_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
               join core.mahasiswa m on m.orang_id = n.mahasiswa_id where p.kelompok_id = g.kelompok_id and m.nim = g.nim) then
      galat := galat || jsonb_build_object('baris', g.baris, 'pesan',
                 format('%s sudah punya nilai di kelompok %s; tidak bisa dipindah ke kelompok %s', g.nim, g.no_lama, g.kelompok));
    else
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan', format('%s dipindah dari kelompok %s ke %s', g.nim, g.no_lama, g.kelompok));
    end if;
  end loop;
  if p_ganti then
    for g in select kl.no, m.nim,
                    exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.prgg_anggota a join sipintas.prgg_kelompok kl on kl.id = a.kelompok_id
             join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.prgg_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('%s (kelompok %s) tidak ada di file → %s', g.nim, g.no,
                case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.prgg_imp), 'kelompok', (select count(distinct kelompok) from pg_temp.prgg_imp),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.prgg_imp t
                           where not exists (select 1 from sipintas.prgg_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.prgg_imp where mahasiswa_id is null),
         'judul', (select count(distinct kelompok) from pg_temp.prgg_imp where judul is not null)),
      'galat', galat, 'peringatan', warn);
  end if;

  for g in select t.kelompok, (select x.judul from pg_temp.prgg_imp x where x.kelompok = t.kelompok and x.judul is not null order by x.baris limit 1) as judul
           from (select distinct kelompok from pg_temp.prgg_imp) t order by 1 loop
    select kl.id into v_kid from sipintas.prgg_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    if v_kid is null then
      insert into sipintas.prgg_kelompok (periode_id, no, judul) values (p_periode_id, g.kelompok, g.judul);
      n_kel_baru := n_kel_baru + 1;
      if g.judul is not null then n_judul := n_judul + 1; end if;
    elsif g.judul is not null then
      update sipintas.prgg_kelompok set judul = g.judul where id = v_kid and judul is distinct from g.judul;
      get diagnostics v_n = row_count; n_judul := n_judul + v_n;
    end if;
  end loop;
  for g in select * from pg_temp.prgg_imp t order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama, catatan) values (g.email, g.nama, 'Dibuat oleh impor kelompok PRGG') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    select kl.id into v_kid from sipintas.prgg_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    select a.* into v_ada from sipintas.prgg_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.prgg_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      delete from sipintas.prgg_anggota a where a.kelompok_id = v_ada.kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.prgg_anggota a where a.kelompok_id = v_kid));
      n_pindah := n_pindah + 1;
    elsif v_ada.status <> 'aktif' then
      update sipintas.prgg_anggota set status = 'aktif' where kelompok_id = v_kid and mahasiswa_id = v_mhs;
    end if;
    update pg_temp.prgg_imp set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;
  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.prgg_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.prgg_imp t where t.mahasiswa_id = a.mahasiswa_id) loop
      if g.ada_nilai then
        update sipintas.prgg_anggota set status = 'mundur' where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id and status <> 'mundur';
        n_mundur := n_mundur + 1;
      else
        delete from sipintas.prgg_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.prgg_imp), 'kelompok', (select count(distinct kelompok) from pg_temp.prgg_imp),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur, 'judul', n_judul),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------- 9. hapus kelompok / periode
-- Kelompok yang sudah punya skor hanya bisa dihapus dengan p_konfirmasi = 'HAPUS'.
create or replace function sipintas.prgg_hapus_kelompok(p_kelompok_id uuid, p_konfirmasi text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v record; n_skor int; n_ang int;
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  select k.* into v from sipintas.prgg_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.prgg_periode_terkunci(v.periode_id) then raise exception 'Periode PRGG sudah dikunci.' using errcode = '55000'; end if;
  select count(*) into n_skor from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id where p.kelompok_id = p_kelompok_id;
  select count(*) into n_ang from sipintas.prgg_anggota a where a.kelompok_id = p_kelompok_id;
  if n_skor > 0 and coalesce(btrim(p_konfirmasi), '') <> 'HAPUS' then
    raise exception 'Kelompok % sudah punya % skor. Ketik HAPUS untuk menghapus kelompok beserta nilainya.', v.no, n_skor using errcode = '22023';
  end if;
  delete from sipintas.prgg_nilai n using sipintas.prgg_penilaian p where n.penilaian_id = p.id and p.kelompok_id = p_kelompok_id;
  delete from sipintas.prgg_kelompok where id = p_kelompok_id;   -- anggota & penilaian ikut terhapus
  return jsonb_build_object('kelompok', v.no, 'anggota', n_ang, 'skor', n_skor);
end $$;

-- Periode hanya bisa dihapus bila tidak dikunci dan p_konfirmasi = kode periode (mis. "2026/2027").
create or replace function sipintas.prgg_hapus_periode(p_periode_id uuid, p_konfirmasi text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v record; n_kel int; n_ang int; n_skor int;
begin
  if not private.prgg_admin() then raise exception 'Hanya admin PRGG.' using errcode = '42501'; end if;
  select p.* into v from sipintas.prgg_periode p where p.id = p_periode_id;
  if not found then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if v.dikunci then raise exception 'Periode dikunci; buka kunci dulu sebelum menghapus.' using errcode = '55000'; end if;
  if coalesce(btrim(p_konfirmasi), '') <> v.kode then
    raise exception 'Ketik kode periode "%" untuk mengonfirmasi penghapusan.', v.kode using errcode = '22023';
  end if;
  select count(*) into n_kel from sipintas.prgg_kelompok k where k.periode_id = p_periode_id;
  select count(*) into n_ang from sipintas.prgg_anggota a where a.periode_id = p_periode_id;
  select count(*) into n_skor from sipintas.prgg_nilai n join sipintas.prgg_penilaian p on p.id = n.penilaian_id
    join sipintas.prgg_kelompok k on k.id = p.kelompok_id where k.periode_id = p_periode_id;
  delete from sipintas.prgg_nilai n using sipintas.prgg_penilaian p, sipintas.prgg_kelompok k
   where n.penilaian_id = p.id and p.kelompok_id = k.id and k.periode_id = p_periode_id;
  delete from sipintas.prgg_kelompok where periode_id = p_periode_id;
  delete from sipintas.prgg_periode where id = p_periode_id;     -- mata kuliah, peran & rubrik ikut terhapus
  return jsonb_build_object('periode', v.kode, 'kelompok', n_kel, 'anggota', n_ang, 'skor', n_skor);
end $$;

-- ---------------------------------------------------------------- grant
revoke execute on function sipintas.prgg_rekap(integer), sipintas.prgg_capaian(integer),
  sipintas.prgg_buat_periode(text, text, uuid, text, date, date, text), sipintas.prgg_atur_penilai(uuid, jsonb),
  sipintas.prgg_hapus_kelompok(uuid, text), sipintas.prgg_hapus_periode(uuid, text) from public, anon;
grant execute on function sipintas.prgg_rekap(integer), sipintas.prgg_capaian(integer),
  sipintas.prgg_buat_periode(text, text, uuid, text, date, date, text), sipintas.prgg_atur_penilai(uuid, jsonb),
  sipintas.prgg_hapus_kelompok(uuid, text), sipintas.prgg_hapus_periode(uuid, text) to authenticated;
revoke execute on all functions in schema private from public, anon;
grant execute on function private.prgg_kelompok_saya(), private.prgg_penilaian_saya(),
  private.prgg_admin(), private.prgg_pantau(), private.prgg_penilai_kelompok(uuid), private.prgg_boleh_lihat_kelompok(uuid),
  private.prgg_boleh_lihat_penilaian(uuid), private.prgg_periode_kelompok(uuid), private.prgg_periode_terkunci(uuid)
to authenticated;
grant execute on all functions in schema sipintas, private to service_role;

-- Pemeriksaan: setiap periode punya ≥1 mata kuliah; total bobot per mata kuliah = 100
select p.kode, m.nama as mk, sum(k.bobot) as total_bobot, (select count(*) from sipintas.prgg_butir b where b.mk_id = m.id) as butir
from sipintas.prgg_periode p join sipintas.prgg_mk m on m.periode_id = p.id join sipintas.prgg_komponen k on k.mk_id = m.id
group by p.kode, m.id, m.nama, m.urutan order by p.kode, m.urutan;
