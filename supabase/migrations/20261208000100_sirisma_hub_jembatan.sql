-- =====================================================================
-- MyDTGD v2.0 - SIRISMA: Jurnal & Event Hub dengan usulan + verifikasi admin, dan JEMBATAN untuk mahasiswa (8 Des 2026)
--
-- Keputusan Calvin (8 Des 2026, lanjutan ide Workshop Akademik 7 Des, sirisma-supabase.md par. 9):
--   * Dosen (di SIRISMA, tab Jurnal & Event Hub): melihat, MENGUSULKAN konferensi/jurnal baru, dan MENGAJUKAN PERUBAHAN
--     data yang sudah tampil. Dosen tidak bisa menghapus. Usulan masuk antrean Verifikasi Admin, baru tampil setelah diterima.
--   * Mahasiswa: tidak membuka SIRISMA. Mereka memakai JEMBATAN = kartu portal "Jurnal & Event Hub" (aplikasi core
--     'jurnalhub', akses dasar mahasiswa) yang membuka sirisma/hub.html: hanya Hub (melihat + mengusulkan baru).
--     Modul artikel/riset SIRISMA tetap tertutup untuk mahasiswa.
--   * Usulan hanya bisa diubah/ditarik oleh pengusulnya selama masih menunggu. Pengguna lain tidak bisa melihat,
--     mengubah, atau menghapus usulan orang lain. Admin SIRISMA (admin/superadmin) menerima (boleh menyunting dulu) atau
--     menolak (alasan wajib). Admin tetap bisa menambah/mengubah/menghapus langsung (simpan_jurnal, simpan_konferensi, hapus_hub).
--
-- POLA JEMBATAN (dipakai lagi nanti untuk SIPINTAS KP & PRGG):
--   1. Satu baris core.aplikasi terpisah (id jembatan, akses_dasar = peran yang dijembatani) -> kartu portal sendiri.
--   2. Satu halaman (index aplikasi induk dalam "mode jembatan", body data-jembatan) yang hanya membuka satu modul.
--   3. RPC modul itu mengizinkan level_akses(jembatan) ATAU akses aplikasi induk; tabel induk lain tetap tertutup.
--   4. Kiriman pengguna jembatan masuk tabel usulan (status menunggu/diterima/ditolak/ditarik), milik pengusul,
--      diputuskan admin aplikasi induk, tercatat di core.audit_log.
--
-- Jalankan SETELAH 20261207000300_publikasi_gabung_sirisma.sql (memakai private.pub_norm). Aman dijalankan ulang.
-- File ini ASCII murni (aman ditempel di SQL Editor Supabase).
-- =====================================================================

-- ---------------------------------------------------------------- 1. aplikasi jembatan (kartu portal)
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('jurnalhub', 'Jurnal & Event Hub', './sirisma/hub.html', '{mahasiswa}')
on conflict (id) do update set nama = excluded.nama, url = excluded.url;

-- ---------------------------------------------------------------- 2. tabel usulan
alter table sirisma.jurnal     add column if not exists diusulkan_oleh uuid references core.orang(id) on delete set null;
alter table sirisma.konferensi add column if not exists diusulkan_oleh uuid references core.orang(id) on delete set null;

create table if not exists sirisma.hub_usulan (
  id             uuid primary key default gen_random_uuid(),
  jenis          text not null check (jenis in ('jurnal','konferensi')),
  aksi           text not null check (aksi in ('tambah','ubah')),
  target_id      uuid,                                    -- baris jurnal/konferensi yang diajukan perubahannya (aksi ubah)
  data           jsonb not null check (jsonb_typeof(data) = 'object'),
  alasan         text check (length(alasan) <= 500),       -- keterangan pengusul (mis. sumber info, alasan perubahan)
  status         text not null default 'menunggu' check (status in ('menunggu','diterima','ditolak','ditarik')),
  pengusul_id    uuid not null references core.orang(id) on delete cascade,
  peran_pengusul text check (peran_pengusul in ('dosen','mahasiswa','tendik','thl','tamu','admin','pengguna')),
  catatan_admin  text check (length(catatan_admin) <= 500),
  diputus_oleh   uuid references core.orang(id) on delete set null,
  diputus_at     timestamptz,
  hasil_id       uuid,                                    -- baris jurnal/konferensi hasil penerimaan
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  check ((aksi = 'ubah') = (target_id is not null))
);
create index if not exists hub_usulan_status_idx on sirisma.hub_usulan (status, created_at);
create index if not exists hub_usulan_pengusul_idx on sirisma.hub_usulan (pengusul_id, created_at desc);

