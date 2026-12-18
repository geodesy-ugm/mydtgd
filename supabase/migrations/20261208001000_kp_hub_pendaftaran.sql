-- =====================================================================
-- MyDTGD v2.0 - SIPINTAS KP: Hub Pendaftaran KP untuk mahasiswa (JEMBATAN) - DRAF superadmin (8 Des 2026)
--
-- Konteks (Calvin, 8 Des 2026, sipintas-kp-supabase.md par. 9): pendaftaran KP sekarang lewat Google Form Kaprodi;
-- Kadep ingin satu sistem. Rencana berlaku semester depan; dibuat sebagai DRAF yang hanya terbuka untuk superadmin
-- (+ mahasiswa uji coba yang diberi akses per orang di Pengguna & Akses). Jalur Google Form + impor CSV tetap berjalan.
--
-- Keputusan Calvin (8 Des 2026):
--   1. Kelompok masuk ke penilaian (kp_kelompok/kp_anggota) saat DISETUJUI; lokasi, tanggal, dan data KP masih
--      tersinkron sampai ketua menekan "Siap berangkat" (setelah itu terkunci; perubahan lewat admin).
--   2. Dosen pembimbing ditetapkan Kaprodi/admin (menyetujui calon atau mengarahkan ke dosen lain); dosen tidak
--      perlu menerima/menolak di sistem.
--   3. Progres = logbook mingguan (tanpa daftar tahap baku); dosen pembimbing dapat memeriksa.
--   4. Tautan (tanpa unggah berkas): proposal (wajib saat diajukan, boleh diperbarui), surat dari instansi (opsional),
--      laporan akhir & poster (wajib untuk menyelesaikan).
--   5. Maks. 4 anggota per kelompok (termasuk ketua); tidak ada batas waktu pendaftaran.
--   Alur: ketua membuat pengajuan & mengundang anggota (anggota menerima/menolak) -> rencana (instansi, lokasi,
--   tanggal, calon pembimbing, proposal) -> diajukan -> disetujui/revisi/ditolak -> siap berangkat -> selesai.
--   Ganti anggota: ketua membuka kunci anggota -> anggota mengajukan keluar -> ketua menyetujui.
--
-- Pola: pola-jembatan-mydtgd.md. Aplikasi core 'kpdaftar' (akses_dasar KOSONG selama draf; diresmikan dengan
-- mengubah akses_dasar menjadi {mahasiswa}). Tabel hanya lewat RPC. Verifikator sementara = superadmin
-- (private.kp_daftar_admin; nanti cukup ditambah admin KP / Kaprodi).
-- Jalankan SETELAH 20261125001100_kp_impor_opsional.sql. Aman dijalankan ulang. File ASCII murni.
-- =====================================================================

-- ---------------------------------------------------------------- 1. aplikasi jembatan
insert into core.aplikasi (id, nama, url, akses_dasar)
values ('kpdaftar', 'Pendaftaran KP', './sipintas/kp.html', '{}')
on conflict (id) do update set nama = excluded.nama, url = excluded.url;

-- ---------------------------------------------------------------- 2. tabel
create table if not exists sipintas.kp_daftar (
  id                  uuid primary key default gen_random_uuid(),
  ketua_id            uuid not null references core.orang(id),
  status              text not null default 'draf'
                      check (status in ('draf','diajukan','revisi','disetujui','berangkat','selesai','ditolak')),
  instansi            text check (char_length(instansi) <= 300),
  alamat_instansi     text check (char_length(alamat_instansi) <= 500),
  kontak_instansi     text check (char_length(kontak_instansi) <= 300),
  lat                 numeric(9,6) check (lat between -90 and 90),
  lng                 numeric(9,6) check (lng between -180 and 180),
  tanggal_mulai       date,
  tanggal_selesai     date,
  judul               text check (char_length(judul) <= 500),
  calon_pembimbing_id uuid references core.orang(id),
  pembimbing_id       uuid references core.orang(id),             -- ditetapkan admin saat disetujui
  link_proposal       text check (link_proposal ~* '^https?://' and char_length(link_proposal) <= 1000),
  link_surat          text check (link_surat ~* '^https?://' and char_length(link_surat) <= 1000),
  link_laporan        text check (link_laporan ~* '^https?://' and char_length(link_laporan) <= 1000),
  link_poster         text check (link_poster ~* '^https?://' and char_length(link_poster) <= 1000),
  kunci_anggota       boolean not null default true,
  catatan_admin       text check (char_length(catatan_admin) <= 1000),
  periode_id          uuid references sipintas.kp_periode(id) on delete set null,
  kelompok_id         uuid references sipintas.kp_kelompok(id) on delete set null,
  diajukan_at         timestamptz,
  diputus_oleh        uuid references core.orang(id) on delete set null,
  diputus_at          timestamptz,
  berangkat_at        timestamptz,
  selesai_at          timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  check (tanggal_selesai is null or tanggal_mulai is null or tanggal_selesai >= tanggal_mulai)
);
create index if not exists kp_daftar_status_idx on sipintas.kp_daftar (status, updated_at desc);
create index if not exists kp_daftar_kelompok_idx on sipintas.kp_daftar (kelompok_id);

create table if not exists sipintas.kp_daftar_anggota (
  id           uuid primary key default gen_random_uuid(),
  daftar_id    uuid not null references sipintas.kp_daftar(id) on delete cascade,
  mahasiswa_id uuid not null references core.orang(id),
  status       text not null default 'diundang' check (status in ('diundang','diterima','ditolak','minta_keluar')),
  urutan       smallint not null default 1,
  diundang_at  timestamptz not null default now(),
  direspons_at timestamptz,
  unique (daftar_id, mahasiswa_id)
);
create index if not exists kp_daftar_anggota_mhs_idx on sipintas.kp_daftar_anggota (mahasiswa_id, status);

create table if not exists sipintas.kp_logbook (
  id            uuid primary key default gen_random_uuid(),
  daftar_id     uuid not null references sipintas.kp_daftar(id) on delete cascade,
  mahasiswa_id  uuid not null references core.orang(id),
  minggu_ke     smallint not null check (minggu_ke between 1 and 52),
  tanggal       date,                                              -- awal minggu yang dilaporkan
  kegiatan      text not null check (btrim(kegiatan) <> '' and char_length(kegiatan) <= 4000),
  link          text check (link ~* '^https?://' and char_length(link) <= 1000),
  diperiksa_oleh uuid references core.orang(id) on delete set null,
  diperiksa_at  timestamptz,
  catatan_dosen text check (char_length(catatan_dosen) <= 2000),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (daftar_id, mahasiswa_id, minggu_ke)
);
create index if not exists kp_logbook_daftar_idx on sipintas.kp_logbook (daftar_id, minggu_ke);

