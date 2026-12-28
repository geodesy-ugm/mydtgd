-- =====================================================================
-- SIPINTAS Kemah Kerja: tim polut (tim poligon utama) di Shift 1 (28 Des 2026)
-- Jalankan setelah 20261228001000_kk_pergantian_shift.sql. Aman dijalankan ulang; nilai yang sudah ada tidak berubah.
--
-- Di Shift 1 setiap kelompok mengirim satu utusan ke tim polut, yang mengukur kerangka kontrol utama (GNSS dan waterpas) terpisah dari
-- kelompoknya. Karena itu Shift 1-nya dinilai oleh penilai tim polut; di komponen lain ia dinilai bersama kelompoknya seperti biasa.
--   * kk_anggota.polut   : penanda anggota, paling banyak satu anggota aktif per kelompok.
--   * kk_penilaian.polut : penilaian Shift 1 untuk tim polut, di samping penilaian Shift 1 kelompok (butir dan bobot sama).
--   * Siapa dinilai di baris mana: Shift 1 -> anggota.polut = penilaian.polut; komponen lain -> semua anggota.
--     Kelompok tanpa tim polut (termasuk seluruh periode 2025/2026) dinilai persis seperti sebelumnya.
--   * Unggah CSV pertama menetapkan orang pertama tiap kelompok sebagai tim polut; admin dapat menggantinya di dialog kelompok.
--   * kk_kirim_polut menyimpan nilai beberapa orang tim polut sekaligus.
--   * Monitoring Progress tidak mencatat pekerjaan tim polut; penilai tim polut dapat mengisi presensi selama Shift 1.
-- =====================================================================

-- ---------------------------------------------------------------- 1. Kolom dan kunci
alter table sipintas.kk_anggota   add column if not exists polut boolean not null default false;
alter table sipintas.kk_penilaian add column if not exists polut boolean not null default false;
create unique index if not exists kk_anggota_polut on sipintas.kk_anggota (kelompok_id) where polut and status = 'aktif';
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'sipintas.kk_penilaian'::regclass and conname = 'kk_penilaian_kelompok_komponen_polut') then
    alter table sipintas.kk_penilaian add constraint kk_penilaian_kelompok_komponen_polut unique (kelompok_id, komponen_id, polut);
  end if;
end $$;
alter table sipintas.kk_penilaian drop constraint if exists kk_penilaian_kelompok_id_komponen_id_key;
grant insert (polut) on sipintas.kk_penilaian to authenticated;   -- tetap dibatasi RLS: hanya admin KK
comment on column sipintas.kk_anggota.polut is 'Tim poligon utama (utusan kelompok di Shift 1)';
comment on column sipintas.kk_penilaian.polut is 'Penilaian Shift 1 khusus tim polut';

-- ---------------------------------------------------------------- 2. Penjaga di tabel
create or replace function private.kk_cek_penilaian()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_kode text;
begin
  select k.kode into v_kode from sipintas.kk_komponen k
  where k.id = new.komponen_id and k.periode_id = private.kk_periode_kelompok(new.kelompok_id);
  if not found then
    raise exception 'Komponen tidak termasuk periode kelompok ini.' using errcode = '23514';
  end if;
  if new.polut and v_kode <> 'shift1' then
    raise exception 'Penilaian tim polut hanya ada pada Shift 1.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' and new.polut <> old.polut then
    raise exception 'Penilaian kelompok dan penilaian tim polut tidak dapat saling diubah.' using errcode = '23514';
  end if;
  if new.penilai_id is not null and not exists (select 1 from core.dosen d where d.orang_id = new.penilai_id)
                                and not exists (select 1 from core.tamu g where g.orang_id = new.penilai_id) then
    raise exception 'Penilai harus dosen atau tamu terdaftar.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' and old.dikunci and new.dikunci
     and (new.penilai_id is distinct from old.penilai_id or new.kelompok_id <> old.kelompok_id
          or new.komponen_id <> old.komponen_id) then
    raise exception 'Penilaian sudah final; buka kunci dulu sebelum mengganti penilai.' using errcode = '55000';
  end if;
  new.updated_at := now();
  return new;
end $$;

-- Penanda polut tidak boleh berubah selama skor Shift 1 mahasiswa itu tersimpan di baris yang lama
create or replace function private.kk_cek_polut()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.polut <> old.polut and exists (
       select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id join sipintas.kk_komponen k on k.id = p.komponen_id
        where p.kelompok_id = new.kelompok_id and n.mahasiswa_id = new.mahasiswa_id and k.kode = 'shift1' and p.polut <> new.polut) then
    raise exception 'Nilai Shift 1 % sudah tersimpan sebagai %, jadi penanda tim polutnya tidak dapat diubah.',
      (select o.nama from core.orang o where o.id = new.mahasiswa_id), case when old.polut then 'tim polut' else 'anggota kelompok, bukan tim polut' end using errcode = '23503';
  end if;
  return new;
end $$;
drop trigger if exists trg_kk_anggota_polut on sipintas.kk_anggota;
create trigger trg_kk_anggota_polut before update of polut on sipintas.kk_anggota for each row execute function private.kk_cek_polut();

-- Nama penilai tim polut suatu kelompok, supaya dosen Shift 1 kelompok itu tahu siapa yang menilai utusannya (baris penilaiannya sendiri tertutup RLS)
create or replace function private.kk_penilai_polut(p_kelompok uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(d.nama_gelar, o.nama) from sipintas.kk_penilaian p join core.orang o on o.id = p.penilai_id left join core.dosen d on d.orang_id = o.id
   where p.kelompok_id = p_kelompok and p.polut
$$;
revoke execute on function private.kk_cek_polut(), private.kk_penilai_polut(uuid) from public, anon, authenticated;
grant execute on function private.kk_penilai_polut(uuid) to authenticated;

-- ---------------------------------------------------------------- 3. View
create or replace view sipintas.v_kk_anggota with (security_invoker = true) as
select a.periode_id, a.kelompok_id, kl.no as kelompok_no, kl.lokasi, a.mahasiswa_id, m.nim, o.nama, o.email,
       a.urutan, a.status, a.nilai_tercatat, a.huruf_tercatat, a.catatan,
       coalesce(o.catatan, '') ~* '(kemah kerja|\mKK\M)' as data_kk,
       exists (select 1 from sipintas.kk_penilaian p join sipintas.kk_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
               where p.kelompok_id = a.kelompok_id) as ada_nilai,
       a.polut
from sipintas.kk_anggota a
join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id;

create or replace view sipintas.v_kk_penilaian with (security_invoker = true) as
select p.id, kl.periode_id, p.kelompok_id, kl.no as kelompok_no, kl.lokasi,
       p.komponen_id, k.kode as komponen_kode, k.nama || case when p.polut then ' (Tim Polut)' else '' end as komponen_nama, k.urutan as komponen_urutan,
       k.pengisi, case when p.polut then 'Penilai Tim Polut' else k.peran_penilai end as peran_penilai, k.dibuka,
       p.penilai_id, coalesce(d.nama_gelar, o.nama) as penilai_nama, d.kode_dosen as penilai_kode, o.email as penilai_email,
       p.tanggal, p.dikunci, p.dikirim_at, p.diisi_oleh, p.sumber, p.catatan, p.updated_at,
       (select count(*) from sipintas.kk_anggota a where a.kelompok_id = p.kelompok_id and a.status = 'aktif'
           and (k.kode <> 'shift1' or a.polut = p.polut))::int as jumlah_anggota,
       (select count(*) from sipintas.kk_butir b where b.komponen_id = p.komponen_id)::int as jumlah_butir,
       (select count(*) from sipintas.kk_nilai n
          join sipintas.kk_anggota a on a.kelompok_id = p.kelompok_id and a.mahasiswa_id = n.mahasiswa_id and a.status = 'aktif'
                                        and (k.kode <> 'shift1' or a.polut = p.polut)
         where n.penilaian_id = p.id)::int as jumlah_terisi,
       case when p.dikunci then 'final'
            when exists (select 1 from sipintas.kk_nilai n where n.penilaian_id = p.id) then 'draf'
            else 'belum' end as status,
       kl.lokasi_id,
       p.polut,
       case when k.kode = 'shift1' and not p.polut then private.kk_penilai_polut(p.kelompok_id) end as penilai_polut
from sipintas.kk_penilaian p
join sipintas.kk_kelompok kl on kl.id = p.kelompok_id
join sipintas.kk_komponen k on k.id = p.komponen_id
left join core.orang o on o.id = p.penilai_id
left join core.dosen d on d.orang_id = p.penilai_id;

create or replace view sipintas.v_kk_nilai_komponen with (security_invoker = true) as
select a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id as komponen_id, k.kode as komponen_kode, k.bobot,
       p.id as penilaian_id, p.dikunci as final,
       count(n.skor)::int as terisi,
       (select count(*) from sipintas.kk_butir b where b.komponen_id = k.id)::int as jumlah_butir,
       round(sum(b.bobot * n.skor) / nullif(sum(b.bobot) filter (where n.skor is not null), 0), 2) as nilai,
       sum(b.bobot * n.skor) / nullif((select sum(x.bobot) from sipintas.kk_butir x where x.komponen_id = k.id), 0)
         * k.bobot / 100 as kontribusi
from sipintas.kk_anggota a
join sipintas.kk_komponen k on k.periode_id = a.periode_id
left join sipintas.kk_penilaian p on p.kelompok_id = a.kelompok_id and p.komponen_id = k.id and p.polut = (a.polut and k.kode = 'shift1')
left join sipintas.kk_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
left join sipintas.kk_butir b on b.id = n.butir_id
group by a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id, k.kode, k.bobot, p.id, p.dikunci;

create or replace view sipintas.v_kk_rekap with (security_invoker = true) as
with x as (
  select nk.periode_id, nk.kelompok_id, nk.mahasiswa_id,
         jsonb_object_agg(nk.komponen_kode, jsonb_build_object(
            'nilai', nk.nilai, 'kontribusi', round(nk.kontribusi, 4), 'terisi', nk.terisi,
            'jumlah_butir', nk.jumlah_butir, 'final', coalesce(nk.final, false))) as komponen,
         bool_and(nk.terisi = nk.jumlah_butir) as lengkap,
         bool_and(coalesce(nk.final, false)) as semua_final,
         sum(nk.kontribusi) as total
  from sipintas.v_kk_nilai_komponen nk
  group by nk.periode_id, nk.kelompok_id, nk.mahasiswa_id
)
select a.periode_id, a.kelompok_no, a.lokasi, a.kelompok_id, a.mahasiswa_id, a.nim, a.nama, a.status,
       x.komponen, x.lengkap, x.semua_final,
       case when x.lengkap then round(x.total, 2) end as nilai_akhir,
       case when x.lengkap then sipintas.huruf(x.total, 'kk') end as huruf,
       a.nilai_tercatat, a.huruf_tercatat,
       case when x.lengkap and a.nilai_tercatat is not null then round(x.total, 2) - a.nilai_tercatat end as selisih_tercatat,
       a.polut
from sipintas.v_kk_anggota a
join x on x.kelompok_id = a.kelompok_id and x.mahasiswa_id = a.mahasiswa_id;

-- Kartu dosen: satu kartu per kelompok dan komponen, ditambah satu kartu untuk seluruh tim polut yang ia nilai
drop view if exists sipintas.v_kk_kartu;
create view sipintas.v_kk_kartu with (security_invoker = true) as
select v.id, v.periode_id, v.kelompok_id, v.kelompok_no, v.lokasi, v.komponen_id, v.komponen_kode, v.komponen_nama, v.komponen_urutan,
       v.pengisi, v.peran_penilai, v.dibuka, v.penilai_id, v.penilai_nama, v.penilai_kode, v.penilai_email, v.tanggal, v.dikunci, v.dikirim_at,
       v.diisi_oleh, v.sumber, v.catatan, v.updated_at, v.jumlah_anggota, v.jumlah_butir, v.jumlah_terisi, v.status, v.lokasi_id,
       per.kode as periode_kode, per.nama as periode_nama, per.dikunci as periode_dikunci,
       (select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status, 'polut', a.polut and a.status = 'aktif')
                         order by a.urutan nulls last, o.nama)
          from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
         where a.kelompok_id = v.kelompok_id) as anggota,
       v.polut, v.penilai_polut