drop trigger if exists trg_upd on sirisma.hub_usulan;
create trigger trg_upd before update on sirisma.hub_usulan for each row execute function private.set_updated_at();
drop trigger if exists trg_audit on sirisma.hub_usulan;
create trigger trg_audit after insert or update or delete on sirisma.hub_usulan for each row execute function private.catat_audit('id');

alter table sirisma.hub_usulan enable row level security;
revoke all on sirisma.hub_usulan from public, anon, authenticated;   -- hanya lewat RPC

-- ---------------------------------------------------------------- 3. akses
-- Peran di Hub: 'admin' (admin/superadmin SIRISMA) | 'dosen' (akses SIRISMA) | 'jembatan' (akses jurnalhub) | null
create or replace function private.hub_peran()
returns text language sql stable security definer set search_path = '' as $$
  select case
    when private.orang_saya() is null then null
    when private.sir_admin() then 'admin'
    when private.sir_boleh() then 'dosen'
    when private.level_akses('jurnalhub') in ('pengguna','pemantau','admin','superadmin') then 'jembatan'
  end
$$;
create or replace function private.hub_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.hub_peran() is not null
$$;
revoke all on function private.hub_peran(), private.hub_boleh() from public, anon;
grant execute on function private.hub_peran(), private.hub_boleh() to authenticated;

-- Hub (jurnal & konferensi) terbaca oleh pengguna SIRISMA dan pengguna jembatan.
drop policy if exists baca on sirisma.jurnal;
create policy baca on sirisma.jurnal for select to authenticated using ((select private.hub_boleh()));
drop policy if exists baca on sirisma.konferensi;
create policy baca on sirisma.konferensi for select to authenticated using ((select private.hub_boleh()));