do $$
declare t text;
begin
  foreach t in array array['kp_daftar','kp_logbook'] loop
    execute format('drop trigger if exists trg_upd on sipintas.%I', t);
    execute format('create trigger trg_upd before update on sipintas.%I for each row execute function private.set_updated_at()', t);
  end loop;
  foreach t in array array['kp_daftar','kp_daftar_anggota','kp_logbook'] loop
    execute format('drop trigger if exists trg_audit on sipintas.%I', t);
    execute format('create trigger trg_audit after insert or update or delete on sipintas.%I for each row execute function private.catat_audit(''id'')', t);
    execute format('alter table sipintas.%I enable row level security', t);
    execute format('revoke all on sipintas.%I from public, anon, authenticated', t);   -- hanya lewat RPC
  end loop;
end $$;

-- ---------------------------------------------------------------- 3. akses & helper
-- Boleh membuka hub: akses aplikasi kpdaftar (superadmin selalu; mahasiswa uji coba lewat akses per orang)
create or replace function private.kp_hub_boleh()
returns boolean language sql stable security definer set search_path = '' as $$
  select private.orang_saya() is not null and private.level_akses('kpdaftar') is not null
$$;
-- Verifikator pendaftaran: sementara superadmin saja (draf). Nanti: or private.kp_admin() / Kaprodi.
create or replace function private.kp_daftar_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(private.is_superadmin(), false)
$$;
-- Status keanggotaan aktif seorang mahasiswa (pengajuan yang belum selesai/ditolak)
create or replace function private.kp_daftar_aktif(p_mhs uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select a.daftar_id from sipintas.kp_daftar_anggota a join sipintas.kp_daftar d on d.id = a.daftar_id
   where a.mahasiswa_id = p_mhs and a.status in ('diterima','minta_keluar') and d.status not in ('selesai','ditolak')
   limit 1
$$;
create or replace function private.kp_daftar_ketua(p_daftar uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from sipintas.kp_daftar d where d.id = p_daftar and d.ketua_id = private.orang_saya())
$$;
-- Boleh melihat satu pengajuan: anggota (termasuk yang diundang), verifikator, admin/pemantau KP, pembimbing kelompoknya
create or replace function private.kp_daftar_lihat(p_daftar uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.kp_daftar_admin() or private.kp_admin() or private.kp_pantau()
      or exists (select 1 from sipintas.kp_daftar_anggota a where a.daftar_id = p_daftar and a.mahasiswa_id = private.orang_saya())
      or exists (select 1 from sipintas.kp_daftar d join sipintas.kp_kelompok k on k.id = d.kelompok_id
                 where d.id = p_daftar and k.pembimbing_id = private.orang_saya())
$$;
revoke all on function private.kp_hub_boleh(), private.kp_daftar_admin(), private.kp_daftar_aktif(uuid),
  private.kp_daftar_ketua(uuid), private.kp_daftar_lihat(uuid) from public, anon;
grant execute on function private.kp_hub_boleh(), private.kp_daftar_admin(), private.kp_daftar_lihat(uuid) to authenticated;

-- Rincian satu pengajuan (jsonb) - dipakai hub, antrean admin, dan formulir dosen
create or replace function private.kp_daftar_json(p_daftar uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select to_jsonb(d) - 'calon_pembimbing_id' - 'pembimbing_id' - 'diputus_oleh' || jsonb_build_object(
    'calon_pembimbing', case when d.calon_pembimbing_id is not null then jsonb_build_object('id', d.calon_pembimbing_id,
        'kode', cd.kode_dosen, 'nama', coalesce(cd.nama_gelar, co.nama)) end,
    'pembimbing', case when coalesce(k.pembimbing_id, d.pembimbing_id) is not null then jsonb_build_object(
        'id', coalesce(k.pembimbing_id, d.pembimbing_id), 'kode', pd.kode_dosen, 'nama', coalesce(pd.nama_gelar, po.nama)) end,
    'ketua', jsonb_build_object('id', d.ketua_id, 'nama', ko.nama, 'nim', km.nim),
    'periode', case when d.periode_id is not null then (select jsonb_build_object('id', p.id, 'kode', p.kode, 'nama', p.nama)
                                                         from sipintas.kp_periode p where p.id = d.periode_id) end,
    'kelompok_no', k.no,
    'anggota', coalesce((select jsonb_agg(jsonb_build_object('mahasiswa_id', a.mahasiswa_id, 'nim', m.nim, 'nama', o.nama, 'email', o.email,
                  'status', a.status, 'ketua', a.mahasiswa_id = d.ketua_id, 'diundang_at', a.diundang_at, 'direspons_at', a.direspons_at)
                  order by (a.mahasiswa_id = d.ketua_id) desc, a.urutan, a.diundang_at)
               from sipintas.kp_daftar_anggota a join core.orang o on o.id = a.mahasiswa_id
               left join core.mahasiswa m on m.orang_id = a.mahasiswa_id where a.daftar_id = d.id), '[]'),
    'jumlah_logbook', (select count(*) from sipintas.kp_logbook l where l.daftar_id = d.id),
    'logbook_belum_diperiksa', (select count(*) from sipintas.kp_logbook l where l.daftar_id = d.id and l.diperiksa_at is null))
  from sipintas.kp_daftar d
  join core.orang ko on ko.id = d.ketua_id
  left join core.mahasiswa km on km.orang_id = d.ketua_id
  left join core.dosen cd on cd.orang_id = d.calon_pembimbing_id left join core.orang co on co.id = d.calon_pembimbing_id
  left join sipintas.kp_kelompok k on k.id = d.kelompok_id
  left join core.dosen pd on pd.orang_id = coalesce(k.pembimbing_id, d.pembimbing_id)
  left join core.orang po on po.id = coalesce(k.pembimbing_id, d.pembimbing_id)
  where d.id = p_daftar
$$;
revoke all on function private.kp_daftar_json(uuid) from public, anon, authenticated;

-- Validasi tautan & teks
create or replace function private.kp_teks(p jsonb, k text, maks int)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(regexp_replace(coalesce(p ->> k, ''), '\s+', ' ', 'g')), '');
begin
  if char_length(v) > maks then raise exception 'Isian % maksimal % karakter.', replace(k, '_', ' '), maks using errcode = '22023'; end if;
  return v;
end $$;
create or replace function private.kp_tautan(p jsonb, k text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> k, '')), '');
begin
  if v is not null and v !~* '^https?://\S+$' then
    raise exception 'Tautan % harus diawali http:// atau https:// (mis. tautan Google Drive).', replace(replace(k, 'link_', ''), '_', ' ') using errcode = '22023';
  end if;
  if char_length(v) > 1000 then raise exception 'Tautan terlalu panjang.' using errcode = '22023'; end if;
  return v;
