-- =====================================================================
-- MyDTGD v2.0 — SIRISMA · skor prodi ala SINTA + keputusan Calvin 22 Nov 2026 (malam)
--
-- 1. Skor SINTA PRODI = jumlah artikel × bobot indeksasi (seperti "Metrics Score" profil SINTA, mis. Scopus Q1 bobot 40 ×
--    23 artikel = 920). Satu artikel dihitung SEKALI per prodi bila memuat ≥1 dosen ber-homebase prodi itu (dua dosen S1 di
--    artikel yang sama tetap 1 artikel untuk S1). Kolom baru sirisma.indeksasi.bobot:
--      Q1 40 · Q2 24 · Q3 22 · Q4 20 · Internasional Non-Q 30 · Sinta 1–2 25 · Sinta 3–4 20 · Sinta 5–6 15 · Non-Sinta 10 ·
--      Prosiding internasional 30 · nasional 10 · Buku Ajar 20 · Buku Referensi 40 · Buku Monograf 20.
-- 2. Skor single/first/member + effort (Sinta Score Simulator) tetap dipakai untuk KONTRIBUSI PRIBADI dosen.
--    Peran "first" = penulis PERTAMA saja (corresponding author tidak lagi otomatis "first"). Contoh endorse: mahasiswa =
--    first author, pembimbing = second author + corresponding (peran member).
-- 3. Non-Q 30 dan Buku 20/40/20 dikonfirmasi → catatan "mohon konfirmasi" dihapus.
-- 4. Duplikat impor No 9 (JURNAL_Q1_0009, draf "Enabling Smart Campus Digital Twins…") dihapus; No 35 (Submitted) dipertahankan.
-- Jalankan SETELAH 20261122001300_impor_sirisma.sql. Aman dijalankan ulang.
-- =====================================================================

alter table sirisma.indeksasi add column if not exists bobot numeric not null default 0 check (bobot >= 0);
comment on column sirisma.indeksasi.bobot is 'Bobot SINTA per artikel untuk skor PRODI (Metrics Score SINTA: jumlah artikel × bobot).';
update sirisma.indeksasi i set bobot = v.b
from (values ('q1',40),('q2',24),('q3',22),('q4',20),('non_q',30),('sinta1',25),('sinta2',25),('sinta3',20),('sinta4',20),
             ('sinta5',15),('sinta6',15),('non_sinta',10),('pros_int',30),('pros_nas',10),('buku_ajar',20),('buku_referensi',40),
             ('buku_monograf',20)) v(k, b)
where i.kode = v.k and i.bobot = 0;
update sirisma.indeksasi set catatan = null where kode in ('non_q','buku_ajar','buku_referensi','buku_monograf') and catatan like '%konfirmasi%';

-- Prodi yang memperoleh skor dari tiap artikel: homebase berbeda dari dosen penulisnya × bobot indeksasi. Internal.
create or replace function private.sir_prodi()
returns table (artikel_id uuid, homebase text, bobot numeric)
language sql stable security definer set search_path = '' as $$
  select distinct p.artikel_id, btrim(d.prodi_homebase), i.bobot
  from sirisma.penulis p
  join core.dosen d on d.orang_id = p.orang_id
  join sirisma.artikel a on a.id = p.artikel_id
  join sirisma.indeksasi i on i.kode = a.indeksasi
  where p.jenis = 'dosen' and btrim(d.prodi_homebase) in ('S1','S2','S3')
$$;
revoke all on function private.sir_prodi() from public, anon, authenticated;

-- Kontribusi pribadi: peran first = penulis pertama saja.
create or replace function private.sir_kontribusi()
returns table (artikel_id uuid, orang_id uuid, kode_dosen text, nama text, nama_gelar text, homebase text, kbk text,
               peran text, skor numeric, effort numeric)
language sql stable security definer set search_path = '' as $$
  with n as (select p.artikel_id, count(*) as jml from sirisma.penulis p group by p.artikel_id)
  select p.artikel_id, p.orang_id, d.kode_dosen, o.nama, coalesce(d.nama_gelar, o.nama),
         nullif(btrim(d.prodi_homebase), ''), nullif(btrim(d.kbk), ''),
         x.peran,
         case x.peran when 'single' then i.skor_single when 'first' then i.skor_first else i.skor_member end,
         i.effort
  from sirisma.penulis p
  join n on n.artikel_id = p.artikel_id
  join sirisma.artikel a on a.id = p.artikel_id
  join sirisma.indeksasi i on i.kode = a.indeksasi
  join core.orang o on o.id = p.orang_id
  left join core.dosen d on d.orang_id = p.orang_id
  cross join lateral (select case when n.jml = 1 then 'single'
                                  when p.urutan = (select min(q.urutan) from sirisma.penulis q where q.artikel_id = p.artikel_id) then 'first'
                                  else 'member' end as peran) x
  where p.jenis = 'dosen'
$$;

-- data_artikel: + prodi [{homebase, bobot}] per artikel.
create or replace function sirisma.data_artikel()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sir_cek_boleh();
  v_adm boolean := private.sir_admin();