-- ---------------------------------------------------------------- 4. validasi isi usulan (sama dengan formulir admin)
-- Mengembalikan data yang sudah dibersihkan; galat bila tidak valid. p_baru = usulan tambah (konferensi: tenggat belum lewat jauh).
create or replace function private.hub_bersihkan(p_jenis text, p jsonb, p_baru boolean default true)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  v jsonb;
  v_tgl date;
  v_num numeric;
  k text;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Data usulan tidak valid.'; end if;
  if coalesce(p ->> 'lingkup', 'Internasional') not in ('Internasional','Nasional','') then raise exception 'Lingkup harus Internasional atau Nasional.'; end if;
  if p_jenis = 'konferensi' then
    if private.sir_teks(p ->> 'nama', 400) is null or length(private.sir_teks(p ->> 'nama', 400)) < 5 then raise exception 'Nama konferensi wajib diisi (min. 5 karakter).'; end if;
    if private.sir_url(p ->> 'url', 'URL konferensi') is null then raise exception 'URL situs resmi konferensi wajib diisi agar dapat diverifikasi.'; end if;
    begin v_tgl := nullif(p ->> 'batas_akhir', '')::date;
    exception when others then raise exception 'Batas akhir harus berupa tanggal (YYYY-MM-DD).';
    end;
    if v_tgl is null then raise exception 'Batas akhir (deadline) konferensi wajib diisi.'; end if;
    if p_baru and v_tgl < current_date - 30 then raise exception 'Batas akhir sudah lewat lebih dari 30 hari; konferensi ini tidak perlu diusulkan.'; end if;
    if v_tgl > current_date + interval '3 years' then raise exception 'Batas akhir terlalu jauh (maks. 3 tahun ke depan).'; end if;
    v := jsonb_build_object('nama', private.sir_teks(p ->> 'nama', 400), 'lingkup', coalesce(nullif(p ->> 'lingkup', ''), 'Internasional'),
      'batas_akhir', v_tgl, 'negara', private.sir_teks(p ->> 'negara', 100), 'publisher', private.sir_teks(p ->> 'publisher', 300),
      'biaya', private.sir_teks(p ->> 'biaya', 200), 'url', private.sir_url(p ->> 'url', 'URL konferensi'), 'catatan', private.sir_teks(p ->> 'catatan', 500));
  elsif p_jenis = 'jurnal' then
    if private.sir_teks(p ->> 'nama', 300) is null or length(private.sir_teks(p ->> 'nama', 300)) < 3 then raise exception 'Nama jurnal wajib diisi.'; end if;
    if private.sir_url(p ->> 'url', 'URL jurnal') is null then raise exception 'URL situs resmi jurnal wajib diisi agar dapat diverifikasi.'; end if;
    if nullif(p ->> 'indeksasi', '') is not null and p ->> 'indeksasi' not in
       ('Q1','Q2','Q3','Q4','Non-Q','Sinta 1','Sinta 2','Sinta 3','Sinta 4','Sinta 5','Sinta 6','Non-Sinta','Tidak Ditemukan','Book Series','Buku') then
      raise exception 'Indeksasi tidak dikenal.';
    end if;
    if nullif(p ->> 'pembayaran', '') is not null and p ->> 'pembayaran' not in ('Free','Pay','Hybrid') then raise exception 'Pembayaran harus Free, Pay, atau Hybrid.'; end if;
    foreach k in array array['sjr','impact_factor','h_index'] loop
      begin v_num := nullif(replace(btrim(coalesce(p ->> k, '')), ',', '.'), '')::numeric;
      exception when others then raise exception 'SJR, Impact Factor, dan H-Index harus berupa angka.';
      end;
      if v_num is not null and (v_num < 0 or v_num >= 100000) then raise exception 'SJR, Impact Factor, dan H-Index di luar rentang wajar.'; end if;
    end loop;
    v := jsonb_build_object('nama', private.sir_teks(p ->> 'nama', 300), 'lingkup', coalesce(nullif(p ->> 'lingkup', ''), 'Internasional'),
      'indeksasi', nullif(p ->> 'indeksasi', ''), 'sjr', nullif(replace(btrim(coalesce(p ->> 'sjr', '')), ',', '.'), ''),
      'impact_factor', nullif(replace(btrim(coalesce(p ->> 'impact_factor', '')), ',', '.'), ''), 'h_index', nullif(btrim(coalesce(p ->> 'h_index', '')), ''),
      'publisher', private.sir_teks(p ->> 'publisher', 300), 'negara', private.sir_teks(p ->> 'negara', 100),
      'pembayaran', nullif(p ->> 'pembayaran', ''), 'apc', private.sir_teks(p ->> 'apc', 300),
      'url', private.sir_url(p ->> 'url', 'URL jurnal'), 'catatan', private.sir_teks(p ->> 'catatan', 500));
  else
    raise exception 'Jenis harus jurnal atau konferensi.';
  end if;
  return jsonb_strip_nulls(v);
end $$;

-- Data jurnal/konferensi yang mirip (nama sama setelah dinormalisasi, saling memuat, atau URL sama), termasuk usulan yang menunggu.
create or replace function sirisma.hub_mirip(p_jenis text, p_nama text, p_url text default null, p_kecuali uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_n text := private.pub_norm(p_nama);
  v_u text := lower(regexp_replace(coalesce(p_url, ''), '^https?://(www\.)?|/+$', '', 'g'));
begin
  if not private.hub_boleh() then raise exception 'Tidak memiliki akses Jurnal & Event Hub.' using errcode = '42501'; end if;
  if length(v_n) < 4 and length(v_u) < 6 then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('id', t.id, 'nama', t.nama, 'url', t.url, 'status', 'tampil',
             'info', case when p_jenis = 'konferensi' then t.ket end) x
    from (select j.id, j.nama, j.url, j.indeksasi as ket from sirisma.jurnal j where p_jenis = 'jurnal'
          union all
          select k.id, k.nama, k.url, k.batas_akhir::text from sirisma.konferensi k where p_jenis = 'konferensi') t
    where t.id is distinct from p_kecuali
      and ((length(v_n) >= 4 and (private.pub_norm(t.nama) = v_n
             or (length(v_n) >= 12 and (private.pub_norm(t.nama) like '%' || v_n || '%' or v_n like '%' || private.pub_norm(t.nama) || '%'))))
        or (length(v_u) >= 6 and lower(regexp_replace(coalesce(t.url, ''), '^https?://(www\.)?|/+$', '', 'g')) = v_u))
    union all
    select jsonb_build_object('id', u.id, 'nama', u.data ->> 'nama', 'url', u.data ->> 'url', 'status', 'menunggu verifikasi', 'info', null)
    from sirisma.hub_usulan u
    where u.jenis = p_jenis and u.status = 'menunggu' and u.aksi = 'tambah' and u.id is distinct from p_kecuali
      and (private.pub_norm(u.data ->> 'nama') = v_n
           or (length(v_u) >= 6 and lower(regexp_replace(coalesce(u.data ->> 'url', ''), '^https?://(www\.)?|/+$', '', 'g')) = v_u))
    limit 8) z), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- 5. RPC pengguna Hub