end $$;
revoke all on function private.kp_teks(jsonb, text, int), private.kp_tautan(jsonb, text) from public, anon, authenticated;

-- Sinkron data pengajuan -> kp_kelompok/kp_anggota (setelah disetujui, sampai siap berangkat)
create or replace function private.kp_daftar_sinkron(p_daftar uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_kel uuid; a record; v_urut int := 0; warn jsonb := '[]'; v_no int;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar;
  if d.kelompok_id is null then return warn; end if;
  v_kel := d.kelompok_id;
  update sipintas.kp_kelompok k set
    instansi = d.instansi, alamat_instansi = d.alamat_instansi, kontak_instansi = d.kontak_instansi,
    tanggal_mulai = d.tanggal_mulai, tanggal_selesai = d.tanggal_selesai, judul_usulan = d.judul,
    link_proposal = d.link_proposal, link_laporan = coalesce(d.link_laporan, k.link_laporan), link_poster = coalesce(d.link_poster, k.link_poster)
  where k.id = v_kel;
  -- anggota: yang diterima (atau minta keluar) di pengajuan = anggota kelompok penilaian
  for a in select x.mahasiswa_id, x.urutan from sipintas.kp_daftar_anggota x
            where x.daftar_id = p_daftar and x.status in ('diterima','minta_keluar')
            order by (x.mahasiswa_id = d.ketua_id) desc, x.urutan loop
    v_urut := v_urut + 1;
    if exists (select 1 from sipintas.kp_anggota g where g.kelompok_id = v_kel and g.mahasiswa_id = a.mahasiswa_id) then
      update sipintas.kp_anggota set status = 'aktif' where kelompok_id = v_kel and mahasiswa_id = a.mahasiswa_id and status <> 'aktif';
    else
      select k.no into v_no from sipintas.kp_anggota g join sipintas.kp_kelompok k on k.id = g.kelompok_id
       where g.periode_id = (select periode_id from sipintas.kp_kelompok where id = v_kel) and g.mahasiswa_id = a.mahasiswa_id;
      if v_no is not null then
        raise exception 'Mahasiswa % sudah terdaftar di kelompok % periode ini (mis. dari impor CSV). Keluarkan dulu dari kelompok itu di Admin KP.',
          (select nim from core.mahasiswa where orang_id = a.mahasiswa_id), v_no using errcode = '23505';
      end if;
      insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan)
      values (v_kel, a.mahasiswa_id, (select periode_id from sipintas.kp_kelompok where id = v_kel), v_urut);
    end if;
  end loop;
  -- yang sudah tidak ada di pengajuan dikeluarkan (bila belum bernilai) atau ditandai mundur
  for a in select g.mahasiswa_id from sipintas.kp_anggota g where g.kelompok_id = v_kel
            and not exists (select 1 from sipintas.kp_daftar_anggota x where x.daftar_id = p_daftar and x.mahasiswa_id = g.mahasiswa_id
                            and x.status in ('diterima','minta_keluar')) loop
    if private.kp_anggota_bernilai(v_kel, a.mahasiswa_id) then
      update sipintas.kp_anggota set status = 'mundur' where kelompok_id = v_kel and mahasiswa_id = a.mahasiswa_id;
      warn := warn || jsonb_build_object('pesan', 'Anggota yang sudah bernilai ditandai mundur di penilaian.');
    else
      delete from sipintas.kp_penilai_instansi pi using sipintas.kp_penilaian p
       where pi.penilaian_id = p.id and p.kelompok_id = v_kel and pi.mahasiswa_id = a.mahasiswa_id;
      delete from sipintas.kp_anggota where kelompok_id = v_kel and mahasiswa_id = a.mahasiswa_id;
    end if;
  end loop;
  return warn;
end $$;
revoke all on function private.kp_daftar_sinkron(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. RPC mahasiswa (hub)
-- Profil hub + pengajuan aktif + undangan + riwayat
create or replace function sipintas.kp_hub_saya()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_aktif uuid; v_mhs record;
begin
  if not private.kp_hub_boleh() then return null; end if;
  select m.nim, o.nama, o.email into v_mhs from core.orang o left join core.mahasiswa m on m.orang_id = o.id where o.id = v_me;
  -- pengajuan yang masih berjalan; bila tidak ada, KP terakhir yang sudah selesai (agar logbook & tautan tetap terlihat)
  v_aktif := coalesce(private.kp_daftar_aktif(v_me),
    (select d.id from sipintas.kp_daftar d where d.ketua_id = v_me and d.status not in ('selesai','ditolak') limit 1),
    (select d.id from sipintas.kp_daftar d join sipintas.kp_daftar_anggota a on a.daftar_id = d.id and a.mahasiswa_id = v_me
      where d.status = 'selesai' order by d.selesai_at desc nulls last limit 1));
  return jsonb_build_object(
    'nama', v_mhs.nama, 'email', v_mhs.email, 'nim', v_mhs.nim, 'mahasiswa', v_mhs.nim is not null,
    'verifikator', private.kp_daftar_admin(), 'sipintas', private.level_akses('sipintas') is not null or private.kp_admin(),
    'aktif', case when v_aktif is not null then private.kp_daftar_json(v_aktif) end,
    'undangan', coalesce((select jsonb_agg(private.kp_daftar_json(a.daftar_id) order by a.diundang_at)
                          from sipintas.kp_daftar_anggota a join sipintas.kp_daftar d on d.id = a.daftar_id
                          where a.mahasiswa_id = v_me and a.status = 'diundang' and d.status not in ('selesai','ditolak')), '[]'),
    'riwayat', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'status', d.status, 'instansi', d.instansi,
                          'tanggal_mulai', d.tanggal_mulai, 'tanggal_selesai', d.tanggal_selesai, 'catatan_admin', d.catatan_admin,
                          'updated_at', d.updated_at) order by d.updated_at desc)
                         from sipintas.kp_daftar d where d.id is distinct from v_aktif and d.status in ('selesai','ditolak')
                           and exists (select 1 from sipintas.kp_daftar_anggota a where a.daftar_id = d.id and a.mahasiswa_id = v_me)), '[]'));
