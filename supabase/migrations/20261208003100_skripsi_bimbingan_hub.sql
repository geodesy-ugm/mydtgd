-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS Skripsi: LOG BIMBINGAN lewat Hub Mahasiswa (JEMBATAN) - DRAF (8 Des 2026)
--
-- Masukan workshop dosen (Calvin, 8 Des 2026, butir 3):
--   * Sekarang "bimbingan" skripsi hanya berasal dari unggahan CSV admin (status pra-proposal). Diinginkan:
--     setelah DPS (dosen pembimbing skripsi) ditetapkan, MAHASISWA mencatat bimbingan di Hub Mahasiswa
--     (tab Skripsi): bimbingan ke-, tanggal, topik, catatan, tautan dokumentasi (opsional), progres %.
--   * DOSEN pembimbing (di SIPINTAS -> Skripsi -> Bimbingan) memberi tanggapan/catatan per entri, dan boleh
--     MENGUBAH serta MENGHAPUS entri; mahasiswa TIDAK boleh mengubah/menghapus (hanya menambah).
--   * Admin/superadmin/pemantau skripsi dan pejabat (eksekutif: Kadep, Sekdep, Kaprodi, Sekprodi) dapat
--     memantau seluruh log (baca saja).
--
-- Pola: pola-jembatan-mydtgd.md. Tab Skripsi Hub = aplikasi core 'skripsilog' (kartu portal tetap satu: Hub
-- Mahasiswa). DRAF: akses_dasar = '{}' -> hanya superadmin + akses per orang (Pengguna & Akses).
-- Peresmian untuk semua mahasiswa:  update core.aplikasi set akses_dasar = '{mahasiswa}' where id = 'skripsilog';
-- Tabel generik per tugas akhir (tesis bisa menyusul dengan RPC yang sama); saat ini dibuka untuk skripsi.
-- Jalankan SETELAH 20261208002000_prgg_hub_pendaftaran.sql (sipintas.hub_mhs_saya). Aman dijalankan ulang. ASCII.
-- =====================================================================

-- ---------------------------------------------------------------- 1. aplikasi jembatan
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('skripsilog', 'Log Bimbingan Skripsi', './sipintas/hub.html#/skripsi', '{}')
on conflict (id) do update set nama = excluded.nama, url = excluded.url;

-- ---------------------------------------------------------------- 2. tabel
create table if not exists sipintas.ta_bimbingan (
  id              uuid primary key default gen_random_uuid(),
  tugas_akhir_id  uuid not null references sipintas.tugas_akhir(id) on delete cascade,
  ke              smallint not null check (ke between 1 and 500),           -- bimbingan ke-
  tanggal         date not null,
  topik           text not null check (btrim(topik) <> '' and char_length(topik) <= 300),
  catatan         text check (char_length(catatan) <= 4000),                -- isi/hasil bimbingan menurut mahasiswa
  link            text check (link ~* '^https?://' and char_length(link) <= 1000),   -- dokumentasi (opsional)
  progres         smallint check (progres between 0 and 100),               -- progres skripsi (%)
  dicatat_oleh    uuid references core.orang(id) on delete set null,       -- mahasiswa pencatat
  diubah_oleh     uuid references core.orang(id) on delete set null,       -- pembimbing yang terakhir mengubah
  diubah_dosen_at timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (tugas_akhir_id, ke)
);
create index if not exists ta_bimbingan_ta_idx on sipintas.ta_bimbingan (tugas_akhir_id, tanggal);