-- Profil singkat untuk halaman Hub/jembatan (null bila tidak punya akses).
create or replace function sirisma.hub_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_id uuid := private.orang_saya();
  v_peran text := private.hub_peran();
begin
  if v_id is null or v_peran is null then return null; end if;
  return (
    select jsonb_build_object(
      'id', o.id, 'email', o.email, 'nama', o.nama,
      'nama_gelar', coalesce(d.nama_gelar, o.nama), 'kode_dosen', d.kode_dosen,
      'jenis', to_jsonb(private.jenis_saya()), 'peran_hub', v_peran,
      'admin', v_peran = 'admin', 'superadmin', private.is_superadmin(),
      'sirisma', private.sir_boleh(),                    -- punya akses SIRISMA lengkap (dosen/admin)
      'boleh_ubah', v_peran in ('admin','dosen'),        -- boleh mengajukan perubahan data yang sudah tampil
      'nim', (select m.nim from core.mahasiswa m where m.orang_id = o.id),
      'menunggu_saya', (select count(*) from sirisma.hub_usulan u where u.pengusul_id = o.id and u.status = 'menunggu'),
      'menunggu_semua', case when v_peran = 'admin' then (select count(*) from sirisma.hub_usulan u where u.status = 'menunggu') end)
    from core.orang o left join core.dosen d on d.orang_id = o.id where o.id = v_id);
end $$;

-- Buat (p_id null) atau ubah (p_id = usulan sendiri yang masih menunggu) usulan.
-- p_aksi 'tambah' | 'ubah' (ubah hanya dosen/admin, wajib p_target).
create or replace function sirisma.hub_usul(p_id uuid, p_jenis text, p_aksi text, p_target uuid, p jsonb, p_alasan text default null)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := private.orang_saya();
  v_peran text := private.hub_peran();
  v_data jsonb;
  v_id uuid;
  v_jenis text[];
  u sirisma.hub_usulan%rowtype;