end $$;

-- Daftar dosen untuk memilih calon pembimbing (nama + kode saja)
create or replace function sipintas.kp_hub_dosen()
returns table (orang_id uuid, kode text, nama text) language sql stable security definer set search_path = '' as $$
  select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama)
    from core.dosen d join core.orang o on o.id = d.orang_id
   where private.kp_hub_boleh() and d.status in ('Aktif','') and o.aktif
   order by coalesce(d.nama_gelar, o.nama)
$$;

-- Membuat pengajuan baru (pembuat = ketua)
create or replace function sipintas.kp_daftar_buat()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); v_id uuid;
begin
  if not private.kp_hub_boleh() then raise exception 'Belum memiliki akses Pendaftaran KP.' using errcode = '42501'; end if;
  if not exists (select 1 from core.mahasiswa where orang_id = v_me) then
    raise exception 'Hanya mahasiswa yang dapat membuat pengajuan KP.' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('kpdaftar' || v_me::text));
  if private.kp_daftar_aktif(v_me) is not null then
    raise exception 'Anda sudah tergabung dalam pengajuan KP yang masih berjalan.' using errcode = '23505';
  end if;
  insert into sipintas.kp_daftar (ketua_id) values (v_me) returning id into v_id;
  insert into sipintas.kp_daftar_anggota (daftar_id, mahasiswa_id, status, urutan, direspons_at) values (v_id, v_me, 'diterima', 1, now());
  -- undangan lain yang masih menunggu otomatis ditolak
  update sipintas.kp_daftar_anggota set status = 'ditolak', direspons_at = now()
   where mahasiswa_id = v_me and status = 'diundang' and daftar_id <> v_id;
  return private.kp_daftar_json(v_id);
end $$;