create table if not exists sipintas.ta_bimbingan_catatan (                  -- tanggapan dosen pembimbing
  id            uuid primary key default gen_random_uuid(),
  bimbingan_id  uuid not null references sipintas.ta_bimbingan(id) on delete cascade,
  dosen_id      uuid not null references core.orang(id),
  isi           text not null check (btrim(isi) <> '' and char_length(isi) <= 4000),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists ta_bimbingan_catatan_idx on sipintas.ta_bimbingan_catatan (bimbingan_id);

do $$
declare t text;
begin
  foreach t in array array['ta_bimbingan','ta_bimbingan_catatan'] loop
    execute format('drop trigger if exists trg_upd on sipintas.%I', t);
    execute format('create trigger trg_upd before update on sipintas.%I for each row execute function private.set_updated_at()', t);
    execute format('drop trigger if exists trg_audit on sipintas.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sipintas.%I for each row execute function private.catat_audit(''id'')', t);
    execute format('alter table sipintas.%I enable row level security', t);
    execute format('revoke all on sipintas.%I from public, anon, authenticated', t);   -- hanya lewat RPC
  end loop;
end $$;

-- ---------------------------------------------------------------- 3. helper akses
create or replace function private.bimbingan_pembimbing(p_ta uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.pembimbing p where p.tugas_akhir_id = p_ta and p.orang_id = private.orang_saya())
$$;
-- Pemantau log bimbingan: admin/pemantau jenis itu, superadmin, pejabat (eksekutif)
create or replace function private.bimbingan_pantau(p_jenis text)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.orang_saya() is not null
     and (coalesce(private.pantau_sipintas(p_jenis), false) or coalesce(private.is_superadmin(), false) or coalesce(private.is_eksekutif(), false))
$$;
-- Peran saya terhadap log bimbingan satu tugas akhir: mahasiswa | pembimbing | pantau | null
create or replace function private.bimbingan_peran(p_ta uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when t.id is null then null
    when private.bimbingan_pembimbing(t.id) then 'pembimbing'
    when t.mahasiswa_id = private.orang_saya() and private.level_akses('skripsilog') is not null then 'mahasiswa'
    when private.bimbingan_pantau(t.jenis) then 'pantau'
  end
  from (select 1) x left join sipintas.tugas_akhir t on t.id = p_ta
$$;
-- Skripsi mahasiswa yang sedang login (terbaru; diutamakan yang masih berjalan)
create or replace function private.bimbingan_ta_saya()
returns uuid language sql stable security definer set search_path = '' as $$
  select t.id from sipintas.tugas_akhir t
  where t.mahasiswa_id = private.orang_saya() and t.jenis = 'skripsi'
  order by (t.status in ('selesai','batal')), t.created_at desc limit 1
$$;
revoke execute on function private.bimbingan_pembimbing(uuid), private.bimbingan_pantau(text), private.bimbingan_peran(uuid),
  private.bimbingan_ta_saya() from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. isi log
create or replace function private.bimbingan_isi(p_ta uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', b.id, 'ke', b.ke, 'tanggal', b.tanggal, 'topik', b.topik, 'catatan', b.catatan, 'link', b.link, 'progres', b.progres,
      'dicatat_oleh', mo.nama, 'diubah_oleh', coalesce(dd.nama_gelar, uo.nama), 'diubah_dosen_at', b.diubah_dosen_at,
      'created_at', b.created_at,
      'tanggapan', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'dosen', coalesce(cd.nama_gelar, co.nama), 'isi', c.isi,
                                 'created_at', c.created_at, 'updated_at', c.updated_at, 'milik_saya', c.dosen_id = private.orang_saya())
                                 order by c.created_at)
                             from sipintas.ta_bimbingan_catatan c join core.orang co on co.id = c.dosen_id
                             left join core.dosen cd on cd.orang_id = c.dosen_id
                             where c.bimbingan_id = b.id), '[]'::jsonb))
      order by b.ke desc), '[]'::jsonb)
  from sipintas.ta_bimbingan b
  left join core.orang mo on mo.id = b.dicatat_oleh
  left join core.orang uo on uo.id = b.diubah_oleh left join core.dosen dd on dd.orang_id = b.diubah_oleh
  where b.tugas_akhir_id = p_ta
$$;

