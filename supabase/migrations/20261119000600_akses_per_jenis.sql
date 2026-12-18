-- =====================================================================
-- MyDTGD v2.0 — 06 · Akses SIPINTAS per jenis tugas akhir + view untuk UI
--   * core.akses.cakupan: daftar jenis yang dicakup (null = semua jenis)
--     helmy@  = admin skripsi        · afiat@    = admin tesis & disertasi
--     cecep@, herisutanta@ = pemantau skripsi · madeandi@ = pemantau tesis
--   * Semua pemeriksaan SIPINTAS kini memakai jenis tugas akhir.
--   * Data referensi (rubrik, bobot, skala) hanya bisa diubah superadmin.
--   * RPC sipintas.saya() + view v_dosen, v_ta, v_penguji untuk frontend.
-- Aman dijalankan ulang.
-- =====================================================================

alter table core.akses add column if not exists cakupan text[]
  check (cakupan is null or cakupan <@ array['skripsi','tesis','disertasi']);
comment on column core.akses.cakupan is 'Jenis tugas akhir yang dicakup (khusus SIPINTAS). NULL = semua jenis.';

-- Level SIPINTAS untuk satu jenis: superadmin | admin | pemantau | pengguna | null
create or replace function private.level_sipintas(p_jenis text)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_id    uuid := private.orang_saya();
  r       record;
  v_dasar text[];
begin
  if v_id is null then return null; end if;
  if private.level_akses('*') = 'superadmin' then return 'superadmin'; end if;

  select a.level, a.cakupan into r from core.akses a
  where a.orang_id = v_id and a.aplikasi_id = 'sipintas'
    and (a.berlaku_sampai is null or a.berlaku_sampai >= current_date);

  if r.level = 'cabut' then return null; end if;
  if r.level in ('admin','pemantau') and (r.cakupan is null or p_jenis = any (r.cakupan)) then
    return r.level;
  end if;
  if r.level is not null then return 'pengguna'; end if;   -- tercatat di Akses tapi di luar cakupan

  select ap.akses_dasar into v_dasar from core.aplikasi ap where ap.id = 'sipintas' and ap.aktif;
  if v_dasar && private.jenis_saya() then return 'pengguna'; end if;
  return null;
end $$;

create or replace function private.admin_sipintas(p_jenis text)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(private.level_sipintas(p_jenis) in ('admin','superadmin'), false)
$$;

create or replace function private.pantau_sipintas(p_jenis text)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(private.level_sipintas(p_jenis) in ('admin','superadmin','pemantau'), false)
$$;

create or replace function private.jenis_ta(p_ta uuid)
returns text language sql stable security definer set search_path = '' as $$
  select t.jenis from sipintas.tugas_akhir t where t.id = p_ta
$$;

create or replace function private.jenis_ujian(p_ujian uuid)
returns text language sql stable security definer set search_path = '' as $$
  select t.jenis from sipintas.ujian u join sipintas.tugas_akhir t on t.id = u.tugas_akhir_id where u.id = p_ujian
$$;