from sipintas.v_kk_penilaian v
join sipintas.kk_periode per on per.id = v.periode_id
where v.penilai_id = private.orang_saya() and v.pengisi = 'penilai' and not v.polut
union all
select (array_agg(v.id order by v.kelompok_no))[1], v.periode_id, null::uuid, null::smallint, null::text, v.komponen_id, v.komponen_kode, v.komponen_nama, v.komponen_urutan,
       v.pengisi, v.peran_penilai, v.dibuka, v.penilai_id, v.penilai_nama, v.penilai_kode, v.penilai_email, max(v.tanggal), bool_and(v.dikunci), max(v.dikirim_at),
       null::uuid, 'sipintas', null::text, max(v.updated_at), count(*)::int, max(v.jumlah_butir), sum(v.jumlah_terisi)::int,
       case when bool_and(v.status = 'final') then 'final' when bool_and(v.status = 'belum') then 'belum' else 'draf' end, null::bigint,
       per.kode, per.nama, per.dikunci,
       jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'status', a.status, 'polut', true,
                                    'kelompok_no', v.kelompok_no, 'penilaian_id', v.id, 'terisi', v.jumlah_terisi, 'final', v.dikunci) order by v.kelompok_no),
       true, null::text
from sipintas.v_kk_penilaian v
join sipintas.kk_periode per on per.id = v.periode_id
join sipintas.kk_anggota a on a.kelompok_id = v.kelompok_id and a.polut and a.status = 'aktif'
join core.orang o on o.id = a.mahasiswa_id
join core.mahasiswa m on m.orang_id = a.mahasiswa_id
where v.penilai_id = private.orang_saya() and v.polut
group by v.periode_id, v.komponen_id, v.komponen_kode, v.komponen_nama, v.komponen_urutan, v.pengisi, v.peran_penilai, v.dibuka,
         v.penilai_id, v.penilai_nama, v.penilai_kode, v.penilai_email, per.kode, per.nama, per.dikunci;
grant select on sipintas.v_kk_anggota, sipintas.v_kk_penilaian, sipintas.v_kk_nilai_komponen, sipintas.v_kk_rekap, sipintas.v_kk_kartu to authenticated;

-- ---------------------------------------------------------------- 4. Rekap (kolom polut ditambahkan di akhir)
drop function if exists sipintas.kk_rekap(uuid);
create or replace function sipintas.kk_rekap(p_periode_id uuid)
returns table (kelompok_id uuid, kelompok_no smallint, lokasi text, mahasiswa_id uuid, nim text, nama text, status text,
               komponen jsonb, lengkap boolean, semua_final boolean, nilai_akhir numeric, huruf text, polut boolean)
language sql stable security definer set search_path = '' as $$
  with ok as (select private.kk_pantau() as boleh),
  kom as (
    select k.id, k.kode, k.bobot,
           (select sum(b.bobot) from sipintas.kk_butir b where b.komponen_id = k.id) as sb,
           (select count(*) from sipintas.kk_butir b where b.komponen_id = k.id)::int as nb
    from sipintas.kk_komponen k, ok where k.periode_id = p_periode_id and ok.boleh),
  ang as (
    select a.kelompok_id, kl.no, kl.lokasi, a.mahasiswa_id, a.status, a.polut
    from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id, ok
    where a.periode_id = p_periode_id and ok.boleh),
  pen as (
    select p.id, p.kelompok_id, p.komponen_id, p.dikunci, p.polut
    from sipintas.kk_penilaian p join sipintas.kk_kelompok kl on kl.id = p.kelompok_id
    where kl.periode_id = p_periode_id),
  nil as (
    select n.penilaian_id, n.mahasiswa_id, count(*)::int as terisi, sum(b.bobot * n.skor) as sbs, sum(b.bobot) as sbi
    from sipintas.kk_nilai n join sipintas.kk_butir b on b.id = n.butir_id
    where n.penilaian_id in (select id from pen)
    group by n.penilaian_id, n.mahasiswa_id),
  per as (
    select ang.kelompok_id, ang.mahasiswa_id, kom.kode, kom.nb,
           coalesce(nil.terisi, 0) as terisi, coalesce(pen.dikunci, false) as final,
           round(nil.sbs / nullif(nil.sbi, 0), 2) as nilai,
           nil.sbs / nullif(kom.sb, 0) * kom.bobot / 100 as kontribusi
    from ang cross join kom
    left join pen on pen.kelompok_id = ang.kelompok_id and pen.komponen_id = kom.id and pen.polut = (ang.polut and kom.kode = 'shift1')
    left join nil on nil.penilaian_id = pen.id and nil.mahasiswa_id = ang.mahasiswa_id),
  agg as (
    select per.kelompok_id, per.mahasiswa_id,
           jsonb_object_agg(per.kode, jsonb_build_object('nilai', per.nilai, 'kontribusi', round(per.kontribusi, 4),
              'terisi', per.terisi, 'jumlah_butir', per.nb, 'final', per.final)) as komponen,
           bool_and(per.terisi = per.nb) as lengkap, bool_and(per.final) as semua_final, sum(per.kontribusi) as total
    from per group by per.kelompok_id, per.mahasiswa_id)
  select ang.kelompok_id, ang.no, ang.lokasi, ang.mahasiswa_id, m.nim, o.nama, ang.status,
         agg.komponen, agg.lengkap, agg.semua_final,
         case when agg.lengkap then round(agg.total, 2) end,
         case when agg.lengkap then sipintas.huruf(agg.total, 'kk') end,
         ang.polut
  from ang join agg on agg.kelompok_id = ang.kelompok_id and agg.mahasiswa_id = ang.mahasiswa_id
  join core.orang o on o.id = ang.mahasiswa_id join core.mahasiswa m on m.orang_id = ang.mahasiswa_id
  order by ang.no, o.nama
$$;

