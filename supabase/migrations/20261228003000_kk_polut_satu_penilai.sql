-- =====================================================================
-- SIPINTAS Kemah Kerja: satu penilai untuk seluruh tim polut, dan penilai tim polut opsional di Studio (28 Des 2026)
-- Jalankan setelah 20261228002000_kk_tim_polut.sql. Aman dijalankan ulang; nilai yang sudah ada tidak berubah.
--
--   * kk_komponen.penilai_polut_id: dosen yang menilai seluruh tim polut di komponen itu (Shift 1 atau Studio). Baris penilaian tiap orang
--     (kk_penilaian.polut) mengikuti kolom ini dengan sendirinya, juga bila susunan tim polut berubah atau kelompok baru diunggah.
--   * Siapa dinilai di baris mana:
--       Shift 1 : penilai tim polut menilai polut, dosen kelompok menilai anggota lain (tidak berubah).
--       Studio  : dosen kelompok menilai semua anggota. Bila penilai tim polut ditentukan, ia menilai polut sekali lagi, dan nilai Studio polut
--                 adalah rata-rata keduanya (belum lengkap sebelum keduanya mengirim). Bila tidak ditentukan: nilai dosen kelompok saja.
--       Lainnya : dosen kelompok menilai semua anggota.
--     Dalam SQL: (anggota.polut or not penilaian.polut) and (komponen.kode <> 'shift1' or anggota.polut = penilaian.polut)
--   * kk_atur_penilai: butir {"tim_polut": true, "komponen_id": .., "penilai_id": ..} menggantikan penugasan polut per kelompok.
-- =====================================================================

-- ---------------------------------------------------------------- 1. Kolom
alter table sipintas.kk_komponen add column if not exists penilai_polut_id uuid references core.orang(id);
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'sipintas.kk_komponen'::regclass and conname = 'kk_komponen_penilai_polut') then
    alter table sipintas.kk_komponen add constraint kk_komponen_penilai_polut check (penilai_polut_id is null or kode in ('shift1', 'studio'));
  end if;
end $$;
comment on column sipintas.kk_komponen.penilai_polut_id is 'Penilai seluruh tim polut (Shift 1; di Studio opsional dan dirata-rata dengan dosen kelompok)';
comment on column sipintas.kk_penilaian.polut is 'Penilaian khusus tim polut (Shift 1 atau Studio); penilainya mengikuti kk_komponen.penilai_polut_id';

-- ---------------------------------------------------------------- 2. Penjaga dan penyamaan baris
create or replace function private.kk_cek_penilaian()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_kode text; v_polut uuid;
begin
  select k.kode, k.penilai_polut_id into v_kode, v_polut from sipintas.kk_komponen k
  where k.id = new.komponen_id and k.periode_id = private.kk_periode_kelompok(new.kelompok_id);
  if not found then
    raise exception 'Komponen tidak termasuk periode kelompok ini.' using errcode = '23514';
  end if;
  if new.polut and v_kode not in ('shift1', 'studio') then
    raise exception 'Penilaian tim polut hanya ada pada Shift 1 dan Studio.' using errcode = '23514';
  end if;
  if new.polut and tg_op = 'INSERT' then new.penilai_id := coalesce(new.penilai_id, v_polut); end if;
  if new.polut and new.penilai_id is distinct from v_polut and (tg_op = 'INSERT' or new.penilai_id is distinct from old.penilai_id) then
    raise exception 'Penilai tim polut satu dosen untuk semua kelompok. Pilih dosennya di tab "Atur penilai", baris Tim Polut.' using errcode = '23514';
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

-- Penanda polut tidak boleh berubah selama skor mahasiswa itu tersimpan di baris yang tidak lagi memuatnya
create or replace function private.kk_cek_polut()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_komp text;
begin
  if new.polut <> old.polut then
    select case k.kode when 'shift1' then 'Shift 1' else 'Studio' end into v_komp
      from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id join sipintas.kk_komponen k on k.id = p.komponen_id
     where p.kelompok_id = new.kelompok_id and n.mahasiswa_id = new.mahasiswa_id and (p.polut or k.kode = 'shift1') and p.polut <> new.polut
     order by k.urutan limit 1;
    if found then
      raise exception 'Nilai % % sudah tersimpan sebagai %, jadi penanda tim polutnya tidak dapat diubah.', v_komp,
        (select o.nama from core.orang o where o.id = new.mahasiswa_id), case when old.polut then 'tim polut' else 'anggota kelompok, bukan tim polut' end using errcode = '23503';
    end if;
  end if;
  return new;