create or replace function private.bimbingan_ta_info(p_ta uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', t.id, 'jenis', t.jenis, 'status', t.status, 'nama', o.nama, 'nim', m.nim, 'angkatan', m.angkatan,
    'judul', coalesce(t.judul_akhir, t.judul_proposal), 'tanggal_mulai', t.tanggal_mulai,
    'pembimbing', coalesce((select jsonb_agg(jsonb_build_object('urutan', pb.urutan, 'nama', coalesce(d.nama_gelar, po.nama)) order by pb.urutan)
                            from sipintas.pembimbing pb join core.orang po on po.id = pb.orang_id
                            left join core.dosen d on d.orang_id = pb.orang_id where pb.tugas_akhir_id = t.id), '[]'::jsonb),
    'boleh_catat', t.status not in ('selesai','batal') and exists (select 1 from sipintas.pembimbing pb where pb.tugas_akhir_id = t.id),
    'ke_berikut', coalesce((select max(b.ke) from sipintas.ta_bimbingan b where b.tugas_akhir_id = t.id), 0) + 1)
  from sipintas.tugas_akhir t join core.orang o on o.id = t.mahasiswa_id left join core.mahasiswa m on m.orang_id = t.mahasiswa_id
  where t.id = p_ta
$$;
revoke execute on function private.bimbingan_isi(uuid), private.bimbingan_ta_info(uuid) from public, anon, authenticated;