begin
  if v_me is null or v_peran is null then raise exception 'Akun Anda tidak memiliki akses Jurnal & Event Hub.' using errcode = '42501'; end if;
  if p_jenis not in ('jurnal','konferensi') then raise exception 'Jenis harus jurnal atau konferensi.'; end if;
  if p_aksi not in ('tambah','ubah') then raise exception 'Aksi harus tambah atau ubah.'; end if;
  if p_aksi = 'ubah' then
    if v_peran not in ('admin','dosen') then raise exception 'Pengajuan perubahan data yang sudah tampil hanya untuk dosen. Silakan usulkan data baru.' using errcode = '42501'; end if;
    if p_target is null then raise exception 'Data yang akan diubah tidak ditentukan.'; end if;
    if p_jenis = 'jurnal' and not exists (select 1 from sirisma.jurnal where id = p_target)
       or p_jenis = 'konferensi' and not exists (select 1 from sirisma.konferensi where id = p_target) then
      raise exception 'Data yang akan diubah tidak ditemukan (mungkin sudah dihapus admin).';
    end if;
  end if;
  v_data := private.hub_bersihkan(p_jenis, p, p_aksi = 'tambah');
  v_jenis := private.jenis_saya();

  if p_id is not null then
    select * into u from sirisma.hub_usulan where id = p_id for update;
    if u.id is null or u.pengusul_id <> v_me then raise exception 'Usulan tidak ditemukan.' using errcode = '42501'; end if;
    if u.status <> 'menunggu' then raise exception 'Usulan sudah diputuskan admin sehingga tidak dapat diubah lagi.'; end if;
    update sirisma.hub_usulan set data = v_data, alasan = private.sir_teks(p_alasan, 500)
    where id = p_id;
    return p_id;
  end if;

  if (select count(*) from sirisma.hub_usulan where pengusul_id = v_me and status = 'menunggu') >= 15 then
    raise exception 'Anda masih memiliki 15 usulan yang menunggu verifikasi. Tunggu hingga diverifikasi admin.';
  end if;
  if p_aksi = 'ubah' and exists (select 1 from sirisma.hub_usulan where pengusul_id = v_me and status = 'menunggu' and target_id = p_target) then
    raise exception 'Anda sudah mengajukan perubahan untuk data ini dan masih menunggu verifikasi. Ubah usulan tersebut di "Usulan saya".';
  end if;
  insert into sirisma.hub_usulan (jenis, aksi, target_id, data, alasan, pengusul_id, peran_pengusul)
  values (p_jenis, p_aksi, case when p_aksi = 'ubah' then p_target end, v_data, private.sir_teks(p_alasan, 500), v_me,
          case when v_peran = 'admin' then 'admin'
               when 'dosen' = any (v_jenis) then 'dosen' when 'mahasiswa' = any (v_jenis) then 'mahasiswa'
               when 'tendik' = any (v_jenis) then 'tendik' when 'thl' = any (v_jenis) then 'thl'
               when 'tamu' = any (v_jenis) then 'tamu' else 'pengguna' end)
  returning id into v_id;
  return v_id;
end $$;

-- Tarik usulan sendiri yang masih menunggu.
create or replace function sirisma.hub_tarik(p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  if private.hub_peran() is null then raise exception 'Akun Anda tidak memiliki akses Jurnal & Event Hub.' using errcode = '42501'; end if;
  update sirisma.hub_usulan set status = 'ditarik' where id = p_id and pengusul_id = private.orang_saya() and status = 'menunggu';
  if not found then raise exception 'Usulan tidak ditemukan atau sudah diputuskan.'; end if;
end $$;

-- Usulan milik sendiri (semua status, terbaru dulu), beserta data saat ini untuk aksi ubah.
create or replace function sirisma.hub_usulan_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya();
begin
  if private.hub_peran() is null then raise exception 'Akun Anda tidak memiliki akses Jurnal & Event Hub.' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', u.id, 'jenis', u.jenis, 'aksi', u.aksi, 'target_id', u.target_id, 'data', u.data, 'alasan', u.alasan, 'status', u.status,
      'catatan_admin', u.catatan_admin, 'diputus_at', u.diputus_at, 'hasil_id', u.hasil_id, 'created_at', u.created_at, 'updated_at', u.updated_at,
      'sekarang', case when u.jenis = 'jurnal' then (select to_jsonb(j) - 'diubah_oleh' - 'diusulkan_oleh' from sirisma.jurnal j where j.id = u.target_id)
                       else (select to_jsonb(k) - 'diubah_oleh' - 'diusulkan_oleh' from sirisma.konferensi k where k.id = u.target_id) end)
      order by (u.status = 'menunggu') desc, u.created_at desc)
    from (select * from sirisma.hub_usulan where pengusul_id = v_me order by created_at desc limit 100) u), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- 6. RPC admin: antrean & keputusan
