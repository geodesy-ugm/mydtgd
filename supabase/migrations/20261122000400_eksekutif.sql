-- =====================================================================
-- MyDTGD v2.0 — SIPINTAS · Dashboard Eksekutif (22 Nov 2026)
--
-- 1) Akses pejabat (Ketua/Sekretaris Departemen, Kaprodi/Sekprodi S1, Kaprodi S2 & S3)
--    diatur di spreadsheet "Autentifikasi MyDTGD" tab Akses: baris
--      email | eksekutif | pengguna | <jabatan di peran_khusus> | berlaku_sampai
--    lalu disinkronkan GAS MyDTGD Auth (sinkronEksekutif) ke core.eksekutif lewat webhook
--    bertoken gerbang.eks_sinkron. Superadmin otomatis eksekutif.
-- 2) Tugas akhir: status 'bimbingan' (sebelum seminar proposal / komprehensif), kolom
--    tanggal_mulai (mulai bimbingan) & tanggal_selesai (lulus/batal) untuk menghitung beban
--    bimbingan per semester; impor bimbingan massal (CSV) oleh admin per jenis.
-- 3) RPC sipintas.eks_data(): satu paket data agregat untuk dashboard (tanpa nilai), hanya
--    untuk eksekutif.
-- Jalankan SETELAH 20261122000300_prgg_mk_kinerja.sql. Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------- 1. akses eksekutif
create table if not exists core.eksekutif (
  email           text primary key check (email = lower(btrim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  jabatan         text check (length(jabatan) <= 200),
  berlaku_sampai  date,
  sumber          text not null default 'sheet' check (sumber in ('sheet','manual')),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
comment on table core.eksekutif is 'Pejabat yang boleh membuka Dashboard Eksekutif SIPINTAS. Sumber: tab Akses spreadsheet Autentifikasi (aplikasi = eksekutif), disinkronkan GAS.';

drop trigger if exists trg_upd on core.eksekutif;
create trigger trg_upd before update on core.eksekutif for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on core.eksekutif;
create trigger trg_audit after insert or update or delete on core.eksekutif for each row execute function private.catat_audit('email');

-- status sinkron + token webhook (satu baris)
create table if not exists private.eks_sinkron (
  id                 smallint primary key default 1 check (id = 1),
  token_hash         text,
  token_dibuat_at    timestamptz,
  token_dibuat_oleh  text,
  terakhir_at        timestamptz,
  jumlah             integer,
  tidak_terdaftar    text[],
  peringatan         text[]
);
insert into private.eks_sinkron (id) values (1) on conflict (id) do nothing;

create or replace function private.is_eksekutif()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.orang_saya() is not null and (
    private.is_superadmin()
    or exists (select 1 from core.eksekutif e
               where e.email = private.email_saya()
                 and (e.berlaku_sampai is null or e.berlaku_sampai >= current_date)))
$$;

create or replace function private.jabatan_eksekutif()
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select e.jabatan from core.eksekutif e
      where e.email = private.email_saya() and (e.berlaku_sampai is null or e.berlaku_sampai >= current_date)),
    case when private.is_superadmin() then 'Superadmin' end)
$$;

-- Token webhook (superadmin). Token polos hanya ditampilkan sekali; DB menyimpan hash SHA-256.
create or replace function sipintas.eks_buat_token()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare v_token text;
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin.' using errcode = '42501'; end if;
  v_token := 'eks_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  update private.eks_sinkron set token_hash = encode(sha256(convert_to(v_token, 'UTF8')), 'hex'),
         token_dibuat_at = now(), token_dibuat_oleh = private.email_saya() where id = 1;
  return v_token;
end $$;

-- Status sinkron + daftar pejabat (superadmin)
create or replace function sipintas.eks_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s record;
begin
  if not private.is_superadmin() then raise exception 'Hanya superadmin.' using errcode = '42501'; end if;
  select * into s from private.eks_sinkron where id = 1;
  return jsonb_build_object(
    'token_ada', s.token_hash is not null, 'token_dibuat_at', s.token_dibuat_at, 'token_dibuat_oleh', s.token_dibuat_oleh,
    'terakhir_at', s.terakhir_at, 'jumlah', s.jumlah, 'tidak_terdaftar', coalesce(to_jsonb(s.tidak_terdaftar), '[]'),
    'peringatan', coalesce(to_jsonb(s.peringatan), '[]'),
    'daftar', coalesce((select jsonb_agg(jsonb_build_object(
        'email', e.email, 'jabatan', e.jabatan, 'berlaku_sampai', e.berlaku_sampai, 'sumber', e.sumber,
        'nama', coalesce(d.nama_gelar, o.nama), 'terdaftar', o.id is not null and o.aktif,
        'aktif', (e.berlaku_sampai is null or e.berlaku_sampai >= current_date) and o.id is not null and o.aktif)
        order by e.jabatan nulls last, e.email)
      from core.eksekutif e left join core.orang o on o.email = e.email left join core.dosen d on d.orang_id = o.id), '[]'));
end $$;

-- Webhook GAS (anon, bertoken): ganti seluruh daftar eksekutif bersumber sheet.
-- p_daftar = [{ "email": "...", "jabatan": "Ketua Departemen", "berlaku_sampai": "2031-12-31" | null }, …]
create schema if not exists gerbang;
grant usage on schema gerbang to anon, authenticated, service_role;

create or replace function gerbang.eks_sinkron(p_token text, p_daftar jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_hash text; v_peringatan text[] := '{}'; v_tidak text[]; v_jumlah int;
  v_tambah int; v_ubah int; v_hapus int;
  x jsonb; v_email text; v_tgl date; v_tgl_teks text;
begin
  select token_hash into v_hash from private.eks_sinkron where id = 1;
  if v_hash is null or p_token is null or length(p_token) > 200
     or encode(sha256(convert_to(p_token, 'UTF8')), 'hex') <> v_hash then
    raise exception 'Token tidak valid.' using errcode = '42501';
  end if;
  if p_daftar is null or jsonb_typeof(p_daftar) <> 'array' or jsonb_array_length(p_daftar) > 300 or length(p_daftar::text) > 100000 then
    raise exception 'Daftar tidak valid (harus array, maks. 300 baris).' using errcode = '22023';
  end if;

  create temp table _eks (email text primary key, jabatan text, berlaku_sampai date) on commit drop;
  for x in select * from jsonb_array_elements(p_daftar) loop
    v_email := lower(btrim(coalesce(x ->> 'email', '')));
    if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      v_peringatan := v_peringatan || format('Email tidak valid dilewati: "%s"', left(coalesce(x ->> 'email', ''), 80));
      continue;
    end if;
    v_tgl := null; v_tgl_teks := nullif(btrim(coalesce(x ->> 'berlaku_sampai', '')), '');
    if v_tgl_teks is not null then
      if v_tgl_teks ~ '^\d{4}-\d{2}-\d{2}$' then
        begin v_tgl := v_tgl_teks::date; exception when others then v_tgl := null; end;
      end if;
      if v_tgl is null then
        v_peringatan := v_peringatan || format('%s: berlaku_sampai "%s" tidak terbaca, dianggap tanpa batas', v_email, left(v_tgl_teks, 30));
      end if;
    end if;
    insert into _eks values (v_email, nullif(left(btrim(coalesce(x ->> 'jabatan', '')), 200), ''), v_tgl)
    on conflict (email) do update set jabatan = coalesce(excluded.jabatan, _eks.jabatan),
      berlaku_sampai = case when _eks.berlaku_sampai is null or excluded.berlaku_sampai is null then null
                            else greatest(_eks.berlaku_sampai, excluded.berlaku_sampai) end;
  end loop;

  delete from core.eksekutif e where e.sumber = 'sheet' and not exists (select 1 from _eks k where k.email = e.email);
  get diagnostics v_hapus = row_count;
  with u as (
    update core.eksekutif e set jabatan = k.jabatan, berlaku_sampai = k.berlaku_sampai, sumber = 'sheet'
    from _eks k where k.email = e.email
      and (e.jabatan, e.berlaku_sampai, e.sumber) is distinct from (k.jabatan, k.berlaku_sampai, 'sheet')
    returning 1)
  select count(*) into v_ubah from u;
  with i as (
    insert into core.eksekutif (email, jabatan, berlaku_sampai, sumber)
    select k.email, k.jabatan, k.berlaku_sampai, 'sheet' from _eks k
    where not exists (select 1 from core.eksekutif e where e.email = k.email)
    returning 1)
  select count(*) into v_tambah from i;

  select count(*) into v_jumlah from _eks;
  select coalesce(array_agg(k.email order by k.email), '{}') into v_tidak
  from _eks k where not exists (select 1 from core.orang o where o.email = k.email and o.aktif);

  update private.eks_sinkron set terakhir_at = now(), jumlah = v_jumlah, tidak_terdaftar = v_tidak, peringatan = v_peringatan where id = 1;
  return jsonb_build_object('status', 'ok', 'jumlah', v_jumlah, 'ditambah', v_tambah, 'diubah', v_ubah, 'dihapus', v_hapus,
                            'tidak_terdaftar', to_jsonb(v_tidak), 'peringatan', to_jsonb(v_peringatan));
end $$;

-- ---------------------------------------------------------------- 2. tugas akhir: bimbingan & tanggal
alter table sipintas.tugas_akhir add column if not exists tanggal_mulai date;
alter table sipintas.tugas_akhir add column if not exists tanggal_selesai date;
comment on column sipintas.tugas_akhir.tanggal_mulai is 'Mulai bimbingan (SK/penetapan pembimbing). Default: tanggal ujian pertama / tanggal data dibuat.';
comment on column sipintas.tugas_akhir.tanggal_selesai is 'Akhir bimbingan: tanggal lulus (status selesai) atau berhenti (batal).';

alter table sipintas.tugas_akhir drop constraint if exists tugas_akhir_status_check;
alter table sipintas.tugas_akhir add constraint tugas_akhir_status_check check (status in
  ('bimbingan','seminar_proposal','revisi_proposal','seminar_akhir','revisi_akhir','selesai','batal',
   'komprehensif','seminar1','seminar2','kelayakan','tertutup','naskah_akhir','kinerja'));
alter table sipintas.tugas_akhir drop constraint if exists tugas_akhir_status_jenis_check;
alter table sipintas.tugas_akhir add constraint tugas_akhir_status_jenis_check check (
  status in ('bimbingan','selesai','batal')
  or (jenis = 'disertasi') = (status in ('komprehensif','seminar1','seminar2','kelayakan','tertutup','naskah_akhir','kinerja')));

-- isi data lama (sekali; hanya baris yang masih kosong)
update sipintas.tugas_akhir t set tanggal_mulai = coalesce(
    (select min(u.tanggal) from sipintas.ujian u where u.tugas_akhir_id = t.id and u.status <> 'dibatalkan'),
    t.created_at::date)
where t.tanggal_mulai is null;
update sipintas.tugas_akhir t set tanggal_selesai = greatest(t.tanggal_mulai, coalesce(
    (select max(u.tanggal) from sipintas.ujian u where u.tugas_akhir_id = t.id and u.status <> 'dibatalkan' and u.tanggal <= current_date),
    t.updated_at::date))
where t.tanggal_selesai is null and t.status in ('selesai','batal');

alter table sipintas.tugas_akhir drop constraint if exists tugas_akhir_tanggal_check;
alter table sipintas.tugas_akhir add constraint tugas_akhir_tanggal_check
  check (tanggal_selesai is null or tanggal_mulai is null or tanggal_selesai >= tanggal_mulai);

-- tanggal otomatis: mulai bila kosong; selesai saat status → selesai/batal; dikosongkan bila kembali berjalan
create or replace function private.ta_tanggal_otomatis()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.tanggal_mulai is null then
    new.tanggal_mulai := coalesce(
      case when tg_op = 'UPDATE' then (select min(u.tanggal) from sipintas.ujian u
                                        where u.tugas_akhir_id = new.id and u.status <> 'dibatalkan') end,
      current_date);
  end if;
  if new.status in ('selesai','batal') then
    if new.tanggal_selesai is null then
      new.tanggal_selesai := greatest(new.tanggal_mulai, coalesce(
        case when tg_op = 'UPDATE' then (select max(u.tanggal) from sipintas.ujian u
              where u.tugas_akhir_id = new.id and u.status <> 'dibatalkan' and u.tanggal <= current_date) end,
        current_date));
    end if;
  elsif tg_op = 'UPDATE' and old.status in ('selesai','batal') and new.tanggal_selesai is not distinct from old.tanggal_selesai then
    new.tanggal_selesai := null;
  end if;
  return new;
end $$;
drop trigger if exists trg_tanggal_otomatis on sipintas.tugas_akhir;
create trigger trg_tanggal_otomatis before insert or update on sipintas.tugas_akhir
  for each row execute function private.ta_tanggal_otomatis();

-- Ujian baru: status 'bimbingan' maju ke tahap pertama; tanggal_mulai tidak boleh setelah ujian pertama
create or replace function private.ta_dari_ujian_baru()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  update sipintas.tugas_akhir t
     set status = case when t.status = 'bimbingan' and new.status <> 'dibatalkan'
                       then case t.jenis when 'disertasi' then 'komprehensif' else 'seminar_proposal' end
                       else t.status end,
         tanggal_mulai = case when new.tanggal is not null and new.status <> 'dibatalkan' and new.tanggal < t.tanggal_mulai
                              then new.tanggal else t.tanggal_mulai end
   where t.id = new.tugas_akhir_id
     and ((t.status = 'bimbingan' and new.status <> 'dibatalkan')
          or (new.tanggal is not null and new.status <> 'dibatalkan' and new.tanggal < t.tanggal_mulai));
  return null;
end $$;
drop trigger if exists trg_ta_dari_ujian on sipintas.ujian;
create trigger trg_ta_dari_ujian after insert or update of tanggal, status on sipintas.ujian
  for each row execute function private.ta_dari_ujian_baru();

create index if not exists pembimbing_ta on sipintas.pembimbing (tugas_akhir_id);

-- v_ta: + tanggal_mulai, tanggal_selesai (kolom baru di akhir)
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
       m.jenjang,
       t.tanggal_mulai, t.tanggal_selesai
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
grant select on sipintas.v_ta to authenticated;

-- ---------------------------------------------------------------- 3. impor bimbingan (CSV) oleh admin jenis
-- p_baris = [{ nim, nama, email, pembimbing1, pembimbing2, pembimbing3, judul, tanggal_mulai }]
-- pembimbing = kode dosen 3 huruf atau email (dosen; untuk disertasi boleh penguji/promotor eksternal terdaftar).
-- p_simpan = false → hanya pratinjau. Ada galat → tidak ada yang disimpan.
create or replace function sipintas.impor_bimbingan(p_jenis text, p_baris jsonb, p_simpan boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  x jsonb; i int := 0;
  v_galat jsonb := '[]'; v_warn jsonb := '[]'; v_rencana jsonb := '[]';
  v_nim text; v_nama text; v_email text; v_judul text; v_tgl date; v_tgl_teks text;
  v_mhs uuid; v_mhs_email uuid; v_ta record; v_pb uuid[]; v_kode text; v_id uuid; v_aksi text;
  v_jenjang text := case p_jenis when 'skripsi' then 'S1' when 'tesis' then 'S2' when 'disertasi' then 'S3' end;
  v_nims text[] := '{}';
  n_baru int := 0; n_ubah int := 0; n_lewat int := 0; n_mhs int := 0;
  r jsonb; k int;
begin
  if v_jenjang is null then raise exception 'Jenis tidak dikenal.' using errcode = '22023'; end if;
  if not private.admin_sipintas(p_jenis) then raise exception 'Hanya admin SIPINTAS %.', p_jenis using errcode = '42501'; end if;
  if p_baris is null or jsonb_typeof(p_baris) <> 'array' or jsonb_array_length(p_baris) = 0 then
    raise exception 'Tidak ada baris data.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_baris) > 1000 then raise exception 'Maksimal 1000 baris per unggahan.' using errcode = '22023'; end if;

  for x in select * from jsonb_array_elements(p_baris) loop
    i := i + 1;
    v_nim := upper(regexp_replace(coalesce(x ->> 'nim', ''), '\s', '', 'g'));
    if v_nim ~ '^\d{2}/?\d{6}/?[A-Z]{2,4}/?\d{5}$' then
      v_nim := regexp_replace(v_nim, '^(\d{2})/?(\d{6})/?([A-Z]{2,4})/?(\d{5})$', '\1/\2/\3/\4');
    else
      v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('NIM "%s" tidak valid (contoh 22/493187/TK/54013).', left(coalesce(x ->> 'nim', ''), 40)));
      continue;
    end if;
    if v_nim = any (v_nims) then
      v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('NIM %s muncul lebih dari sekali.', v_nim)); continue;
    end if;
    v_nims := v_nims || v_nim;
    v_nama := nullif(btrim(coalesce(x ->> 'nama', '')), '');
    v_email := nullif(lower(btrim(coalesce(x ->> 'email', ''))), '');
    v_judul := nullif(btrim(coalesce(x ->> 'judul', '')), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('Email "%s" tidak valid.', left(v_email, 80))); continue;
    end if;
    if length(coalesce(v_judul, '')) > 1000 then
      v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', 'Judul lebih dari 1000 karakter.'); continue;
    end if;
    v_tgl := null; v_tgl_teks := nullif(btrim(coalesce(x ->> 'tanggal_mulai', '')), '');
    if v_tgl_teks is not null then
      if v_tgl_teks ~ '^\d{4}-\d{2}-\d{2}$' then begin v_tgl := v_tgl_teks::date; exception when others then v_tgl := null; end; end if;
      if v_tgl is null or v_tgl > current_date + 366 or v_tgl < date '2000-01-01' then
        v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('Tanggal mulai "%s" tidak valid (pakai YYYY-MM-DD atau DD/MM/YYYY).', left(v_tgl_teks, 30)));
        continue;
      end if;
    end if;

    -- mahasiswa
    select m.orang_id into v_mhs from core.mahasiswa m where m.nim = v_nim;
    if v_mhs is null then
      if v_nama is null then
        v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('NIM %s belum terdaftar; kolom nama wajib diisi.', v_nim)); continue;
      end if;
      if exists (select 1 from core.mahasiswa m where m.niu = split_part(v_nim, '/', 2)) then
        v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('NIM %s mirip NIM terdaftar (NIU sama) — periksa salah ketik.', v_nim)); continue;
      end if;
      if v_email is not null then
        select o.id into v_mhs_email from core.orang o where o.email = v_email;
        if v_mhs_email is not null then
          v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('Email %s sudah dipakai orang lain di MyDTGD.', v_email)); continue;
        end if;
      end if;
    end if;

    -- pembimbing
    v_pb := '{}';
    for k in 1..3 loop
      v_kode := nullif(btrim(coalesce(x ->> ('pembimbing' || k), '')), '');
      if v_kode is null then v_pb := v_pb || null::uuid; continue; end if;
      v_id := null;
      if v_kode ~ '^[A-Za-z]{3}$' then
        select d.orang_id into v_id from core.dosen d where d.kode_dosen = upper(v_kode);
      else
        select o.id into v_id from core.orang o
        where o.email = lower(v_kode) and o.aktif
          and (exists (select 1 from core.dosen d where d.orang_id = o.id)
               or (p_jenis = 'disertasi' and exists (select 1 from core.tamu g where g.orang_id = o.id)));
      end if;
      if v_id is null then
        v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', format('Pembimbing %s "%s" tidak dikenal (pakai kode dosen 3 huruf atau email dosen).', k, left(v_kode, 80)));
        v_pb := null; exit;
      end if;
      if v_id = any (v_pb) then
        v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', 'Pembimbing yang sama tercantum dua kali.'); v_pb := null; exit;
      end if;
      if k = 3 and p_jenis <> 'disertasi' then
        v_warn := v_warn || jsonb_build_object('baris', i, 'pesan', 'Pembimbing 3 hanya untuk disertasi — diabaikan.');
        v_pb := v_pb || null::uuid; continue;
      end if;
      v_pb := v_pb || v_id;
    end loop;
    if v_pb is null then continue; end if;
    if v_pb[1] is null then
      v_galat := v_galat || jsonb_build_object('baris', i, 'pesan', 'Pembimbing 1 (utama/promotor) wajib diisi.'); continue;
    end if;

    -- tugas akhir yang sudah ada
    v_aksi := 'baru';
    select t.id, t.status, (select count(*) from sipintas.ujian u where u.tugas_akhir_id = t.id) as n_ujian into v_ta
    from sipintas.tugas_akhir t where t.mahasiswa_id = v_mhs and t.jenis = p_jenis;
    if v_ta.id is not null then
      if v_ta.status = 'bimbingan' and v_ta.n_ujian = 0 then
        v_aksi := 'ubah';
        v_warn := v_warn || jsonb_build_object('baris', i, 'pesan', format('%s sudah tercatat (bimbingan) — pembimbing/judul/tanggal diperbarui.', v_nim));
      else
        v_aksi := 'lewat';
        v_warn := v_warn || jsonb_build_object('baris', i, 'pesan', format('%s sudah berjalan (status %s) — tidak diubah; perbarui lewat Admin.', v_nim, v_ta.status));
      end if;
    end if;
    if v_mhs is null then
      v_warn := v_warn || jsonb_build_object('baris', i, 'pesan', format('Mahasiswa baru: %s (%s) akan ditambahkan ke MyDTGD.', v_nama, v_nim));
    end if;
    v_rencana := v_rencana || jsonb_build_object('baris', i, 'aksi', v_aksi, 'nim', v_nim, 'nama', v_nama, 'email', v_email,
      'mhs', v_mhs, 'ta', v_ta.id, 'pb', to_jsonb(v_pb), 'judul', v_judul, 'tanggal_mulai', v_tgl);
  end loop;

  select count(*) filter (where e ->> 'aksi' = 'baru'), count(*) filter (where e ->> 'aksi' = 'ubah'),
         count(*) filter (where e ->> 'aksi' = 'lewat'), count(*) filter (where e ->> 'mhs' is null)
    into n_baru, n_ubah, n_lewat, n_mhs from jsonb_array_elements(v_rencana) e;

  if p_simpan and jsonb_array_length(v_galat) = 0 then
    for r in select * from jsonb_array_elements(v_rencana) loop
      continue when r ->> 'aksi' = 'lewat';
      v_mhs := (r ->> 'mhs')::uuid;
      if v_mhs is null then
        insert into core.orang (email, nama) values (r ->> 'email', r ->> 'nama') returning id into v_mhs;
        insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
        values (v_mhs, r ->> 'nim', (2000 + left(r ->> 'nim', 2)::int)::smallint, v_jenjang);
      end if;
      if r ->> 'aksi' = 'baru' then
        insert into sipintas.tugas_akhir (jenis, mahasiswa_id, status, judul_proposal, tanggal_mulai)
        values (p_jenis, v_mhs, 'bimbingan', r ->> 'judul', coalesce((r ->> 'tanggal_mulai')::date, current_date))
        returning id into v_id;
      else
        v_id := (r ->> 'ta')::uuid;
        update sipintas.tugas_akhir set judul_proposal = coalesce(r ->> 'judul', judul_proposal),
               tanggal_mulai = coalesce((r ->> 'tanggal_mulai')::date, tanggal_mulai)
         where id = v_id;
        delete from sipintas.pembimbing where tugas_akhir_id = v_id;
      end if;
      for k in 1..3 loop
        if (r -> 'pb' ->> (k - 1)) is not null then
          insert into sipintas.pembimbing (tugas_akhir_id, urutan, orang_id) values (v_id, k, (r -> 'pb' ->> (k - 1))::uuid);
        end if;
      end loop;
    end loop;
  end if;

  return jsonb_build_object('galat', v_galat, 'peringatan', v_warn,
    'disimpan', p_simpan and jsonb_array_length(v_galat) = 0,
    'ringkasan', jsonb_build_object('baris', i, 'baru', n_baru, 'diperbarui', n_ubah, 'dilewati', n_lewat, 'mahasiswa_baru', n_mhs));