-- Fungsi lama diarahkan ke versi per jenis
create or replace function private.boleh_lihat_ta(p_ta uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.pantau_sipintas(private.jenis_ta(p_ta)) or private.terlibat_ta(p_ta)
$$;

create or replace function private.boleh_lihat_penilaian(p_ujian uuid, p_penilai uuid)
returns boolean language sql stable set search_path = '' as $$
  select private.pantau_sipintas(private.jenis_ujian(p_ujian))
      or p_penilai = private.orang_saya()
      or private.peran_saya_di_ujian(p_ujian) = 'ketua'
$$;

grant execute on function private.level_sipintas(text), private.admin_sipintas(text), private.pantau_sipintas(text),
  private.jenis_ta(uuid), private.jenis_ujian(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Policy SIPINTAS per jenis
-- ---------------------------------------------------------------------
drop policy if exists ta_baca  on sipintas.tugas_akhir;
drop policy if exists ta_tulis on sipintas.tugas_akhir;
create policy ta_baca on sipintas.tugas_akhir for select to authenticated
  using (private.pantau_sipintas(jenis) or private.terlibat_ta(id));
create policy ta_tulis on sipintas.tugas_akhir for all to authenticated
  using (private.admin_sipintas(jenis)) with check (private.admin_sipintas(jenis));

drop policy if exists pb_tulis on sipintas.pembimbing;
create policy pb_tulis on sipintas.pembimbing for all to authenticated
  using (private.admin_sipintas(private.jenis_ta(tugas_akhir_id)))
  with check (private.admin_sipintas(private.jenis_ta(tugas_akhir_id)));

drop policy if exists ujian_tulis on sipintas.ujian;
create policy ujian_tulis on sipintas.ujian for all to authenticated
  using (private.admin_sipintas(private.jenis_ta(tugas_akhir_id)))
  with check (private.admin_sipintas(private.jenis_ta(tugas_akhir_id)));

drop policy if exists penguji_tulis on sipintas.penguji;
create policy penguji_tulis on sipintas.penguji for all to authenticated
  using (private.admin_sipintas(private.jenis_ujian(ujian_id)))
  with check (private.admin_sipintas(private.jenis_ujian(ujian_id)));

-- Referensi penilaian: hanya superadmin yang mengubah
do $$
declare t text;
begin
  foreach t in array array['rubrik','bobot_kelompok','bobot_peran','bobot_tahap','skala_huruf'] loop
    execute format('drop policy if exists %I on sipintas.%I', case t when 'rubrik' then 'rubrik_tulis' when 'bobot_kelompok' then 'bk_tulis'
                     when 'bobot_peran' then 'bpr_tulis' when 'bobot_tahap' then 'bt_tulis' else 'skala_tulis' end, t);
    execute format('drop policy if exists ref_tulis on sipintas.%I', t);
    execute format('create policy ref_tulis on sipintas.%I for all to authenticated using ((select private.is_superadmin())) '
                   'with check ((select private.is_superadmin()))', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- RPC diperbarui: pemeriksaan admin per jenis
-- ---------------------------------------------------------------------
create or replace function sipintas.kirim_nilai(
  p_ujian_id uuid, p_skor jsonb, p_final boolean default true, p_peran text default null)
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
         dikirim_at = case when p_final then now() else dikirim_at end
   where id = v_id;

  return jsonb_build_object('penilaian_id', v_id, 'peran', v_peran, 'nilai', v_nilai, 'final', p_final);
end $$;

create or replace function sipintas.buka_kunci_penilaian(p_penilaian_id uuid, p_alasan text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_ujian uuid;
begin
  select ujian_id into v_ujian from sipintas.penilaian where id = p_penilaian_id;
  if v_ujian is null then raise exception 'Penilaian tidak ditemukan.' using errcode = 'P0002'; end if;
  if not private.admin_sipintas(private.jenis_ujian(v_ujian)) then
    raise exception 'Hanya admin SIPINTAS.' using errcode = '42501';
  end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan wajib diisi.' using errcode = '22023'; end if;
  update sipintas.penilaian set dikunci = false,
         catatan = concat_ws(E'\n', catatan, to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI') || ' dibuka: ' || p_alasan)
   where id = p_penilaian_id;
end $$;

create or replace function sipintas.simpan_catatan_revisi(
  p_ujian_id uuid, p_judul text, p_metode text, p_penulisan text, p_saran text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (private.admin_sipintas(private.jenis_ujian(p_ujian_id)) or private.peran_saya_di_ujian(p_ujian_id) = 'ketua') then
    raise exception 'Hanya ketua sidang atau admin yang dapat menyimpan catatan revisi.' using errcode = '42501';
  end if;
  insert into sipintas.catatan_revisi (ujian_id, judul, metode, penulisan, saran, diubah_oleh)
  values (p_ujian_id, p_judul, p_metode, p_penulisan, p_saran, private.orang_saya())
  on conflict (ujian_id) do update
    set judul = excluded.judul, metode = excluded.metode, penulisan = excluded.penulisan,
        saran = excluded.saran, diubah_oleh = excluded.diubah_oleh;
end $$;

create or replace function sipintas.simpan_berita_acara(
  p_ujian_id uuid, p_jam_mulai time, p_jam_selesai time, p_ruang text, p_hasil text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (private.admin_sipintas(private.jenis_ujian(p_ujian_id)) or private.peran_saya_di_ujian(p_ujian_id) = 'ketua') then
    raise exception 'Hanya ketua sidang atau admin.' using errcode = '42501';
  end if;
  update sipintas.ujian set jam_mulai = p_jam_mulai, jam_selesai = p_jam_selesai, ruang = p_ruang, hasil = nullif(p_hasil, '')
   where id = p_ujian_id and not dikunci;
  if not found then raise exception 'Ujian tidak ditemukan atau sudah dikunci.' using errcode = 'P0002'; end if;
end $$;

-- Profil & hak saya (untuk menyusun menu UI; keamanan tetap di RLS/RPC)
create or replace function sipintas.saya()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.orang_saya() is null then null else jsonb_build_object(
    'orang_id',   o.id,
    'email',      o.email,
    'nama',       o.nama,
    'nama_gelar', d.nama_gelar,
    'jenis',      to_jsonb(private.jenis_saya()),
    'superadmin', private.is_superadmin(),
    'akses', jsonb_build_object(
       'skripsi',   private.level_sipintas('skripsi'),
       'tesis',     private.level_sipintas('tesis'),
       'disertasi', private.level_sipintas('disertasi'))
  ) end
  from core.orang o left join core.dosen d on d.orang_id = o.id
  where o.id = private.orang_saya()
$$;
grant execute on function sipintas.saya() to authenticated;

-- ---------------------------------------------------------------------
-- View untuk UI (security_invoker: RLS tetap berlaku)
-- ---------------------------------------------------------------------
create or replace view sipintas.v_dosen with (security_invoker = true) as
select d.orang_id, d.kode_dosen, o.nama, coalesce(d.nama_gelar, o.nama) as nama_gelar, o.email, d.status
from core.dosen d join core.orang o on o.id = d.orang_id;

create or replace view sipintas.v_penguji with (security_invoker = true) as
select g.ujian_id, g.peran, g.orang_id, o.nama, coalesce(d.nama_gelar, o.nama) as nama_gelar, d.kode_dosen, o.email,
       p.id as penilaian_id, p.nilai, p.dikunci, p.dikirim_at, p.sumber, p.catatan
from sipintas.penguji g
join core.orang o on o.id = g.orang_id
left join core.dosen d on d.orang_id = g.orang_id
left join sipintas.penilaian p on p.ujian_id = g.ujian_id and p.peran = g.peran;

create or replace view sipintas.v_ta with (security_invoker = true) as
select t.id, t.jenis, t.status, t.judul_proposal, t.judul_akhir, t.link_proposal, t.link_naskah,
       t.catatan_admin, t.sumber, t.created_at, t.updated_at,
       t.mahasiswa_id, m.nim, o.nama, o.email, m.angkatan,
       pb.orang_id as pembimbing_id, coalesce(pd.nama_gelar, po.nama) as pembimbing, pd.kode_dosen as pembimbing_kode,
       pr.id as proposal_id, pr.tanggal as proposal_tanggal, pr.status as proposal_status, pr.dikunci as proposal_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = pr.id and x.dikunci) as proposal_final,
       ak.id as akhir_id, ak.tanggal as akhir_tanggal, ak.status as akhir_status, ak.dikunci as akhir_dikunci,
       (select count(*) from sipintas.penilaian x where x.ujian_id = ak.id and x.dikunci) as akhir_final
from sipintas.tugas_akhir t
join core.mahasiswa m on m.orang_id = t.mahasiswa_id
join core.orang o on o.id = t.mahasiswa_id
left join sipintas.pembimbing pb on pb.tugas_akhir_id = t.id and pb.urutan = 1
left join core.orang po on po.id = pb.orang_id
left join core.dosen pd on pd.orang_id = pb.orang_id
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'proposal'
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) pr on true
left join lateral (select u.* from sipintas.ujian u where u.tugas_akhir_id = t.id and u.tahap = 'akhir'
                   and u.status <> 'dibatalkan' order by u.percobaan desc limit 1) ak on true;

grant select on sipintas.v_dosen, sipintas.v_penguji, sipintas.v_ta to authenticated;

-- ---------------------------------------------------------------------
-- Akses awal sesuai keputusan Calvin (19 Nov 2026)
-- ---------------------------------------------------------------------
insert into core.akses (orang_id, aplikasi_id, level, peran_khusus, cakupan, catatan)
select o.id, 'sipintas', v.level, v.peran, v.cakupan::text[], v.catatan
from (values
  ('helmy@ugm.ac.id',         'admin',    'tendik entry data skripsi',           '{skripsi}',          'Keputusan Calvin 19 Nov 2026'),
  ('afiat@ugm.ac.id',         'admin',    'tendik entry data tesis & disertasi', '{tesis,disertasi}',  'Keputusan Calvin 19 Nov 2026'),
  ('cecep.pratama@ugm.ac.id', 'pemantau', 'pemantau skripsi',                    '{skripsi}',          'Keputusan Calvin 19 Nov 2026'),
  ('herisutanta@ugm.ac.id',   'pemantau', 'pemantau skripsi',                    '{skripsi}',          'Keputusan Calvin 19 Nov 2026'),
  ('madeandi@ugm.ac.id',      'pemantau', 'pemantau tesis',                      '{tesis}',            'Keputusan Calvin 19 Nov 2026')
) as v(email, level, peran, cakupan, catatan)
join core.orang o on o.email = v.email
on conflict (orang_id, aplikasi_id) do update
  set level = excluded.level, peran_khusus = excluded.peran_khusus, cakupan = excluded.cakupan, catatan = excluded.catatan;

select o.email, a.aplikasi_id, a.level, a.cakupan from core.akses a join core.orang o on o.id = a.orang_id order by 2, 3, 1;