-- Satu tugas akhir: data + log; untuk mahasiswa ybs (Hub), pembimbing, dan pemantau (SIPINTAS)
create or replace function sipintas.bimbingan_log(p_ta uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_peran text := private.bimbingan_peran(p_ta);
begin
  if v_peran is null then raise exception 'Log bimbingan ini tidak dapat Anda buka.' using errcode = '42501'; end if;
  return jsonb_build_object('ta', private.bimbingan_ta_info(p_ta), 'log', private.bimbingan_isi(p_ta), 'peran', v_peran,
                            'boleh_ubah', v_peran = 'pembimbing');
end $$;

-- Hub Mahasiswa (tab Skripsi): skripsi saya + log
create or replace function sipintas.bimbingan_hub_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_ta uuid;
begin
  if private.orang_saya() is null or private.level_akses('skripsilog') is null then return null; end if;
  v_ta := private.bimbingan_ta_saya();
  if v_ta is null then return jsonb_build_object('ta', null, 'log', '[]'::jsonb); end if;
  return jsonb_build_object('ta', private.bimbingan_ta_info(v_ta), 'log', private.bimbingan_isi(v_ta));
end $$;

-- ---------------------------------------------------------------- 5. tulis
create or replace function private.bimbingan_validasi(p_data jsonb, p_ta uuid, p_id uuid)
returns record language plpgsql stable security definer set search_path = '' as $$
declare r record; v_ke int; v_tgl date; v_pr int; v_link text;
begin
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  begin
    v_ke := nullif(p_data ->> 'ke', '')::int;
    v_tgl := nullif(p_data ->> 'tanggal', '')::date;
    v_pr := nullif(p_data ->> 'progres', '')::int;
  exception when others then raise exception 'Bimbingan ke-, tanggal, atau progres tidak valid.' using errcode = '22023';
  end;
  if v_ke is null or v_ke not between 1 and 500 then raise exception 'Bimbingan ke- wajib diisi (1-500).' using errcode = '22023'; end if;
  if exists (select 1 from sipintas.ta_bimbingan b where b.tugas_akhir_id = p_ta and b.ke = v_ke and b.id is distinct from p_id) then
    raise exception 'Bimbingan ke-% sudah tercatat.', v_ke using errcode = '23505';
  end if;
  if v_tgl is null then raise exception 'Tanggal bimbingan wajib diisi.' using errcode = '22023'; end if;
  if v_tgl > current_date + 1 then raise exception 'Tanggal bimbingan tidak boleh di masa depan.' using errcode = '22023'; end if;
  if v_tgl < date '2015-01-01' then raise exception 'Tanggal bimbingan tidak valid.' using errcode = '22023'; end if;
  if nullif(btrim(coalesce(p_data ->> 'topik', '')), '') is null then raise exception 'Topik bimbingan wajib diisi.' using errcode = '22023'; end if;
  if char_length(p_data ->> 'topik') > 300 then raise exception 'Topik maksimal 300 karakter.' using errcode = '22023'; end if;
  if char_length(p_data ->> 'catatan') > 4000 then raise exception 'Catatan maksimal 4000 karakter.' using errcode = '22023'; end if;
  if v_pr is not null and v_pr not between 0 and 100 then raise exception 'Progres harus 0-100%%.' using errcode = '22023'; end if;
  v_link := nullif(btrim(coalesce(p_data ->> 'link', '')), '');
  if v_link is not null and (v_link !~* '^https?://\S+$' or char_length(v_link) > 1000) then
    raise exception 'Tautan dokumentasi harus diawali http:// atau https://.' using errcode = '22023';
  end if;
  select v_ke as ke, v_tgl as tanggal, btrim(p_data ->> 'topik') as topik,
         nullif(btrim(coalesce(p_data ->> 'catatan', '')), '') as catatan, v_link as link, v_pr as progres into r;
  return r;
end $$;
revoke execute on function private.bimbingan_validasi(jsonb, uuid, uuid) from public, anon, authenticated;

-- Mahasiswa mencatat bimbingan (hanya menambah; tidak bisa mengubah/menghapus)
create or replace function sipintas.bimbingan_catat(p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_ta uuid; v jsonb; r record;
begin
  if private.orang_saya() is null or private.level_akses('skripsilog') is null then
    raise exception 'Log bimbingan skripsi belum dibuka untuk akun Anda.' using errcode = '42501';
  end if;
  v_ta := private.bimbingan_ta_saya();
  if v_ta is null then raise exception 'Data skripsi Anda belum ada di SIPINTAS. Hubungi admin skripsi.' using errcode = 'P0002'; end if;
  perform pg_advisory_xact_lock(hashtext('ta_bimbingan' || v_ta::text));
  v := private.bimbingan_ta_info(v_ta);
  if not (v ->> 'boleh_catat')::boolean then
    raise exception 'Log bimbingan dapat diisi setelah dosen pembimbing skripsi ditetapkan dan selama skripsi masih berjalan.' using errcode = '55000';
  end if;
  if (select count(*) from sipintas.ta_bimbingan b where b.tugas_akhir_id = v_ta and b.created_at > now() - interval '1 day') >= 10 then
    raise exception 'Batas 10 catatan bimbingan per hari.' using errcode = '54000';
  end if;
  select * into r from private.bimbingan_validasi(p_data, v_ta, null) as x(ke int, tanggal date, topik text, catatan text, link text, progres int);
  insert into sipintas.ta_bimbingan (tugas_akhir_id, ke, tanggal, topik, catatan, link, progres, dicatat_oleh)
  values (v_ta, r.ke, r.tanggal, r.topik, r.catatan, r.link, r.progres, private.orang_saya());
  return sipintas.bimbingan_hub_saya();
end $$;

-- Pembimbing mengubah entri
create or replace function sipintas.bimbingan_ubah(p_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b record; r record;
begin
  select * into b from sipintas.ta_bimbingan where id = p_id;
  if not found then raise exception 'Catatan bimbingan tidak ditemukan.' using errcode = 'P0002'; end if;
  if not private.bimbingan_pembimbing(b.tugas_akhir_id) then
    raise exception 'Hanya dosen pembimbing skripsi ini yang dapat mengubah catatan bimbingan.' using errcode = '42501';
  end if;
  select * into r from private.bimbingan_validasi(p_data, b.tugas_akhir_id, p_id) as x(ke int, tanggal date, topik text, catatan text, link text, progres int);
  update sipintas.ta_bimbingan set ke = r.ke, tanggal = r.tanggal, topik = r.topik, catatan = r.catatan, link = r.link, progres = r.progres,
         diubah_oleh = private.orang_saya(), diubah_dosen_at = now()
   where id = p_id;
  return sipintas.bimbingan_log(b.tugas_akhir_id);
end $$;

create or replace function sipintas.bimbingan_hapus(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b record;
begin
  select * into b from sipintas.ta_bimbingan where id = p_id;
  if not found then raise exception 'Catatan bimbingan tidak ditemukan.' using errcode = 'P0002'; end if;
  if not private.bimbingan_pembimbing(b.tugas_akhir_id) then
    raise exception 'Hanya dosen pembimbing skripsi ini yang dapat menghapus catatan bimbingan.' using errcode = '42501';
  end if;
  delete from sipintas.ta_bimbingan where id = p_id;
  return sipintas.bimbingan_log(b.tugas_akhir_id);
end $$;

-- Pembimbing memberi / mengubah tanggapan (p_id = tanggapan miliknya)
create or replace function sipintas.bimbingan_tanggapi(p_bimbingan uuid, p_isi text, p_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b record; c record;
begin
  select * into b from sipintas.ta_bimbingan where id = p_bimbingan;
  if not found then raise exception 'Catatan bimbingan tidak ditemukan.' using errcode = 'P0002'; end if;
  if not private.bimbingan_pembimbing(b.tugas_akhir_id) then
    raise exception 'Hanya dosen pembimbing skripsi ini yang dapat memberi tanggapan.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_isi, '')), '') is null then raise exception 'Tanggapan tidak boleh kosong.' using errcode = '22023'; end if;
  if char_length(p_isi) > 4000 then raise exception 'Tanggapan maksimal 4000 karakter.' using errcode = '22023'; end if;
  if p_id is null then
    insert into sipintas.ta_bimbingan_catatan (bimbingan_id, dosen_id, isi) values (p_bimbingan, private.orang_saya(), btrim(p_isi));
  else
    select * into c from sipintas.ta_bimbingan_catatan where id = p_id and bimbingan_id = p_bimbingan;
    if not found or c.dosen_id <> private.orang_saya() then
      raise exception 'Hanya penulis tanggapan yang dapat mengubahnya.' using errcode = '42501';
    end if;
    update sipintas.ta_bimbingan_catatan set isi = btrim(p_isi) where id = p_id;
  end if;
  return sipintas.bimbingan_log(b.tugas_akhir_id);
end $$;

create or replace function sipintas.bimbingan_tanggapan_hapus(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c record; v_ta uuid;
begin
  select c0.*, b.tugas_akhir_id into c from sipintas.ta_bimbingan_catatan c0 join sipintas.ta_bimbingan b on b.id = c0.bimbingan_id where c0.id = p_id;
  if not found then raise exception 'Tanggapan tidak ditemukan.' using errcode = 'P0002'; end if;
  if c.dosen_id <> private.orang_saya() then raise exception 'Hanya penulis tanggapan yang dapat menghapusnya.' using errcode = '42501'; end if;
  v_ta := c.tugas_akhir_id;
  delete from sipintas.ta_bimbingan_catatan where id = p_id;
  return sipintas.bimbingan_log(v_ta);
end $$;

-- ---------------------------------------------------------------- 6. daftar (SIPINTAS -> Skripsi -> Bimbingan)
-- p_cakupan 'saya' = mahasiswa yang saya bimbing; 'semua' = seluruh (pemantau/pejabat). Selesai/batal hanya bila p_selesai.
create or replace function sipintas.bimbingan_daftar(p_jenis text default 'skripsi', p_cakupan text default 'saya', p_selesai boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya();
begin
  if v_me is null then raise exception 'Anda belum masuk.' using errcode = '42501'; end if;
  if p_cakupan = 'semua' and not private.bimbingan_pantau(p_jenis) then
    raise exception 'Pemantauan seluruh log bimbingan hanya untuk admin, pemantau, dan pejabat.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(x order by x ->> 'terakhir' desc nulls last, x ->> 'nama')
    from (
      select jsonb_build_object('id', t.id, 'nama', o.nama, 'nim', m.nim, 'angkatan', m.angkatan, 'status', t.status,
        'judul', coalesce(t.judul_akhir, t.judul_proposal), 'tanggal_mulai', t.tanggal_mulai,
        'pembimbing', (select string_agg(coalesce(d.nama_gelar, po.nama), '; ' order by pb.urutan)
                       from sipintas.pembimbing pb join core.orang po on po.id = pb.orang_id
                       left join core.dosen d on d.orang_id = pb.orang_id where pb.tugas_akhir_id = t.id),
        'urutan_saya', (select min(pb.urutan) from sipintas.pembimbing pb where pb.tugas_akhir_id = t.id and pb.orang_id = v_me),
        'jumlah', s.jumlah, 'terakhir', s.terakhir, 'progres', s.progres, 'belum_ditanggapi', s.belum,
        'hari_sejak', case when s.terakhir is not null then current_date - s.terakhir end) as x
      from sipintas.tugas_akhir t
      join core.orang o on o.id = t.mahasiswa_id left join core.mahasiswa m on m.orang_id = t.mahasiswa_id
      cross join lateral (
        select count(*) as jumlah, max(b.tanggal) as terakhir,
               (select b2.progres from sipintas.ta_bimbingan b2 where b2.tugas_akhir_id = t.id and b2.progres is not null
                 order by b2.tanggal desc, b2.ke desc limit 1) as progres,
               count(*) filter (where not exists (select 1 from sipintas.ta_bimbingan_catatan c where c.bimbingan_id = b.id)) as belum
        from sipintas.ta_bimbingan b where b.tugas_akhir_id = t.id) s
      where t.jenis = p_jenis
        and (p_selesai or t.status not in ('selesai','batal'))
        and exists (select 1 from sipintas.pembimbing pb where pb.tugas_akhir_id = t.id)
        and (p_cakupan = 'semua' or exists (select 1 from sipintas.pembimbing pb where pb.tugas_akhir_id = t.id and pb.orang_id = v_me))
    ) y), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- 7. profil Hub Mahasiswa (+ tab Skripsi)
create or replace function sipintas.hub_mhs_saya()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when private.orang_saya() is null then null else jsonb_build_object(
    'nama', o.nama, 'email', o.email, 'nim', m.nim, 'mahasiswa', m.nim is not null,
    'superadmin', coalesce(private.is_superadmin(), false),
    'sipintas', private.level_akses('sipintas') is not null or private.kp_admin() or private.prgg_admin(),
    'kp', private.level_akses('kpdaftar') is not null,
    'prgg', private.level_akses('prggdaftar') is not null,
    'skripsi', private.level_akses('skripsilog') is not null,
    'kp_admin', private.kp_daftar_admin(), 'prgg_admin', private.prgg_daftar_admin()) end
  from core.orang o left join core.mahasiswa m on m.orang_id = o.id
  where o.id = private.orang_saya()
$$;

-- ---------------------------------------------------------------- 8. hak eksekusi
do $$
declare f text;
begin
  foreach f in array array[
    'sipintas.hub_mhs_saya()', 'sipintas.bimbingan_hub_saya()', 'sipintas.bimbingan_log(uuid)', 'sipintas.bimbingan_catat(jsonb)',
    'sipintas.bimbingan_ubah(uuid, jsonb)', 'sipintas.bimbingan_hapus(uuid)', 'sipintas.bimbingan_tanggapi(uuid, text, uuid)',
    'sipintas.bimbingan_tanggapan_hapus(uuid)', 'sipintas.bimbingan_daftar(text, text, boolean)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
grant execute on all functions in schema sipintas, private to service_role;