end $$;

-- ---------------------------------------------------------------- 4. data dashboard
-- Rentang semester akademik UGM: gasal 1 Agu – 31 Jan, genap 1 Feb – 31 Jul (antara → genap).
create or replace function private.rentang_semester(p_tahun int, p_sem text)
returns daterange language sql immutable set search_path = '' as $$
  select case
    when p_sem = 'gasal' then daterange(make_date(p_tahun, 8, 1), make_date(p_tahun + 1, 2, 1))
    when p_sem in ('genap','antara') then daterange(make_date(p_tahun + 1, 2, 1), make_date(p_tahun + 1, 8, 1))
    else daterange(make_date(p_tahun, 8, 1), make_date(p_tahun + 1, 8, 1)) end
$$;
create or replace function private.semester_dari(p_tgl date)
returns daterange language sql immutable set search_path = '' as $$
  select case when extract(month from p_tgl) >= 8
    then private.rentang_semester(extract(year from p_tgl)::int, 'gasal')
    when extract(month from p_tgl) = 1 then private.rentang_semester(extract(year from p_tgl)::int - 1, 'gasal')
    else private.rentang_semester(extract(year from p_tgl)::int - 1, 'genap') end
$$;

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
    -- KK: per kelompok × penilai (hanya semester pelaksanaan KK)
    'kk', coalesce((
      select jsonb_agg(jsonb_build_object('pid', x.kode, 'k', x.no, 'g', x.penilai_id, 'komp', x.komp, 'n', x.n,
                                          'm', lower(x.rg), 's', upper(x.rg) - 1))
      from (select p.kode, kl.no, n.penilai_id, jsonb_agg(km.nama order by km.urutan) as komp,
                   (select count(*) from sipintas.kk_anggota a where a.kelompok_id = kl.id and a.status = 'aktif') as n,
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

-- ---------------------------------------------------------------- 5. saya(): + eksekutif, jabatan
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
    'eksekutif',  private.is_eksekutif(),
    'jabatan',    private.jabatan_eksekutif(),
    'akses', jsonb_build_object(
       'skripsi',   private.level_sipintas('skripsi'),
       'tesis',     private.level_sipintas('tesis'),
       'disertasi', private.level_sipintas('disertasi'),
       'kk',        private.level_sipintas('kk'),
       'kp',        private.level_sipintas('kp'),
       'prgg',      private.level_sipintas('prgg'))
  ) end
  from core.orang o
  left join core.dosen d on d.orang_id = o.id
  left join core.tamu g  on g.orang_id = o.id
  where o.id = private.orang_saya()
$$;

-- ---------------------------------------------------------------- 6. RLS & grant
alter table core.eksekutif enable row level security;
alter table private.eks_sinkron enable row level security;   -- tanpa policy: hanya fungsi definer
drop policy if exists eks_baca on core.eksekutif;
create policy eks_baca on core.eksekutif for select to authenticated using ((select private.is_superadmin()));
revoke all on core.eksekutif from public, anon, authenticated;
grant select on core.eksekutif to authenticated;
grant all on core.eksekutif to service_role;
revoke all on private.eks_sinkron from public, anon, authenticated;

revoke execute on function sipintas.eks_buat_token(), sipintas.eks_status(), sipintas.eks_data(),
  sipintas.impor_bimbingan(text, jsonb, boolean), sipintas.saya() from public, anon;
grant execute on function sipintas.eks_buat_token(), sipintas.eks_status(), sipintas.eks_data(),
  sipintas.impor_bimbingan(text, jsonb, boolean), sipintas.saya() to authenticated;
revoke execute on function gerbang.eks_sinkron(text, jsonb) from public;
grant execute on function gerbang.eks_sinkron(text, jsonb) to anon, authenticated, service_role;
revoke execute on function private.is_eksekutif(), private.jabatan_eksekutif(), private.ta_tanggal_otomatis(),
  private.ta_dari_ujian_baru(), private.rentang_semester(int, text), private.semester_dari(date) from public, anon;
grant execute on function private.is_eksekutif(), private.jabatan_eksekutif() to authenticated;
grant execute on all functions in schema sipintas, private, gerbang to service_role;