end $$;

-- Menyamakan baris penilaian tim polut dengan penilai yang ditentukan di komponen. Baris yang sudah final tidak disentuh.
create or replace function private.kk_samakan_polut(p_periode uuid, p_kelompok uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into sipintas.kk_penilaian as p (kelompok_id, komponen_id, polut, penilai_id)
  select a.kelompok_id, k.id, true, k.penilai_polut_id
    from sipintas.kk_komponen k join sipintas.kk_anggota a on a.periode_id = k.periode_id and a.polut and a.status = 'aktif'
   where k.periode_id = p_periode and k.penilai_polut_id is not null and (p_kelompok is null or a.kelompok_id = p_kelompok)
  on conflict (kelompok_id, komponen_id, polut) do update set penilai_id = excluded.penilai_id
   where not p.dikunci and p.penilai_id is distinct from excluded.penilai_id;
  if p_kelompok is not null then return; end if;
  -- penilai dikosongkan: baris tanpa skor dihapus, yang berisi skor (Shift 1) tetap ada tanpa penilai
  delete from sipintas.kk_penilaian p using sipintas.kk_komponen k
   where k.id = p.komponen_id and k.periode_id = p_periode and k.penilai_polut_id is null and p.polut and not p.dikunci
     and not exists (select 1 from sipintas.kk_nilai n where n.penilaian_id = p.id);
  update sipintas.kk_penilaian p set penilai_id = null from sipintas.kk_komponen k
   where k.id = p.komponen_id and k.periode_id = p_periode and k.penilai_polut_id is null and p.polut and not p.dikunci and p.penilai_id is not null;
end $$;

create or replace function private.kk_polut_berubah()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'kk_komponen' then perform private.kk_samakan_polut(new.periode_id);
  else perform private.kk_samakan_polut(new.periode_id, new.kelompok_id);
  end if;
  return null;
end $$;
drop trigger if exists trg_kk_komponen_polut on sipintas.kk_komponen;
create trigger trg_kk_komponen_polut after update of penilai_polut_id on sipintas.kk_komponen for each row
  when (new.penilai_polut_id is distinct from old.penilai_polut_id) execute function private.kk_polut_berubah();
drop trigger if exists trg_kk_anggota_samakan on sipintas.kk_anggota;
create trigger trg_kk_anggota_samakan after insert or update of polut, status on sipintas.kk_anggota for each row
  when (new.polut and new.status = 'aktif') execute function private.kk_polut_berubah();

-- Nama penilai tim polut suatu komponen, supaya dosen kelompok tahu siapa yang (juga) menilai utusannya
create or replace function private.kk_penilai_polut(p_komponen int)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(d.nama_gelar, o.nama) from sipintas.kk_komponen k join core.orang o on o.id = k.penilai_polut_id left join core.dosen d on d.orang_id = o.id
   where k.id = p_komponen
$$;
revoke execute on function private.kk_samakan_polut(uuid, uuid), private.kk_polut_berubah(), private.kk_penilai_polut(int) from public, anon, authenticated;
grant execute on function private.kk_penilai_polut(int) to authenticated;

-- ---------------------------------------------------------------- 3. View
create or replace view sipintas.v_kk_komponen with (security_invoker = true) as
select k.id, k.periode_id, k.kode, k.nama, k.grup, k.urutan, k.bobot, k.pengisi, k.peran_penilai, k.dibuka, k.petunjuk,
       (select count(*) from sipintas.kk_butir b where b.komponen_id = k.id)::int as jumlah_butir,
       (select sum(x.bobot) from sipintas.kk_komponen x where x.periode_id = k.periode_id) as total_bobot_periode,
       k.penilai_polut_id
from sipintas.kk_komponen k;

create or replace view sipintas.v_kk_penilaian with (security_invoker = true) as
select p.id, kl.periode_id, p.kelompok_id, kl.no as kelompok_no, kl.lokasi,
       p.komponen_id, k.kode as komponen_kode, k.nama || case when p.polut then ' (Tim Polut)' else '' end as komponen_nama, k.urutan as komponen_urutan,
       k.pengisi, case when p.polut then 'Penilai Tim Polut' else k.peran_penilai end as peran_penilai, k.dibuka,
       p.penilai_id, coalesce(d.nama_gelar, o.nama) as penilai_nama, d.kode_dosen as penilai_kode, o.email as penilai_email,
       p.tanggal, p.dikunci, p.dikirim_at, p.diisi_oleh, p.sumber, p.catatan, p.updated_at,
       (select count(*) from sipintas.kk_anggota a where a.kelompok_id = p.kelompok_id and a.status = 'aktif'
           and (a.polut or not p.polut) and (k.kode <> 'shift1' or a.polut = p.polut))::int as jumlah_anggota,
       (select count(*) from sipintas.kk_butir b where b.komponen_id = p.komponen_id)::int as jumlah_butir,
       (select count(*) from sipintas.kk_nilai n
          join sipintas.kk_anggota a on a.kelompok_id = p.kelompok_id and a.mahasiswa_id = n.mahasiswa_id and a.status = 'aktif'
                                        and (a.polut or not p.polut) and (k.kode <> 'shift1' or a.polut = p.polut)
         where n.penilaian_id = p.id)::int as jumlah_terisi,
       case when p.dikunci then 'final'
            when exists (select 1 from sipintas.kk_nilai n where n.penilaian_id = p.id) then 'draf'
            else 'belum' end as status,
       kl.lokasi_id,
       p.polut,
       case when k.penilai_polut_id is not null and not p.polut then private.kk_penilai_polut(k.id) end as penilai_polut
from sipintas.kk_penilaian p
join sipintas.kk_kelompok kl on kl.id = p.kelompok_id
join sipintas.kk_komponen k on k.id = p.komponen_id
left join core.orang o on o.id = p.penilai_id
left join core.dosen d on d.orang_id = p.penilai_id;
drop function if exists private.kk_penilai_polut(uuid);   -- versi per kelompok, tidak dipakai lagi

-- Satu baris per mahasiswa dan komponen. Polut di Studio yang penilai tim polutnya ditentukan punya dua penilaian: terisi/jumlah_butir dijumlahkan,
-- nilainya dirata-rata, dan final hanya bila keduanya final (penilaian dosen kelompok tetap ditunggu walau dosennya belum ditugaskan).
create or replace view sipintas.v_kk_nilai_komponen with (security_invoker = true) as
with x as (
  select a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id as komponen_id, k.kode as komponen_kode, k.bobot,
         p.id as penilaian_id, s.polut, coalesce(p.dikunci, false) as dikunci,
         count(n.skor)::int as terisi,
         (select count(*) from sipintas.kk_butir b where b.komponen_id = k.id)::int as jumlah_butir,
         sum(b.bobot * n.skor) / nullif(sum(b.bobot) filter (where n.skor is not null), 0) as nilai,
         sum(b.bobot * n.skor) / nullif((select sum(x.bobot) from sipintas.kk_butir x where x.komponen_id = k.id), 0)
           * k.bobot / 100 as kontribusi
  from sipintas.kk_anggota a
  join sipintas.kk_komponen k on k.periode_id = a.periode_id
  join (values (false), (true)) s(polut) on case when k.kode = 'shift1' then s.polut = a.polut when s.polut then a.polut and k.penilai_polut_id is not null else true end
  left join sipintas.kk_penilaian p on p.kelompok_id = a.kelompok_id and p.komponen_id = k.id and p.polut = s.polut
  left join sipintas.kk_nilai n on n.penilaian_id = p.id and n.mahasiswa_id = a.mahasiswa_id
  left join sipintas.kk_butir b on b.id = n.butir_id
  group by a.periode_id, a.kelompok_id, a.mahasiswa_id, k.id, k.kode, k.bobot, s.polut, p.id, p.dikunci
)
select x.periode_id, x.kelompok_id, x.mahasiswa_id, x.komponen_id, x.komponen_kode, x.bobot,
       (array_agg(x.penilaian_id order by x.polut))[1] as penilaian_id, bool_and(x.dikunci) as final,
       sum(x.terisi)::int as terisi, sum(x.jumlah_butir)::int as jumlah_butir,
       round(case when count(*) = 1 then max(x.nilai) else avg(x.nilai) end, 2) as nilai,
       case when count(*) = 1 then max(x.kontribusi) else avg(x.kontribusi) end as kontribusi
from x
group by x.periode_id, x.kelompok_id, x.mahasiswa_id, x.komponen_id, x.komponen_kode, x.bobot;
grant select on sipintas.v_kk_komponen, sipintas.v_kk_penilaian, sipintas.v_kk_nilai_komponen to authenticated;

-- ---------------------------------------------------------------- 4. Rekap
create or replace function sipintas.kk_rekap(p_periode_id uuid)
returns table (kelompok_id uuid, kelompok_no smallint, lokasi text, mahasiswa_id uuid, nim text, nama text, status text,
               komponen jsonb, lengkap boolean, semua_final boolean, nilai_akhir numeric, huruf text, polut boolean)
language sql stable security definer set search_path = '' as $$
  with ok as (select private.kk_pantau() as boleh),
  kom as (
    select k.id, k.kode, k.bobot, k.penilai_polut_id is not null as tim_polut,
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
  tiap as (   -- satu baris per mahasiswa, komponen, dan penilaian yang ditunggu baginya (dua untuk polut di Studio bila penilai tim polutnya ditentukan)
    select ang.kelompok_id, ang.mahasiswa_id, kom.kode, kom.nb, s.polut,
           coalesce(nil.terisi, 0) as terisi, coalesce(pen.dikunci, false) as final,
           nil.sbs / nullif(nil.sbi, 0) as nilai,
           nil.sbs / nullif(kom.sb, 0) * kom.bobot / 100 as kontribusi
    from ang cross join kom
    join (values (false), (true)) s(polut) on case when kom.kode = 'shift1' then s.polut = ang.polut when s.polut then ang.polut and kom.tim_polut else true end
    left join pen on pen.kelompok_id = ang.kelompok_id and pen.komponen_id = kom.id and pen.polut = s.polut
    left join nil on nil.penilaian_id = pen.id and nil.mahasiswa_id = ang.mahasiswa_id),
  per as (    -- dua penilaian: nilainya dirata-rata, dan lengkap/final hanya bila keduanya
    select t.kelompok_id, t.mahasiswa_id, t.kode, sum(t.nb)::int as nb, sum(t.terisi)::int as terisi, bool_and(t.final) as final,
           round(case when count(*) = 1 then max(t.nilai) else avg(t.nilai) end, 2) as nilai,
           case when count(*) = 1 then max(t.kontribusi) else avg(t.kontribusi) end as kontribusi,
           case when count(*) > 1 then jsonb_build_object('bagian', jsonb_agg(jsonb_build_object('polut', t.polut, 'nilai', round(t.nilai, 2),
              'terisi', t.terisi, 'jumlah_butir', t.nb, 'final', t.final) order by t.polut)) else '{}' end as bagian
    from tiap t group by t.kelompok_id, t.mahasiswa_id, t.kode),
  agg as (
    select per.kelompok_id, per.mahasiswa_id,
           jsonb_object_agg(per.kode, jsonb_build_object('nilai', per.nilai, 'kontribusi', round(per.kontribusi, 4),
              'terisi', per.terisi, 'jumlah_butir', per.nb, 'final', per.final) || per.bagian) as komponen,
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
    -- Mahasiswa yang tidak dinilai di baris ini. Kolom kosong (formulir yang dibuka sebelum polut ditetapkan) dilewati.
    if (v.polut and not v_ang.polut) or (v.kode = 'shift1' and v_ang.polut <> v.polut) then
      if not exists (select 1 from jsonb_each_text(m.value) e where btrim(e.value) <> '') then continue; end if;
      if v.polut then raise exception '% bukan tim polut kelompok ini, jadi tidak dinilai penilai tim polut. Muat ulang halaman.', v_ang.nama using errcode = '22023'; end if;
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
    where a.kelompok_id = v.kelompok_id and a.status = 'aktif' and (a.polut or not v.polut) and (v.kode <> 'shift1' or a.polut = v.polut) and bt.komponen_id = v.komponen_id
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

-- Nilai beberapa orang tim polut sekaligus (Shift 1 atau Studio): [{"penilaian_id": "...", "skor": {"<mahasiswa>": {"<butir>": 80}}}]. Semua tersimpan atau tidak sama sekali.
create or replace function sipintas.kk_kirim_polut(p_data jsonb, p_final boolean default false, p_tanggal date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_id uuid; v_polut boolean; hasil jsonb := '[]';
begin
  if p_data is null or jsonb_typeof(p_data) <> 'array' or jsonb_array_length(p_data) = 0 then raise exception 'Tidak ada nilai yang dikirim.' using errcode = '22023'; end if;
  for r in select x.value from jsonb_array_elements(p_data) x order by x.value ->> 'penilaian_id' loop
    v_id := (r ->> 'penilaian_id')::uuid;
    select p.polut into v_polut from sipintas.kk_penilaian p where p.id = v_id;
    if not found then raise exception 'Penugasan tim polut sudah berubah. Muat ulang halaman.' using errcode = 'P0002'; end if;
    if not v_polut then raise exception 'Penilaian ini bukan penilaian tim polut.' using errcode = '22023'; end if;
    hasil := hasil || sipintas.kk_kirim_nilai(v_id, r -> 'skor', p_final, p_tanggal);   -- hak akses, kunci, dan kelengkapan diperiksa di sana
  end loop;
  return hasil;
end $$;

-- ---------------------------------------------------------------- 6. Penugasan dan anggota
-- Menentukan, mengganti, atau mengosongkan penilai seluruh tim polut di satu komponen (dipanggil kk_atur_penilai setelah hak admin dan kunci periode diperiksa).
-- Hasil: {"diubah": true}, {"galat": pesan}, {"konfirmasi": pesan}, atau {} bila tidak ada yang berubah.
create or replace function private.kk_ganti_penilai_polut(p_periode uuid, p_komponen int, p_penilai uuid, p_hapus boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_k record; v_nama text; v_teks text; v_skor int; v_mhs int;
begin
  select k.kode, k.penilai_polut_id into v_k from sipintas.kk_komponen k where k.id = p_komponen and k.periode_id = p_periode for update;
  if not found then raise exception 'Komponen tidak termasuk periode ini.' using errcode = '22023'; end if;
  if v_k.kode not in ('shift1', 'studio') then raise exception 'Penilai tim polut hanya ada pada Shift 1 dan Studio.' using errcode = '22023'; end if;
  if v_k.penilai_polut_id is not distinct from p_penilai then return '{}'; end if;
  if p_penilai is not null and not exists (select 1 from sipintas.kk_anggota a where a.periode_id = p_periode and a.polut and a.status = 'aktif') then
    return jsonb_build_object('galat', 'Belum ada tim polut pada periode ini. Pilih anggotanya di dialog kelompok.');
  end if;
  v_nama := case v_k.kode when 'shift1' then 'Shift 1' else 'Studio' end;
  perform 1 from sipintas.kk_penilaian p where p.komponen_id = p_komponen and p.polut for update;
  select string_agg(kl.no::text, ', ' order by kl.no) into v_teks
    from sipintas.kk_penilaian p join sipintas.kk_kelompok kl on kl.id = p.kelompok_id where p.komponen_id = p_komponen and p.polut and p.dikunci;
  if v_teks is not null then
    return jsonb_build_object('galat', format('%s tim polut: nilai kelompok %s sudah final; buka kunci dulu untuk mengganti penilai.', v_nama, v_teks));
  end if;
  -- Studio tanpa penilai tim polut berarti nilainya tidak lagi dirata-rata, jadi drafnya dibuang (setelah disetujui)
  if p_penilai is null and v_k.kode <> 'shift1' then
    select count(*), count(distinct n.mahasiswa_id) into v_skor, v_mhs
      from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id where p.komponen_id = p_komponen and p.polut;
    if v_skor > 0 and not p_hapus then
      return jsonb_build_object('konfirmasi', format('%s tim polut: %s draf skor untuk %s mahasiswa akan dihapus. Nilai %s mereka kembali hanya dari dosen kelompoknya.', v_nama, v_skor, v_mhs, v_nama));
    end if;
    delete from sipintas.kk_nilai n using sipintas.kk_penilaian p where p.id = n.penilaian_id and p.komponen_id = p_komponen and p.polut;
  end if;
  update sipintas.kk_komponen k set penilai_polut_id = p_penilai where k.id = p_komponen;   -- baris tiap orang disamakan oleh trigger
  return jsonb_build_object('diubah', true);
end $$;
revoke execute on function private.kk_ganti_penilai_polut(uuid, int, uuid, boolean) from public, anon, authenticated;

create or replace function sipintas.kk_atur_penilai(p_periode_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; x jsonb; v_kel uuid; v_komp int; v_pen uuid; v_ada record; n int := 0; galat jsonb := '[]'; tanya jsonb := '[]';
begin
  if not private.kk_admin() then raise exception 'Hanya admin Kemah Kerja.' using errcode = '42501'; end if;
  if private.kk_periode_terkunci(p_periode_id) then raise exception 'Periode Kemah Kerja sudah dikunci.' using errcode = '55000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'array' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  for r in select value from jsonb_array_elements(p_data) loop
    v_kel := (r ->> 'kelompok_id')::uuid; v_komp := (r ->> 'komponen_id')::int; v_pen := nullif(r ->> 'penilai_id', '')::uuid;
    if coalesce((r ->> 'tim_polut')::boolean, false) then
      x := private.kk_ganti_penilai_polut(p_periode_id, v_komp, v_pen, coalesce((r ->> 'hapus_nilai')::boolean, false));
      if x ? 'diubah' then n := n + 1; end if;
      if x ? 'galat' then galat := galat || jsonb_build_object('pesan', x -> 'galat'); end if;
      if x ? 'konfirmasi' then tanya := tanya || jsonb_build_object('komponen_id', v_komp, 'pesan', x -> 'konfirmasi'); end if;
      continue;
    end if;
    if coalesce((r ->> 'polut')::boolean, false) then
      raise exception 'Penilai tim polut kini satu dosen untuk semua kelompok. Muat ulang halaman, lalu pilih dosennya di baris Tim Polut.' using errcode = '22023';
    end if;
    if not exists (select 1 from sipintas.kk_kelompok where id = v_kel and periode_id = p_periode_id)
       or not exists (select 1 from sipintas.kk_komponen where id = v_komp and periode_id = p_periode_id and pengisi = 'penilai') then
      raise exception 'Kelompok/komponen tidak termasuk periode ini.' using errcode = '22023';
    end if;
    select p.*, kl.no, k.nama as komp into v_ada from sipintas.kk_penilaian p
      join sipintas.kk_kelompok kl on kl.id = p.kelompok_id join sipintas.kk_komponen k on k.id = p.komponen_id
     where p.kelompok_id = v_kel and p.komponen_id = v_komp and not p.polut;
    if found then
      if v_ada.penilai_id is not distinct from v_pen then continue; end if;
      if v_ada.dikunci then
        galat := galat || jsonb_build_object('pesan', format('Kelompok %s, %s: nilai sudah final; buka kunci dulu untuk mengganti penilai.', v_ada.no, v_ada.komp));
        continue;
      end if;
      if v_pen is null and not exists (select 1 from sipintas.kk_nilai where penilaian_id = v_ada.id) then
        delete from sipintas.kk_penilaian where id = v_ada.id;
      else
        update sipintas.kk_penilaian set penilai_id = v_pen where id = v_ada.id;
      end if;
    elsif v_pen is not null then
      insert into sipintas.kk_penilaian (kelompok_id, komponen_id, penilai_id) values (v_kel, v_komp, v_pen);
    else
      continue;
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('diubah', n, 'galat', galat, 'konfirmasi', tanya);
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

  -- penilaian yang bergantung pada penanda polut: kedua baris Shift 1 dan baris tim polut di Studio. Ditahan sampai selesai, supaya tidak ada skor yang masuk di tengah pergantian
  perform 1 from sipintas.kk_penilaian p join sipintas.kk_komponen k on k.id = p.komponen_id
    where p.kelompok_id = p_kelompok and (p.polut or k.kode = 'shift1') for update of p;
  select string_agg(format('%s (%s)', case k.kode when 'shift1' then 'Shift 1' else 'Studio' end, case when p.polut then 'tim polut' else 'dosen kelompok' end), ', ' order by k.urutan, p.polut) into v_teks
    from sipintas.kk_penilaian p join sipintas.kk_komponen k on k.id = p.komponen_id
   where p.kelompok_id = p_kelompok and (p.polut or k.kode = 'shift1') and p.dikunci;
  if v_teks is not null then
    raise exception 'Nilai kelompok % sudah final: %. Buka kuncinya dulu sebelum mengganti tim polut.', v_no, v_teks using errcode = '55000';
  end if;

  -- draf yang tidak berlaku lagi: skor polut lama di baris tim polut, dan skor polut baru di penilaian Shift 1 kelompok
  select string_agg(format('%s (%s skor %s dari %s)', x.nama, x.n, x.komp, case when x.polut then 'penilai tim polut' else 'dosen kelompok' end), ', ' order by x.polut desc, x.urutan) into v_teks
    from (select o.nama, case k.kode when 'shift1' then 'Shift 1' else 'Studio' end as komp, k.urutan, p.polut, count(*) as n
            from sipintas.kk_nilai n join sipintas.kk_penilaian p on p.id = n.penilaian_id
            join sipintas.kk_komponen k on k.id = p.komponen_id join core.orang o on o.id = n.mahasiswa_id
           where p.kelompok_id = p_kelompok and (p.polut or k.kode = 'shift1')
             and ((n.mahasiswa_id = p_mhs and p.polut <> p_jadi) or (n.mahasiswa_id = v_lama.id and p.polut))
           group by o.nama, k.kode, k.urutan, p.polut) x;
  if v_teks is not null and not p_hapus then
    return jsonb_build_object('perlu_konfirmasi', true, 'mahasiswa_id', p_mhs,
      'pesan', format('Penilainya ikut berganti, sehingga draf skor berikut akan dihapus: %s.', v_teks));
  end if;
  delete from sipintas.kk_nilai n using sipintas.kk_penilaian p, sipintas.kk_komponen k
   where p.id = n.penilaian_id and k.id = p.komponen_id and p.kelompok_id = p_kelompok and (p.polut or k.kode = 'shift1')
     and ((n.mahasiswa_id = p_mhs and p.polut <> p_jadi) or (n.mahasiswa_id = v_lama.id and p.polut));

  update sipintas.kk_anggota a set polut = false where a.kelompok_id = p_kelompok and a.polut and a.status = 'aktif';
  if p_jadi then
    update sipintas.kk_anggota a set polut = true where a.kelompok_id = p_kelompok and a.mahasiswa_id = p_mhs and not a.polut;
    v_pesan := format('%s sekarang tim polut kelompok %s%s.', v_mhs.nama, v_no, case when v_lama.id is not null then ', menggantikan ' || v_lama.nama else '' end);
    if not exists (select 1 from sipintas.kk_kelompok g join sipintas.kk_komponen k on k.periode_id = g.periode_id and k.kode = 'shift1'
                    where g.id = p_kelompok and k.penilai_polut_id is not null) then
      warn := warn || jsonb_build_object('pesan', 'Penilai tim polut belum ditentukan. Pilih dosennya di tab "Atur penilai", baris Tim Polut.');
    end if;
  else
    v_pesan := format('%s tidak lagi menjadi tim polut kelompok %s.', v_mhs.nama, v_no);
    warn := warn || jsonb_build_object('pesan', format('Kelompok %s sekarang tanpa tim polut; seluruh anggotanya dinilai dosen Shift 1 kelompok.', v_no));
  end if;
  return jsonb_build_object('pesan', v_pesan, 'peringatan', warn, 'mahasiswa_id', p_mhs);
end $$;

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
                                  and (a.polut or not x.polut) and (x.komponen_kode <> 'shift1' or a.polut = x.polut));
  if v_teks is not null then
    warn := warn || jsonb_build_object('pesan', format('Penilaian yang sudah final (%s) belum memuat anggota baru; buka kuncinya agar penilai dapat melengkapi nilai.', v_teks));
  end if;
  return jsonb_build_object('pesan', v_pesan, 'peringatan', warn, 'mahasiswa_id', v_mhs, 'kelompok_tujuan', v_tujuan);
end $$;

-- ---------------------------------------------------------------- 7. Dashboard Eksekutif: beban KK per dosen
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
    -- KK: per kelompok dan penilai (hanya semester pelaksanaan KK); yang dihitung hanya mahasiswa yang benar-benar ia nilai (tim polut atau bukan)
    'kk', coalesce((
      select jsonb_agg(jsonb_build_object('pid', x.kode, 'k', x.no, 'g', x.penilai_id, 'komp', x.komp,
                                          'n', (select count(*) from sipintas.kk_anggota a where a.kelompok_id = x.kelompok_id and a.status = 'aktif'
                                                   and (x.semua or (a.polut and x.tim_polut) or (not a.polut and x.kelompok))),
                                          'm', lower(x.rg), 's', upper(x.rg) - 1))
      from (select p.kode, kl.no, kl.id as kelompok_id, n.penilai_id,
                   jsonb_agg(km.nama || case when n.polut then ' (Tim Polut)' else '' end order by km.urutan, n.polut) as komp,
                   bool_or(km.kode <> 'shift1' and not n.polut) as semua, bool_or(n.polut) as tim_polut, bool_or(not n.polut) as kelompok,
                   case when p.semester is not null then private.rentang_semester(left(p.kode, 4)::int, p.semester)
                        when p.tanggal_mulai is not null then private.semester_dari(p.tanggal_mulai)
                        else private.rentang_semester(left(p.kode, 4)::int, null) end as rg
            from sipintas.kk_penilaian n
            join sipintas.kk_komponen km on km.id = n.komponen_id
            join sipintas.kk_kelompok kl on kl.id = n.kelompok_id
            join sipintas.kk_periode p on p.id = kl.periode_id
            where n.penilai_id is not null   -- baris tim polut dari kelompok yang tidak lagi punya tim polut dilewati
              and (not n.polut or exists (select 1 from sipintas.kk_anggota a where a.kelompok_id = n.kelompok_id and a.polut and a.status = 'aktif'))
            group by p.kode, p.semester, p.tanggal_mulai, kl.id, kl.no, n.penilai_id) x), '[]')
  ) into v;
  return v;
end $$;

-- ---------------------------------------------------------------- 8. Penilai tim polut yang telanjur dipilih per kelompok dijadikan satu (yang terbanyak)
update sipintas.kk_komponen k set penilai_polut_id = x.penilai_id
  from (select distinct on (y.komponen_id) y.komponen_id, y.penilai_id
          from (select p.komponen_id, p.penilai_id, count(*) as n from sipintas.kk_penilaian p where p.polut and p.penilai_id is not null group by p.komponen_id, p.penilai_id) y
         order by y.komponen_id, y.n desc, y.penilai_id) x
 where x.komponen_id = k.id and k.penilai_polut_id is null and not private.kk_periode_terkunci(k.periode_id);

grant execute on all functions in schema sipintas, private to service_role;
notify pgrst, 'reload schema';

-- Pemeriksaan: penilai tim polut pada periode yang memakainya (dipilih di Admin Kemah Kerja, tab "Atur penilai", baris Tim Polut)
select p.nama as periode, case k.kode when 'shift1' then 'Shift 1' else 'Studio (opsional)' end as komponen, coalesce(o.nama, 'belum dipilih') as penilai_tim_polut, t.jumlah as jumlah_tim_polut
  from sipintas.kk_komponen k join sipintas.kk_periode p on p.id = k.periode_id left join core.orang o on o.id = k.penilai_polut_id
 cross join lateral (select count(*) as jumlah from sipintas.kk_anggota a where a.periode_id = p.id and a.polut and a.status = 'aktif') t
 where k.kode in ('shift1', 'studio') and t.jumlah > 0 and not p.dikunci
 order by p.kode desc, k.urutan;