-- ---------------------------------------------------------------- 5. Mengisi nilai
create or replace function sipintas.kk_kirim_nilai(
  p_penilaian_id uuid, p_skor jsonb, p_final boolean default false, p_tanggal date default null,
  p_pilihan jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := private.orang_saya();
  v_admin boolean := private.kk_admin();
  v       record;
  m       record;
  b       record;
  v_mhs   uuid;
  v_butir integer;
  v_skor  numeric;
  v_kurang integer;
  v_kode  text;
  v_daftar jsonb;
  v_ganda text;
  v_ang   record;
begin
  if v_me is null then raise exception 'Belum login.' using errcode = '42501'; end if;

  select p.*, k.kode, k.pengisi, k.dibuka, k.periode_id, per.dikunci as per_dikunci
    into v
  from sipintas.kk_penilaian p
  join sipintas.kk_komponen k on k.id = p.komponen_id
  join sipintas.kk_periode per on per.id = k.periode_id
  where p.id = p_penilaian_id
  for update of p;
  if not found then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;

  if not v_admin then
    if v.pengisi <> 'penilai' or v.penilai_id is distinct from v_me then
      raise exception 'Anda bukan penilai kelompok ini untuk komponen tersebut.' using errcode = '42501';
    end if;
    if not v.dibuka then raise exception 'Penilaian komponen ini belum/tidak dibuka.' using errcode = '55000'; end if;
  end if;
  if v.per_dikunci then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if v.dikunci then raise exception 'Nilai sudah final. Minta admin KK membuka kunci bila perlu diubah.' using errcode = '55000'; end if;
  if p_skor is null or jsonb_typeof(p_skor) <> 'object' then
    raise exception 'Format skor tidak valid.' using errcode = '22023';
  end if;
  if p_pilihan is not null and jsonb_typeof(p_pilihan) not in ('object', 'null') then
    raise exception 'Format soal pilihan tidak valid.' using errcode = '22023';
  end if;

  for m in select key, value from jsonb_each(p_skor) loop
    begin v_mhs := m.key::uuid;
    exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
    select a.polut, o.nama into v_ang from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id
     where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif';
    if not found then raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023'; end if;
    if jsonb_typeof(m.value) <> 'object' then raise exception 'Format skor tidak valid.' using errcode = '22023'; end if;
    -- Shift 1: tim polut dan anggota lain dinilai terpisah. Kolom kosong (formulir yang dibuka sebelum polut ditetapkan) dilewati.
    if v.kode = 'shift1' and v_ang.polut <> v.polut then
      if not exists (select 1 from jsonb_each_text(m.value) e where btrim(e.value) <> '') then continue; end if;
      if v.polut then raise exception '% bukan tim polut kelompok ini; nilai Shift 1-nya diisi dosen pembimbing kelompok. Muat ulang halaman.', v_ang.nama using errcode = '22023'; end if;
      raise exception '% adalah tim polut; nilai Shift 1-nya diisi penilai tim polut. Muat ulang halaman.', v_ang.nama using errcode = '22023';
    end if;

    for b in select key, value from jsonb_each(m.value) loop
      begin v_butir := b.key::integer;
      exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.kk_butir x where x.id = v_butir and x.komponen_id = v.komponen_id) then
        raise exception 'Butir % bukan bagian komponen ini.', b.key using errcode = '22023';
      end if;
      if b.value is null or jsonb_typeof(b.value) = 'null' or (jsonb_typeof(b.value) = 'string' and btrim(b.value #>> '{}') = '') then
        delete from sipintas.kk_nilai n where n.penilaian_id = v.id and n.mahasiswa_id = v_mhs and n.butir_id = v_butir;
        continue;
      end if;
      begin v_skor := (b.value #>> '{}')::numeric;
      exception when others then raise exception 'Skor harus angka 0-100.' using errcode = '22023'; end;
      if v_skor < 0 or v_skor > 100 then raise exception 'Skor harus 0-100 (ditemukan %).', v_skor using errcode = '22023'; end if;
      insert into sipintas.kk_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
      values (v.id, v_mhs, v_butir, round(v_skor, 2))
      on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    end loop;
  end loop;

  -- soal pilihan (opsional)
  if p_pilihan is not null and jsonb_typeof(p_pilihan) = 'object' then
    for m in select key, value from jsonb_each(p_pilihan) loop
      begin v_mhs := m.key::uuid;
      exception when others then raise exception 'ID mahasiswa tidak valid: %', m.key using errcode = '22023'; end;
      if not exists (select 1 from sipintas.kk_anggota a
                     where a.kelompok_id = v.kelompok_id and a.mahasiswa_id = v_mhs and a.status = 'aktif') then
        raise exception 'Mahasiswa % bukan anggota aktif kelompok ini.', m.key using errcode = '22023';
      end if;
      if jsonb_typeof(m.value) <> 'object' then raise exception 'Format soal pilihan tidak valid.' using errcode = '22023'; end if;
      for b in select key, value from jsonb_each(m.value) loop
        begin v_butir := b.key::integer;
        exception when others then raise exception 'ID butir tidak valid: %', b.key using errcode = '22023'; end;
        select x.pilihan into v_daftar from sipintas.kk_butir x where x.id = v_butir and x.komponen_id = v.komponen_id;
        if not found then raise exception 'Butir % bukan bagian komponen ini.', b.key using errcode = '22023'; end if;
        if v_daftar is null then raise exception 'Butir % tidak memiliki soal pilihan.', b.key using errcode = '22023'; end if;
        v_kode := case when jsonb_typeof(b.value) = 'string' then lower(btrim(b.value #>> '{}')) end;
        if b.value is null or jsonb_typeof(b.value) = 'null' or v_kode = '' then
          delete from sipintas.kk_pilihan x where x.penilaian_id = v.id and x.mahasiswa_id = v_mhs and x.butir_id = v_butir;
          continue;
        end if;
        if v_kode is null or not exists (select 1 from jsonb_array_elements(v_daftar) e where e ->> 'kode' = v_kode) then
          raise exception 'Soal pilihan "%" tidak tersedia untuk butir ini.', b.value #>> '{}' using errcode = '22023';
        end if;
        insert into sipintas.kk_pilihan (penilaian_id, mahasiswa_id, butir_id, kode)
        values (v.id, v_mhs, v_butir, v_kode)
        on conflict (penilaian_id, mahasiswa_id, butir_id) do update set kode = excluded.kode, updated_at = now()
        where sipintas.kk_pilihan.kode is distinct from excluded.kode;
      end loop;
    end loop;
    select string_agg(distinct format('%s (soal %s)', o.nama, x.kode), ', ') into v_ganda
      from sipintas.kk_pilihan x join core.orang o on o.id = x.mahasiswa_id
     where x.penilaian_id = v.id
     group by x.mahasiswa_id, x.kode having count(*) > 1;
    if v_ganda is not null then
      raise exception 'Soal pilihan yang sama dipilih dua kali untuk %. Pilih soal yang berbeda.', v_ganda using errcode = '22023';
    end if;
  end if;

  if p_final then
    if v.polut and not exists (select 1 from sipintas.kk_anggota a where a.kelompok_id = v.kelompok_id and a.polut and a.status = 'aktif') then
      raise exception 'Kelompok ini tidak punya tim polut aktif, jadi tidak ada nilai yang dapat dikirim.' using errcode = '22023';
    end if;
    select count(*) into v_kurang
    from sipintas.kk_anggota a
    cross join sipintas.kk_butir bt
    where a.kelompok_id = v.kelompok_id and a.status = 'aktif' and (v.kode <> 'shift1' or a.polut = v.polut) and bt.komponen_id = v.komponen_id
      and not exists (select 1 from sipintas.kk_nilai n
                      where n.penilaian_id = v.id and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bt.id);
    if v_kurang > 0 then
      raise exception 'Masih ada % skor kosong. Lengkapi semua butir untuk semua anggota sebelum mengirim.', v_kurang
        using errcode = '22023';
    end if;
  end if;

  update sipintas.kk_penilaian set
    dikunci    = p_final,
    dikirim_at = case when p_final then now() else dikirim_at end,
    tanggal    = case when p_final then coalesce(p_tanggal, tanggal, private.kk_hari_ini()) else coalesce(p_tanggal, tanggal) end,
    diisi_oleh = v_me,
    sumber     = case when v.penilai_id is not null and v.penilai_id = v_me then 'sipintas' else 'admin' end
  where id = v.id;

  return (select to_jsonb(x) from sipintas.v_kk_penilaian x where x.id = v.id);
end $$;

-- Nilai Shift 1 beberapa orang tim polut sekaligus: [{"penilaian_id": "...", "skor": {"<mahasiswa>": {"<butir>": 80}}}]. Semua tersimpan atau tidak sama sekali.
create or replace function sipintas.kk_kirim_polut(p_data jsonb, p_final boolean default false, p_tanggal date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_id uuid; hasil jsonb := '[]';
begin
  if p_data is null or jsonb_typeof(p_data) <> 'array' or jsonb_array_length(p_data) = 0 then raise exception 'Tidak ada nilai yang dikirim.' using errcode = '22023'; end if;
  for r in select x.value from jsonb_array_elements(p_data) x order by x.value ->> 'penilaian_id' loop
    v_id := (r ->> 'penilaian_id')::uuid;
    if exists (select 1 from sipintas.kk_penilaian p where p.id = v_id and not p.polut) then
      raise exception 'Penilaian ini bukan penilaian tim polut.' using errcode = '22023';
    end if;
    hasil := hasil || sipintas.kk_kirim_nilai(v_id, r -> 'skor', p_final, p_tanggal);   -- hak akses, kunci, dan kelengkapan diperiksa di sana
  end loop;
  return hasil;
end $$;

create or replace function sipintas.kk_impor_nilai(
  p_periode_id uuid, p_komponen text, p_baris jsonb, p_final boolean default false, p_simpan boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_k     record;
  r       jsonb;
  i       integer := 0;
  v_baris integer;
  v_nim   text;
  v_a     record;
  bt      record;
  v_val   text;
  v_skor  numeric;
  v_pid   uuid;
  v_me    uuid := private.orang_saya();
  galat   jsonb := '[]';
  warn    jsonb := '[]';
  n_skor  integer := 0;
  n_final integer := 0;
  g       record;
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  select * into v_k from sipintas.kk_komponen where periode_id = p_periode_id and kode = p_komponen;
  if not found then raise exception 'Komponen "%" tidak ada di periode ini.', p_komponen using errcode = 'P0002'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;

  create temp table if not exists kk_impn (baris int, kelompok_id uuid, polut boolean, mahasiswa_id uuid, butir_id int, skor numeric) on commit drop;
  truncate pg_temp.kk_impn;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    select a.kelompok_id, a.mahasiswa_id, a.status, a.polut and v_k.kode = 'shift1' as polut into v_a
    from sipintas.kk_anggota a join core.mahasiswa m on m.orang_id = a.mahasiswa_id
    where a.periode_id = p_periode_id and m.nim = v_nim;
    if not found then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" bukan peserta KK periode ini', v_nim)); continue;
    end if;
    if v_a.status <> 'aktif' then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('%s berstatus mundur, jadi dilewati', v_nim)); continue;
    end if;
    if exists (select 1 from pg_temp.kk_impn t where t.mahasiswa_id = v_a.mahasiswa_id) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali', v_nim)); continue;
    end if;
    if exists (select 1 from sipintas.kk_penilaian p where p.kelompok_id = v_a.kelompok_id and p.komponen_id = v_k.id and p.polut = v_a.polut and p.dikunci) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s: nilai %s %s sudah final (buka kunci dulu)', v_nim, p_komponen, case when v_a.polut then 'tim polutnya' else 'kelompoknya' end)); continue;
    end if;
    for bt in select * from sipintas.kk_butir where komponen_id = v_k.id order by no loop
      v_val := nullif(btrim(coalesce(r ->> bt.no::text,
                 case when (select count(*) from sipintas.kk_butir x where x.komponen_id = v_k.id) = 1 then r ->> 'skor' end, '')), '');
      if v_val is null then continue; end if;
      v_val := replace(v_val, ',', '.');
      begin v_skor := v_val::numeric;
      exception when others then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s: skor butir %s "%s" bukan angka', v_nim, bt.no, v_val)); continue;
      end;
      if v_skor < 0 or v_skor > 100 then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('%s: skor butir %s harus 0-100', v_nim, bt.no)); continue;
      end if;
      insert into pg_temp.kk_impn values (v_baris, v_a.kelompok_id, v_a.polut, v_a.mahasiswa_id, bt.id, round(v_skor, 2));
    end loop;
  end loop;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object('mahasiswa', (select count(distinct mahasiswa_id) from pg_temp.kk_impn),
                                      'skor', (select count(*) from pg_temp.kk_impn)),
      'galat', galat, 'peringatan', warn);
  end if;

  for g in select distinct kelompok_id, polut from pg_temp.kk_impn loop
    insert into sipintas.kk_penilaian (kelompok_id, komponen_id, polut, sumber, diisi_oleh)
    values (g.kelompok_id, v_k.id, g.polut, 'admin', v_me)
    on conflict (kelompok_id, komponen_id, polut) do update set diisi_oleh = excluded.diisi_oleh
    returning id into v_pid;
    insert into sipintas.kk_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
    select v_pid, t.mahasiswa_id, t.butir_id, t.skor from pg_temp.kk_impn t where t.kelompok_id = g.kelompok_id and t.polut = g.polut
    on conflict (penilaian_id, mahasiswa_id, butir_id) do update set skor = excluded.skor;
    get diagnostics i = row_count; n_skor := n_skor + i;
    update sipintas.kk_penilaian p set sumber = case when p.penilai_id is null then 'admin' else p.sumber end,
           dikunci = p_final and not exists (
             select 1 from sipintas.kk_anggota a cross join sipintas.kk_butir bx
             where a.kelompok_id = g.kelompok_id and a.status = 'aktif' and (v_k.kode <> 'shift1' or a.polut = g.polut) and bx.komponen_id = v_k.id
               and not exists (select 1 from sipintas.kk_nilai n where n.penilaian_id = v_pid and n.mahasiswa_id = a.mahasiswa_id and n.butir_id = bx.id)),
           dikirim_at = case when p_final then now() else p.dikirim_at end,
           tanggal = case when p_final then coalesce(p.tanggal, private.kk_hari_ini()) else p.tanggal end
     where p.id = v_pid;
    if p_final and (select dikunci from sipintas.kk_penilaian where id = v_pid) then n_final := n_final + 1; end if;
  end loop;

  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('mahasiswa', (select count(distinct mahasiswa_id) from pg_temp.kk_impn), 'skor', n_skor,
                                    'kelompok_final', n_final),
    'galat', galat, 'peringatan', warn);
end $$;

-- ---------------------------------------------------------------- 6. Kelompok, anggota, dan penilai
create or replace function sipintas.kk_atur_penilai(p_periode_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_kel uuid; v_komp int; v_pen uuid; v_pol boolean; v_ada record; n int := 0; galat jsonb := '[]';
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for r in select value from jsonb_array_elements(p_data) loop
    v_kel := (r ->> 'kelompok_id')::uuid; v_komp := (r ->> 'komponen_id')::int; v_pen := nullif(r ->> 'penilai_id', '')::uuid;
    v_pol := coalesce((r ->> 'polut')::boolean, false);
    if not exists (select 1 from sipintas.kk_kelompok where id = v_kel and periode_id = p_periode_id)
       or not exists (select 1 from sipintas.kk_komponen where id = v_komp and periode_id = p_periode_id and pengisi = 'penilai') then
      raise exception 'Kelompok/komponen tidak termasuk periode ini.' using errcode = '22023';
    end if;
    if v_pol then
      if not exists (select 1 from sipintas.kk_komponen where id = v_komp and kode = 'shift1') then
        raise exception 'Penilai tim polut hanya ada pada Shift 1.' using errcode = '22023';
      end if;
      if v_pen is not null and not exists (select 1 from sipintas.kk_anggota a where a.kelompok_id = v_kel and a.polut and a.status = 'aktif') then
        galat := galat || jsonb_build_object('pesan', format('Kelompok %s belum punya tim polut; pilih anggotanya di dialog kelompok.', (select no from sipintas.kk_kelompok where id = v_kel)));
        continue;
      end if;
    end if;
    select p.*, kl.no, k.nama as komp into v_ada from sipintas.kk_penilaian p
      join sipintas.kk_kelompok kl on kl.id = p.kelompok_id join sipintas.kk_komponen k on k.id = p.komponen_id
     where p.kelompok_id = v_kel and p.komponen_id = v_komp and p.polut = v_pol;
    if found then
      if v_ada.penilai_id is not distinct from v_pen then continue; end if;
      if v_ada.dikunci then
        galat := galat || jsonb_build_object('pesan', format('Kelompok %s, %s%s: nilai sudah final; buka kunci dulu untuk mengganti penilai.', v_ada.no, v_ada.komp, case when v_pol then ' (tim polut)' else '' end));
        continue;
      end if;
      if v_pen is null and not exists (select 1 from sipintas.kk_nilai where penilaian_id = v_ada.id) then
        delete from sipintas.kk_penilaian where id = v_ada.id;
      else
        update sipintas.kk_penilaian set penilai_id = v_pen where id = v_ada.id;
      end if;
    elsif v_pen is not null then
      insert into sipintas.kk_penilaian (kelompok_id, komponen_id, penilai_id, polut) values (v_kel, v_komp, v_pen, v_pol);
    else
      continue;
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('diubah', n, 'galat', galat);
end $$;

create or replace function sipintas.kk_impor_kelompok(
  p_periode_id uuid, p_baris jsonb, p_simpan boolean default false, p_ganti boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; i int := 0; v_baris int; v_kel int; v_nim text; v_nama text; v_email text; v_mhs uuid; v_ada record; v_teks text;
  galat jsonb := '[]'; warn jsonb := '[]'; g record; v_kid uuid;
  n_kel_baru int := 0; n_mhs_baru int := 0; n_ang_baru int := 0; n_pindah int := 0; n_keluar int := 0; n_mundur int := 0;
  v_polut jsonb := '[]';
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kk_periode where id = p_periode_id) then raise exception 'Periode tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'File kosong atau format tidak valid.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 2000 then raise exception 'Maksimal 2000 baris per impor.' using errcode = '22023'; end if;

  create temp table if not exists kk_imp2 (baris int, kelompok int, nim text, nama text, email text, mahasiswa_id uuid) on commit drop;
  truncate pg_temp.kk_imp2;

  for r in select value from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_baris := coalesce(nullif(r ->> 'baris', '')::int, i + 1);
    if jsonb_typeof(r) <> 'object' then galat := galat || jsonb_build_object('baris', v_baris, 'pesan', 'Baris tidak valid'); continue; end if;
    v_teks := btrim(coalesce(r ->> 'kelompok', ''));
    if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Nomor kelompok "%s" tidak valid (angka 1-999)', v_teks)); continue;
    end if;
    v_kel := v_teks::int;
    v_nim := upper(regexp_replace(coalesce(r ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM "%s" tidak sesuai format 23/521212/TK/57490', r ->> 'nim')); continue;
    end if;
    if exists (select 1 from pg_temp.kk_imp2 t where t.nim = v_nim) then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s muncul lebih dari sekali di file', v_nim)); continue;
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(r ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(r ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email "%s" tidak valid', v_email)); continue;
    end if;
    v_mhs := (select m.orang_id from core.mahasiswa m where m.nim = v_nim);
    if v_mhs is null then
      if v_nama is null then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('NIM %s belum terdaftar; kolom nama wajib diisi', v_nim)); continue;
      end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        galat := galat || jsonb_build_object('baris', v_baris, 'pesan', format('Email %s sudah dipakai orang lain', v_email)); continue;
      end if;
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan', format('Mahasiswa baru akan dibuat: %s - %s', v_nim, v_nama));
    elsif v_nama is not null and lower(v_nama) <> lower((select o.nama from core.orang o where o.id = v_mhs)) then
      warn := warn || jsonb_build_object('baris', v_baris, 'pesan',
                format('Nama di file "%s" berbeda dengan data "%s" (dipakai data yang ada)', v_nama, (select o.nama from core.orang o where o.id = v_mhs)));
    end if;
    insert into pg_temp.kk_imp2 values (v_baris, v_kel, v_nim, v_nama, v_email, v_mhs);
  end loop;

  for g in select t.baris, t.nim, t.kelompok, a.kelompok_id, kl.no as no_lama
           from pg_temp.kk_imp2 t
           join sipintas.kk_anggota a on a.mahasiswa_id = t.mahasiswa_id and a.periode_id = p_periode_id
           join sipintas.kk_kelompok kl on kl.id = a.kelompok_id
           where kl.no <> t.kelompok loop
    if exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
               join core.mahasiswa m on m.orang_id = n.mahasiswa_id where p.kelompok_id = g.kelompok_id and m.nim = g.nim) then
      galat := galat || jsonb_build_object('baris', g.baris, 'pesan',
                 format('%s sudah punya nilai di kelompok %s; tidak bisa dipindah ke kelompok %s', g.nim, g.no_lama, g.kelompok));
    else
      warn := warn || jsonb_build_object('baris', g.baris, 'pesan', format('%s dipindah dari kelompok %s ke %s', g.nim, g.no_lama, g.kelompok));
    end if;
  end loop;
  if p_ganti then
    for g in select kl.no, m.nim, exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                                         where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a join sipintas.kk_kelompok kl on kl.id = a.kelompok_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp2 t where t.mahasiswa_id = a.mahasiswa_id) loop
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('%s (kelompok %s) tidak ada di file: %s', g.nim, g.no,
                case when g.ada_nilai then 'ditandai "mundur" (sudah punya nilai)' else 'dikeluarkan' end));
    end loop;
  end if;

  -- tim polut: kelompok yang belum (atau tidak lagi) punya polut dan belum dinilai Shift 1 -> orang pertama kelompok itu di file
  create temp table if not exists kk_polut (kelompok int, nim text) on commit drop;
  truncate pg_temp.kk_polut;
  if jsonb_array_length(galat) = 0 then
    insert into pg_temp.kk_polut
    select distinct on (t.kelompok) t.kelompok, t.nim from pg_temp.kk_imp2 t
     where not exists (select 1 from sipintas.kk_kelompok kl
                       join sipintas.kk_anggota a on a.kelompok_id = kl.id and a.polut
                       left join pg_temp.kk_imp2 f on f.mahasiswa_id = a.mahasiswa_id
                       where kl.periode_id = p_periode_id and kl.no = t.kelompok
                         and coalesce(f.kelompok = t.kelompok, a.status = 'aktif' and not p_ganti))   -- ada di file: ikut file (yang mundur aktif lagi)
       and not exists (select 1 from sipintas.kk_kelompok kl join sipintas.kk_penilaian p on p.kelompok_id = kl.id
                       join sipintas.kk_komponen k on k.id = p.komponen_id and k.kode = 'shift1' join sipintas.kk_nilai n on n.penilaian_id = p.id
                       where kl.periode_id = p_periode_id and kl.no = t.kelompok)
     order by t.kelompok, t.baris;
    select coalesce(jsonb_agg(jsonb_build_object('kelompok', x.kelompok, 'nim', x.nim, 'nama', coalesce(o.nama, t.nama)) order by x.kelompok), '[]') into v_polut
      from pg_temp.kk_polut x join pg_temp.kk_imp2 t on t.nim = x.nim left join core.orang o on o.id = t.mahasiswa_id;
    select string_agg(kl.no::text, ', ' order by kl.no) into v_teks
      from sipintas.kk_kelompok kl join sipintas.kk_anggota a on a.kelompok_id = kl.id and a.polut and a.status = 'aktif'
      join lateral (select t.mahasiswa_id from pg_temp.kk_imp2 t where t.kelompok = kl.no order by t.baris limit 1) f on f.mahasiswa_id is distinct from a.mahasiswa_id
     where kl.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_polut x where x.kelompok = kl.no);
    if v_teks is not null then
      warn := warn || jsonb_build_object('baris', null, 'pesan', format('Tim polut kelompok %s tidak diubah walau bukan orang pertama di file. Ganti lewat dialog kelompok bila perlu.', v_teks));
    end if;
  end if;

  if jsonb_array_length(galat) > 0 or not p_simpan then
    return jsonb_build_object('ok', jsonb_array_length(galat) = 0, 'disimpan', false,
      'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kk_imp2), 'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp2),
         'kelompok_baru', (select count(distinct t.kelompok) from pg_temp.kk_imp2 t
                           where not exists (select 1 from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = t.kelompok)),
         'mahasiswa_baru', (select count(*) from pg_temp.kk_imp2 where mahasiswa_id is null), 'tim_polut', jsonb_array_length(v_polut)),
      'polut', v_polut, 'galat', galat, 'peringatan', warn);
  end if;

  for g in select distinct t.kelompok from pg_temp.kk_imp2 t loop
    if not exists (select 1 from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok) then
      insert into sipintas.kk_kelompok (periode_id, no) values (p_periode_id, g.kelompok);
      n_kel_baru := n_kel_baru + 1;
    end if;
  end loop;
  for g in select * from pg_temp.kk_imp2 t order by t.kelompok, t.baris loop
    v_mhs := g.mahasiswa_id;
    if v_mhs is null then
      insert into core.orang (email, nama, catatan) values (g.email, g.nama, 'Dibuat oleh impor kelompok Kemah Kerja') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, g.nim, (2000 + left(g.nim, 2)::int)::smallint, 'S1');
      n_mhs_baru := n_mhs_baru + 1;
    end if;
    select kl.id into v_kid from sipintas.kk_kelompok kl where kl.periode_id = p_periode_id and kl.no = g.kelompok;
    select a.* into v_ada from sipintas.kk_anggota a where a.periode_id = p_periode_id and a.mahasiswa_id = v_mhs;
    if not found then
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kk_anggota a where a.kelompok_id = v_kid));
      n_ang_baru := n_ang_baru + 1;
    elsif v_ada.kelompok_id <> v_kid then
      delete from sipintas.kk_anggota a where a.kelompok_id = v_ada.kelompok_id and a.mahasiswa_id = v_mhs;
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kid, v_mhs, p_periode_id, (select count(*) + 1 from sipintas.kk_anggota a where a.kelompok_id = v_kid));
      n_pindah := n_pindah + 1;
    elsif v_ada.status <> 'aktif' then
      update sipintas.kk_anggota x set status = 'aktif',
             polut = x.polut and not exists (select 1 from sipintas.kk_anggota b where b.kelompok_id = v_kid and b.polut and b.status = 'aktif')
       where x.kelompok_id = v_kid and x.mahasiswa_id = v_mhs;
    end if;
    update pg_temp.kk_imp2 set mahasiswa_id = v_mhs where nim = g.nim;
  end loop;
  if p_ganti then
    for g in select a.kelompok_id, a.mahasiswa_id,
                    exists (select 1 from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
                            where p.kelompok_id = a.kelompok_id and n.mahasiswa_id = a.mahasiswa_id) as ada_nilai
             from sipintas.kk_anggota a
             where a.periode_id = p_periode_id and not exists (select 1 from pg_temp.kk_imp2 t where t.mahasiswa_id = a.mahasiswa_id) loop
      if g.ada_nilai then
        update sipintas.kk_anggota set status = 'mundur' where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id and status <> 'mundur';
        n_mundur := n_mundur + 1;
      else
        delete from sipintas.kk_anggota where kelompok_id = g.kelompok_id and mahasiswa_id = g.mahasiswa_id;
        n_keluar := n_keluar + 1;
      end if;
    end loop;
  end if;
  update sipintas.kk_anggota a set polut = true
    from pg_temp.kk_polut x join pg_temp.kk_imp2 t on t.nim = x.nim
   where a.periode_id = p_periode_id and a.mahasiswa_id = t.mahasiswa_id;
  return jsonb_build_object('ok', true, 'disimpan', true,
    'ringkasan', jsonb_build_object('baris', (select count(*) from pg_temp.kk_imp2), 'kelompok', (select count(distinct kelompok) from pg_temp.kk_imp2),
       'kelompok_baru', n_kel_baru, 'mahasiswa_baru', n_mhs_baru, 'anggota_baru', n_ang_baru, 'pindah', n_pindah,
       'dikeluarkan', n_keluar, 'mundur', n_mundur, 'tim_polut', jsonb_array_length(v_polut)),
    'polut', v_polut, 'galat', galat, 'peringatan', warn);