begin
  return coalesce((
    with lihat as (select x as id from private.sir_artikel_terlihat() x),
    ktb as (select * from private.sir_kontribusi() k where k.artikel_id in (select id from lihat))
    select jsonb_agg(jsonb_build_object(
      'id', a.id, 'kode_lama', a.kode_lama, 'judul', a.judul, 'tipe', a.tipe, 'indeksasi', a.indeksasi,
      'venue', a.venue, 'tahun_target', a.tahun_target, 'tahun', a.tahun, 'status', a.status, 'terbit', a.terbit,
      'url_publikasi', a.url_publikasi, 'tanggal_terbit', a.tanggal_terbit, 'catatan', a.catatan,
      'sumber', a.sumber, 'tugas_akhir_id', a.tugas_akhir_id, 'urutan_dicek', a.urutan_dicek,
      'created_at', a.created_at, 'updated_at', a.updated_at, 'dicatat_oleh', a.dicatat_oleh,
      'pemilik_id', a.pemilik_id, 'pemilik', po.nama,
      'milik', a.pemilik_id = v_me,
      'saya_penulis', exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.orang_id = v_me),
      'bisa_ubah', v_adm or a.pemilik_id = v_me
                   or exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.orang_id = v_me and p.jenis = 'dosen'),
      'bisa_hapus', v_adm or a.pemilik_id = v_me,
      'penulis', (select coalesce(jsonb_agg(jsonb_build_object(
                    'urutan', p.urutan, 'jenis', p.jenis, 'orang_id', p.orang_id, 'niu', p.niu, 'nama', coalesce(o.nama, p.nama),
                    'nama_gelar', d.nama_gelar, 'kode', d.kode_dosen, 'homebase', nullif(btrim(d.prodi_homebase), ''), 'kbk', d.kbk,
                    'nim', m.nim, 'afiliasi', p.afiliasi, 'korespondensi', p.korespondensi) order by p.urutan), '[]'::jsonb)
                  from sirisma.penulis p
                  left join core.orang o on o.id = p.orang_id
                  left join core.dosen d on d.orang_id = p.orang_id and p.jenis = 'dosen'
                  left join core.mahasiswa m on m.orang_id = p.orang_id and p.jenis = 'mahasiswa'
                  where p.artikel_id = a.id),
      'riwayat', (select coalesce(jsonb_agg(jsonb_build_object('status', r.status, 'tanggal', r.tanggal) order by r.tanggal, r.id), '[]'::jsonb)
                  from sirisma.riwayat r where r.artikel_id = a.id),
      'kontribusi', (select coalesce(jsonb_agg(jsonb_build_object('orang_id', k.orang_id, 'kode', k.kode_dosen, 'nama', k.nama,
                       'homebase', k.homebase, 'kbk', k.kbk, 'peran', k.peran, 'skor', k.skor, 'effort', k.effort)), '[]'::jsonb)
                     from ktb k where k.artikel_id = a.id),
      'prodi', (select coalesce(jsonb_agg(jsonb_build_object('homebase', x.homebase, 'bobot', x.bobot) order by x.homebase), '[]'::jsonb)
                from private.sir_prodi() x where x.artikel_id = a.id),
      'endorse', case when a.tugas_akhir_id is null then null else
                   (select jsonb_build_object('jenis', t.jenis, 'nama', mo.nama, 'nim', mm.nim)
                    from sipintas.tugas_akhir t join core.orang mo on mo.id = t.mahasiswa_id
                    join core.mahasiswa mm on mm.orang_id = t.mahasiswa_id where t.id = a.tugas_akhir_id) end
    ) order by a.created_at desc)
    from sirisma.artikel a
    left join core.orang po on po.id = a.pemilik_id
    where a.id in (select id from lihat)), '[]'::jsonb);
end $$;