-- Ketua mengundang anggota (NIM terdaftar di MyDTGD); maks. 4 orang termasuk ketua
create or replace function sipintas.kp_daftar_undang(p_daftar uuid, p_nim text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_nim text := upper(regexp_replace(coalesce(p_nim, ''), '\s', '', 'g')); v_mhs uuid; v_n int; v_ada record;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengundang anggota.' using errcode = '42501'; end if;
  if d.status in ('berangkat','selesai','ditolak') then raise exception 'Anggota tidak dapat diubah pada tahap ini; hubungi admin KP.' using errcode = '55000'; end if;
  if v_nim !~ '^[0-9]{2}/[0-9]{6}/[A-Z]{2,4}/[0-9]{5}$' then raise exception 'NIM "%" tidak sesuai format 23/521212/TK/57490.', p_nim using errcode = '22023'; end if;
  select m.orang_id into v_mhs from core.mahasiswa m join core.orang o on o.id = m.orang_id where m.nim = v_nim and o.aktif;
  if v_mhs is null then raise exception 'NIM % belum terdaftar di MyDTGD. Pastikan NIM benar atau hubungi admin departemen.', v_nim using errcode = 'P0002'; end if;
  select * into v_ada from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_mhs;
  if found and v_ada.status <> 'ditolak' then raise exception '% sudah ada di daftar anggota.', v_nim using errcode = '23505'; end if;
  select count(*) into v_n from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status in ('diundang','diterima','minta_keluar');
  if v_n >= 4 then raise exception 'Maksimal 4 anggota per kelompok (termasuk ketua).' using errcode = '22023'; end if;
  if private.kp_daftar_aktif(v_mhs) is not null then
    raise exception '% sudah tergabung dalam pengajuan KP lain.', v_nim using errcode = '23505';
  end if;
  if v_ada.id is not null then
    update sipintas.kp_daftar_anggota set status = 'diundang', diundang_at = now(), direspons_at = null where id = v_ada.id;
  else
    insert into sipintas.kp_daftar_anggota (daftar_id, mahasiswa_id, urutan)
    values (p_daftar, v_mhs, (select coalesce(max(urutan), 0) + 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar));
  end if;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua membatalkan undangan / menghapus baris anggota yang menolak
create or replace function sipintas.kp_daftar_batal_undang(p_daftar uuid, p_mahasiswa uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.kp_daftar_ketua(p_daftar) then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  delete from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status in ('diundang','ditolak');
  if not found then raise exception 'Hanya undangan yang belum diterima yang dapat dibatalkan. Anggota yang sudah bergabung keluar lewat pengajuan keluar.' using errcode = '22023'; end if;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Anggota yang diundang menerima / menolak
create or replace function sipintas.kp_daftar_respons(p_daftar uuid, p_terima boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); d record; v_warn jsonb := '[]';
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or not exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status = 'diundang') then
    raise exception 'Undangan tidak ditemukan atau sudah direspons.' using errcode = 'P0002';
  end if;
  if not p_terima then
    update sipintas.kp_daftar_anggota set status = 'ditolak', direspons_at = now() where daftar_id = p_daftar and mahasiswa_id = v_me;
    return null;
  end if;
  if d.status in ('berangkat','selesai','ditolak') then raise exception 'Pengajuan ini sudah tidak menerima anggota baru.' using errcode = '55000'; end if;
  perform pg_advisory_xact_lock(hashtext('kpdaftar' || v_me::text));
  if private.kp_daftar_aktif(v_me) is not null then
    raise exception 'Anda sudah tergabung dalam pengajuan KP lain. Keluar dari kelompok itu dulu.' using errcode = '23505';
  end if;
  update sipintas.kp_daftar_anggota set status = 'diterima', direspons_at = now() where daftar_id = p_daftar and mahasiswa_id = v_me;
  update sipintas.kp_daftar_anggota set status = 'ditolak', direspons_at = now()
   where mahasiswa_id = v_me and status = 'diundang' and daftar_id <> p_daftar;
  if d.kelompok_id is not null then v_warn := private.kp_daftar_sinkron(p_daftar); end if;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua membuka / mengunci daftar anggota (anggota hanya bisa mengajukan keluar saat terbuka)
create or replace function sipintas.kp_daftar_kunci(p_daftar uuid, p_kunci boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.kp_daftar_ketua(p_daftar) then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if exists (select 1 from sipintas.kp_daftar where id = p_daftar and status in ('berangkat','selesai','ditolak')) then
    raise exception 'Anggota tidak dapat diubah pada tahap ini; hubungi admin KP.' using errcode = '55000';
  end if;
  update sipintas.kp_daftar set kunci_anggota = p_kunci where id = p_daftar;
  if p_kunci then
    update sipintas.kp_daftar_anggota set status = 'diterima' where daftar_id = p_daftar and status = 'minta_keluar';
  end if;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Anggota (bukan ketua) mengajukan keluar / membatalkan pengajuan keluar
create or replace function sipintas.kp_daftar_minta_keluar(p_daftar uuid, p_minta boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); d record;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar;
  if not found or not exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status in ('diterima','minta_keluar')) then
    raise exception 'Anda bukan anggota kelompok ini.' using errcode = '42501';
  end if;
  if d.ketua_id = v_me then raise exception 'Ketua tidak dapat keluar. Serahkan peran ketua ke anggota lain dulu.' using errcode = '22023'; end if;
  if d.status in ('berangkat','selesai','ditolak') then raise exception 'Anggota tidak dapat diubah pada tahap ini; hubungi admin KP.' using errcode = '55000'; end if;
  if p_minta and d.kunci_anggota then raise exception 'Daftar anggota masih dikunci ketua. Minta ketua membuka kunci dulu.' using errcode = '55000'; end if;
  update sipintas.kp_daftar_anggota set status = case when p_minta then 'minta_keluar' else 'diterima' end
   where daftar_id = p_daftar and mahasiswa_id = v_me;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua menyetujui / menolak pengajuan keluar anggota
create or replace function sipintas.kp_daftar_putus_keluar(p_daftar uuid, p_mahasiswa uuid, p_setuju boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status = 'minta_keluar') then
    raise exception 'Tidak ada pengajuan keluar dari mahasiswa ini.' using errcode = 'P0002';
  end if;
  if p_setuju then
    if d.kelompok_id is not null and private.kp_anggota_bernilai(d.kelompok_id, p_mahasiswa) then
      raise exception 'Mahasiswa ini sudah punya nilai di penilaian KP; hubungi admin KP.' using errcode = '23503';
    end if;
    delete from sipintas.kp_logbook where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and diperiksa_at is null;
    delete from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
    if d.kelompok_id is not null then perform private.kp_daftar_sinkron(p_daftar); end if;
  else
    update sipintas.kp_daftar_anggota set status = 'diterima' where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa;
  end if;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua menyerahkan peran ketua ke anggota yang sudah bergabung
create or replace function sipintas.kp_daftar_serah_ketua(p_daftar uuid, p_mahasiswa uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.kp_daftar_ketua(p_daftar) then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = p_mahasiswa and status = 'diterima') then
    raise exception 'Peran ketua hanya dapat diserahkan ke anggota yang sudah bergabung.' using errcode = '22023';
  end if;
  update sipintas.kp_daftar set ketua_id = p_mahasiswa where id = p_daftar;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua menyimpan rencana / data KP. Instansi, lokasi, tanggal, judul, calon pembimbing: sampai siap berangkat
-- (calon pembimbing hanya sebelum disetujui). Tautan proposal & surat: sampai selesai.
create or replace function sipintas.kp_daftar_simpan(p_daftar uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_k text; v_mulai date; v_selesai date; v_calon uuid; v_lat numeric; v_lng numeric;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok yang dapat mengubah data pengajuan.' using errcode = '42501'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  if d.status in ('selesai','ditolak') then raise exception 'Pengajuan sudah ditutup.' using errcode = '55000'; end if;
  for v_k in select jsonb_object_keys(p_data) loop
    if v_k not in ('instansi','alamat_instansi','kontak_instansi','lat','lng','tanggal_mulai','tanggal_selesai','judul',
                   'calon_pembimbing_id','link_proposal','link_surat') then
      raise exception 'Kolom "%" tidak dapat diubah.', v_k using errcode = '22023';
    end if;
    if d.status = 'berangkat' and v_k not in ('link_proposal','link_surat') then
      raise exception 'Sudah siap berangkat: lokasi, tanggal, dan data KP terkunci. Hubungi admin KP bila perlu perubahan.' using errcode = '55000';
    end if;
    if d.status = 'disetujui' and v_k = 'calon_pembimbing_id' then
      raise exception 'Dosen pembimbing sudah ditetapkan admin.' using errcode = '55000';
    end if;
  end loop;
  begin
    v_mulai   := case when p_data ? 'tanggal_mulai'   then nullif(p_data ->> 'tanggal_mulai', '')::date   else d.tanggal_mulai end;
    v_selesai := case when p_data ? 'tanggal_selesai' then nullif(p_data ->> 'tanggal_selesai', '')::date else d.tanggal_selesai end;
  exception when others then raise exception 'Format tanggal tidak valid (gunakan YYYY-MM-DD).' using errcode = '22023';
  end;
  if v_mulai is not null and v_selesai is not null and v_selesai < v_mulai then
    raise exception 'Tanggal selesai tidak boleh sebelum tanggal mulai.' using errcode = '22023';
  end if;
  v_calon := case when p_data ? 'calon_pembimbing_id' then nullif(p_data ->> 'calon_pembimbing_id', '')::uuid else d.calon_pembimbing_id end;
  if v_calon is not null and v_calon is distinct from d.calon_pembimbing_id
     and not exists (select 1 from core.dosen where orang_id = v_calon and status in ('Aktif','')) then
    raise exception 'Calon pembimbing harus dosen aktif.' using errcode = '22023';
  end if;
  begin
    v_lat := case when p_data ? 'lat' then nullif(p_data ->> 'lat', '')::numeric else d.lat end;
    v_lng := case when p_data ? 'lng' then nullif(p_data ->> 'lng', '')::numeric else d.lng end;
  exception when others then raise exception 'Koordinat tidak valid.' using errcode = '22023';
  end;
  if (v_lat is null) <> (v_lng is null) or v_lat not between -90 and 90 or v_lng not between -180 and 180 then
    raise exception 'Koordinat tidak valid.' using errcode = '22023';
  end if;
  update sipintas.kp_daftar set
    instansi        = case when p_data ? 'instansi'        then private.kp_teks(p_data, 'instansi', 300)        else instansi end,
    alamat_instansi = case when p_data ? 'alamat_instansi' then private.kp_teks(p_data, 'alamat_instansi', 500) else alamat_instansi end,
    kontak_instansi = case when p_data ? 'kontak_instansi' then private.kp_teks(p_data, 'kontak_instansi', 300) else kontak_instansi end,
    judul           = case when p_data ? 'judul'           then private.kp_teks(p_data, 'judul', 500)           else judul end,
    link_proposal   = case when p_data ? 'link_proposal'   then private.kp_tautan(p_data, 'link_proposal')      else link_proposal end,
    link_surat      = case when p_data ? 'link_surat'      then private.kp_tautan(p_data, 'link_surat')         else link_surat end,
    tanggal_mulai = v_mulai, tanggal_selesai = v_selesai, calon_pembimbing_id = v_calon,
    lat = round(v_lat, 6), lng = round(v_lng, 6)
  where id = p_daftar;
  if d.kelompok_id is not null then perform private.kp_daftar_sinkron(p_daftar); end if;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua mengajukan ke admin/Kaprodi (dari draf/revisi) atau menarik kembali (diajukan -> draf)
create or replace function sipintas.kp_daftar_ajukan(p_daftar uuid, p_ajukan boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_kurang text[] := '{}';
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if not p_ajukan then
    if d.status <> 'diajukan' then raise exception 'Hanya pengajuan berstatus "diajukan" yang dapat ditarik.' using errcode = '55000'; end if;
    update sipintas.kp_daftar set status = 'draf', diajukan_at = null where id = p_daftar;
    return private.kp_daftar_json(p_daftar);
  end if;
  if d.status not in ('draf','revisi') then raise exception 'Pengajuan sudah dikirim.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status = 'diundang') then
    v_kurang := array_append(v_kurang, 'semua anggota yang diundang harus menerima/menolak (atau batalkan undangannya)');
  end if;
  if d.instansi is null then v_kurang := array_append(v_kurang, 'instansi'); end if;
  if d.tanggal_mulai is null or d.tanggal_selesai is null then v_kurang := array_append(v_kurang, 'tanggal mulai & selesai'); end if;
  if d.calon_pembimbing_id is null then v_kurang := array_append(v_kurang, 'calon dosen pembimbing'); end if;
  if d.link_proposal is null then v_kurang := array_append(v_kurang, 'tautan proposal'); end if;
  if array_length(v_kurang, 1) > 0 then
    raise exception 'Belum bisa diajukan, lengkapi: %.', array_to_string(v_kurang, '; ') using errcode = '22023';
  end if;
  update sipintas.kp_daftar set status = 'diajukan', diajukan_at = now() where id = p_daftar;
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua menghapus pengajuan yang belum disetujui
create or replace function sipintas.kp_daftar_hapus(p_daftar uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare d record;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status not in ('draf','diajukan','revisi','ditolak') then
    raise exception 'Pengajuan yang sudah disetujui tidak dapat dihapus; hubungi admin KP.' using errcode = '55000';
  end if;
  delete from sipintas.kp_daftar where id = p_daftar;
end $$;

-- Ketua menekan "Siap berangkat" (lokasi & tanggal dikunci)
create or replace function sipintas.kp_daftar_berangkat(p_daftar uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status <> 'disetujui' then raise exception 'Siap berangkat hanya setelah pengajuan disetujui.' using errcode = '55000'; end if;
  if exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status in ('diundang','minta_keluar')) then
    raise exception 'Masih ada undangan atau pengajuan keluar yang belum diselesaikan.' using errcode = '55000';
  end if;
  delete from sipintas.kp_daftar_anggota where daftar_id = p_daftar and status = 'ditolak';
  update sipintas.kp_daftar set status = 'berangkat', berangkat_at = now(), kunci_anggota = true where id = p_daftar;
  perform private.kp_daftar_sinkron(p_daftar);
  return private.kp_daftar_json(p_daftar);
end $$;

-- Ketua mengirim tautan laporan akhir & poster -> selesai (tautan disalin ke kelompok penilaian)
create or replace function sipintas.kp_daftar_selesai(p_daftar uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_lap text := private.kp_tautan(p_data, 'link_laporan'); v_pos text := private.kp_tautan(p_data, 'link_poster');
begin
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found or d.ketua_id <> private.orang_saya() then raise exception 'Hanya ketua kelompok.' using errcode = '42501'; end if;
  if d.status not in ('berangkat','selesai') then raise exception 'Laporan akhir dikirim setelah siap berangkat.' using errcode = '55000'; end if;
  if v_lap is null or v_pos is null then raise exception 'Tautan laporan akhir dan poster wajib diisi.' using errcode = '22023'; end if;
  update sipintas.kp_daftar set link_laporan = v_lap, link_poster = v_pos, status = 'selesai', selesai_at = coalesce(selesai_at, now())
   where id = p_daftar;
  if d.kelompok_id is not null then
    update sipintas.kp_kelompok set link_laporan = v_lap, link_poster = v_pos where id = d.kelompok_id;
  end if;
  return private.kp_daftar_json(p_daftar);
end $$;

-- ---------------------------------------------------------------- 5. logbook mingguan
create or replace function sipintas.kp_logbook_daftar(p_daftar uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.kp_daftar_lihat(p_daftar) then raise exception 'Tidak diizinkan.' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'mahasiswa_id', l.mahasiswa_id, 'nim', m.nim, 'nama', o.nama,
            'minggu_ke', l.minggu_ke, 'tanggal', l.tanggal, 'kegiatan', l.kegiatan, 'link', l.link,
            'diperiksa_at', l.diperiksa_at, 'diperiksa_oleh', coalesce(dd.nama_gelar, po.nama), 'catatan_dosen', l.catatan_dosen,
            'updated_at', l.updated_at, 'milik_saya', l.mahasiswa_id = private.orang_saya())
            order by l.minggu_ke, o.nama)
          from sipintas.kp_logbook l join core.orang o on o.id = l.mahasiswa_id left join core.mahasiswa m on m.orang_id = l.mahasiswa_id
          left join core.orang po on po.id = l.diperiksa_oleh left join core.dosen dd on dd.orang_id = l.diperiksa_oleh
          where l.daftar_id = p_daftar), '[]');
end $$;

-- Logbook untuk dosen pembimbing di formulir penilaian SIPINTAS (lewat kelompok penilaian)
create or replace function sipintas.kp_logbook_kelompok(p_kelompok uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_daftar uuid;
begin
  select id into v_daftar from sipintas.kp_daftar where kelompok_id = p_kelompok order by updated_at desc limit 1;
  if v_daftar is null then return null; end if;
  if not private.kp_daftar_lihat(v_daftar) then return null; end if;
  return jsonb_build_object('daftar_id', v_daftar, 'status', (select status from sipintas.kp_daftar where id = v_daftar),
                            'logbook', sipintas.kp_logbook_daftar(v_daftar));
end $$;

create or replace function sipintas.kp_logbook_simpan(p_daftar uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_me uuid := private.orang_saya(); d record; v_id uuid; v_minggu int; v_tgl date; v_lama record;
begin
  select * into d from sipintas.kp_daftar where id = p_daftar;
  if not found or not exists (select 1 from sipintas.kp_daftar_anggota where daftar_id = p_daftar and mahasiswa_id = v_me and status in ('diterima','minta_keluar')) then
    raise exception 'Hanya anggota kelompok yang dapat mengisi logbook.' using errcode = '42501';
  end if;
  if d.status not in ('disetujui','berangkat') then
    raise exception 'Logbook diisi setelah pengajuan disetujui dan sebelum KP dinyatakan selesai.' using errcode = '55000';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' then raise exception 'Format tidak valid.' using errcode = '22023'; end if;
  begin
    v_minggu := (p_data ->> 'minggu_ke')::int;
    v_tgl := nullif(p_data ->> 'tanggal', '')::date;
  exception when others then raise exception 'Minggu ke- atau tanggal tidak valid.' using errcode = '22023';
  end;
  if v_minggu is null or v_minggu not between 1 and 52 then raise exception 'Minggu ke- harus 1-52.' using errcode = '22023'; end if;
  if nullif(btrim(coalesce(p_data ->> 'kegiatan', '')), '') is null then raise exception 'Uraian kegiatan wajib diisi.' using errcode = '22023'; end if;
  if char_length(p_data ->> 'kegiatan') > 4000 then raise exception 'Uraian kegiatan maksimal 4000 karakter.' using errcode = '22023'; end if;
  v_id := nullif(p_data ->> 'id', '')::uuid;
  if v_id is null then
    select id into v_id from sipintas.kp_logbook where daftar_id = p_daftar and mahasiswa_id = v_me and minggu_ke = v_minggu;
    if v_id is not null then raise exception 'Logbook minggu ke-% sudah ada; ubah entri yang ada.', v_minggu using errcode = '23505'; end if;
    insert into sipintas.kp_logbook (daftar_id, mahasiswa_id, minggu_ke, tanggal, kegiatan, link)
    values (p_daftar, v_me, v_minggu, v_tgl, btrim(p_data ->> 'kegiatan'), private.kp_tautan(p_data, 'link')) returning id into v_id;
  else
    select * into v_lama from sipintas.kp_logbook where id = v_id and daftar_id = p_daftar;
    if not found or v_lama.mahasiswa_id <> v_me then raise exception 'Hanya penulis yang dapat mengubah entri logbook.' using errcode = '42501'; end if;
    if v_lama.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat diubah.' using errcode = '55000'; end if;
    if exists (select 1 from sipintas.kp_logbook where daftar_id = p_daftar and mahasiswa_id = v_me and minggu_ke = v_minggu and id <> v_id) then
      raise exception 'Logbook minggu ke-% sudah ada.', v_minggu using errcode = '23505';
    end if;
    update sipintas.kp_logbook set minggu_ke = v_minggu, tanggal = v_tgl, kegiatan = btrim(p_data ->> 'kegiatan'),
           link = private.kp_tautan(p_data, 'link') where id = v_id;
  end if;
  return sipintas.kp_logbook_daftar(p_daftar);
end $$;

create or replace function sipintas.kp_logbook_hapus(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare l record;
begin
  select * into l from sipintas.kp_logbook where id = p_id;
  if not found or l.mahasiswa_id <> private.orang_saya() then raise exception 'Hanya penulis yang dapat menghapus entri logbook.' using errcode = '42501'; end if;
  if l.diperiksa_at is not null then raise exception 'Entri sudah diperiksa dosen dan tidak dapat dihapus.' using errcode = '55000'; end if;
  delete from sipintas.kp_logbook where id = p_id;
end $$;

-- Dosen pembimbing (atau admin KP / verifikator) menandai entri sudah diperiksa (+ catatan); p_periksa=false membatalkan
create or replace function sipintas.kp_logbook_periksa(p_id uuid, p_catatan text default null, p_periksa boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare l record; d record;
begin
  select * into l from sipintas.kp_logbook where id = p_id;
  if not found then raise exception 'Entri logbook tidak ditemukan.' using errcode = 'P0002'; end if;
  select * into d from sipintas.kp_daftar where id = l.daftar_id;
  if not (private.kp_daftar_admin() or private.kp_admin()
          or (d.kelompok_id is not null and private.kp_pembimbing_kelompok(d.kelompok_id))) then
    raise exception 'Hanya dosen pembimbing kelompok ini yang dapat memeriksa logbook.' using errcode = '42501';
  end if;
  if char_length(p_catatan) > 2000 then raise exception 'Catatan maksimal 2000 karakter.' using errcode = '22023'; end if;
  update sipintas.kp_logbook set
    diperiksa_at = case when p_periksa then now() end, diperiksa_oleh = case when p_periksa then private.orang_saya() end,
    catatan_dosen = case when p_periksa then nullif(btrim(coalesce(p_catatan, '')), '') else catatan_dosen end
  where id = p_id;
  return sipintas.kp_logbook_daftar(l.daftar_id);
end $$;

-- ---------------------------------------------------------------- 6. RPC verifikator (SIPINTAS -> Admin KP -> Pendaftaran)
create or replace function sipintas.kp_daftar_admin_list()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.kp_daftar_admin() then raise exception 'Hanya verifikator pendaftaran KP (sementara: superadmin).' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.kp_daftar_json(d.id)
           order by case d.status when 'diajukan' then 0 when 'revisi' then 1 when 'draf' then 2 when 'disetujui' then 3 when 'berangkat' then 4 else 5 end,
                    coalesce(d.diajukan_at, d.updated_at))
         from sipintas.kp_daftar d), '[]');
end $$;

-- Beban bimbingan KP per dosen: kelompok di periode yang belum dikunci + pengajuan yang masih menunggu
create or replace function sipintas.kp_daftar_beban()
returns table (orang_id uuid, kode text, nama text, kelompok_aktif int, pengajuan_menunggu int)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.kp_daftar_admin() then raise exception 'Tidak diizinkan.' using errcode = '42501'; end if;
  return query
    select d.orang_id, d.kode_dosen, coalesce(d.nama_gelar, o.nama),
           (select count(*) from sipintas.kp_kelompok k join sipintas.kp_periode p on p.id = k.periode_id
             where k.pembimbing_id = d.orang_id and not p.dikunci)::int,
           (select count(*) from sipintas.kp_daftar x where x.calon_pembimbing_id = d.orang_id and x.status in ('diajukan','revisi'))::int
      from core.dosen d join core.orang o on o.id = d.orang_id
     where d.status in ('Aktif','') and o.aktif
     order by 4 desc, 3;
end $$;

-- Putuskan pengajuan: setujui (pembimbing = calon atau dosen lain; periode penilaian), revisi (catatan wajib), tolak (catatan wajib)
create or replace function sipintas.kp_daftar_putuskan(p_daftar uuid, p_aksi text, p_data jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d record; v_pemb uuid; v_per uuid; v_cat text; v_no int; v_kel uuid; warn jsonb := '[]';
begin
  if not private.kp_daftar_admin() then raise exception 'Hanya verifikator pendaftaran KP (sementara: superadmin).' using errcode = '42501'; end if;
  select * into d from sipintas.kp_daftar where id = p_daftar for update;
  if not found then raise exception 'Pengajuan tidak ditemukan.' using errcode = 'P0002'; end if;
  p_data := coalesce(p_data, '{}');
  v_cat := private.kp_teks(p_data, 'catatan', 1000);
  if p_aksi in ('revisi','tolak') then
    if d.status not in ('diajukan','revisi','draf') then raise exception 'Pengajuan ini sudah diproses.' using errcode = '55000'; end if;
    if v_cat is null then raise exception 'Catatan/alasan wajib diisi.' using errcode = '22023'; end if;
    update sipintas.kp_daftar set status = case p_aksi when 'revisi' then 'revisi' else 'ditolak' end, catatan_admin = v_cat,
           diputus_oleh = private.orang_saya(), diputus_at = now() where id = p_daftar;
    return private.kp_daftar_json(p_daftar);
  end if;
  if p_aksi <> 'setujui' then raise exception 'Aksi "%" tidak dikenal.', p_aksi using errcode = '22023'; end if;
  if d.status <> 'diajukan' then raise exception 'Hanya pengajuan berstatus "diajukan" yang dapat disetujui.' using errcode = '55000'; end if;
  v_pemb := coalesce(nullif(p_data ->> 'pembimbing_id', '')::uuid, d.calon_pembimbing_id);
  if v_pemb is null or not exists (select 1 from core.dosen where orang_id = v_pemb) then
    raise exception 'Tentukan dosen pembimbing.' using errcode = '22023';
  end if;
  v_per := nullif(p_data ->> 'periode_id', '')::uuid;
  if v_per is null then
    select p.id into v_per from sipintas.kp_periode p where not p.dikunci order by p.kode desc, p.created_at desc limit 1;
  end if;
  if v_per is null or not exists (select 1 from sipintas.kp_periode where id = v_per and not dikunci) then
    raise exception 'Pilih periode KP yang belum dikunci (buat periode baru di Admin KP bila belum ada).' using errcode = '22023';
  end if;
  select coalesce(max(no), 0) + 1 into v_no from sipintas.kp_kelompok where periode_id = v_per;
  insert into sipintas.kp_kelompok (periode_id, no, pembimbing_id, catatan)
  values (v_per, v_no, v_pemb, 'Dari Pendaftaran KP (hub mahasiswa)') returning id into v_kel;
  update sipintas.kp_daftar set status = 'disetujui', pembimbing_id = v_pemb, periode_id = v_per, kelompok_id = v_kel,
         catatan_admin = v_cat, diputus_oleh = private.orang_saya(), diputus_at = now() where id = p_daftar;
  warn := private.kp_daftar_sinkron(p_daftar);
  if v_pemb is distinct from d.calon_pembimbing_id then
    warn := warn || jsonb_build_object('pesan', 'Dosen pembimbing diarahkan ke dosen lain (bukan calon yang diajukan mahasiswa).');
  end if;
  return private.kp_daftar_json(p_daftar) || jsonb_build_object('peringatan', warn);
end $$;

-- ---------------------------------------------------------------- 7. hak eksekusi
do $$
declare f text;
begin
  foreach f in array array[
    'sipintas.kp_hub_saya()', 'sipintas.kp_hub_dosen()', 'sipintas.kp_daftar_buat()',
    'sipintas.kp_daftar_undang(uuid, text)', 'sipintas.kp_daftar_batal_undang(uuid, uuid)', 'sipintas.kp_daftar_respons(uuid, boolean)',
    'sipintas.kp_daftar_kunci(uuid, boolean)', 'sipintas.kp_daftar_minta_keluar(uuid, boolean)', 'sipintas.kp_daftar_putus_keluar(uuid, uuid, boolean)',
    'sipintas.kp_daftar_serah_ketua(uuid, uuid)', 'sipintas.kp_daftar_simpan(uuid, jsonb)', 'sipintas.kp_daftar_ajukan(uuid, boolean)',
    'sipintas.kp_daftar_hapus(uuid)', 'sipintas.kp_daftar_berangkat(uuid)', 'sipintas.kp_daftar_selesai(uuid, jsonb)',
    'sipintas.kp_logbook_daftar(uuid)', 'sipintas.kp_logbook_kelompok(uuid)', 'sipintas.kp_logbook_simpan(uuid, jsonb)',
    'sipintas.kp_logbook_hapus(uuid)', 'sipintas.kp_logbook_periksa(uuid, text, boolean)',
    'sipintas.kp_daftar_admin_list()', 'sipintas.kp_daftar_beban()', 'sipintas.kp_daftar_putuskan(uuid, text, jsonb)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
grant execute on all functions in schema sipintas, private to service_role;