end $$;

-- Menetapkan atau melepas tim polut (dipanggil kk_kelola_anggota setelah hak admin dan kunci periode diperiksa)
create or replace function private.kk_ganti_polut(p_kelompok uuid, p_mhs uuid, p_jadi boolean, p_hapus boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_no int; v_mhs record; v_lama record; v_teks text; v_pesan text; warn jsonb := '[]';
begin
  select k.no into v_no from sipintas.kk_kelompok k where k.id = p_kelompok;
  select a.status, a.polut and a.status = 'aktif' as polut, o.nama into v_mhs
    from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id where a.kelompok_id = p_kelompok and a.mahasiswa_id = p_mhs;
  if not found then raise exception 'Mahasiswa ini bukan anggota kelompok %.', v_no using errcode = 'P0002'; end if;
  if p_jadi and v_mhs.status <> 'aktif' then raise exception '% berstatus mundur. Pilih anggota aktif sebagai tim polut.', v_mhs.nama using errcode = '22023'; end if;
  if v_mhs.polut = p_jadi then
    return jsonb_build_object('pesan', format('%s %s tim polut kelompok %s.', v_mhs.nama, case when p_jadi then 'sudah menjadi' else 'memang bukan' end, v_no), 'peringatan', warn, 'mahasiswa_id', p_mhs);
  end if;
  select a.mahasiswa_id as id, o.nama into v_lama from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id
   where a.kelompok_id = p_kelompok and a.polut and a.status = 'aktif' and a.mahasiswa_id <> p_mhs;

  -- baris penilaian Shift 1 ditahan sampai selesai, supaya tidak ada skor yang masuk di tengah pergantian
  perform 1 from sipintas.kk_penilaian p join sipintas.kk_komponen k on k.id = p.komponen_id where p.kelompok_id = p_kelompok and k.kode = 'shift1' for update of p;
  select string_agg(case when p.polut then 'penilaian tim polut' else 'penilaian kelompok' end, ' dan ' order by p.polut) into v_teks
    from sipintas.kk_penilaian p join sipintas.kk_komponen k on k.id = p.komponen_id where p.kelompok_id = p_kelompok and k.kode = 'shift1' and p.dikunci;
  if v_teks is not null then
    raise exception 'Nilai Shift 1 kelompok % sudah final (%). Buka kuncinya dulu sebelum mengganti tim polut.', v_no, v_teks using errcode = '55000';
  end if;

  -- draf yang tidak berlaku lagi: skor polut lama di penilaian tim polut, dan skor polut baru di penilaian kelompok
  select string_agg(format('%s (%s skor dari %s)', x.nama, x.n, case when x.polut then 'penilai tim polut' else 'dosen kelompok' end), ' dan ' order by x.polut desc) into v_teks
    from (select o.nama, p.polut, count(*) as n
            from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
            join sipintas.kk_komponen k on k.id = p.komponen_id and k.kode = 'shift1' join core.orang o on o.id = n.mahasiswa_id
           where p.kelompok_id = p_kelompok and ((n.mahasiswa_id = p_mhs and p.polut <> p_jadi) or (n.mahasiswa_id = v_lama.id and p.polut))
           group by o.nama, p.polut) x;
  if v_teks is not null and not p_hapus then
    return jsonb_build_object('perlu_konfirmasi', true, 'mahasiswa_id', p_mhs,
      'pesan', format('Penilai Shift 1 ikut berganti, sehingga draf skor berikut akan dihapus dan perlu dinilai ulang: %s.', v_teks));
  end if;
  delete from sipintas.kk_nilai n using sipintas.kk_penilaian p, sipintas.kk_komponen k
   where p.id = n.penilaian_id and k.id = p.komponen_id and k.kode = 'shift1' and p.kelompok_id = p_kelompok
     and ((n.mahasiswa_id = p_mhs and p.polut <> p_jadi) or (n.mahasiswa_id = v_lama.id and p.polut));

  update sipintas.kk_anggota a set polut = false where a.kelompok_id = p_kelompok and a.polut and a.status = 'aktif';
  if p_jadi then
    update sipintas.kk_anggota a set polut = true where a.kelompok_id = p_kelompok and a.mahasiswa_id = p_mhs and not a.polut;
    v_pesan := format('%s sekarang tim polut kelompok %s%s.', v_mhs.nama, v_no, case when v_lama.id is not null then ', menggantikan ' || v_lama.nama else '' end);
    if not exists (select 1 from sipintas.kk_penilaian p where p.kelompok_id = p_kelompok and p.polut and p.penilai_id is not null) then
      warn := warn || jsonb_build_object('pesan', format('Penilai tim polut kelompok %s belum ditentukan. Pilih dosennya di tab "Atur penilai".', v_no));
    end if;
  else
    v_pesan := format('%s tidak lagi menjadi tim polut kelompok %s.', v_mhs.nama, v_no);
    warn := warn || jsonb_build_object('pesan', format('Kelompok %s sekarang tanpa tim polut; seluruh anggotanya dinilai dosen Shift 1 kelompok.', v_no));
  end if;
  return jsonb_build_object('pesan', v_pesan, 'peringatan', warn, 'mahasiswa_id', p_mhs);
end $$;
revoke execute on function private.kk_ganti_polut(uuid, uuid, boolean, boolean) from public, anon, authenticated;

create or replace function sipintas.kk_kelola_anggota(p_kelompok_id uuid, p_aksi text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_kel    record;
  v_ang    record;
  v_lain   record;
  v_orang  record;
  v_mhs    uuid;
  v_nim    text;
  v_nama   text;
  v_email  text;
  v_teks   text;
  v_tujuan uuid;
  v_no     int;
  v_status text;
  v_pesan  text;
  warn     jsonb := '[]';
  v_cek    uuid[] := '{}';   -- anggota yang baru masuk atau aktif kembali
  v_tanpa  uuid[] := '{}';   -- kelompok yang mungkin kehilangan tim polut
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  select k.* into v_kel from sipintas.kk_kelompok k where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  if private.kk_periode_terkunci(v_kel.periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;

  if p_aksi = 'polut' then
    return private.kk_ganti_polut(p_kelompok_id, nullif(p_data ->> 'mahasiswa_id', '')::uuid, coalesce((p_data ->> 'polut')::boolean, true),
                                  coalesce((p_data ->> 'hapus_nilai')::boolean, false));

  elsif p_aksi = 'tambah' then
    v_nim := upper(regexp_replace(coalesce(p_data ->> 'nim', ''), '\s', '', 'g'));
    if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then
      raise exception 'NIM "%" tidak sesuai format 23/521212/TK/57490.', p_data ->> 'nim' using errcode = '22023';
    end if;
    v_nama  := nullif(btrim(regexp_replace(coalesce(p_data ->> 'nama', ''), '\s+', ' ', 'g')), '');
    v_email := nullif(lower(btrim(coalesce(p_data ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      raise exception 'Email "%" tidak valid.', v_email using errcode = '22023';
    end if;
    select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
    if v_mhs is null then
      if v_nama is null then raise exception 'NIM % belum terdaftar; nama wajib diisi.', v_nim using errcode = '22023'; end if;
      if v_email is not null and exists (select 1 from core.orang o where o.email = v_email) then
        raise exception 'Email % sudah dipakai orang lain.', v_email using errcode = '23505';
      end if;
      v_teks := (select string_agg(m.nim || ' (' || o.nama || ')', ', ') from core.mahasiswa m join core.orang o on o.id = m.orang_id
                 where split_part(m.nim, '/', 2) = split_part(v_nim, '/', 2)
                    or (split_part(m.nim, '/', 1) = split_part(v_nim, '/', 1) and split_part(m.nim, '/', 3) = split_part(v_nim, '/', 3)
                        and split_part(m.nim, '/', 4) = split_part(v_nim, '/', 4)));
      if v_teks is not null then
        raise exception 'NIM % belum terdaftar, tetapi mirip dengan %. Periksa kembali NIM-nya.', v_nim, v_teks using errcode = '22023';
      end if;
      insert into core.orang (email, nama, catatan) values (v_email, v_nama, 'Dibuat oleh admin Kemah Kerja') returning id into v_mhs;
      insert into core.mahasiswa (orang_id, nim, angkatan, jenjang) values (v_mhs, v_nim, (2000 + left(v_nim, 2)::int)::smallint, 'S1');
      v_pesan := format('Mahasiswa baru %s - %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    else
      select o.nama into v_nama from core.orang o where o.id = v_mhs;
      v_pesan := format('%s - %s ditambahkan ke kelompok %s.', v_nim, v_nama, v_kel.no);
    end if;
    select a.* into v_ang from sipintas.kk_anggota a where a.periode_id = v_kel.periode_id and a.mahasiswa_id = v_mhs;
    if found then
      if v_ang.kelompok_id = p_kelompok_id then
        raise exception '% sudah menjadi anggota kelompok ini.', v_nim using errcode = '23505';
      end if;
      select k.no into v_no from sipintas.kk_kelompok k where k.id = v_ang.kelompok_id;
      if private.kk_anggota_bernilai(v_ang.kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah.', v_nim, v_no using errcode = '23503';
      end if;
      perform private.kk_pindah_anggota(v_ang.kelompok_id, p_kelompok_id, v_mhs);
      if v_ang.polut then v_tanpa := array[v_ang.kelompok_id]; end if;
      v_pesan := format('%s - %s dipindah dari kelompok %s ke kelompok %s.', v_nim, v_nama, v_no, v_kel.no);
    else
      insert into sipintas.kk_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (p_kelompok_id, v_mhs, v_kel.periode_id,
              (select coalesce(max(a.urutan), 0) + 1 from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id));
    end if;
    v_cek := array[v_mhs];

  elsif p_aksi in ('ubah', 'pindah', 'tukar', 'keluarkan') then
    v_mhs := nullif(p_data ->> 'mahasiswa_id', '')::uuid;
    select a.* into v_ang from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
    if not found then raise exception 'Mahasiswa ini bukan anggota kelompok %.', v_kel.no using errcode = 'P0002'; end if;
    select o.id, o.nama, o.email, o.catatan, m.nim into v_orang
      from core.orang o join core.mahasiswa m on m.orang_id = o.id where o.id = v_mhs;

    if p_aksi = 'ubah' then
      v_status := coalesce(nullif(p_data ->> 'status', ''), v_ang.status);
      if v_status not in ('aktif', 'mundur') then raise exception 'Status harus aktif atau mundur.' using errcode = '22023'; end if;
      if v_status <> v_ang.status
         or (p_data ? 'keterangan' and nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '') is distinct from v_ang.catatan) then
        update sipintas.kk_anggota
           set status = v_status,
               catatan = case when p_data ? 'keterangan' then nullif(btrim(coalesce(p_data ->> 'keterangan', '')), '') else catatan end,
               -- polut yang aktif kembali menjadi anggota biasa bila sudah ada penggantinya
               polut = polut and (v_status <> 'aktif' or not exists (select 1 from sipintas.kk_anggota b where b.kelompok_id = p_kelompok_id
                                                                      and b.mahasiswa_id <> v_mhs and b.polut and b.status = 'aktif'))
         where kelompok_id = p_kelompok_id and mahasiswa_id = v_mhs;
      end if;
      if p_data ? 'nama' or p_data ? 'email' then
        v_nama  := coalesce(nullif(btrim(regexp_replace(coalesce(p_data ->> 'nama', ''), '\s+', ' ', 'g')), ''), v_orang.nama);
        v_email := case when p_data ? 'email' then nullif(lower(btrim(coalesce(p_data ->> 'email', ''))), '') else v_orang.email end;
        if v_nama is distinct from v_orang.nama or v_email is distinct from v_orang.email then
          if coalesce(v_orang.catatan, '') !~* '(kemah kerja|\mKK\M)' then
            raise exception 'Data induk % dikelola superadmin MyDTGD; nama/email tidak dapat diubah dari Kemah Kerja.', v_orang.nim using errcode = '42501';
          end if;
          if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
            raise exception 'Email "%" tidak valid.', v_email using errcode = '22023';
          end if;
          if v_email is not null and exists (select 1 from core.orang o where o.email = v_email and o.id <> v_mhs) then
            raise exception 'Email % sudah dipakai orang lain.', v_email using errcode = '23505';
          end if;
          update core.orang set nama = v_nama, email = v_email where id = v_mhs;
        end if;
      end if;
      v_pesan := format('Data %s - %s diperbarui.', v_orang.nim, coalesce(v_nama, v_orang.nama));
      if v_status = 'aktif' and v_ang.status = 'mundur' then v_cek := array[v_mhs]; end if;
      if v_status = 'mundur' and v_ang.status = 'aktif' and v_ang.polut then v_tanpa := array[p_kelompok_id]; end if;

    elsif p_aksi = 'pindah' then
      v_teks := btrim(coalesce(p_data ->> 'kelompok', ''));
      if v_teks !~ '^[0-9]{1,3}$' or v_teks::int = 0 then raise exception 'Nomor kelompok tujuan tidak valid.' using errcode = '22023'; end if;
      v_no := v_teks::int;
      if v_no = v_kel.no then raise exception 'Mahasiswa sudah di kelompok %.', v_no using errcode = '22023'; end if;
      if private.kk_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dipindah (ubah status menjadi "mundur" bila perlu).', v_orang.nim, v_kel.no
          using errcode = '23503';
      end if;
      select k.id into v_tujuan from sipintas.kk_kelompok k where k.periode_id = v_kel.periode_id and k.no = v_no;
      if v_tujuan is null then
        insert into sipintas.kk_kelompok (periode_id, no) values (v_kel.periode_id, v_no) returning id into v_tujuan;
        warn := warn || jsonb_build_object('pesan', format('Kelompok %s belum ada dan telah dibuat; atur penilainya di tab "Atur penilai" dan lokasinya di tab "Lokasi (peta)".', v_no));
      end if;
      perform private.kk_pindah_anggota(p_kelompok_id, v_tujuan, v_mhs);
      v_pesan := format('%s - %s dipindah ke kelompok %s.', v_orang.nim, v_orang.nama, v_no);
      v_cek := array[v_mhs];
      if v_ang.polut then v_tanpa := array[p_kelompok_id]; end if;

    elsif p_aksi = 'tukar' then
      select a.*, k.no, o.nama, m.nim into v_lain
        from sipintas.kk_anggota a join sipintas.kk_kelompok k on k.id = a.kelompok_id
        join core.orang o on o.id = a.mahasiswa_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
       where a.periode_id = v_kel.periode_id and a.mahasiswa_id = nullif(p_data ->> 'dengan', '')::uuid;
      if not found then raise exception 'Mahasiswa penukar tidak ditemukan di periode ini.' using errcode = 'P0002'; end if;
      if v_lain.kelompok_id = p_kelompok_id then raise exception 'Keduanya sudah di kelompok yang sama.' using errcode = '22023'; end if;
      if private.kk_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa ditukar.', v_orang.nim, v_kel.no using errcode = '23503';
      end if;
      if private.kk_anggota_bernilai(v_lain.kelompok_id, v_lain.mahasiswa_id) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa ditukar.', v_lain.nim, v_lain.no using errcode = '23503';
      end if;
      perform private.kk_pindah_anggota(p_kelompok_id, v_lain.kelompok_id, v_mhs, v_lain.urutan);
      perform private.kk_pindah_anggota(v_lain.kelompok_id, p_kelompok_id, v_lain.mahasiswa_id, v_ang.urutan);
      v_pesan := format('%s - %s (kel. %s) ditukar dengan %s - %s (kel. %s).', v_orang.nim, v_orang.nama, v_kel.no, v_lain.nim, v_lain.nama, v_lain.no);
      v_cek := array[v_mhs, v_lain.mahasiswa_id];
      -- penanda polut mengikuti posisi, sama seperti urutan (hanya untuk anggota aktif)
      if v_ang.polut or v_lain.polut then
        update sipintas.kk_anggota a set polut = true
         where a.status = 'aktif' and ((a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_lain.mahasiswa_id and v_ang.polut and v_ang.status = 'aktif')
                                    or (a.kelompok_id = v_lain.kelompok_id and a.mahasiswa_id = v_mhs and v_lain.polut and v_lain.status = 'aktif'));
        v_tanpa := array[p_kelompok_id, v_lain.kelompok_id];
        if v_ang.polut <> v_lain.polut and v_ang.status = 'aktif' and v_lain.status = 'aktif' then
          warn := warn || jsonb_build_object('pesan', case when v_ang.polut then format('Tim polut kelompok %s sekarang %s (menggantikan %s).', v_kel.no, v_lain.nama, v_orang.nama)
                                                           else format('Tim polut kelompok %s sekarang %s (menggantikan %s).', v_lain.no, v_orang.nama, v_lain.nama) end);
        end if;
      end if;

    else  -- keluarkan
      if private.kk_anggota_bernilai(p_kelompok_id, v_mhs) then
        raise exception '% sudah punya nilai di kelompok %; tidak bisa dikeluarkan. Ubah statusnya menjadi "mundur".', v_orang.nim, v_kel.no
          using errcode = '23503';
      end if;
      delete from sipintas.kk_anggota a where a.kelompok_id = p_kelompok_id and a.mahasiswa_id = v_mhs;
      if v_ang.polut then v_tanpa := array[p_kelompok_id]; end if;
      v_pesan := format('%s - %s dikeluarkan dari kelompok %s (data mahasiswa tetap ada).', v_orang.nim, v_orang.nama, v_kel.no);
    end if;
  else
    raise exception 'Aksi "%" tidak dikenal.', p_aksi using errcode = '22023';
  end if;

  -- polut yang pindah tetap tim polut bila kelompok barunya belum punya
  if p_aksi in ('tambah', 'pindah') and v_ang.polut then
    update sipintas.kk_anggota a set polut = true where a.periode_id = v_kel.periode_id and a.mahasiswa_id = v_mhs
       and not exists (select 1 from sipintas.kk_anggota b where b.kelompok_id = a.kelompok_id and b.polut and b.status = 'aktif');
  end if;
  if cardinality(v_tanpa) > 0 then
    select string_agg(k.no::text, ', ' order by k.no) into v_teks from sipintas.kk_kelompok k
     where k.id = any (v_tanpa) and exists (select 1 from sipintas.kk_anggota a where a.kelompok_id = k.id and a.status = 'aktif')
       and not exists (select 1 from sipintas.kk_anggota a where a.kelompok_id = k.id and a.polut and a.status = 'aktif');
    if v_teks is not null then
      warn := warn || jsonb_build_object('pesan', format('Kelompok %s sekarang belum punya tim polut. Pilih penggantinya pada kolom Polut di dialog kelompok itu.', v_teks));
    end if;
  end if;

  -- anggota yang masuk ke kelompok yang penilaiannya sudah final -> perlu dibuka agar ia dapat dinilai
  select string_agg(format('kel. %s %s', x.kelompok_no, x.komponen_nama), ', ' order by x.kelompok_no, x.komponen_urutan) into v_teks
    from sipintas.v_kk_penilaian x
   where x.dikunci and exists (select 1 from sipintas.kk_anggota a where a.kelompok_id = x.kelompok_id and a.mahasiswa_id = any (v_cek) and a.status = 'aktif'
                                  and (x.komponen_kode <> 'shift1' or a.polut = x.polut));
  if v_teks is not null then
    warn := warn || jsonb_build_object('pesan', format('Penilaian yang sudah final (%s) belum memuat anggota baru; buka kuncinya agar penilai dapat melengkapi nilai.', v_teks));
  end if;
  return jsonb_build_object('pesan', v_pesan, 'peringatan', warn, 'mahasiswa_id', v_mhs, 'kelompok_tujuan', v_tujuan);
end $$;

-- ---------------------------------------------------------------- 7. Monitoring Progress dan presensi
-- Dengan p_kelompok: hak mengisi progres kelompok itu (penilai tim polut tidak termasuk). Tanpa p_kelompok: bertugas di shift mana saja, untuk presensi.
create or replace function private.kk_shift_saya(p_periode uuid, p_kelompok uuid default null)
returns int[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct right(km.kode, 1)::int order by right(km.kode, 1)::int), '{}')
    from sipintas.kk_penilaian p
    join sipintas.kk_komponen km on km.id = p.komponen_id
   where km.periode_id = p_periode and km.kode in ('shift1', 'shift2', 'shift3')
     and p.penilai_id = private.orang_saya()
     and (p_kelompok is null or (p.kelompok_id = p_kelompok and not p.polut))
$$;

create or replace function private.kk_dosen_shift(p_periode uuid)
returns table (kelompok_id uuid, dosen jsonb) language sql stable security definer set search_path = '' as $$
  select p.kelompok_id, jsonb_object_agg(right(km.kode, 1), jsonb_build_object(
           'kode', coalesce(d.kode_dosen, o.nama), 'nama', coalesce(d.nama_gelar, o.nama), 'saya', p.penilai_id = private.orang_saya()))
    from sipintas.kk_penilaian p
    join sipintas.kk_komponen km on km.id = p.komponen_id
    join core.orang o on o.id = p.penilai_id
    left join core.dosen d on d.orang_id = p.penilai_id
   where km.periode_id = p_periode and km.kode in ('shift1', 'shift2', 'shift3') and not p.polut
   group by p.kelompok_id
$$;

create or replace function sipintas.kk_monitoring_kelompok(p_kelompok_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_kel record; v_detil int;
begin
  perform private.kk_cek_lihat_monitoring();
  select k.id, k.no, k.lokasi, k.lokasi_id, k.periode_id, p.nama as periode, p.dikunci into v_kel
    from sipintas.kk_kelompok k join sipintas.kk_periode p on p.id = k.periode_id where k.id = p_kelompok_id;
  if not found then raise exception 'Kelompok tidak ditemukan.' using errcode = 'P0002'; end if;
  select d.titik into v_detil from sipintas.kk_detil d where d.kelompok_id = p_kelompok_id order by d.tanggal desc limit 1;
  return jsonb_build_object(
    'hari_ini', private.kk_hari_ini(), 'dikunci', v_kel.dikunci, 'admin', private.kk_admin(),
    'periode_id', v_kel.periode_id, 'periode', v_kel.periode, 'jadwal', private.kk_jadwal_json(v_kel.periode_id),
    'shift_saya', to_jsonb(private.kk_shift_saya(v_kel.periode_id, p_kelompok_id)),
    'id', v_kel.id, 'no', v_kel.no, 'lokasi', v_kel.lokasi, 'lokasi_id', v_kel.lokasi_id,
    'dosen', coalesce((select ds.dosen from private.kk_dosen_shift(v_kel.periode_id) ds where ds.kelompok_id = p_kelompok_id), '{}'::jsonb),
    'anggota', coalesce((select jsonb_agg(jsonb_build_object('id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'mundur', a.status <> 'aktif', 'polut', a.polut and a.status = 'aktif',
          'presensi', coalesce((select jsonb_object_agg(pr.tanggal, pr.status) from sipintas.kk_presensi pr
                                 where pr.periode_id = a.periode_id and pr.mahasiswa_id = a.mahasiswa_id), '{}'::jsonb)) order by a.urutan, o.nama)
        from sipintas.kk_anggota a join core.orang o on o.id = a.mahasiswa_id join core.mahasiswa m on m.orang_id = a.mahasiswa_id
       where a.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'kerangka', coalesce((select jsonb_agg(private.kk_baris(to_jsonb(x)) order by x.tanggal) from sipintas.kk_kerangka x where x.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'detil', coalesce((select jsonb_agg(private.kk_baris(to_jsonb(x)) order by x.tanggal) from sipintas.kk_detil x where x.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'plot', coalesce((select jsonb_agg(private.kk_baris(to_jsonb(x))
          || jsonb_build_object('persen', private.kk_persen_plot(x.titik, v_detil)) order by x.tanggal)
        from sipintas.kk_plot x where x.kelompok_id = p_kelompok_id), '[]'::jsonb),
    'uji', (select private.kk_baris(to_jsonb(u)) from sipintas.kk_uji_peta u where u.kelompok_id = p_kelompok_id),
    'kelompok_lain', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'no', k.no,
          'menguji', (select min(z.no) from sipintas.kk_uji_peta u join sipintas.kk_kelompok z on z.id = u.kelompok_id
                       where u.penguji_id = k.id and u.kelompok_id <> p_kelompok_id)) order by k.no)
        from sipintas.kk_kelompok k where k.periode_id = v_kel.periode_id and k.id <> p_kelompok_id), '[]'::jsonb));
end $$;

create or replace function sipintas.kk_presensi(p_periode_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_kunci boolean;
begin
  perform private.kk_cek_lihat_monitoring();
  select p.dikunci into v_kunci from sipintas.kk_periode p where p.id = p_periode_id;
  if not found then raise exception 'Periode Kemah Kerja tidak ditemukan.' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'hari_ini', private.kk_hari_ini(), 'dikunci', v_kunci, 'admin', private.kk_admin(),
    'jadwal', private.kk_jadwal_json(p_periode_id), 'shift_saya', to_jsonb(private.kk_shift_saya(p_periode_id)),
    'kelompok', coalesce((select jsonb_agg(x.j order by x.no) from (
        select k.no, jsonb_build_object('id', k.id, 'no', k.no, 'lokasi', k.lokasi, 'anggota',
                 jsonb_agg(jsonb_build_object('id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'mundur', a.status <> 'aktif', 'polut', a.polut and a.status = 'aktif',
                                              'presensi', coalesce(pr.isi, '{}'::jsonb)) order by a.urutan, o.nama)) as j
          from sipintas.kk_kelompok k
          join sipintas.kk_anggota a on a.kelompok_id = k.id
          join core.orang o on o.id = a.mahasiswa_id
          join core.mahasiswa m on m.orang_id = a.mahasiswa_id
          left join (select z.mahasiswa_id, jsonb_object_agg(z.tanggal, z.status) as isi from sipintas.kk_presensi z
                      where z.periode_id = p_periode_id group by z.mahasiswa_id) pr on pr.mahasiswa_id = a.mahasiswa_id
         where k.periode_id = p_periode_id group by k.id) x), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- 8. Dashboard Eksekutif: beban KK per dosen
create or replace function sipintas.eks_data()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  if not private.is_eksekutif() then
    raise exception 'Dashboard Eksekutif khusus pejabat departemen/prodi yang diberi akses.' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'dibuat', now(), 'hari_ini', current_date, 'jabatan', private.jabatan_eksekutif(),
    -- dosen (+ orang lain yang muncul sebagai pembimbing/penilai, mis. promotor eksternal)
    'dosen', coalesce((
      select jsonb_agg(jsonb_build_object('id', o.id, 'kode', d.kode_dosen, 'nama', coalesce(d.nama_gelar, g.nama_gelar, o.nama),
                                          'pendek', o.nama, 'status', coalesce(d.status, case when g.orang_id is not null then 'Eksternal' end),
                                          'dosen', d.orang_id is not null) order by o.nama)
      from core.orang o left join core.dosen d on d.orang_id = o.id left join core.tamu g on g.orang_id = o.id
      where d.orang_id is not null
         or o.id in (select p.orang_id from sipintas.pembimbing p)
         or o.id in (select k.pembimbing_id from sipintas.kp_kelompok k)
         or o.id in (select n.penilai_id from sipintas.prgg_penilaian n)
         or o.id in (select n.penilai_id from sipintas.kk_penilaian n)), '[]'),
    -- tugas akhir: tanpa nilai
    'ta', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'j', t.jenis, 's', t.status, 'a', coalesce(m.angkatan, 2000 + left(m.nim, 2)::int), 'nim', m.nim, 'n', o.nama,
        'm', t.tanggal_mulai, 'x', t.tanggal_selesai,
        'p', (select jsonb_agg(p.orang_id order by p.urutan) from sipintas.pembimbing p where p.tugas_akhir_id = t.id),
        'u', (select jsonb_agg(jsonb_build_array(u.tahap, u.tanggal) order by u.tanggal)
              from sipintas.ujian u where u.tugas_akhir_id = t.id and u.status <> 'dibatalkan' and u.tanggal is not null)))
      from sipintas.tugas_akhir t join core.mahasiswa m on m.orang_id = t.mahasiswa_id join core.orang o on o.id = t.mahasiswa_id), '[]'),
    -- ujian yang sudah dijadwalkan + penguji di luar slot pembimbing (beban menguji)
    'uji', coalesce((
      select jsonb_agg(jsonb_build_object('j', t.jenis, 't', u.tahap, 'd', u.tanggal,
        'g', (select jsonb_agg(g.orang_id) from sipintas.penguji g
              where g.ujian_id = u.id and not exists (select 1 from sipintas.peran_tahap pt where pt.jenis = t.jenis
                    and pt.tahap = u.tahap and pt.peran = g.peran and pt.dari_pembimbing is not null))))
      from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id
      where u.status <> 'dibatalkan' and u.tanggal is not null and not (t.jenis = 'tesis' and u.tahap = 'publikasi')), '[]'),
    -- KP: per kelompok (pembimbing), rentang pelaksanaan
    'kp', coalesce((
      select jsonb_agg(jsonb_build_object('pid', p.kode, 'k', k.no, 'g', k.pembimbing_id,
        'n', (select count(*) from sipintas.kp_anggota a where a.kelompok_id = k.id and a.status = 'aktif'),
        'm', lower(r.rg), 's', upper(r.rg) - 1))
      from sipintas.kp_kelompok k join sipintas.kp_periode p on p.id = k.periode_id
      cross join lateral (select case
          when k.tanggal_mulai is not null then daterange(k.tanggal_mulai, coalesce(k.tanggal_selesai, k.tanggal_mulai), '[]')
          when p.semester is not null then private.rentang_semester(left(p.kode, 4)::int, p.semester)
          when p.tanggal_mulai is not null then daterange(p.tanggal_mulai, coalesce(p.tanggal_selesai, p.tanggal_mulai), '[]')
          else private.rentang_semester(left(p.kode, 4)::int, null) end as rg) r
      where k.pembimbing_id is not null), '[]'),
    -- PRGG: per penugasan (pembimbing / penguji) per mata kuliah
    'prgg', coalesce((
      select jsonb_agg(jsonb_build_object('pid', p.kode, 'mk', mk.nama, 'k', kl.no, 'peran', km.kode, 'g', n.penilai_id,
        'n', (select count(*) from sipintas.prgg_anggota a where a.kelompok_id = kl.id and a.status = 'aktif'),
        'm', lower(r.rg), 's', upper(r.rg) - 1))
      from sipintas.prgg_penilaian n
      join sipintas.prgg_komponen km on km.id = n.komponen_id
      join sipintas.prgg_mk mk on mk.id = km.mk_id
      join sipintas.prgg_kelompok kl on kl.id = n.kelompok_id
      join sipintas.prgg_periode p on p.id = kl.periode_id
      cross join lateral (select case
          when mk.semester_ke is not null then private.rentang_semester(left(p.kode, 4)::int, case when mk.semester_ke % 2 = 1 then 'gasal' else 'genap' end)
          when p.semester is not null then private.rentang_semester(left(p.kode, 4)::int, p.semester)
          when p.tanggal_mulai is not null then daterange(p.tanggal_mulai, coalesce(p.tanggal_selesai, p.tanggal_mulai), '[]')
          when p.tanggal_selesai is not null then private.semester_dari(p.tanggal_selesai)
          else private.rentang_semester(left(p.kode, 4)::int, null) end as rg) r), '[]'),
    -- KK: per kelompok dan penilai (hanya semester pelaksanaan KK); Shift 1: tim polut dan anggota lain dihitung pada penilainya masing-masing
    'kk', coalesce((
      select jsonb_agg(jsonb_build_object('pid', x.kode, 'k', x.no, 'g', x.penilai_id, 'komp', x.komp,
                                          'n', (select count(*) from sipintas.kk_anggota a where a.kelompok_id = x.kelompok_id and a.status = 'aktif'
                                                   and (x.semua or (a.polut and x.tim_polut) or (not a.polut and x.kelompok))),
                                          'm', lower(x.rg), 's', upper(x.rg) - 1))
      from (select p.kode, kl.no, kl.id as kelompok_id, n.penilai_id,
                   jsonb_agg(km.nama || case when n.polut then ' (Tim Polut)' else '' end order by km.urutan, n.polut) as komp,
                   bool_or(km.kode <> 'shift1') as semua, bool_or(n.polut) as tim_polut, bool_or(not n.polut) as kelompok,
                   case when p.semester is not null then private.rentang_semester(left(p.kode, 4)::int, p.semester)
                        when p.tanggal_mulai is not null then private.semester_dari(p.tanggal_mulai)
                        else private.rentang_semester(left(p.kode, 4)::int, null) end as rg
            from sipintas.kk_penilaian n
            join sipintas.kk_komponen km on km.id = n.komponen_id
            join sipintas.kk_kelompok kl on kl.id = n.kelompok_id
            join sipintas.kk_periode p on p.id = kl.periode_id
            where n.penilai_id is not null
            group by p.kode, p.semester, p.tanggal_mulai, kl.id, kl.no, n.penilai_id) x), '[]')
  ) into v;
  return v;
end $$;

revoke execute on function sipintas.kk_rekap(uuid), sipintas.kk_kirim_polut(jsonb, boolean, date) from public, anon;
grant execute on function sipintas.kk_rekap(uuid), sipintas.kk_kirim_polut(jsonb, boolean, date) to authenticated, service_role;
grant execute on all functions in schema sipintas, private to service_role;
notify pgrst, 'reload schema';