-- Ringkasan Beranda: skor prodi = Σ bobot artikel per prodi (sekali per artikel) + rincian per indeksasi.
create or replace function sirisma.ringkasan(p_tahun smallint default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  uuid := private.sir_cek_boleh();
  v_eks boolean := private.is_eksekutif() or private.sir_admin();
  v_res jsonb;
begin
  with a as (select * from sirisma.artikel x where p_tahun is null or x.tahun = p_tahun),
  k as (select * from private.sir_kontribusi() k where k.artikel_id in (select id from a))
  select jsonb_build_object(
    'tahun', p_tahun,
    'dasar', (select coalesce(jsonb_object_agg(s.jenjang, jsonb_build_object('overall', s.skor_overall, 'tiga_tahun', s.skor_3yr,
                'prodi', s.prodi, 'url', s.url, 'per_tanggal', s.per_tanggal)), '{}'::jsonb)
              from sirisma.sinta_prodi s where s.ugm),
    'prodi', (select coalesce(jsonb_object_agg(h.homebase, jsonb_build_object('terbit', h.terbit, 'potensi', h.potensi,
                'artikel_terbit', h.n_terbit, 'artikel_proses', h.n_proses)), '{}'::jsonb)
              from (select x.homebase,
                           sum(x.bobot) filter (where a.terbit) as terbit, sum(x.bobot) filter (where not a.terbit) as potensi,
                           count(*) filter (where a.terbit) as n_terbit, count(*) filter (where not a.terbit) as n_proses
                    from private.sir_prodi() x join a on a.id = x.artikel_id group by x.homebase) h),
    -- rincian seperti "Metrics Score" SINTA: per prodi × indeksasi → jumlah artikel (value) × bobot (weight) = total
    'rincian', (select coalesce(jsonb_agg(jsonb_build_object('homebase', g.homebase, 'indeksasi', g.indeksasi, 'bobot', g.bobot,
                  'terbit', g.terbit, 'proses', g.proses)), '[]'::jsonb)
                from (select x.homebase, a.indeksasi, max(x.bobot) as bobot, count(*) filter (where a.terbit) as terbit,
                             count(*) filter (where not a.terbit) as proses
                      from private.sir_prodi() x join a on a.id = x.artikel_id group by x.homebase, a.indeksasi) g),
    'jumlah', jsonb_build_object('artikel', (select count(*) from a), 'terbit', (select count(*) from a where a.terbit)),
    'tahun_tersedia', (select coalesce(jsonb_agg(distinct x.tahun order by x.tahun desc), '[]'::jsonb) from sirisma.artikel x),
    'analitik', case when not v_eks then null else
      (select coalesce(jsonb_agg(jsonb_build_object(
          'id', a.id, 'tipe', a.tipe, 'indeksasi', a.indeksasi, 'status', a.status, 'terbit', a.terbit, 'sumber', a.sumber,
          'tahun', a.tahun, 'bulan', extract(month from coalesce(case when a.terbit then a.tanggal_terbit end, a.created_at at time zone 'Asia/Jakarta'))::int,
          'prodi', (select coalesce(jsonb_agg(x.homebase order by x.homebase), '[]'::jsonb) from private.sir_prodi() x where x.artikel_id = a.id),
          'bobot', (select i.bobot from sirisma.indeksasi i where i.kode = a.indeksasi),
          'mahasiswa', exists (select 1 from sirisma.penulis p where p.artikel_id = a.id and p.jenis = 'mahasiswa'),
          'kontribusi', (select coalesce(jsonb_agg(jsonb_build_object('kode', k.kode_dosen, 'nama', k.nama, 'homebase', k.homebase,
                           'kbk', k.kbk, 'peran', k.peran, 'skor', k.skor, 'effort', k.effort)), '[]'::jsonb)
                         from k where k.artikel_id = a.id))), '[]'::jsonb)
       from a) end)
  into v_res;
  return v_res;
end $$;

-- Simpan skor (superadmin): + bobot prodi. p = [{kode, skor_single, skor_first, skor_member, effort, bobot, aktif}, …]
create or replace function sirisma.simpan_skor(p jsonb)
returns int language plpgsql volatile security definer set search_path = '' as $$
declare
  v_el jsonb;
  v_n  int := 0;
  v_x  numeric[];
begin
  perform private.sir_cek_superadmin('mengubah skor SINTA');
  if jsonb_typeof(p) is distinct from 'array' then raise exception 'Data skor harus berupa daftar.'; end if;
  for v_el in select value from jsonb_array_elements(p) loop
    begin
      v_x := array[(v_el ->> 'skor_single')::numeric, (v_el ->> 'skor_first')::numeric, (v_el ->> 'skor_member')::numeric, (v_el ->> 'effort')::numeric,
                   coalesce((v_el ->> 'bobot')::numeric, (select i.bobot from sirisma.indeksasi i where i.kode = v_el ->> 'kode'))];
    exception when others then raise exception 'Skor indeksasi % harus berupa angka.', v_el ->> 'kode';
    end;
    if exists (select 1 from unnest(v_x) x where x is null or x < 0 or x > 1000) then raise exception 'Skor indeksasi % harus 0–1000.', v_el ->> 'kode'; end if;
    update sirisma.indeksasi set skor_single = v_x[1], skor_first = v_x[2], skor_member = v_x[3], effort = v_x[4], bobot = v_x[5],
      aktif = coalesce((v_el ->> 'aktif')::boolean, aktif)
    where kode = v_el ->> 'kode'
      and (skor_single, skor_first, skor_member, effort, bobot, aktif) is distinct from (v_x[1], v_x[2], v_x[3], v_x[4], v_x[5], coalesce((v_el ->> 'aktif')::boolean, aktif));
    if found then v_n := v_n + 1; end if;
  end loop;
  return v_n;
end $$;

-- Duplikat impor No 9 (No 35 dipertahankan). Hanya bila No 35 ada (judul sama).
delete from sirisma.artikel a
where a.kode_lama = 'JURNAL_Q1_0009'
  and exists (select 1 from sirisma.artikel b where b.kode_lama = 'JURNAL_Q1_0035' and lower(b.judul) = lower(a.judul));

notify pgrst, 'reload schema';