create or replace function sirisma.hub_antrean(p_semua boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.sir_cek_admin('memverifikasi usulan Jurnal & Event Hub');
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', u.id, 'jenis', u.jenis, 'aksi', u.aksi, 'target_id', u.target_id, 'data', u.data, 'alasan', u.alasan, 'status', u.status,
      'catatan_admin', u.catatan_admin, 'diputus_at', u.diputus_at, 'created_at', u.created_at, 'updated_at', u.updated_at,
      'pengusul', jsonb_build_object('id', o.id, 'nama', o.nama, 'email', o.email, 'peran', u.peran_pengusul,
                                     'nim', (select m.nim from core.mahasiswa m where m.orang_id = o.id),
                                     'kode_dosen', (select d.kode_dosen from core.dosen d where d.orang_id = o.id)),
      'diputus_oleh', (select x.nama from core.orang x where x.id = u.diputus_oleh),
      'sekarang', case when u.jenis = 'jurnal' then (select to_jsonb(j) - 'diubah_oleh' - 'diusulkan_oleh' from sirisma.jurnal j where j.id = u.target_id)
                       else (select to_jsonb(k) - 'diubah_oleh' - 'diusulkan_oleh' from sirisma.konferensi k where k.id = u.target_id) end,
      'mirip', case when u.status = 'menunggu' and u.aksi = 'tambah'
                    then (select coalesce(jsonb_agg(m), '[]'::jsonb) from jsonb_array_elements(sirisma.hub_mirip(u.jenis, u.data ->> 'nama', u.data ->> 'url', u.id)) m) end)
      order by (u.status = 'menunggu') desc, case when u.status = 'menunggu' then u.created_at end asc, u.diputus_at desc nulls last)
    from (select * from sirisma.hub_usulan
          where status = 'menunggu' or (p_semua and status in ('diterima','ditolak'))
          order by created_at desc limit 300) u
    join core.orang o on o.id = u.pengusul_id), '[]'::jsonb);
end $$;

-- Terima (p_terima = true; p_data opsional = isi yang sudah disunting admin) atau tolak (catatan wajib).
create or replace function sirisma.hub_putuskan(p_id uuid, p_terima boolean, p_catatan text default null, p_data jsonb default null)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := private.sir_cek_admin('memverifikasi usulan Jurnal & Event Hub');
  u sirisma.hub_usulan%rowtype;
  v_data jsonb;
  v_hasil uuid;
begin
  select * into u from sirisma.hub_usulan where id = p_id for update;
  if u.id is null then raise exception 'Usulan tidak ditemukan.'; end if;
  if u.status <> 'menunggu' then raise exception 'Usulan ini sudah % sebelumnya.', u.status; end if;
  if not p_terima then
    if private.sir_teks(p_catatan, 500) is null then raise exception 'Tuliskan alasan penolakan agar pengusul memahami keputusannya.'; end if;
    update sirisma.hub_usulan set status = 'ditolak', catatan_admin = private.sir_teks(p_catatan, 500), diputus_oleh = v_me, diputus_at = now()
    where id = p_id;
    return null;
  end if;
  v_data := private.hub_bersihkan(u.jenis, coalesce(p_data, u.data), false);
  if u.jenis = 'jurnal' then
    v_hasil := sirisma.simpan_jurnal(u.target_id, v_data);
    update sirisma.jurnal set diusulkan_oleh = coalesce(diusulkan_oleh, u.pengusul_id) where id = v_hasil and u.aksi = 'tambah';
  else
    v_hasil := sirisma.simpan_konferensi(u.target_id, v_data);
    update sirisma.konferensi set diusulkan_oleh = coalesce(diusulkan_oleh, u.pengusul_id) where id = v_hasil and u.aksi = 'tambah';
  end if;
  update sirisma.hub_usulan set status = 'diterima', data = v_data, catatan_admin = private.sir_teks(p_catatan, 500),
         diputus_oleh = v_me, diputus_at = now(), hasil_id = v_hasil
  where id = p_id;
  return v_hasil;
end $$;

revoke all on function private.hub_bersihkan(text, jsonb, boolean) from public, anon, authenticated;
revoke all on function sirisma.hub_mirip(text, text, text, uuid), sirisma.hub_saya(), sirisma.hub_usul(uuid, text, text, uuid, jsonb, text),
  sirisma.hub_tarik(uuid), sirisma.hub_usulan_saya(), sirisma.hub_antrean(boolean), sirisma.hub_putuskan(uuid, boolean, text, jsonb) from public, anon;
grant execute on function sirisma.hub_mirip(text, text, text, uuid), sirisma.hub_saya(), sirisma.hub_usul(uuid, text, text, uuid, jsonb, text),
  sirisma.hub_tarik(uuid), sirisma.hub_usulan_saya(), sirisma.hub_antrean(boolean), sirisma.hub_putuskan(uuid, boolean, text, jsonb) to authenticated;

notify pgrst, 'reload schema';
